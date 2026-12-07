SJASMPLUS ?= $(shell command -v sjasmplus 2>/dev/null || echo $(HOME)/tools/sjasmplus/sjasmplus)
BUILD     := build

.PHONY: all clean

all: $(BUILD)/locobasic.nex

$(BUILD)/locobasic.nex: $(wildcard src/*.asm src/next/*.asm src/firmware/*.asm src/firmware/Includes/*.asm) roms/basic11.rom | $(BUILD)
	$(SJASMPLUS) --zxnext --fullpath --msg=war \
		--lst=$(BUILD)/locobasic.lst --sym=$(BUILD)/locobasic.sym \
		-DNEXFILE=\"$@\" src/main.asm

$(BUILD):
	mkdir -p $(BUILD)

clean:
	rm -rf $(BUILD)

# ---------------------------------------------------------------------------
# make sd: build/sd/LOCOBASIC, the folder to copy to the root of the Next's
# SD card. Text files get CR LF line ends (the examples are ASCII BASIC, as
# SAVE "x",A writes it).
SD       := $(BUILD)/sd/LOCOBASIC
EXAMPLES := $(wildcard examples/*.BAS)
CRLF     := perl -pe 's/\r?\n/\r\n/'
.PHONY: sd

sd: all
	rm -rf build/sd/LOCOBASIC
	mkdir -p $(SD)/EXAMPLES
	cp $(BUILD)/locobasic.nex $(SD)/LOCOBASIC.NEX
	$(CRLF) package/README.TXT > $(SD)/README.TXT
	for f in $(EXAMPLES); do $(CRLF) $$f > $(SD)/EXAMPLES/$$(basename $$f) || exit 1; done
	@echo "Copy $(SD) to the root of the SD card."

# ---------------------------------------------------------------------------
# make verify: prove the sources still assemble to the user's original ROMs.
#  - src/firmware (our sjasmplus port of the 6128 OS) vs roms/os6128.rom
#    (only meaningful while src/firmware is unmodified, i.e. before the Next
#    hardware changes; afterwards use the VERIFY_PRISTINE build define)
#  - reference/Amstrad-CPC-BASIC-Source (RASM, assembled from a scratch copy
#    with --dirbol and one over-long label shortened) vs roms/basic11.rom
ROMS := roms
.PHONY: verify verify-os verify-basic

verify: verify-os verify-basic

verify-os: | $(BUILD)
	$(SJASMPLUS) --msg=war -DVERIFY_PRISTINE --raw=$(BUILD)/os_verify.bin src/firmware/Main.asm
	cmp $(BUILD)/os_verify.bin $(ROMS)/os6128.rom && echo "OS: byte-identical to $(ROMS)/os6128.rom"

verify-basic: | $(BUILD)
	rm -rf $(BUILD)/basic_src
	cp -R reference/Amstrad-CPC-BASIC-Source $(BUILD)/basic_src
	sed -i.bak 's/push_accum_to_strings_stack_and_strings_area_if_not_on_string_stack/push_accum_to_strstk_and_strarea_if_not_on_strstk/g' $(BUILD)/basic_src/*.asm
	cd $(BUILD)/basic_src && $(SJASMPLUS) --msg=war --dirbol --raw=../basic_verify.bin Main.asm
	cmp $(BUILD)/basic_verify.bin $(ROMS)/basic11.rom && echo "BASIC: byte-identical to $(ROMS)/basic11.rom"

# ---------------------------------------------------------------------------
# Headless test harness (not a reference emulator: see docs/firmware-port.md)
.PHONY: emu smoke

emu: $(BUILD)/nexemu

$(BUILD)/nexemu: tools/nexemu/nexemu.c tools/nexemu/z80.c tools/nexemu/z80.h | $(BUILD)
	cc -O2 -Wall -o $@ tools/nexemu/nexemu.c tools/nexemu/z80.c

# Boot, type and run the HELLO loop, break it, LIST; screenshots in build/
smoke: all emu
	$(BUILD)/nexemu $(BUILD)/locobasic.nex -f 700 \
		-s 150:$(BUILD)/smoke-ready.ppm \
		-t '160:10 PRINT "HELLO":GOTO 10\nRUN\n' -s 480:$(BUILD)/smoke-hello.ppm \
		-t '520:\e\e\nLIST\n' -s 690:$(BUILD)/smoke-break.ppm
	# INV VIDEO held = CPC function keypad: f0, f9, f. and small ENTER
	$(BUILD)/nexemu $(BUILD)/locobasic.nex -f 900 \
		-t '160:KEY 0,"PRINT 42"+CHR$$(13)\nKEY 9,"PRINT 9*9"+CHR$$(13)\nKEY 10,"PRINT 1.5"+CHR$$(13)\n\I0\I\I9\I\Im\IPRINT 77\I\n\I' \
		-s 890:$(BUILD)/smoke-fkeys.ppm
	# Fast typing: keys held 2-4 frames, new key every 3-4 frames (overlapping)
	for k in 2,4 4,3; do \
		$(BUILD)/nexemu $(BUILD)/locobasic.nex -Z -f 800 -k $$k \
			-t '160:10 rem the quick brown fox jumps over the lazy dog 0123456789\n' \
			-s 790:$(BUILD)/smoke-typing.ram 2>/dev/null && \
		python3 tools/nexemu/findtext.py $(BUILD)/smoke-typing.ram \
			'rem the quick brown fox jumps over the lazy dog 0123456789' || exit 1; \
	done
	# HELLO loop scrolling for ~2 minutes in each mode: no crash, and Layer 2
	# still shows exactly what is in CPC screen memory after BREAK
	for md in 0 1 2; do \
		$(BUILD)/nexemu $(BUILD)/locobasic.nex -Z -f 6200 \
			-t "160:MODE $$md\n10 PRINT \"HELLO\":GOTO 10\nRUN\n" -t '6000:\e\e' \
			-s 6190:$(BUILD)/smoke-mode$$md.ram -s 6190:$(BUILD)/smoke-mode$$md.ppm 2>/dev/null || \
			{ echo "MODE $$md: crashed"; exit 1; }; \
		python3 tools/nexemu/l2check.py $(BUILD)/smoke-mode$$md.ram $(BUILD)/locobasic.sym || exit 1; \
	done
	python3 tools/nexemu/ppm2png.py $(BUILD)/smoke-*.ppm
	python3 tests/tools/test_cpcfiles.py
	$(MAKE) basic-tests

# BASIC test programs (tests/basic): typed in, run, checked (tools/nexemu/runbas.py)
RUNBAS := python3 tools/nexemu/runbas.py --emu $(BUILD)/nexemu --nex $(BUILD)/locobasic.nex
.PHONY: basic-tests
basic-tests: all emu
	for md in 0 1 2; do \
		$(RUNBAS) --pre md=$$md --flash 1 --out $(BUILD)/test-gfx$$md tests/basic/gfx.bas || exit 1; \
	done
	$(RUNBAS) --emu-arg=-R --settle 12 --out $(BUILD)/test-poke tests/basic/poke.bas
	$(RUNBAS) --no-l2 --timed --out $(BUILD)/test-time tests/basic/time.bas
	# CPC periods x 7/4 rounded (Next AY 1.75MHz): scale 478..239 -> 837 746
	# 663 627 558 497 443 418, envelope 2000 -> 3500, noise 10 -> 18, tone
	# envelope 300 +2 per step -> 525 529 532 536 539 543
	$(RUNBAS) --no-l2 --out $(BUILD)/test-sound tests/basic/sound.bas --ay \
		0=69,1=3,0=234,1=2,0=151,0=115,0=46,0=241,1=1,0=187,0=162,8=12,11=172,12=13,13=137,9=16,6=18,4=13,5=2,4=17,4=20,4=24,4=27,4=31,10=15
	# E 379 -> 663 on A, 758 -> 1327 on C
	$(RUNBAS) --no-l2 --out $(BUILD)/test-tune tests/basic/tune.bas --ay 0=151,1=2,4=47,5=5
	# SD card (nexemu -H: esxDOS calls on a host folder)
	python3 tools/nexemu/sdfixtures.py $(BUILD)/sdtest
	$(RUNBAS) --emu-arg=-H --emu-arg=$(BUILD)/sdtest --out $(BUILD)/test-disc tests/basic/disc.bas
	# no /LOCOBASIC: the DOS stays in the .NEX's folder
	python3 tools/nexemu/sdfixtures.py --home $(BUILD)/hometest
	$(RUNBAS) --emu-arg=-H --emu-arg=$(BUILD)/hometest --emu-arg=-c --emu-arg=/APPS/LOCO/ \
		--out $(BUILD)/test-home tests/basic/home.bas
	$(MAKE) example-tests

# The examples, as make sd packs them: each is RUN from a copy of the SD
# folder (so the DOS starts in /LOCOBASIC), runs for a while (with keys typed
# for the ones that wait for them), then BREAK; it must not have stopped
# with a BASIC error, and must have printed its last line.
EXRUN := $(RUNBAS) --emu-arg=-H --emu-arg=$(BUILD)/extest
.PHONY: example-tests
example-tests: sd emu
	rm -rf build/extest
	mkdir -p $(BUILD)/extest
	cp -R $(SD) $(BUILD)/extest/
	for x in TEXT GRAPHICS SOUND TUNE MATHS; do \
		$(EXRUN) --file EXAMPLES/$$x --run 4000 --out $(BUILD)/ex-$$x --expect "End of $$x.BAS" || exit 1; \
	done
	$(EXRUN) --file EXAMPLES/KEYS --run 1200 --out $(BUILD)/ex-KEYS --expect "End of KEYS.BAS" \
		--type '100:ab\n' --type '300:\n' --type '500:x y\n' --type '700:\I1\I\n'
	$(EXRUN) --file EXAMPLES/EVENTS --run 2000 --out $(BUILD)/ex-EVENTS --expect "End of EVENTS.BAS" \
		--type '300:\e'
	# FILES handles a 'not found' (ERR 32) itself
	$(EXRUN) --file EXAMPLES/FILES --run 1500 --out $(BUILD)/ex-FILES --expect "End of FILES.BAS" --allow-err 32
	# MENU: choose 4 (TUNE), which CHAINs back to MENU at its end
	$(EXRUN) --file EXAMPLES/MENU --run 1500 --out $(BUILD)/ex-MENU --expect "Press 1 to 8" --type '150:4'

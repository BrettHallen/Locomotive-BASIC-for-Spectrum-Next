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

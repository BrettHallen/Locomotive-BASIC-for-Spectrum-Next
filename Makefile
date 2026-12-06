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
	# NMI button held = CPC function keypad: f0, f9, f. and small ENTER
	$(BUILD)/nexemu $(BUILD)/locobasic.nex -f 900 \
		-t '160:KEY 0,"PRINT 42"+CHR$$(13)\nKEY 9,"PRINT 9*9"+CHR$$(13)\nKEY 10,"PRINT 1.5"+CHR$$(13)\n\N0\N\N9\N\Nm\NPRINT 77\N\n\N' \
		-s 890:$(BUILD)/smoke-fkeys.ppm
	python3 tools/nexemu/ppm2png.py $(BUILD)/smoke-*.ppm

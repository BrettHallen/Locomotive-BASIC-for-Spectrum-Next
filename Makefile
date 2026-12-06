SJASMPLUS ?= $(shell command -v sjasmplus 2>/dev/null || echo $(HOME)/tools/sjasmplus/sjasmplus)
BUILD     := build

.PHONY: all clean

all: $(BUILD)/locobasic.nex

$(BUILD)/locobasic.nex: src/main.asm $(wildcard src/*.asm) | $(BUILD)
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

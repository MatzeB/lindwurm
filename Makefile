.DEFAULT_GOAL := generated

PYTHON ?= python3
# The LLVM TableGen dump the tables come from: built by the Nix flake into
# build/gen, or any dump named by LLPARSE_X86_JSON. Files in the Nix store all
# carry the 1970 timestamp, so a stamp records when the flake was built.
ifneq ($(strip $(LLPARSE_X86_JSON)),)
X86_JSON := $(LLPARSE_X86_JSON)
X86_DUMP := $(X86_JSON)
else
X86_JSON := build/gen/x86.json
X86_DUMP := build/x86-tables.stamp
endif

GENERATED := x86/gen/registers.py x86/gen/instructions.py x86/gen/features.py \
	asm2mir/gen/table.json

.PHONY: generated
generated: $(GENERATED)
	@:

ifneq ($(strip $(LLPARSE_X86_JSON)),)
$(X86_JSON):
	@echo "missing LLVM TableGen dump: $(X86_JSON)" >&2
	@false
else
build/x86-tables.stamp: flake.nix flake.lock
	@command -v nix > /dev/null || { \
	  echo "nix is needed to build the LLVM TableGen dump (x86/llvmtables/README);" >&2; \
	  echo "or set LLPARSE_X86_JSON to an existing dump" >&2; \
	  exit 1; }
	mkdir -p build
	nix build .#x86-tables --out-link build/gen
	touch $@
endif

build/registers.json: $(X86_DUMP) x86/llvmtables/filter.py Makefile
	mkdir -p build
	$(PYTHON) -m x86.llvmtables.filter Register RegisterClass SubRegIndex RegisterTuples < $(X86_JSON) > $@.tmp
	mv $@.tmp $@

build/instructions.json: $(X86_DUMP) x86/llvmtables/filter.py Makefile
	mkdir -p build
	$(PYTHON) -m x86.llvmtables.filter Instruction X86Inst Register RegisterClass RegisterOperand SubRegIndex RegisterTuples < $(X86_JSON) > $@.tmp
	mv $@.tmp $@

build/features.json: $(X86_DUMP) x86/llvmtables/filter.py Makefile
	mkdir -p build
	$(PYTHON) -m x86.llvmtables.filter SubtargetFeature Processor < $(X86_JSON) > $@.tmp
	mv $@.tmp $@

x86/gen/features.py: build/features.json x86/llvmtables/make_feature_defs.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m x86.llvmtables.make_feature_defs < $< > $@.tmp
	mv $@.tmp $@

x86/gen/registers.py: build/registers.json x86/llvmtables/make_register_defs.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m x86.llvmtables.make_register_defs < $< > $@.tmp
	mv $@.tmp $@

x86/gen/instructions.py: build/instructions.json x86/llvmtables/make_instruction_defs.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m x86.llvmtables.make_instruction_defs < $< > $@.tmp
	mv $@.tmp $@

asm2mir/gen/table.json: build/instructions.json asm2mir/generate.py x86/llvmtables/make_instruction_defs.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m asm2mir.generate < $< > $@.tmp
	mv $@.tmp $@

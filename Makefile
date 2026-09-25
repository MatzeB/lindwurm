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

GENERATED := x86/registers.py x86/instructions.py x86/features.py asm2mir/table.json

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

registers.json: $(X86_DUMP) x86/llvmtables/filter.py Makefile
	$(PYTHON) -m x86.llvmtables.filter Register RegisterClass SubRegIndex RegisterTuples < $(X86_JSON) > $@.tmp
	mv $@.tmp $@

instructions.json: $(X86_DUMP) x86/llvmtables/filter.py Makefile
	$(PYTHON) -m x86.llvmtables.filter Instruction X86Inst Register RegisterClass SubRegIndex RegisterTuples < $(X86_JSON) > $@.tmp
	mv $@.tmp $@

features.json: $(X86_DUMP) x86/llvmtables/filter.py Makefile
	$(PYTHON) -m x86.llvmtables.filter SubtargetFeature Processor < $(X86_JSON) > $@.tmp
	mv $@.tmp $@

x86/features.py: features.json x86/llvmtables/make_feature_defs.py Makefile
	$(PYTHON) -m x86.llvmtables.make_feature_defs < $< > $@.tmp
	mv $@.tmp $@

x86/registers.py: registers.json x86/llvmtables/make_register_defs.py Makefile
	$(PYTHON) -m x86.llvmtables.make_register_defs < $< > $@.tmp
	mv $@.tmp $@

x86/instructions.py: instructions.json x86/llvmtables/make_instruction_defs.py Makefile
	$(PYTHON) -m x86.llvmtables.make_instruction_defs < $< > $@.tmp
	mv $@.tmp $@

asm2mir/table.json: instructions.json asm2mir/generate.py x86/llvmtables/make_instruction_defs.py Makefile
	$(PYTHON) -m asm2mir.generate < $< > $@.tmp
	mv $@.tmp $@

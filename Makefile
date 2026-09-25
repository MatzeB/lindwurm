.DEFAULT_GOAL := generated

PYTHON ?= python3
ifneq ($(strip $(LLPARSE_X86_JSON)),)
X86_JSON ?= $(LLPARSE_X86_JSON)
else
X86_JSON ?= x86.json
endif

GENERATED := x86/registers.py x86/instructions.py x86/features.py asm2mir/table.json

.PHONY: generated
generated: $(GENERATED)
	@:

$(X86_JSON):
	@echo "missing LLVM TableGen dump: $(X86_JSON)" >&2
	@echo "set LLPARSE_X86_JSON or follow x86/llvmtables/README" >&2
	@false

registers.json: $(X86_JSON) x86/llvmtables/filter.py Makefile
	$(PYTHON) -m x86.llvmtables.filter Register RegisterClass SubRegIndex RegisterTuples < $< > $@.tmp
	mv $@.tmp $@

instructions.json: $(X86_JSON) x86/llvmtables/filter.py Makefile
	$(PYTHON) -m x86.llvmtables.filter Instruction X86Inst Register RegisterClass SubRegIndex RegisterTuples < $< > $@.tmp
	mv $@.tmp $@

features.json: $(X86_JSON) x86/llvmtables/filter.py Makefile
	$(PYTHON) -m x86.llvmtables.filter SubtargetFeature Processor < $< > $@.tmp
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

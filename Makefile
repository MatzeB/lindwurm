.DEFAULT_GOAL := generated

PYTHON ?= python3
# The LLVM TableGen dump the tables come from: the Nix flake's tablegen
# package, built into build/gen, or any dump named by LLPARSE_X86_JSON. Files
# in the Nix store all carry the 1970 timestamp, so a stamp records when the
# flake was built. The flake's other packages, bench.py's compilers and
# DynamoRIO (doc/bench.md), are never built here; a change of flake.nix or
# flake.lock for them renews the stamp, but the dump keeps its store path.
# Beside it, the instruction descriptions of `llvm-tblgen -gen-instr-info`,
# by default X86GenInstrInfo.inc next to a given dump.
ifneq ($(strip $(LLPARSE_X86_JSON)),)
X86_JSON := $(LLPARSE_X86_JSON)
X86_DUMP := $(X86_JSON)
X86_INSTR_INFO ?= $(or $(LLPARSE_X86_INSTR_INFO),$(dir $(X86_JSON))X86GenInstrInfo.inc)
else
X86_JSON := build/gen/x86.json
X86_DUMP := build/x86-tables.stamp
X86_INSTR_INFO := build/gen/X86GenInstrInfo.inc
endif

# What the generators write is formatted as `ruff format` formats the tree,
# by the same ruff as scripts/lint.sh, so formatting never changes it.
RUFF ?= uv run ruff
# Format the generator output $@.tmp into $@.
FORMAT_GENERATED = $(RUFF) format --no-force-exclude --stdin-filename $@ - < $@.tmp > $@.fmt && rm $@.tmp && mv $@.fmt $@

GENERATED := x86/gen/registers.py x86/gen/instructions.py x86/gen/features.py \
	asm2mir/gen/table.json llvm_ir/gen/intrinsics.py

.PHONY: generated
generated: $(GENERATED)
	@:

ifneq ($(strip $(LLPARSE_X86_JSON)),)
$(X86_JSON):
	@echo "missing LLVM TableGen dump: $(X86_JSON)" >&2
	@false
$(X86_INSTR_INFO):
	@echo "missing llvm-tblgen -gen-instr-info output: $(X86_INSTR_INFO)" >&2
	@echo "(the flake builds it beside x86.json; or set LLPARSE_X86_INSTR_INFO)" >&2
	@false
else
build/x86-tables.stamp: flake.nix flake.lock
	@command -v nix > /dev/null || { \
	  echo "nix is needed to build the LLVM TableGen dump (x86/llvmtables/README);" >&2; \
	  echo "or set LLPARSE_X86_JSON to an existing dump" >&2; \
	  exit 1; }
	mkdir -p build
	nix build .#tablegen --out-link build/gen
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

build/instruction_flags.json: $(X86_DUMP) $(X86_INSTR_INFO) x86/llvmtables/instruction_flags.py Makefile
	mkdir -p build
	$(PYTHON) -m x86.llvmtables.instruction_flags < $(X86_INSTR_INFO) > $@.tmp
	mv $@.tmp $@

build/features.json: $(X86_DUMP) x86/llvmtables/filter.py Makefile
	mkdir -p build
	$(PYTHON) -m x86.llvmtables.filter SubtargetFeature Processor WriteRes ProcResourceKind < $(X86_JSON) > $@.tmp
	mv $@.tmp $@

build/intrinsics.json: $(X86_DUMP) x86/llvmtables/filter.py Makefile
	mkdir -p build
	$(PYTHON) -m x86.llvmtables.filter Intrinsic IntrinsicProperty TypeInfoGen IntrinsicMemoryLocation < $(X86_JSON) > $@.tmp
	mv $@.tmp $@

llvm_ir/gen/intrinsics.py: build/intrinsics.json x86/llvmtables/make_intrinsic_defs.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m x86.llvmtables.make_intrinsic_defs < $< > $@.tmp
	$(FORMAT_GENERATED)

x86/gen/features.py: build/features.json x86/llvmtables/make_feature_defs.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m x86.llvmtables.make_feature_defs < $< > $@.tmp
	$(FORMAT_GENERATED)

x86/gen/registers.py: build/registers.json x86/llvmtables/make_register_defs.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m x86.llvmtables.make_register_defs < $< > $@.tmp
	$(FORMAT_GENERATED)

x86/gen/instructions.py: build/instructions.json build/instruction_flags.json x86/llvmtables/make_instruction_defs.py x86/llvmtables/instruction_groups.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m x86.llvmtables.make_instruction_defs build/instruction_flags.json < $< > $@.tmp
	$(FORMAT_GENERATED)

# Running asm2mir.generate imports the asm2mir package, which imports the
# generated x86 modules.
asm2mir/gen/table.json: build/instructions.json build/instruction_flags.json asm2mir/generate.py x86/llvmtables/make_instruction_defs.py \
		x86/gen/instructions.py x86/gen/registers.py x86/gen/features.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m asm2mir.generate build/instruction_flags.json < $< > $@.tmp
	mv $@.tmp $@

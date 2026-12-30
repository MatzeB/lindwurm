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

ifneq ($(strip $(LLPARSE_AARCH64_JSON)),)
AARCH64_JSON := $(LLPARSE_AARCH64_JSON)
AARCH64_DUMP := $(AARCH64_JSON)
AARCH64_INSTR_INFO := $(or $(LLPARSE_AARCH64_INSTR_INFO),$(dir $(AARCH64_JSON))AArch64GenInstrInfo.inc)
else
AARCH64_JSON := build/aarch64/gen/aarch64.json
AARCH64_DUMP := build/aarch64-tables.stamp
AARCH64_INSTR_INFO := build/aarch64/gen/AArch64GenInstrInfo.inc
endif

# What the generators write is formatted as `ruff format` formats the tree,
# by the same ruff as scripts/lint.sh, so formatting never changes it.
RUFF ?= uv run ruff
# Format the generator output $@.tmp into $@.
FORMAT_GENERATED = $(RUFF) format --no-force-exclude --stdin-filename $@ - < $@.tmp > $@.fmt && rm $@.tmp && mv $@.fmt $@

GENERATED := x86/gen/registers.py x86/gen/instructions.py x86/gen/features.py \
	asm2mir/gen/table.json llvm_ir/gen/intrinsics.py

.PHONY: generated generated-x86 generated-aarch64 tables-aarch64
generated: generated-x86 generated-aarch64
generated-x86: $(GENERATED)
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

$(X86_INSTR_INFO): | build/x86-tables.stamp
endif

ifeq ($(strip $(LLPARSE_AARCH64_JSON)),)
build/aarch64-tables.stamp: flake.nix flake.lock
	mkdir -p build/aarch64
	nix build .#tablegen-aarch64 --out-link build/aarch64/gen
	touch $@

$(AARCH64_INSTR_INFO): | build/aarch64-tables.stamp
endif

RECORDS := registers.json instructions.json features.json intrinsics.json
X86_RECORDS := $(addprefix build/,$(RECORDS))
AARCH64_RECORDS := $(addprefix build/aarch64/,$(RECORDS))
tables-aarch64: $(AARCH64_RECORDS) build/aarch64/instruction_flags.json

$(X86_RECORDS): JSON := $(X86_JSON)
$(X86_RECORDS): $(X86_DUMP)
$(AARCH64_RECORDS): JSON := $(AARCH64_JSON)
$(AARCH64_RECORDS): $(AARCH64_DUMP)

build/registers.json build/aarch64/registers.json: llvmtables/filter.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m llvmtables.filter Register RegisterClass SubRegIndex RegisterTuples < $(JSON) > $@.tmp
	mv $@.tmp $@

build/instructions.json: CLASSES := X86Inst
build/aarch64/instructions.json: CLASSES := AArch64Inst Operand
build/instructions.json build/aarch64/instructions.json: llvmtables/filter.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m llvmtables.filter Instruction $(CLASSES) Register RegisterClass RegisterOperand SubRegIndex RegisterTuples < $(JSON) > $@.tmp
	mv $@.tmp $@

build/instruction_flags.json: INFO := $(X86_INSTR_INFO)
build/aarch64/instruction_flags.json: INFO := $(AARCH64_INSTR_INFO)
build/instruction_flags.json: $(X86_INSTR_INFO) $(X86_DUMP)
build/aarch64/instruction_flags.json: $(AARCH64_INSTR_INFO) $(AARCH64_DUMP)
build/instruction_flags.json build/aarch64/instruction_flags.json: llvmtables/instruction_flags.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m llvmtables.instruction_flags < $(INFO) > $@.tmp
	mv $@.tmp $@

build/features.json build/aarch64/features.json: llvmtables/filter.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m llvmtables.filter SubtargetFeature Processor WriteRes ProcResourceKind < $(JSON) > $@.tmp
	mv $@.tmp $@

build/intrinsics.json build/aarch64/intrinsics.json: llvmtables/filter.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m llvmtables.filter Intrinsic IntrinsicProperty TypeInfoGen IntrinsicMemoryLocation < $(JSON) > $@.tmp
	mv $@.tmp $@

llvm_ir/gen/intrinsics.py: build/intrinsics.json x86/llvmtables/make_intrinsic_defs.py \
		llvmtables/__init__.py llvmtables/intrinsics.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m x86.llvmtables.make_intrinsic_defs < $< > $@.tmp
	$(FORMAT_GENERATED)

x86/gen/features.py: build/features.json x86/llvmtables/make_feature_defs.py \
		llvmtables/__init__.py llvmtables/features.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m x86.llvmtables.make_feature_defs < $< > $@.tmp
	$(FORMAT_GENERATED)

x86/gen/registers.py: build/registers.json llvmtables/registers.py x86/llvmtables/make_register_defs.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m x86.llvmtables.make_register_defs < $< > $@.tmp
	$(FORMAT_GENERATED)

x86/gen/instructions.py: build/instructions.json llvmtables/instructions.py llvmtables/property_layouts.py build/instruction_flags.json x86/llvmtables/make_instruction_defs.py x86/llvmtables/instruction_groups.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m x86.llvmtables.make_instruction_defs build/instruction_flags.json < $< > $@.tmp
	$(FORMAT_GENERATED)

# Running asm2mir.generate imports the asm2mir package, which imports the
# generated x86 modules.
asm2mir/gen/table.json: build/instructions.json build/instruction_flags.json llvmtables/property_layouts.py asm2mir/generate.py x86/llvmtables/make_instruction_defs.py \
		x86/gen/instructions.py x86/gen/registers.py x86/gen/features.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m asm2mir.generate build/instruction_flags.json < $< > $@.tmp
	mv $@.tmp $@

generated-aarch64: aarch64/gen/registers.py aarch64/gen/features.py aarch64/gen/instructions.py
	@:

aarch64/gen/registers.py: build/aarch64/registers.json llvmtables/registers.py
aarch64/gen/features.py: build/aarch64/features.json llvmtables/features.py
aarch64/gen/instructions.py: build/aarch64/instructions.json build/aarch64/instruction_flags.json \
		llvmtables/instructions.py llvmtables/property_layouts.py llvmtables/instruction_flags.py aarch64/llvmtables/make_register_defs.py
aarch64/gen/registers.py aarch64/gen/features.py aarch64/gen/instructions.py: aarch64/gen/%s.py: \
		aarch64/llvmtables/make_%_defs.py llvmtables/__init__.py Makefile
	mkdir -p $(@D)
	$(PYTHON) -m aarch64.llvmtables.make_$*_defs $(filter %instruction_flags.json,$^) < build/aarch64/$*s.json > $@.tmp
	$(FORMAT_GENERATED)

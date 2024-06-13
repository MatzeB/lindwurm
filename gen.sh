#!/bin/bash
set -Eeux -o pipefail

if test ! -e registers.json -o x86.json -nt registers.json ; then
    python3 -m x86.llvmtables.filter Register RegisterClass SubRegIndex RegisterTuples < x86.json > registers.json.tmp
    mv registers.json.tmp registers.json
fi

python3 -m x86.llvmtables.make_register_defs < registers.json > x86/registers.py

if test ! -e instructions.json -o x86.json -nt instructions.json ; then
    python3 -m x86.llvmtables.filter Instruction X86Inst Register RegisterClass SubRegIndex RegisterTuples < x86.json > instructions.json.tmp
    mv instructions.json.tmp instructions.json
fi

#python3 -m x86.llvmtables.make_instruction_defs < instructions.json > x86/instructions.py
python3 -m x86.llvmtables.make_instruction_defs2 < instructions.json > x86/instructions.py

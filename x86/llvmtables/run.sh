#!/bin/bash
set -Eeux -o pipefail
if test ! -e registers.json -o x86.json -nt registers.json ; then
    ./filter.py x86.json Register RegisterClass SubRegIndex RegisterTuples > registers.json.tmp
    mv registers.json.tmp registers.json
fi

./make_register_defs.py < registers.json > ../registers.py

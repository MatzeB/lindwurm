#!/bin/sh
llc -O3 -tail-dup-placement=0 -relocation-model=pic -o - "$@"

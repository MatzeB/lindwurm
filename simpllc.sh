#!/bin/sh
llc -tail-dup-placement=0 -relocation-model=pic -o - "$@"

#!/bin/sh
llc -tail-dup-placement=0 -o - "$@"

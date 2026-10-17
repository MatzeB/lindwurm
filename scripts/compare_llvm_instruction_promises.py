#!/usr/bin/env python3
"""Compare native promise weakening with the real LLVM Instruction helpers.

Requires a shared LLVM library exporting its C API and Itanium C++ member
symbols (as in the Nix LLVM builds). No LLVM headers or code generation needed.
Both results are parsed/verified/printed by LLVM to normalize metadata numbering
and omit unreferenced metadata definitions before exact comparison.
"""
from __future__ import annotations

import argparse
import ctypes as c
import difflib
import subprocess
from pathlib import Path


class ArrayRef(c.Structure):
    _fields_ = [("data", c.POINTER(c.c_uint)), ("length", c.c_size_t)]


class LLVM:
    def __init__(self, path: Path):
        self.library = c.CDLL(str(path.resolve(strict=True)))
        self.context = self.bind("LLVMContextCreate", c.c_void_p, [])
        self.dispose_context = self.bind("LLVMContextDispose", None, [c.c_void_p])
        self.buffer = self.bind("LLVMCreateMemoryBufferWithMemoryRangeCopy", c.c_void_p, [c.c_char_p, c.c_size_t, c.c_char_p])
        self.parse = self.bind("LLVMParseIRInContext", c.c_int, [c.c_void_p, c.c_void_p, c.POINTER(c.c_void_p), c.POINTER(c.c_void_p)])
        self.verify = self.bind("LLVMVerifyModule", c.c_int, [c.c_void_p, c.c_int, c.POINTER(c.c_void_p)])
        self.print_module = self.bind("LLVMPrintModuleToString", c.c_void_p, [c.c_void_p])
        self.dispose_message = self.bind("LLVMDisposeMessage", None, [c.c_void_p])
        self.dispose_module = self.bind("LLVMDisposeModule", None, [c.c_void_p])
        self.first_function = self.bind("LLVMGetFirstFunction", c.c_void_p, [c.c_void_p])
        self.next_function = self.bind("LLVMGetNextFunction", c.c_void_p, [c.c_void_p])
        self.first_block = self.bind("LLVMGetFirstBasicBlock", c.c_void_p, [c.c_void_p])
        self.next_block = self.bind("LLVMGetNextBasicBlock", c.c_void_p, [c.c_void_p])
        self.first_instruction = self.bind("LLVMGetFirstInstruction", c.c_void_p, [c.c_void_p])
        self.next_instruction = self.bind("LLVMGetNextInstruction", c.c_void_p, [c.c_void_p])
        self.poison_flags = self.bind("_ZN4llvm11Instruction25dropPoisonGeneratingFlagsEv", None, [c.c_void_p])
        self.poison_metadata = self.bind("_ZN4llvm11Instruction28dropPoisonGeneratingMetadataEv", None, [c.c_void_p])
        self.ub = self.bind("_ZN4llvm11Instruction30dropUBImplyingAttrsAndMetadataEv", None, [c.c_void_p])
        self.unknown = self.bind("_ZN4llvm11Instruction37dropUBImplyingAttrsAndUnknownMetadataENS_8ArrayRefIjEE", None, [c.c_void_p, ArrayRef])

    def bind(self, name, result, arguments):
        function = getattr(self.library, name)
        function.restype = result
        function.argtypes = arguments
        return function

    def message(self, pointer):
        if not pointer:
            return ""
        result = c.string_at(pointer).decode()
        self.dispose_message(pointer)
        return result

    def canonical(self, source: str, mode: str | None = None) -> str:
        context = self.context()
        module = c.c_void_p()
        error = c.c_void_p()
        try:
            data = source.encode()
            buffer = self.buffer(data, len(data), b"comparison")
            if self.parse(context, buffer, c.byref(module), c.byref(error)):
                raise ValueError(self.message(error))
            if mode:
                function = self.first_function(module)
                while function:
                    block = self.first_block(function)
                    while block:
                        instruction = self.first_instruction(block)
                        while instruction:
                            if mode in ("poison", "poison-metadata"):
                                if mode == "poison":
                                    self.poison_flags(instruction)
                                self.poison_metadata(instruction)
                            elif mode == "ub":
                                self.ub(instruction)
                            elif mode == "unknown":
                                self.unknown(instruction, ArrayRef())
                            else:
                                raise ValueError(mode)
                            instruction = self.next_instruction(instruction)
                        block = self.next_block(block)
                    function = self.next_function(function)
            if self.verify(module, 2, c.byref(error)):
                raise ValueError(self.message(error))
            # A successful verifier may also return an allocated diagnostic.
            self.message(error)
            return self.message(self.print_module(module))
        finally:
            if module:
                self.dispose_module(module)
            self.dispose_context(context)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--llvm-library", required=True, type=Path)
    parser.add_argument("--rust-binary", required=True, type=Path)
    parser.add_argument("paths", nargs="+", type=Path)
    args = parser.parse_args()
    llvm = LLVM(args.llvm_library)
    binary = args.rust_binary.resolve(strict=True)
    total = failures = 0
    for path in args.paths:
        source = path.read_text()
        for mode in ["poison-metadata", "poison", "ub", "unknown"]:
            total += 1
            expected = llvm.canonical(source, mode)
            result = subprocess.run([str(binary), mode, str(path)], capture_output=True, text=True, timeout=30)
            actual = llvm.canonical(result.stdout) if result.returncode == 0 else result.stderr
            if actual != expected:
                failures += 1
                print(f"mismatch: {path} {mode}")
                print("".join(difflib.unified_diff(expected.splitlines(True), actual.splitlines(True), fromfile="LLVM", tofile="Rust")))
    version = [c.c_uint(), c.c_uint(), c.c_uint()]
    llvm.bind("LLVMGetVersion", None, [c.POINTER(c.c_uint)] * 3)(*(c.byref(v) for v in version))
    print("LLVM " + ".".join(str(v.value) for v in version))
    print(f"matching promise weakening: {total - failures}/{total}")
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())

#!/usr/bin/env python3
"""Compare all generated schemas with constructors in the compiled LLVM library.

Requires an LLVM shared library exporting Itanium C++ symbols as in Nix builds.
Calls Intrinsic::getAttributes directly with placeholder types, without parsing
or verifying IR. AttributeList/AttributeSet are trivial one-pointer handles;
attribute iterator elements are trivial one-pointer Attribute handles.
"""
from __future__ import annotations
import argparse
import ctypes as c
from pathlib import Path
import subprocess

class Handle(c.Structure):
    _fields_ = [("pointer", c.c_void_p)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--llvm-library", type=Path, required=True)
    parser.add_argument("--rust-binary", type=Path, required=True)
    parser.add_argument("--bits", type=int, default=64, help="Placeholder integer width for type-dependent ranges")
    args = parser.parse_args()
    schemas = {}
    overloads = {}
    for line in subprocess.check_output([str(args.rust_binary.resolve(strict=True)), str(args.bits)], text=True).splitlines():
        fields = line.split("\t")
        if fields[0] == "F":
            name = fields[1]
            overloads[name] = fields[2] == "true"
            schemas[name] = {}
        else:
            _, index, kind, value = fields
            schemas[name].setdefault(int(index), set()).add((kind, value))
    lib = c.CDLL(str(args.llvm_library.resolve(strict=True)))

    def bind(name, result, arguments):
        f = getattr(lib, name)
        f.restype, f.argtypes = result, arguments
        return f

    context_create = bind("LLVMContextCreate", c.c_void_p, [])
    context_dispose = bind("LLVMContextDispose", None, [c.c_void_p])
    int_type = bind("LLVMIntTypeInContext", c.c_void_p, [c.c_void_p, c.c_uint])
    function_type = bind("LLVMFunctionType", c.c_void_p, [c.c_void_p, c.POINTER(c.c_void_p), c.c_uint, c.c_int])
    intrinsic_id = bind("LLVMLookupIntrinsicID", c.c_uint, [c.c_char_p, c.c_size_t])
    is_overloaded = bind("LLVMIntrinsicIsOverloaded", c.c_int, [c.c_uint])
    get_list = bind("_ZN4llvm9Intrinsic13getAttributesERNS_11LLVMContextEjPNS_12FunctionTypeE", Handle, [c.c_void_p, c.c_uint, c.c_void_p])
    get_set = bind("_ZNK4llvm13AttributeList13getAttributesEj", Handle, [c.POINTER(Handle), c.c_uint])
    count_attrs = bind("_ZNK4llvm12AttributeSet16getNumAttributesEv", c.c_uint, [c.POINTER(Handle)])
    begin_attrs = bind("_ZNK4llvm12AttributeSet5beginEv", c.POINTER(c.c_void_p), [c.POINTER(Handle)])
    kind_id = bind("LLVMGetEnumAttributeKindForName", c.c_uint, [c.c_char_p, c.c_size_t])
    create_enum = bind("LLVMCreateEnumAttribute", c.c_void_p, [c.c_void_p, c.c_uint, c.c_uint64])
    create_range = bind("LLVMCreateConstantRangeAttribute", c.c_void_p, [c.c_void_p, c.c_uint, c.c_uint, c.POINTER(c.c_uint64), c.POINTER(c.c_uint64)])
    kinds = {kind for schema in schemas.values() for attrs in schema.values() for kind, _ in attrs}
    kind_ids = {kind: kind_id(kind.encode(), len(kind)) for kind in kinds}
    assert all(kind_ids.values()), "LLVM library lacks a generated attribute kind"
    # Include all generated positions plus spare positions to detect extras.
    max_index = max(index for schema in schemas.values() for index in schema if index != 0xFFFFFFFF)
    indices = [0xFFFFFFFF, *range(max_index + 3)]
    context = context_create()
    failures = 0
    try:
        # Supply every queried slot with an integer type. The constructor's
        # schema only uses scalar widths, not validity of the whole prototype.
        integer = int_type(context, args.bits)
        parameters = (c.c_void_p * (max_index + 3))(*([integer] * (max_index + 3)))
        ty = function_type(integer, parameters, len(parameters), 0)
        reverse_attributes = {}

        def expected_attribute(kind, value):
            if kind == "range":
                width, lower, upper = map(int, value.split(":"))
                count = (width + 63) // 64
                def words(bound):
                    bound %= 1 << width
                    return (c.c_uint64 * count)(*[(bound >> (64*i)) & ((1 << 64)-1) for i in range(count)])
                attr = create_range(context, kind_ids[kind], width, words(lower), words(upper))
            else:
                attr = create_enum(context, kind_ids[kind], int(value))
            reverse_attributes[attr] = (kind, value)
            return attr

        for name, expected in schemas.items():
            identifier = intrinsic_id(name.encode(), len(name))
            if not identifier:
                failures += 1
                print(f"NOT RECOGNIZED: {name}")
                continue
            if bool(is_overloaded(identifier)) != overloads[name]:
                failures += 1
                print(f"OVERLOAD MISMATCH: {name}")
            expected_refs = {index: {expected_attribute(kind, value) for kind, value in attrs}
                             for index, attrs in expected.items()}
            actual = {}
            attribute_list = get_list(context, identifier, ty)
            for index in indices:
                attribute_set = get_set(c.byref(attribute_list), index)
                count = count_attrs(c.byref(attribute_set))
                if not count:
                    continue
                attrs = begin_attrs(c.byref(attribute_set))
                actual[index] = {attrs[i] for i in range(count)}
            # Attribute instances are interned by this LLVM context. Reference
            # equality also checks capture info and range payloads for which
            # the C API does not provide general getters.
            if actual != expected_refs:
                failures += 1
                readable = {i: {reverse_attributes.get(a, ("unknown attribute", str(a))) for a in attrs} for i, attrs in actual.items()}
                print(f"MISMATCH {name}\n native={expected}\n LLVM={readable}")
    finally:
        context_dispose(context)
    print(f"compared {len(schemas)} families at i{args.bits} through attribute index {indices[-1]}: {failures} failures")
    return int(failures != 0)


if __name__ == "__main__":
    raise SystemExit(main())

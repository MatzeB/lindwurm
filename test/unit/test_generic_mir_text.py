"""Generic MIR text retains typed values and semantic operation attributes."""

from __future__ import annotations

from io import StringIO

import pytest

from ir.ir import Operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import LegalizedScalarType, LLVMValueType
from isel.generic_print import _format_value
from isel.legalize import legalize_scalar_operations, legalize_scalar_types
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import FLAG_NSW, AtomicOrdering, Predicate, TailCallKind
from llvm_ir.types import IntegerType, PointerType
from llvm_parse.parser import parse
from mir.mifunction import MIFunction, get_value_name
from mir.verify import MIVerifyContext, check_function
from mir_parse.parse import ParseError
from mir_print.print import print_function
from test.mir.fixtures import parse_generic_attribute, parse_mir_fragment
from test.mir.fixtures import transfer_to_mir as llvm2mir
from x86.gen.registers import R_RDI, X86SubReg
from x86.isel.abi_phases import materialize_x86_abi, plan_x86_abi
from x86.isel.legalize import X86_SCALAR_LEGALIZATION
from x86.print import print_context


def _text(function: MIFunction) -> str:
    output = StringIO()
    print_function(print_context(output), function)
    return output.getvalue()


def _roundtrip(function: MIFunction) -> MIFunction:
    text = _text(function)
    (parsed,) = parse_mir_fragment(StringIO(text))
    assert _text(parsed) == text
    ctx = MIVerifyContext()
    check_function(ctx, parsed)
    assert not ctx.errors
    return parsed


def _ops(function: MIFunction, name: object) -> list[Operation]:
    return [op for block in function for op in block if op.name is name]


def test_memory_flags_gep_and_constant_payloads() -> None:
    module = parse(
        StringIO("""
        define i32 @f(ptr %p, i32 %x) {
          %address = getelementptr inbounds i32, ptr %p, i32 %x
          %loaded = load atomic volatile i32, ptr %address acquire, align 4
          %sum = add nsw i32 %loaded, -7
          %test = icmp slt i32 %sum, 42
          %result = select i1 %test, i32 %sum, i32 %x
          store volatile i32 %result, ptr %p, align 8
          ret i32 %result
        }
    """)
    )
    assert module is not None
    function = _roundtrip(llvm2mir(module.functions[0]))
    (load,) = _ops(function, ops.I_Load)
    assert load.props(ops.MemoryAccessProperties).volatile is True
    assert load.props(ops.MemoryAccessProperties).align == 4
    assert load.props(ops.MemoryAccessProperties).ordering is AtomicOrdering.ACQUIRE
    assert _ops(function, ops.I_Store)[0].props(ops.MemoryAccessProperties).align == 8
    assert (
        _ops(function, ops.I_ICmp)[0].props(ops.CompareProperties).pred is Predicate.SLT
    )
    assert _ops(function, ops.I_Add)[0].props(ops.BinOpProperties).flags == FLAG_NSW
    gep = _ops(function, ops.I_GetElementPtr)[0]
    assert gep.props(ops.GetElementPtrProperties).inbounds is True
    assert gep.props(ops.GetElementPtrProperties).source_element_type == IntegerType(32)
    constants = [op.properties for op in _ops(function, ops.I_IConst)]
    assert sorted(
        c.value for c in constants if isinstance(c, ops.IConstProperties)
    ) == [
        -7,
        42,
    ]


def test_carrier_identity_and_abi_annotations() -> None:
    module = parse(
        StringIO("""
        declare signext i5 @callee(i5 signext)
        define signext i5 @f(i5 signext %x) {
          %result = call signext i5 @callee(i5 signext %x)
          ret i5 %result
        }
    """)
    )
    assert module is not None
    source = module.functions[1]
    function = llvm2mir(source)
    plan_x86_abi(function)
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    materialize_x86_abi(function)
    legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    parsed = _roundtrip(function)
    typ = parsed.entry().arguments[1].type
    assert isinstance(typ, LegalizedScalarType)
    assert typ.source_type == IntegerType(5) and typ.carrier_bits == 32
    assert typ.register_constraint is not None
    assert typ.register_constraint.register is R_RDI
    assert typ.abi_extension is not None and typ.abi_extension.extent_bits == 32
    call = _ops(parsed, ops.I_Call)[0]
    assert call.props(ops.CallProperties).function_type.return_type == IntegerType(5)
    assert call.props(ops.CallProperties).calling_convention == 0
    assert not call.props(ops.CallProperties).forwards_variadic_arguments
    assert call.props(ops.CallProperties).argument_attributes[0][0].name == "signext"
    # No width suffix was previously printed when the two widths matched.
    plain = parse_mir_fragment(
        StringIO("func @f {\n^entry(%x:llvm<i32>, %y:i32):\n}\n")
    )[0]
    x, y = plain.entry().arguments
    assert isinstance(x.type, LLVMValueType)
    assert isinstance(y.type, LegalizedScalarType)
    (constrained,) = parse_mir_fragment(
        StringIO("func @f {\n^entry(%x:i32[x.rax<sub_32bit>]):\n}\n")
    )
    constrained = _roundtrip(constrained)
    typ = constrained.entry().arguments[0].type
    assert isinstance(typ, LegalizedScalarType) and typ.register_constraint is not None
    assert typ.register_constraint.subregister_index is X86SubReg.sub_32bit


def test_float_bits_do_not_require_str_monkeypatches() -> None:
    module = parse(
        StringIO("""
        define double @"scheduled"(i1 %"true") {
        "frame":
          %"odd name" = select i1 %"true", double 0x8000000000000000,
              double 0x7FF8000000000042
          ret double %"odd name"
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    parsed = _roundtrip(function)
    assert parsed.name == "scheduled" and get_value_name(parsed.entry()) == "frame"
    constants = [
        g.float_constant_bits(op.results[0]) for op in _ops(parsed, ops.I_FConst)
    ]
    assert set(constants) == {
        0x8000000000000000,
        0x7FF8000000000042,
    }


def test_attribute_strings_roundtrip() -> None:
    value = 'true\n"quoted"\\text\t'
    assert parse_generic_attribute(_format_value(value)) == value


def test_symbol_properties_and_type_identity() -> None:
    module = parse(
        StringIO("""
        @"odd global" = internal constant i32 12
        define ptr @f() { ret ptr @"odd global" }
    """)
    )
    assert module is not None
    parsed = _roundtrip(llvm2mir(module.functions[0]))
    symbol = g.payload(_ops(parsed, ops.I_Global)[0].results[0])
    assert isinstance(symbol, GlobalValue)
    assert symbol.name == "odd global" and symbol.dso_local
    assert symbol.has_local_linkage()
    text = "func @f {\n^entry(%x:llvm<%T>, %y:llvm<%T>, %p:i64<ptr addrspace(3)>):\n}\n"
    first, second = parse_mir_fragment(StringIO(text + text))
    a, b, p = first.entry().arguments
    assert isinstance(a.type, LLVMValueType) and isinstance(b.type, LLVMValueType)
    assert a.type.llvm_type is b.type.llvm_type
    other = second.entry().arguments[0].type
    assert isinstance(other, LLVMValueType) and other.llvm_type is not a.type.llvm_type
    assert isinstance(p.type, LegalizedScalarType)
    assert p.type.source_type == PointerType(3)


def test_llvm_types_are_marked_and_bare_integers_are_carriers() -> None:
    text = (
        "func @f {\n"
        '  ^entry(%a:i32, %b:i32<i32>, %c:llvm<i32>, %d:llvm<"i32 (i64)">):\n'
        "}\n"
    )
    (function,) = parse_mir_fragment(StringIO(text))
    a, b, c, d = function.entry().arguments
    assert a.type == b.type == LegalizedScalarType(IntegerType(32), 32)
    assert isinstance(c.type, LLVMValueType) and c.type.llvm_type == IntegerType(32)
    assert isinstance(d.type, LLVMValueType)
    printed = _text(function)
    assert '(%a:i32, %b:i32, %c:llvm<i32>, %d:llvm<"i32 (i64)">)' in printed
    with pytest.raises(ParseError, match="written 'llvm<type>'"):
        parse_mir_fragment(StringIO('func @f {\n  ^entry(%a:llvm("i32")):\n}\n'))


def test_constants_and_globals_print_their_payload_without_a_key() -> None:
    text = (
        "func @f {\n"
        "  ^entry:\n"
        "    %a:i32 = g.iconst [-7]\n"
        "    %b:llvm<double> = g.fconst [0x1.8p+0]\n"
        "    %c:llvm<ptr> = g.global [@x, dso_local=true]\n"
        "    %d:llvm<ptr addrspace(1)> = g.global [ptr addrspace(1) @y]\n"
        '    %e:llvm<ptr> = g.global [@"two words"]\n'
        "}\n"
    )
    (function,) = parse_mir_fragment(StringIO(text))
    assert _text(function) == text


@pytest.mark.parametrize(
    ("typ", "spelling", "bits"),
    [
        ("double", "0x1.8p+0", 0x3FF8000000000000),
        ("double", "-0x0p+0", 0x8000000000000000),
        ("double", "0x1p-1074", 1),
        ("double", "-inf", 0xFFF0000000000000),
        ("double", "qnan", 0x7FF8000000000000),
        ("double", "-nan(0x5)", 0xFFF8000000000005),
        ("double", "snan(0x1)", 0x7FF0000000000001),
        ("float", "0x1.99999ap-4", 0x3DCCCCCD),
        ("half", "0x1p+0", 0x3C00),
        ("fp128", "0x1.8p+0", 0x3FFF8000000000000000000000000000),
        ("x86_fp80", "0x1p+0", 0x3FFF8000000000000000),
        # An unnormal: no value spells it, so its encoding prints.
        ("x86_fp80", "0x3fff0000000000000000", 0x3FFF0000000000000000),
        ("ppc_fp128", "0x3ff0000000000000", 0x3FF0000000000000),
    ],
)
def test_fconst_prints_its_value(typ: str, spelling: str, bits: int) -> None:
    text = f"func @f {{\n  ^entry:\n    %x:llvm<{typ}> = g.fconst [{spelling}]\n}}\n"
    (function,) = parse_mir_fragment(StringIO(text))
    (constant,) = _ops(function, ops.I_FConst)
    assert isinstance(constant.properties, ops.FConstProperties)
    assert constant.properties.bits == bits
    assert _text(function) == text


@pytest.mark.parametrize("spelling", ["1.5", "0x1.8p+0", "0x3ff8000000000000"])
def test_fconst_reads_decimals_and_encodings(spelling: str) -> None:
    text = f"func @f {{\n  ^entry:\n    %x:llvm<double> = g.fconst [{spelling}]\n}}\n"
    (function,) = parse_mir_fragment(StringIO(text))
    assert "g.fconst [0x1.8p+0]" in _text(function)


def test_operation_width_prints_only_where_the_types_do_not_imply_it() -> None:
    text = (
        "func @f {\n"
        "  ^entry(%a:i32<i8>, %b:i32<i8>, %c:i32, %d:i32):\n"
        "    %wide:i32<i8> = g.add [bits=32] %a, %b\n"
        "    %narrow:i32<i8> = g.add %a, %b\n"
        "    %same:i32 = g.add [bits=32] %c, %d\n"
        "    %lt:i32<i1> = g.icmp [bits=8, pred=$g.slt] %a, %b\n"
        "}\n"
    )
    (function,) = parse_mir_fragment(StringIO(text))
    wide, narrow, same, lt = function.entry().operations
    assert wide.props(ops.BinOpProperties).operation_bits == 32
    assert narrow.props(ops.BinOpProperties).operation_bits is None
    assert same.props(ops.BinOpProperties).operation_bits == 32
    assert lt.props(ops.CompareProperties).operation_bits == 8
    printed = _text(function)
    assert "%wide:i32<i8> = g.add [bits=32] %a, %b" in printed
    assert "%narrow:i32<i8> = g.add %a, %b" in printed
    # The same width as the result's, and a comparison in its operands'
    # width, are what a missing width means.
    assert "%same:i32 = g.add %c, %d" in printed
    assert "%lt:i32<i1> = g.icmp [pred=$g.slt] %a, %b" in printed


def test_defaults_and_implied_attributes_are_left_out() -> None:
    text = (
        "func @f {\n"
        "  ^entry(%s:state, %p:i64<ptr>, %f:i64<ptr>):\n"
        '    %r:i32, %t:state = g.call [function_type=llvm<"i32 (i64)">] %f, %p, %s\n'
        "    %a:i32, %u:state = g.load %p, %t\n"
        "    %b:i32<i8>, %v:state = g.load [align=1, memory_bits=32] %p, %u\n"
        "}\n"
    )
    (function,) = parse_mir_fragment(StringIO(text))
    call, plain, wide = function.entry().operations
    # What the call does not spell out reads as LLVM's defaults, and the
    # argument count follows from the operands.
    assert call.props(ops.CallProperties).num_arguments == 1
    assert call.props(ops.CallProperties).bundles == ()
    assert call.props(ops.CallProperties).calling_convention == 0
    assert call.props(ops.CallProperties).tail_kind is TailCallKind.NONE
    assert plain.props(ops.MemoryAccessProperties).align == 0
    assert plain.props(ops.MemoryAccessProperties).memory_bits is None
    assert wide.props(ops.MemoryAccessProperties).memory_bits == 32
    assert _text(function) == text


@pytest.mark.parametrize(
    ("line", "message"),
    [
        ("%x:llvm<i0> = g.undef", "nonpositive integer width"),
        ("%x:i8<i32> = g.undef", "carrier is narrower"),
        ("%x:llvm<i32>[zeroext=8] = I_UndefValue", "invalid ABI extension"),
        ("%x:llvm<i32> = g.iconst [value=1]", "takes its value alone"),
        ("%x:llvm<i32> = g.iconst [true]", "takes its value alone"),
        ("%x:llvm<double> = g.fconst [-1]", "an encoding in hexadecimal"),
        ("%x:i32 = g.add [operation_bits=32]", "written 'bits=32'"),
        (
            '%x:llvm<ptr> = g.gep [source_element_type=type("i8")]',
            "written 'llvm<i32>'",
        ),
        ("%x:i32 = g.add [bits=0]", "positive width"),
        ("%x:llvm<float> = g.fconst [0x100000000]", "encoding too wide"),
        ("%x:llvm<float> = g.fconst [0x1p+200]", "overflowed"),
        ("%x:llvm<i32> = g.fconst [0x1p+0]", "floating-point 'llvm<...>' result"),
        ("%x:llvm<double> = g.fconst [nan(5)]", "NaN payload is hexadecimal"),
        ('%x:llvm<i32> = g.constant [constant="i32 7 garbage"]', "trailing tokens"),
        ('%x:llvm<i32> = g.constant [constant="i32 7"]', "defined by g.iconst"),
        ('%x:llvm<float> = g.constant [constant="float 1.0"]', "defined by g.fconst"),
        ('%x:llvm<i32> = g.constant [constant="i32 undef"]', "defined by g.undef"),
        ("%x:llvm<i32> = g.add [flags=(badflag)]", "unknown generic instruction flag"),
        ("%x:llvm<i32> = NotAnOpcode", "must use an imported dialect alias"),
        ("%x:x.gr64 = x.MOV64rr %missing", "expected a constraint"),
        ("%x:llvm<i32> = g.add %a:llvm<i32>, %b:llvm<i32>", "must be machine"),
        ('%x:llvm<ptr> = g.global [global="ptr @x"]', "takes its symbol first"),
        ("%x:llvm<ptr> = g.global [@x, global=1]", "names its symbol once"),
    ],
)
def test_malformed_generic_mir_is_rejected(line: str, message: str) -> None:
    with pytest.raises(ParseError, match=message):
        parse_mir_fragment(StringIO("func @f {\n  ^entry:\n    " + line + "\n}\n"))

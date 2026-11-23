#!/usr/bin/env python3
"""Compare existing-counter reuse with pinned Python; reproduce PY-017/PY-018.

Both diagnostics prepare scalar GEPs first, weakening inbounds GEP updates.
The Rust integration tests additionally check rejection of raw inbounds updates.
"""
from __future__ import annotations
import argparse
from io import StringIO
from pathlib import Path
import subprocess
import sys
import tempfile
sys.dont_write_bytecode = True
from compare_lsr_expansion import HISTORICAL_REFERENCE as REFERENCE, ROOT


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--rust-binary", type=Path, required=True)
    parser.add_argument("--opt", type=Path, required=True)
    args = parser.parse_args()
    revision = subprocess.check_output(["git", "-C", str(args.python_root), "rev-parse", "HEAD"], text=True).strip()
    assert revision == REFERENCE, (revision, REFERENCE)
    sys.path.insert(0, str(args.python_root))
    from llvm_analysis.loops import function_loops
    from llvm_analysis.recurrence import LoopRecurrences
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import FLAG_NSW
    from llvm_parse.parser import parse
    from llvm_print.print import print_context, print_module
    from llvm_ir.transform import set_operand
    from isel.lsr_expand import AddRecNode, ConstantNode, Expander, node_of
    from isel.strength_reduction import dominator_tree
    from isel.preparation import lower_geps
    from llvm_ir.data_layout import DataLayout
    from x86.emit_data import DEFAULT_DATA_LAYOUT
    fixture = ROOT / "tests/fixtures/lsr_expand_reuse.ll"
    source = fixture.read_text()
    expected = {
        "plain_add": (True, True), "plain_sub": (True, True),
        "commuted": (False, False), "chain8": (True, True),
        "chain9": (False, False), "inside_step": (False, False),
        "flagged_update": (False, True), "flagged_start": (False, True),
        "flagged_step": (False, True), "opaque_step": (True, True),
        "pointer": (True, True), "inbounds": (True, True),
        "duplicates": (True, True), "poison_counter": (False, True),
        "harmless_metadata": (True, True), "call_attributes": (True, True),
        "range_call": (False, True),
    }
    fresh_index = 0

    def fresh(_name: str) -> str:
        nonlocal fresh_index
        fresh_index += 1
        return f"reuse.test.{fresh_index}"

    poisoned = None
    for name, (native_expected, python_expected) in expected.items():
        module = parse(StringIO(source))
        function = next(f for f in module.functions if f.name == name)
        lower_geps(function, DataLayout(DEFAULT_DATA_LAYOUT), scalar_only=True)
        header = next(b for b in function if b.name == "loop")
        iv = next(i for i in header if i.name == "iv")
        original = next(i for i in header if i.name == "other") if name == "duplicates" else iv
        ret = next(b for b in function if b.name == "exit").instructions[-1]
        manager = LoopRecurrences(function_loops(function))
        expression = manager.of(header).describe(original)
        assert expression is not None, name
        node = node_of(expression, header, manager)
        if name == "poison_counter":
            # Request a plain wrapping counter with no source overflow promise.
            node = AddRecNode(iv.type, header, ConstantNode(iv.type, 127), ConstantNode(iv.type, 1))
        expander = Expander(manager, dominator_tree(function), fresh)
        result = expander.expand(node, ret)
        python_reused = result is iv
        assert python_reused == python_expected, (name, python_reused, python_expected)
        set_operand(ret, 0, result)
        emitted = subprocess.run([str(args.rust_binary.resolve()), str(fixture), name, "loop", original.name], text=True, capture_output=True, check=True).stdout
        native_module = parse(StringIO(emitted))
        native_function = next(f for f in native_module.functions if f.name == name)
        native_ret = next(b for b in native_function if b.name == "exit").instructions[-1]
        native_reused = native_ret.operands[0].name == "iv"
        assert native_reused == native_expected, (name, native_reused, native_expected)
        print(f"{name}: native={native_reused} Python={python_reused}")
        if name == "poison_counter":
            out = StringIO()
            print_module(print_context(out, module), module)
            update = next(i for i in header if i.name == "next")
            assert update.flags & FLAG_NSW
            native_phi = native_ret.operands[0]
            native_header = next(b for b in native_function if b.name == "loop")
            native_increment = native_phi.operands[native_phi.operands.index(native_header) - 1]
            assert native_increment.flags == 0
            poisoned = (emitted, out.getvalue())
    assert poisoned is not None
    # Optimizers may legally refine poison to a defined value, so optimizing
    # Python's entire loop is not a reliable poison oracle. Inspect the
    # actual update flags above and check the arithmetic against LangRef.
    subprocess.run([str(args.opt), "-passes=verify", "-disable-output"], input=poisoned[1], text=True, capture_output=True, check=True)
    optimized = subprocess.run([str(args.opt), "-passes=default<O2>", "-S", "-o", "-"], input=poisoned[0], text=True, capture_output=True, check=True).stdout
    module = parse(StringIO(optimized))
    function = next(f for f in module.functions if f.name == "poison_counter")
    returned = function.basic_blocks[-1].instructions[-1].operands[0]
    assert isinstance(returned, ConstantInt) and returned.value == -128, returned
    # LLVM LangRef's add semantics: nsw signed overflow produces poison.
    # This independent range check witnesses overflow in the reused update.
    assert 127 + 1 > (1 << 7) - 1
    assert ((127 + 1 + 128) % 256) - 128 == -128
    print("PY-017: Python reuses an nsw PHI for plain {127,+,1}; its first i8 update overflows, while the native unflagged counter returns -128")
    print(f"17 reuse cases checked; five declines to avoid introducing poison; reference {revision}")

    # A second helper bug: the reuse lookup ignores post reads in the counter's
    # start/step. The inner q must start one outer p step (16 bytes) later.
    nested_fixture = ROOT / "tests/fixtures/lsr_expand_dag.ll"
    module = parse(StringIO(nested_fixture.read_text()))
    function = next(f for f in module.functions if f.name == "pointer_nested")
    lower_geps(function, DataLayout(DEFAULT_DATA_LAYOUT), scalar_only=True)
    outer = next(b for b in function if b.name == "outer")
    inner = next(b for b in function if b.name == "inner")
    q = next(i for i in inner if i.name == "q")
    ret = next(b for b in function if b.name == "exit").instructions[-1]
    manager = LoopRecurrences(function_loops(function))
    expression = manager.of(inner).describe(q)
    assert expression is not None
    expander = Expander(manager, dominator_tree(function), fresh)
    expander.post_increment.add(outer)
    replacement = expander.expand(node_of(expression, inner, manager), ret)
    assert replacement is q
    set_operand(ret, 0, replacement)
    out = StringIO()
    print_module(print_context(out, module), module)
    native = subprocess.run([str(args.rust_binary.resolve()), str(nested_fixture), "pointer_nested", "inner", "q", "--post-increment=outer"], text=True, capture_output=True, check=True).stdout
    main = """
define i32 @main() {
entry:
  %actual = call ptr @pointer_nested(ptr inttoptr (i64 4096 to ptr), i64 0, i8 2, i8 3)
  %ok = icmp eq ptr %actual, inttoptr (i64 4144 to ptr)
  %status = select i1 %ok, i32 0, i32 1
  ret i32 %status
}
"""
    with tempfile.TemporaryDirectory(prefix="llparse-reuse-post-") as directory:
        path = Path(directory) / "nested.ll"
        for text, expected in [(native, 4144), (out.getvalue(), 4128)]:
            path.write_text(text + main.replace("i64 4144 to ptr", f"i64 {expected} to ptr"))
            subprocess.run([str(args.opt), "-passes=verify", "-disable-output", str(path)], check=True)
            result = subprocess.run([str(args.opt.with_name("lli")), str(path)], capture_output=True)
            assert result.returncode == 0, (result.returncode, expected, result.stderr)
    print("PY-018: outer-post inner-counter start: native produces expected 4144; Python reuses old q and produces 4128 (LLVM execution)")


if __name__ == "__main__":
    main()

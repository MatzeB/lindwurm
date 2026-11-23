#!/usr/bin/env python3
"""Reproduce expansion missing a live add with an equal, fresh integer literal."""
import argparse
from io import StringIO
from pathlib import Path
import subprocess
import sys

sys.dont_write_bytecode = True

SOURCE = '''define i32 @f(i32 noundef %x, ptr %out) {
entry:
 %a = add i32 %x, 1
 store i32 %a, ptr %out
 ret i32 %x
}
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument('--opt', type=Path)
    parser.add_argument('--expect-fixed', action='store_true')
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root))
    from llvm_parse.parser import parse
    from llvm_analysis.recurrence import LoopRecurrences
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Add
    from llvm_ir.names import Namer
    from llvm_ir.transform import set_operand
    from llvm_print.print import print_context, print_module
    from isel.lsr_expand import Expander
    from isel.strength_reduction import dominator_tree

    module = parse(StringIO(SOURCE))
    function = module.symbols['f']
    block, = function
    original, _, ret = block.instructions
    lhs, literal = original.operands
    fresh = ConstantInt(type=literal.type, value=literal.value)
    assert fresh is not literal
    expander = Expander(LoopRecurrences([]), dominator_tree(function), Namer(function))
    assert expander._scan(ret, Add, lhs, literal) is original
    value = expander._binop(Add, lhs, fresh, ret, 'duplicate')
    set_operand(ret, 0, value)
    out = StringIO()
    print_module(print_context(out, module), module)
    transformed = out.getvalue()
    if args.opt:
        subprocess.run([str(args.opt), '-passes=verify', '-disable-output', '-'],
                       input=transformed, text=True, capture_output=True, check=True)
    duplicate = value is not original
    assert duplicate != args.expect_fixed, 'reference behavior changed; inspect the literal-reuse fix'
    print(transformed, end='')
    print('Fresh equal literal emits duplicate:', duplicate)


if __name__ == '__main__':
    main()

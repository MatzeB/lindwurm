#!/usr/bin/env python3
"""Check shared global addresses and equality-tested modular index origins."""
import argparse
from pathlib import Path
import re
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from classify_lsr_differences import parse_module, printed  # noqa: E402
from check_lsr_cleanup_review import links  # noqa: E402
from lsr_pointer_formulas import (  # noqa: E402
    rebase_constant_address_indices, remove_stable_zero_byte_offsets, split_shared_global_byte_bases,
)

LAYOUT = 'target datalayout = "e-p:64:64:64:64"\n'
SHARED = LAYOUT + '''
@data = global [64 x i64] zeroinitializer
define void @f(i64 noundef %index, ptr %out) {
entry:
 %base = getelementptr i8, ptr @data, i64 8
 %p = getelementptr i8, ptr %base, i64 %index
 %q = getelementptr i8, ptr %base, i64 %index
 store ptr %p, ptr %out
 %v = load i8, ptr %p
 store i8 %v, ptr %q
 %keep = load i8, ptr %base
 ret void
}
'''
INDEX = LAYOUT + '''
@data = global [64 x i64] zeroinitializer
define i64 @f() {
entry: br label %loop
loop:
 %index = phi i64 [-8, %entry], [%next, %loop]
 %next = add i64 %index, 8
 %p = getelementptr i8, ptr @data, i64 %index
 %q = getelementptr i8, ptr %p, i64 24
 %v = load i64, ptr %q
 %up = getelementptr i8, ptr @data, i64 %next
 %uq = getelementptr i8, ptr %up, i64 24
 %w = load i64, ptr %uq
 %first = icmp eq i64 %index, -8
 %flag = zext i1 %first to i64
 %sum = add i64 %v, %w
 %result = add i64 %sum, %flag
 %done = icmp ne i64 %next, 24
 br i1 %done, label %loop, label %exit
exit: ret i64 %result
}
'''
ZERO = LAYOUT + '''
define ptr @f(ptr noundef %base, i64 %offset) {
entry:
 %p = getelementptr i8, ptr %base, i64 0
 ret ptr %p
}
'''


def nonintegral(source):
    source = source.replace('e-p:64:64:64:64', 'e-p:64:64:64:64-p1:64:64:64:64-ni:1')
    source = source.replace('@data = global', '@data = addrspace(1) global')
    return re.sub(r'\bptr\b', 'ptr addrspace(1)', source)


def rebase(module, name):
    return rebase_constant_address_indices(module, name, allow_eq_tests=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument('--llvm-opt', type=Path)
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    positives = [(SHARED, split_shared_global_byte_bases, 2), (INDEX, rebase, 1),
                 (INDEX.replace('icmp ne', 'icmp eq').replace('label %loop, label %exit', 'label %exit, label %loop'), rebase, 1),
                 (INDEX.replace('icmp eq i64 %index, -8', 'icmp eq i64 -8, %index').replace(
                     'icmp ne i64 %next, 24', 'icmp ne i64 24, %next'), rebase, 1),
                 (ZERO, remove_stable_zero_byte_offsets, 1)]
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import ICmp

    witnesses = []
    for source, transform, count in positives:
        module = parse_module(source)
        assert transform(module, 'f') == count
        links(module)
        result = printed(module)
        assert transform(module, 'f') == 0 and printed(module) == result
        witnesses.append(result)
        if transform is rebase:
            function = next(f for f in module.functions if f.name == 'f')
            index = next(i for b in function for i in b if i.name == 'index')
            assert isinstance(index.operands[0], ConstantInt) and index.operands[0].value == 0
            bounds = [v.value for b in function for i in b if isinstance(i, ICmp)
                      for v in i.operands if isinstance(v, ConstantInt)]
            assert sorted(bounds) == [0, 32]
        if transform is split_shared_global_byte_bases:
            function = next(f for f in module.functions if f.name == 'f')
            base = next(i for b in function for i in b if i.name == 'base')
            assert len(base.uses) == 1 and base.uses[0].user.name == 'keep'
    shared_guards = [SHARED.replace('i64 noundef %index', 'i64 %index'),
                     SHARED.replace('i64 %index\n', 'i64 undef\n'),
                     SHARED.replace('%base = getelementptr i8', '%base = getelementptr inbounds i8'),
                     SHARED.replace('%p = getelementptr i8', '%p = getelementptr nuw i8').replace('%q = getelementptr i8', '%q = getelementptr nusw i8'),
                     SHARED.replace('i64 8\n', 'i64 8, !test !0\n') + '!0 = !{}\n',
                     SHARED.replace('e-p:64:64:64:64', 'e-p:64:64:64:32'), nonintegral(SHARED)]
    index_guards = [INDEX.replace('%next = add i64', '%next = add nsw i64'),
                    INDEX.replace('%next = add i64', '%next = add nuw i64'),
                    INDEX.replace('icmp eq', 'icmp slt'), INDEX.replace('icmp ne', 'icmp ult'),
                    INDEX.replace('icmp eq', 'icmp samesign eq'),
                    INDEX.replace('define i64 @f()', 'define i64 @f(ptr noundef %root)').replace('ptr @data', 'ptr %root'),
                    INDEX.replace('define i64 @f()', 'define i64 @f(i64 %bound)').replace('%next, 24', '%next, %bound'),
                    INDEX.replace('%v = load i64, ptr %q', '%v = load i64, ptr %p'),
                    INDEX.replace('%w = load i64, ptr %uq', '%w = load i64, ptr %up'),
                    INDEX.replace('define i64 @f()', 'define i64 @f(ptr %out)').replace(' %sum =', ' store i64 %index, ptr %out\n %sum ='),
                    INDEX.replace('define i64 @f()', 'define i64 @f(ptr %out)').replace(' %sum =', ' store i64 %next, ptr %out\n %sum ='),
                    INDEX.replace('define i64 @f()', 'define i64 @f(i64 %start)').replace('[-8, %entry]', '[%start, %entry]'),
                    INDEX.replace('define i64 @f()', 'define i64 @f(i64 %step)').replace('%index, 8', '%index, %step'),
                    INDEX.replace('define i64 @f()', 'define i64 @f(i64 %offset)').replace('i64 24\n %v', 'i64 %offset\n %v'),
                    INDEX.replace('%q = getelementptr i8', '%q = getelementptr inbounds i8'),
                    INDEX.replace('icmp eq i64 %index, -8', 'icmp eq i64 %index, -8, !test !0') + '!0 = !{}\n',
                    INDEX.replace('e-p:64:64:64:64', 'e-p:64:64:64:32'), nonintegral(INDEX)]
    zero_guards = [ZERO.replace('ptr noundef %base', 'ptr %base'),
                   ZERO.replace('ptr %base, i64 0', 'ptr undef, i64 0'),
                   ZERO.replace('getelementptr i8', 'getelementptr inbounds i8'),
                   ZERO.replace('getelementptr i8', 'getelementptr nuw i8'),
                   ZERO.replace('i64 0\n', 'i64 0, !test !0\n') + '!0 = !{}\n',
                   ZERO.replace('i64 0\n', 'i64 %offset\n'),
                   ZERO.replace('e-p:64:64:64:64', 'e-p:64:64:64:32'), nonintegral(ZERO)]
    groups = [(shared_guards, split_shared_global_byte_bases), (index_guards, rebase),
              (zero_guards, remove_stable_zero_byte_offsets)]
    for sources, transform in groups:
        for source in sources:
            module = parse_module(source)
            before = printed(module)
            assert transform(module, 'f') == 0 and printed(module) == before
            links(module)
    assert rebase_constant_address_indices(parse_module(INDEX), 'f') == 0  # old scope stays private
    if args.llvm_opt:
        sources = [*(s for s, _, _ in positives), *witnesses, *(s for group, _ in groups for s in group)]
        with tempfile.TemporaryDirectory(prefix='lsr-global-index-') as directory:
            for i, source in enumerate(sources):
                path = Path(directory) / f'{i}.ll'
                path.write_text(source)
                subprocess.run([str(args.llvm_opt), '-passes=verify', '-disable-output', str(path)], check=True, capture_output=True, timeout=30)
        print(len(sources), 'source/guard/witness fixtures LLVM-verify')
    print(f'global indices: {len(positives)} sharing/phase/EQ/NE/zero positives; {sum(len(s) for s, _ in groups)} stability/property/escape/order/layout guards; links/idempotence pass')


if __name__ == '__main__':
    main()

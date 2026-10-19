#!/usr/bin/env python3
"""Check the stable pointer-increment phase projection and its boundaries."""
import argparse
from pathlib import Path
import sys

sys.dont_write_bytecode = True
from classify_lsr_differences import parse_module, printed  # noqa: E402
from check_lsr_cleanup_review import links  # noqa: E402
from lsr_pointer_formulas import reuse_pointer_increment_for_reads  # noqa: E402

SOURCE = '''
target datalayout = "e-p:64:64:64:64"
define void @f(ptr noundef %base, ptr %out, i1 %early, i64 %trips) {
entry:
 %start = getelementptr i8, ptr %base, i64 1
 br label %head
head:
 %p = phi ptr [%start, %entry], [%next, %body]
 %i = phi i64 [0, %entry], [%inext, %body]
 br i1 %early, label %exit, label %body
body:
 store ptr %p, ptr %out
 %v = load i8, ptr %p
 %next = getelementptr i8, ptr %p, i64 1
 %inext = add i64 %i, 1
 %done = icmp eq i64 %inext, %trips
 br i1 %done, label %exit, label %head
exit:
 ret void
}
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python-root', type=Path, default=Path.home() / 'dev/llparse')
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    positives = [SOURCE, SOURCE.replace('i64 1', 'i64 -1'),
                 SOURCE.replace('i64 1', 'i64 4'),
                 SOURCE.replace(' %v = load', ' store ptr %p, ptr %out\n %v = load')]
    for text in positives:
        module = parse_module(text)
        assert reuse_pointer_increment_for_reads(module, 'f') == 1
        links(module)
        output = printed(module)
        assert reuse_pointer_increment_for_reads(module, 'f') == 0
        assert output == printed(module)
        function = next(f for f in module.functions if f.name == 'f')
        body = next(b for b in function if b.name == 'body')
        assert body.instructions[0].name == 'next'
        assert not any(i.name == 'start' for b in function for i in b)
        assert body.instructions[1].operands[0] is body.instructions[0]
    negatives = [
        SOURCE.replace('ptr noundef %base', 'ptr %base'),
        SOURCE.replace('ptr %base, i64 1', 'ptr undef, i64 1'),
        SOURCE.replace('%start = getelementptr i8', '%start = getelementptr inbounds i8'),
        SOURCE.replace('%next = getelementptr i8', '%next = getelementptr nuw i8'),
        SOURCE.replace('%next = getelementptr i8, ptr %p, i64 1', '%next = getelementptr i8, ptr %p, i64 2'),
        SOURCE.replace(' br i1 %early', ' store ptr %p, ptr %out\n br i1 %early'),
        SOURCE.replace(' %done = icmp', ' store ptr %next, ptr %out\n %done = icmp'),
        SOURCE.replace(' br label %head', ' store ptr %start, ptr %out\n br label %head'),
        SOURCE.replace('exit:\n ret void', 'exit:\n store ptr %p, ptr %out\n ret void'),
        SOURCE.replace('e-p:64:64:64:64', 'e-p:64:64:64:32'),
        SOURCE.replace('i64 1\n br label', 'i64 1, !test !0\n br label') + '!0 = !{}\n',
    ]
    for text in negatives:
        module = parse_module(text)
        before = printed(module)
        assert reuse_pointer_increment_for_reads(module, 'f') == 0
        links(module)
        assert printed(module) == before
    print('pointer increment: 4 phase/escape/step positives; 11 stability/flag/use/layout guards; links and idempotence pass')


if __name__ == '__main__':
    main()

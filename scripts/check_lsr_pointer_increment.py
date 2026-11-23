#!/usr/bin/env python3
"""Check the stable pointer-increment phase projection and its boundaries."""
import argparse
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from classify_lsr_differences import parse_module, printed  # noqa: E402
from check_lsr_cleanup_review import links  # noqa: E402
from lsr_pointer_formulas import (  # noqa: E402
    advance_inverse_pointer_origins, consumed_loaded_pointer,
    hoist_plain_pointer_updates, reuse_pointer_increment_for_reads,
)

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

LOADED = SOURCE.replace('ptr noundef %base', 'ptr %slot').replace('entry:\n', '''entry:
 %base = load ptr, ptr %slot
 %first = load i8, ptr %base
''')

INVERSE = SOURCE.replace('ptr %base, i64 1', 'ptr %base, i64 -1').replace(
    ' br i1 %early', ' %read = getelementptr i8, ptr %p, i64 1\n br i1 %early').replace(
    'store ptr %p,', 'store ptr %read,').replace('load i8, ptr %p', 'load i8, ptr %read').replace(
    'exit:\n', 'exit:\n store ptr %read, ptr %out\n')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument('--llvm-opt', type=Path, help='Verify every source fixture and positive projection')
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    positives = [SOURCE, SOURCE.replace('i64 1', 'i64 -1'),
                 SOURCE.replace('i64 1', 'i64 4'),
                 SOURCE.replace(' %v = load', ' store ptr %p, ptr %out\n %v = load')]
    witnesses = []
    for text in positives:
        module = parse_module(text)
        assert reuse_pointer_increment_for_reads(module, 'f') == 1
        links(module)
        output = printed(module)
        witnesses.append(output)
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
    from isel.strength_reduction import dominator_tree
    from lsr_cleanup_review import stable

    # A caller-local witness must not broaden ordinary pure CSE's scope.
    dominating = LOADED.replace(' %start =', ' br label %init\ninit:\n %start =').replace(
        '[%start, %entry]', '[%start, %init]').replace('[0, %entry]', '[0, %init]')
    for text in (LOADED, dominating):
        module = parse_module(text)
        assert reuse_pointer_increment_for_reads(module, 'f') == 0
        assert reuse_pointer_increment_for_reads(module, 'f', allow_consumed_loads=True) == 1
        links(module)
        witnesses.append(printed(module))
        assert reuse_pointer_increment_for_reads(module, 'f', allow_consumed_loads=True) == 0
        function = next(f for f in module.functions if f.name == 'f')
        base = next(i for b in function for i in b if i.name == 'base')
        assert not stable(base) and stable(base, well_defined={base})
    unproved = [
        LOADED.replace(' %first = load i8, ptr %base\n', ''),
        LOADED.replace(' %first = load i8, ptr %base\n', '').replace('body:\n', 'body:\n %first = load i8, ptr %base\n'),
        LOADED.replace(' %first = load i8, ptr %base\n', '').replace(
            ' br label %head', ' %first = load i8, ptr %base\n br label %head'),
        LOADED.replace(' %first = load i8, ptr %base', ' %frozen = freeze ptr %base\n %first = load i8, ptr %frozen'),
        LOADED.replace(' %first = load i8, ptr %base', ' %other = load ptr, ptr %slot\n %first = load i8, ptr %other'),
        LOADED.replace(' %first = load i8, ptr %base', ' store ptr %base, ptr %out'),
        LOADED.replace(' %first = load i8, ptr %base', ' %empty = load [0 x i8], ptr %base'),
        LOADED.replace(' %first = load i8, ptr %base', ''' br i1 %early, label %witness, label %init
witness:
 %first = load i8, ptr %base
 br label %init
init:'''),
    ]
    unproved[-1] = unproved[-1].replace('[%start, %entry]', '[%start, %init]').replace('[0, %entry]', '[0, %init]')
    for text in unproved:
        module = parse_module(text)
        before = printed(module)
        function = next(f for f in module.functions if f.name == 'f')
        base = next(i for b in function for i in b if i.name == 'base')
        start = next(i for b in function for i in b if i.name == 'start')
        assert not consumed_loaded_pointer(base, start, dominator_tree(function))
        assert reuse_pointer_increment_for_reads(module, 'f', allow_consumed_loads=True) == 0
        assert printed(module) == before
        links(module)
    motion_sources = [SOURCE, SOURCE.replace('i64 1', 'i64 -1'), LOADED]
    from llvm_ir.instructions import GetElementPtr

    for text in motion_sources:
        module = parse_module(text)
        assert reuse_pointer_increment_for_reads(module, 'f', allow_consumed_loads=True) == 1
        function = next(f for f in module.functions if f.name == 'f')
        anchors = {b: [i for i in b if not isinstance(i, GetElementPtr)] for b in function}
        assert hoist_plain_pointer_updates(module, 'f') == 1
        assert anchors == {b: [i for i in b if not isinstance(i, GetElementPtr)] for b in function}
        links(module)
        output = printed(module)
        witnesses.append(output)
        assert hoist_plain_pointer_updates(module, 'f') == 0
        assert printed(module) == output
        function = next(f for f in module.functions if f.name == 'f')
        header = next(b for b in function if b.name == 'head')
        assert header.instructions[2].name == 'next'  # after both PHIs, before the early exit
    motion_rejections = [
        SOURCE.replace('ptr noundef %base', 'ptr %base'),
        SOURCE.replace('ptr %base, i64 1', 'ptr undef, i64 1'),
        SOURCE.replace('%next = getelementptr i8', '%next = getelementptr inbounds i8'),
        SOURCE.replace('%next = getelementptr i8', '%next = getelementptr nusw i8'),
        SOURCE.replace('%next = getelementptr i8', '%next = getelementptr nuw i8'),
        SOURCE.replace('ptr %p, i64 1', 'ptr %p, i64 %trips'),
        SOURCE.replace('i64 1\n %inext', 'i64 1, !test !0\n %inext') + '!0 = !{}\n',
        SOURCE.replace('e-p:64:64:64:64', 'e-p:64:64:64:32'),
        unproved[0], unproved[3], unproved[-1],
    ]
    for text in motion_rejections:
        module = parse_module(text)
        before = printed(module)
        assert hoist_plain_pointer_updates(module, 'f') == 0
        assert printed(module) == before
        links(module)
    inverse_sources = [INVERSE, INVERSE.replace('i64 -1', 'i64 8').replace('i64 1', 'i64 -8'),
                       INVERSE.replace('i64 -1', 'i64 -8').replace('i64 1', 'i64 8')]
    from llvm_ir.instructions import Phi, Store

    for text in inverse_sources:
        module = parse_module(text)
        assert advance_inverse_pointer_origins(module, 'f') == 1
        links(module)
        output = printed(module)
        witnesses.append(output)
        assert advance_inverse_pointer_origins(module, 'f') == 0
        assert printed(module) == output
        function = next(f for f in module.functions if f.name == 'f')
        pointer_phi = next(i for b in function for i in b if isinstance(i, Phi) and i.name == 'p')
        assert pointer_phi.operands[0] is function.arguments[0]
        assert all(i.operands[0] is pointer_phi for b in function for i in b if isinstance(i, Store))
    inverse_rejections = [
        INVERSE.replace('ptr noundef %base', 'ptr %base'),
        INVERSE.replace('ptr %base, i64 -1', 'ptr undef, i64 -1'),
        INVERSE.replace('ptr %base, i64 -1', 'ptr %base, i64 -2'),
        INVERSE.replace('i64 -1', 'i64 0').replace('ptr %p, i64 1', 'ptr %p, i64 0'),
        INVERSE.replace('%read = getelementptr i8', '%read = getelementptr inbounds i8'),
        INVERSE.replace('%next = getelementptr i8', '%next = getelementptr nuw i8'),
        INVERSE.replace('%start = getelementptr i8', '%start = getelementptr nusw i8'),
        INVERSE.replace(' %read =', ' store ptr %p, ptr %out\n %read ='),
        INVERSE.replace(' br label %head', ' store ptr %start, ptr %out\n br label %head'),
        INVERSE.replace('i64 -1\n', 'i64 %trips\n'),
        INVERSE.replace(' %read = getelementptr i8, ptr %p, i64 1', ' %read = getelementptr i8, ptr %p, i64 2'),
        INVERSE.replace('e-p:64:64:64:64', 'e-p:64:64:64:32'),
        INVERSE.replace('i64 -1\n', 'i64 -1, !test !0\n') + '!0 = !{}\n',
    ]
    for text in inverse_rejections:
        module = parse_module(text)
        before = printed(module)
        assert advance_inverse_pointer_origins(module, 'f') == 0
        assert printed(module) == before
        links(module)
    if args.llvm_opt:
        sources = [*positives, *negatives, LOADED, dominating, *unproved, *motion_rejections,
                   *inverse_sources, *inverse_rejections, *witnesses]
        with tempfile.TemporaryDirectory(prefix='lsr-pointer-increment-') as directory:
            for i, source in enumerate(sources):
                path = Path(directory) / f'{i}.ll'
                path.write_text(source)
                subprocess.run([str(args.llvm_opt), '-passes=verify', '-disable-output', str(path)],
                               check=True, capture_output=True, timeout=30)
        print(len(sources), 'source/projected guard fixtures LLVM-verify')
    print('pointer increment: 4 stable/2 consumed-load positives; 11 phase guards/8 contextual-witness rejections; links and idempotence pass')
    print('pointer update placement: 3 stable/consumed phase positives; 11 flag/layout/undef/witness guards pass')
    print('inverse pointer phase: 3 step/live-out positives; 13 stability/phase/use/property guards pass')


if __name__ == '__main__':
    main()

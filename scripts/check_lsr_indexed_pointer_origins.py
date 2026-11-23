#!/usr/bin/env python3
"""Check complete current views while rebasing stable pointer recurrences."""
import argparse
from pathlib import Path
import re
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from classify_lsr_differences import parse_module, printed  # noqa: E402
from check_lsr_cleanup_review import links  # noqa: E402
from lsr_pointer_formulas import rebase_stable_pointer_origins, split_shared_global_byte_bases  # noqa: E402

SOURCE = '''target datalayout = "e-p:64:64:64:64"
@data = global [256 x i8] zeroinitializer
define ptr @f(i64 noundef %index, i1 %early, i64 %trips, ptr %out) {
entry:
 %start = getelementptr i8, ptr @data, i64 8
 br label %head
head:
 %p = phi ptr [%start, %entry], [%update, %body]
 %lag = phi ptr [@data, %entry], [%p, %body]
 %i = phi i64 [0, %entry], [%next, %body]
 %q = getelementptr i8, ptr %p, i64 %index
 %v = load i8, ptr %q
 %same = icmp eq i8 %v, 0
 %leave = or i1 %early, %same
 br i1 %leave, label %exit, label %body
body:
 store ptr %p, ptr %out
 %update = getelementptr i8, ptr %p, i64 16
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, %trips
 br i1 %done, label %exit, label %head
exit:
 ret ptr %p
}
'''


def nonintegral(source):
    source = source.replace('e-p:64:64:64:64', 'e-p:64:64:64:64-p1:64:64:64:64-ni:1')
    source = source.replace('@data = global', '@data = addrspace(1) global')
    return re.sub(r'\bptr\b', 'ptr addrspace(1)', source)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument('--llvm-opt', type=Path)
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    from llvm_ir.instructions import Phi, Return, Store

    argument_base = SOURCE.replace('ptr %out)', 'ptr %out, ptr noundef %base)').replace('ptr @data, i64 8', 'ptr %base, i64 8')
    shared = SOURCE.replace(' br label %head', ' store ptr %start, ptr %out\n br label %head')
    dominating = SOURCE.replace(' br label %head', ' br label %pre\npre: br label %head').replace(', %entry]', ', %pre]')
    positives = [SOURCE, SOURCE.replace('i64 8', 'i64 -8').replace('i64 16', 'i64 -16'), argument_base, shared, dominating]
    witnesses = []
    for source in positives:
        module = parse_module(source)
        assert rebase_stable_pointer_origins(module, 'f') == 1
        links(module)
        function = next(f for f in module.functions if f.name == 'f')
        header = next(b for b in function if b.name == 'head')
        values = {i.name: i for b in function for i in b}
        p, original_start, update, lag = (values[n] for n in ('p', 'start', 'update', 'lag'))
        view = header.instructions[3]
        root = function.arguments[-1] if source == argument_base else next(g for g in module.globals if g.name == 'data')
        assert p.operands[0] is root
        assert view.parent is header and header.instructions[3] is view  # after every PHI
        if source in (shared, dominating):
            assert view is not original_start and original_start.parent.name == 'entry'
            assert original_start.operands[0] is root
        else:
            assert view is original_start
        assert view.operands[0] is p and update.operands[0] is p
        assert lag.operands[2] is view  # incoming use is on body's edge, not at the PHI position
        assert all(i.operands[0] is view for b in function for i in b if isinstance(i, Return)
                   or isinstance(i, Store) and b.name == 'body')
        if source == shared:
            assert next(i for b in function for i in b if isinstance(i, Store) and b.name == 'entry').operands[0] is original_start
        assert values['q'].operands[0] is view
        output = printed(module)
        assert rebase_stable_pointer_origins(module, 'f') == 0
        assert printed(module) == output
        witnesses.append(output)
        assert split_shared_global_byte_bases(module, 'f') == 0
        assert split_shared_global_byte_bases(module, 'f', allow_stable_roots=True) == 1
        links(module)
        assert values['q'].operands[1] is view.operands[1]
        assert values['q'].operands[0].operands == [p, function.arguments[0]]
        output = printed(module)
        assert split_shared_global_byte_bases(module, 'f', allow_stable_roots=True) == 0
        assert printed(module) == output
        witnesses.append(output)
        assert isinstance(lag, Phi)
    guards = [
        SOURCE.replace('%start = getelementptr i8', '%start = getelementptr inbounds i8'),
        SOURCE.replace('%start = getelementptr i8', '%start = getelementptr nuw i8'),
        SOURCE.replace('%update = getelementptr i8', '%update = getelementptr nusw i8'),
        SOURCE.replace(' %next =', ' store ptr %update, ptr %out\n %next ='),
        argument_base.replace('ptr noundef %base', 'ptr %base'),
        SOURCE.replace('ptr %out)', 'ptr %out, i64 noundef %step)').replace('ptr %p, i64 16', 'ptr %p, i64 %step'),
        SOURCE.replace('i64 8\n', 'i64 %index\n'),
        SOURCE.replace('getelementptr i8', 'getelementptr i16'),
        SOURCE.replace('i64 8\n', 'i64 8, !test !0\n') + '!0 = !{}\n',
        SOURCE.replace('[%update, %body]\n', '[%update, %body], !test !0\n') + '!0 = !{}\n',
        SOURCE.replace('e-p:64:64:64:64', 'e-p:64:64:64:32'), nonintegral(SOURCE),
    ]
    for source in guards:
        module = parse_module(source)
        before = printed(module)
        assert rebase_stable_pointer_origins(module, 'f') == 0
        assert printed(module) == before
        links(module)
    # The view rebase is safe independently of a variable read's flags/choices.
    # Association must retain its stricter scope when that read is unsuitable.
    association_guards = [SOURCE.replace('i64 noundef %index', 'i64 %index'),
                          SOURCE.replace('%q = getelementptr i8', '%q = getelementptr inbounds i8'),
                          SOURCE.replace('i64 %index\n', 'i64 %index, !test !0\n') + '!0 = !{}\n']
    for source in association_guards:
        module = parse_module(source)
        assert rebase_stable_pointer_origins(module, 'f') == 1
        before = printed(module)
        assert split_shared_global_byte_bases(module, 'f', allow_stable_roots=True) == 0
        assert printed(module) == before
        links(module)
        witnesses.append(before)
    if args.llvm_opt:
        sources = [*positives, *guards, *association_guards, *witnesses]
        with tempfile.TemporaryDirectory(prefix='lsr-indexed-view-') as directory:
            for i, source in enumerate(sources):
                path = Path(directory) / f'{i}.ll'
                path.write_text(source)
                subprocess.run([str(args.llvm_opt), '-passes=verify', '-disable-output', str(path)], check=True, capture_output=True, timeout=30)
        print(len(sources), 'source/guard/witness fixtures LLVM-verify')
    print('indexed pointer origins: 5 private/shared/dominating/PHI-edge/live-out positives, 12 origin guards, 3 association guards; links/idempotence pass')


if __name__ == '__main__':
    main()

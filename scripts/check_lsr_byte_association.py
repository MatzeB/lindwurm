#!/usr/bin/env python3
"""Check single-use byte-address association without stabilizing opaque bases."""
import argparse
import hashlib
from itertools import product
import json
from pathlib import Path
import re
import sys

sys.dont_write_bytecode = True
from check_lsr_cleanup_review import links  # noqa: E402
from check_lsr_counter_phases import verify  # noqa: E402
from check_lsr_stable_base_execution import field, main_loop  # noqa: E402
from classify_lsr_differences import parse_module, printed  # noqa: E402
from lsr_affine_counters import normalize_affine_observations  # noqa: E402
from lsr_cleanup_review import delete_unused_pure, stable  # noqa: E402
from lsr_pointer_formulas import associate_single_use_byte_geps  # noqa: E402

SOURCE = '''target datalayout = "e-p:64:64:64:64"
@slot = global ptr null
define i64 @f(i64 noundef %a, i64 noundef %b, ptr %out) {
entry:
 %base = load volatile ptr, ptr @slot
 %inner = getelementptr i8, ptr %base, i64 %a
 %outer = getelementptr i8, ptr %inner, i64 %b
 store volatile ptr %outer, ptr %out
 %result = ptrtoint ptr %outer to i64
 ret i64 %result
}
'''


def fixtures(opt, output):
    annotation = '\n!0 = !{!"keep"}\n'
    cases = [(SOURCE, 1),
             (SOURCE.replace('i64 %a\n', 'i64 8\n').replace('i64 %b\n', 'i64 -8\n'), 1),
             (SOURCE.replace('i64 %a\n', 'i64 9223372036854775807\n').replace('i64 %b\n', 'i64 1\n'), 1),
             (SOURCE.replace('i64 noundef %a', 'i64 %a'), 0),
             (SOURCE.replace('i64 noundef %b', 'i64 %b'), 0),
             (SOURCE.replace('i64 %b\n', 'i64 undef\n'), 0),
             (SOURCE.replace('i64 %a\n', 'i64 poison\n'), 0),
             (SOURCE.replace(' %outer =', ' store ptr %inner, ptr %out\n %outer ='), 0),
             (SOURCE.replace(' %outer =', ' br label %body\nbody:\n %outer ='), 0),
             (SOURCE.replace(' %outer =', ' %freeze = freeze ptr %inner\n %outer =').replace('ptr %inner, i64 %b', 'ptr %freeze, i64 %b'), 0),
             (SOURCE.replace('e-p:64:64:64:64', 'e-p:64:64:64:32'), 0)]
    for which in ('%inner =', '%outer ='):
        for flag in ('inbounds', 'nuw', 'nusw'):
            cases.append((SOURCE.replace(which + ' getelementptr', which + ' getelementptr ' + flag), 0))
        operand = '%a' if which == '%inner =' else '%b'
        cases.append((SOURCE.replace(f'i64 {operand}\n', f'i64 {operand}, !annotation !0\n') + annotation, 0))
    for root in ('undef', 'poison'):
        cases.append((SOURCE.replace(' %base = load volatile ptr, ptr @slot\n', '').replace('ptr %base,', f'ptr {root},'), 1))
    cases.append((SOURCE.replace(' %inner =', ' %promised = add nsw i64 %a, 1\n %inner =').replace('ptr %base, i64 %a', 'ptr %base, i64 %promised'), 1))
    nonintegral = '''target datalayout = "e-p:64:64-p1:64:64-ni:1"
define ptr addrspace(1) @f(ptr addrspace(1) %base, i64 noundef %a, i64 noundef %b) {
 %inner = getelementptr i8, ptr addrspace(1) %base, i64 %a
 %outer = getelementptr i8, ptr addrspace(1) %inner, i64 %b
 ret ptr addrspace(1) %outer
}
'''
    cases.append((nonintegral, 0))
    for declaration, call in (
        ('declare noundef ptr @get()', 'call ptr @get()'),
        ('declare ptr @get()', 'call noundef ptr @get()'),
        ('declare ptr @get()', 'call ptr @get()'),
        ('declare nonnull ptr @get()', 'call ptr @get()'),
        ('declare noalias ptr @get()', 'call ptr @get()'),
        ('declare ptr @get() "noundef"', 'call ptr @get()'),
        ('declare ptr @get(i8 noundef)', 'call ptr @get(i8 1)'),
    ):
        cases.append((SOURCE.replace('@slot = global ptr null', '@slot = global ptr null\n' + declaration).replace(
            '%base = load volatile ptr, ptr @slot', '%base = ' + call), 1))
    cases.append((SOURCE.replace('define i64 @f(', 'define i64 @f(ptr %callback, ').replace(
        '%base = load volatile ptr, ptr @slot', '%base = call noundef ptr %callback()'), 1))
    for index, (source, expected) in enumerate(cases):
        module = parse_module(source)
        function = next(f for f in module.functions if f.name == 'f')
        outer = next(i for b in function for i in b if i.name == 'outer')
        uses = [(u.user, u.index) for u in outer.uses]
        assert associate_single_use_byte_geps(module, 'f') == expected, index
        assert outer.parent is not None and [(u.user, u.index) for u in outer.uses] == uses
        links(module)
        assert associate_single_use_byte_geps(module, 'f') == 0
        result = printed(module)
        if '%base = load' in source:
            assert result.count('load volatile ptr') == 1
            base = next(i for b in function for i in b if i.name == 'base')
            assert not stable(base)  # It never becomes a globally stable leaf.
        if '%promised =' in source:
            assert 'add nsw i64' in result
        if '%base = call' in source:
            base = next(i for b in function for i in b if i.name == 'base')
            assert stable(base) == ('declare noundef' in source or 'call noundef' in source)
        verify(opt, output, f'guard-{index}', result)
    return len(cases)


def execute(opt, output, *, contract=None):
    from check_lsr_pointer_phase_execution import replace_function

    mask = (1 << 64) - 1

    def signed(n):
        return ((n + (1 << 63)) & mask) - (1 << 63)

    values = (0, 1, -1, 4, -4, 2000, -2004, (1 << 31) - 1, 1 << 31,
              (1 << 63) - 1, 1 << 63, (1 << 64) - 1)
    bases = (0, 1, -1, 16, 1 << 32, (1 << 63) - 1, 1 << 63, (1 << 64) - 1)
    records = [(base, a, b, signed(base + a + b)) for base, a, b in product(bases, values, values)]
    rows = ','.join('%case {' + ','.join(f'i64 {signed(n)}' for n in row) + '}' for row in records)
    prefix = f'%case = type {{i64,i64,i64,i64}}\n@rows = constant [{len(records)} x %case] [{rows}]\n'
    prefix += '@slot = global ptr null\n@out = global [3 x ptr] zeroinitializer\n'
    source = SOURCE
    if contract:
        call = 'call noundef ptr @get()' if contract == 'explicit' else 'call ptr @get()'
        declaration = 'declare noundef ptr @get()' if contract == 'callee' else 'declare ptr @get()'
        source = source.replace(' %base = load volatile ptr, ptr @slot', ' %base = ' + call).replace('@slot = global ptr null', '@slot = global ptr null\n' + declaration)
    module = parse_module(source)
    base = next(i for f in module.functions for b in f for i in b if i.name == 'base')
    assert stable(base) == bool(contract)
    assert associate_single_use_byte_geps(module, 'f') == 1
    normalize_affine_observations(module, 'f')
    delete_unused_pure(module, 'f')
    links(module)
    def body(text, name):
        return re.search(r'define i64 @f\([\s\S]*?\n}', text)[0].replace('@f(', f'@{name}(') + '\n'
    bodies = {'original': body(source, 'original'), 'projected': body(printed(module), 'projected')}
    prefix += '@calls = global i32 0\n'
    if contract:
        returns = 'noundef ' if contract == 'callee' else ''
        prefix += f'''define {returns}ptr @get() {{
 %old = load volatile i32, ptr @calls
 %next = add i32 %old, 1
 store volatile i32 %next, ptr @calls
 %result = load volatile ptr, ptr @slot
 ret ptr %result
}}
'''
        assert bodies['projected'].count('call ') == 1
    before = ''.join(field(i, 'i64', name) for i, name in enumerate(('base', 'a', 'b', 'expected')))
    before += ''' store i32 0, ptr @calls
 %pointer = inttoptr i64 %base to ptr
 store ptr %pointer, ptr @slot
 %out = getelementptr [3 x ptr], ptr @out, i64 0, i64 1
 %last = getelementptr [3 x ptr], ptr @out, i64 0, i64 2
 store ptr inttoptr (i64 17 to ptr), ptr @out
 store ptr inttoptr (i64 23 to ptr), ptr %last
'''
    after = f''' %calls = load volatile i32, ptr @calls
 %call_ok = icmp eq i32 %calls, {1 if contract else 0}
 %written = load ptr, ptr %out
 %written_bits = ptrtoint ptr %written to i64
 %left = load ptr, ptr @out
 %right = load ptr, ptr %last
 %root = load ptr, ptr @slot
 %a0 = icmp eq i64 %actual, %expected
 %a1 = icmp eq i64 %written_bits, %expected
 %a2 = icmp eq ptr %left, inttoptr (i64 17 to ptr)
 %a3 = icmp eq ptr %right, inttoptr (i64 23 to ptr)
 %a4 = icmp eq ptr %root, %pointer
 %c0 = and i1 %a0, %a1
 %c1 = and i1 %c0, %a2
 %c2 = and i1 %c1, %a3
 %c3 = and i1 %c2, %a4
 %ok = and i1 %c3, %call_ok'''
    main = main_loop(len(records), bodies, before,
                     ' %actual = call i64 @$label(i64 %a, i64 %b, ptr %out)', after)
    program = prefix + ''.join(bodies.values()) + main
    verify(opt, output, 'execute-' + (contract or 'load'), program, execute=True)
    if not contract:
        wrong_offset = replace_function(program, 'projected', lambda s: s.replace('add i64', 'sub i64', 1))
        verify(opt, output, 'wrong-offset', wrong_offset, execute=True, success=False)
        wrong_base = replace_function(program, 'projected', lambda s: s.replace('ptr %base, i64', 'ptr null, i64', 1))
        verify(opt, output, 'wrong-base', wrong_base, execute=True, success=False)
    return len(records) * 2


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument('--llvm-opt', type=Path, required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root))
    args.output_dir.mkdir(parents=True, exist_ok=False)
    count = fixtures(args.llvm_opt, args.output_dir)
    calls = sum(execute(args.llvm_opt, args.output_dir, contract=contract) for contract in (None, 'explicit', 'callee'))
    report = {'fixtures': count, 'execution_calls': calls, 'defined_controls': 2,
              'sources_sha256': {name: hashlib.sha256(Path(__file__).with_name(name).read_bytes()).hexdigest()
                                 for name in (Path(__file__).name, 'lsr_pointer_formulas.py', 'lsr_cleanup_review.py')},
              'scope': 'Single-use plain integral 64-bit byte-GEP chains, stable offsets and an opaque volatile-loaded pointer read once. Explicit call-site/direct-callee noundef return contracts additionally stabilize each particular result without sharing calls. Exact returned/stored pointer bits, guard cells, original slot and side-effecting call counts checked at modular boundaries. Formed addresses are never dereferenced. Poison/undef cases are structural only. No corpus application executed.'}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print(count, 'fixtures;', calls, 'pointer-bit calls; two defined controls rejected')


if __name__ == '__main__':
    main()

#!/usr/bin/env python3
"""Execute actual open Cholesky graphs against a scalar memory/FP oracle."""
import argparse
import json
import math
from pathlib import Path
import re
import subprocess
import sys

sys.dont_write_bytecode = True
from check_lsr_pointer_increment_execution import digest, byte_global  # noqa: E402
from check_lsr_pointer_phase_execution import current_sources, functions, replace_function, verify_run  # noqa: E402
from check_lsr_stable_base_execution import double, field, main_loop  # noqa: E402
from classify_lsr_differences import parse_module  # noqa: E402
from review_lsr_promises import unnamed  # noqa: E402


def fma(a, b, c):
    try:
        return math.fma(a, b, c)
    except ValueError:
        return float('nan')
    except OverflowError:
        return a * b + c


def divide(a, b):
    if b == 0.0:
        return float('nan') if a == 0.0 or math.isnan(a) else math.copysign(math.inf, math.copysign(1, a) * math.copysign(1, b))
    return a / b


def reference(n, matrix, vector, rhs, output):
    a, v = matrix[:], vector[:]
    written = set()

    def store(index, value):
        assert 0 <= index < len(a)
        a[index] = value
        written.add(index)

    for i in range(n):
        v[output + i] = v[rhs + i]  # Preserve forward-copy order for aliases.
    for i in range(1, n):
        store(i * 12, divide(a[i * 12], a[0]))
    for i in range(1, n):
        dot = 0.0
        for k in range(i):
            dot = fma(a[i * 12 + k], a[k * 12 + i], dot)
        store(i * 12 + i, a[i * 12 + i] - dot)
        for j in range(i + 1, n):
            dot = 0.0
            for k in range(i):
                dot = fma(a[i * 12 + k], a[k * 12 + j], dot)
            store(i * 12 + j, a[i * 12 + j] - dot)
            dot = 0.0
            for k in range(i):
                dot = fma(a[j * 12 + k], a[k * 12 + i], dot)
            store(j * 12 + i, divide(a[j * 12 + i] - dot, a[i * 12 + i]))
    for i in range(1, n):
        for k in range(i):
            v[output + i] = fma(-a[i * 12 + k], v[output + k], v[output + i])
    v[output + n - 1] = divide(v[output + n - 1], a[(n - 1) * 13])
    for i in reversed(range(n - 1)):
        for k in range(i + 1, n):
            v[output + i] = fma(-a[i * 12 + k], v[output + k], v[output + i])
        v[output + i] = divide(v[output + i], a[i * 13])
    return a, v, written


def cases():
    for n in (*range(1, 13), 13, 15, 16, 17, 23, 24, 31, 32, 33):
        for seed in (0, 1, 17, 127):
            for alias in range(4):
                lower = [[(2.0 + i / 16.0 if i == j else ((i * 3 + j * 5 + seed) % 7 - 3) / 64.0)
                          if j <= i else 0.0 for j in range(n)] for i in range(n)]
                matrix = [1000.0 + i / 8.0 for i in range(13 * n + 8)]
                for i in range(n):
                    for j in range(n):
                        matrix[i * 12 + j] = math.fsum(lower[i][k] * lower[j][k] for k in range(n))
                vector = [2000.0 + i / 8.0 for i in range(2 * (n + 8) + 8)]
                rhs, output = 8, (n + 16, 8, 9, 7)[alias]
                for i in range(n):
                    vector[rhs + i] = ((i * 13 + seed) % 31 - 15) / 8.0
                expected_a, expected_v, touched = reference(n, matrix, vector, rhs, output)
                yield n, seed, alias, matrix, vector, rhs, output, expected_a, expected_v, touched


def doubles(name, data, *, mutable=False):
    return f'@{name} = ' + ('global' if mutable else 'private constant') + f' [{len(data)} x double] [' + ','.join('double ' + double(v) for v in data) + '], align 16\n'


def program(saved, projected):
    from llvm_ir.instructions import FAST_MATH_FLAGS
    for path in [saved / 'input.ll', saved / 'python.ll', saved / 'rust-output.ll',
                 projected / 'python-projected.ll', projected / 'rust-projected.ll']:
        module = parse_module(path.read_text())
        function = next(f for f in module.functions if f.name == 'Crystal_Cholesky')
        assert not any(i.flags & FAST_MATH_FLAGS for b in function for i in b)
    bodies, attrs, hashes = functions(saved, projected, 'Crystal_Cholesky',
                                    {'llvm.fmuladd.f64', 'llvm.masked.gather.v4f64.v4p0'})
    prefix = '''%case = type {i32, ptr, ptr, ptr, ptr, ptr, ptr, i64, i64, i64, i64, ptr, ptr}
declare double @llvm.fmuladd.f64(double, double, double)
declare <4 x double> @llvm.masked.gather.v4f64.v4p0(<4 x ptr>, i32 immarg, <4 x i1>, <4 x double>)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
define i1 @check_array(ptr %actual, ptr %expected, ptr %written, i64 %length) {
entry: br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %all = phi i1 [true, %entry], [%ok, %loop]
 %ap = getelementptr double, ptr %actual, i64 %i
 %ep = getelementptr double, ptr %expected, i64 %i
 %wp = getelementptr i8, ptr %written, i64 %i
 %a = load double, ptr %ap
 %e = load double, ptr %ep
 %w = load i8, ptr %wp
 %modified = icmp ne i8 %w, 0
 %abits = bitcast double %a to i64
 %ebits = bitcast double %e to i64
 %bits_equal = icmp eq i64 %abits, %ebits
 %exact = fcmp oeq double %a, %e
 %an = fcmp uno double %a, %a
 %en = fcmp uno double %e, %e
 %nan = and i1 %an, %en
 %delta = fsub double %a, %e
 %pos = fcmp oge double %delta, 0.0
 %minus = fsub double 0.0, %delta
 %absolute = select i1 %pos, double %delta, double %minus
 %epos = fcmp oge double %e, 0.0
 %em = fsub double 0.0, %e
 %ea = select i1 %epos, double %e, double %em
 %scale = fadd double %ea, 1.0
 %tol = fmul double %scale, 1.000000e-10
 %close = fcmp ole double %absolute, %tol
 %finite = fcmp olt double %ea, 0x7FF0000000000000
 %close_finite = and i1 %close, %finite
 %kinds = or i1 %exact, %nan
 %numeric = or i1 %kinds, %close_finite
 %eq = select i1 %modified, i1 %numeric, i1 %bits_equal
 %ok = and i1 %all, %eq
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, %length
 br i1 %done, label %exit, label %loop
exit: ret i1 %ok
}
'''
    rows = []
    for i, (n, seed, alias, a, v, rhs, output, ea, ev, touched) in enumerate(cases()):
        a, ea = [3000.0, -3001.0, 3002.0, -3003.0, *a], [3000.0, -3001.0, 3002.0, -3003.0, *ea]
        mask_a = bytes(int(j - 4 in touched) for j in range(len(a)))
        mask_v = bytes(int(output <= j < output + n) for j in range(len(v)))
        prefix += doubles(f'a{i}', a, mutable=True) + doubles(f'v{i}', v, mutable=True)
        prefix += doubles(f'initial_a{i}', a) + doubles(f'initial_v{i}', v)
        prefix += doubles(f'expected_a{i}', ea) + doubles(f'expected_v{i}', ev)
        prefix += byte_global(f'mask_a{i}', mask_a) + byte_global(f'mask_v{i}', mask_v)
        rows.append(f'%case {{i32 {n}, ptr @a{i}, ptr @v{i}, ptr @initial_a{i}, ptr @initial_v{i}, '
                    f'ptr @expected_a{i}, ptr @expected_v{i}, i64 {len(a)}, i64 {len(v)}, '
                    f'i64 {rhs}, i64 {output}, ptr @mask_a{i}, ptr @mask_v{i}}}')
    prefix += f'@rows = private constant [{len(rows)} x %case] [' + ','.join(rows) + ']\n'
    before = ''.join(field(i, kind, name) for i, (kind, name) in enumerate([
        ('i32', 'n'), ('ptr', 'a'), ('ptr', 'v'), ('ptr', 'initial_a'), ('ptr', 'initial_v'),
        ('ptr', 'expected_a'), ('ptr', 'expected_v'), ('i64', 'alength'), ('i64', 'vlength'),
        ('i64', 'rhs'), ('i64', 'output'), ('ptr', 'mask_a'), ('ptr', 'mask_v')]))
    before += ''' %abytes = shl i64 %alength, 3
 %vbytes = shl i64 %vlength, 3
 call void @llvm.memcpy.p0.p0.i64(ptr %a, ptr %initial_a, i64 %abytes, i1 false)
 call void @llvm.memcpy.p0.p0.i64(ptr %v, ptr %initial_v, i64 %vbytes, i1 false)
 %matrix = getelementptr double, ptr %a, i64 4
 %r = getelementptr double, ptr %v, i64 %rhs
 %g = getelementptr double, ptr %v, i64 %output'''
    after = ''' %aok = call i1 @check_array(ptr %a, ptr %expected_a, ptr %mask_a, i64 %alength)
 %vok = call i1 @check_array(ptr %v, ptr %expected_v, ptr %mask_v, i64 %vlength)
 %ok = and i1 %aok, %vok'''
    main = main_loop(len(rows), bodies, before, ' call void @$label(i32 %n, ptr %matrix, ptr %r, ptr %g)', after)
    return prefix + ''.join(bodies.values()) + main + attrs, len(rows), hashes


def omitted_store(body):
    return re.sub(r'(?m)^[ \t]*store double %[^\n]+\n', '', body, count=1)


def wrong_address(body):
    # The first scalar matrix load is reached only for n>=2. Its next double
    # is allocated in every such scenario; preserve defined execution while
    # changing the observed cell, independently of address-expression spelling.
    assert '%lsr_wrong_address' not in body
    return re.sub(r'(?m)^([ \t]*)(%[\w.]+ = load double, ptr )(%[\w.]+)([^\n]*)$',
                  lambda m: f'{m[1]}%lsr_wrong_address = getelementptr i8, ptr {m[3]}, i64 8\n'
                            f'{m[1]}{m[2]}%lsr_wrong_address{m[4]}', body, count=1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ('comparison-dir', 'projected-dir', 'output-dir', 'llvm-opt'):
        parser.add_argument('--' + option, type=Path, required=True)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    proof = json.loads((args.projected_dir / 'report.json').read_text())
    baseline = json.loads((args.comparison_dir / 'report.json').read_text())
    revision = subprocess.check_output(['git', '-C', str(args.python_root), 'rev-parse', 'HEAD'], text=True).strip()
    if revision != proof['python_revision'] or revision != baseline['python_revision']:
        parser.error('Python reference changed')
    identity = 'case-00084'
    evidence = next(c for c in proof['cases'] if c['directory'] == identity)
    assert evidence['llvm_verified'] and not evidence['baseline_output_superseded']
    graph_accounted = evidence.get('graph_accounted', evidence['graph_matches'])
    saved, projected = args.comparison_dir / identity, args.projected_dir / identity
    saved = current_sources(saved, projected, evidence)
    assert digest(saved / 'input.ll') == evidence['input_sha256']
    for version in ('python', 'rust'):
        assert digest(saved / f'{version}.ll') == evidence['source_sha256'][version]
        assert digest(projected / f'{version}-projected.ll') == evidence['projection_sha256'][version]
    assert unnamed((saved / 'rust-output.ll').read_text()) == (saved / 'rust.ll').read_text()
    args.output_dir.mkdir(parents=True, exist_ok=False)
    source, count, hashes = program(saved, projected)
    path = args.output_dir / 'Cholesky.ll'
    path.write_text(source)
    result = verify_run(args.llvm_opt, path)
    if result.returncode:
        raise ValueError(f'Cholesky oracle failed: {result.returncode}: {result.stderr[:400]}')
    for version in ('rust', 'python_projected'):
        for label, mutate in [('omitted-store', omitted_store), ('wrong-address', wrong_address)]:
            path = args.output_dir / f'{version}-{label}.ll'
            path.write_text(replace_function(source, version, mutate))
            if verify_run(args.llvm_opt, path).returncode != 1:
                raise ValueError('defined control did not fail its oracle')
    report = {'python_revision': revision, 'directory': identity, 'function': 'Crystal_Cholesky',
              'graph_matches': evidence['graph_matches'], 'graph_accounted': graph_accounted,
              'scenarios': count, 'calls': count * 5,
              'negative_controls': 4, 'source_sha256': hashes,
              'scope': 'All five actual bodies checked against independent scalar matrix/vector memory effects with FMA/IEEE division. n=1..12 uses ordinary SPD matrices; n=13,15,16,17,23,24,31,32,33 uses explicitly larger allocations with fixed 12-column address stride, exercising LLVM-defined overlapping row layouts without claiming original C subarray indexing defined. RHS/output vectors are separate, identical, or overlap by one double in either direction. Every cell checked: exact bits outside the write footprint; modified finite values use 1e-10*(1+abs(expected)) tolerance and NaN/Inf classification. NaN payloads and FP exception state are not observed. '
                       + ('Full graph pairing is accounted for with separately audited original promises.' if graph_accounted else 'Full graph review remains open.'),
              'artifacts': {p.name: digest(p) for p in args.output_dir.glob('*.ll')}}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print('Cholesky:', count * 5, 'actual/source/projected calls; four defined controls pass;',
          'graph accounted for' if graph_accounted else 'graph review remains open')


if __name__ == '__main__':
    main()

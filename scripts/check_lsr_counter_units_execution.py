#!/usr/bin/env python3
"""Execute actual Crystal_pow bodies after bounded counter-unit projection."""
import argparse
import json
import math
from pathlib import Path
import re
import subprocess
import sys

sys.dont_write_bytecode = True
from check_lsr_pointer_increment_execution import digest  # noqa: E402
from check_lsr_pointer_phase_execution import current_sources, functions, replace_function, verify_run  # noqa: E402
from check_lsr_stable_base_execution import double, main_loop, field  # noqa: E402
from review_lsr_promises import unnamed  # noqa: E402


def program(saved, projected):
    bodies, attrs, hashes = functions(saved, projected, 'Crystal_pow', {'pow', 'llvm.fmuladd.f64'})
    prefix = '''%case = type {i32, ptr, double}
declare double @pow(double noundef, double noundef)
declare double @llvm.fmuladd.f64(double, double, double)
'''
    rows = []
    for n in range(4, 13):
        for pattern in range(8):
            for seed in (0, 1, 17, 127, 255):
                if pattern < 3:
                    values = [((i * 37 + seed) % 257) / (1.0, 17.0, 257.0)[pattern] for i in range(n)]
                elif pattern < 6:
                    values = [(0.0, -1e-6, -1.0)[pattern - 3]] * n
                else:
                    values = [(float('nan'), float('inf'), -float('inf'), 1e300, 1e-300)[(i + seed) % 5] for i in range(n)]
                    if pattern == 7:
                        values[3] = float(seed + 1)
                x = (values[3] + 1e-6) * 0.5  # fmuladd(x,1,c) rounds as x+c.
                try:
                    expected = math.pow(x, 0.01) * 1.2
                except ValueError:
                    expected = float('nan')
                data = [37.0, -19.0, *values, 11.0, 13.0, 17.0, 23.0]
                index = len(rows)
                prefix += f'@data{index} = private constant [{len(data)} x double] [' + ','.join('double ' + double(v) for v in data) + '], align 16\n'
                rows.append(f'%case {{i32 {n}, ptr getelementptr (i8, ptr @data{index}, i64 16), double {double(expected)}}}')
    prefix += f'@rows = private constant [{len(rows)} x %case] [' + ','.join(rows) + ']\n'
    before = field(0, 'i32', 'n') + field(1, 'ptr', 'data') + field(2, 'double', 'expected')
    # All finite positive tests use the same host binary64 libm. Allow a small
    # rounding tolerance across hosts; classify infinities and NaNs explicitly.
    after = ''' %exact = fcmp oeq double %actual, %expected
 %expected_nan = fcmp uno double %expected, %expected
 %actual_nan = fcmp uno double %actual, %actual
 %nan = and i1 %expected_nan, %actual_nan
 %delta = fsub double %actual, %expected
 %positive = fcmp oge double %delta, 0.0
 %negative = fsub double 0.0, %delta
 %absolute = select i1 %positive, double %delta, double %negative
 %close = fcmp ole double %absolute, 1.000000e-12
 %same_kind = or i1 %exact, %nan
 %ok = or i1 %same_kind, %close'''
    main = main_loop(len(rows), bodies, before, ' %actual = call double @$label(i32 %n, ptr %data)', after)
    return prefix + ''.join(bodies.values()) + main + attrs, len(rows), hashes


def wrong_return_address(body):
    return re.sub(r'(getelementptr i8, ptr %[\w.]+, i64 )24(?=\n\s*%[\w.]+ = load double[^\n]*\n\s*ret double)', r'\g<1>16', body, count=1)


def wrong_pow_scale(body):
    return body.replace(', 5.000000e-01', ', 2.500000e-01')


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
    identity = 'case-00085'
    evidence = next(c for c in proof['cases'] if c['directory'] == identity)
    assert evidence['graph_matches'] and evidence['llvm_verified'] and not evidence['baseline_output_superseded']
    saved, projected = args.comparison_dir / identity, args.projected_dir / identity
    saved = current_sources(saved, projected, evidence)
    assert digest(saved / 'input.ll') == evidence['input_sha256']
    for version in ('python', 'rust'):
        assert digest(saved / f'{version}.ll') == evidence['source_sha256'][version]
        assert digest(projected / f'{version}-projected.ll') == evidence['projection_sha256'][version]
    assert unnamed((saved / 'rust-output.ll').read_text()) == (saved / 'rust.ll').read_text()
    args.output_dir.mkdir(parents=True, exist_ok=False)
    source, count, hashes = program(saved, projected)
    path = args.output_dir / 'Crystal_pow.ll'
    path.write_text(source)
    result = verify_run(args.llvm_opt, path)
    if result.returncode:
        raise ValueError(f'actual function oracle failed: {result.returncode}: {result.stderr[:400]}')
    for version in ('rust', 'python_projected'):
        for label, mutate in [('return-address', wrong_return_address), ('pow-scale', wrong_pow_scale)]:
            path = args.output_dir / f'{version}-{label}.ll'
            path.write_text(replace_function(source, version, mutate))
            if verify_run(args.llvm_opt, path).returncode != 1:
                raise ValueError('defined control did not fail its oracle')
    report = {'python_revision': revision, 'directory': identity, 'function': 'Crystal_pow',
              'scenarios': count, 'calls': count * 5, 'negative_controls': 4, 'source_sha256': hashes,
              'scope': 'Actual five bodies with host pow and LLVM fmuladd. Only n=4..12: smaller n leaves the returned stack element uninitialized and larger n exceeds the fixed arrays. Check the returned element against an independent binary64 oracle with NaN/Inf classification and 1e-12 absolute tolerance. All addresses are covered by the graph proof and reduced counter execution; unobserved local stack cells, errno and FP exception state are not separately observed.',
              'artifacts': {p.name: digest(p) for p in args.output_dir.glob('*.ll')}}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print('Crystal_pow:', count * 5, 'actual/source/projected calls; four defined controls pass')


if __name__ == '__main__':
    main()

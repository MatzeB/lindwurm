#!/usr/bin/env python3
"""Review showboard and new_Array2D_double through scoped graph projections."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

sys.dont_write_bytecode = True
from classify_lsr_differences import parse_module, printed  # noqa: E402
from lsr_cleanup_review import delete_unused_pure, share_stable_pure  # noqa: E402
from lsr_fixed_trip_tests import normalize_fixed_trip_tests  # noqa: E402
from lsr_graph_order import equal_under_pure_placement  # noqa: E402
from lsr_pointer_formulas import (  # noqa: E402
    fold_global_byte_bases, move_initial_byte_offset_to_load,
    rebase_constant_address_indices, rebase_global_pointer_origins,
)
from review_lsr_promises import unnamed  # noqa: E402

CASES = {'case-00291': 'showboard', 'case-00369': 'new_Array2D_double'}


def project(module, selected):
    return {'dead_before': delete_unused_pure(module, selected),
            'shared_before': share_stable_pure(module, selected),
            'global_bases': fold_global_byte_bases(module, selected),
            'fixed_trip_tests': normalize_fixed_trip_tests(module, selected),
            'address_indices': rebase_constant_address_indices(module, selected),
            'pointer_origins': rebase_global_pointer_origins(module, selected),
            'initial_load_offset': move_initial_byte_offset_to_load(module, selected),
            'dead_after': delete_unused_pure(module, selected),
            'shared_after': share_stable_pure(module, selected)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--comparison-dir', type=Path, required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    parser.add_argument('--llvm-opt', type=Path, required=True)
    parser.add_argument('--python-root', type=Path, default=Path.home() / 'dev/llparse')
    parser.add_argument('--ledger', type=Path, default=Path(__file__).resolve().parent.parent / 'doc/strength_reduction_cases.json')
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    ledger = json.loads(args.ledger.read_text())
    reference = json.loads((args.comparison_dir / 'report.json').read_text())
    revision = subprocess.check_output(['git', '-C', str(args.python_root), 'rev-parse', 'HEAD'], text=True).strip()
    if revision != ledger['python_revision'] or revision != reference['python_revision']:
        parser.error('Python reference revision changed')
    args.output_dir.mkdir(parents=True, exist_ok=False)
    rows = []
    for identity, selected in CASES.items():
        case = next(c for c in ledger['cases'] if c['directory'] == identity)
        if selected != case['function']:
            raise ValueError('case identity changed')
        saved = args.comparison_dir / identity
        target = args.output_dir / identity
        target.mkdir()
        modules, projections, witnesses, sources = [], {}, {}, {}
        for version in ('python', 'rust'):
            source = (saved / f'{version}.ll').read_text()
            digest = hashlib.sha256(source.encode()).hexdigest()
            if digest != case[f'{version}_sha256']:
                raise ValueError('saved output hash changed')
            sources[version] = digest
            module = parse_module(source)
            projections[version] = project(module, selected)
            witnesses[version] = unnamed(printed(module))
            modules.append(module)
        if not equal_under_pure_placement(*modules, allow_layout=True):
            raise ValueError(f'complete graph does not match: {identity}')
        hashes = {}
        for version, source in witnesses.items():
            path = target / f'{version}-projected.ll'
            path.write_text(source)
            result = subprocess.run([str(args.llvm_opt), '-passes=verify', '-disable-output', str(path)],
                                    capture_output=True, timeout=30, check=True)
            (target / f'{version}-verify.stderr').write_bytes(result.stderr)
            hashes[version] = hashlib.sha256(path.read_bytes()).hexdigest()
        row = {'directory': identity, 'function': selected, 'source_sha256': sources,
               'input_sha256': hashlib.sha256((saved / 'input.ll').read_bytes()).hexdigest(),
               'projections': projections, 'projection_sha256': hashes, 'llvm_verified': True,
               'scope': 'All flags and opaque operations retained; only checked pointer/exit projections plus stable pure sharing.'}
        rows.append(row)
        print(identity, 'full module graph matches; both projections LLVM-verify', flush=True)
    (args.output_dir / 'report.json').write_text(json.dumps({'python_revision': revision, 'cases': rows}, indent=2) + '\n')


if __name__ == '__main__':
    main()

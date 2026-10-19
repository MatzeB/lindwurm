#!/usr/bin/env python3
"""Review saved pointer differences through scoped graph projections."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

sys.dont_write_bytecode = True
from classify_lsr_differences import parse_module, printed  # noqa: E402
from check_lsr_cleanup_review import links  # noqa: E402
from lsr_cleanup_review import (  # noqa: E402
    collapse_empty_forwarders, delete_unused_pure,
    share_dominating_integer_casts, share_stable_pure,
)
from lsr_fixed_trip_tests import normalize_fixed_trip_tests  # noqa: E402
from lsr_graph_order import equal_under_pure_placement  # noqa: E402
from lsr_pointer_formulas import (  # noqa: E402
    advance_inverse_pointer_origins,
    commute_constant_byte_offsets, fold_global_byte_bases, fold_stable_constant_byte_offsets,
    hoist_plain_pointer_updates,
    move_initial_byte_offset_to_load,
    rebase_constant_address_indices, rebase_global_pointer_origins, rebase_stable_pointer_origins,
    rebase_load_pointer_counters, remove_stable_zero_byte_offsets, reuse_pointer_increment_for_reads,
    split_shared_global_byte_bases,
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


def project_pointer_family(module, selected):
    stages = {'inverse_pointer_phase': advance_inverse_pointer_origins(module, selected)}
    stages.update(project(module, selected))
    stages['indexed_pointer_origins'] = rebase_stable_pointer_origins(module, selected)
    stages['commute_offsets'] = commute_constant_byte_offsets(module, selected)
    stages['load_pointer_counter'] = rebase_load_pointer_counters(module, selected)
    stages['reuse_pointer_increment'] = reuse_pointer_increment_for_reads(module, selected)
    stages['reuse_consumed_pointer_increment'] = reuse_pointer_increment_for_reads(
        module, selected, allow_consumed_loads=True)
    stages['shared_global_bases'] = split_shared_global_byte_bases(module, selected)
    stages['shared_stable_bases'] = split_shared_global_byte_bases(module, selected, allow_stable_roots=True)
    stages['tested_address_indices'] = rebase_constant_address_indices(module, selected, allow_eq_tests=True)
    stages['pointer_update_placement'] = hoist_plain_pointer_updates(module, selected)
    stages['constant_byte_offsets'] = fold_stable_constant_byte_offsets(module, selected)
    stages['zero_byte_offsets'] = remove_stable_zero_byte_offsets(module, selected)
    stages['dead_final'] = delete_unused_pure(module, selected)
    stages['shared_final'] = share_stable_pure(module, selected)
    stages['dominating_casts'] = share_dominating_integer_casts(module, selected)
    stages['forwarders'] = collapse_empty_forwarders(module, selected)
    return stages


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--comparison-dir', type=Path, required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    parser.add_argument('--llvm-opt', type=Path, required=True)
    parser.add_argument('--python-root', type=Path, default=Path.home() / 'dev/llparse')
    parser.add_argument('--ledger', type=Path, default=Path(__file__).resolve().parent.parent / 'doc/strength_reduction_cases.json')
    scope = parser.add_mutually_exclusive_group()
    scope.add_argument('--pointer-family', action='store_true', help='Triage all pointer leads; leave unmatched graphs open')
    scope.add_argument('--all-open', action='store_true', help='Triage every open saved case under the pointer-family rules')
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    ledger = json.loads(args.ledger.read_text())
    reference = json.loads((args.comparison_dir / 'report.json').read_text())
    revision = subprocess.check_output(['git', '-C', str(args.python_root), 'rev-parse', 'HEAD'], text=True).strip()
    if revision != ledger['python_revision'] or revision != reference['python_revision']:
        parser.error('Python reference revision changed')
    args.output_dir.mkdir(parents=True, exist_ok=False)
    rows = []
    if args.all_open:
        selected_cases = [(c['directory'], c['function']) for c in ledger['cases'] if c['review'] == 'open']
    elif args.pointer_family:
        selected_cases = [(c['directory'], c['function']) for c in ledger['cases']
                          if c['group'] == 'pointer_phase_or_sharing_review' or c.get('pointer_family_review')]
    else:
        selected_cases = CASES.items()
    family_rules = args.pointer_family or args.all_open
    superseded = ledger.get('current_increment_milestone', {}).get('changed_cases', [])
    for identity, selected in selected_cases:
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
            links(module)
            projections[version] = (project_pointer_family if family_rules else project)(module, selected)
            links(module)
            witnesses[version] = unnamed(printed(module))
            modules.append(module)
        matched = equal_under_pure_placement(*modules, allow_layout=True)
        if not matched and not family_rules:
            raise ValueError(f'complete graph does not match: {identity}')
        hashes = {}
        for version, source in (witnesses.items() if matched else []):
            path = target / f'{version}-projected.ll'
            path.write_text(source)
            result = subprocess.run([str(args.llvm_opt), '-passes=verify', '-disable-output', str(path)],
                                    capture_output=True, timeout=30, check=True)
            (target / f'{version}-verify.stderr').write_bytes(result.stderr)
            hashes[version] = hashlib.sha256(path.read_bytes()).hexdigest()
        row = {'directory': identity, 'function': selected, 'source_sha256': sources,
               'input_sha256': hashlib.sha256((saved / 'input.ll').read_bytes()).hexdigest(),
               'projections': projections, 'projection_sha256': hashes, 'llvm_verified': matched,
               'graph_matches': matched, 'review': 'graph_match_needs_execution' if matched else 'open',
               'baseline_output_superseded': identity in superseded,
               'scope': 'All flags and opaque operations retained; only checked pointer/exit projections plus stable pure sharing.'}
        rows.append(row)
        print(identity, selected, 'full graphs match; projections LLVM-verify' if matched else 'open', flush=True)
    (args.output_dir / 'report.json').write_text(json.dumps({'python_revision': revision, 'cases': rows}, indent=2) + '\n')


if __name__ == '__main__':
    main()

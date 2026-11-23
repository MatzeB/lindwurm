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
    share_dominating_integer_arithmetic, share_noundef_call_arithmetic,
)
from lsr_fixed_trip_tests import normalize_fixed_trip_tests  # noqa: E402
from lsr_counter_units import scale_private_counters  # noqa: E402
from lsr_counter_negation import hoist_private_counter_negations, rebase_countdowns  # noqa: E402
from lsr_counter_bits import normalize_low_bit_views, share_constant_integer_counters  # noqa: E402
from lsr_counter_phases import (  # noqa: E402
    fold_inverse_integer_offsets, hoist_integer_counter_updates, normalize_fixed_iteration_tests,
    normalize_private_unit_tests, retime_private_update_tests, retime_stored_current_counters,
)
from lsr_affine_counters import (  # noqa: E402
    iteration_updates, normalize_affine_cycles, normalize_affine_observations, normalize_bounded_scaled_tests,
)
from lsr_graph_order import equal_under_pure_placement  # noqa: E402
from lsr_pointer_formulas import (  # noqa: E402
    advance_inverse_pointer_origins,
    commute_constant_byte_offsets, fold_global_byte_bases, fold_stable_constant_byte_offsets,
    hoist_plain_pointer_updates,
    move_initial_byte_offset_to_load,
    rebase_constant_address_indices, rebase_global_pointer_origins, rebase_stable_pointer_origins,
    rebase_load_pointer_counters, remove_stable_zero_byte_offsets, reuse_pointer_increment_for_reads,
    share_stable_pointer_counters, split_shared_global_byte_bases,
)
from review_lsr_promises import pair_projected_graphs, retained_original_overflow, unnamed  # noqa: E402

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
    stages['counter_units'] = scale_private_counters(module, selected)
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
    stages['countdown_sign'] = rebase_countdowns(module, selected)
    stages['counter_initializer_placement'] = hoist_private_counter_negations(module, selected)
    stages['forwarders'] = collapse_empty_forwarders(module, selected)
    stages['pointer_counter_sharing'] = share_stable_pointer_counters(module, selected)
    stages['integer_counter_sharing'] = share_constant_integer_counters(module, selected, updated_views=True)
    stages['low_bit_views'] = normalize_low_bit_views(module, selected)
    stages['counter_dead'] = delete_unused_pure(module, selected)
    stages['counter_shared'] = share_stable_pure(module, selected)
    stages['dominating_arithmetic'] = share_dominating_integer_arithmetic(module, selected)
    stages['arithmetic_casts'] = share_dominating_integer_casts(module, selected)
    stages['arithmetic_dead'] = delete_unused_pure(module, selected)
    return stages


def project_affine_family(module, selected, *, integer_counters=False, scalar_affine=False,
                          range_views=False, comparison_model=False):
    stages = {}
    if range_views:
        from lsr_integer_forms import canonicalize_literal_shifts, prove_bounded_integer_promises
        stages['bounded_integer_promises'] = prove_bounded_integer_promises(module, selected, discharge=comparison_model)
        stages['literal_shift_forms'] = canonicalize_literal_shifts(module, selected)
    stages.update(project_pointer_family(module, selected))
    stages['affine_cycles'] = normalize_affine_cycles(module, selected)
    stages['affine_observations'] = normalize_affine_observations(module, selected)
    stages['bounded_scaled_tests'] = normalize_bounded_scaled_tests(module, selected)
    stages['affine_dead'] = delete_unused_pure(module, selected)
    updates = iteration_updates(module, selected)
    stages['affine_shared'] = share_stable_pure(module, selected, excluded=updates)
    stages['affine_dominating'] = share_dominating_integer_arithmetic(module, selected, excluded=updates)
    stages['affine_dead_after'] = delete_unused_pure(module, selected)
    stages['private_update_test_phases'] = retime_private_update_tests(module, selected)
    if integer_counters:
        stages['stored_current_phases'] = retime_stored_current_counters(module, selected)
        stages['private_unit_tests'] = normalize_private_unit_tests(module, selected)
        stages['integer_update_placement'] = hoist_integer_counter_updates(module, selected)
        stages['noundef_call_arithmetic'] = share_noundef_call_arithmetic(module, selected)
    stages['inverse_integer_offsets'] = fold_inverse_integer_offsets(module, selected)
    stages['fixed_iteration_tests'] = normalize_fixed_iteration_tests(module, selected)
    if scalar_affine:
        from lsr_affine_counters import normalize_scalar_affine_views
        from lsr_pointer_formulas import associate_single_use_byte_geps
        stages['single_use_byte_association'] = associate_single_use_byte_geps(module, selected)
        stages['scalar_affine_views'] = normalize_scalar_affine_views(module, selected)
        stages['scalar_update_placement'] = hoist_integer_counter_updates(module, selected)
    stages['phase_dead'] = delete_unused_pure(module, selected)
    stages['phase_forwarders'] = collapse_empty_forwarders(module, selected)
    if range_views:
        from lsr_pointer_formulas import retime_private_update_loads
        stages['private_load_offsets'] = commute_constant_byte_offsets(module, selected)
        stages['private_update_loads'] = retime_private_update_loads(module, selected)
        stages['private_load_dead'] = delete_unused_pure(module, selected)
    return stages


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--comparison-dir', type=Path, required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    parser.add_argument('--llvm-opt', type=Path, required=True)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument('--ledger', type=Path, default=Path(__file__).resolve().parent.parent / 'doc/strength_reduction_cases.json')
    scope = parser.add_mutually_exclusive_group()
    scope.add_argument('--pointer-family', action='store_true', help='Triage all pointer leads; leave unmatched graphs open')
    scope.add_argument('--all-open', action='store_true', help='Triage every open saved case under the pointer-family rules')
    scope.add_argument('--case', action='append', default=[], help='Review selected saved case IDs under the pointer-family rules')
    parser.add_argument('--allow-retained-promises', action='store_true', help='Audit residual original overflow promises through native identities')
    parser.add_argument('--provenance-binary', type=Path, help='Required with --allow-retained-promises')
    parser.add_argument('--rust-replay', type=Path, help='Use verified current Rust outputs from check_lsr_replay.py; retain the frozen Python reference')
    parser.add_argument('--keep-open-witnesses', action='store_true', help='Verify and save unmatched projections for execution; keep their graph reviews open')
    parser.add_argument('--affine-counters', action='store_true', help='Additionally expose checked i64/byte-pointer cycles through local iteration views')
    parser.add_argument('--integer-counters', action='store_true', help='With --affine-counters, compare private unit-counter tests and literal-step update placement')
    parser.add_argument('--scalar-affine-views', action='store_true', help='With --integer-counters, compare exact-width observed unit phases and plain affine EQ/NE tests')
    parser.add_argument('--range-views', action='store_true', help='With --scalar-affine-views, use proved bounded promises in a separate model; executable witnesses retain promises')
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    ledger = json.loads(args.ledger.read_text())
    if args.allow_retained_promises and not args.provenance_binary:
        parser.error('--allow-retained-promises requires --provenance-binary')
    if set(args.case) - {c['directory'] for c in ledger['cases']}:
        parser.error('unknown selected case ID')
    reference = json.loads((args.comparison_dir / 'report.json').read_text())
    replay = None
    if args.rust_replay:
        replay = json.loads((args.rust_replay / 'report.json').read_text())
        if (Path(replay['baseline']).resolve() != args.comparison_dir.resolve()
                or replay['python_revision'] != reference['python_revision']
                or replay['rust_args'] != reference.get('rust_args', [])):
            parser.error('Rust replay context differs from the saved comparison')
    revision = subprocess.check_output(['git', '-C', str(args.python_root), 'rev-parse', 'HEAD'], text=True).strip()
    if revision != ledger['python_revision'] or revision != reference['python_revision']:
        parser.error('Python reference revision changed')
    args.output_dir.mkdir(parents=True, exist_ok=False)
    rows = []
    if args.all_open:
        selected_cases = [(c['directory'], c['function']) for c in ledger['cases'] if c['review'] == 'open']
    elif args.case:
        selected_cases = [(c['directory'], c['function']) for c in ledger['cases'] if c['directory'] in args.case]
    elif args.pointer_family:
        selected_cases = [(c['directory'], c['function']) for c in ledger['cases']
                          if c['group'] == 'pointer_phase_or_sharing_review' or c.get('pointer_family_review')]
    else:
        selected_cases = CASES.items()
    family_rules = args.pointer_family or args.all_open or bool(args.case)
    if args.affine_counters and not family_rules:
        parser.error('--affine-counters requires --case, --all-open or --pointer-family')
    if args.integer_counters and not args.affine_counters:
        parser.error('--integer-counters requires --affine-counters')
    if args.scalar_affine_views and not args.integer_counters:
        parser.error('--scalar-affine-views requires --integer-counters')
    if args.range_views and not args.scalar_affine_views:
        parser.error('--range-views requires --scalar-affine-views')
    projector = project_affine_family if args.affine_counters else project_pointer_family if family_rules else project
    if args.integer_counters:
        from functools import partial
        projector = partial(project_affine_family, integer_counters=True, scalar_affine=args.scalar_affine_views,
                            range_views=args.range_views, comparison_model=args.range_views)
    witness_projector = (partial(project_affine_family, integer_counters=True, scalar_affine=True, range_views=True)
                         if args.range_views else projector)
    superseded = (set(ledger.get('current_increment_milestone', {}).get('changed_cases', []))
                  | set(ledger.get('current_output_changes', [])))
    for identity, selected in selected_cases:
        case = next(c for c in ledger['cases'] if c['directory'] == identity)
        if selected != case['function']:
            raise ValueError('case identity changed')
        saved = args.comparison_dir / identity
        target = args.output_dir / identity
        target.mkdir()
        modules, projections, witnesses, model_witnesses, witness_projections, sources, original_sources = [], {}, {}, {}, {}, {}, {}
        current = None
        if replay is not None:
            current = next((r for r in replay['cases'] if r['directory'] == identity), None)
            if (current is None or current['function'] != selected or not current['verified']
                    or current['status'] not in ('unchanged', 'changed')):
                raise ValueError('missing or unverified current Rust case')
        for version in ('python', 'rust'):
            source = (saved / f'{version}.ll').read_text()
            digest = hashlib.sha256(source.encode()).hexdigest()
            if digest != case[f'{version}_sha256']:
                raise ValueError('saved output hash changed')
            if current is not None and version == 'rust':
                source = unnamed((args.rust_replay / identity / 'rust-output.ll').read_text())
                digest = hashlib.sha256(source.encode()).hexdigest()
            sources[version] = digest
            original_sources[version] = source
            module = parse_module(source)
            links(module)
            projections[version] = projector(module, selected)
            links(module)
            model_witnesses[version] = unnamed(printed(module))
            if args.range_views:
                executable = parse_module(source)
                witness_projections[version] = witness_projector(executable, selected)
                links(executable)
                assert witness_projections[version]['bounded_integer_promises'] == projections[version]['bounded_integer_promises']
                witnesses[version] = unnamed(printed(executable))
            else:
                witnesses[version] = model_witnesses[version]
            modules.append(module)
        matched = equal_under_pure_placement(*modules, allow_layout=True)
        accounted, changes, pairing_error = matched, [], None
        if not matched and args.allow_retained_promises:
            try:
                paired, preserved, changes = pair_projected_graphs(
                    *(parse_module(original_sources[v]) for v in ('python', 'rust')), selected, projector)
            except ValueError as error:
                pairing_error = str(error)
            else:
                assert paired == projections and preserved == model_witnesses
                native = target / 'rust-output.ll'
                result = subprocess.run([str(args.provenance_binary.resolve()), str(saved / 'input.ll'),
                                         selected, str(native)], capture_output=True, text=True, timeout=120, check=True)
                (target / 'provenance.json').write_text(result.stdout)
                (target / 'rust.stderr').write_text(result.stderr)
                if unnamed(native.read_text()) != original_sources['rust']:
                    raise ValueError('fresh native output differs from saved baseline')
                provenance = {(r['block'], r['position']): r for r in json.loads(result.stdout)['instructions']}
                for change in changes:
                    source = provenance.get((change['block'], change['position']), {})
                    change['provenance'] = source
                    change['accounted'] = retained_original_overflow(change, source)
                accounted = all(c['accounted'] for c in changes)
        if not accounted and not family_rules and not args.keep_open_witnesses:
            raise ValueError(f'complete graph does not match: {identity}')
        hashes, model_hashes = {}, {}
        save_witnesses = accounted or args.keep_open_witnesses
        if current is not None and save_witnesses:
            for name in ('input.ll', 'python.ll'):
                (target / name).write_bytes((saved / name).read_bytes())
            (target / 'rust.ll').write_text(original_sources['rust'])
            (target / 'rust-output.ll').write_bytes((args.rust_replay / identity / 'rust-output.ll').read_bytes())
        for version, source in (witnesses.items() if save_witnesses else []):
            path = target / f'{version}-projected.ll'
            path.write_text(source)
            result = subprocess.run([str(args.llvm_opt), '-passes=verify', '-disable-output', str(path)],
                                    capture_output=True, timeout=30, check=True)
            (target / f'{version}-verify.stderr').write_bytes(result.stderr)
            hashes[version] = hashlib.sha256(path.read_bytes()).hexdigest()
            if args.range_views:
                path = target / f'{version}-model.ll'
                path.write_text(model_witnesses[version])
                subprocess.run([str(args.llvm_opt), '-passes=verify', '-disable-output', str(path)],
                               capture_output=True, timeout=30, check=True)
                model_hashes[version] = hashlib.sha256(path.read_bytes()).hexdigest()
        row = {'directory': identity, 'function': selected, 'source_sha256': sources,
               'input_sha256': hashlib.sha256((saved / 'input.ll').read_bytes()).hexdigest(),
               'projections': projections, 'projection_sha256': hashes, 'llvm_verified': save_witnesses,
               'uses_range_model': args.range_views, 'model_sha256': model_hashes,
               'executable_projections': witness_projections,
               'open_witnesses_saved': args.keep_open_witnesses and not accounted,
               'graph_matches': matched, 'graph_accounted': accounted, 'retained_promises': changes,
               'promise_pairing_declined': pairing_error,
               'review': ('graph_match_needs_execution' if matched else
                          'graph_with_retained_promises_accounted' if accounted else 'open'),
               'baseline_output_superseded': current is None and identity in superseded,
               'scope': ('Executable witnesses retain flags/effects. Comparison-model flag discharges require explicit unconditional operand/result interval proofs; both model and executable files verify. Remaining promise differences require native provenance.'
                         if args.range_views else 'Executable witnesses retain flags/effects. Any promise differences require separate native identity/operand/use/dependency provenance; strict graph matches are reported independently.')}
        if current is not None:
            row['current_outputs_saved'] = save_witnesses
            row['rust_replay'] = {'report': str(args.rust_replay / 'report.json'),
                                  'report_sha256': hashlib.sha256((args.rust_replay / 'report.json').read_bytes()).hexdigest(),
                                  'rust_output_sha256': hashlib.sha256((args.rust_replay / identity / 'rust-output.ll').read_bytes()).hexdigest()}
        rows.append(row)
        status = ('comparison model graphs match; executable/model witnesses LLVM-verify' if matched and args.range_views else
                  'full graphs match; projections LLVM-verify' if matched else
                  'graph accounted with audited retained promises; witnesses LLVM-verify' if accounted else
                  'open; witnesses LLVM-verify' if save_witnesses else 'open')
        print(identity, selected, status, flush=True)
    (args.output_dir / 'report.json').write_text(json.dumps({'python_revision': revision, 'integer_counter_views': args.integer_counters, 'scalar_affine_views': args.scalar_affine_views, 'range_model_views': args.range_views, 'cases': rows}, indent=2) + '\n')


if __name__ == '__main__':
    main()

"""Bind actual/source/projected execution to a complete saved graph review."""
import json
from pathlib import Path
import re
import subprocess
import sys

from check_lsr_pointer_increment_execution import digest
from check_lsr_pointer_differences import extract
from check_lsr_pointer_phase_execution import current_sources, functions
from review_lsr_promises import unnamed


def arguments(parser):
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
    args.output_dir.mkdir(parents=True, exist_ok=False)
    return args, proof


def reviewed_functions(args, proof, identity, name, dependencies):
    evidence = next(c for c in proof['cases'] if c['directory'] == identity)
    assert evidence['function'] == name and evidence['llvm_verified'] and evidence['graph_accounted']
    assert not evidence['baseline_output_superseded']
    projected = args.projected_dir / identity
    saved = current_sources(args.comparison_dir / identity, projected, evidence)
    assert digest(saved / 'input.ll') == evidence['input_sha256']
    for version in ('python', 'rust'):
        assert digest(saved / f'{version}.ll') == evidence['source_sha256'][version]
        assert digest(projected / f'{version}-projected.ll') == evidence['projection_sha256'][version]
    assert unnamed((saved / 'rust-output.ll').read_text()) == (saved / 'rust.ll').read_text()
    return (*functions(saved, projected, name, dependencies), (saved / 'input.ll').read_text())


def additional_function(source, name, renamed, dependencies, first_group):
    """Keep a helper's semantic attributes in a disjoint group-number range."""
    body, groups = extract(source, name, renamed, dependencies)
    mapping = {number: str(first_group + i) for i, number in enumerate(sorted(groups))}
    body = re.sub(r' #(\d+)', lambda m: ' #' + mapping[m[1]], body)
    attrs = ''.join(f'attributes #{mapping[number]} = {{ {attributes} }}\n' for number, attributes in groups.items())
    return body, attrs, first_group + len(groups)

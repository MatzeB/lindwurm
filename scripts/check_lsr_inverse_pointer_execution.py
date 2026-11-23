#!/usr/bin/env python3
"""Execute actual alabel bodies, checking scan phase, escaped label and output."""
import argparse
import json
from pathlib import Path
import re
import struct
import subprocess
import sys

sys.dont_write_bytecode = True
from check_lsr_pointer_increment_execution import byte_global, digest  # noqa: E402
from check_lsr_pointer_phase_execution import functions, replace_function, verify_run  # noqa: E402
from review_lsr_promises import unnamed  # noqa: E402

SPACE = {9, 10, 11, 12, 13, 32, 160}
FIELDS = [('font_id', 'i32'), ('font_size', 'i32'), ('text_rotation', 'float'),
          ('last_x', 'i32'), ('x_input_min', 'double'), ('x_scale', 'double'), ('x_output_min', 'double'),
          ('last_y', 'i32'), ('y_input_min', 'double'), ('y_scale', 'double'), ('y_output_min', 'double')]
STYLES = [(3, 10, .25, 30, 10., 2., 100., 70, 10., 2., 200.),
          (-7, 8, -.5, -15, 3.5, 2., -20.25, 11, -2.5, 4., -7.75),
          (0, 16, 1.125, 100, -4., -4., 10., -30, 2., -2., 40.),
          (15, 20, -0., -3, -8., 1., .5, -5, -9., .5, -10.)]
MARKER = b'LSR_LABEL\n'


def cases():
    horizontal, vertical = [114, 99, 108, 0, -1], [116, 99, 98, 0, -1]
    result = [(bytes([b]), horizontal[b % 5], vertical[(b // 5) % 5], b % 4) for b in range(256)]
    for text in [b'', b'hello', b' space tail ', b'\t\nhello\t\nworld', b'prefix\0ignored', b'\x80\xff']:
        result += [(text, a, b, style) for a in horizontal for b in vertical for style in range(4)]
    spaces = sorted(SPACE)
    for length in (0, 1, 2, 7, 16, 63):
        prefix = bytes(spaces[i % len(spaces)] for i in range(length))
        for suffix in (b'Label', b'\0ignored', b'\xffTail'):
            result += [(prefix + suffix, horizontal[length % 5], vertical[(length + 2) % 5], style) for style in range(4)]
    return result


def literal(value, kind):
    return str(value) if kind == 'i32' else format(value, '.17e')


def expected_output(case):
    text, a, b, style = case
    text = text.split(b'\0')[0]
    while text and text[0] in SPACE:
        text = text[1:]
    if not text:
        return b''
    font, size, rotation, x, xmin, xs, xo, y, ymin, ys, yo = STYLES[style]
    rotation = struct.unpack('<f', struct.pack('<f', rotation))[0]
    h = 2 if a == 114 else int(a == 99)
    height = 1.1 if b == 116 else (.5 if b == 99 else 0.)
    xp = int((x - xmin) / xs + xo)
    yp = int((height * size) * 72. / 80. + ((y - ymin) / ys + yo))
    return f'4 {h} {font} {size} 0 0 0 {rotation:.3f} 0 8 8 {xp} {yp} '.encode() + text + b'\x01\n'


def oracle(stdout):
    parts = stdout.split(MARKER)
    scenarios = cases()
    if parts[0] or len(parts) != 1 + len(scenarios) * 5:
        return False
    return all(part == expected_output(case) for i, case in enumerate(scenarios)
               for part in parts[1 + i * 5:1 + (i + 1) * 5])


def program(saved, projected):
    globals_source = (saved / 'input.ll').read_text()
    fmt = next(line for line in globals_source.splitlines() if line.startswith('@.str ='))
    dependencies = {'.str', 'draw_line', '__ctype_b_loc', 'printf', *(name for name, _ in FIELDS)}
    bodies, attrs, hashes = functions(saved, projected, 'alabel', dependencies)
    kinds = ','.join(kind for _, kind in FIELDS)
    prefix = fmt + '\n%style = type {' + kinds + '}\n'
    prefix += '@styles = private constant [4 x %style] [' + ','.join(
        '%style {' + ','.join(kind + ' ' + literal(value, kind) for value, (_, kind) in zip(style, FIELDS, strict=True)) + '}'
        for style in STYLES) + ']\n'
    for name, kind in FIELDS:
        prefix += f'@{name} = global {kind} {literal(0, kind)}, align 8\n'
    flags = [8192 if i & 255 in SPACE else 0 for i in range(-128, 256)]
    prefix += '@ctype = private constant [384 x i16] [' + ','.join(f'i16 {v}' for v in flags) + ']\n'
    prefix += '''@ctype_slot = private constant ptr getelementptr (i16, ptr @ctype, i64 128)
@draw_calls = global i32 0
@marker = private constant [10 x i8] c"LSR_LABEL\\00"
declare i32 @puts(ptr)
declare i32 @printf(ptr, ...)
define ptr @__ctype_b_loc() { ret ptr @ctype_slot }
define i32 @draw_line(...) {
 %old = load i32, ptr @draw_calls
 %new = add i32 %old, 1
 store i32 %new, ptr @draw_calls
 ret i32 0
}
'''
    setup = ['define void @setup(i32 %style) {', 'entry:', ' store i32 0, ptr @draw_calls',
             ' %values = getelementptr [4 x %style], ptr @styles, i32 0, i32 %style']
    check = ['define i1 @unchanged(i32 %style) {', 'entry:',
             ' %values = getelementptr [4 x %style], ptr @styles, i32 0, i32 %style',
             ' %calls = load i32, ptr @draw_calls', ' %draw_ok = icmp eq i32 %calls, 1']
    previous = '%draw_ok'
    for i, (name, kind) in enumerate(FIELDS):
        load = [f' %p{i} = getelementptr %style, ptr %values, i32 0, i32 {i}', f' %v{i} = load {kind}, ptr %p{i}']
        setup += load + [f' store {kind} %v{i}, ptr @{name}']
        check += load + [f' %g{i} = load {kind}, ptr @{name}']
        if kind == 'i32':
            check += [f' %eq{i} = icmp eq i32 %v{i}, %g{i}']
        else:
            integer = 'i32' if kind == 'float' else 'i64'
            check += [f' %vb{i} = bitcast {kind} %v{i} to {integer}', f' %gb{i} = bitcast {kind} %g{i} to {integer}',
                      f' %eq{i} = icmp eq {integer} %vb{i}, %gb{i}']
        check += [f' %all{i} = and i1 {previous}, %eq{i}']
        previous = f'%all{i}'
    prefix += '\n'.join([*setup, ' ret void', '}', *check, f' ret i1 {previous}', '}']) + '\n'
    rows = []
    for i, (text, a, b, style) in enumerate(cases()):
        assert len(text) < 127 and MARKER not in text
        prefix += byte_global(f'text{i}', text + bytes(128 - len(text)))
        rows.append(f'{{ptr, i32, i32, i32}} {{ptr @text{i}, i32 {a}, i32 {b}, i32 {style}}}')
    prefix += f'@rows = private constant [{len(rows)} x {{ptr, i32, i32, i32}}] [' + ','.join(rows) + ']\n'
    main = ['define i32 @main() {', 'entry: br label %loop', 'loop:',
            ' %i = phi i64 [0, %entry], [%next, %loop]', ' %all = phi i1 [true, %entry], [%ok, %loop]',
            f' %row = getelementptr [{len(rows)} x {{ptr, i32, i32, i32}}], ptr @rows, i64 0, i64 %i',
            ' %text = load ptr, ptr %row']
    for i, label in enumerate(('a', 'b', 'style'), 1):
        main += [f' %{label}p = getelementptr {{ptr, i32, i32, i32}}, ptr %row, i32 0, i32 {i}',
                 f' %{label} = load i32, ptr %{label}p']
    previous = '%all'
    for label in bodies:
        main += [' call void @setup(i32 %style)', f' %marker_{label} = call i32 @puts(ptr @marker)',
                 f' %r_{label} = call i32 @{label}(i32 %a, i32 %b, ptr %text)',
                 f' %return_{label} = icmp eq i32 %r_{label}, 0', f' %state_{label} = call i1 @unchanged(i32 %style)',
                 f' %eq_{label} = and i1 %return_{label}, %state_{label}',
                 f' %all_{label} = and i1 {previous}, %eq_{label}']
        previous = f'%all_{label}'
    main += [f' %ok = and i1 {previous}, true', ' %next = add i64 %i, 1',
             f' %done = icmp eq i64 %next, {len(rows)}', ' br i1 %done, label %exit, label %loop',
             'exit: %status = select i1 %ok, i32 0, i32 1', ' ret i32 %status', '}']
    return prefix + ''.join(bodies.values()) + '\n'.join(main) + '\n' + attrs, len(rows), hashes


def wrong_liveout(body):
    match = re.search(r'(?m)^([ \t]*)(%[\w.]+ = tail call [^\n]*@printf\([^\n]*, ptr noundef nonnull )(%[\w.]+)(\)[^\n]*)$', body)
    if match is None:
        raise ValueError('missing escaped label pointer')
    line = f'{match[1]}%wrong_label = getelementptr i8, ptr {match[3]}, i64 1\n'
    line += match[1] + match[2] + '%wrong_label' + match[4]
    return body[:match.start()] + line + body[match.end():]


def omitted_draw(body):
    return re.sub(r'(?m)^[ \t]*%[\w.]+ = tail call i32 \(\.\.\.\) @draw_line\(\)[^\n]*\n', '', body, count=1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ('comparison-dir', 'projected-dir', 'output-dir', 'llvm-opt'):
        parser.add_argument('--' + option, type=Path, required=True)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    proof = json.loads((args.projected_dir / 'report.json').read_text())
    reference = json.loads((args.comparison_dir / 'report.json').read_text())
    revision = subprocess.check_output(['git', '-C', str(args.python_root), 'rev-parse', 'HEAD'], text=True).strip()
    if revision != proof['python_revision'] or revision != reference['python_revision']:
        parser.error('Python reference changed')
    evidence = next(c for c in proof['cases'] if c['directory'] == 'case-00304')
    assert evidence['function'] == 'alabel' and evidence['graph_matches'] and evidence['llvm_verified']
    saved, projected = args.comparison_dir / 'case-00304', args.projected_dir / 'case-00304'
    assert digest(saved / 'input.ll') == evidence['input_sha256']
    for label in ('python', 'rust'):
        assert digest(saved / f'{label}.ll') == evidence['source_sha256'][label]
        assert digest(projected / f'{label}-projected.ll') == evidence['projection_sha256'][label]
    assert unnamed((saved / 'rust-output.ll').read_text()) == (saved / 'rust.ll').read_text()
    args.output_dir.mkdir(parents=True, exist_ok=False)
    source, count, hashes = program(saved, projected)
    path = args.output_dir / 'alabel.ll'
    path.write_text(source)
    result = verify_run(args.llvm_opt, path)
    if result.returncode or not oracle(result.stdout):
        raise ValueError(f'actual label output/state oracle failed: {result.returncode}: {result.stderr[:300]}')
    for label in ('rust', 'python_projected'):
        for kind, mutate in [('wrong-liveout', wrong_liveout), ('omitted-draw', omitted_draw)]:
            path = args.output_dir / f'{label}-{kind}.ll'
            path.write_text(replace_function(source, label, mutate))
            result = verify_run(args.llvm_opt, path)
            if kind == 'wrong-liveout' and (result.returncode or oracle(result.stdout)):
                raise ValueError('defined escaped-pointer control did not fail stdout oracle')
            if kind == 'omitted-draw' and (result.returncode != 1 or not oracle(result.stdout)):
                raise ValueError('omitted draw did not fail only the event-count oracle')
    report = {'python_revision': revision, 'directory': 'case-00304', 'scenarios': count,
              'calls': count * 5, 'source_sha256': hashes, 'negative_controls': 4,
              'scope': 'Actual five alabel bodies with host printf and controlled ctype/draw interfaces; finite numeric styles with nonzero scales, all byte values, whitespace prefixes, embedded zeroes and live-out label bytes. Check stdout, globals, return values and draw counts. General draw_line effects and undefined numeric inputs are not executed.',
              'artifacts': {p.name: digest(p) for p in args.output_dir.glob('*.ll')}}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print('alabel:', count * 5, 'actual/source/projected calls; four defined live-out/event controls pass', flush=True)


if __name__ == '__main__':
    main()

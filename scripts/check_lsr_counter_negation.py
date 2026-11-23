#!/usr/bin/env python3
"""Check the sign-projection, range-proof and native-provenance boundaries."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from check_lsr_cleanup_review import links  # noqa: E402
from classify_lsr_differences import parse_module, printed  # noqa: E402
from lsr_cleanup_review import collapse_empty_forwarders  # noqa: E402
from lsr_counter_negation import (  # noqa: E402
    discharge_nonnegative_extensions, hoist_private_counter_negations, rebase_countdowns,
)
from review_lsr_counter_negation import pair_graphs, retained  # noqa: E402

COUNTDOWN = """
define i8 @f(i8 noundef %start, ptr %out) {
entry: br label %loop
loop:
 %counter = phi i8 [%start, %entry], [%next, %loop]
 store i8 7, ptr %out
 %next = add i8 %counter, -1
 %test = icmp ne i8 %next, 0
 br i1 %test, label %loop, label %exit
exit: ret i8 0
}
"""


CONDITIONAL = '''define i8 @f(i8 %start, i1 %enter, ptr %out) {
entry: br i1 %enter, label %loop, label %bypass
loop:
 %counter = phi i8 [%start, %entry], [%next, %loop]
 %old = load i8, ptr %out
 %count = add i8 %old, 1
 store i8 %count, ptr %out
 %next = add i8 %counter, -1
 %test = icmp ne i8 %next, 0
 br i1 %test, label %loop, label %exit
exit: ret i8 %count
bypass: ret i8 42
}
'''


def conditional_checks(args):
    module = parse_module(CONDITIONAL)
    assert len(rebase_countdowns(module, 'f')) == 1
    links(module)
    projected = printed(module)
    isolated = CONDITIONAL.replace('label %loop, label %bypass', 'label %init, label %bypass').replace(
        'loop:\n', 'init: %initial = sub i8 0, %start\n br label %loop\nloop:\n').replace(
        '[%start, %entry]', '[%initial, %init]').replace('%counter, -1', '%counter, 1')
    module = parse_module(isolated)
    assert hoist_private_counter_negations(module, 'f') == 1
    assert collapse_empty_forwarders(module, 'f') == 1
    links(module)
    isolated_output = printed(module)
    from lsr_graph_order import equal_under_pure_placement
    assert equal_under_pure_placement(parse_module(projected), parse_module(isolated_output))
    guards = [isolated.replace('%initial = sub', '%initial = sub nsw'),
              isolated.replace('%initial = sub', '%initial = sub nuw'),
              isolated.replace('sub i8 0,', 'sub i8 1,'),
              isolated.replace('0, %start\n', '0, %start, !test !0\n') + '!0 = !{}\n',
              isolated.replace('init: %initial', 'init: store i8 0, ptr %out\n %initial'),
              isolated.replace('bypass: ret i8 42', 'bypass: br label %init'),
              isolated.replace('entry: br i1 %enter, label %init, label %bypass', 'entry: br label %init'),
              isolated.replace('exit: ret i8 %count', 'exit: ret i8 %initial')]
    invoke = isolated.replace('entry: br', '''entry: %root = invoke i8 @source() to label %normal unwind label %exception
normal: br''').replace('sub i8 0, %start', 'sub i8 0, %root').replace(') {', ') personality ptr @__gxx_personality_v0 {')
    invoke = 'declare i8 @source()\ndeclare i32 @__gxx_personality_v0(...)\n' + invoke.replace(
        'bypass: ret i8 42', 'bypass: ret i8 42\nexception: %pad = landingpad { ptr, i32 } cleanup\n ret i8 0')
    guards.append(invoke)
    for source in guards:
        module = parse_module(source)
        before = printed(module)
        assert hoist_private_counter_negations(module, 'f') == 0
        assert printed(module) == before
        links(module)
    print('conditional countdown: matched entry placement; nine property/effect/availability guards pass')
    if args.llvm_opt:
        from check_lsr_pointer_differences import extract
        from check_lsr_pointer_phase_execution import replace_function, verify_run
        with tempfile.TemporaryDirectory(prefix='lsr-conditional-countdown-') as temp:
            directory = args.output_dir or Path(temp)
            if args.output_dir:
                directory.mkdir(parents=True, exist_ok=False)
            sources = [CONDITIONAL, projected, isolated, isolated_output, *guards]
            for i, source in enumerate(sources):
                path = Path(temp) / f'{i}.ll'
                path.write_text(source)
                subprocess.run([str(args.llvm_opt), '-passes=verify', '-disable-output', str(path)], check=True, capture_output=True, timeout=30)
            text = '@out = global i8 0\n'
            for name, source in [('original', CONDITIONAL), ('projected', projected), ('isolated', isolated), ('hoisted', isolated_output)]:
                text += extract(source, 'f', name, set())[0]
            text += 'define i32 @main() {\nentry:\n'
            previous, calls = 'true', 0
            for start in [*range(256), 'poison', 'undef']:
                for enter in ([False, True] if isinstance(start, int) else [False]):
                    expected = ((131 + start) % 256 if enter else 42)
                    memory = ((131 + start) % 256 if enter else 131)
                    for name in ('original', 'projected', 'isolated', 'hoisted'):
                        k = calls
                        text += f''' store i8 131, ptr @out
 %r{k} = call i8 @{name}(i8 {start}, i1 {str(enter).lower()}, ptr @out)
 %v{k} = load i8, ptr @out
 %ret{k} = icmp eq i8 %r{k}, {expected}
 %mem{k} = icmp eq i8 %v{k}, {memory}
 %both{k} = and i1 %ret{k}, %mem{k}
 %all{k} = and i1 {previous}, %both{k}
'''
                        previous = f'%all{k}'
                        calls += 1
            text += f' %status = select i1 {previous}, i32 0, i32 1\n ret i32 %status\n}}\n'
            path = directory / 'conditional-countdown.ll'
            path.write_text(text)
            assert verify_run(args.llvm_opt, path).returncode == 0
            controls = [lambda b: re.sub(r'(?m)^[ \t]*store i8 [^\n]+\n', '', b, count=1),
                        lambda b: b.replace('sub i8 0,', 'sub i8 1,', 1)]
            for i, mutate in enumerate(controls):
                path = directory / f'control-{i}.ll'
                path.write_text(replace_function(text, 'projected', mutate))
                assert verify_run(args.llvm_opt, path).returncode == 1
            report = {'verified_fixtures': len(sources), 'calls': calls, 'negative_controls': 2,
                      'fixture_sha256': [hashlib.sha256(s.encode()).hexdigest() for s in sources],
                      'artifacts': {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in directory.glob('*.ll')}}
            (directory / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
            print(len(sources), 'fixtures LLVM-verify;', calls, 'calls (including bypass poison/undef) and two defined controls pass')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument('--llvm-opt', type=Path)
    parser.add_argument('--output-dir', type=Path)
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    from llvm_ir.instructions import FLAG_NSW, FLAG_NUW

    module = parse_module(COUNTDOWN)
    assert len(rebase_countdowns(module, "f")) == 1
    links(module)
    assert rebase_countdowns(module, "f") == []
    positive = COUNTDOWN.replace("entry: br", "entry: %initial = sub i8 0, %start\n br").replace(
        "[%start, %entry]", "[%initial, %entry]").replace("%counter, -1", "%counter, 1")
    changes, _, promises = pair_graphs(parse_module(COUNTDOWN), parse_module(positive), "f")
    assert len(changes["python"]["counters"]) == 1 and not promises
    for step in (1, 8):
        module = parse_module(COUNTDOWN.replace("%counter, -1", f"%counter, -{step}"))
        assert rebase_countdowns(module, "f")[0]["step"] == step
        links(module)
    guards = [
        COUNTDOWN.replace("%next = add", "%next = add nsw"),
        COUNTDOWN.replace("%next = add", "%next = add nuw"),
        COUNTDOWN.replace("%test = icmp ne", "%test = icmp slt"),
        COUNTDOWN.replace("%next, 0", "%next, 1"),
        COUNTDOWN.replace("%test = icmp ne i8 %next", "%test = icmp ne i8 %counter"),
        COUNTDOWN.replace("store i8 7", "store i8 %counter"),
        COUNTDOWN.replace("exit: ret i8 0", "exit: ret i8 %next"),
        COUNTDOWN.replace("%counter, -1", "%counter, -128"),
        COUNTDOWN.replace("%counter, -1", "%counter, 1"),
        COUNTDOWN.replace("%next = add i8 %counter, -1", "%next = add i8 %counter, -1, !annotation !0") + '\n!0 = !{!"keep"}\n',
    ]
    for text in guards:
        assert rebase_countdowns(parse_module(text), "f") == []
    for text in [positive.replace("store i8 7", "store i8 8"),
                 positive.replace("%counter, 1", "%counter, 2"),
                 positive.replace("%initial = sub i8 0", "%initial = sub i8 1"),
                 positive.replace("%test = icmp ne i8 %next", "%test = icmp ne i8 %counter")]:
        try:
            pair_graphs(parse_module(COUNTDOWN), parse_module(text), "f")
        except ValueError:
            pass
        else:
            raise AssertionError("changed effect, update, origin or phase was accounted for")
    folded = COUNTDOWN.replace("entry: br", "entry: %sum = add i8 %start, 1\n br").replace(
        "[%start, %entry]", "[%sum, %entry]").replace("exit: ret i8 0", "exit: ret i8 %sum")
    module = parse_module(folded)
    assert rebase_countdowns(module, "f")[0]["folded_plain_start_add"]
    links(module)
    module = parse_module(folded.replace("%sum = add", "%sum = add nsw"))
    assert not rebase_countdowns(module, "f")[0]["folded_plain_start_add"]
    ranges = """
declare i32 @llvm.smax.i32(i32, i32)
define i64 @f(i1 %cond, i32 %x) {
entry: br i1 %cond, label %left, label %right
left: %bound = call i32 @llvm.smax.i32(i32 %x, i32 1)
 br label %merge
right: br label %merge
merge:
 %v = phi i32 [%bound, %left], [1000000, %right]
 %r = zext nneg i32 %v to i64
 ret i64 %r
}
"""
    assert len(discharge_nonnegative_extensions(parse_module(ranges), "f")) == 1
    for text in [ranges.replace("i32 1)", "i32 -1)"),
                 ranges.replace("[1000000, %right]", "[-1, %right]"),
                 ranges.replace("llvm.smax", "llvm.umax"),
                 ranges.replace("[1000000, %right]", "[undef, %right]")]:
        assert discharge_nonnegative_extensions(parse_module(text), "f") == []
    cyclic = """
define i64 @f(i1 %exit) {
entry: br label %loop
loop:
 %v = phi i32 [1, %entry], [%v, %loop]
 %r = zext nneg i32 %v to i64
 br i1 %exit, label %done, label %loop
done: ret i64 %r
}
"""
    assert discharge_nonnegative_extensions(parse_module(cyclic), "f") == []
    proof = dict.fromkeys(("original_instruction", "properties_unchanged", "inputs_unchanged",
                           "uses_equivalent", "dependencies_unchanged"), True)
    change = {"opcode": "Add", "python_flags": (0, None), "rust_flags": (FLAG_NSW | FLAG_NUW, None)}
    assert retained(change, proof)
    for field in proof:
        assert not retained(change, {**proof, field: False})
    constant_proof = dict.fromkeys(('original_instruction', 'properties_unchanged', 'same_block',
                                    'uses_subset', 'constant_inputs_equivalent'), True)
    assert retained(change, constant_proof)
    for field in constant_proof:
        assert not retained(change, {**constant_proof, field: False})
    assert not retained({**change, "opcode": "ZExt"}, proof)
    assert not retained({**change, "python_flags": (FLAG_NSW, None), "rust_flags": (0, None)}, proof)
    print("counter negation: sign/step/folding positives; 10 scope and 4 whole-graph controls; range and provenance guards pass")
    conditional_checks(args)


if __name__ == "__main__":
    main()

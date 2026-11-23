#!/usr/bin/env python3
"""Check exact stored counter streams, seed aliasing and phase boundaries."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

sys.dont_write_bytecode = True
from check_lsr_cleanup_review import links  # noqa: E402
from check_lsr_counter_phases import verify  # noqa: E402
from check_lsr_stable_base_execution import field, main_loop  # noqa: E402
from classify_lsr_differences import parse_module, printed  # noqa: E402
from lsr_counter_phases import retime_stored_current_counters  # noqa: E402

SOURCE = '''define i16 @f(ptr %input, ptr %output, i16 %trips) {
entry:
 %seed = load volatile i8, ptr %input
 %start = add i8 %seed, 1
 br label %head
head:
 %c = phi i8 [%start, %entry], [%u, %latch]
 %index = phi i16 [0, %entry], [%next, %latch]
 %done = icmp eq i16 %index, %trips
 br i1 %done, label %exit, label %latch
latch:
 %wide = zext i16 %index to i64
 %p = getelementptr i8, ptr %output, i64 %wide
 store i8 %c, ptr %p, align 1
 %u = add i8 %c, 1
 %next = add i16 %index, 1
 br label %head
exit: ret i16 %index
}
'''


def fixtures(opt, output):
    annotation = '\n!0 = !{!"keep"}\n'
    tbaa = '\n!0 = !{!1, !1, i64 0}\n!1 = !{!"char", !2, i64 0}\n!2 = !{!"root"}\n'
    cases = [
        (SOURCE, 1), (SOURCE.replace('i8', 'i129'), 1),
        (SOURCE.replace('add i8 %seed, 1', 'sub i8 %seed, 1').replace('add i8 %c, 1', 'sub i8 %c, 1'), 1),
        (SOURCE.replace('store i8', 'store volatile i8'), 1),
        (SOURCE.replace('store i8 %c, ptr %p, align 1', 'store atomic i8 %c, ptr %p monotonic, align 1'), 1),
        (SOURCE.replace('align 1\n', 'align 1, !tbaa !0\n') + tbaa, 1),
        (SOURCE.replace('add i8 %c', 'add nsw i8 %c'), 0),
        (SOURCE.replace('add i8 %seed', 'add nuw i8 %seed'), 0),
        (SOURCE.replace('add i8 %seed, 1', 'add i8 %seed, 2'), 0),
        (SOURCE.replace('add i8 %c, 1', 'add i8 %c, 0'), 0),
        (SOURCE.replace(' %next =', ' %other = add i8 %u, 1\n %next ='), 0),
        (SOURCE.replace(' %done =', ' %other = add i8 %c, 1\n %done ='), 0),
        (SOURCE.replace(' br label %head\nexit:', ' br i1 true, label %head, label %exit\nexit:'), 0),
        (SOURCE.replace(' %start =', ' %frozen = freeze i8 undef\n %start =').replace('add i8 %seed, 1', 'add i8 %frozen, 1'), 1),
        (SOURCE.replace('add i8 %seed, 1', 'add i8 undef, 1'), 1),
        (SOURCE.replace('add i8 %seed, 1', 'add i8 poison, 1'), 1),
        (SOURCE.replace(' ret i16 %index', ' %other = zext i8 %start to i16\n %result = xor i16 %index, %other\n ret i16 %result'), 0),
        (SOURCE.replace('[%u, %latch]\n', '[%u, %latch], !annotation !0\n') + annotation, 0),
        (SOURCE.replace('i8 %c, 1\n', 'i8 %c, 1, !annotation !0\n') + annotation, 0),
        (SOURCE.replace('align 1\n', 'align 1, !annotation !0\n') + annotation, 0),
    ]
    from llvm_ir.instructions import Store
    for i, (source, expected) in enumerate(cases):
        module = parse_module(source)
        store = next(inst for b in module.functions[0] for inst in b if isinstance(inst, Store))
        properties = (store.align, store.volatile, store.ordering, store.sync_scope, list(store.metadata), store.operands[1])
        assert len(retime_stored_current_counters(module, 'f')) == expected, i
        assert retime_stored_current_counters(module, 'f') == []
        assert properties == (store.align, store.volatile, store.ordering, store.sync_scope, list(store.metadata), store.operands[1])
        links(module)
        text = printed(module)
        assert text.count('load volatile') == 1
        if expected and 'add i8 poison' in source:
            assert 'phi i8 [poison,' in text
        verify(opt, output, 'guard-' + str(i), text)
    return len(cases)


def executions(opt, output):
    from check_lsr_pointer_phase_execution import replace_function

    records = [(seed, n, mode) for seed in range(256)
               for n in (0, 1, 2, 3, 7, 8, 17, 128, 257) for mode in range(3)]
    rows = ',\n'.join(f'%case {{i8 {s}, i16 {n}, i8 {m}}}' for s, n, m in records)
    prefix = f'%case = type {{i8, i16, i8}}\n@rows = constant [{len(records)} x %case] [\n{rows}\n]\n'
    prefix += '''@data = global [320 x i8] zeroinitializer, align 16
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg)
define i64 @input_index(i8 %mode) {
 %future = icmp eq i8 %mode, 2
 %alias = select i1 %future, i64 23, i64 16
 %separate = icmp eq i8 %mode, 0
 %index = select i1 %separate, i64 0, i64 %alias
 ret i64 %index
}
define i1 @check(i8 %seed, i16 %trips, i8 %mode, i64 %step) {
entry:
 %input = call i64 @input_index(i8 %mode)
 %n = zext i16 %trips to i64
 %end = add i64 %n, 16
 %s = zext i8 %seed to i64
 br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %all = phi i1 [true, %entry], [%combined, %loop]
 %after = icmp uge i64 %i, 16
 %before = icmp ult i64 %i, %end
 %written = and i1 %after, %before
 %position = sub i64 %i, 15
 %offset = mul i64 %position, %step
 %sum = add i64 %s, %offset
 %byte = trunc i64 %sum to i8
 %at_input = icmp eq i64 %i, %input
 %initial = select i1 %at_input, i8 %seed, i8 177
 %expected = select i1 %written, i8 %byte, i8 %initial
 %p = getelementptr i8, ptr @data, i64 %i
 %actual = load i8, ptr %p
 %ok = icmp eq i8 %actual, %expected
 %combined = and i1 %all, %ok
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, 320
 br i1 %done, label %exit, label %loop
exit: ret i1 %combined
}
'''
    before = ''.join(field(i, kind, tag) for i, (kind, tag) in enumerate(
        [('i8', 'seed'), ('i16', 'trips'), ('i8', 'mode')]))
    before += ''' call void @llvm.memset.p0.i64(ptr @data, i8 177, i64 320, i1 false)
 %input_index = call i64 @input_index(i8 %mode)
 %input = getelementptr i8, ptr @data, i64 %input_index
 %output = getelementptr i8, ptr @data, i64 16
 store i8 %seed, ptr %input
'''
    calls = 0
    for step in (1, -1, 2, -3, 128):
        source = SOURCE.replace('add i8 %seed, 1', f'add i8 %seed, {step}').replace('add i8 %c, 1', f'add i8 %c, {step}')
        module = parse_module(source)
        assert len(retime_stored_current_counters(module, 'f')) == 1
        bodies = {'original': source.replace('@f(', '@original('), 'projected': printed(module).replace('@f(', '@projected(')}
        after = f''' %memory = call i1 @check(i8 %seed, i16 %trips, i8 %mode, i64 {step})
 %returned = icmp eq i16 %actual, %trips
 %ok = and i1 %memory, %returned'''
        main = main_loop(len(records), bodies, before,
                         ' %actual = call i16 @$label(ptr %input, ptr %output, i16 %trips)', after)
        program = prefix + ''.join(bodies.values()) + main
        verify(opt, output, 'execute-' + str(step), program, execute=True)
        calls += 2 * len(records)
        if step == 1:
            # Both mutations leave all addresses, trip counts and effects valid.
            wrong_seed = replace_function(program, 'projected', lambda s: s.replace(
                '%c = phi i8 [%seed, %entry]', '%c = phi i8 [%start, %entry]'))
            verify(opt, output, 'wrong-seed', wrong_seed, execute=True, success=False)
            wrong_store = replace_function(program, 'projected', lambda s: s.replace('store i8 %u,', 'store i8 %c,'))
            verify(opt, output, 'wrong-store', wrong_store, execute=True, success=False)
    return calls


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument('--llvm-opt', type=Path, required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root))
    args.output_dir.mkdir(parents=True, exist_ok=False)
    checked = fixtures(args.llvm_opt, args.output_dir)
    calls = executions(args.llvm_opt, args.output_dir)
    revision = subprocess.check_output(['git', '-C', str(args.python_root), 'rev-parse', 'HEAD'], text=True).strip()
    report = {'python_revision': revision, 'fixtures': checked, 'execution_calls': calls, 'defined_controls': 2,
              'sources_sha256': {name: hashlib.sha256(Path(__file__).with_name(name).read_bytes()).hexdigest()
                                 for name in ('lsr_counter_phases.py', Path(__file__).name)},
              'scope': 'Every i8 seed, five nonzero strides, nine lengths including zero/full-period wrap, separate/in-place/future-overwritten seed locations, every stored byte and full 320-byte storage checked. Fixtures retain volatile/atomic/metadata properties and structurally check undef/poison without executing undefined paths. No corpus application executed.'}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print(f'{checked} fixtures; {calls} stored-stream calls; full storage/aliasing checked; two controls rejected')


if __name__ == '__main__':
    main()

"""Exercise replay selection, saved inputs, and failure reporting without LLVM."""

import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).with_name("check_lsr_replay.py")


class ReplayTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.baseline = self.root / "baseline"
        self.baseline.mkdir()
        self.output = self.root / "output"
        cases = []
        for index, function in enumerate(("first", "second"), 1):
            directory = f"case-{index:05}"
            saved = self.baseline / directory
            saved.mkdir()
            (saved / "input.ll").write_text(function)
            (saved / "rust-output.ll").write_text(function)
            cases.append({"directory": directory, "function": function, "path": "/missing/original.ll"})
        (self.baseline / "report.json").write_text(json.dumps({
            "cases": cases, "rust_args": ["--saved-option"], "stage": "strength",
        }))
        self.binary = self.executable("rust", """
assert sys.argv[1] == '--saved-option'
assert sys.argv[2] == '--function'
source = Path(sys.argv[-1]).read_text()
assert source == sys.argv[3]
sys.stdout.write(source)
""")

    def executable(self, name, body):
        path = self.root / name
        path.write_text(f"#!{sys.executable}\nimport sys\nfrom pathlib import Path\n{body}")
        path.chmod(0o755)
        return path

    def run_replay(self, *arguments):
        return subprocess.run(
            [sys.executable, str(SCRIPT), str(self.baseline),
             "--rust-binary", str(self.binary), "--output-dir", str(self.output), *arguments],
            capture_output=True, text=True, check=False,
        )

    def report(self):
        return json.loads((self.output / "report.json").read_text())

    def test_saved_inputs_and_parallel_replay(self):
        result = self.run_replay("--jobs", "2")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.report()["counts"], {"unchanged": 2, "changed": 0, "failed": 0})
        self.assertTrue(all(not row["verified"] for row in self.report()["cases"]))

    def test_function_selection_and_changed_output(self):
        (self.baseline / "case-00002" / "rust-output.ll").write_text("old output")
        result = self.run_replay("--function", "second")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(self.report()["counts"]["changed"], 1)
        self.assertEqual(len(self.report()["cases"]), 1)
        self.assertFalse((self.output / "case-00001").exists())

    def test_rust_failure_is_not_a_mismatch(self):
        self.binary = self.executable("fail", "sys.stderr.write('failure'); sys.exit(7)")
        result = self.run_replay("--case", "case-00001")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(self.report()["counts"]["failed"], 1)
        self.assertEqual((self.output / "case-00001" / "rust.stderr").read_text(), "failure")

    def test_verifier_failure_rejects_identical_output(self):
        opt = self.executable("opt", "sys.stderr.write('invalid IR'); sys.exit(1)")
        result = self.run_replay("--case", "case-00001", "--llvm-opt", str(opt))
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(self.report()["counts"]["failed"], 1)
        self.assertIn("LLVM verifier", self.report()["cases"][0]["error"])

    def test_preflight_rejects_unknown_selection_and_missing_artifact(self):
        result = self.run_replay("--function", "typo")
        self.assertEqual(result.returncode, 2)
        self.assertFalse(self.output.exists())
        (self.baseline / "case-00001" / "rust-output.ll").unlink()
        result = self.run_replay()
        self.assertEqual(result.returncode, 2)
        self.assertFalse(self.output.exists())


if __name__ == "__main__":
    unittest.main()

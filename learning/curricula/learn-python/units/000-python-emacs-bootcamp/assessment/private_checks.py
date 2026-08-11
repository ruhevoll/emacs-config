"""Private evaluator for Unit 0; not copied into the learner workspace."""

import importlib
import pathlib
import sys
import unittest

workspace = pathlib.Path(sys.argv[1]).resolve()
sys.path.insert(0, str(workspace))

report = importlib.import_module("report")


class ClassifyChecks(unittest.TestCase):
    def test_pass_at_threshold(self):
        self.assertEqual(report.classify(60), "PASS")

    def test_pass_above_threshold(self):
        self.assertEqual(report.classify(92), "PASS")

    def test_fail_below_threshold(self):
        self.assertEqual(report.classify(59), "FAIL")


class ClassAverageChecks(unittest.TestCase):
    def test_average_rounds_to_one_place(self):
        self.assertEqual(report.class_average([92, 55, 88]), 78.3)

    def test_average_of_empty_list_is_zero(self):
        self.assertEqual(report.class_average([]), 0.0)


class SummarizeClassChecks(unittest.TestCase):
    def test_full_report_text(self):
        expected = (
            "Class Report\n"
            "Average: 78.3\n"
            "Passing: 2/3\n"
            "  Ava: 92 (PASS)\n"
            "  Ben: 55 (FAIL)\n"
            "  Cy: 88 (PASS)"
        )
        self.assertEqual(
            report.summarize_class(["Ava", "Ben", "Cy"], [92, 55, 88]), expected
        )

    def test_mismatched_lengths_raises(self):
        with self.assertRaises(ValueError):
            report.summarize_class(["Ava", "Ben"], [92])

    def test_all_passing(self):
        result = report.summarize_class(["Dee", "Eli"], [100, 60])
        self.assertIn("Passing: 2/2", result)

    def test_all_failing(self):
        result = report.summarize_class(["Fay"], [10])
        self.assertIn("Passing: 0/1", result)
        self.assertIn("Fay: 10 (FAIL)", result)


if __name__ == "__main__":
    result = unittest.main(argv=[sys.argv[0]], verbosity=2, exit=False)
    raise SystemExit(0 if result.result.wasSuccessful() else 1)

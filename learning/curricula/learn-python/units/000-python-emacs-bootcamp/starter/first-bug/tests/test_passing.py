import unittest

from grades.passing import count_passing


class CountPassingTests(unittest.TestCase):
    def test_exactly_at_threshold_counts(self):
        self.assertEqual(count_passing([50, 60, 70], 60), 2)

    def test_all_below_threshold(self):
        self.assertEqual(count_passing([10, 20, 30], 60), 0)

    def test_all_at_or_above_threshold(self):
        self.assertEqual(count_passing([60, 60, 100], 60), 3)

    def test_empty_list(self):
        self.assertEqual(count_passing([], 60), 0)


if __name__ == "__main__":
    unittest.main()

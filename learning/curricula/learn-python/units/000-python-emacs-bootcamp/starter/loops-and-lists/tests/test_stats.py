import unittest

from scores.stats import average_score


class AverageScoreTests(unittest.TestCase):
    def test_three_scores(self):
        self.assertEqual(average_score([10, 20, 30]), 20.0)

    def test_single_score(self):
        self.assertEqual(average_score([42]), 42.0)

    def test_empty_list_is_zero(self):
        self.assertEqual(average_score([]), 0.0)

    def test_uneven_average(self):
        self.assertAlmostEqual(average_score([1, 2, 2]), 5 / 3)


if __name__ == "__main__":
    unittest.main()

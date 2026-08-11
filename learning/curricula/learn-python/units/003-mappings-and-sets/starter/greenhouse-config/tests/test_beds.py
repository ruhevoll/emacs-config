import unittest

from greenhouse.beds import all_needs, shared_needs, unwatered


class BedsTests(unittest.TestCase):
    def test_unwatered_is_planted_minus_watered(self):
        self.assertEqual(
            unwatered({"tomato", "basil", "mint"}, {"tomato"}),
            {"basil", "mint"},
        )

    def test_unwatered_empty_when_all_watered(self):
        self.assertEqual(unwatered({"tomato"}, {"tomato"}), set())

    def test_shared_needs_is_intersection(self):
        self.assertEqual(
            shared_needs({"water", "sun", "trellis"}, {"sun", "shade"}),
            {"sun"},
        )

    def test_shared_needs_empty_when_disjoint(self):
        self.assertEqual(shared_needs({"water"}, {"shade"}), set())

    def test_all_needs_is_union(self):
        self.assertEqual(
            all_needs({"water", "sun"}, {"sun", "shade"}),
            {"water", "sun", "shade"},
        )


if __name__ == "__main__":
    unittest.main()

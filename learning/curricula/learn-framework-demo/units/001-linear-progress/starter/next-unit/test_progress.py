import unittest

from progress import next_unit_unlocked


class ProgressTest(unittest.TestCase):
    def test_passing_unlocks(self):
        self.assertIs(next_unit_unlocked(True), True)

    def test_failure_stays_locked(self):
        self.assertIs(next_unit_unlocked(False), False)


if __name__ == "__main__":
    unittest.main()

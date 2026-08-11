import unittest

from library.holds import HoldQueue


class HoldQueueTests(unittest.TestCase):
    def test_hold_persists_across_lookups(self):
        queue = HoldQueue()
        queue.add_hold("Dune", "Alex")
        self.assertEqual(queue["Dune"], ["Alex"])

    def test_multiple_holds_accumulate_in_order(self):
        queue = HoldQueue()
        queue.add_hold("Dune", "Alex")
        queue.add_hold("Dune", "Bo")
        self.assertEqual(queue["Dune"], ["Alex", "Bo"])

    def test_independent_titles_do_not_share_a_list(self):
        queue = HoldQueue()
        queue.add_hold("Dune", "Alex")
        queue.add_hold("Emma", "Bo")
        self.assertEqual(queue["Dune"], ["Alex"])
        self.assertEqual(queue["Emma"], ["Bo"])


if __name__ == "__main__":
    unittest.main()

import unittest

from seatmap.ledger import apply_discount, record_sale


class LedgerTests(unittest.TestCase):
    def test_record_sale_appends_and_returns_log(self):
        log = record_sale(10.0)
        self.assertEqual(log, [10.0])

    def test_record_sale_does_not_share_state_across_calls(self):
        first = record_sale(10.0)
        second = record_sale(20.0)
        self.assertEqual(first, [10.0])
        self.assertEqual(second, [20.0])

    def test_apply_discount_does_not_mutate_input(self):
        prices = [10.0, 20.0, 30.0]
        before = list(prices)
        apply_discount(prices, 5.0)
        self.assertEqual(prices, before)

    def test_apply_discount_result(self):
        self.assertEqual(apply_discount([10.0, 20.0], 5.0), [5.0, 15.0])


if __name__ == "__main__":
    unittest.main()

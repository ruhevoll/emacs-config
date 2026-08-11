import unittest

from shopping.total import total_cost


class TotalCostTests(unittest.TestCase):
    def test_two_items_with_tax(self):
        self.assertEqual(total_cost(10, 2, 0.1), 22.0)

    def test_no_tax(self):
        self.assertEqual(total_cost(5, 1, 0), 5.0)

    def test_zero_quantity(self):
        self.assertEqual(total_cost(9.99, 0, 0.2), 0.0)

    def test_rounds_to_two_decimal_places(self):
        self.assertEqual(total_cost(2.505, 4, 0.08), 10.82)


if __name__ == "__main__":
    unittest.main()

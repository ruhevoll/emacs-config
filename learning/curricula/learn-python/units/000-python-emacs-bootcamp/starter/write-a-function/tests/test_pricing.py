import unittest

from tickets.pricing import ticket_price, total_price


class TicketPriceTests(unittest.TestCase):
    def test_child(self):
        self.assertEqual(ticket_price(10), 8)

    def test_adult_lower_boundary(self):
        self.assertEqual(ticket_price(13), 14)

    def test_adult_upper_boundary(self):
        self.assertEqual(ticket_price(64), 14)

    def test_senior_boundary(self):
        self.assertEqual(ticket_price(65), 10)


class TotalPriceTests(unittest.TestCase):
    def test_group_of_three(self):
        self.assertEqual(total_price([10, 30, 65]), 32)

    def test_empty_group(self):
        self.assertEqual(total_price([]), 0)


if __name__ == "__main__":
    unittest.main()

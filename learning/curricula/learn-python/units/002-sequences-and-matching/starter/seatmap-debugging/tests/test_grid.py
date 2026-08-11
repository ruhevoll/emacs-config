import unittest

from seatmap.grid import block, build_grid, reserve, sort_by_price


class GridTests(unittest.TestCase):
    def test_rows_are_independent(self):
        grid = build_grid(3, 2)
        reserve(grid, 0, 0)
        self.assertEqual(grid[1][0], "OPEN")
        self.assertEqual(grid[2][0], "OPEN")

    def test_reserve_marks_one_seat(self):
        grid = build_grid(2, 2)
        reserve(grid, 1, 1)
        self.assertEqual(grid, [["OPEN", "OPEN"], ["OPEN", "HELD"]])

    def test_block_returns_requested_row_count(self):
        grid = build_grid(5, 2, status="OPEN")
        rows = block(grid, 1, 3)
        self.assertEqual(len(rows), 3)

    def test_block_starts_at_requested_row(self):
        grid = [["A"], ["B"], ["C"], ["D"]]
        self.assertEqual(block(grid, 1, 2), [["B"], ["C"]])


class PricingTests(unittest.TestCase):
    def test_sort_by_price_orders_cheapest_first(self):
        seats = [
            (0, 0, "OPEN", 40.0),
            (0, 1, "OPEN", 25.0),
            (1, 0, "OPEN", 25.0),
        ]
        self.assertEqual(
            sort_by_price(seats),
            [
                (0, 1, "OPEN", 25.0),
                (1, 0, "OPEN", 25.0),
                (0, 0, "OPEN", 40.0),
            ],
        )


if __name__ == "__main__":
    unittest.main()

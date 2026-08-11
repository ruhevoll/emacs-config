import unittest

from scoreboard.report import render_scoreboard


class ReportTests(unittest.TestCase):
    def test_render_scoreboard_with_all_categories(self):
        records = [
            ("scored", "Falcons", (12, 15, 9), 36),
            ("scored", "Nova", (20, 20, 20), 60),
            ("withdrawn", "Blazers"),
            ("disqualified", "Rockets", "late arrival"),
        ]
        self.assertEqual(
            render_scoreboard(records),
            "1. Nova — 60\n2. Falcons — 36\nWithdrawn: Blazers\nDisqualified: Rockets",
        )

    def test_render_scoreboard_with_no_withdrawals_or_disqualifications(self):
        records = [("scored", "Falcons", (12, 15, 9), 36)]
        self.assertEqual(
            render_scoreboard(records),
            "1. Falcons — 36\nWithdrawn: (none)\nDisqualified: (none)",
        )


if __name__ == "__main__":
    unittest.main()

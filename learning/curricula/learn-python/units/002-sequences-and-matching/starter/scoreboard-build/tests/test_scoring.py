import unittest

from scoreboard.scoring import parse_row, parse_rows, round_average, standings


class ParsingTests(unittest.TestCase):
    def test_parse_scored_row(self):
        self.assertEqual(
            parse_row(" Falcons , 12 , 15 , 9 "),
            ("scored", "Falcons", (12, 15, 9), 36),
        )

    def test_parse_withdrawn_row(self):
        self.assertEqual(parse_row("Comets,WITHDRAWN"), ("withdrawn", "Comets"))

    def test_parse_disqualified_row(self):
        self.assertEqual(
            parse_row("Nova,DISQUALIFIED,late arrival"),
            ("disqualified", "Nova", "late arrival"),
        )

    def test_parse_rejects_unrecognized_shape(self):
        with self.assertRaises(ValueError):
            parse_row("OnlyOneField")

    def test_parse_rows_skips_blank_lines(self):
        self.assertEqual(
            parse_rows(["Falcons,10,10", "\n", "  ", "Comets,WITHDRAWN"]),
            [("scored", "Falcons", (10, 10), 20), ("withdrawn", "Comets")],
        )


class StandingsTests(unittest.TestCase):
    def setUp(self):
        self.records = [
            ("scored", "Falcons", (12, 15, 9), 36),
            ("scored", "Comets", (10, 10, 16), 36),
            ("scored", "Nova", (20, 20, 20), 60),
            ("withdrawn", "Blazers"),
            ("disqualified", "Rockets", "late arrival"),
        ]

    def test_standings_rank_by_total_descending(self):
        self.assertEqual(
            standings(self.records),
            [
                (1, "Nova", (20, 20, 20), 60),
                (2, "Comets", (10, 10, 16), 36),
                (3, "Falcons", (12, 15, 9), 36),
            ],
        )

    def test_standings_excludes_withdrawn_and_disqualified(self):
        ranked_teams = [
            team for _rank, team, _scores, _total in standings(self.records)
        ]
        self.assertNotIn("Blazers", ranked_teams)
        self.assertNotIn("Rockets", ranked_teams)

    def test_round_average(self):
        self.assertEqual(round_average(self.records, 0), (12 + 10 + 20) / 3)

    def test_round_average_empty(self):
        self.assertEqual(round_average([], 0), 0.0)


if __name__ == "__main__":
    unittest.main()

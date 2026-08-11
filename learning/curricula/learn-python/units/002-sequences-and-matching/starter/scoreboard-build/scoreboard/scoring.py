"""Pure parsing and aggregation for trivia-night scorecards."""

from collections.abc import Iterable


def parse_row(line: str) -> tuple:
    """Parse one CSV scorecard row into a status record.

    A team that played is ("scored", team, round_scores, total), where
    round_scores is a tuple of the per-round integer scores in order. A team
    that withdrew is ("withdrawn", team). A disqualified team is
    ("disqualified", team, reason).
    """
    raise NotImplementedError("Implement row parsing with a match statement")


def parse_rows(lines: Iterable[str]) -> list[tuple]:
    """Parse every nonblank row in *lines*, preserving order."""
    return [parse_row(line) for line in lines]


def standings(records: Iterable[tuple]) -> list[tuple]:
    """Rank scored teams by total descending, ties broken by team name.

    Withdrawn and disqualified teams are excluded. Returns
    (rank, team, round_scores, total) tuples, rank starting at 1.
    """
    scored = [record for record in records if record[0] == "scored"]
    ordered = sorted(scored, key=lambda record: record[3])
    return [
        (rank, team, round_scores, total)
        for rank, (_status, team, round_scores, total) in enumerate(ordered, start=1)
    ]


def round_average(records: Iterable[tuple], round_index: int) -> float:
    """Return the average score for one round index across scored teams.

    Teams that did not play that round are ignored. Return 0.0 if no scored
    team played it.
    """
    raise NotImplementedError("Implement the round average with a comprehension")

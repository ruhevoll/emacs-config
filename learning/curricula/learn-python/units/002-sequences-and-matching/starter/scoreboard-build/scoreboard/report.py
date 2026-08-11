"""Stable scoreboard rendering kept separate from scoring."""

from .scoring import standings


def render_scoreboard(records) -> str:
    """Render ranked scored teams, then withdrawn and disqualified teams.

    See README-style documentation in the exercise instructions for the
    exact stable format expected by the tests.
    """
    raise NotImplementedError("Implement scoreboard rendering")

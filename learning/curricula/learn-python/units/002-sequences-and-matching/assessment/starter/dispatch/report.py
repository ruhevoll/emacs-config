"""Stable dispatch reporting kept separate from queue maintenance."""


def render_queue(queue: list[tuple]) -> str:
    """Render pending tickets, most urgent (lowest priority number) first.

    See README.org for the exact stable format expected by the tests.
    """
    raise NotImplementedError("Implement queue rendering")


def render_history(history) -> str:
    """Render the most recently applied commands, oldest first.

    See README.org for the exact stable format expected by the tests.
    """
    raise NotImplementedError("Implement history rendering")

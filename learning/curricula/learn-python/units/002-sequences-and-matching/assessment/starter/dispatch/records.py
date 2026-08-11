"""Parse dispatch commands into structured records."""

from collections.abc import Iterable


def parse_command(line: str, line_number: int = 1) -> tuple:
    """Parse one command line into a status record.

    Records:
      ("open", ticket_id, customer, priority)
      ("close", ticket_id)
      ("escalate", ticket_id, reason)

    An unrecognized shape raises ValueError containing the 1-based
    line_number.
    """
    raise NotImplementedError("Implement command parsing with a match statement")


def parse_commands(lines: Iterable[str]) -> list[tuple]:
    """Parse nonblank command lines in order with one-based error locations."""
    raise NotImplementedError("Implement multi-line command parsing")

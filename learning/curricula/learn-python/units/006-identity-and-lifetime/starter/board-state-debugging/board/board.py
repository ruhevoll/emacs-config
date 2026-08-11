"""A small task board. Contains a planted defect to repair."""


class Board:
    """A task board with named columns, each holding an ordered list of titles."""

    def __init__(self, columns: dict[str, list[str]] | None = None) -> None:
        if columns is None:
            columns = {"todo": [], "doing": [], "done": []}
        self._columns: dict[str, list[str]] = columns

    def add_task(self, column: str, title: str) -> None:
        self._columns[column].append(title)

    def tasks_in_column(self, column: str) -> list[str]:
        # BUG: returns the live internal list. A caller that mutates the
        # returned list (append/remove/clear) silently corrupts the board's
        # actual state, bypassing add_task entirely.
        return self._columns[column]

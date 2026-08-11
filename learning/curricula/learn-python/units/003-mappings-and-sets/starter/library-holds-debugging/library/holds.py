"""Hold-queue maintenance keyed by title. Contains a planted defect to repair."""


class HoldQueue(dict):
    """Maps a book title to the ordered list of patrons waiting for it."""

    def __missing__(self, key):
        # BUG: returns a fresh list without storing it, so appending to the
        # result is lost and the next lookup starts over from empty again.
        return []

    def add_hold(self, title: str, patron: str) -> None:
        self[title].append(patron)

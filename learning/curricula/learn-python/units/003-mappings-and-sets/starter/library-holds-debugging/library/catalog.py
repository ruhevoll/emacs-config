"""Book records and catalog-wide aggregation. Contains planted defects to repair."""

from collections import Counter


class Book:
    def __init__(self, isbn: str, title: str, genre: str) -> None:
        self.isbn = isbn
        self.title = title
        self.genre = genre

    def __eq__(self, other: object) -> bool:
        if not isinstance(other, Book):
            return NotImplemented
        return self.isbn == other.isbn

    def __hash__(self) -> int:
        # BUG: folds in title, but __eq__ above compares isbn alone, so two
        # Books that compare equal can still hash differently.
        return hash((self.isbn, self.title))


def tally_genres(books) -> Counter:
    """Return a Counter of how many books belong to each genre."""
    counts: Counter = Counter()
    for book in books:
        # BUG: overwrites the running count instead of incrementing it.
        counts[book.genre] = 1
    return counts


def available_titles(catalog: set, checked_out: set) -> set:
    """Return titles in *catalog* that are not currently checked out."""
    # BUG: union instead of difference returns every title, checked out or not.
    return catalog | checked_out

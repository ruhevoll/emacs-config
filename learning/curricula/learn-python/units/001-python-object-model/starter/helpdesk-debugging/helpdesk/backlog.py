"""An ordered collection of tickets. Contains planted defects to repair."""

from collections.abc import Iterable

from .ticket import Ticket


class Backlog:
    def __init__(self, tickets: Iterable[Ticket]) -> None:
        self._tickets = list(tickets)
        # BUG: builds one iterator up front and reuses it on every __iter__
        # call, so a second `for ticket in backlog` silently yields nothing.
        self._iterator = iter(self._tickets)

    def __len__(self) -> int:
        return len(self._tickets)

    def __iter__(self):
        return self._iterator

    def __contains__(self, ticket: Ticket) -> bool:
        # BUG: identity comparison instead of value equality means an
        # equal-but-distinct Ticket incorrectly tests as not contained.
        return any(existing is ticket for existing in self._tickets)

    def __bool__(self) -> bool:
        # BUG: always True, contradicting the __len__-based expectation
        # that an empty Backlog is falsy.
        return True

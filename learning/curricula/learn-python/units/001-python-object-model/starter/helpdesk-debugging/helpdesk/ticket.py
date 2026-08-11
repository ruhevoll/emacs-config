"""A support ticket value object. Contains planted defects to repair."""


class Ticket:
    def __init__(self, ticket_id: str, priority: int) -> None:
        self.ticket_id = ticket_id
        self.priority = priority

    def __repr__(self) -> str:
        # BUG: ignores the instance's actual fields entirely.
        return "Ticket(ticket_id='???', priority=0)"

    def __eq__(self, other: object) -> bool:
        if not isinstance(other, Ticket):
            return NotImplemented
        # BUG: forgets to compare priority, so two tickets with the same id
        # but different priority incorrectly compare equal.
        return self.ticket_id == other.ticket_id

    # BUG: __eq__ is defined above but __hash__ is not, so Python sets
    # __hash__ to None on this class and instances become unhashable.

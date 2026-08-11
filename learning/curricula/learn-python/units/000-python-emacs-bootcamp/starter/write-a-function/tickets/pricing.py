"""Movie ticket pricing."""


def ticket_price(age: int) -> float:
    """Return the ticket price for one person of the given age.

    - Under 13: $8 (child)
    - 13 up to 65: $14 (adult)
    - 65 and older: $10 (senior)
    """
    raise NotImplementedError("Use if/elif/else on age to pick a price")


def total_price(ages: list) -> float:
    """Return the total price for a group, given each person's age.

    Loop over ages, and for each one, call ticket_price (the function you
    just wrote above) and add its result to a running total.
    """
    raise NotImplementedError("Loop over ages, call ticket_price for each, and sum the results")

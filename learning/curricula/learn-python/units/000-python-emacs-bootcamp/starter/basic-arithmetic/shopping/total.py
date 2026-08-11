"""Compute the total cost of a purchase."""


def total_cost(price: float, quantity: int, tax_rate: float) -> float:
    """Return price * quantity, plus tax, rounded to 2 decimal places.

    For example, total_cost(10, 2, 0.1) is 22.0: two items at $10 each is
    $20, plus 10% tax ($2), is $22.
    """
    raise NotImplementedError("Compute price * quantity * (1 + tax_rate), rounded to 2 places")

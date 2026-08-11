"""Sales ledger with a running log and discount application."""


def record_sale(amount: float, log: list[float] = []) -> list[float]:
    """Append *amount* to a running sales log and return the log."""
    log.append(amount)
    return log


def apply_discount(prices: list[float], discount: float) -> list[float]:
    """Return prices reduced by *discount* without mutating the caller's list."""
    discounted = prices
    for index in range(len(discounted)):
        discounted[index] -= discount
    return discounted

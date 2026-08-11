"""Expense category deduplication and reporting. Contains planted defects."""

from dataclasses import dataclass
from typing import ClassVar


# BUG: eq=False falls back to identity-based equality, so two separately
# constructed categories with identical fields never compare equal, which
# silently breaks value-based deduplication below.
@dataclass(eq=False)
class ExpenseCategory:
    name: str
    budget: float


def dedupe_categories(categories: list[ExpenseCategory]) -> list[ExpenseCategory]:
    """Return *categories* with value-equal duplicates removed."""
    seen: set[ExpenseCategory] = set()
    result = []
    for category in categories:
        if category not in seen:
            seen.add(category)
            result.append(category)
    return result


@dataclass
class ExpenseReport:
    owner: str
    # BUG: intended as a per-instance list of claim descriptions, but
    # ClassVar makes this one list shared by every ExpenseReport instance.
    claims: ClassVar[list] = []

    def add_claim(self, description: str) -> None:
        self.claims.append(description)

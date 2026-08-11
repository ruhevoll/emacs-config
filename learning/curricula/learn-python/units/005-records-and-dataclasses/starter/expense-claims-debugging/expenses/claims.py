"""A frozen expense claim record. Contains planted defects to repair."""

from dataclasses import dataclass


@dataclass(frozen=True, slots=True)
class Claim:
    claim_id: str
    amount: float
    approved: bool = False

    def __post_init__(self) -> None:
        # BUG: the condition is inverted. It raises for valid (positive)
        # amounts and silently accepts invalid (non-positive) ones.
        if self.amount > 0:
            raise ValueError("amount must be positive")

    def approved_copy(self) -> "Claim":
        # BUG: Claim is frozen; assigning to self.approved directly raises
        # dataclasses.FrozenInstanceError instead of producing a new,
        # approved instance.
        self.approved = True
        return self

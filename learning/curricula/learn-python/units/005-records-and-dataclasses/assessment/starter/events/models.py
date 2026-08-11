"""Immutable, validated order-lifecycle event records."""

from dataclasses import dataclass
from typing import ClassVar


@dataclass(frozen=True, slots=True)
class OrderPlaced:
    kind: ClassVar[str] = "order_placed"
    order_id: str
    item_count: int

    def __post_init__(self) -> None:
        raise NotImplementedError("Raise ValueError if item_count is not positive")


@dataclass(frozen=True, slots=True)
class OrderShipped:
    kind: ClassVar[str] = "order_shipped"
    order_id: str
    tracking_code: str

    def __post_init__(self) -> None:
        raise NotImplementedError("Raise ValueError if tracking_code is empty")


@dataclass(frozen=True, slots=True)
class OrderCancelled:
    kind: ClassVar[str] = "order_cancelled"
    order_id: str
    reason: str

    def __post_init__(self) -> None:
        raise NotImplementedError("Raise ValueError if reason is empty")

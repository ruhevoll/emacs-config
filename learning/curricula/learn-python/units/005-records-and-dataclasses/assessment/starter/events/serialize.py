"""Round-trip serialization for order events, dispatched by a kind tag."""

from .models import OrderCancelled, OrderPlaced, OrderShipped

EVENT_TYPES = {
    OrderPlaced.kind: OrderPlaced,
    OrderShipped.kind: OrderShipped,
    OrderCancelled.kind: OrderCancelled,
}


def to_dict(event) -> dict:
    """Return a plain dict representation of *event*, including its kind."""
    raise NotImplementedError("Use dataclasses.asdict and add the kind tag")


def from_dict(data: dict):
    """Reconstruct the correct event type from a dict produced by to_dict.

    Raises ValueError for an unrecognized kind.
    """
    raise NotImplementedError("Dispatch on data['kind'] via EVENT_TYPES")

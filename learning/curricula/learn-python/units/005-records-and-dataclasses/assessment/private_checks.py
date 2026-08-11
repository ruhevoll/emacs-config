"""Private evaluator for Unit 5; not copied into the learner workspace."""

import importlib
import pathlib
import sys
import unittest
from dataclasses import FrozenInstanceError

workspace = pathlib.Path(sys.argv[1]).resolve()
sys.path.insert(0, str(workspace))

models = importlib.import_module("events.models")
serialize = importlib.import_module("events.serialize")
report = importlib.import_module("events.report")

OrderPlaced = models.OrderPlaced
OrderShipped = models.OrderShipped
OrderCancelled = models.OrderCancelled
to_dict = serialize.to_dict
from_dict = serialize.from_dict
render_timeline = report.render_timeline


class ValidationChecks(unittest.TestCase):
    def test_order_placed_rejects_nonpositive_item_count(self):
        with self.assertRaises(ValueError):
            OrderPlaced("O1", 0)

    def test_order_placed_accepts_positive_item_count(self):
        event = OrderPlaced("O1", 3)
        self.assertEqual(event.item_count, 3)

    def test_order_shipped_rejects_empty_tracking_code(self):
        with self.assertRaises(ValueError):
            OrderShipped("O1", "")

    def test_order_cancelled_rejects_empty_reason(self):
        with self.assertRaises(ValueError):
            OrderCancelled("O1", "")


class ImmutabilityAndEqualityChecks(unittest.TestCase):
    def test_events_are_frozen(self):
        event = OrderPlaced("O1", 3)
        with self.assertRaises(FrozenInstanceError):
            event.item_count = 5

    def test_equal_events_compare_equal_and_hash_equal(self):
        a = OrderPlaced("O1", 3)
        b = OrderPlaced("O1", 3)
        self.assertEqual(a, b)
        self.assertEqual(hash(a), hash(b))
        self.assertEqual(len({a, b}), 1)

    def test_different_event_types_are_not_equal(self):
        placed = OrderPlaced("O1", 3)
        # Deliberately compare against an unrelated type with a similarly
        # named field to confirm equality is type-aware, not structural.
        self.assertNotEqual(placed, ("O1", 3))


class SerializationChecks(unittest.TestCase):
    def test_to_dict_includes_kind(self):
        data = to_dict(OrderShipped("O1", "TRK-9"))
        self.assertEqual(
            data, {"order_id": "O1", "tracking_code": "TRK-9", "kind": "order_shipped"}
        )

    def test_round_trip_order_placed(self):
        event = OrderPlaced("O1", 3)
        self.assertEqual(from_dict(to_dict(event)), event)

    def test_round_trip_order_shipped(self):
        event = OrderShipped("O1", "TRK-9")
        self.assertEqual(from_dict(to_dict(event)), event)

    def test_round_trip_order_cancelled(self):
        event = OrderCancelled("O2", "damaged in transit")
        self.assertEqual(from_dict(to_dict(event)), event)

    def test_from_dict_dispatches_correct_type(self):
        rebuilt = from_dict({"order_id": "O1", "tracking_code": "TRK-9", "kind": "order_shipped"})
        self.assertIsInstance(rebuilt, OrderShipped)
        self.assertNotIsInstance(rebuilt, OrderPlaced)

    def test_from_dict_rejects_unknown_kind(self):
        with self.assertRaises(ValueError):
            from_dict({"order_id": "O1", "kind": "order_teleported"})


class TimelineChecks(unittest.TestCase):
    def test_render_timeline_dispatches_each_kind(self):
        events = [
            OrderPlaced("O1", 3),
            OrderShipped("O1", "TRK-9"),
            OrderCancelled("O2", "damaged in transit"),
        ]
        self.assertEqual(
            render_timeline(events),
            "Timeline:\n"
            "  O1: placed x3\n"
            "  O1: shipped via TRK-9\n"
            "  O2: cancelled (damaged in transit)",
        )

    def test_render_timeline_empty(self):
        self.assertEqual(render_timeline([]), "Timeline: (empty)")


if __name__ == "__main__":
    result = unittest.main(argv=[sys.argv[0]], verbosity=2, exit=False)
    raise SystemExit(0 if result.result.wasSuccessful() else 1)

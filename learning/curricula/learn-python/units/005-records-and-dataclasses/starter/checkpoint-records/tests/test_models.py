import unittest
from dataclasses import FrozenInstanceError

from checkpoint.models import Checkpoint, CheckpointSummary, summarize


class CheckpointValidationTests(unittest.TestCase):
    def test_valid_checkpoint_constructs(self):
        checkpoint = Checkpoint("Ridge", 4.2, 350, tags=("water",))
        self.assertEqual(checkpoint.name, "Ridge")
        self.assertEqual(checkpoint.distance_km, 4.2)
        self.assertEqual(checkpoint.elevation_m, 350)

    def test_rejects_negative_distance(self):
        with self.assertRaises(ValueError):
            Checkpoint("Ridge", -1.0, 350)

    def test_rejects_negative_elevation(self):
        with self.assertRaises(ValueError):
            Checkpoint("Ridge", 4.2, -10)

    def test_zero_distance_and_elevation_are_valid(self):
        checkpoint = Checkpoint("Trailhead", 0.0, 0)
        self.assertEqual(checkpoint.distance_km, 0.0)


class CheckpointImmutabilityTests(unittest.TestCase):
    def test_checkpoint_is_frozen(self):
        checkpoint = Checkpoint("Ridge", 4.2, 350)
        with self.assertRaises(FrozenInstanceError):
            checkpoint.distance_km = 5.0


class CheckpointEqualityAndHashTests(unittest.TestCase):
    def test_equal_checkpoints_compare_equal(self):
        a = Checkpoint("Ridge", 4.2, 350, tags=("water",))
        b = Checkpoint("Ridge", 4.2, 350, tags=("water",))
        self.assertEqual(a, b)

    def test_equal_checkpoints_have_equal_hash(self):
        a = Checkpoint("Ridge", 4.2, 350, tags=("water",))
        b = Checkpoint("Ridge", 4.2, 350, tags=("water",))
        self.assertEqual(hash(a), hash(b))
        self.assertEqual(len({a, b}), 1)

    def test_different_tags_produce_different_checkpoints(self):
        a = Checkpoint("Ridge", 4.2, 350, tags=("water",))
        b = Checkpoint("Ridge", 4.2, 350, tags=("shade",))
        self.assertNotEqual(a, b)


class SummarizeTests(unittest.TestCase):
    def test_summarize_returns_checkpoint_summary(self):
        checkpoint = Checkpoint("Ridge", 4.2, 350)
        summary = summarize(checkpoint)
        self.assertIsInstance(summary, CheckpointSummary)

    def test_summarize_preserves_name_and_distance(self):
        checkpoint = Checkpoint("Ridge", 4.2, 350, tags=("water",))
        summary = summarize(checkpoint)
        self.assertEqual(summary, ("Ridge", 4.2))

    def test_summary_is_a_plain_tuple(self):
        checkpoint = Checkpoint("Ridge", 4.2, 350)
        summary = summarize(checkpoint)
        self.assertIsInstance(summary, tuple)
        self.assertEqual(len(summary), 2)


if __name__ == "__main__":
    unittest.main()

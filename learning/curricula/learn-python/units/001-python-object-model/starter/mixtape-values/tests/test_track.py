import unittest

from mixtape.track import Track


class TrackReprTests(unittest.TestCase):
    def test_repr_round_trips(self):
        track = Track("Song", "Artist", 180)
        self.assertEqual(eval(repr(track), {"Track": Track}), track)

    def test_repr_reflects_actual_fields(self):
        track = Track("Other Song", "Other Artist", 42)
        rendered = repr(track)
        self.assertIn("Other Song", rendered)
        self.assertIn("Other Artist", rendered)
        self.assertIn("42", rendered)


class TrackEqualityTests(unittest.TestCase):
    def test_equal_by_value(self):
        self.assertEqual(Track("Song", "Artist", 180), Track("Song", "Artist", 180))

    def test_unequal_when_any_field_differs(self):
        base = Track("Song", "Artist", 180)
        self.assertNotEqual(base, Track("Other", "Artist", 180))
        self.assertNotEqual(base, Track("Song", "Other", 180))
        self.assertNotEqual(base, Track("Song", "Artist", 181))

    def test_not_equal_to_other_types(self):
        self.assertNotEqual(Track("Song", "Artist", 180), ("Song", "Artist", 180))


class TrackHashTests(unittest.TestCase):
    def test_equal_tracks_have_equal_hash(self):
        a = Track("Song", "Artist", 180)
        b = Track("Song", "Artist", 180)
        self.assertEqual(hash(a), hash(b))

    def test_hashable_in_a_set(self):
        a = Track("Song", "Artist", 180)
        b = Track("Song", "Artist", 180)
        self.assertEqual(len({a, b}), 1)


class TrackTruthTests(unittest.TestCase):
    def test_zero_duration_is_false(self):
        self.assertFalse(bool(Track("Silence", "Nobody", 0)))

    def test_positive_duration_is_true(self):
        self.assertTrue(bool(Track("Song", "Artist", 180)))


if __name__ == "__main__":
    unittest.main()

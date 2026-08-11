import unittest

from mixtape.playlist import Playlist
from mixtape.track import Track


class PlaylistTests(unittest.TestCase):
    def setUp(self):
        self.tracks = [
            Track("First", "Artist", 100),
            Track("Second", "Artist", 200),
            Track("Third", "Artist", 300),
        ]
        self.playlist = Playlist(self.tracks)

    def test_len(self):
        self.assertEqual(len(self.playlist), 3)

    def test_len_of_empty_playlist(self):
        self.assertEqual(len(Playlist([])), 0)

    def test_iteration_yields_tracks_in_order(self):
        self.assertEqual(list(self.playlist), self.tracks)

    def test_iteration_is_repeatable(self):
        self.assertEqual(list(self.playlist), list(self.playlist))

    def test_contains_uses_track_equality(self):
        equal_but_distinct = Track("Second", "Artist", 200)
        self.assertIsNot(equal_but_distinct, self.tracks[1])
        self.assertIn(equal_but_distinct, self.playlist)

    def test_contains_false_for_absent_track(self):
        self.assertNotIn(Track("Missing", "Artist", 1), self.playlist)


if __name__ == "__main__":
    unittest.main()

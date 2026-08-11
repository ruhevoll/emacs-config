"""Private evaluator for Unit 1; not copied into the learner workspace."""

import importlib
import pathlib
import sys
import unittest

workspace = pathlib.Path(sys.argv[1]).resolve()
sys.path.insert(0, str(workspace))

episode_module = importlib.import_module("podcasts.episode")
feed_module = importlib.import_module("podcasts.feed")
Episode = episode_module.Episode
Feed = feed_module.Feed


class EpisodeChecks(unittest.TestCase):
    def test_repr_round_trips(self):
        episode = Episode("Left Turn", "Pilot", 42)
        self.assertEqual(eval(repr(episode), {"Episode": Episode}), episode)

    def test_repr_reflects_actual_fields(self):
        episode = Episode("Night Shift", "Intro", 15)
        rendered = repr(episode)
        self.assertIn("Night Shift", rendered)
        self.assertIn("Intro", rendered)
        self.assertIn("15", rendered)

    def test_equality_by_all_fields(self):
        base = Episode("Left Turn", "Pilot", 42)
        self.assertEqual(base, Episode("Left Turn", "Pilot", 42))
        self.assertNotEqual(base, Episode("Left Turn", "Pilot", 41))
        self.assertNotEqual(base, Episode("Left Turn", "S2", 42))
        self.assertNotEqual(base, Episode("Night Shift", "Pilot", 42))

    def test_hash_consistent_with_equality(self):
        a = Episode("Left Turn", "Pilot", 42)
        b = Episode("Left Turn", "Pilot", 42)
        self.assertEqual(hash(a), hash(b))
        self.assertEqual(len({a, b}), 1)

    def test_bool_reflects_duration(self):
        self.assertFalse(bool(Episode("Left Turn", "Teaser", 0)))
        self.assertTrue(bool(Episode("Left Turn", "Pilot", 42)))


class FeedChecks(unittest.TestCase):
    def setUp(self):
        self.episodes = [
            Episode("Left Turn", "Pilot", 42),
            Episode("Left Turn", "S2", 38),
            Episode("Night Shift", "Intro", 15),
        ]
        self.feed = Feed(self.episodes)

    def test_len(self):
        self.assertEqual(len(self.feed), 3)

    def test_len_empty(self):
        self.assertEqual(len(Feed([])), 0)

    def test_iteration_order_and_repeatability(self):
        self.assertEqual(list(self.feed), self.episodes)
        self.assertEqual(list(self.feed), self.episodes)

    def test_contains_uses_episode_equality(self):
        equal_but_distinct = Episode("Night Shift", "Intro", 15)
        self.assertIsNot(equal_but_distinct, self.episodes[2])
        self.assertIn(equal_but_distinct, self.feed)

    def test_contains_false_for_absent_episode(self):
        self.assertNotIn(Episode("Night Shift", "Outro", 5), self.feed)

    def test_call_filters_by_exact_show(self):
        filtered = self.feed("Left Turn")
        self.assertIsInstance(filtered, Feed)
        self.assertEqual(
            list(filtered),
            [Episode("Left Turn", "Pilot", 42), Episode("Left Turn", "S2", 38)],
        )

    def test_call_result_excludes_other_shows(self):
        filtered = self.feed("Night Shift")
        self.assertEqual(list(filtered), [Episode("Night Shift", "Intro", 15)])

    def test_call_with_no_matches_is_empty(self):
        filtered = self.feed("Nonexistent Show")
        self.assertEqual(len(filtered), 0)

    def test_call_does_not_mutate_original(self):
        self.feed("Left Turn")
        self.assertEqual(len(self.feed), 3)
        self.assertEqual(list(self.feed), self.episodes)


if __name__ == "__main__":
    result = unittest.main(argv=[sys.argv[0]], verbosity=2, exit=False)
    raise SystemExit(0 if result.result.wasSuccessful() else 1)

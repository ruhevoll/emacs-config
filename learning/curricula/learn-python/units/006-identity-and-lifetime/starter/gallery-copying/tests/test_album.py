import copy
import unittest

from gallery.album import Album, Photo


class AlbumShallowCopyTests(unittest.TestCase):
    def setUp(self):
        self.original = Album([Photo("p1", "Sunset", ["orange"])])

    def test_shallow_copy_is_a_new_album(self):
        shallow = copy.copy(self.original)
        self.assertIsNot(shallow, self.original)

    def test_shallow_copy_has_independent_photo_list(self):
        shallow = copy.copy(self.original)
        shallow.add_photo(Photo("p2", "Sunrise", ["pink"]))
        self.assertEqual(len(self.original), 1)
        self.assertEqual(len(shallow), 2)

    def test_shallow_copy_shares_photo_objects(self):
        shallow = copy.copy(self.original)
        shallow.photos()[0].tags.append("mutated")
        self.assertIn("mutated", self.original.photos()[0].tags)


class AlbumDeepCopyTests(unittest.TestCase):
    def setUp(self):
        self.original = Album([Photo("p1", "Sunset", ["orange"])])

    def test_deep_copy_is_a_new_album(self):
        deep = copy.deepcopy(self.original)
        self.assertIsNot(deep, self.original)

    def test_deep_copy_has_independent_photo_objects(self):
        deep = copy.deepcopy(self.original)
        deep.photos()[0].tags.append("mutated")
        self.assertNotIn("mutated", self.original.photos()[0].tags)

    def test_deep_copy_photos_are_equal_but_distinct(self):
        deep = copy.deepcopy(self.original)
        self.assertIsNot(deep.photos()[0], self.original.photos()[0])
        self.assertEqual(deep.photos()[0].photo_id, self.original.photos()[0].photo_id)


if __name__ == "__main__":
    unittest.main()

import gc
import unittest

from gallery.album import Photo
from gallery.registry import PhotoRegistry


class PhotoRegistryTests(unittest.TestCase):
    def test_lookup_finds_a_registered_photo(self):
        registry = PhotoRegistry()
        photo = Photo("p1", "Sunset", ["orange"])
        registry.register(photo)
        self.assertIs(registry.lookup("p1"), photo)

    def test_lookup_returns_none_for_unknown_id(self):
        registry = PhotoRegistry()
        self.assertIsNone(registry.lookup("missing"))

    def test_len_counts_currently_alive_entries(self):
        registry = PhotoRegistry()
        # Keep strong references alive for the duration of the test: a
        # registered Photo with no other referent would otherwise be
        # collected immediately, which is exactly this unit's lesson but
        # not what this test means to exercise.
        first = Photo("p1", "Sunset", [])
        second = Photo("p2", "Sunrise", [])
        registry.register(first)
        registry.register(second)
        self.assertEqual(len(registry), 2)

    def test_entry_disappears_once_photo_is_unreferenced(self):
        registry = PhotoRegistry()
        photo = Photo("p1", "Sunset", ["orange"])
        registry.register(photo)
        self.assertEqual(len(registry), 1)
        del photo
        gc.collect()
        self.assertIsNone(registry.lookup("p1"))
        self.assertEqual(len(registry), 0)

    def test_registry_does_not_keep_photo_alive(self):
        import weakref

        registry = PhotoRegistry()
        photo = Photo("p1", "Sunset", [])
        weak = weakref.ref(photo)
        registry.register(photo)
        del photo
        gc.collect()
        self.assertIsNone(weak())


if __name__ == "__main__":
    unittest.main()

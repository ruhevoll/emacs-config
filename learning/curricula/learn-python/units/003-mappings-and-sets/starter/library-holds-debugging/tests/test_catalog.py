import unittest
from collections import Counter

from library.catalog import Book, available_titles, tally_genres


class BookHashEqualityTests(unittest.TestCase):
    def test_equal_isbn_same_title_hashes_match(self):
        a = Book("111", "Dune", "sci-fi")
        b = Book("111", "Dune", "sci-fi")
        self.assertEqual(a, b)
        self.assertEqual(hash(a), hash(b))

    def test_equal_books_have_equal_hash_even_with_different_titles(self):
        a = Book("111", "Dune", "sci-fi")
        b = Book("111", "Dune: Deluxe Edition", "sci-fi")
        self.assertEqual(a, b)
        self.assertEqual(hash(a), hash(b))

    def test_findable_in_a_set_after_relabeling(self):
        original = Book("111", "Dune", "sci-fi")
        catalog = {original}
        relabeled = Book("111", "Dune: Deluxe Edition", "sci-fi")
        self.assertIn(relabeled, catalog)


class TallyGenresTests(unittest.TestCase):
    def test_counts_each_occurrence(self):
        books = [
            Book("1", "A", "sci-fi"),
            Book("2", "B", "sci-fi"),
            Book("3", "C", "romance"),
        ]
        self.assertEqual(tally_genres(books), Counter({"sci-fi": 2, "romance": 1}))

    def test_empty_catalog_tallies_to_nothing(self):
        self.assertEqual(tally_genres([]), Counter())


class AvailableTitlesTests(unittest.TestCase):
    def test_excludes_checked_out(self):
        catalog = {"Dune", "Emma", "It"}
        checked_out = {"Emma"}
        self.assertEqual(available_titles(catalog, checked_out), {"Dune", "It"})

    def test_all_checked_out_leaves_nothing_available(self):
        catalog = {"Dune", "Emma"}
        self.assertEqual(available_titles(catalog, catalog), set())


if __name__ == "__main__":
    unittest.main()

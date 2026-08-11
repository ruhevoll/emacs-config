"""Private evaluator for Unit 3; not copied into the learner workspace."""

import importlib
import pathlib
import sys
import unittest

workspace = pathlib.Path(sys.argv[1]).resolve()
sys.path.insert(0, str(workspace))

catalog_module = importlib.import_module("menu.catalog")
tags_module = importlib.import_module("menu.tags")
report_module = importlib.import_module("menu.report")
Catalog = catalog_module.Catalog
merge_menus = catalog_module.merge_menus
normalize_dish = catalog_module.normalize_dish


class CatalogChecks(unittest.TestCase):
    def test_normalize_dish(self):
        self.assertEqual(normalize_dish("  Falafel Wrap "), "falafel wrap")

    def test_lookup_is_normalized(self):
        catalog = Catalog({"Falafel Wrap": 8.5})
        self.assertEqual(catalog["falafel wrap"], 8.5)
        self.assertEqual(catalog[" FALAFEL WRAP "], 8.5)

    def test_contains_is_normalized(self):
        catalog = Catalog({"Soup": 4.0})
        self.assertIn("SOUP", catalog)
        self.assertNotIn("bread", catalog)

    def test_resetting_under_different_case_overwrites(self):
        catalog = Catalog()
        catalog["Soup"] = 4.0
        catalog["  soup"] = 4.5
        self.assertEqual(len(catalog), 1)
        self.assertEqual(catalog["SOUP"], 4.5)

    def test_missing_dish_returns_configured_default(self):
        catalog = Catalog({"Soup": 4.0}, default_price=-1.0)
        self.assertEqual(catalog["nonexistent"], -1.0)

    def test_missing_dish_default_price_is_zero_by_default(self):
        catalog = Catalog({"Soup": 4.0})
        self.assertEqual(catalog["nonexistent"], 0.0)


class MergeMenusChecks(unittest.TestCase):
    def test_specials_override_base_on_conflict(self):
        base = {"Soup": 4.0, "Salad": 6.0}
        specials = {"soup": 4.5, "Bread": 2.0}
        self.assertEqual(
            merge_menus(base, specials),
            {"soup": 4.5, "salad": 6.0, "bread": 2.0},
        )

    def test_merge_does_not_mutate_arguments(self):
        base = {"Soup": 4.0}
        specials = {"Bread": 2.0}
        merge_menus(base, specials)
        self.assertEqual(base, {"Soup": 4.0})
        self.assertEqual(specials, {"Bread": 2.0})

    def test_merge_with_no_conflicts(self):
        self.assertEqual(
            merge_menus({"Soup": 4.0}, {"Bread": 2.0}),
            {"soup": 4.0, "bread": 2.0},
        )


class TagIndexChecks(unittest.TestCase):
    def setUp(self):
        self.dish_tags = {
            "Falafel Wrap": {"vegan", "gluten-free"},
            "Soup": {"vegan"},
            "Steak": {"gluten-free"},
        }
        self.index = tags_module.build_tag_index(self.dish_tags)

    def test_build_tag_index_inverts_correctly(self):
        self.assertEqual(self.index["vegan"], {"Falafel Wrap", "Soup"})
        self.assertEqual(self.index["gluten-free"], {"Falafel Wrap", "Steak"})

    def test_dishes_with_all_tags_is_intersection(self):
        self.assertEqual(
            tags_module.dishes_with_all_tags(self.index, {"vegan", "gluten-free"}),
            {"Falafel Wrap"},
        )

    def test_dishes_with_all_tags_empty_tags_is_empty(self):
        self.assertEqual(tags_module.dishes_with_all_tags(self.index, set()), set())

    def test_dishes_with_any_tag_is_union(self):
        self.assertEqual(
            tags_module.dishes_with_any_tag(self.index, {"vegan", "gluten-free"}),
            {"Falafel Wrap", "Soup", "Steak"},
        )

    def test_dishes_with_any_tag_empty_tags_is_empty(self):
        self.assertEqual(tags_module.dishes_with_any_tag(self.index, set()), set())

    def test_dishes_with_all_tags_unknown_tag_is_empty(self):
        self.assertEqual(
            tags_module.dishes_with_all_tags(self.index, {"vegan", "nut-free"}), set()
        )


class ReportChecks(unittest.TestCase):
    def test_render_catalog_sorted_with_two_decimals(self):
        catalog = Catalog({"Soup": 4.0, "Falafel Wrap": 8.5})
        self.assertEqual(
            report_module.render_catalog(catalog),
            "Catalog:\n  falafel wrap: 8.50\n  soup: 4.00",
        )

    def test_render_catalog_empty(self):
        self.assertEqual(report_module.render_catalog(Catalog()), "Catalog: (empty)")

    def test_render_tag_summary_sorted_with_counts(self):
        dish_tags = {
            "Falafel Wrap": {"vegan", "gluten-free"},
            "Soup": {"vegan"},
            "Steak": {"gluten-free"},
        }
        index = tags_module.build_tag_index(dish_tags)
        self.assertEqual(
            report_module.render_tag_summary(index),
            "Tags:\n  gluten-free: 2\n  vegan: 2",
        )

    def test_render_tag_summary_empty(self):
        self.assertEqual(report_module.render_tag_summary({}), "Tags: (none)")


if __name__ == "__main__":
    result = unittest.main(argv=[sys.argv[0]], verbosity=2, exit=False)
    raise SystemExit(0 if result.result.wasSuccessful() else 1)

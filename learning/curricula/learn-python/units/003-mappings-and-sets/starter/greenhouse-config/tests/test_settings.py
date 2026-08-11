import unittest
from collections import ChainMap

from greenhouse.settings import PlantSettings, layered_settings, normalize_plant


class NormalizeTests(unittest.TestCase):
    def test_strips_and_casefolds(self):
        self.assertEqual(normalize_plant("  Tomato "), "tomato")
        self.assertEqual(normalize_plant("BASIL"), "basil")


class PlantSettingsTests(unittest.TestCase):
    def test_lookup_is_case_and_whitespace_insensitive(self):
        settings = PlantSettings()
        settings["Tomato"] = {"water_ml": 200}
        self.assertEqual(settings["tomato"], {"water_ml": 200})
        self.assertEqual(settings[" TOMATO "], {"water_ml": 200})

    def test_contains_is_normalized(self):
        settings = PlantSettings()
        settings["Basil"] = {"water_ml": 50}
        self.assertIn("basil", settings)
        self.assertIn("BASIL ", settings)
        self.assertNotIn("mint", settings)

    def test_resetting_under_different_case_overwrites_not_duplicates(self):
        settings = PlantSettings()
        settings["Tomato"] = {"water_ml": 200}
        settings["  tomato"] = {"water_ml": 250}
        self.assertEqual(len(settings), 1)
        self.assertEqual(settings["TOMATO"], {"water_ml": 250})


class LayeredSettingsTests(unittest.TestCase):
    def test_returns_a_chainmap(self):
        result = layered_settings({"a": 1}, {"a": 2, "b": 2})
        self.assertIsInstance(result, ChainMap)

    def test_earlier_layer_takes_precedence(self):
        per_plant = {"water_ml": 50}
        site_defaults = {"water_ml": 200, "sun_hours": 6}
        settings = layered_settings(per_plant, site_defaults)
        self.assertEqual(settings["water_ml"], 50)
        self.assertEqual(settings["sun_hours"], 6)

    def test_write_lands_in_first_layer_only(self):
        per_plant: dict = {}
        site_defaults = {"sun_hours": 6}
        settings = layered_settings(per_plant, site_defaults)
        settings["sun_hours"] = 8
        self.assertEqual(per_plant, {"sun_hours": 8})
        self.assertEqual(site_defaults, {"sun_hours": 6})


if __name__ == "__main__":
    unittest.main()

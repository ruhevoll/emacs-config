import unittest

from weather.advice import clothing_advice


class ClothingAdviceTests(unittest.TestCase):
    def test_very_cold(self):
        self.assertEqual(clothing_advice(20), "wear a coat")

    def test_cold_boundary_is_jacket(self):
        self.assertEqual(clothing_advice(40), "bring a jacket")

    def test_mild(self):
        self.assertEqual(clothing_advice(50), "bring a jacket")

    def test_warm_boundary_is_tshirt(self):
        self.assertEqual(clothing_advice(60), "t-shirt weather")

    def test_hot_boundary_is_hydrate(self):
        self.assertEqual(clothing_advice(85), "stay hydrated")

    def test_very_hot(self):
        self.assertEqual(clothing_advice(100), "stay hydrated")


if __name__ == "__main__":
    unittest.main()

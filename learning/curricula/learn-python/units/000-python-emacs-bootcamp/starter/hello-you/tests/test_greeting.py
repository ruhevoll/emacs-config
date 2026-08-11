import unittest

from greeting.greeting import greet


class GreetTests(unittest.TestCase):
    def test_greets_ava(self):
        self.assertEqual(greet("Ava"), "Hello, Ava!")

    def test_greets_ben(self):
        self.assertEqual(greet("Ben"), "Hello, Ben!")

    def test_returns_a_string(self):
        self.assertIsInstance(greet("Cy"), str)


if __name__ == "__main__":
    unittest.main()

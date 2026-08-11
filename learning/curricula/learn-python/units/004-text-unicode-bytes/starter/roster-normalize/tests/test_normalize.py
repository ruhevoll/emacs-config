import unittest

from roster.normalize import normalize_key


class NormalizeKeyTests(unittest.TestCase):
    def test_casefolds_and_strips_whitespace(self):
        self.assertEqual(normalize_key("  Alex "), normalize_key("alex"))

    def test_combining_and_precomposed_forms_match(self):
        # Built from explicit code points (via chr()), not typed glyphs, so
        # the two spellings are unambiguously different code-point
        # sequences: one precomposed LATIN SMALL LETTER E WITH ACUTE
        # (U+00E9), one plain 'e' followed by COMBINING ACUTE ACCENT
        # (U+0301). Both render identically.
        precomposed = "Jos" + chr(0x00E9)
        decomposed = "Jose" + chr(0x0301)
        self.assertNotEqual(precomposed, decomposed)
        self.assertEqual(normalize_key(precomposed), normalize_key(decomposed))

    def test_distinct_names_have_distinct_keys(self):
        self.assertNotEqual(normalize_key("Alex"), normalize_key("Alexa"))


if __name__ == "__main__":
    unittest.main()

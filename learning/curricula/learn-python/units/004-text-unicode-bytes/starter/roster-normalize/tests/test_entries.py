import unittest

from roster.entries import dedupe, parse_rows


class ParseRowsTests(unittest.TestCase):
    def test_parses_name_and_email_stripping_field_whitespace(self):
        self.assertEqual(
            parse_rows(["  Alex Kim , alex@example.com "]),
            [("Alex Kim", "alex@example.com")],
        )

    def test_skips_blank_rows(self):
        self.assertEqual(
            parse_rows(["Alex,alex@example.com", "", "   ", "Sam,sam@example.com"]),
            [("Alex", "alex@example.com"), ("Sam", "sam@example.com")],
        )


class DedupeTests(unittest.TestCase):
    def test_keeps_first_occurrence_and_original_spelling(self):
        # Built from explicit code points (via chr()), not typed glyphs, so
        # the two spellings are unambiguously different code-point
        # sequences: one precomposed LATIN SMALL LETTER E WITH ACUTE
        # (U+00E9), one plain 'e' followed by COMBINING ACUTE ACCENT
        # (U+0301). Both render identically.
        precomposed_name = "Jos" + chr(0x00E9)
        decomposed_name = "Jose" + chr(0x0301)
        assert precomposed_name != decomposed_name
        precomposed_entry = (precomposed_name, "jose@example.com")
        decomposed_entry = (decomposed_name, "jose2@example.com")
        result = dedupe([precomposed_entry, decomposed_entry])
        self.assertEqual(result, [precomposed_entry])

    def test_case_and_whitespace_insensitive(self):
        result = dedupe([("Alex", "a@example.com"), (" ALEX ", "a2@example.com")])
        self.assertEqual(result, [("Alex", "a@example.com")])

    def test_distinct_names_both_kept(self):
        result = dedupe([("Alex", "a@example.com"), ("Sam", "s@example.com")])
        self.assertEqual(result, [("Alex", "a@example.com"), ("Sam", "s@example.com")])

    def test_empty_input(self):
        self.assertEqual(dedupe([]), [])


if __name__ == "__main__":
    unittest.main()

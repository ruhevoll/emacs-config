import unittest

from transcript.search import contains_speaker, format_tag


class ContainsSpeakerTests(unittest.TestCase):
    def test_matches_precomposed_against_combining_spelling(self):
        precomposed_name = "Jos" + chr(0x00E9)  # LATIN SMALL LETTER E WITH ACUTE
        decomposed_name = "Jose" + chr(0x0301)  # 'e' + COMBINING ACUTE ACCENT
        self.assertNotEqual(precomposed_name, decomposed_name)
        transcript_text = precomposed_name + ": Let's begin.\n"
        self.assertTrue(contains_speaker(transcript_text, decomposed_name))

    def test_absent_speaker_is_false(self):
        transcript_text = "Dana: Let's begin.\n"
        self.assertFalse(contains_speaker(transcript_text, "Sam"))


class FormatTagTests(unittest.TestCase):
    def test_combines_name_and_decoded_tag(self):
        self.assertEqual(format_tag("Dana", b"note"), "Dana: note")


if __name__ == "__main__":
    unittest.main()

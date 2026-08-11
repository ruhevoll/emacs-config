import tempfile
import unittest
from pathlib import Path

from transcript.loader import read_preview, read_transcript


class ReadTranscriptTests(unittest.TestCase):
    def test_reads_utf8_content(self):
        text = "Meeting notes: caf" + chr(0x00E9) + " review\n"
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory, "notes.txt")
            path.write_text(text, encoding="utf-8")
            self.assertEqual(read_transcript(path), text)


class ReadPreviewTests(unittest.TestCase):
    def test_preview_drops_incomplete_trailing_character(self):
        # 'e-acute' (U+00E9) is two bytes in UTF-8, so the 5-byte encoding
        # of "abc" + e-acute is deliberately truncated mid-character at 4
        # bytes.
        text = "abc" + chr(0x00E9)
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory, "notes.txt")
            path.write_bytes(text.encode("utf-8"))
            self.assertEqual(read_preview(path, 4), "abc")

    def test_preview_within_a_character_boundary_is_unaffected(self):
        text = "abc" + chr(0x00E9)
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory, "notes.txt")
            path.write_bytes(text.encode("utf-8"))
            self.assertEqual(read_preview(path, 3), "abc")
            self.assertEqual(read_preview(path, 5), text)


if __name__ == "__main__":
    unittest.main()

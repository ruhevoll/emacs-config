"""Private evaluator for Unit 4; not copied into the learner workspace."""

import importlib
import pathlib
import struct
import sys
import tempfile
import unittest

workspace = pathlib.Path(sys.argv[1]).resolve()
sys.path.insert(0, str(workspace))

records_module = importlib.import_module("intake.records")
normalize_module = importlib.import_module("intake.normalize")
report_module = importlib.import_module("intake.report")

MAGIC = records_module.MAGIC


def build_file_bytes(records, count=None):
    body_lines = [f"{record_id},{name}" for record_id, name in records]
    body = "\n".join(body_lines)
    if body:
        body += "\n"
    body_bytes = body.encode("utf-8")
    declared = len(records) if count is None else count
    header = MAGIC + struct.pack(">H", declared)
    return header + body_bytes


class HeaderChecks(unittest.TestCase):
    def test_parse_header_valid(self):
        data = MAGIC + struct.pack(">H", 3)
        self.assertEqual(records_module.parse_header(data), 3)

    def test_parse_header_bad_magic_raises(self):
        data = b"XX" + struct.pack(">H", 3)
        with self.assertRaises(ValueError):
            records_module.parse_header(data)

    def test_parse_header_too_short_raises(self):
        with self.assertRaises(ValueError):
            records_module.parse_header(MAGIC + b"\x00")


class DecodeBodyChecks(unittest.TestCase):
    def test_decode_body_strips_bom(self):
        text = "caf" + chr(0x00E9)
        data = b"\xef\xbb\xbf" + text.encode("utf-8")
        self.assertEqual(records_module.decode_body(data), text)

    def test_decode_body_without_bom(self):
        text = "plain"
        self.assertEqual(records_module.decode_body(text.encode("utf-8")), text)

    def test_decode_body_malformed_bytes_raises(self):
        with self.assertRaises(UnicodeDecodeError):
            records_module.decode_body(b"\x80\x81")


class ParseRecordsChecks(unittest.TestCase):
    def test_parse_records_basic(self):
        self.assertEqual(
            records_module.parse_records("g1,Alex\ng2,Sam\n"),
            [("g1", "Alex"), ("g2", "Sam")],
        )

    def test_parse_records_skips_blank_lines(self):
        self.assertEqual(
            records_module.parse_records("g1,Alex\n\n   \ng2,Sam\n"),
            [("g1", "Alex"), ("g2", "Sam")],
        )

    def test_parse_records_rejects_malformed_line(self):
        with self.assertRaisesRegex(ValueError, "line 1"):
            records_module.parse_records("badline")


class ImportFileChecks(unittest.TestCase):
    def test_import_file_roundtrip(self):
        records = [("g1", "Alex"), ("g2", "Sam")]
        data = build_file_bytes(records)
        with tempfile.TemporaryDirectory() as directory:
            path = pathlib.Path(directory, "roster.import")
            path.write_bytes(data)
            self.assertEqual(records_module.import_file(path), records)

    def test_import_file_record_count_mismatch_raises(self):
        records = [("g1", "Alex")]
        data = build_file_bytes(records, count=2)
        with tempfile.TemporaryDirectory() as directory:
            path = pathlib.Path(directory, "roster.import")
            path.write_bytes(data)
            with self.assertRaises(ValueError):
                records_module.import_file(path)

    def test_import_file_non_ascii_path(self):
        records = [("g1", "Alex")]
        data = build_file_bytes(records)
        with tempfile.TemporaryDirectory() as directory:
            path = pathlib.Path(directory, "caf" + chr(0x00E9) + ".import")
            path.write_bytes(data)
            self.assertEqual(records_module.import_file(path), records)


class NormalizeKeyChecks(unittest.TestCase):
    def test_combining_and_precomposed_match(self):
        precomposed = "Jos" + chr(0x00E9)
        decomposed = "Jose" + chr(0x0301)
        self.assertNotEqual(precomposed, decomposed)
        self.assertEqual(
            normalize_module.normalize_key(precomposed),
            normalize_module.normalize_key(decomposed),
        )

    def test_confusable_cyrillic_matches_latin(self):
        cyrillic = chr(0x0410) + "lex"  # CYRILLIC CAPITAL LETTER A + 'lex'
        latin = "Alex"
        self.assertNotEqual(cyrillic, latin)
        self.assertEqual(
            normalize_module.normalize_key(cyrillic),
            normalize_module.normalize_key(latin),
        )


class ReportChecks(unittest.TestCase):
    def test_find_duplicates_groups_by_key(self):
        records = [
            ("g1", "Jos" + chr(0x00E9)),
            ("g2", "Jose" + chr(0x0301)),
            ("g3", "Sam"),
        ]
        duplicates = report_module.find_duplicates(records)
        key = normalize_module.normalize_key(records[0][1])
        self.assertEqual(duplicates, {key: [records[0], records[1]]})

    def test_render_report_with_duplicates(self):
        records = [
            ("g1", "Jos" + chr(0x00E9)),
            ("g2", "Jose" + chr(0x0301)),
        ]
        duplicates = report_module.find_duplicates(records)
        expected_key = normalize_module.normalize_key(records[0][1])
        self.assertEqual(
            report_module.render_report(records, duplicates),
            "Records: 2\n"
            "Duplicate groups:\n"
            f"  {expected_key}: g1 ({records[0][1]}), g2 ({records[1][1]})",
        )

    def test_render_report_no_duplicates(self):
        records = [("g1", "Alex"), ("g2", "Sam")]
        duplicates = report_module.find_duplicates(records)
        self.assertEqual(
            report_module.render_report(records, duplicates),
            "Records: 2\nDuplicate groups: (none)",
        )


if __name__ == "__main__":
    result = unittest.main(argv=[sys.argv[0]], verbosity=2, exit=False)
    raise SystemExit(0 if result.result.wasSuccessful() else 1)

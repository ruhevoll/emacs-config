import io
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

from scoreboard.cli import main


class CliTests(unittest.TestCase):
    def test_utf8_file_to_stdout(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory, "scores.txt")
            path.write_text("Falcöns,12,15,9\nComets,WITHDRAWN\n", encoding="utf-8")
            output = io.StringIO()
            with redirect_stdout(output):
                status = main([str(path)])
        self.assertEqual(status, 0)
        self.assertEqual(
            output.getvalue(),
            "1. Falcöns — 36\nWithdrawn: Comets\nDisqualified: (none)\n",
        )


if __name__ == "__main__":
    unittest.main()

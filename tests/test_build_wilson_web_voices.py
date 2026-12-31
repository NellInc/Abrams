import hashlib
import json
from pathlib import Path
import unittest

AUDIO = Path(__file__).resolve().parents[1] / "local-audio"
BANKS = [AUDIO / name for name in ("pc-wilson-voices-v1", "pc-wilson-voices-web-v1")]


@unittest.skipUnless(all((bank / "manifest.json").is_file() for bank in BANKS), "Colonel Wilson's recordings and their browser copy are not here")
class WilsonWebVoices(unittest.TestCase):
    def test_every_line_has_a_copy_of_its_present_recording(self):
        recorded, copied = (json.loads((bank / "manifest.json").read_text())["banks"] for bank in BANKS)
        self.assertEqual({s: list(b) for s, b in recorded.items()}, {s: list(b) for s, b in copied.items()})
        for style, bank in recorded.items():
            for cue, line in bank.items():
                copy = copied[style][cue]
                with self.subTest(style=style, cue=cue):
                    self.assertEqual(copy["source_sha256"], line["sha256"], "recorded again: run tools.build_wilson_web_voices")
                    self.assertEqual({**copy, "file": 0, "sha256": 0, "source_sha256": 0}, {**line, "file": 0, "sha256": 0, "source_sha256": 0})
                    self.assertEqual(hashlib.sha256((BANKS[1] / copy["file"]).read_bytes()).hexdigest(), copy["sha256"])


if __name__ == "__main__":
    unittest.main()

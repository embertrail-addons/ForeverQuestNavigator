"""Texts shown in the game may only use characters WoW's fonts can draw. The arrow
U+2192 showed as an empty box in the client (zone level plan, "Key Bindings -> AddOns"),
so it and its relatives are not allowed in addon code or translations; use "›" instead.
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
MISSING = {"→": "rightwards arrow", "←": "leftwards arrow", "↑": "upwards arrow",
           "↓": "downwards arrow", "✓": "check mark", "✔": "heavy check mark"}


class FontGlyphTest(unittest.TestCase):
    def test_no_glyphs_the_game_fonts_lack(self):
        offenders = []
        for folder in ("Core", "UI", "Navigation", "Locales"):
            for path in sorted((ROOT / folder).glob("*.lua")):
                for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                    for glyph, name in MISSING.items():
                        if glyph in line:
                            offenders.append(f"{folder}/{path.name}:{number}: {name}")
        self.assertEqual(offenders, [])


if __name__ == "__main__":
    unittest.main()

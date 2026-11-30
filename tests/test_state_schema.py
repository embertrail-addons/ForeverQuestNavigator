"""Every field of the navigator state S (and of S.insights / S.comfort) is listed in
Core/StateSchema.lua with its area, and every listed field is still used. New state must
be declared there first, so it is clear what exists and where it belongs.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]


def code_files():
    for folder in ("Core", "UI"):
        for path in sorted((ROOT / folder).glob("*.lua")):
            if path.name not in ("Locale.lua", "StateSchema.lua"):
                yield path.read_text(encoding="utf-8")


def schema():
    text = (ROOT / "Core" / "StateSchema.lua").read_text(encoding="utf-8")
    def names(pattern):
        found = set()
        for match in re.finditer(pattern, text):
            found.update(re.findall(r'"(\w+)"', match.group(1)))
        return found
    return (names(r"Schema\.areas\.\w+ = \{([^}]*)\}"), names(r"Schema\.insights = \{([^}]*)\}"),
            names(r"Schema\.comfort = \{([^}]*)\}"))


class StateSchemaTest(unittest.TestCase):
    def test_every_state_field_is_listed_and_used(self):
        top, insights, comfort = set(), set(), set()
        for text in code_files():
            top |= set(re.findall(r"\bS\.([a-zA-Z]+)\b", text))
            insights |= set(re.findall(r"\bS\.insights\.([a-zA-Z]+)\b", text))
            comfort |= set(re.findall(r"\bS\.comfort\.([a-zA-Z]+)\b", text))
        listed_top, listed_insights, listed_comfort = schema()
        self.assertEqual(sorted(top - listed_top), [], "S fields missing in Core/StateSchema.lua")
        self.assertEqual(sorted(listed_top - top), [], "listed S fields no longer used")
        self.assertEqual(sorted(insights - listed_insights), [], "S.insights fields missing in the schema")
        self.assertEqual(sorted(listed_insights - insights), [], "listed S.insights fields no longer used")
        self.assertEqual(sorted(comfort - listed_comfort), [], "S.comfort fields missing in the schema")
        self.assertEqual(sorted(listed_comfort - comfort), [], "listed S.comfort fields no longer used")


if __name__ == "__main__":
    unittest.main()

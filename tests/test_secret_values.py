"""Names and values of other units can be "secret" in instances on newer clients: they may
not be compared, stored or used as table keys. This test keeps every read of such values on
the guarded path:

* unit APIs for anything but "player" go through addon.Client (Client.Text, Client.Flag,
  Client.Number), which drop secret values;
* tooltips are read with pcall(tooltip.GetUnit, tooltip) / pcall(tooltip.GetItem, tooltip)
  followed by a Client.Secret check, never with a direct method call.
"""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
UNIT_APIS = ("UnitName", "UnitGUID", "UnitLevel", "UnitClass", "UnitIsDead", "UnitHealth", "UnitHealthMax",
             "UnitClassification", "UnitCreatureType", "UnitReaction", "UnitIsFriend", "UnitCanAttack",
             "UnitIsPlayer", "UnitExists", "UnitIsUnit", "UnitAffectingCombat", "GetUnitName", "UnitRace")
DIRECT = re.compile(r"\b(" + "|".join(UNIT_APIS) + r")\(\s*([^),]*)")
TOOLTIP_METHOD = re.compile(r":(GetUnit|GetItem)\(")
TOOLTIP_PCALL = re.compile(r"pcall\(\s*\w+\.(GetUnit|GetItem)\s*,")


def lua_files():
    for folder in ("Core", "UI", "Navigation"):
        for path in sorted((ROOT / folder).glob("*.lua")):
            if path.name != "Client.lua":
                yield path


def code_of(line):
    return line.split("--", 1)[0]


def lua_lines(path):
    """(number, code) of the Lua code outside long strings: secure snippets in [[ ... ]] run in
    WoW's restricted environment, where addon.Client does not exist."""
    inside = False
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if inside:
            if "]]" in line:
                inside = False
            continue
        code = code_of(line)
        if "[[" in code and "]]" not in code.split("[[", 1)[1]:
            inside = True
            code = code.split("[[", 1)[0]
        yield number, code


class SecretValueTest(unittest.TestCase):
    def test_unit_apis_for_other_units_go_through_client(self):
        problems = []
        for path in lua_files():
            for number, code in lua_lines(path):
                for match in DIRECT.finditer(code):
                    argument = match.group(2).strip()
                    if argument != '"player"':
                        problems.append("%s:%d %s(%s)" % (path.relative_to(ROOT), number, match.group(1), argument))
        self.assertEqual(problems, [], "read other units through addon.Client: " + ", ".join(problems))

    def test_tooltips_are_read_protected_and_checked(self):
        problems = []
        for path in lua_files():
            lines = path.read_text(encoding="utf-8").splitlines()
            for number, line in enumerate(lines, 1):
                code = code_of(line)
                if TOOLTIP_METHOD.search(code):
                    problems.append("%s:%d direct tooltip read" % (path.relative_to(ROOT), number))
                if TOOLTIP_PCALL.search(code):
                    following = " ".join(code_of(next_line) for next_line in lines[number - 1:number + 2])
                    if "Secret(" not in following:
                        problems.append("%s:%d tooltip value without a Secret check" % (path.relative_to(ROOT), number))
        self.assertEqual(problems, [], ", ".join(problems))


if __name__ == "__main__":
    unittest.main()

"""Unit data (names, GUIDs, flags) can be secret inside instances. Outside Core/Client.lua,
FQN must not call these unit APIs directly for other units: comparing, testing or using
a secret value as a table key fails and taints FQN. Calls for "player" are fine.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
APIS = (r"(?:UnitName|UnitGUID|UnitIsDead|UnitIsDeadOrGhost|UnitExists|UnitIsUnit|UnitIsTapDenied"
        r"|UnitCanAttack|UnitThreatSituation|GetRaidTargetIndex|GetLootSourceInfo)")
CALL = re.compile(r"(?<![.\w])" + APIS + r"\(\s*([^)]*)\)")


def strip(text):
    # Secure snippets ([[...]]) run in WoW's restricted environment, not in FQN's code.
    text = re.sub(r"\[\[.*?\]\]", "", text, flags=re.S)
    text = re.sub(r"--[^\n]*", "", text)
    return re.sub(r'"(?:\\.|[^"\\])*"', '""', text)


class SecretUnitReadsTest(unittest.TestCase):
    def test_unit_apis_are_read_through_client(self):
        offenders = []
        for folder in ("Core", "UI", "Navigation"):
            for path in sorted((ROOT / folder).glob("*.lua")):
                if path.name in ("Client.lua", "Locale.lua"):
                    continue
                for number, line in enumerate(strip(path.read_text(encoding="utf-8")).splitlines(), 1):
                    for match in CALL.finditer(line):
                        if match.group(1).strip() == '""':  # the "player" unit, after stripping strings
                            continue
                        offenders.append(f"{folder}/{path.name}:{number}: {match.group(0)}")
        self.assertEqual(offenders, [])


if __name__ == "__main__":
    unittest.main()

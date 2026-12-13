"""Modules installed with the navigator state (S, F) must not use Bootstrap's local names.

Code moved out of Core/Bootstrap.lua keeps working in tests even when it still calls a
Bootstrap local (the name then resolves to a missing global only at run time). This test
finds such leftovers statically.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
MODULES = ["NavigatorHints", "NavigatorHub", "NavigatorComfort", "RefreshPipeline", "NavigatorAdvice", "NavigatorRender", "NavigatorLog", "NavigatorActions", "NavigatorQuestie", "NavigatorGroup", "NavigatorMotion", "NavigatorPlanning",
           "NavigatorQuestMenu", "NavigatorCommands", "NavigatorNavi", "NavigatorHelp", "NavigatorField",
           "NavigatorWays", "NavigatorChronicle", "NavigatorStage", "NavigatorCalm", "NavigatorPace", "NavigatorLookahead", "NavigatorJourney", "NavigatorToolkit", "NavigatorCompanion", "NavigatorDiscovery"]
ALLOWED = {"L", "S", "F", "addon", "_", "addonName", "integration"}


def bootstrap_locals():
    source = (ROOT / "Core" / "Bootstrap.lua").read_text(encoding="utf-8")
    names = set()
    for match in re.finditer(r"^local function (\w+)", source, re.M):
        names.add(match.group(1))
    for match in re.finditer(r"^local ([\w, ]+?)\s*(?:=|$)", source, re.M):
        names.update(name.strip() for name in match.group(1).split(","))
    return names - ALLOWED


def code_without_comments_and_strings(text):
    text = re.sub(r"--\[\[.*?\]\]", "", text, flags=re.S)
    text = re.sub(r"--[^\n]*", "", text)
    text = re.sub(r'"(?:\\.|[^"\\])*"', '""', text)
    return re.sub(r"'(?:\\.|[^'\\])*'", "''", text)


class ModuleLocalsTest(unittest.TestCase):
    def test_installed_modules_use_no_bootstrap_locals(self):
        names = bootstrap_locals()
        self.assertIn("ScheduleRefresh", names)
        for module in MODULES:
            path = ROOT / "Core" / f"{module}.lua"
            code = code_without_comments_and_strings(path.read_text(encoding="utf-8"))
            own = set(re.findall(r"local (?:function )?(\w+)", code))
            own.update(name.strip() for match in re.findall(r"local ([\w, ]+)\s*=", code) for name in match.split(","))
            own.update(re.findall(r"function\s*\(([^)]*)\)", code) and
                       {name.strip() for args in re.findall(r"function[\w.:\s]*\(([^)]*)\)", code) for name in args.split(",")})
            leftovers = sorted(name for name in names - own
                               if re.search(r"(?<![.\w:])" + re.escape(name) + r"\b", code))
            self.assertEqual(leftovers, [], f"{module}.lua uses Bootstrap locals")


if __name__ == "__main__":
    unittest.main()

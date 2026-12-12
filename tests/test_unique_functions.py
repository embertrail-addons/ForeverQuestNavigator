"""The navigator modules share one table F of functions (Core/Bootstrap.lua installs them in
order). A second "function F.Name" in another module silently replaces the first one, so
every name may be defined only once."""
import re
import unittest
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFINITION = re.compile(r"^\s*function F\.(\w+)\s*\(|^\s*F\.(\w+)\s*=\s*function\b", re.M)


class UniqueFunctionTest(unittest.TestCase):
    def test_each_shared_function_is_defined_once(self):
        places = defaultdict(list)
        for path in sorted((ROOT / "Core").glob("*.lua")):
            text = path.read_text(encoding="utf-8")
            for match in DEFINITION.finditer(text):
                name = match.group(1) or match.group(2)
                places[name].append("%s:%d" % (path.name, text.count("\n", 0, match.start()) + 1))
        twice = {name: where for name, where in places.items() if len(where) > 1}
        self.assertEqual(twice, {}, "defined more than once: %s" % twice)


if __name__ == "__main__":
    unittest.main()

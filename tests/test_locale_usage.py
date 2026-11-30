"""Every English text key is used by the addon (directly, as a quoted key, or through a
dynamic prefix such as L["Design_" .. key]). Unused texts only cost translation work.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]


def locale_keys():
    text = (ROOT / "Core" / "Locale.lua").read_text(encoding="utf-8")
    english = text.split("local german", 1)[0]
    return sorted(set(re.findall(r"^    (\w+) = ", english, re.M)))


def addon_code():
    parts = []
    for folder in ("Core", "UI", "Navigation"):
        for path in sorted((ROOT / folder).glob("*.lua")):
            if path.name != "Locale.lua":
                parts.append(path.read_text(encoding="utf-8"))
    parts.append((ROOT / "Bindings.xml").read_text(encoding="utf-8"))
    return "\n".join(parts)


def unused_keys():
    code = addon_code()
    prefixes = set(re.findall(r'L\["(\w+_)"\s*\.\.', code))
    unused = []
    for key in locale_keys():
        if re.search(r"\b" + re.escape(key) + r"\b", code):
            continue
        prefix = re.match(r"^([A-Za-z]+_)", key)
        if prefix and prefix.group(1) in prefixes:
            continue
        unused.append(key)
    return unused


class LocaleUsageTest(unittest.TestCase):
    def test_every_text_key_is_used(self):
        self.assertEqual(unused_keys(), [])


if __name__ == "__main__":
    print("\n".join(unused_keys()))

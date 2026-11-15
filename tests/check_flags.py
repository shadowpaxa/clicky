#!/usr/bin/env python3
"""Checks that every name in tools/write_entry_flags.py's RULES has the number RULES gives it in
TrinityCore's current source.

Blizzard doesn't document the numbers in the game's tables that EntryFlags.lua's letters are built
from. TrinityCore (an open-source WoW server) names them, so RULES says which of its names each
number is, and this fails, naming each one, when TrinityCore has the name with another number, with
more than one, or no longer has it: a sign the comment on a rule is out of date.

The source is the files tests/fetch.sh caches in tests/.cache/trinitycore (or --source DIR):
SharedDefines.h and SpellAuraDefines.h (src/server/game/Miscellaneous, .../Spells/Auras). Python
standard library only.
"""

import argparse
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
FILES = ("SharedDefines.h", "SpellAuraDefines.h")


def values(text, name):
    """Every number the source gives name (an enum entry: NAME = 12, or NAME = 0x00000800)."""
    found = re.findall(r"^\s*%s\s*=\s*(0[xX][0-9a-fA-F]+|\d+)\b" % re.escape(name), text, re.M)
    return {int(number, 0) for number in found}


def check(rules, source):
    problems = []
    text = ""
    for name in FILES:
        path = os.path.join(source, name)
        if not os.path.exists(path):
            return ["%s is missing: run tests/fetch.sh" % path]
        with open(path, encoding="utf-8", errors="replace") as f:
            text += f.read() + "\n"
    for kind, name, value, _ in rules:
        found = values(text, name)
        if not found:
            problems.append("%s (%s, %d): TrinityCore has no such name" % (name, kind, value))
        elif found != {value}:
            problems.append("%s (%s): RULES says %d, TrinityCore says %s" % (
                name, kind, value, ", ".join(str(v) for v in sorted(found))))
    return problems


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", default=os.path.join(ROOT, "tests", ".cache", "trinitycore"))
    args = parser.parse_args()
    import write_entry_flags
    problems = check(write_entry_flags.RULES, args.source)
    for problem in problems:
        print(problem)
    if problems:
        sys.exit(1)
    print("%d rules match TrinityCore's names" % len(write_entry_flags.RULES))


if __name__ == "__main__":
    main()

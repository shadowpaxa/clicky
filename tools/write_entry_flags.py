#!/usr/bin/env python3
"""Writes EntryFlags.lua: for each toy and spell in ToyList.lua, the facts the grid's filters read
(the Toys and Spells tabs have them; Mounts, Pets and Items don't: GridFilters.lua).

An entry's spell is a toy's first "Use:" spell (ItemXItemEffect, ItemEffect with TriggerType 0,
lowest LegacySlotIndex) or the spell itself.
The letters (LETTERS, which is also the legend written into EntryFlags.lua) come from the game's
tables for the build ToyList.lua names (wago.tools serves any build; update_toys.py runs this
after it writes the list, so the two files always match):

  I, N, Z and O are about the spell's cast: its cast time is instant and it isn't channelled (a
  channel stops when you move), it's marked as not usable in raid instances or not usable in
  instances, it names an area it works in, it can only be used outdoors.
  H, E, F, T, X, L, S, C, V and P are about what the spell, or one it triggers (EffectTriggerSpell,
  four steps deep), does, from its SpellEffect rows: most of them only when it acts on you.

The numbers those rules test are not in this file's logic. Blizzard doesn't document the game's
tables, so RULES names each number as TrinityCore (an open-source WoW server, which reads the
same tables) does; tests/check_flags.py checks every name in RULES has that number in
TrinityCore's current source, and the code below takes its numbers from RULES only. To add a
letter: add its numbers to RULES, a row to LETTERS, and its condition to main().

Python standard library only. Running it again for the same build writes the same file.
"""

import collections
import csv
import io
import os
import re
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LIST_PATH = os.path.join(ROOT, "ToyList.lua")
OUT_PATH = os.path.join(ROOT, "EntryFlags.lua")
USER_AGENT = "clicky-toylist/1.0 (+https://github.com/shadowpaxa/clicky)"
CSV_URL = "https://wago.tools/db2/%s/csv?build=%s"
ENTRY_LINE = re.compile(r'^\t(?:(\d+)|"([sim])(\d+)"|"p\d+:\d+"),$')
BUILD_LINE = re.compile(r'^ns\.TOY_LIST_BUILD = "([^"]+)"$', re.M)

# Every number the letters test: (kind, TrinityCore's name for it, the value in the game's tables,
# the column or table field that holds it). tests/check_flags.py checks the names and values.
RULES = (
    ("aura", "SPELL_AURA_MOD_CONFUSE", 5, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_MOD_FEAR", 7, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_MOD_STUN", 12, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_MOD_ROOT", 26, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_MOD_DECREASE_SPEED", 33, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_SPEED_LIMIT_MAX", 191, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_FORCE_MOVE_FORWARD", 241, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_MOD_ROOT_DISABLE_GRAVITY", 297, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_MOD_STUN_DISABLE_GRAVITY", 298, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_MOD_FEAR_2", 407, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_MOD_ROOT_2", 455, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_FEATHER_FALL", 105, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_WATER_WALK", 104, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_MOD_INCREASE_SPEED", 31, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_TRANSFORM", 56, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_MOD_SCALE", 61, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_MOD_SCALE_2", 239, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_CHANGE_MODEL_FOR_ALL_HUMANOIDS", 233, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_SCREEN_EFFECT", 260, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_CONTROL_VEHICLE", 236, "SpellEffect.EffectAura"),
    ("aura", "SPELL_AURA_SET_VEHICLE_ID", 296, "SpellEffect.EffectAura"),
    ("effect", "SPELL_EFFECT_TELEPORT_UNITS", 252, "SpellEffect.Effect"),
    ("effect", "SPELL_EFFECT_KNOCK_BACK", 98, "SpellEffect.Effect"),
    ("effect", "SPELL_EFFECT_SUMMON", 28, "SpellEffect.Effect"),
    ("effect", "SPELL_EFFECT_TRANS_DOOR", 50, "SpellEffect.Effect"),
    ("effect", "SPELL_EFFECT_SUMMON_OBJECT_WILD", 76, "SpellEffect.Effect"),
    # A summon's SummonProperties row, found by the effect's EffectMiscValue_1.
    ("summon category", "SUMMON_CATEGORY_WILD", 0, "SummonProperties.Control"),
    ("summon category", "SUMMON_CATEGORY_PUPPET", 3, "SummonProperties.Control"),
    ("summon category", "SUMMON_CATEGORY_POSSESSED_VEHICLE", 4, "SummonProperties.Control"),
    ("summon category", "SUMMON_CATEGORY_VEHICLE", 5, "SummonProperties.Control"),
    ("target", "TARGET_UNIT_CASTER", 1, "SpellEffect.ImplicitTarget_0"),
    ("target", "TARGET_DEST_HOME", 9, "SpellEffect.ImplicitTarget_1"),
    ("target", "TARGET_DEST_DEST", 87, "SpellEffect.ImplicitTarget_0"),
    ("target", "TARGET_DEST_DEST_GROUND", 138, "SpellEffect.ImplicitTarget_0"),
    ("attribute", "SPELL_ATTR0_ONLY_OUTDOORS", 0x8000, "SpellMisc.Attributes_0"),
    ("attribute", "SPELL_ATTR1_IS_CHANNELLED", 0x4, "SpellMisc.Attributes_1"),
    ("attribute", "SPELL_ATTR1_IS_SELF_CHANNELLED", 0x40, "SpellMisc.Attributes_1"),
    ("attribute", "SPELL_ATTR6_NOT_IN_RAID_INSTANCES", 0x800, "SpellMisc.Attributes_6"),
    ("attribute", "SPELL_ATTR11_NOT_USABLE_IN_INSTANCES", 0x800, "SpellMisc.Attributes_11"),
)
VALUE = {name: value for _, name, value, _ in RULES}


def numbers(*names):
    """The values of those names as the game's CSV files write them."""
    return {str(VALUE[name]) for name in names}


# The letters, in the order written, and what each says; the legend written into EntryFlags.lua.
LETTERS = (
    ("I", "instant: no cast time, not channelled"),
    ("N", "not in instances: marked not for raid instances, or not for instances"),
    ("Z", "zone-limited"),
    ("O", "outdoors only"),
    ("H", "restricts your movement"),
    ("E", "hearthstone"),
    ("F", "movement: slow fall, water walking, a speed boost or a launch"),
    ("T", "transformations"),
    ("X", "transform others"),
    ("L", "altered reality, in the world"),
    ("S", "altered reality, on the screen"),
    ("C", "remote control"),
    ("V", "vehicles"),
    ("P", "placeables"),
)
EFFECT_LETTERS = "".join(letter for letter, _ in LETTERS if letter not in "INZO")
MOVEMENT_RESTRICTING = numbers(
    "SPELL_AURA_MOD_CONFUSE", "SPELL_AURA_MOD_FEAR", "SPELL_AURA_MOD_STUN", "SPELL_AURA_MOD_ROOT",
    "SPELL_AURA_MOD_DECREASE_SPEED", "SPELL_AURA_SPEED_LIMIT_MAX", "SPELL_AURA_FORCE_MOVE_FORWARD",
    "SPELL_AURA_MOD_ROOT_DISABLE_GRAVITY", "SPELL_AURA_MOD_STUN_DISABLE_GRAVITY",
    "SPELL_AURA_MOD_FEAR_2", "SPELL_AURA_MOD_ROOT_2")
MOVEMENT_AURAS = numbers("SPELL_AURA_FEATHER_FALL", "SPELL_AURA_WATER_WALK", "SPELL_AURA_MOD_INCREASE_SPEED")
TRANSFORM_AURAS = numbers("SPELL_AURA_TRANSFORM", "SPELL_AURA_MOD_SCALE", "SPELL_AURA_MOD_SCALE_2")
VEHICLE_AURAS = numbers("SPELL_AURA_CONTROL_VEHICLE", "SPELL_AURA_SET_VEHICLE_ID")
VEHICLE_SUMMONS = numbers("SUMMON_CATEGORY_POSSESSED_VEHICLE", "SUMMON_CATEGORY_VEHICLE")
PLACED_AT_A_SPOT = numbers("TARGET_DEST_DEST", "TARGET_DEST_DEST_GROUND")
PLACEABLE_EFFECTS = numbers("SPELL_EFFECT_TRANS_DOOR", "SPELL_EFFECT_SUMMON_OBJECT_WILD")


def get(url):
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=600) as response:
        return response.read().decode("utf-8")


def list_build(list_path=LIST_PATH):
    """The build ToyList.lua was written from."""
    with open(list_path, encoding="utf-8") as f:
        found = BUILD_LINE.search(f.read())
    if not found:
        raise SystemExit("%s names no build (ns.TOY_LIST_BUILD)" % list_path)
    return found.group(1)


def table(name, build):
    return csv.DictReader(io.StringIO(get(CSV_URL % (name, build)), newline=""))


def entries(list_path=LIST_PATH):
    keys = []
    with open(list_path, encoding="utf-8") as f:
        for line in f:
            if line.startswith("ns.TOY_HIDDEN"):
                break
            m = ENTRY_LINE.match(line.rstrip("\n"))
            if m and m.group(1):
                keys.append(("", int(m.group(1))))
            elif m and m.group(2):
                keys.append((m.group(2), int(m.group(3))))
    return keys


def header():
    legend = "".join("--   %s  %s\n" % letter for letter in LETTERS)
    return ("-- What the grid's filters read for each entry in ToyList.lua (GridFilters.lua), keyed as there:\n"
            "-- letters, each a fact the game's tables give about the entry's spell.\n"
            "--   ns.ENTRY_FLAGS        key -> letters; an entry with none is left out\n"
            "--   ns.ENTRY_FLAGS_BUILD  the WoW build it was written from (ToyList.lua's)\n"
            "-- The letters:\n" + legend +
            "-- Generated by tools/write_entry_flags.py from the game's tables; don't edit by hand.\n")


def main(build=None, read=None, list_path=LIST_PATH, out_path=OUT_PATH):
    """build (default: the one ToyList.lua names) and read (table name -> rows as dicts, default
    wago.tools) are for tests and update_toys.py."""
    build = build or list_build(list_path)
    print("build", build)

    def rows(name):
        found = list(read(name) if read else table(name, build))
        if not found: # a failed or partial download must not write a file that drops every flag
            raise SystemExit("table %s is empty" % name)
        return found

    item_effects = {r["ID"]: r for r in rows("ItemEffect") if r["TriggerType"] == "0"}
    uses = collections.defaultdict(list)
    for r in rows("ItemXItemEffect"):
        e = item_effects.get(r["ItemEffectID"])
        if e and e["SpellID"] != "0":
            uses[int(r["ItemID"])].append((int(e["LegacySlotIndex"]), int(e["SpellID"])))
    item_spell = {item: min(spells)[1] for item, spells in uses.items()}
    cast_base = {int(r["ID"]): int(r["Base"]) for r in rows("SpellCastTimes")}
    misc = {}
    for r in rows("SpellMisc"):
        if r["DifficultyID"] == "0":
            misc[int(r["SpellID"])] = (int(r["CastingTimeIndex"]), int(r["Attributes_0"]), int(r["Attributes_6"]),
                                       int(r["Attributes_1"]), int(r["Attributes_11"]))
    zoned = {int(r["SpellID"]) for r in rows("SpellCastingRequirements") if r["RequiredAreasID"] != "0"}
    control = {r["ID"]: r["Control"] for r in rows("SummonProperties")}
    caster = numbers("TARGET_UNIT_CASTER")
    channelled = VALUE["SPELL_ATTR1_IS_CHANNELLED"] | VALUE["SPELL_ATTR1_IS_SELF_CHANNELLED"]
    home = numbers("TARGET_DEST_HOME")
    teleport = numbers("SPELL_EFFECT_TELEPORT_UNITS")
    knock_back = numbers("SPELL_EFFECT_KNOCK_BACK")
    summon = numbers("SPELL_EFFECT_SUMMON")
    puppet = numbers("SUMMON_CATEGORY_PUPPET")
    wild = numbers("SUMMON_CATEGORY_WILD")
    all_humanoids = numbers("SPELL_AURA_CHANGE_MODEL_FOR_ALL_HUMANOIDS")
    screen = numbers("SPELL_AURA_SCREEN_EFFECT")
    triggers = collections.defaultdict(set)
    does = collections.defaultdict(set) # spell -> its own effect letters
    for r in rows("SpellEffect"):
        spell = int(r["SpellID"])
        if r["EffectTriggerSpell"] != "0":
            triggers[spell].add(int(r["EffectTriggerSpell"]))
        effect, aura, on_you = r["Effect"], r["EffectAura"], r["ImplicitTarget_0"] in caster
        summoned = control.get(r["EffectMiscValue_1"]) if effect in summon else None
        if aura in MOVEMENT_RESTRICTING and on_you:
            does[spell].add("H")
        if effect in teleport and r["ImplicitTarget_1"] in home:
            does[spell].add("E")
        if on_you and (aura in MOVEMENT_AURAS or effect in knock_back):
            does[spell].add("F")
        if aura in TRANSFORM_AURAS:
            does[spell].add("T" if on_you else "X")
        if aura in all_humanoids:
            does[spell].add("L")
        if aura in screen:
            does[spell].add("S")
        if summoned in puppet:
            does[spell].add("C")
        if summoned in VEHICLE_SUMMONS or aura in VEHICLE_AURAS:
            does[spell].add("V")
        if effect in PLACEABLE_EFFECTS or (summoned in wild and r["ImplicitTarget_0"] in PLACED_AT_A_SPOT):
            does[spell].add("P")

    def effects(spell):
        # Breadth first, so each spell is reached by its shortest chain: a spell first met at the
        # depth limit through a long chain still has its triggers followed when a shorter one reaches it.
        seen, level, found = {spell}, [spell], set()
        for depth in range(5):
            following = []
            for s in level:
                found |= does.get(s, set())
                if depth < 4:
                    for t in sorted(triggers.get(s, ())):
                        if t not in seen:
                            seen.add(t)
                            following.append(t)
            level = following
        return found

    def letters_of(spell):
        letters = ""
        m = misc.get(spell)
        if m and cast_base.get(m[0]) == 0 and not m[3] & channelled:
            letters += "I"
        if m and (m[2] & VALUE["SPELL_ATTR6_NOT_IN_RAID_INSTANCES"]
                  or m[4] & VALUE["SPELL_ATTR11_NOT_USABLE_IN_INSTANCES"]):
            letters += "N"
        if spell in zoned:
            letters += "Z"
        if m and m[1] & VALUE["SPELL_ATTR0_ONLY_OUTDOORS"]:
            letters += "O"
        found = effects(spell)
        return letters + "".join(letter for letter in EFFECT_LETTERS if letter in found)

    lines = []
    for kind, id_ in entries(list_path):
        if kind not in ("", "s"): # items and mounts: no tab of theirs reads them
            continue
        spell = id_ if kind == "s" else item_spell.get(id_)
        if not spell:
            continue
        letters = letters_of(spell)
        if letters:
            key = str(id_) if kind == "" else '"%s%d"' % (kind, id_)
            lines.append('\t[%s] = "%s",\n' % (key, letters))
    with open(out_path, "w", encoding="utf-8", newline="\n") as f:
        f.write(header())
        f.write("-- Last updated from WoW build %s.\n\nlocal _, ns = ...\n\nns.ENTRY_FLAGS_BUILD = \"%s\"\n"
                "ns.ENTRY_FLAGS = {\n" % (build, build))
        f.writelines(lines)
        f.write("}\n")
    print(len(lines), "entries written")


if __name__ == "__main__":
    import sys
    main(sys.argv[1] if len(sys.argv) > 1 else None)

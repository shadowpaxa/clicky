-- tools/write_entry_flags.py writes EntryFlags.lua from the game's tables (wago.tools). Its docstring
-- is the spec for each letter. These tests run it offline: a Python snippet hands main() small tables
-- and a small ToyList.lua, so each rule is checked on a fixture, boundaries included. The last tests
-- run tests/check_flags.py (its rules' names against TrinityCore's headers) on fixture headers, and
-- check the shipped EntryFlags.lua names the build ToyList.lua does.

local function Write(text)
	local path = os.tmpname()
	local f = assert(io.open(path, "w"))
	f:write(text)
	f:close()
	return path
end

-- Runs a command; returns whether it succeeded, and what it printed.
local function Run(command)
	local pipe = assert(io.popen(command .. " 2>&1; echo exit=$?"))
	local out = pipe:read("*a")
	pipe:close()
	return out:match("exit=0\n$") ~= nil, out
end

local function Literal(value)
	if type(value) == "table" then
		local parts = {}
		for _, v in ipairs(value) do
			parts[#parts + 1] = Literal(v)
		end
		if #parts > 0 then
			return "[" .. table.concat(parts, ",") .. "]"
		end
		local keys = {}
		for k in pairs(value) do
			keys[#keys + 1] = k
		end
		table.sort(keys)
		for _, k in ipairs(keys) do
			parts[#parts + 1] = Literal(k) .. ":" .. Literal(value[k])
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	return ("%q"):format(tostring(value))
end

local COLUMNS = {
	ItemEffect = { ID = 0, SpellID = 0, TriggerType = 0, LegacySlotIndex = 0 },
	ItemXItemEffect = { ItemID = 0, ItemEffectID = 0 },
	SpellCastTimes = { ID = 0, Base = 1000 },
	SpellMisc = { SpellID = 0, DifficultyID = 0, CastingTimeIndex = 1, Attributes_0 = 0, Attributes_1 = 0, Attributes_6 = 0,
		Attributes_11 = 0 },
	SpellCastingRequirements = { SpellID = 0, RequiredAreasID = 0 },
	SummonProperties = { ID = 0, Control = 0 },
	SpellEffect = {
		SpellID = 0, Effect = 0, EffectAura = 0, ImplicitTarget_0 = 0, ImplicitTarget_1 = 0,
		EffectTriggerSpell = 0, EffectMiscValue_1 = 0,
	},
}

-- A fixture: game tables (rows filled in with their column defaults) and an entry list. Every table
-- starts with one row nothing refers to, since the script refuses an empty table.
local Fixture = {}
Fixture.__index = Fixture

local function NewFixture()
	local fx = setmetatable({ tables = {}, entries = {} }, Fixture)
	for name in pairs(COLUMNS) do
		fx.tables[name] = {}
		fx:row(name, { [next(COLUMNS[name])] = 0 })
	end
	fx:row("SpellCastTimes", { ID = 1, Base = 1000 })
	fx:row("SpellCastTimes", { ID = 2, Base = 0 })
	return fx
end

function Fixture:row(name, values)
	local row = {}
	for column, default in pairs(COLUMNS[name]) do
		row[column] = values[column] ~= nil and values[column] or default
	end
	for column in pairs(values) do
		assert(COLUMNS[name][column], "no column " .. column)
	end
	table.insert(self.tables[name], row)
	return self
end

function Fixture:misc(spell, values)
	values.SpellID = spell
	return self:row("SpellMisc", values)
end

function Fixture:effect(spell, values)
	values.SpellID = spell
	return self:row("SpellEffect", values)
end

-- A toy or item with a "Use:" effect row.
function Fixture:use(item, effectID, spell, slot, trigger)
	self:row("ItemEffect", { ID = effectID, SpellID = spell, LegacySlotIndex = slot or 0, TriggerType = trigger or 0 })
	return self:row("ItemXItemEffect", { ItemID = item, ItemEffectID = effectID })
end

-- Runs main() on the fixture and the entry lines (default: those the fixture names). Returns whether it
-- succeeded, what it printed, and the file it wrote (nil if none).
function Fixture:run(listText)
	local list = Write(listText or ("ns.TOY_IDS = {\n" .. table.concat(self.entries, "\n") .. "\n}\nns.TOY_HIDDEN = {\n}\n"))
	local out = os.tmpname()
	os.remove(out)
	local code = ("import sys; sys.path.insert(0, 'tools'); import write_entry_flags as w; T=%s; "
		.. "w.main(build=%s, read=lambda n: T[n], list_path=%s, out_path=%s)"):format(
		Literal(self.tables), self.build == false and "None" or Literal(self.build or "1.2.3.4"),
		Literal(list), Literal(out))
	local ok, printed = Run("python3 -I -c " .. ("'%s'"):format(code:gsub("'", "'\\''")))
	os.remove(list)
	local f = io.open(out)
	local text = f and f:read("*a")
	if f then
		f:close()
		os.remove(out)
	end
	return ok, printed, text
end

-- The flags written for the fixture, as { [key as written] = letters }, in file order too.
function Fixture:flags()
	local ok, printed, text = self:run()
	assert(ok, printed)
	local flags, order = {}, {}
	for key, letters in text:gmatch('\n\t%[([^%]]+)%] = "(%a+)",') do
		flags[key] = letters
		order[#order + 1] = key
	end
	return flags, order, text
end

-- Adds a toy 100 whose use spell is spell 5000, with the given misc/effects, and returns its flags.
local function SpellFlags(setup)
	local fx = NewFixture()
	fx:use(100, 1, 5000)
	fx.entries = { "\t100," }
	setup(fx)
	return fx:flags()["100"]
end

local function AuraOnYou(aura)
	return function(fx)
		fx:effect(5000, { EffectAura = aura, ImplicitTarget_0 = 1 })
	end
end

describe("EntryFlags.lua writer", function()
	it("I: instant only when the cast time row's Base is 0 and the spell isn't channelled, from the difficulty-0 SpellMisc", function()
		assert.equals("I", SpellFlags(function(fx) fx:misc(5000, { CastingTimeIndex = 2 }) end))
		assert.is_nil(SpellFlags(function(fx) fx:misc(5000, { CastingTimeIndex = 1 }) end), "a cast time")
		assert.is_nil(SpellFlags(function(fx) fx:misc(5000, { CastingTimeIndex = 77 }) end), "no such row")
		assert.is_nil(SpellFlags(function(fx) fx:misc(5000, { CastingTimeIndex = 2, Attributes_1 = 0x4 }) end),
			"channelled: it stops when you move")
		assert.is_nil(SpellFlags(function(fx) fx:misc(5000, { CastingTimeIndex = 2, Attributes_1 = 0x40 }) end),
			"self-channelled")
		assert.equals("I", SpellFlags(function(fx) fx:misc(5000, { CastingTimeIndex = 2, Attributes_1 = 0x8 + 0x400 }) end),
			"other bits of the same word")
		assert.is_nil(SpellFlags(function(fx) fx:misc(5000, { CastingTimeIndex = 2, DifficultyID = 8 }) end),
			"another difficulty's row")
	end)

	it("N and O: only their own attribute bits count", function()
		assert.equals("N", SpellFlags(function(fx) fx:misc(5000, { Attributes_6 = 0x800 + 0x1 }) end), "not in raid instances")
		assert.equals("N", SpellFlags(function(fx) fx:misc(5000, { Attributes_11 = 0x800 + 0x1 }) end), "not in instances")
		assert.equals("N", SpellFlags(function(fx) fx:misc(5000, { Attributes_6 = 0x800, Attributes_11 = 0x800 }) end),
			"both: one letter")
		assert.is_nil(SpellFlags(function(fx) fx:misc(5000, { Attributes_6 = 0x400 }) end))
		assert.is_nil(SpellFlags(function(fx) fx:misc(5000, { Attributes_11 = 0x400 }) end))
		assert.is_nil(SpellFlags(function(fx) fx:misc(5000, { Attributes_1 = 0x800 }) end), "N's bit in the wrong word")
		assert.is_nil(SpellFlags(function(fx) fx:misc(5000, { Attributes_6 = 0x8000 }) end), "O's bit in the wrong word")
		assert.equals("O", SpellFlags(function(fx) fx:misc(5000, { Attributes_0 = 0x8000 + 0x2 }) end))
		assert.is_nil(SpellFlags(function(fx) fx:misc(5000, { Attributes_0 = 0x4000 }) end))
		assert.is_nil(SpellFlags(function(fx) fx:misc(5000, { Attributes_0 = 0x800 }) end), "N's bit in the wrong word")
	end)

	it("Z: a casting requirement with a required area", function()
		assert.equals("Z", SpellFlags(function(fx) fx:row("SpellCastingRequirements", { SpellID = 5000, RequiredAreasID = 12 }) end))
		assert.is_nil(SpellFlags(function(fx) fx:row("SpellCastingRequirements", { SpellID = 5000, RequiredAreasID = 0 }) end))
	end)

	it("H: movement auras count on you, not on someone else", function()
		for _, aura in ipairs({ 5, 7, 12, 26, 33, 191, 241, 297, 298, 407, 455 }) do
			assert.equals("H", SpellFlags(AuraOnYou(aura)), "aura " .. aura)
		end
		assert.is_nil(SpellFlags(AuraOnYou(6)), "an aura not in the list")
		assert.is_nil(SpellFlags(function(fx) fx:effect(5000, { EffectAura = 12, ImplicitTarget_0 = 6 }) end), "stun on a target")
	end)

	it("E: only teleport 252 to your home; a fixed place doesn't count", function()
		assert.equals("E", SpellFlags(function(fx) fx:effect(5000, { Effect = 252, ImplicitTarget_1 = 9 }) end))
		assert.is_nil(SpellFlags(function(fx) fx:effect(5000, { Effect = 252, ImplicitTarget_1 = 17 }) end), "Dalaran")
		assert.is_nil(SpellFlags(function(fx) fx:effect(5000, { Effect = 251, ImplicitTarget_1 = 9 }) end))
	end)

	it("F: slow fall, water walking, a speed boost or a launch, on you", function()
		for _, aura in ipairs({ 105, 104, 31 }) do
			assert.equals("F", SpellFlags(AuraOnYou(aura)), "aura " .. aura)
			assert.is_nil(SpellFlags(function(fx) fx:effect(5000, { EffectAura = aura, ImplicitTarget_0 = 6 }) end),
				"aura " .. aura .. " on someone else")
		end
		assert.equals("F", SpellFlags(function(fx) fx:effect(5000, { Effect = 98, ImplicitTarget_0 = 1 }) end))
		assert.is_nil(SpellFlags(function(fx) fx:effect(5000, { Effect = 98, ImplicitTarget_0 = 6 }) end),
			"launching someone else")
		assert.is_nil(SpellFlags(AuraOnYou(32)), "mounted speed (aura 32) isn't one")
	end)

	it("T and X: a transform or a size change, on you or on someone else", function()
		for _, aura in ipairs({ 56, 61, 239 }) do
			assert.equals("T", SpellFlags(AuraOnYou(aura)), "aura " .. aura)
			assert.equals("X", SpellFlags(function(fx) fx:effect(5000, { EffectAura = aura, ImplicitTarget_0 = 6 }) end),
				"aura " .. aura .. " on someone else")
		end
		assert.equals("TX", SpellFlags(function(fx)
			fx:effect(5000, { EffectAura = 56, ImplicitTarget_0 = 1 })
			fx:effect(5000, { EffectAura = 56, ImplicitTarget_0 = 6 })
		end))
	end)

	it("L and S: auras 233 and 260", function()
		assert.equals("L", SpellFlags(function(fx) fx:effect(5000, { EffectAura = 233 }) end))
		assert.equals("S", SpellFlags(function(fx) fx:effect(5000, { EffectAura = 260 }) end))
	end)

	it("C and V: a summon's control type, V also by vehicle auras", function()
		local function Summon(control)
			return function(fx)
				fx:row("SummonProperties", { ID = 7, Control = control })
				fx:effect(5000, { Effect = 28, EffectMiscValue_1 = 7 })
			end
		end
		assert.equals("C", SpellFlags(Summon(3)))
		assert.equals("V", SpellFlags(Summon(4)))
		assert.equals("V", SpellFlags(Summon(5)))
		assert.is_nil(SpellFlags(Summon(2)))
		assert.is_nil(SpellFlags(Summon(6)))
		assert.is_nil(SpellFlags(function(fx) -- not a summon effect
			fx:row("SummonProperties", { ID = 7, Control = 3 })
			fx:effect(5000, { Effect = 27, EffectMiscValue_1 = 7 })
		end))
		assert.is_nil(SpellFlags(function(fx) fx:effect(5000, { Effect = 28, EffectMiscValue_1 = 8 }) end), "no such properties")
		assert.equals("V", SpellFlags(function(fx) fx:effect(5000, { EffectAura = 236 }) end))
		assert.equals("V", SpellFlags(function(fx) fx:effect(5000, { EffectAura = 296 }) end))
	end)

	it("P: effects 50 and 76, or a wild summon at a spot the player picks", function()
		assert.equals("P", SpellFlags(function(fx) fx:effect(5000, { Effect = 50 }) end))
		assert.equals("P", SpellFlags(function(fx) fx:effect(5000, { Effect = 76 }) end))
		assert.is_nil(SpellFlags(function(fx) fx:effect(5000, { Effect = 51 }) end))
		local function Summon(control, target)
			return function(fx)
				fx:row("SummonProperties", { ID = 7, Control = control })
				fx:effect(5000, { Effect = 28, EffectMiscValue_1 = 7, ImplicitTarget_0 = target })
			end
		end
		assert.equals("P", SpellFlags(Summon(0, 87)))
		assert.equals("P", SpellFlags(Summon(0, 138)))
		assert.is_nil(SpellFlags(Summon(0, 47)), "in front of you")
		assert.is_nil(SpellFlags(Summon(0, 18)), "where you stand")
		assert.is_nil(SpellFlags(Summon(1, 87)), "an ally at the spot")
	end)

	it("writes the letters in a fixed order whatever the order of the rows", function()
		local letters = SpellFlags(function(fx)
			fx:misc(5000, { CastingTimeIndex = 2, Attributes_0 = 0x8000, Attributes_6 = 0x800 })
			fx:row("SpellCastingRequirements", { SpellID = 5000, RequiredAreasID = 3 })
			fx:row("SummonProperties", { ID = 7, Control = 3 })
			fx:row("SummonProperties", { ID = 8, Control = 4 })
			-- reverse of the written order
			fx:effect(5000, { Effect = 50 })
			fx:effect(5000, { Effect = 28, EffectMiscValue_1 = 8 })
			fx:effect(5000, { Effect = 28, EffectMiscValue_1 = 7 })
			fx:effect(5000, { EffectAura = 260 })
			fx:effect(5000, { EffectAura = 233 })
			fx:effect(5000, { EffectAura = 56, ImplicitTarget_0 = 6 })
			fx:effect(5000, { EffectAura = 56, ImplicitTarget_0 = 1 })
			fx:effect(5000, { EffectAura = 105, ImplicitTarget_0 = 1 })
			fx:effect(5000, { Effect = 252, ImplicitTarget_1 = 9 })
			fx:effect(5000, { EffectAura = 12, ImplicitTarget_0 = 1 })
		end)
		assert.equals("INZOHEFTXLSCVP", letters)
	end)

	describe("triggered spells", function()
		-- A chain of spells 5000 -> 5001 -> ... where only the one at `steps` does something (a hearthstone).
		local function Chain(steps)
			return SpellFlags(function(fx)
				for i = 0, steps - 1 do
					fx:effect(5000 + i, { EffectTriggerSpell = 5001 + i })
				end
				fx:effect(5000 + steps, { Effect = 252, ImplicitTarget_1 = 9 })
			end)
		end

		it("are followed four steps deep, not five", function()
			assert.equals("E", Chain(0))
			assert.equals("E", Chain(1))
			assert.equals("E", Chain(4))
			assert.is_nil(Chain(5))
		end)

		it("end at a cycle", function()
			assert.equals("E", SpellFlags(function(fx)
				fx:effect(5000, { EffectTriggerSpell = 5001 })
				fx:effect(5001, { EffectTriggerSpell = 5000 })
				fx:effect(5001, { Effect = 252, ImplicitTarget_1 = 9 })
			end))
			assert.is_nil(SpellFlags(function(fx)
				fx:effect(5000, { EffectTriggerSpell = 5000 })
			end))
		end)

		it("are followed from a spell's shortest chain when a longer one reaches it first", function()
			-- 5010 is one step from 5000 directly and four through 5001-5003; only the short chain
			-- leaves room to follow it to 5011, the hearthstone.
			assert.equals("E", SpellFlags(function(fx)
				fx:effect(5000, { EffectTriggerSpell = 5001 })
				fx:effect(5000, { EffectTriggerSpell = 5010 })
				fx:effect(5001, { EffectTriggerSpell = 5002 })
				fx:effect(5002, { EffectTriggerSpell = 5003 })
				fx:effect(5003, { EffectTriggerSpell = 5010 })
				fx:effect(5010, { EffectTriggerSpell = 5011 })
				fx:effect(5011, { Effect = 252, ImplicitTarget_1 = 9 })
			end))
		end)

		it("add their letters to the spell's own", function()
			assert.equals("EF", SpellFlags(function(fx)
				fx:effect(5000, { EffectTriggerSpell = 5001, EffectAura = 105, ImplicitTarget_0 = 1 })
				fx:effect(5001, { Effect = 252, ImplicitTarget_1 = 9 })
			end))
		end)

		it("don't give the triggering spell's SpellMisc letters to the one it triggers, or the reverse", function()
			assert.is_nil(SpellFlags(function(fx)
				fx:effect(5000, { EffectTriggerSpell = 5001 })
				fx:misc(5001, { CastingTimeIndex = 2 })
			end))
		end)
	end)

	describe("an entry's spell", function()
		it("is a toy's lowest-slot Use: spell, ignoring other trigger types and empty spells", function()
			local fx = NewFixture()
			fx:use(100, 1, 5001, 2) -- later slot
			fx:use(100, 2, 5002, 1) -- lowest slot among Use: effects
			fx:use(100, 3, 5003, 0, 1) -- lower still, but TriggerType 1 (equip)
			fx:use(100, 4, 0, 0) -- lower still, but no spell
			fx:effect(5001, { EffectAura = 260 })
			fx:effect(5002, { EffectAura = 233 })
			fx:effect(5003, { EffectAura = 105, ImplicitTarget_0 = 1 })
			fx.entries = { "\t100," }
			assert.same({ ["100"] = "L" }, (fx:flags()))
		end)

		it("is a spell's own; items and mounts aren't written, as no tab reads them", function()
			local fx = NewFixture()
			fx:use(200, 1, 5001)
			fx:effect(5001, { EffectAura = 260 })
			fx:effect(5003, { EffectAura = 56, ImplicitTarget_0 = 1 })
			fx.entries = { '\t"i200",', '\t"m30",', '\t"s5003",' }
			assert.same({ ['"s5003"'] = "T" }, (fx:flags()))
		end)
	end)

	describe("the list", function()
		it("reads toys and spells before ns.TOY_HIDDEN; keys are bare numbers or quoted", function()
			local fx = NewFixture()
			fx:use(100, 1, 5001)
			fx:use(101, 2, 5001)
			fx:effect(5001, { EffectAura = 260 })
			local ok, printed, text = fx:run(table.concat({
				"-- header", "local _, ns = ...", "ns.TOY_IDS = {",
				"\t100,", '\t"i101",', '\t"m30",', '\t"s5001",', '\t"p5001:12",', '\t102,', "}",
				"ns.TOY_HIDDEN = {", "\t101,", "}", ""}, "\n"))
			assert.is_true(ok, printed)
			assert.is_truthy(text:find('\n\t[100] = "S",\n\t["s5001"] = "S",\n}\n', 1, true), text)
			assert.is_nil(text:find("5001:12", 1, true), "pets are skipped")
			assert.is_nil(text:find("102", 1, true), "an unknown toy has no spell")
		end)

		it("ignores entries after ns.TOY_HIDDEN, and leaves out entries with no letters", function()
			local fx = NewFixture()
			fx:use(100, 1, 5001)
			fx:use(101, 2, 5002)
			fx:use(102, 3, 5001)
			fx:effect(5001, { EffectAura = 260 })
			local ok, printed, text = fx:run("ns.TOY_IDS = {\n\t100,\n\t101,\n}\nns.TOY_HIDDEN = {\n\t102,\n}\n")
			assert.is_true(ok, printed)
			assert.is_truthy(text:find('ns.ENTRY_FLAGS = {\n\t[100] = "S",\n}\n', 1, true), text)
		end)

		it("is written in the list's order, with the build named in the header and the output", function()
			local fx = NewFixture()
			fx:use(300, 1, 5001)
			fx:use(100, 2, 5001)
			fx:effect(5001, { EffectAura = 260 })
			fx.entries = { "\t300,", "\t100," }
			local ok, printed, text = fx:run()
			assert.is_true(ok, printed)
			assert.is_truthy(printed:find("build 1.2.3.4\n", 1, true), printed)
			assert.is_truthy(printed:find("2 entries written", 1, true), printed)
			assert.is_truthy(text:find("Last updated from WoW build 1.2.3.4.", 1, true))
			assert.is_truthy(text:find('ns.ENTRY_FLAGS_BUILD = "1.2.3.4"', 1, true))
			assert.same({ "300", "100" }, select(2, fx:flags()))
		end)

		it("names the legend and the file's two names in its header", function()
			local fx = NewFixture()
			fx:use(100, 1, 5001)
			fx:effect(5001, { EffectAura = 260 })
			fx.entries = { "\t100," }
			local _, _, text = fx:flags()
			local header = text:match("^(.-)\nlocal _, ns")
			assert.is_truthy(header:find("ns.ENTRY_FLAGS        key -> letters", 1, true), header)
			assert.is_truthy(header:find("ns.ENTRY_FLAGS_BUILD  the WoW build", 1, true), header)
			for letter in ("INZOHEFTXLSCVP"):gmatch(".") do
				assert.is_truthy(header:find("--   " .. letter .. "  ", 1, true), letter .. " in the legend")
			end
		end)

		it("is written the same each time", function()
			local fx = NewFixture()
			for i = 1, 20 do
				fx:use(100 + i, i, 5000 + i)
				fx:effect(5000 + i, { EffectAura = 260 })
				fx:effect(5000 + i, { EffectAura = 56, ImplicitTarget_0 = i % 2 })
				fx.entries[#fx.entries + 1] = "\t" .. (100 + i) .. ","
			end
			local _, _, first = fx:flags()
			local _, _, second = fx:flags()
			assert.equals(first, second)
		end)
	end)

	describe("the build", function()
		it("is the one ToyList.lua names when none is given", function()
			local fx = NewFixture()
			fx:use(100, 1, 5001)
			fx:effect(5001, { EffectAura = 260 })
			fx.build = false
			local ok, printed, text = fx:run('local _, ns = ...\nns.TOY_LIST_BUILD = "9.8.7.6"\nns.TOY_IDS = {\n\t100,\n}\n'
				.. 'ns.TOY_HIDDEN = {\n}\n')
			assert.is_true(ok, printed)
			assert.is_truthy(printed:find("build 9.8.7.6\n", 1, true), printed)
			assert.is_truthy(text:find('ns.ENTRY_FLAGS_BUILD = "9.8.7.6"', 1, true), text)
		end)

		it("must be named by the list when none is given", function()
			local fx = NewFixture()
			fx.build = false
			local ok, printed, text = fx:run("ns.TOY_IDS = {\n}\n")
			assert.is_false(ok)
			assert.is_truthy(printed:find("names no build", 1, true), printed)
			assert.is_nil(text)
		end)
	end)

	describe("bad input", function()
		it("fails without writing a file when a table is empty", function()
			for name in pairs(COLUMNS) do
				local fx = NewFixture()
				fx:use(100, 1, 5001)
				fx:effect(5001, { EffectAura = 260 })
				fx.entries = { "\t100," }
				fx.tables[name] = {}
				local ok, printed, text = fx:run()
				assert.is_false(ok, name)
				assert.is_truthy(printed:find("table " .. name .. " is empty", 1, true), printed)
				assert.is_nil(text, name .. " wrote a file")
			end
		end)

		it("fails without writing a file when a table lacks a column", function()
			for name, columns in pairs(COLUMNS) do
				for column in pairs(columns) do
					local fx = NewFixture()
					fx:use(100, 1, 5001)
					fx:effect(5001, { EffectAura = 260 })
					fx:effect(5002, { Effect = 252 }) -- the script reads some columns only for these effects
					fx:effect(5002, { Effect = 28 })
					fx:row("SpellCastingRequirements", { SpellID = 5002, RequiredAreasID = 3 })
					fx.entries = { "\t100," }
					for _, row in ipairs(fx.tables[name]) do
						row[column] = nil
					end
					local ok, printed, text = fx:run()
					assert.is_false(ok, name .. "." .. column)
					assert.is_truthy(printed:find("KeyError", 1, true), printed)
					assert.is_nil(text, name .. "." .. column .. " wrote a file")
				end
			end
		end)
	end)
end)

-- tests/check_flags.py: RULES' TrinityCore names against TrinityCore's headers. The fixture headers
-- are written from RULES itself, so they match until a test changes a line.
describe("check_flags.py", function()
	local function Headers(change)
		local dir = os.tmpname()
		os.remove(dir)
		assert(Run("mkdir " .. dir))
		local ok, text = Run([[python3 -I -c "import sys; sys.path.insert(0, 'tools'); import write_entry_flags as w; ]]
			.. [[[print('    %s = %s,' % (n, hex(v) if k == 'attribute' else v)) for k, n, v, _ in w.RULES]"]])
		assert(ok, text)
		text = text:gsub("\nexit=0\n$", "\n")
		text = change and change(text) or text
		for _, name in ipairs({ "SharedDefines.h", "SpellAuraDefines.h" }) do
			local f = assert(io.open(dir .. "/" .. name, "w"))
			f:write(name == "SharedDefines.h" and text or "// nothing\n")
			f:close()
		end
		return dir
	end

	it("passes when every name has its number, in hex or decimal, with a comment after it", function()
		local dir = Headers(function(text)
			return (text:gsub("(SPELL_AURA_TRANSFORM = 56,)", "%1 // a comment"):gsub("SPELL_AURA_MOD_STUN = 12,", "SPELL_AURA_MOD_STUN = 0xC,"))
		end)
		local ok, out = Run("python3 tests/check_flags.py --source " .. dir)
		assert.is_true(ok, out)
		assert.is_truthy(out:find("rules match TrinityCore's names", 1, true), out)
		Run("rm -rf " .. dir)
	end)

	it("fails naming a constant whose number differs", function()
		local dir = Headers(function(text)
			return (text:gsub("SPELL_AURA_FEATHER_FALL = 105,", "SPELL_AURA_FEATHER_FALL = 106,"))
		end)
		local ok, out = Run("python3 tests/check_flags.py --source " .. dir)
		assert.is_false(ok)
		assert.is_truthy(out:find("SPELL_AURA_FEATHER_FALL (aura): RULES says 105, TrinityCore says 106", 1, true), out)
		assert.is_nil(out:find("SPELL_AURA_TRANSFORM", 1, true), "only the changed one is named")
		Run("rm -rf " .. dir)
	end)

	it("fails naming a constant TrinityCore no longer has, or gives two numbers", function()
		local dir = Headers(function(text)
			return (text:gsub("    TARGET_DEST_HOME = 9,\n", "    TARGET_DEST_HOMES = 9,\n")
				:gsub("    SPELL_AURA_MOD_STUN = 12,\n", "    SPELL_AURA_MOD_STUN = 12,\n    SPELL_AURA_MOD_STUN = 13,\n"))
		end)
		local ok, out = Run("python3 tests/check_flags.py --source " .. dir)
		assert.is_false(ok)
		assert.is_truthy(out:find("TARGET_DEST_HOME (target, 9): TrinityCore has no such name", 1, true), out)
		assert.is_truthy(out:find("SPELL_AURA_MOD_STUN (aura): RULES says 12, TrinityCore says 12, 13", 1, true), out)
		Run("rm -rf " .. dir)
	end)

	it("fails when a header file is missing, telling to run tests/fetch.sh", function()
		local dir = Headers()
		os.remove(dir .. "/SpellAuraDefines.h")
		local ok, out = Run("python3 tests/check_flags.py --source " .. dir)
		assert.is_false(ok)
		assert.is_truthy(out:find("SpellAuraDefines.h is missing: run tests/fetch.sh", 1, true), out)
		Run("rm -rf " .. dir)
	end)

end)

describe("EntryFlags.lua as shipped", function()
	it("is written from the build ToyList.lua names", function()
		local ns = {}
		assert(loadfile("ToyList.lua"))("Clicky", ns)
		assert(loadfile("EntryFlags.lua"))("Clicky", ns)
		assert.is_truthy(ns.TOY_LIST_BUILD)
		assert.equals(ns.TOY_LIST_BUILD, ns.ENTRY_FLAGS_BUILD)
	end)
end)

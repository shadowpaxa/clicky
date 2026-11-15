-- The grid's Filter menus (Grid.lua). Toys',
-- Mounts' and Pets' have the Toy Box's, the Mount Journal's and the Pet Journal's own entries
-- (ToyBox_InitFilterDropdown, Blizzard_ToyBox.lua:90-140; MountJournal_InitFilterButton,
-- Blizzard_MountCollection.lua:184-260; PetJournal_InitFilterDropdown,
-- Blizzard_PetCollection.lua:118-214), with the same labels, order and checks of which sources and
-- types to offer. Which of Clicky's own each tab has is TAB_FLAGS, and In a Macro
-- is on every tab. Clicky's narrowing boxes (Instant Only, Usable in
-- Instances...) sit with the journals' own boxes; Effects and In a Macro are submenus whose ticks add
-- up, under a divider after the journals' own submenus. Every submenu's label shows how many of its
-- boxes are ticked (not when none) and is made again on every menu refresh. The journals' own
-- filters are the player's settings, so Clicky keeps its own, which start as each session starts
-- (no saved settings).
--   ns.DefaultGridFilters(tab)         a tab's filters as they start (any of the five tabs)
--   ns.GridFiltersAreDefault(tab, f)
--   ns.PassesGridFilters(tab, f, key, owned)   whether an entry the player has (owned) or not passes
--   ns.GridFilterFailure(tab, f, key, owned)   the filter that leaves it out ("unusable", "sources"...),
--                                      or nil if it passes; for /clicky debug
--   ns.SortGridGroup(tab, f, keys, names)      sorts keys in place: by name, or as Pets' Sort by says
--   ns.AddGridFilterMenu(tab, f, rootDescription, changed)   the tab's menu; changed() after a choice
--   ns.DropUnlistedMacros(tab, f)      unticks each ticked macro In a Macro no longer lists; true if
--                                      any was
--   ns.SourceLabel(source)             the label of the Sources box an Enum.BattlePetSources value
--                                      is under, or nil
--   ns.EntryFilterLabels(key)          the menus' labels that describe the entry (its source,
--                                      expansion, mount types, pet family), for the search
--   ns.DescribeGridFilters(f)          for /clicky debug: every filter of a tab, the unticked ones
--                                      by filter index
--
-- Sources and the mount types are kept as the ones unticked, so a new source or type in a patch
-- starts ticked. An entry without a source, or whose expansion hasn't loaded, passes those filters.

local _, ns = ...

-- Blizzard_MountCollection.lua:11-17.
local MOUNT_TYPE_STRINGS = {
	[Enum.MountType.Ground] = MOUNT_JOURNAL_FILTER_GROUND,
	[Enum.MountType.Flying] = MOUNT_JOURNAL_FILTER_FLYING,
	[Enum.MountType.Aquatic] = MOUNT_JOURNAL_FILTER_AQUATIC,
	[Enum.MountType.Dragonriding] = MOUNT_JOURNAL_FILTER_DRAGONRIDING,
	[Enum.MountType.RideAlong] = MOUNT_JOURNAL_FILTER_RIDEALONG,
}
-- A mount type's flag for each Enum.MountType but Ground, which is a mount with none
-- (MountConstantsDocumentation.lua).
local MOUNT_TYPE_FLAGS = {
	[Enum.MountType.Flying] = Enum.MountTypeFlag.IsFlyingMount,
	[Enum.MountType.Aquatic] = Enum.MountTypeFlag.IsAquaticMount,
	[Enum.MountType.Dragonriding] = Enum.MountTypeFlag.IsDragonRidingMount,
	[Enum.MountType.RideAlong] = Enum.MountTypeFlag.IsRideAlongMount,
}

-- Clicky's own checkboxes, with the journals' ones, in three groups: each flag reads an entry's
-- letters in ENTRY_FLAGS (EntryFlags.lua, from the game's tables). In menu order, per group:
--   The "when" ones, after Usable Only on Toys: each ticked one narrows the list. Instant Only
--     keeps the entries with its letter; the others hide them.
--   Effects (a submenu): lists the entries with any ticked one's letter (they add up, as Sources do).
--   In a Macro (a submenu): lists the entries in any ticked macro.
local FLAG_FILTERS = {
	{ field = "instantOnly", label = "Instant Only", letter = "I", group = "when", keep = true },
	{ field = "inInstances", label = "Usable in Instances", letter = "N", group = "when" },
	{ field = "anyZone", label = "Usable in Any Zone", letter = "Z", group = "when" },
	{ field = "indoors", label = "Usable Indoors", letter = "O", group = "when" },
	{ field = "canMove", label = "Unrestricted Movement", letter = "H", group = "when" },
	{ field = "hearthstones", label = "Hearthstones", letter = "E", group = "does" },
	{ field = "movement", label = "Movement", letter = "F", group = "does" },
	{ field = "transformations", label = "Transformations", letter = "T", group = "does" },
	{ field = "transformOthers", label = "Transform Others", letter = "X", group = "does" },
	-- Either aura: what only you see changes, in the world (L) or over the screen (S).
	{ field = "alteredReality", label = "Altered Reality", letter = "LS", group = "does" },
	{ field = "remoteControl", label = "Remote Control", letter = "C", group = "does" },
	{ field = "placeables", label = "Placeables", letter = "P", group = "does" },
	{ field = "vehicles", label = "Vehicles", letter = "V", group = "does" },
	{ field = "restrictsMovement", label = "Restricted Movement", letter = "H", group = "does" },
}
local ALL_FLAGS = {}
for _, flag in ipairs(FLAG_FILTERS) do
	ALL_FLAGS[flag.field] = true
end
local TAB_FLAGS = {
	toys = ALL_FLAGS,
	spells = { instantOnly = true },
}
local TAB_KIND = { toys = "toy", mounts = "mount", pets = "pet", spells = "spell", items = "item" }

function ns.DefaultGridFilters(tab)
	local f = { collected = true, uncollected = false }
	if tab == "toys" then
		f.sourcesOff, f.usableOnly, f.expansionsOff = {}, false, {}
	elseif tab == "mounts" then
		f.sourcesOff, f.unusable, f.typesOff = {}, true, {}
	elseif tab == "pets" then
		f.sourcesOff, f.battlePets, f.nonCombatPets, f.familiesOff, f.sortBy = {}, true, true, {}, LE_SORT_BY_NAME
	end
	for field in pairs(TAB_FLAGS[tab] or {}) do
		f[field] = false
	end
	f.macros = {} -- macro id -> true for each ticked under In a Macro
	return f
end

local function Same(a, b)
	for k, v in pairs(a) do
		if type(v) == "table" then
			if not Same(v, b[k]) or not Same(b[k], v) then
				return false
			end
		elseif b[k] ~= v then
			return false
		end
	end
	return true
end

function ns.GridFiltersAreDefault(tab, f)
	local default = ns.DefaultGridFilters(tab)
	return Same(f, default) and Same(default, f)
end

-- Every tab's filters, in this order, each a tab has: the journals' own, then Clicky's.
local DESCRIBED = {
	{ "collected", "collected" }, { "uncollected", "not collected" }, { "usableOnly", "usable only" },
	{ "unusable", "unusable" }, { "battlePets", "battle pets" }, { "nonCombatPets", "non-combat pets" },
	{ "typesOff", "types off" }, { "familiesOff", "families off" }, { "sourcesOff", "sources off" },
	{ "expansionsOff", "expansions off" }, { "sortBy", "sort by" },
}
for _, flag in ipairs(FLAG_FILTERS) do
	DESCRIBED[#DESCRIBED + 1] = { flag.field, flag.label:lower() }
end
DESCRIBED[#DESCRIBED + 1] = { "macros", "in a macro" }

function ns.DescribeGridFilters(f)
	local parts = {}
	for _, field in ipairs(DESCRIBED) do
		local value = f[field[1]]
		if type(value) == "table" then
			local off = {}
			for filterIndex in pairs(value) do off[#off + 1] = filterIndex end
			table.sort(off)
			parts[#parts + 1] = ("%s %s"):format(field[2], #off > 0 and table.concat(off, " ") or "none")
		elseif value ~= nil then
			parts[#parts + 1] = ("%s %s"):format(field[2], tostring(value))
		end
	end
	return table.concat(parts, ", ")
end

-- A filter index is the value plus one: the menus number their checkboxes from 1, and
-- EXPANSION_NAME0 is filter index 1 (Blizzard_ToyBox.lua:136-137). For sources this is inferred
-- (BATTLE_PET_SOURCE_1 for Enum.BattlePetSources.Drop, 0): Blizzard's source doesn't tie the two, so
-- it's checked in play, with the Blizzard windows' counts in /clicky debug. For mounts it was seen
-- with a source unticked (Mounts.lua, ns.MountSource); for toys and pets only with none unticked.
local function Off(set, value)
	return value ~= nil and set[value + 1] == true
end

local function MountTypeOff(f, mountID)
	local flags = ns.MountTypeFlags(mountID)
	if flags == 0 then
		return f.typesOff[Enum.MountType.Ground + 1] == true
	end
	for mountType, flag in pairs(MOUNT_TYPE_FLAGS) do
		if bit.band(flags, flag) ~= 0 and not f.typesOff[mountType + 1] then
			return false
		end
	end
	return true
end

function ns.GridFilterFailure(tab, f, key, owned)
	if owned and not f.collected then
		return "collected"
	elseif not owned and not f.uncollected then
		return "not collected"
	end
	local letters = ns.ENTRY_FLAGS[key] or ""
	local wantsKind, isKind = false, false
	for _, flag in ipairs(FLAG_FILTERS) do
		if f[flag.field] then
			local has = letters:find("[" .. flag.letter .. "]") ~= nil -- any of its letters
			if flag.group == "does" then
				wantsKind, isKind = true, isKind or has
			elseif has ~= (flag.keep == true) then
				return flag.label:lower()
			end
		end
	end
	if wantsKind and not isKind then
		return "effects"
	end
	-- The grid unticks a deleted macro before listing (ns.DropUnlistedMacros); one deleted since is
	-- passed over.
	local wantsMacro = false
	for macroID in pairs(f.macros or {}) do
		local m = ns.GetMacro(macroID)
		if m then
			if ns.MacroEntries(m)[key] then
				wantsMacro = false
				break
			end
			wantsMacro = true
		end
	end
	if wantsMacro then
		return "in a macro"
	end
	local id = ns.EntryID(key)
	if tab == "toys" then
		if f.usableOnly and owned and not ns.IsEntryUsable(key) then
			return "usable only"
		elseif Off(f.sourcesOff, ns.ToySource(id)) then
			return "sources"
		elseif Off(f.expansionsOff, ns.ToyExpansion(id)) then
			return "expansions"
		end
	elseif tab == "mounts" then
		if not f.unusable and owned and not ns.IsEntryUsable(key) then
			return "unusable"
		elseif Off(f.sourcesOff, ns.MountSource(id)) then
			return "sources"
		elseif MountTypeOff(f, id) then
			return "types"
		end
	elseif tab == "pets" then
		local battle = ns.PetCanBattle(id)
		if battle and not f.battlePets then
			return "battle pets"
		elseif not battle and not f.nonCombatPets then
			return "non-combat pets"
		elseif f.familiesOff[ns.PetFamily(id) or 0] then
			return "pet families"
		elseif Off(f.sourcesOff, ns.PetSource(id)) then
			return "sources"
		end
	end
end

function ns.PassesGridFilters(tab, f, key, owned)
	return ns.GridFilterFailure(tab, f, key, owned) == nil
end

-- The Pet Journal's Sort by sets the player's own sort setting (Blizzard_PetCollection.lua:150-153),
-- which Clicky never changes, so Clicky sorts itself: by name, by level or rarity highest first, by
-- family in its order; then by name.
local PET_SORT = {
	[LE_SORT_BY_LEVEL] = function(id) return -ns.PetLevel(id) end,
	[LE_SORT_BY_RARITY] = function(id) return -ns.PetRarity(id) end,
	[LE_SORT_BY_PETTYPE] = function(id) return ns.PetFamily(id) or 0 end,
}

function ns.SortGridGroup(tab, f, keys, names)
	ns.SortEntries(keys, names)
	local By = tab == "pets" and PET_SORT[f.sortBy]
	if By then
		local order, rank = {}, {}
		for i, key in ipairs(keys) do
			order[key], rank[key] = i, By(ns.EntryID(key))
		end
		table.sort(keys, function(a, b)
			if rank[a] ~= rank[b] then
				return rank[a] < rank[b]
			end
			return order[a] < order[b]
		end)
	end
end

------------------------------------------------------------------------------------------
-- The menus.

-- A submenu's button whose label (Label()) is worked out again each time the menu redraws. Blizzard's
-- menu redraws the menus above after a checkbox click in a submenu (ReinitializeHierarchy,
-- Blizzard_Menu/Menu.lua), but a button draws the text it was made with
-- (MenuTemplates.CreateButton, MenuTemplates.lua:294-298), so this sets it again.
-- A submenu's label with how many boxes are ticked in it ("Sources (12)", "Effects (1)"), unless none.
local function Counted(text, count)
	return count > 0 and ("%s (%d)"):format(text, count) or text
end

local function CountedButton(rootDescription, Label)
	local button = rootDescription:CreateButton(Label())
	button:AddInitializer(function(frame)
		frame.fontString:SetTextToFit(Label())
	end)
	return button
end

-- A submenu of checkboxes with Check All and Uncheck All, for a set of unticked filter indexes, its
-- label counting the ticked ones.
local function Submenu(rootDescription, text, off, count, valid, label, changed)
	local shown = {}
	for filterIndex = 1, count do
		if not valid or valid(filterIndex) then
			shown[#shown + 1] = filterIndex
		end
	end
	local function Label()
		local ticked = 0
		for _, filterIndex in ipairs(shown) do
			ticked = ticked + (off[filterIndex] and 0 or 1)
		end
		return Counted(text, ticked)
	end
	local submenu = CountedButton(rootDescription, Label)
	submenu:CreateButton(CHECK_ALL, function()
		wipe(off)
		ns.Trace("[grid] filter %s: all ticked", text)
		changed()
	end)
	submenu:CreateButton(UNCHECK_ALL, function()
		for filterIndex = 1, count do
			off[filterIndex] = true
		end
		ns.Trace("[grid] filter %s: all unticked", text)
		changed()
	end)
	for _, filterIndex in ipairs(shown) do
		submenu:CreateCheckbox(label(filterIndex), function()
			return not off[filterIndex]
		end, function()
			off[filterIndex] = not off[filterIndex] or nil
			ns.Trace("[grid] filter %s %d %s", text, filterIndex, off[filterIndex] and "unticked" or "ticked")
			changed()
		end)
	end
end

local function Checkbox(rootDescription, text, f, name, changed)
	rootDescription:CreateCheckbox(text, function()
		return f[name]
	end, function()
		f[name] = not f[name]
		ns.Trace("[grid] filter %s %s", name, tostring(f[name]))
		changed()
	end)
end

local function SourceLabel(filterIndex)
	return _G["BATTLE_PET_SOURCE_" .. filterIndex]
end

function ns.SourceLabel(source)
	return source and SourceLabel(source + 1)
end

function ns.EntryFilterLabels(key)
	local kind, id, labels = ns.EntryKind(key), ns.EntryID(key), {}
	local function Add(text)
		if text then
			labels[#labels + 1] = text
		end
	end
	local function Source(source)
		Add(ns.SourceLabel(source))
	end
	if kind == "toy" then
		Source(ns.ToySource(id))
		local expansion = ns.ToyExpansion(id)
		Add(expansion and _G["EXPANSION_NAME" .. expansion])
	elseif kind == "mount" then
		Source(ns.MountSource(id))
		local flags = ns.MountTypeFlags(id)
		if flags == 0 then
			Add(MOUNT_TYPE_STRINGS[Enum.MountType.Ground])
		end
		for mountType, flag in pairs(MOUNT_TYPE_FLAGS) do
			if bit.band(flags, flag) ~= 0 then
				Add(MOUNT_TYPE_STRINGS[mountType])
			end
		end
	elseif kind == "pet" then
		Source(ns.PetSource(id))
		local family = ns.PetFamily(id)
		Add(family and _G["BATTLE_PET_NAME_" .. family])
	end
	return labels
end

-- The macros that hold an entry of the tab's kind, by name (ns.GetMacros' order); not the built-in
-- ones, which hold the stars the grid already lists first.
local function MacrosFor(tab)
	local list = {}
	for _, m in ipairs(ns.GetMacros()) do
		if not m.builtin then
			for key in pairs(ns.MacroEntries(m)) do
				if ns.EntryKind(key) == TAB_KIND[tab] then
					list[#list + 1] = m
					break
				end
			end
		end
	end
	return list
end

-- A ticked macro that's deleted, or no longer holds anything of the tab's kind, has left In a Macro,
-- where it could be unticked: kept, it would hide the whole tab with no box showing why.
function ns.DropUnlistedMacros(tab, f)
	if not f.macros or next(f.macros) == nil then
		return false
	end
	local listed, dropped = {}, false
	for _, m in ipairs(MacrosFor(tab)) do
		listed[m.id] = true
	end
	for macroID in pairs(f.macros) do
		if not listed[macroID] then
			f.macros[macroID] = nil
			dropped = true
			ns.Trace("[grid] filter macro %s unticked: no longer under In a Macro on %s", macroID, tab)
		end
	end
	return dropped
end

-- Effects and In a Macro: submenus, after the tab's other submenus, under a divider when the
-- journals' own submenus are above them (divided).
local function AddPopouts(tab, f, rootDescription, changed, divided)
	local flags, effectFlags = TAB_FLAGS[tab] or {}, {}
	for _, flag in ipairs(FLAG_FILTERS) do
		if flag.group == "does" and flags[flag.field] then
			effectFlags[#effectFlags + 1] = flag
		end
	end
	local list = MacrosFor(tab)
	if divided then
		rootDescription:CreateDivider()
	end
	if #effectFlags > 0 then
		local function Label()
			local count = 0
			for _, flag in ipairs(effectFlags) do
				count = count + (f[flag.field] and 1 or 0)
			end
			return Counted("Effects", count)
		end
		local effects = CountedButton(rootDescription, Label)
		for _, flag in ipairs(effectFlags) do
			Checkbox(effects, flag.label, f, flag.field, changed)
		end
	end
	local function Label()
		local count = 0
		for _, m in ipairs(list) do
			count = count + (f.macros[m.id] and 1 or 0)
		end
		return Counted("In a Macro", count)
	end
	local submenu = CountedButton(rootDescription, Label)
	-- With no macro of the tab's kind, a disabled "None" rather than no submenu: the Filter button
	-- shows on every tab, and Items' menu would otherwise be empty. A disabled entry can't be
	-- chosen (MenuElementDescriptionProxyMixin:CanSelect, Blizzard_Menu/Menu.lua:706-708).
	if #list == 0 then
		submenu:CreateButton("None"):SetEnabled(false)
	end
	for _, m in ipairs(list) do
		submenu:CreateCheckbox(m.name, function()
			return f.macros[m.id] == true
		end, function()
			f.macros[m.id] = not f.macros[m.id] or nil
			ns.Trace("[grid] filter macro %s %s", m.id, f.macros[m.id] and "ticked" or "unticked")
			changed()
		end)
	end
end

-- The narrowing checkboxes: after Usable Only on Toys, first on Spells.
local function AddFlagCheckboxes(tab, f, rootDescription, changed)
	local flags = TAB_FLAGS[tab] or {}
	for _, flag in ipairs(FLAG_FILTERS) do
		if flag.group == "when" and flags[flag.field] then
			Checkbox(rootDescription, flag.label, f, flag.field, changed)
		end
	end
end

function ns.AddGridFilterMenu(tab, f, rootDescription, changed)
	if tab == "items" then
		AddPopouts(tab, f, rootDescription, changed, false)
		return
	elseif tab == "spells" then -- it lists only what the player has
		AddFlagCheckboxes(tab, f, rootDescription, changed)
		AddPopouts(tab, f, rootDescription, changed, false)
		return
	end
	Checkbox(rootDescription, COLLECTED, f, "collected", changed)
	Checkbox(rootDescription, NOT_COLLECTED, f, "uncollected", changed)
	local numSources = C_PetJournal.GetNumPetSources()
	if tab == "toys" then
		Checkbox(rootDescription, PET_JOURNAL_FILTER_USABLE_ONLY, f, "usableOnly", changed)
		AddFlagCheckboxes(tab, f, rootDescription, changed)
		Submenu(rootDescription, SOURCES, f.sourcesOff, numSources, C_ToyBoxInfo.IsToySourceValid, SourceLabel, changed)
		-- EXPANSION_NAME is numbered from 0 (Blizzard_ToyBox.lua:136-137).
		Submenu(rootDescription, EXPANSION_FILTER_TEXT, f.expansionsOff, GetNumExpansions(), nil, function(filterIndex)
			return _G["EXPANSION_NAME" .. (filterIndex - 1)]
		end, changed)
		AddPopouts(tab, f, rootDescription, changed, true)
	elseif tab == "mounts" then
		Checkbox(rootDescription, MOUNT_JOURNAL_FILTER_UNUSABLE, f, "unusable", changed)
		rootDescription:CreateSpacer()
		rootDescription:CreateTitle(MOUNT_JOURNAL_FILTER_TYPE)
		for filterIndex = 1, Enum.MountTypeMeta.NumValues do
			if C_MountJournal.IsValidTypeFilter(filterIndex) then
				rootDescription:CreateCheckbox(MOUNT_TYPE_STRINGS[filterIndex - 1], function()
					return not f.typesOff[filterIndex]
				end, function()
					f.typesOff[filterIndex] = not f.typesOff[filterIndex] or nil
					ns.Trace("[grid] filter type %d %s", filterIndex, f.typesOff[filterIndex] and "unticked" or "ticked")
					changed()
				end)
			end
		end
		Submenu(rootDescription, SOURCES, f.sourcesOff, numSources, C_MountJournal.IsValidSourceFilter, SourceLabel, changed)
		AddPopouts(tab, f, rootDescription, changed, true)
	else
		rootDescription:CreateDivider()
		rootDescription:CreateTitle(PET_FILTER_TYPES)
		Checkbox(rootDescription, PET_FILTER_BATTLE_PETS, f, "battlePets", changed)
		Checkbox(rootDescription, PET_FILTER_NON_COMBAT_PETS, f, "nonCombatPets", changed)
		Submenu(rootDescription, PET_FAMILIES, f.familiesOff, C_PetJournal.GetNumPetTypes(), nil, function(filterIndex)
			return _G["BATTLE_PET_NAME_" .. filterIndex]
		end, changed)
		Submenu(rootDescription, SOURCES, f.sourcesOff, numSources, nil, SourceLabel, changed)
		local sortBy = rootDescription:CreateButton(RAID_FRAME_SORT_LABEL)
		for _, choice in ipairs({ { NAME, LE_SORT_BY_NAME }, { LEVEL, LE_SORT_BY_LEVEL },
			{ RARITY, LE_SORT_BY_RARITY }, { TYPE, LE_SORT_BY_PETTYPE } }) do
			sortBy:CreateRadio(choice[1], function()
				return f.sortBy == choice[2]
			end, function()
				f.sortBy = choice[2]
				ns.Trace("[grid] pets sorted by %s", tostring(choice[2]))
				changed()
			end)
		end
		AddPopouts(tab, f, rootDescription, changed, true)
	end
end

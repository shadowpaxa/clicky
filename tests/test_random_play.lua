-- Fixed-seed random sequences of what a player does (see CLAUDE.md, Tests). Each step is checked
-- against Clicky's own results: macro bodies, button attributes, the grid's buttons, errors.

local wow = require("wow")

local function Toys()
	local toys = {}
	for i = 1, 30 do
		toys[i] = { id = 100 + i, name = ("Toy %02d"):format(i), icon = 1000 + i, favorite = i % 7 == 0,
			fanfare = i % 10 == 3 }
	end
	return toys
end

-- Spells and items the player has some of: known or not, with a cooldown or not, in the bags,
-- worn or not there, some of them items that can be worn; some spells in a flyout, one passive.
local function Spells()
	local spells = {}
	for i = 1, 6 do
		spells[i] = { id = i, name = ("Spell %d"):format(i), icon = 5000 + i, known = i % 3 ~= 0,
			flyout = i % 2 == 0 and 7 or nil, passive = i == 5 }
	end
	return spells
end

local function Items()
	local items = {}
	for i = 1, 6 do
		items[i] = { id = i, name = ("Item %d"):format(i), icon = 6000 + i, count = i % 4, equippable = i % 3 == 0 }
	end
	return items
end

-- Mounts: collected or not, one hidden on this character, one the Mount Journal's filters hide, two
-- still in their gift wrap.
local function Mounts()
	local mounts = {}
	for i = 1, 5 do
		mounts[i] = { id = i, name = ("Mount %d"):format(i), spell = 900 + i, icon = 7000 + i, collected = i ~= 4,
			hidden = i == 5, shown = i ~= 3, favorite = i == 2, fanfare = i <= 2 }
	end
	return mounts
end

-- Pets: two of species 1 in one look and one in another, species 2 in one look, one that can't be
-- summoned; the first of the cats and the dog are still in their gift wrap.
local function Pets()
	return {
		{ guid = "BattlePet-0-000000000001", species = 1, display = 11, name = "Cat", fanfare = true },
		{ guid = "BattlePet-0-000000000002", species = 1, display = 11, name = "Cat" },
		{ guid = "BattlePet-0-000000000003", species = 1, display = 12, name = "Cat", favorite = true },
		{ guid = "BattlePet-0-000000000004", species = 2, display = 21, name = "Dog", fanfare = true },
		{ guid = "BattlePet-0-000000000005", species = 3, display = 31, name = "Frog", summonable = false },
	}
end

-- Clicky's list: the toys, then the spells and items, the mounts and the pets' looks; a macro can
-- hold any of them.
local function EntryList()
	local list = {}
	for i = 1, 30 do list[#list + 1] = 100 + i end
	for i = 1, 6 do list[#list + 1] = "s" .. i end
	for i = 1, 6 do list[#list + 1] = "i" .. i end
	for i = 1, 5 do list[#list + 1] = "m" .. i end
	for _, look in ipairs({ "1:11", "1:12", "2:21", "3:31", "4:41" }) do list[#list + 1] = "p" .. look end
	return list
end

local function Run(seed, steps)
	math.randomseed(seed)
	local list = EntryList()
	local world = wow.New({ toys = Toys(), spells = Spells(), items = Items(), mounts = Mounts(), pets = Pets(),
		toyList = list })
	local ns = world.ns
	-- The spells' flags: the odd ids are instant, the rest nothing; the shipped
	-- file's entries for these made-up ids don't matter. Instant Only keeps the instant ones.
	ns.ENTRY_FLAGS = {}
	local function Instant(key) return tonumber(key:sub(2)) % 2 == 1 end
	for _, key in ipairs(list) do
		if type(key) == "string" and key:match("^s") and Instant(key) then ns.ENTRY_FLAGS[key] = "I" end
	end
	-- The pets of a look ("species:display"), in the order the player got them.
	local function PetsOf(look)
		local out = {}
		for _, pet in ipairs(world.pets) do
			if pet.species .. ":" .. pet.display == look then out[#out + 1] = pet end
		end
		return out
	end
	-- The pet a look's entry summons: one that isn't out and can be summoned, a starred one first;
	-- else the look's pet that's out (using it puts it away), else the first.
	local function PetFor(look)
		local found
		for _, pet in ipairs(PetsOf(look)) do
			if pet.guid ~= world.summonedPet and pet.summonable then
				if pet.favorite then return pet, true end
				found = found or pet
			end
		end
		if found then return found, true end
		for _, pet in ipairs(PetsOf(look)) do
			if pet.guid == world.summonedPet then return pet, false end
		end
		return PetsOf(look)[1], false
	end
	-- Whether the player has the entry, from the game's own state.
	local function Has(key)
		if type(key) == "number" then return world.toys[key].owned end
		local id = tonumber(key:sub(2))
		if key:sub(1, 1) == "s" then return world.spells[id].known end
		if key:sub(1, 1) == "m" then return world.mounts[id].collected end
		if key:sub(1, 1) == "p" then return PetsOf(key:sub(2))[1] ~= nil end
		return world.items[id].count > 0 or world.items[id].equipped
	end
	-- The key of what the game used: world.used holds a mount's spell and a pet's GUID.
	local function UsedKey(used)
		if type(used) == "string" and used:find("^BattlePet") then
			local pet = world:Pet(used)
			return "p" .. pet.species .. ":" .. pet.display
		elseif type(used) == "string" and used:sub(1, 1) == "s" and tonumber(used:sub(2)) > 900 then
			return "m" .. (tonumber(used:sub(2)) - 900)
		end
		return used
	end
	-- Whether the game has the entry in its gift wrap: a pet's look while any of its pets is.
	local function Wrapped(key)
		if type(key) == "number" then return world.toys[key].fanfare end
		local id = tonumber(key:sub(2))
		if key:sub(1, 1) == "m" then return world.mounts[id].fanfare end
		if key:sub(1, 1) == "p" then
			for _, pet in ipairs(PetsOf(key:sub(2))) do
				if pet.fanfare then return true end
			end
		end
		return false
	end
	local function Worn(key)
		return type(key) == "string" and key:sub(1, 1) == "i" and world.items[tonumber(key:sub(2))].equippable
	end
	local function ByText(a, b) return tostring(a) < tostring(b) end
	world:LoadCollections()
	world:OpenToyBox()
	local log = {}
	local function L(s) log[#log + 1] = s end
	-- What each macro should hold, from what the player did, independent of Clicky: code -> { key =
	-- true }. Kept for macros made through Clicky; dropped when the player breaks or deletes the macro
	-- in /macro (what it holds is then unknown, or nothing). Copies aren't followed.
	local model = {}
	local CODE = "Clicky(" .. ("[BCDFGHJKLMNPQRSTVWXZ]"):rep(4) .. ")%f[%W]"
	local function CodeOf(body) return body:match(CODE) end
	local function Pick(t) return t[math.random(#t)] end
	local function RandomKey() return Pick(list) end
	local function Clicky()
		local out = {}
		for _, m in ipairs(ns.GetMacros()) do if not m.builtin then out[#out + 1] = m end end
		return out
	end
	local names = { "Alpha", "Beta", "Gamma", "Delta", "Eps", "Zeta", "Eta", "Theta" }
	local function Check(where)
		-- no Lua errors
		assert(#world.luaErrors == 0, where .. ": lua error " .. tostring(world.luaErrors[1]))
		if world.combat then return end
		-- every macro with a data line is a Clicky macro with the right toys, distinct ids
		local seen = {}
		for _, m in ipairs(world.macros) do
			local id = m.body:match("Clicky(" .. ("[BCDFGHJKLMNPQRSTVWXZ]"):rep(4) .. ")%f[%W]")
			local data = m.body:match("\n#clicky (%S+)")
			-- A macro with items and a built-in macro's code has a code of its own by now (Macros.lua).
			if id and data then
				assert(not ns.IsBuiltinID(id), where .. ": " .. m.name .. " still has " .. id)
				assert(not seen[id], where .. ": two macros share " .. id .. "\n" .. table.concat(log, "\n"))
				seen[id] = m
				local rt = ns.GetMacro(id)
				assert(rt, where .. ": no runtime macro for " .. id .. " " .. m.name .. "\n" .. table.concat(log, "\n"))
				assert(rt.name == m.name, where .. ": name " .. rt.name .. " vs " .. m.name)
				local d = ns.DecodePlaces(data)
				if not d then
					assert(rt.state ~= "ready" and not rt.entries, where .. ": damaged macro reads as toys\n" .. table.concat(log, "\n"))
				else
				local want = {}
				for _, p in ipairs(d.positions) do want[world.toyList[p + 1]] = true end
				for itemID in pairs(want) do
					assert(rt.entries and rt.entries[itemID], where .. ": " .. m.name .. " lost toy " .. itemID .. "\n" .. table.concat(log, "\n"))
				end
				for itemID in pairs(rt.entries or {}) do
					assert(want[itemID], where .. ": " .. m.name .. " gained toy " .. itemID)
				end
				end
				-- the button exists and is set up
				assert(rt.button, where .. ": no button for " .. id .. "\n" .. table.concat(log, "\n"))
				assert(rt.button:GetAttribute("useOnKeyDown") == false, where .. ": button not set up for " .. id)
				local drawer = ns.GetDrawer(id)
				assert(drawer, where .. ": no drawer for " .. id)
			end
		end
		-- every runtime macro has a record
		for _, rt in ipairs(Clicky()) do
			assert(seen[rt.id], where .. ": runtime macro " .. rt.name .. " " .. rt.id .. " without a macro\n" .. table.concat(log, "\n"))
		end
		-- every macro the player made holds what the player put in it: nothing lost, nothing added
		for code, want in pairs(model) do
			local rt = seen[code] and ns.GetMacro(code)
			assert(rt and rt.entries, where .. ": " .. code .. ", made and not deleted, is gone or unreadable\n" .. table.concat(log, "\n"))
			for key in pairs(want) do
				assert(rt.entries[key], where .. ": " .. rt.name .. " lost " .. tostring(key) .. "\n" .. table.concat(log, "\n"))
			end
			for key in pairs(rt.entries) do
				assert(want[key], where .. ": " .. rt.name .. " holds " .. tostring(key) .. ", never put in\n" .. table.concat(log, "\n"))
			end
		end
	end
	local grid = world.env.ClickyGrid
	-- What a plain click on an entry's button sets: its type, and the attribute that type reads.
	local function ActionOf(key)
		if type(key) == "number" then return "toy", "toy", key end
		local id = tonumber(key:sub(2))
		if key:sub(1, 1) == "s" then return "spell", "spell", id end
		if key:sub(1, 1) == "m" then return "spell", "spell", world.mounts[id].name end
		if key:sub(1, 1) == "p" then
			local pet = PetFor(key:sub(2))
			return "macro", "macrotext", pet and ("/summonpet " .. pet.guid)
		end
		return "item", "item", "item:" .. id
	end
	-- The mounts, pets, spells and items the grid should list, from the game's state: the spells in the
	-- spellbook (not passive, known), the items in the bags or worn, as the search allows, and on
	-- Spells with Instant Only (the only one of Clicky's boxes the random steps reach) the instant ones.
	local function Expected(text)
		local want = { spells = {}, items = {}, mounts = {}, pets = {} }
		text = world.env.strtrim(text):lower()
		local function Add(set, key, name)
			if text == "" or name:lower():find(text, 1, true) then set[key] = true end
		end
		local filters = ns.GetGridFilters()
		local function Passes(tab, key)
			return not filters[tab].instantOnly or Instant(key)
		end
		for id, spell in pairs(world.spells) do
			if spell.known and not spell.passive and Passes("spells", "s" .. id) then
				Add(want.spells, "s" .. id, spell.name)
			end
		end
		for id, item in pairs(world.items) do
			if item.count > 0 or item.worn then Add(want.items, "i" .. id, item.name) end
		end
		-- Mounts and pets as each tab's own filters let them through: collected or not, and with Usable
		-- Only, a collected one that can't be used now isn't listed.
		-- The mounts here are all ground mounts (no mount type flags), the pets' species all battle pets
		-- of family 1, none with a source.
		local function Collected(f, owned)
			return owned and f.collected or not owned and f.uncollected
		end
		local mf = filters.mounts
		for id, mount in pairs(world.mounts) do
			if not mount.hidden and Collected(mf, mount.collected) and (mf.unusable or not mount.collected or mount.usable)
				and not mf.typesOff[1] then
				Add(want.mounts, "m" .. id, mount.name)
			end
		end
		local pf = filters.pets
		-- Only the looks Clicky's list has: a look a patch added waits for a Clicky update.
		local listed = {}
		for _, key in ipairs(list) do listed[key] = true end
		for _, pet in ipairs(world.pets) do
			local key = "p" .. pet.species .. ":" .. pet.display
			if listed[key] and pf.collected and pf.battlePets and not pf.familiesOff[1] then
				Add(want.pets, key, world.account.species[pet.species].name)
			end
		end
		return want
	end
	local TABS = { toys = 1, mounts = 2, pets = 3, spells = 4, items = 5 }
	local function GridChecks(where)
		local selecting = grid.selectButton:GetChecked()
		assert(selecting == grid.selectAllButton:IsShown(), where .. ": Select All shows only in select mode")
		for i, b in ipairs(grid.buttons) do
			if b:IsShown() then
				assert(b.entry, where .. ": shown button without an entry")
				local t1 = b:GetAttribute("type1")
				-- A glow shows only in select mode.
				if not world.combat and not next(world.mouse) then
					assert(not b.selected:IsShown() or selecting, where .. ": " .. tostring(b.entry) .. " glows")
					assert(not (selecting and b.active:IsShown()), where .. ": a mark while selecting")
				end
				if t1 then
					local action, attribute, value = ActionOf(b.entry)
					-- In combat or with a mouse button held the grid keeps each button's action (Grid.lua,
					-- COMPANION_UPDATE): a pet's can still name a pet that has come out since.
					local kept = (world.combat or next(world.mouse)) and action == "macro"
					assert(t1 == action and (b:GetAttribute(attribute) == value
						or kept and tostring(b:GetAttribute(attribute)):find("^/summonpet ") ~= nil),
						where .. ": button shows " .. tostring(b.entry) .. " uses " .. t1 .. " " .. tostring(b:GetAttribute(attribute)))
				end
				-- A wrapped mount or pet shows the gift. In combat, or with a mouse button held, the
				-- buttons keep what they showed, so it may be either.
				local own, gift = ns.EntryIcon(b.entry), world.env.COLLECTIONS_FANFARE_ICON
				if world.combat or next(world.mouse) then
					assert(b.icon.texture == own or type(b.entry) ~= "number" and b.icon.texture == gift, where .. ": icon mismatch on button " .. i)
				else
					local want = type(b.entry) ~= "number" and Wrapped(b.entry) and gift or own
					assert(b.icon.texture == want, where .. ": icon mismatch on button " .. i)
					assert(b.new:IsShown() == Wrapped(b.entry), where .. ": NEW on button " .. i .. " for " .. tostring(b.entry))
				end
			else
				assert(b:GetAttribute("type1") == nil and b:GetAttribute("toy") == nil and b:GetAttribute("spell") == nil
					and b:GetAttribute("item") == nil and b:GetAttribute("macrotext") == nil, where .. ": hidden button with action")
			end
		end
		if not world.combat and not next(world.mouse) then
			-- after a redraw the buttons show GridView of the rows of GridSections
			local sections = ns.GridSections(ns.GetGridFilters(), grid.search:GetText())
			local want = Expected(grid.search:GetText())
			for _, section in ipairs({ sections[2], sections[3], sections[4], sections[5] }) do
				local got = {}
				for _, key in ipairs(section.keys) do got[key] = true end
				local expected = want[section.name]
				for key in pairs(got) do assert(expected[key], where .. ": the grid lists " .. key .. " under " .. section.name) end
				for key in pairs(expected) do assert(got[key], where .. ": the grid lacks " .. key .. " under " .. section.name) end
			end
			local shownName, first = ns.GetGridPlace()
			local shownTab = TABS[shownName]
			for i, section in ipairs(sections) do
				local title = ({ "Toys", "Mounts", "Pets", "Spells", "Items" })[i]
				assert(grid.Tabs[i].text == ("%s (%d)"):format(title, #section.keys),
					where .. ": tab " .. tostring(grid.Tabs[i].text) .. " for " .. #section.keys .. " " .. section.name)
			end
			assert(grid.filterButton:IsShown(), where .. ": the filter button is on every tab")
			-- List view is two columns 291 apart, icon view twelve 48 apart.
			local inList = ns.GetGridState():find("made, list view", 1, true) ~= nil
			local columns = inList and 2 or 12
			local rows = ns.GridRows(sections[shownTab], columns)
			local view = ns.GridView(rows, first, inList and ns.GridLayouts().list or ns.GridLayouts().icons)
			local wantKeys = {}
			for _, e in ipairs(view) do for _, key in ipairs(e.row.keys) do wantKeys[#wantKeys + 1] = key end end
			local got = {}
			for _, b in ipairs(grid.buttons) do if b:IsShown() then got[#got + 1] = b.entry end end
			assert(#wantKeys == #got, where .. ": grid shows " .. #got .. " entries, wants " .. #wantKeys .. " " .. ns.GetGridState())
			for i = 1, #wantKeys do assert(wantKeys[i] == got[i], where .. ": grid entry " .. i .. " is " .. tostring(got[i]) .. " wants " .. tostring(wantKeys[i])) end
			for i = 1, #got do
				local _, _, _, x = grid.buttons[i]:GetPoint()
				assert(x == ((i - 1) % columns) * (inList and 291 or 48), where .. ": button " .. i .. " at " .. tostring(x) .. " in " .. (inList and "list" or "icon") .. " view")
				assert(grid.buttons[i].name:IsShown() == inList, where .. ": names show only in list view")
			end
			assert(grid.listToggle.icon.texture == (inList and "Interface\\Icons\\inv_misc_notepicture1c" or "Interface\\Icons\\inv_misc_scrollunrolled01"), where .. ": the toggle's picture shows what a click does")
			-- each shown button's click
			for _, b in ipairs(grid.buttons) do
				if b:IsShown() then
					local owned = Has(b.entry)
					local wrapped = Wrapped(b.entry)
					local expectType = owned and not wrapped and not selecting and ActionOf(b.entry) or nil
					assert(b:GetAttribute("type1") == expectType, where .. ": button " .. tostring(b.entry) .. " type1 " .. tostring(b:GetAttribute("type1")) .. " owned " .. tostring(owned) .. " wrapped " .. tostring(wrapped))
				end
			end
		end
	end
	-- Macros of the sizes players make, from a few items to dozens, made through Clicky as a player
	-- would: one step adds or removes a single item, so the steps alone grew macros to three at most.
	for _, size in ipairs({ 3, 12, 40 }) do
		local keys, taken = {}, {}
		while #keys < size do
			local key = RandomKey()
			if not taken[key] then taken[key], keys[#keys + 1] = true, key end
		end
		local m = assert(ns.MakeMacro("Start" .. size, keys[1]))
		model[m.id] = { [keys[1]] = true }
		for i = 2, size do
			assert(ns.SetEntry(m, keys[i], true))
			model[m.id][keys[i]] = true
		end
		L("start " .. m.name .. " with " .. size .. " entries")
	end
	Check("start")
	local ops = {
		function()
			if world.combat or #world.macros == 0 then return end
			local i = math.random(#world.macros)
			local m = world.macros[i]
			local kind = math.random(4)
			if kind == 1 then
				L("add lines to " .. m.name)
				world:EditMacroInUI(i, nil, m.body .. "\n/say " .. ("x"):rep(math.random(100)))
			elseif kind == 2 then
				L("corrupt " .. m.name)
				model[CodeOf(m.body) or ""] = nil
				local at = m.body:find("#clicky ", 1, true)
				if at then
					local b = m.body
					local c = at + 8 + math.random(3)
					world:EditMacroInUI(i, nil, b:sub(1, c - 1) .. (b:sub(c, c) == "A" and "B" or "A") .. b:sub(c + 1))
				end
			elseif kind == 3 then
				L("remove data line of " .. m.name)
				model[CodeOf(m.body) or ""] = nil
				world:EditMacroInUI(i, nil, (m.body:gsub("\n#clicky [^\n]*", "")))
			else
				L("pickup " .. m.name)
				local mm = ns.GetMacro(m.body:match("Clicky(" .. ("[BCDFGHJKLMNPQRSTVWXZ]"):rep(4) .. ")%f[%W]") or "")
				if mm then ns.PickupMacro(mm) end
			end
		end,
		function()
			local builtin = ns.GetMacro(Pick(ns.BUILTINS).id)
			L("built-in op " .. builtin.name)
			local k = math.random(3)
			if k == 1 then ns.PickupMacro(builtin)
			elseif k == 2 then ns.RenameMacro(builtin, Pick(names))
			else ns.DeleteMacro(builtin) end
			world:TakeErrors()
		end,
		function()
			local ents = world:GridFilterMenu()
			-- Items' top level has only the In a Macro submenu, no checkbox.
			if #ents == 0 then return end
			local e = Pick(ents)
			L("filter " .. e.text)
			e.toggle()
		end,
		function()
			local texts = { "", "Toy 1", "toy 2", "3", "zzz", "Toy 07", " Toy 1 " }
			local t = Pick(texts)
			L("search '" .. t .. "'")
			grid.search:SetText(t)
		end,
		function()
			local i = math.random(5)
			L("tab " .. i)
			if grid:IsVisible() then grid.Tabs[i].scripts.OnClick(grid.Tabs[i], "LeftButton", false) end
		end,
		function()
			local d = Pick({ -1, 1 })
			L("wheel " .. d)
			if grid:IsVisible() then world:MouseWheel(grid, d) end
		end,
		function()
			local shown = {}
			if not grid:IsVisible() then return end
			for _, b in ipairs(grid.buttons) do if b:IsShown() then shown[#shown + 1] = b end end
			if #shown == 0 then return end
			local b = Pick(shown)
			local before = #world.used
			local wornBefore = #world.equipped
			L("grid click " .. tostring(b.entry) .. (world.combat and " (combat)" or ""))
			world:MouseClick(b)
			local used = world.used[before + 1]
			if used then assert(UsedKey(used) == b.entry, "grid click used " .. tostring(used) .. " shows " .. tostring(b.entry)) end
			-- An item that can be worn and isn't is worn instead of used.
			if #world.equipped > wornBefore then assert(world.equipped[#world.equipped] == tonumber(tostring(b.entry):sub(2))) end
			world:TakeErrors()
		end,
		function()
			local shown = {}
			if not grid:IsVisible() then return end
			for _, b in ipairs(grid.buttons) do if b:IsShown() then shown[#shown + 1] = b end end
			if #shown == 0 then return end
			local b = Pick(shown)
			L("grid right click " .. tostring(b.entry))
			world:MouseClick(b, "RightButton")
		end,
		function()
			-- A gift: a wrapped entry in view is opened by a click, which doesn't use it, in combat too;
			-- with none in view, something owned arrives wrapped (out of combat and with no mouse button
			-- held, so the grid redraws at once).
			local wrapped = {}
			-- (In select mode a click selects a wrapped entry instead of opening it.)
			if grid:IsVisible() and not grid.selectButton:GetChecked() then
				for _, b in ipairs(grid.buttons) do
					if b:IsShown() and Wrapped(b.entry) then wrapped[#wrapped + 1] = b end
				end
			end
			if #wrapped > 0 then
				local b = Pick(wrapped)
				local key = b.entry
				local before, wornBefore, out = #world.used, #world.equipped, world.summonedPet
				local riding = {}
				for id, mount in pairs(world.mounts) do riding[id] = mount.active end
				L("open gift " .. tostring(key) .. (world.combat and " (combat)" or ""))
				world:MouseClick(b)
				assert(not Wrapped(key), tostring(key) .. " is still wrapped\n" .. table.concat(log, "\n"))
				-- In combat a button redrawn while hidden may still hold an action from before the gift
				-- arrived (the grid redraws when combat ends); out of combat, opening never uses it.
				if not world.combat then
					assert(#world.used == before and #world.equipped == wornBefore and world.summonedPet == out,
						"opening " .. tostring(key) .. " used it\n" .. table.concat(log, "\n"))
					for id, mount in pairs(world.mounts) do
						assert(mount.active == riding[id], "opening a gift rode a mount\n" .. table.concat(log, "\n"))
					end
				end
			elseif not world.combat and not next(world.mouse) then
				local key = Pick(list)
				if type(key) == "number" or key:sub(1, 1) == "m" or key:sub(1, 1) == "p" then
					if Has(key) and not Wrapped(key) then
						L("wrap " .. tostring(key))
						if type(key) == "number" then
							world.toys[key].fanfare = true
							world:Fire("TOYS_UPDATED", key, false, true)
						elseif key:sub(1, 1) == "m" then
							world.mounts[tonumber(key:sub(2))].fanfare = true
							world:Fire("NEW_MOUNT_ADDED", tonumber(key:sub(2)))
						else
							PetsOf(key:sub(2))[1].fanfare = true
							world:Fire("PET_JOURNAL_LIST_UPDATE")
						end
					end
				end
			end
		end,
		function()
			local id = 100 + math.random(30)
			L("star " .. id)
			world.env.C_ToyBox.SetIsFavorite(id, not world.toys[id].favorite)
			ns.Changed()
		end,
		function()
			local i = math.random(6)
			if math.random(2) == 1 then
				local spell = world.spells[i]
				spell.known, spell.cooldown = math.random(3) > 1, math.random(3) == 1 and 30 or 0
				L("spell " .. i .. " known " .. tostring(spell.known) .. " cooldown " .. spell.cooldown)
				world:Fire("SPELLS_CHANGED")
			else
				local item = world.items[i]
				item.count, item.equipped = math.random(0, 2), item.equippable and math.random(2) == 1
				item.worn = item.equipped and 10 + i or nil
				item.cooldown = math.random(3) == 1 and 30 or 0
				L("item " .. i .. " count " .. item.count .. " worn " .. tostring(item.equipped))
				world:Fire("BAG_UPDATE_DELAYED")
			end
		end,
		function()
			local c = Clicky()
			if #c == 0 then return end
			local m = Pick(c)
			local d = ns.GetDrawer(m.id)
			if not d or not d.frame:IsShown() then return end
			local button = d.buttons[math.random(math.max(1, d.frame:GetAttribute("count") or 0))]
			if not button or not button:IsShown() or not button.entry then return end
			local key, before, wornBefore = button.entry, #world.used, #world.equipped
			local toWear = Worn(key) and not world.items[tonumber(key:sub(2))].equipped
			-- A look whose only pets are out or can't be summoned: the drawer's click puts the one out away.
			local putAway = type(key) == "string" and key:sub(1, 1) == "p" and not select(2, PetFor(key:sub(2)))
			-- Drawers aren't refilled in combat: a look's button can name its pet that has come out since,
			-- and puts it away (journey 2).
			putAway = putAway or world.combat and world.summonedPet ~= nil
				and button:GetAttribute("macrotext") == "/summonpet " .. world.summonedPet
			L("drawer click " .. m.name .. " " .. key)
			button:Click("LeftButton", false)
			world:TakeErrors()
			-- An item that can be worn and isn't is worn instead of used (the game's item action).
			if toWear then
				assert(#world.equipped == wornBefore + 1 and #world.used == before, "the drawer should wear " .. key)
			elseif putAway then
				assert(#world.used == before, "the drawer summoned " .. key .. " with no pet to summon")
			else
				assert(#world.equipped == wornBefore and #world.used == before + 1 and UsedKey(world.used[#world.used]) == key,
					"the drawer should use " .. key .. "\n" .. table.concat(log, "\n"))
			end
		end,
		function()
			local id = 100 + math.random(30)
			if world.toys[id].owned then
				L("unlearn " .. id)
				world.toys[id].owned = false
			else
				L("learn " .. id)
				world:LearnToy({ id = id, fanfare = math.random(2) == 1 })
			end
			world:Fire("TOYS_UPDATED", id, false)
		end,
		function()
			local id = 100 + math.random(30)
			local b
			for _, x in ipairs(grid.buttons) do if x:IsShown() and x.itemID == id then b = x end end
			if b then L("hover " .. id); b:GetScript("OnEnter")(b) end
		end,
		function()
			L("hold mouse")
			local shown
			for _, x in ipairs(grid.buttons) do if x:IsShown() then shown = x break end end
			if shown and grid:IsVisible() and not next(world.mouse) then world:HoldMouse(shown) end
		end,
		function()
			L("release mouse")
			for button in pairs(world.mouse) do
				local shown
				for _, x in ipairs(grid.buttons) do if x:IsShown() then shown = x break end end
				if shown and grid:IsVisible() then world:ReleaseMouse(shown, button) else world.mouse[button] = nil end
			end
		end,
		function()
			L("close/open toybox")
			if grid:IsVisible() then world:CloseToyBox() else world:OpenToyBox() end
		end,
		function()
			local name = Pick(names) .. math.random(3)
			L("make " .. name)
			local key = RandomKey()
			local m = ns.MakeMacro(name, key)
			if m then model[m.id] = { [key] = true } end
		end,
		function()
			local c = Clicky()
			if #c == 0 then return end
			local m, id = Pick(c), RandomKey()
			local on = math.random(2) == 1
			L("settoy " .. m.name .. " " .. id .. " " .. tostring(on))
			if ns.SetEntry(m, id, on) and model[m.id] then model[m.id][id] = on or nil end
		end,
		function()
			local c = Clicky()
			if #c == 0 then return end
			local m = Pick(c)
			local name = Pick(names) .. math.random(3)
			L("rename " .. m.name .. " -> " .. name)
			ns.RenameMacro(m, name)
		end,
		function()
			local c = Clicky()
			if #c == 0 then return end
			local m = Pick(c)
			L("delete " .. m.name)
			if ns.DeleteMacro(m) then model[m.id] = nil end
		end,
		function()
			if world.combat then return end
			L("combat")
			local expect = {}
			local all = Clicky()
			for _, b in ipairs(ns.BUILTINS) do all[#all + 1] = ns.GetMacro(b.id) end
			for _, m in pairs(all) do
				if m.button and m.setUp then
					local c = ns.GetCandidates(m, true)
					table.sort(c, ByText)
					expect[m] = c
				end
			end
			world:EnterCombat()
			for m, c in pairs(expect) do
				local got = {}
				for i = 1, m.button:GetAttribute("readycount") or 0 do got[i] = m.button:GetAttribute("ready" .. i) end
				table.sort(got, ByText)
				assert(table.concat(got, ",") == table.concat(c, ","), "ready list of " .. m.name .. ": " .. table.concat(got, ",") .. " vs " .. table.concat(c, ",") .. "\n" .. table.concat(log, "\n"))
				local d = ns.GetDrawer(m.id)
				assert(d.frame:GetAttribute("count") == #ns.GetMacroEntries(m), "drawer of " .. m.name .. " not filled at combat start")
			end
		end,
		function()
			if not world.combat then return end
			L("leave combat")
			world:LeaveCombat()
		end,
		function()
			if world.combat or #world.macros == 0 then return end
			local src = Pick(world.macros)
			local name = Pick(names) .. "c" .. math.random(3)
			L("copy in /macro " .. src.name .. " as " .. name)
			if #world.macros < 120 then world:CreateMacroInUI(name, src.body) end
		end,
		function()
			if world.combat or #world.macros == 0 then return end
			local i = math.random(#world.macros)
			local name = Pick(names) .. "r" .. math.random(3)
			L("rename in /macro #" .. i .. " " .. world.macros[i].name .. " -> " .. name)
			world:EditMacroInUI(i, name)
		end,
		function()
			if world.combat or #world.macros == 0 then return end
			local i = math.random(#world.macros)
			L("delete in /macro #" .. i .. " " .. world.macros[i].name)
			model[CodeOf(world.macros[i].body) or ""] = nil
			table.remove(world.macros, i)
			world:Fire("UPDATE_MACROS")
		end,
		function()
			if world.combat or #world.macros == 0 then return end
			math.random(#world.macros) -- keeps each seed's sequence
			-- a player's own macro
			L("own macro")
			world:CreateMacroInUI("Own" .. math.random(5), "/cast Fireball")
		end,
		function()
			world:Advance(math.random() * 2)
		end,
		function()
			L("enter world")
			world:Fire("PLAYER_ENTERING_WORLD", false, false)
		end,
		function()
			local id = 100 + math.random(30)
			world.toys[id].favorite = not world.toys[id].favorite
			world:Fire("TOYS_UPDATED", id, false)
		end,
		function()
			local c = Clicky()
			c[#c + 1] = ns.GetMacro(Pick(ns.BUILTINS).id)
			local m = Pick(c)
			if not m.button then return end
			local before, wornBefore = #world.used, #world.equipped
			local ready = {}
			for i = 1, m.button:GetAttribute("readycount") or 0 do ready[m.button:GetAttribute("ready" .. i)] = true end
			L("press " .. m.name .. (world.combat and " (combat)" or ""))
			m.button:Click("LeftButton", false)
			world:TakeErrors()
			assert(#world.equipped == wornBefore, "a click wore an item\n" .. table.concat(log, "\n"))
			local used = UsedKey(world.used[before + 1])
			if used then
				assert(not Worn(used), "a click used " .. used .. ", which only the drawer uses\n" .. table.concat(log, "\n"))
				assert(m.button:GetAttribute("entry") == used, "the button holds " .. tostring(m.button:GetAttribute("entry")) .. " used " .. used)
				if world.combat then
					assert(ready[used], "combat used " .. used .. " not ready\n" .. table.concat(log, "\n"))
				else
					assert(Has(used), "used " .. used .. " that the player doesn't have")
					assert(ns.MacroEntries(m)[used], "used " .. used .. " that isn't in " .. m.name .. "\n" .. table.concat(log, "\n"))
				end
			end
		end,
		function()
			-- Mounts and pets: starred from Clicky's menu or the journals, a mount usable here or not,
			-- a pet summoned or put away, caged or learned.
			local k = math.random(6)
			if k == 1 then
				local key = Pick({ "m1", "m2", "m3", "m4", "p1:11", "p1:12", "p2:21", "p3:31" })
				if ns.CanFavoriteEntry(key) then
					L("star " .. key)
					ns.SetEntryFavorite(key, not ns.IsEntryFavorite(key))
				end
			elseif k == 2 then
				local mount = world.mounts[math.random(5)]
				mount.usable = not mount.usable
				L("mount " .. mount.id .. " usable " .. tostring(mount.usable))
				world:Fire("MOUNT_JOURNAL_USABILITY_CHANGED")
			elseif k == 3 and #world.pets > 0 then
				local pet = Pick(world.pets)
				world.summonedPet = world.summonedPet ~= pet.guid and pet.guid or nil
				L("summoned " .. tostring(world.summonedPet))
				-- As the game does when the pet that's out changes (tests/wow.lua, SecureAction).
				world:Fire("COMPANION_UPDATE", "CRITTER")
			elseif k == 4 and #world.pets > 0 then
				local pet = Pick(world.pets)
				L("cage " .. pet.guid)
				world:CagePet(pet.guid)
			elseif k == 5 then
				local species = math.random(4)
				local guid = ("BattlePet-0-%012d"):format(100 + math.random(900))
				if not world:Pet(guid) then
					L("learn pet " .. guid .. " species " .. species)
					world:LearnPet({ guid = guid, species = species, display = species * 10 + math.random(2) - 1,
						name = ({ "Cat", "Dog", "Frog", "Owl" })[species] })
				end
			else
				local pet = Pick(world.pets)
				if pet then
					pet.favorite = not pet.favorite
					L("star in the Pet Journal " .. pet.guid)
					world:Fire("PET_JOURNAL_LIST_UPDATE")
				end
			end
		end,
		function()
			local c = Clicky()
			if #c == 0 then return end
			local m = Pick(c)
			local d = ns.GetDrawer(m.id)
			if d then
				L("open drawer " .. m.name)
				d.opener:Click("RightButton", false)
				world:TakeErrors()
				if not world.combat then
					local owned = #ns.GetMacroEntries(m)
					assert(d.frame:GetAttribute("count") == owned, "drawer holds " .. tostring(d.frame:GetAttribute("count")) .. " owned " .. owned .. "\n" .. table.concat(log, "\n"))
				end
			end
		end,
		function()
			-- Select mode: ticked and unticked, entries clicked, all selected, the selection put in a
			-- macro (the menu's checkbox for it: adds what's missing, or takes them all out) or in a
			-- new one.
			if world.combat or not grid:IsVisible() then return end
			local selectBox, k = world.env.ClickySelect, math.random(8)
			local function Shown()
				local shown = {}
				for _, b in ipairs(grid.buttons) do if b:IsShown() then shown[#shown + 1] = b end end
				return shown
			end
			if k == 1 or not selectBox:GetChecked() then
				L("select mode " .. (selectBox:GetChecked() and "off" or "on"))
				world:MouseClick(selectBox)
			elseif k == 2 then
				local shown = Shown()
				if #shown == 0 then return end
				local b = Pick(shown)
				L("select click " .. tostring(b.entry))
				world:MouseClick(b)
			elseif k == 3 then
				L("select all")
				world:MouseClick(world.env.ClickySelectAll)
			else
				-- The keys the selection's menu is about, and the menu.
				local glowing
				for _, b in ipairs(Shown()) do if b.selected:IsShown() then glowing = b end end
				if not glowing then
					-- Something to act on: the shown entries, and from them the owned ones.
					L("select all, to act on")
					world:MouseClick(world.env.ClickySelectAll)
					for _, b in ipairs(Shown()) do if b.selected:IsShown() then glowing = b end end
					if not glowing then return end
				end
				local keys
				local openMenu = ns.OpenSelectionMenu
				ns.OpenSelectionMenu = function(owner, selection)
					keys = selection
					openMenu(owner, selection)
				end
				world:MouseClick(glowing, "RightButton")
				ns.OpenSelectionMenu = openMenu
				local sections = ns.GridSections(ns.GetGridFilters(), grid.search:GetText())
				local listed = {}
				for _, key in ipairs(sections[TABS[(ns.GetGridPlace())]].keys) do listed[key] = true end
				-- (While a mouse button is held the grid redraws only when it's released, and a redraw
				-- retrying for it hasn't run yet.)
				local waiting = next(world.mouse) or ns.GetGridState():find("redrawing waits", 1, true)
				for _, key in ipairs(keys) do
					assert((listed[key] and ns.IsEntryOwned(key)) or waiting,
						"selected " .. tostring(key) .. ", not listed or not owned\n" .. table.concat(log, "\n"))
				end
				if k <= 6 then
					local c = Clicky()
					if #c == 0 then return end
					local m = Pick(c)
					local named = 0
					for _, other in ipairs(c) do if other.name == m.name then named = named + 1 end end
					local box
					for _, entry in ipairs(world.menu.entries) do
						if entry.kind == "CreateCheckbox" and entry.text == m.name then box = entry end
					end
					-- An unreadable macro has no box; two macros of a name can't be told apart.
					if not box or named > 1 then return end
					local all = true
					for _, key in ipairs(keys) do all = all and ns.HasEntry(m, key) end
					L("selection of " .. #keys .. " " .. (all and "out of " or "into ") .. m.name)
					world:ChooseMenuEntry(m.name)
					if model[m.id] then
						for _, key in ipairs(keys) do model[m.id][key] = not all or nil end
					end
				else
					local name = Pick(names) .. "s" .. math.random(3)
					L("selection of " .. #keys .. " into new " .. name)
					local m = ns.MakeMacro(name, keys)
					if m then
						model[m.id] = {}
						for _, key in ipairs(keys) do model[m.id][key] = true end
					end
				end
			end
		end,
	}
	ops[#ops + 1] = function()
		-- The list view toggle: out of combat it switches the view and the entry at the top stays;
		-- in combat it does nothing.
		if not grid:IsVisible() then return end
		local before, top = ns.GetGridState():find("list view", 1, true) ~= nil, nil
		for _, b in ipairs(grid.buttons) do if b:IsShown() then top = top or b.entry end end
		L("list view toggle" .. (world.combat and " in combat" or ""))
		world:MouseClick(grid.listToggle)
		local after = ns.GetGridState():find("list view", 1, true) ~= nil
		assert(after == (before == (world.combat == true)), "the toggle switched the view " .. (world.combat and "in combat" or "not"))
		-- Icons to list keeps the top entry exactly; list to icons starts at its icon row.
		if after and not world.combat and not next(world.mouse) then
			local first
			for _, b in ipairs(grid.buttons) do if b:IsShown() then first = first or b.entry end end
			assert(first == top, "the entry at the top moved from " .. tostring(top) .. " to " .. tostring(first))
		end
	end
	-- Twice as likely as the others: it takes a few steps to get anything selected.
	ops[#ops + 1] = ops[#ops - 1]
	for step = 1, steps do
		local op = Pick(ops)
		op()
		world:TakeErrors()
		Check("step " .. step)
		if grid:IsVisible() then
			if not world.combat and not next(world.mouse) then world:Advance(1) end
			GridChecks("step " .. step .. " grid\n" .. table.concat(log, "\n"))
		end
	end
	if world.combat then world:LeaveCombat() end
	for button in pairs(world.mouse) do world.mouse[button] = nil end
	world:Advance(5)
	Check("end")
	if grid:IsVisible() then GridChecks("end\n" .. table.concat(log, "\n")) end
end

describe("fuzz", function()
	for seed = 1, 40 do
		it("seed " .. seed, function() Run(seed, 150) end)
	end
end)

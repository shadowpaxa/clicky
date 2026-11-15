-- Clicky's grid in place of the Toy Box's (journey 15), with
-- its own search and filters: the Toy Box's are the player's settings and are only hidden. It lists
-- entries (Entries.lua) in sections, each as its tab's filters let it through: toys, mounts and
-- pets, the spells the character knows, and the items carried or worn. A tab for each, with its count,
-- shows that section. A toy, mount or pet still in its gift wrap says NEW, and a click opens it
-- instead of using it. A view (ns.RegisterView); its own redraws (search, filters, a tab, scrolling,
-- held-mouse retry, the mount ridden or the pet out changing, select mode and what's selected, list
-- view) skip ns.Changed. In combat the buttons keep their entries until combat ends. Select mode (a
-- Select Mode checkbox at the left of the Filter row) adds many entries to a macro at once: a click
-- selects an entry the player owns instead of using it, a right click on a selected one opens the
-- selection's menu (ns.OpenSelectionMenu) and on another its own menu. Select mode ends when the
-- checkbox is unchecked, the tab changes, the grid hides or combat starts; the selection keeps only
-- what the tab shown lists and the player owns, so a search or filter drops the rest. List view (a
-- round button in the window's title bar, switched out of combat) shows every tab as two columns of
-- icon and name; it is how each session starts, and the entry at the top of the view stays in the
-- top row when it changes.
--   ns.GridSections(filters, text)   the sections listed, in order: { name ("toys", "mounts", "pets",
--                                    "spells" or "items"), keys }; filters is section name -> its
--                                    filters (GridFilters.lua), its defaults for one not given; for
--                                    tests and BlizzardCheck.lua
--   ns.GridRows(section, columns)    the grid's rows of a section's keys, { keys }; for tests
--   ns.GridView(rows, from, layout)  the rows in view from `from` (kept between 1 and the highest
--                                    first row) in a layout (ns.GridLayouts' rows and rowStep), each
--                                    { index, row, offset }; then the first row used and the highest
--                                    first row; for tests
--   ns.GridLayouts()                 { icons, list }: the two layouts, for ns.GridView; for tests
--   ns.GetGridFilters()              the grid's filters now, section name -> filters; for tests
--   ns.GetGridPlace()                the tab shown (a section's name), the top row in view and the
--                                    number of rows; nothing before the grid is made; for tests
--   ns.GetGridState()                for /clicky debug: whether the grid is made, the tab shown,
--                                    where it is scrolled to, its search, the shown tab's filters,
--                                    the view (list or icons) and, in select mode, how many are selected

local _, ns = ...

-- 12 x 8 icons of the Toy Box's size (Blizzard_CollectionTemplates.xml), 6 apart across
-- (12 * 48 - 6 = 570) and 14 down (8 * 56 - 14 = 434): a star rises 13 above its icon
-- (slotFavorite, Blizzard_CollectionTemplates.xml:118), so 14 keeps it off the row above, as the
-- Toy Box's 16 between rows does for its 50-wide buttons (Blizzard_ToyBox.xml:67). Centered with
-- the scroll bar (8 from it, 8 wide, MinimalScrollBar.xml) in the icons frame: 693 x 541, the
-- 703 x 606 Collections window (Blizzard_Collections.xml:15) less its insets
-- (SharedCollectionTemplates.xml:57-60); down, the first row's stars are counted, so there are 47
-- above them and 47 below the last row ((541 - 13 - 434) / 2). That keeps clear of the frame's
-- corners as the Toy Box's own buttons do (its first at 40, 53, Blizzard_ToyBox.xml:52).
local VIEW_WIDTH, VIEW_HEIGHT = 570, 434
local VIEW_X, VIEW_Y = 53, 60
local ICON_SIZE = 42
-- The two ways the grid lays out its buttons. columnStep and rowStep are from one entry to the next
-- across and down. List view is the Macros panel's item rows (Panel.lua) with a larger icon: two
-- columns of 279 with 12 between (2 * 279 + 12 = 570), a 28 icon. Its 13 rows are spread over the 434 as
-- icon view's are, the first at the top and the last at the bottom, leaving between icons about what
-- the star rises above one (as the Mount Journal's list does: its star rises 8 and its icons are 8
-- apart, a 38 icon in a 46 row, Blizzard_MountCollection.xml:81-123, rows with no space between,
-- Blizzard_MountCollection.lua:151-155).
local ICONS = { name = "icons", columns = 12, rows = 8, width = ICON_SIZE, height = ICON_SIZE,
	columnStep = ICON_SIZE + 6, rowStep = ICON_SIZE + 14 }
local LIST = { name = "list", columns = 2, rows = 13, width = 279, height = 32, columnStep = 291,
	rowStep = (VIEW_HEIGHT - 32) / 12 }
local LIST_ICON_SIZE = 28
local LIST_HIGHLIGHT = "Interface\\QuestFrame\\UI-QuestTitleHighlight" -- the panel's row highlight
-- The list toggle's pictures: what a click shows. No list or grid picture turned up in Blizzard's UI
-- source; these are icons it uses elsewhere (Blizzard_Communities/CommunitiesFrame.xml:422, ClubFinder.xml:1298).
local SHOW_NAMES_ICON = "Interface\\Icons\\inv_misc_scrollunrolled01"
local SHOW_ICONS_ICON = "Interface\\Icons\\inv_misc_notepicture1c"
local layout = LIST -- each session starts with the list: Clicky saves nothing
local TITLE = "Clicky" -- the Collections window's, on the Toy Box tab
-- The Toy Box's parts Clicky's grid takes the place of (Blizzard_ToyBox.xml).
local TOY_BOX_PARTS = { "iconsFrame", "PagingFrame", "searchBox", "FilterDropdown" }
-- The sections, in the order of their tabs, with their titles.
local SECTIONS = {
	{ name = "toys", title = "Toys" },
	{ name = "mounts", title = "Mounts" },
	{ name = "pets", title = "Pets" },
	{ name = "spells", title = "Spells" },
	{ name = "items", title = "Items" },
}
-- The search box: its width and its distance from the window's right edge.
local SEARCH_WIDTH, SEARCH_RIGHT = 115, 12
local TABS_X = 58 -- the first tab, from the window's left edge
-- Every tab's width together, as Appearances fits its own tabs to WARDROBE_TABS_MAX_WIDTH
-- (Blizzard_Wardrobe.lua:3, 9, 133): from the first tab to the search box in the 703-wide window
-- (Blizzard_Collections.xml:15), less the 3 between tabs (PanelTemplates_AnchorTabs,
-- SharedUIPanelTemplates.lua:479).
local TABS_WIDTH = 703 - SEARCH_RIGHT - SEARCH_WIDTH - TABS_X - (#SECTIONS - 1) * 3
local WHEEL_ROWS = 3 -- as one notch scrolls a message frame's three (ScrollUtil.lua:198-203)
local CHECK = "Interface\\Buttons\\UI-CheckBox-Check"
-- Toy names arrive one event at a time (CLAUDE.md, WoW constraints) and drawing the grid is costlier
-- than the panel, so refreshes wait this long and run once.
local REFRESH_DELAY = 0.2

-- The filters each session starts with: Clicky has no saved settings.

-- Toys, Mounts and Pets each have their own filters, as the Toy Box, the Mount Journal and the Pet
-- Journal each keep their own; Clicky's own are in GridFilters.lua.
local filters = { toys = ns.DefaultGridFilters("toys"), mounts = ns.DefaultGridFilters("mounts"),
	pets = ns.DefaultGridFilters("pets"), spells = ns.DefaultGridFilters("spells"),
	items = ns.DefaultGridFilters("items") }
local grid -- with fields board (its buttons), buttons, scrollBar, search, filterButton, Tabs (in
-- SECTIONS' order)
local waiting = false -- the Collections window loaded in combat: the grid is made when it ends
local retrying = false -- a redraw is queued for after the held mouse button is released
local rows = {} -- GridRows' rows, as of the last refresh
local first = 1 -- the row at the top of the view
local maxFirst = 1 -- the highest row the view can start at
local listed = { 0, 0, 0, 0, 0 } -- how many of each section the last refresh listed, in SECTIONS' order
local selecting = false -- select mode: a click selects an entry instead of using it
local selected = {} -- key -> true for the entries selected on the tab shown, only while selecting
local listedKeys = {} -- the shown tab's keys, as of the last refresh
local inMacro = {} -- key -> true for the entries in a Clicky macro, as of the last refresh

------------------------------------------------------------------------------------------
-- What's listed.

-- Keeps an entry's name, which is "" while it loads; true if the entry matches the search (Search.lua).
local function Matches(names, key, name, text)
	names[key] = name
	return ns.EntryMatches(key, name, text)
end

-- Starred, then the rest the player has, then the rest, each by name (or as Pets' Sort by says), one
-- after the other as in the Toy Box, as the tab's filters let them through (GridFilters.lua); Spells'
-- and Items' candidates are what the player has, and their filters start by keeping what's owned.
-- Only entries the filters let through are named: an uncached name is loaded from the server.
local function ListedKeys(candidates, tab, gridFilters, text)
	local groups, names = { {}, {}, {} }, {}
	for _, key in ipairs(candidates) do
		local owned = ns.IsEntryOwned(key)
		if ns.PassesGridFilters(tab, gridFilters, key, owned) and Matches(names, key, ns.EntryName(key), text) then
			table.insert(groups[ns.IsEntryFavorite(key) and 1 or owned and 2 or 3], key)
		end
	end
	local keys = {}
	for _, group in ipairs(groups) do
		ns.SortGridGroup(tab, gridFilters, group, names)
		for _, key in ipairs(group) do
			keys[#keys + 1] = key
		end
	end
	return keys, names
end

local function Section(name, keys)
	return { name = name, keys = keys }
end

function ns.GridSections(gridFilters, text)
	text = strtrim(text or ""):lower()
	local function Filters(name)
		return gridFilters[name] or ns.DefaultGridFilters(name)
	end
	return {
		Section("toys", ListedKeys(ns.ListedToyEntries(Filters("toys").uncollected), "toys", Filters("toys"), text)),
		Section("mounts", ListedKeys(ns.ListedMountEntries(Filters("mounts").uncollected), "mounts", Filters("mounts"), text)),
		Section("pets", ListedKeys(ns.ListedPetEntries(Filters("pets").uncollected), "pets", Filters("pets"), text)),
		Section("spells", ListedKeys(ns.KnownSpellEntries(), "spells", Filters("spells"), text)),
		Section("items", ListedKeys(ns.CarriedItemEntries(), "items", Filters("items"), text)),
	}
end

function ns.GridRows(section, columns)
	local result = {}
	for at = 1, #section.keys, columns do
		local row = {}
		for i = at, math.min(at + columns - 1, #section.keys) do
			row[#row + 1] = section.keys[i]
		end
		result[#result + 1] = { keys = row }
	end
	return result
end

function ns.GridLayouts()
	return { icons = ICONS, list = LIST }
end

-- Whole rows, so none is cut off.
function ns.GridView(allRows, from, shape)
	local highest = math.max(1, #allRows - shape.rows + 1)
	from = math.max(1, math.min(from, highest))
	local view = {}
	for i = from, math.min(#allRows, from + shape.rows - 1) do
		view[#view + 1] = { index = i, row = allRows[i], offset = (i - from) * shape.rowStep }
	end
	return view, from, highest
end

-- As on the Toy Box's buttons (Blizzard_ToyBox.xml OnClick, ToySpellButton_OnClick/OnModifiedClick).
-- "Modified" is shift, ctrl or alt, the keys the secure action reads (SecureTemplates.lua:70-90).
-- In select mode a plain left click selects, a gift-wrapped entry too, and a right click on a selected
-- entry opens the selection's menu; on another, its own menu, as outside select mode.
local function GridClick(key, mouseButton, modified, chatLink, selectMode, isSelected)
	if modified then
		return chatLink and "link" or nil
	elseif mouseButton == "RightButton" then
		if selectMode and isSelected then
			return "selectmenu"
		end
		return ns.IsEntryOwned(key) and "menu" or nil
	elseif selectMode then
		return mouseButton == "LeftButton" and ns.IsEntryOwned(key) and "toggle" or nil
	elseif mouseButton == "LeftButton" then
		if ns.IsEntryWrapped(key) then
			return "unwrap"
		elseif ns.IsEntryOwned(key) then
			return "use"
		end
	end
end

-- "3 toys, 0 mounts, ...": what the last refresh listed.
local function Counts()
	local counts = {}
	for i, section in ipairs(SECTIONS) do
		counts[i] = ("%d %s"):format(listed[i], section.name)
	end
	return table.concat(counts, ", ")
end

function ns.GetGridPlace()
	if grid then
		return SECTIONS[PanelTemplates_GetSelectedTab(grid)].name, first, #rows
	end
end

function ns.GetGridState()
	if not grid then
		return waiting and "waiting for combat to end" or "not made"
	end
	local name = ns.GetGridPlace()
	local shown = filters[name]
	local count = 0
	for _ in pairs(selected) do
		count = count + 1
	end
	return ("made, %s view, showing %s, top row %d of %d (%s), %ssearch %q%s%s%s"):format(layout.name, name,
		first, #rows, Counts(),
		shown and (ns.DescribeGridFilters(shown) .. ", ") or "",
		grid.search:GetText(), selecting and (", select mode, %d selected"):format(count) or "",
		InCombatLockdown() and ", in combat: redrawing waits for it to end" or "",
		retrying and ", redrawing waits for the mouse button" or "")
end

function ns.GetGridFilters()
	return filters
end

------------------------------------------------------------------------------------------
-- Buttons: secure entry buttons (EntryButton.lua), made once and re-pointed by whole rows as the grid
-- scrolls. In combat nothing here sets a button's entry or moves, shows or hides a button, the board
-- or the grid: the lock spreads from a protected frame to its parents and anchors (CLAUDE.md, WoW
-- constraints), so to the board the buttons sit on, and, as warcraft.wiki.gg doesn't say how far it
-- goes, to the grid. Their cooldown swipes and NEW labels still change: Cooldown frames aren't
-- protected (Blizzard_FrameXMLUtil/Mainline/Cooldown.xml:3), SetCooldown's IsProtectedFunction
-- (FrameAPICooldownDocumentation.lua) is the mark SetPoint carries
-- (SimpleScriptRegionResizingAPIDocumentation.lua), which is blocked only on protected frames, and a
-- NEW label is a font string.
-- PostClick's menu, link and unwrap are unrestricted in combat (MenuUtil.lua:151-167,
-- ChatFrameUtilOverrides.lua:14-77; ClearFanfare: ToyBoxInfoDocumentation.lua,
-- MountJournalDocumentation.lua, and for pets, which Blizzard's documentation doesn't list,
-- PetJournal_UnwrapPet calls it with no combat check, Blizzard_PetCollection.lua:1443-1455).

-- The glow of a selected entry; the ridden or summoned mark uses the same texture, so it hides while
-- selecting.
local function ShowSelected(button)
	local key = button.entry
	button.selected:SetShown(selecting and key ~= nil and selected[key] == true)
	if selecting then
		button.active:Hide()
	end
end

-- Select All when nothing is selected, else Deselect All.
local function UpdateSelectButtons()
	grid.selectButton:SetChecked(selecting)
	grid.selectAllButton:SetShown(selecting)
	grid.selectAllButton:SetText(next(selected) and "Deselect All" or "Select All")
end

-- A button laid out for the grid's layout: icons, or list rows of icon and name with the marks on the
-- icon. Out of combat only: the button is a protected frame.
local function ApplyLayout(button)
	local list = layout == LIST
	button:SetSize(layout.width, layout.height)
	button.icon:ClearAllPoints()
	button.active:ClearAllPoints()
	button.selected:ClearAllPoints()
	button.star:ClearAllPoints()
	button.check:ClearAllPoints()
	button.new:ClearAllPoints()
	button.cooldown:ClearAllPoints()
	if list then
		button.icon:SetSize(LIST_ICON_SIZE, LIST_ICON_SIZE)
		button.icon:SetPoint("LEFT", 2, 0)
		button.active:SetAllPoints(button.icon)
		button.selected:SetTexture(LIST_HIGHLIGHT)
		button.selected:SetAllPoints()
		button:SetHighlightTexture(LIST_HIGHLIGHT, "ADD")
		-- The check is icon view's scaled with the icon (LIST_ICON_SIZE / ICON_SIZE): its 18 and 4, -4. The
		-- star is sized to the icon as the Mount Journal's list sizes its own: 25 wide and 8 out on a 38
		-- icon (Blizzard_MountCollection.xml:87-124; PetJournal-FavoritesIcon is 25 x 25 in
		-- UiTextureAtlasMember), keeping icon view's art and its 31 x 33 shape (UiTextureAtlasMember).
		-- Icon view's star, scaled, rose into the icon above (seen in play).
		local scale = LIST_ICON_SIZE / ICON_SIZE
		local starWidth = LIST_ICON_SIZE * 25 / 38
		local starOut = LIST_ICON_SIZE * 8 / 38
		button.star:SetAtlas("collections-icon-favorites", false)
		button.star:SetSize(starWidth, starWidth * 33 / 31)
		button.star:SetPoint("TOPLEFT", button.icon, "TOPLEFT", -starOut, starOut)
		button.check:SetSize(18 * scale, 18 * scale)
		button.check:SetPoint("BOTTOMRIGHT", button.icon, "BOTTOMRIGHT", 4 * scale, -4 * scale)
		button.new:SetFontObject("GameFontHighlight")
		button.new:SetPoint("RIGHT", -4, 0)
	else
		button.icon:SetAllPoints()
		button.active:SetAllPoints()
		-- The icon picker's mark on the icon chosen (Blizzard_SelectorUI.xml:16).
		button.selected:SetTexture("Interface\\Buttons\\CheckButtonHilight")
		button.selected:SetAllPoints()
		button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
		-- The Toy Box's favorite star, where it has it (Blizzard_CollectionTemplates.xml:116-119).
		button.star:SetAtlas("collections-icon-favorites", true)
		button.star:SetPoint("TOPLEFT", -12, 13)
		button.check:SetSize(18, 18)
		button.check:SetPoint("BOTTOMRIGHT", 4, -4)
		button.new:SetFontObject("GameFontHighlight")
		button.new:SetPoint("TOP", 0, -2)
	end
	button.cooldown:SetAllPoints(button.icon)
	button.name:SetShown(list)
end

-- The name on a list row, greyed for what the player doesn't have, as in the panel (Panel.lua), and
-- clear of NEW at the row's end.
local function ShowName(button, key, owned, wrapped)
	button.name:SetFontObject(owned and "GameFontNormal" or "GameFontDisable")
	button.name:ClearAllPoints()
	button.name:SetPoint("LEFT", button.icon, "RIGHT", 8, 0)
	if wrapped then
		button.name:SetPoint("RIGHT", button.new, "LEFT", -4, 0)
	else
		button.name:SetPoint("RIGHT", -4, 0)
	end
	button.name:SetText(ns.EntryName(key))
end

-- Out of combat only (its callers check).
local function ShowFrom(from)
	local view
	view, first, maxFirst = ns.GridView(rows, from, layout)
	local shown = 0
	for _, entry in ipairs(view) do
		for column, key in ipairs(entry.row.keys) do
			shown = shown + 1
			local button = grid.buttons[shown]
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", grid.board, "TOPLEFT", (column - 1) * layout.columnStep, -entry.offset)
			ns.SetEntryButton(button, key, GridClick(key, "LeftButton", false, false, selecting) ~= "use")
			ShowSelected(button)
			local owned = ns.IsEntryOwned(key)
			button.icon:SetAlpha(owned and 1 or 0.5)
			if layout == LIST then
				ShowName(button, key, owned, ns.IsEntryWrapped(key))
			end
			button.check:SetShown(inMacro[key] == true)
			button.star:SetShown(ns.IsEntryFavorite(key))
			-- COLLECTIONS_FANFARE_ICON is Blizzard_Collections.lua's, loaded before the grid is made.
			if ns.ShowsGift(key) then
				button.icon:SetTexture(COLLECTIONS_FANFARE_ICON)
			end
			button.new:SetShown(ns.IsEntryWrapped(key))
			button:Show()
		end
	end
	for i = shown + 1, #grid.buttons do
		ns.EmptyEntryButton(grid.buttons[i])
	end
end

local function ScrollPosition()
	return maxFirst > 1 and (first - 1) / (maxFirst - 1) or 0
end

-- The bar reports a wheel step twice (ScrollBar.lua:105-111, 173-179).
local function ScrollBar_OnScroll(_, percentage)
	if InCombatLockdown() then
		return
	end
	local row = 1 + math.floor(percentage * (maxFirst - 1) + 0.5)
	if row ~= first then
		ShowFrom(row)
		ns.Trace("[grid] scrolled to row %d of %d", first, #rows)
	end
end

-- Only when they'd reach the search box: the selected tab keeps its label and the rest share what's
-- left (SharedUIPanelTemplates.lua:439-468).
local function FitTabs(frame)
	PanelTemplates_ResizeTabsToFit(frame, TABS_WIDTH)
end

local Refresh

local function RefreshIfShown()
	if grid:IsVisible() then
		Refresh()
	end
end

function Refresh()
	if InCombatLockdown() then
		ns.Trace("[grid] refresh waits for combat to end")
		return
	end
	-- A button re-pointed between press and release would use the new toy, so wait while any mouse
	-- button is held (no argument: any, ModelControlButtonMixin.lua:167).
	if IsMouseButtonDown() then
		ns.Trace("[grid] refresh waits for the mouse button to be released")
		if not retrying then
			retrying = true
			C_Timer.After(REFRESH_DELAY, function()
				retrying = false
				RefreshIfShown()
			end)
		end
		return
	end
	-- A name still loading sorts first, and its entry moves when it arrives (each arrival refreshes
	-- the grid: Toys.lua, Spells.lua, Items.lua). Timed when tracing: a search can read thousands of
	-- tooltips (Search.lua).
	-- A macro deleted or emptied while ticked under In a Macro is unticked first, and the reset button
	-- then shows whether that left a tab's filters as they start.
	local dropped = false
	for name, f in pairs(filters) do
		dropped = ns.DropUnlistedMacros(name, f) or dropped
	end
	if dropped then
		grid.filterButton:ValidateResetState()
	end
	local started = ns.IsTracing() and debugprofilestop()
	local sections = ns.GridSections(filters, grid.search:GetText())
	local took = started and debugprofilestop() - started
	local shown = PanelTemplates_GetSelectedTab(grid)
	for i, section in ipairs(sections) do
		listed[i] = #section.keys
		grid.Tabs[i]:SetText(("%s (%d)"):format(SECTIONS[i].title, #section.keys))
		PanelTemplates_TabResize(grid.Tabs[i], grid.tabPadding)
	end
	-- The counts change the labels, so the tabs are fitted after every resize (FitTabs).
	FitTabs(grid)
	rows = ns.GridRows(sections[shown], layout.columns)
	listedKeys = sections[shown].keys
	if selecting then
		-- A search or filter hides entries, and an item used up or a toy unlearned can't be selected: they
		-- leave the selection, so the selection's menu holds only what the tab lists.
		local isListed = {}
		for _, key in ipairs(listedKeys) do
			isListed[key] = true
		end
		for key in pairs(selected) do
			if not isListed[key] or not ns.IsEntryOwned(key) then
				selected[key] = nil
				ns.Trace("[grid] deselected %s: not listed or not owned", key)
			end
		end
		UpdateSelectButtons()
	end
	-- The built-in macros aren't counted: what they hold is what's starred, which has its star.
	inMacro = {}
	for _, m in ipairs(ns.GetMacros()) do
		if not m.builtin then
			for key in pairs(ns.MacroEntries(m)) do
				inMacro[key] = true
			end
		end
	end
	ShowFrom(first)
	-- One snap position per first row, from the visible share (ScrollController.lua:105-116,
	-- ScrollUtil.lua:187-191).
	local bar = grid.scrollBar
	bar:SetVisibleExtentPercentage(1 / maxFirst)
	bar:SetPanExtentPercentage(maxFirst > 1 and WHEEL_ROWS / (maxFirst - 1) or 0)
	bar:SetScrollPercentage(ScrollPosition(), ScrollBoxConstants.NoScrollInterpolation)
	ns.Trace("[grid] refresh, %s, showing %s, top row %d of %d, listed in %.1f ms", Counts(), SECTIONS[shown].name,
		first, #rows, took or 0)
end

-- A search or filter change: only the grid shows it; back to the top.
local function ChangedList()
	first = 1
	RefreshIfShown()
end

-- A tab: its section, from the top. Not in combat, when nothing moves the grid's buttons (see Buttons).
local SetSelecting

local function ShowSection(index)
	if InCombatLockdown() then
		ns.Trace("[grid] %s tab: not in combat", SECTIONS[index].name)
		return
	end
	-- The selection is the tab's: its keys aren't listed on another.
	SetSelecting(false)
	PanelTemplates_SetTab(grid, index)
	ns.Trace("[grid] showing %s", SECTIONS[index].name)
	-- At once, not in the redraw, which can wait for a mouse button (Refresh): the filter button's
	-- reset button shows whether this tab's filters are the defaults, checked again as filters
	-- changed outside the menu are (Blizzard_Menu/11_0_0_MenuImplementationGuide.lua:230).
	grid.filterButton:ValidateResetState()
	ChangedList()
end

ns.RegisterView("grid", function()
	return grid ~= nil and grid:IsVisible()
end, Refresh, REFRESH_DELAY)

-- The Toy Box's buttons redraw cooldowns on SPELL_UPDATE_COOLDOWN only (CollectionsSpellButton_OnShow,
-- Blizzard_CollectionTemplates.lua); an item's cooldown also has its own event
-- (ContainerDocumentation.lua). Also in combat (see Buttons).
local function UpdateCooldowns()
	if not grid or not grid:IsVisible() then
		return
	end
	for _, button in ipairs(grid.buttons) do
		if button:IsShown() then
			ns.UpdateEntryCooldown(button.cooldown, button.entry)
		end
	end
end
ns.RegisterEvent("SPELL_UPDATE_COOLDOWN", UpdateCooldowns)
ns.RegisterEvent("BAG_UPDATE_COOLDOWN", UpdateCooldowns)

-- The mount ridden or the pet that's out changed: the Mount Journal redraws its list and the mount
-- it marks on it, whatever its argument (Blizzard_MountCollection.lua:140, 353-357, 414); the Pet
-- Journal on "CRITTER" (Blizzard_PetCollection.lua:98, 271-275). What's listed doesn't change, so
-- only the buttons in view are redrawn, at once: their marks, and which of a look's pets a click
-- summons (one that isn't out). Going through ns.Changed rebuilt the whole list after its wait,
-- which made the mark lag (seen in play). In combat, or with a mouse button held, the marks change
-- at once (they're textures, which aren't protected) and the rest waits: Refresh for the button's
-- release, combat's end for its redraw.
ns.RegisterEvent("COMPANION_UPDATE", function(companionType)
	ns.Trace("[grid] COMPANION_UPDATE %s", tostring(companionType))
	if not grid or not grid:IsVisible() then
		return
	end
	if InCombatLockdown() or IsMouseButtonDown() then
		for _, button in ipairs(grid.buttons) do
			if button:IsShown() and button.entry then
				button.active:SetShown(not selecting and ns.IsEntryActive(button.entry))
			end
		end
		if not InCombatLockdown() then
			Refresh()
		end
		return
	end
	ShowFrom(first)
end)

------------------------------------------------------------------------------------------
-- Select mode.

-- Out of combat the buttons are redrawn at once, hidden or not, so their actions come back (or go):
-- a grid left without them would have none if next shown in combat, when redraws wait.
function SetSelecting(on)
	if selecting == on then
		return
	end
	selecting = on
	selected = {}
	ns.Trace("[grid] select mode %s", on and "on" or "off")
	if grid then
		UpdateSelectButtons()
		if not InCombatLockdown() then
			ShowFrom(first)
		end
	end
end

local function ToggleSelected(button)
	local key = button.entry
	selected[key] = not selected[key] or nil
	ns.Trace("[grid] %s %s", selected[key] and "selected" or "deselected", key)
	ShowSelected(button)
	UpdateSelectButtons()
end

-- Select All adds what the tab shown lists that the player owns; Deselect All clears.
local function SelectAll()
	if next(selected) then
		selected = {}
		ns.Trace("[grid] deselected all")
	else
		local count = 0
		for _, key in ipairs(listedKeys) do
			if ns.IsEntryOwned(key) then
				selected[key] = true
				count = count + 1
			end
		end
		ns.Trace("[grid] selected all %d listed", count)
	end
	for _, button in ipairs(grid.buttons) do
		ShowSelected(button)
	end
	UpdateSelectButtons()
end

-- The selected keys as an array, in the order the tab lists them.
local function SelectedKeys()
	local keys = {}
	for _, key in ipairs(listedKeys) do
		if selected[key] then
			keys[#keys + 1] = key
		end
	end
	return keys
end

------------------------------------------------------------------------------------------
-- List view: the grid as rows of icon and name, on every tab, for the session. Switched only out of
-- combat, when the grid's buttons can be laid out again (see Buttons); the entry at the top of the
-- view stays in the top row.

-- inCombat is given, not read from InCombatLockdown: PLAYER_REGEN_DISABLED is handled while addon code
-- can still do what combat forbids (CLAUDE.md, WoW constraints), before the lockdown begins.
local function UpdateListToggle(inCombat)
	local toggle = grid.listToggle
	toggle.icon:SetTexture(layout == LIST and SHOW_ICONS_ICON or SHOW_NAMES_ICON)
	toggle.icon:SetDesaturated(inCombat)
end

local function SetListView(on)
	local new = on and LIST or ICONS
	if new == layout or InCombatLockdown() then
		return
	end
	local topEntry = (first - 1) * layout.columns + 1
	layout = new
	first = math.floor((topEntry - 1) / layout.columns) + 1
	ns.Trace("[grid] %s view", layout.name)
	for _, button in ipairs(grid.buttons) do
		ApplyLayout(button)
	end
	UpdateListToggle(false)
	Refresh()
end

-- Where the Pet Journal and Appearances put their help button, in the window's title bar, in that
-- button's ring (MainHelpPlateButton, Blizzard_HelpPlate.xml:236-290; Blizzard_Wardrobe.xml:188-190).
-- Its picture shows what a click does, as the panel arrow's (Panel.lua).
local function CreateListToggle(frame)
	local toggle = CreateFrame("Button", "ClickyListToggle", frame)
	toggle:SetSize(64, 64)
	toggle:SetHitRectInsets(20, 20, 20, 20)
	toggle:SetFrameLevel(510)
	toggle:SetPoint("TOPLEFT", CollectionsJournal, "TOPLEFT", 43, 19)
	toggle.icon = toggle:CreateTexture(nil, "BACKGROUND")
	toggle.icon:SetSize(24, 24)
	toggle.icon:SetPoint("CENTER")
	local mask = toggle:CreateMaskTexture()
	mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE",
		"CLAMPTOBLACKADDITIVE")
	mask:SetAllPoints(toggle.icon)
	toggle.icon:AddMaskTexture(mask)
	local ring = toggle:CreateTexture(nil, "BORDER")
	ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	ring:SetSize(64, 64)
	ring:SetPoint("CENTER", 12, -13)
	toggle:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
	local highlight = toggle:GetHighlightTexture()
	highlight:ClearAllPoints()
	highlight:SetSize(46, 46)
	highlight:SetPoint("CENTER", -1, 1)
	toggle:SetScript("OnClick", function(self)
		if InCombatLockdown() then
			ns.Trace("[grid] list toggle: not in combat")
			return
		end
		SetListView(layout ~= LIST)
		self:GetScript("OnEnter")(self)
	end)
	toggle:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(layout == LIST and "Show icons" or "Show names")
		if InCombatLockdown() then
			GameTooltip:AddLine("Can't switch in combat.", RED_FONT_COLOR:GetRGB())
		end
		GameTooltip:Show()
	end)
	toggle:SetScript("OnLeave", GameTooltip_Hide)
	return toggle
end

------------------------------------------------------------------------------------------
-- The filter menu of the tab shown: the Toy Box's, the Mount Journal's or the Pet Journal's
-- (GridFilters.lua).

-- The grid's frame is the filter button's parent. The menu reads it, not `grid`: SetupMenu builds the
-- menu at once, asking each checkbox whether it's ticked and whether the filters are the defaults
-- (DropdownButton.lua:240-247, 284-307; MenuTemplates.lua:924-927), while the grid is being built,
-- before `grid` is set. The frame has its tabs by then.
local function ShownName(frame)
	return SECTIONS[PanelTemplates_GetSelectedTab(frame)].name
end

local function SetUpFilters(filterButton)
	local frame = filterButton:GetParent()
	local function ShownFilters()
		return filters[ShownName(frame)]
	end
	-- Off as on the Toy Box's (Blizzard_ToyBox.xml:41; MenuTemplates.xml:74-75).
	filterButton.resizeToText = false
	filterButton:SetWidth(90)
	filterButton:SetIsDefaultCallback(function()
		return ns.GridFiltersAreDefault(ShownName(frame), ShownFilters())
	end)
	filterButton:SetDefaultCallback(function()
		local name = ShownName(frame)
		filters[name] = ns.DefaultGridFilters(name)
		ns.Trace("[grid] %s filters reset", name)
		ChangedList()
	end)
	filterButton:SetupMenu(function(_, rootDescription)
		ns.AddGridFilterMenu(ShownName(frame), ShownFilters(), rootDescription, ChangedList)
	end)
end

------------------------------------------------------------------------------------------
-- Building the grid.

local function CreateButton(board)
	local button = ns.CreateEntryButton(board, ICON_SIZE, nil, true)
	button:RegisterForDrag("LeftButton")
	-- The Toy Box's drag for a toy (Blizzard_ToyBox.lua, ToySpellButton_OnDrag); the others are
	-- picked up the same way, with their own calls (Entries.lua).
	button:SetScript("OnDragStart", function(self)
		ns.PickupEntry(self.entry)
	end)
	button:SetScript("PostClick", function(self, mouseButton)
		local key = self.entry
		local modified = IsShiftKeyDown() or IsControlKeyDown() or IsAltKeyDown()
		local click = GridClick(key, mouseButton, modified, IsModifiedClick("CHATLINK"), selecting,
			key ~= nil and selected[key] == true)
		if click == "toggle" then
			ToggleSelected(self)
		elseif click == "selectmenu" then
			ns.OpenSelectionMenu(self, SelectedKeys())
		elseif click == "menu" then
			ns.OpenEntryMenu(self, key)
		elseif click == "link" then
			local link = ns.EntryLink(key)
			if link then
				ChatFrameUtil.InsertLink(link)
			end
		elseif click == "unwrap" then
			ns.UnwrapEntry(key)
			Refresh() -- the next click on it uses it
		end
		ns.Trace("[grid] %s on %s: %s", mouseButton, key, click)
	end)
	-- Also UpdateTooltip, as in the Toy Box (Blizzard_ToyBox.lua:213-226): the NEW label follows the
	-- button's entry, which may have changed under the mouse. Hovering doesn't open a gift.
	local ShowTooltip = button:GetScript("OnEnter")
	local function OnEnter(self)
		-- A button emptied while the mouse is over it holds no entry.
		self.new:SetShown(self.entry ~= nil and ns.IsEntryWrapped(self.entry))
		ShowTooltip(self)
	end
	button:SetScript("OnEnter", OnEnter)
	button.UpdateTooltip = OnEnter
	-- Above the cooldown swipe.
	local marks = CreateFrame("Frame", nil, button)
	marks:SetAllPoints()
	marks:SetFrameLevel(button.cooldown:GetFrameLevel() + 1)
	-- The marks; ApplyLayout sizes and places them, and the selected mark's texture, for the view.
	button.selected = marks:CreateTexture(nil, "OVERLAY")
	button.selected:SetBlendMode("ADD")
	button.selected:Hide()
	button.check = marks:CreateTexture(nil, "OVERLAY")
	button.check:SetTexture(CHECK)
	button.star = marks:CreateTexture(nil, "OVERLAY")
	button.star:Hide()
	-- The Toy Box's label (Blizzard_CollectionTemplates.xml).
	button.new = marks:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	button.new:SetText(NEW_CAPS)
	button.new:SetShadowOffset(1, -1)
	-- List view's name (ShowName).
	button.name = marks:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	button.name:SetJustifyH("LEFT")
	button.name:SetWordWrap(false)
	ApplyLayout(button)
	return button
end

-- Built hidden and kept only when whole, so a failure leaves the Toy Box's own grid. Out of combat.
local function CreateGrid()
	for _, part in ipairs(TOY_BOX_PARTS) do
		if not ToyBox[part] then
			ns.Trace("[grid] not made: the Toy Box lacks its %s", part)
			return
		end
	end
	-- The icons frame's own template (Blizzard_ToyBox.xml:47): its border, background and shadows,
	-- which the tabs stand on, in its place (SharedCollectionTemplates.xml:56-60).
	local frame = CreateFrame("Frame", "ClickyGrid", ToyBox, "CollectionsBackgroundTemplate")
	frame:Hide()
	-- Its top corners hidden under the tabs, as Appearances hides its own (Blizzard_Wardrobe.lua:137-138).
	frame.BGCornerTopLeft:Hide()
	frame.BGCornerTopRight:Hide()

	-- The tabs, Blizzard's top tabs where the Appearances tab has its Items and Sets
	-- (Blizzard_Wardrobe.xml:198-216; WardrobeCollectionFrame fills the window as the Toy Box does),
	-- on the edge of the grid's frame. PanelTemplates_SetTab shows the selected one
	-- (SharedUIPanelTemplates.lua:369-400).
	frame.Tabs = {}
	-- More than the template's 20 in all, which looked cramped, and a fifth less than 20 more,
	-- which looked too wide with five tabs (seen in play); a tab's OnShow resizes it with its
	-- parent's tabPadding too (SharedUIPanelTemplates.lua:256-258, 405-413).
	frame.tabPadding = 16
	for i, section in ipairs(SECTIONS) do
		local tab = CreateFrame("Button", nil, frame, "PanelTopTabButtonTemplate")
		tab:SetID(i)
		tab:SetText(section.title)
		-- A tab resizes itself to its full label when shown and when the screen size changes
		-- (PanelTabButtonMixin, SharedUIPanelTemplates.lua:249-258), which would undo the fit; a hook
		-- runs after the tab's own script, so the tabs are fitted again after it.
		tab:HookScript("OnShow", function() FitTabs(frame) end)
		tab:HookScript("OnEvent", function() FitTabs(frame) end)
		tab:SetScript("OnClick", function()
			ShowSection(i)
		end)
		frame.Tabs[i] = tab
	end
	frame.Tabs[1]:SetPoint("TOPLEFT", ToyBox, "TOPLEFT", TABS_X, -28)
	-- As Appearances sets its own up (Blizzard_Wardrobe.lua:131-132): SetNumTabs anchors each after the
	-- one before, and SetTab keeps the selected one on the frame (SharedUIPanelTemplates.lua:369-376).
	-- Each session starts with the toys.
	PanelTemplates_SetNumTabs(frame, #frame.Tabs)
	PanelTemplates_SetTab(frame, 1)

	local board = CreateFrame("Frame", "ClickyGridBoard", frame)
	frame.board = board
	board:SetPoint("TOPLEFT", frame, "TOPLEFT", VIEW_X, -VIEW_Y)
	board:SetSize(VIEW_WIDTH, VIEW_HEIGHT)
	frame.buttons = {}
	for i = 1, ICONS.rows * ICONS.columns do -- more than list view uses
		frame.buttons[i] = CreateButton(board)
		ns.EmptyEntryButton(frame.buttons[i])
	end

	-- Driven as Blizzard drives a message frame's (InitScrollingMessageFrameWithScrollBar, ScrollUtil.lua).
	local scrollBar = CreateFrame("EventFrame", "ClickyGridScrollBar", frame, "MinimalScrollBar")
	frame.scrollBar = scrollBar
	scrollBar:SetPoint("TOPLEFT", board, "TOPRIGHT", 8, 0)
	scrollBar:SetPoint("BOTTOMLEFT", board, "BOTTOMRIGHT", 8, 0)
	scrollBar:Init(1, 0)
	scrollBar:EnableSnapToInterval()
	-- The annotations type a MinimalScrollBar as a plain EventFrame, not as the callback registry it is.
	---@diagnostic disable-next-line: param-type-mismatch
	scrollBar:RegisterCallback(BaseScrollBoxEvents.OnScroll, ScrollBar_OnScroll, frame)
	-- As a scroll frame's wheel (ScrollUtil.lua:261-263); not while a mouse button is held (see Refresh).
	frame:EnableMouseWheel(true)
	frame:SetScript("OnMouseWheel", function(_, delta)
		if not IsMouseButtonDown() then
			scrollBar:ScrollStepInDirection(-delta)
		end
	end)

	-- The search, for every tab, where the Toy Box's filter button is (Blizzard_ToyBox.xml:39-45),
	-- leaving the tabs room.
	frame.search = CreateFrame("EditBox", "ClickyGridSearch", frame, "SearchBoxTemplate")
	frame.search:SetSize(SEARCH_WIDTH, 20)
	frame.search:SetPoint("TOPRIGHT", ToyBox, "TOPRIGHT", -SEARCH_RIGHT, -35)
	frame.search:SetAutoFocus(false)
	frame.search:HookScript("OnTextChanged", function(self)
		ns.Trace("[grid] search %q", self:GetText())
		ChangedList()
	end)
	-- The filters, on the Toys, Mounts and Pets tabs, above the grid's top right, which is free with its
	-- corner hidden: 18 high (MenuTemplates.xml:67), centered between the edge and the first row's
	-- icons ((VIEW_Y - 18) / 2 = 21 from each; a star there comes within 8, centering on the stars
	-- looked high over the usual icon without one, seen in play); its right edge lines up with the
	-- scroll bar's, at the grid's right (693 - VIEW_X - VIEW_WIDTH - 16 = 54).
	frame.filterButton = CreateFrame("DropdownButton", "ClickyGridFilter", frame, "WowStyle1FilterDropdownTemplate")
	frame.filterButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -(693 - VIEW_X - VIEW_WIDTH - 16), -(VIEW_Y - 18) / 2)
	SetUpFilters(frame.filterButton)
	-- The Macros panel's arrow, right of the Filter button, in the room left to the window's edge.
	frame.panelToggle = ns.CreatePanelToggle(frame)
	frame.panelToggle:SetPoint("LEFT", frame.filterButton, "RIGHT", 4, 0)

	-- Select mode: on every tab, at the left of the Filter row, centered on it. A labelled minimal
	-- checkbox as AddonList's "Load out of date AddOns" (Blizzard_AddOnList/AddonList.xml:131-143).
	frame.selectButton = CreateFrame("CheckButton", "ClickySelect", frame, "MinimalCheckboxTemplate")
	frame.selectButton:SetPoint("LEFT", frame, "TOPLEFT", VIEW_X, -VIEW_Y / 2)
	-- The box is disabled in combat, but no Blizzard source shows a disabled button gets no clicks,
	-- and in combat the grid's buttons can't lose their actions: so a click then doesn't check it.
	frame.selectButton:SetScript("OnClick", function(self)
		if InCombatLockdown() then
			self:SetChecked(false)
			return
		end
		SetSelecting(self:GetChecked())
	end)
	local label = frame.selectButton:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	label:SetPoint("LEFT", 36, 0)
	label:SetText("Select Mode")
	frame.selectButton.label = label
	frame.selectAllButton = CreateFrame("Button", "ClickySelectAll", frame, "UIPanelButtonTemplate")
	frame.selectAllButton:SetSize(100, 20)
	frame.selectAllButton:SetPoint("LEFT", label, "RIGHT", 8, 0)
	frame.selectAllButton:SetScript("OnClick", SelectAll)
	frame.selectAllButton:Hide()
	frame.listToggle = CreateListToggle(frame)
	frame:HookScript("OnHide", function()
		SetSelecting(false)
	end)
	frame:SetScript("OnShow", Refresh)
	grid = frame
	UpdateListToggle(false)
	-- Drawn now, not only when shown: the Toy Box tab can first be shown in combat, when a redraw waits.
	Refresh()
	-- Hidden once: nothing in Blizzard's UI source shows these again.
	for _, part in ipairs(TOY_BOX_PARTS) do
		ToyBox[part]:Hide()
	end
	-- Toys (n) says it. Blizzard only sets its value (Blizzard_ToyBox.lua:445-448), so it stays
	-- hidden; a patch without it leaves nothing to hide.
	if ToyBox.progressBar then
		ToyBox.progressBar:Hide()
	end
	-- Else its wheel turns the hidden pages, with a sound (Blizzard_ToyBox.lua:20-22, 195-198).
	ToyBox:EnableMouseWheel(false)
	-- The window's title is its tab's: CollectionsJournal_UpdateSelectedTab sets it after showing the
	-- tab, then triggers CollectionsJournal.TabSet (Blizzard_Collections.lua:35-53), whose callbacks
	-- get their owner first (CallbackRegistry.lua:135). On the Toy Box tab, which Clicky's grid and
	-- panel fill, it says Clicky; another tab sets its own again.
	EventRegistry:RegisterCallback("CollectionsJournal.TabSet", function(_, journal, tab)
		if tab == COLLECTIONS_JOURNAL_TAB_INDEX_TOYS then
			journal:SetTitle(TITLE)
		end
	end, frame)
	if ToyBox:IsShown() then
		CollectionsJournal:SetTitle(TITLE)
	end
	frame:Show()
	ns.Trace("[grid] made")
end

local function CreateGridWhenAllowed()
	if InCombatLockdown() then
		waiting = true
		ns.Trace("[grid] waiting for combat to end")
		return
	end
	waiting = false
	CreateGrid()
end

-- The last moment to stop a thumb drag, an OnUpdate (ScrollBar.lua:296-299).
ns.RegisterEvent("PLAYER_REGEN_DISABLED", function()
	if grid then
		grid.selectButton:Disable()
		SetSelecting(false)
		UpdateListToggle(true)
		grid.scrollBar:SetScrollAllowed(false)
		grid.scrollBar:UnregisterUpdate()
		ns.Trace("[grid] scrolling off for combat")
	end
end)

ns.RegisterEvent("PLAYER_REGEN_ENABLED", function()
	if waiting then
		CreateGridWhenAllowed()
	elseif grid then
		grid.selectButton:Enable()
		UpdateListToggle(false)
		grid.scrollBar:SetScrollAllowed(true)
		ns.Trace("[grid] scrolling on")
		-- What combat held back (a hidden grid redraws on OnShow).
		ns.Changed()
	end
end)

-- The Collections window is load-on-demand.
EventUtil.ContinueOnAddOnLoaded("Blizzard_Collections", CreateGridWhenAllowed)

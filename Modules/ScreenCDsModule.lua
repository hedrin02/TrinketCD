---@type string, Addon
local addonName, addon = ...
local mini = addon.Core.Framework
local iconSlotContainer = addon.Core.IconSlotContainer
local config = addon.Config
local testModeActive = false
local paused = false
---@type Db
local db

local GCD_THRESHOLD = 1.5
local TICKER_INTERVAL = 0.1

local function CreateDuration(startTime, duration)
	local d = C_DurationUtil.CreateDuration()
	d:SetTimeFromStart(startTime, duration)
	return d
end

local glowTypes = { "Proc Glow", "Pixel Glow", "Autocast Shine", "Rotation Assist" }


---@class ScreenCDEntry
---@field SpellId number?
---@field ItemId number?
---@field Anchor table
---@field Container IconSlotContainer
---@field Options ScreenCDEntryOptions
---@field WasOnCooldown boolean
---@field WasBuffActive boolean
---@field LastStartTime number
---@field LastDuration number
---@field LastAuraInstanceID number?

local liveEntries = {} ---@type ScreenCDEntry[]
local eventsFrame
local tickerElapsed = 0

---@class ScreenCDsModule : IModule
local M = {}
addon.Modules.ScreenCDsModule = M
M.GlowTypes = glowTypes

M.CombatSafe = true

local function GetOptions()
	return db and db.Modules.ScreenCDsModule
end

---------------------------------------------------------------------------
-- Helpers per entry type
---------------------------------------------------------------------------

local function GetEntryTexture(opts)
	local t = opts.Type or "spell"
	if t == "item" then
		local itemId = opts.ItemId
		if not itemId then return nil end
		return C_Item.GetItemIconByID(itemId)
	else
		local spellId = opts.SpellId
		if not spellId then return nil end
		return C_Spell.GetSpellTexture(spellId)
	end
end

local function GetEntryName(opts)
	local t = opts.Type or "spell"
	if t == "item" then
		local itemId = opts.ItemId
		if not itemId then return "Unknown Item" end
		local name = C_Item.GetItemNameByID(itemId)
		if not name then
			local itemName = GetItemInfo(itemId)
			name = itemName
		end
		return name or ("Item #" .. itemId)
	else
		local spellId = opts.SpellId
		if not spellId then return "Unknown Spell" end
		return C_Spell.GetSpellName(spellId) or ("Spell #" .. spellId)
	end
end

M.GetEntryTexture = GetEntryTexture
M.GetEntryName = GetEntryName

---------------------------------------------------------------------------
-- Trinket auto-detect
---------------------------------------------------------------------------

local TRINKET_SLOTS = { 13, 14 }

local function MakeDefaultEntry(entryType, id)
	local e = {
		Type = entryType,
		Point = "CENTER", RelativeTo = "UIParent", RelativePoint = "CENTER",
		Offset = { X = 0, Y = 0 },
		Size = 40, Glow = false, GlowType = "Proc Glow",
		ReverseCooldown = true,
		Sound = { Enabled = false, File = "Sonar.ogg", Channel = "Master" },
	}
	if entryType == "item" then e.ItemId = id else e.SpellId = id end
	return e
end

function M:DetectTrinkets()
	local options = GetOptions()
	if not options then return {} end
	local entries = options.Entries or {}
	local added = {}

	for _, slotId in ipairs(TRINKET_SLOTS) do
		local itemId = GetInventoryItemID("player", slotId)
		if itemId then
			local spellName = GetItemSpell(itemId)
			if spellName then
				local found = false
				for _, e in ipairs(entries) do
					if e.Type == "item" and e.ItemId == itemId then
						found = true
						break
					end
				end
				if not found then
					local newEntry = MakeDefaultEntry("item", itemId)
					entries[#entries + 1] = newEntry
					added[#added + 1] = itemId
				end
			end
		end
	end

	options.Entries = entries
	return added
end

---------------------------------------------------------------------------
-- Sound
---------------------------------------------------------------------------

local function PlayEntrySound(entryOpts)
	if not entryOpts.Sound or not entryOpts.Sound.Enabled then
		return
	end
	local soundFileName = entryOpts.Sound.File or "Sonar.ogg"
	PlaySoundFile(config.MediaLocation .. soundFileName, entryOpts.Sound.Channel or "Master")
end

---------------------------------------------------------------------------
-- Update functions per type
-- Each caches previous state; SetSlot is only called when state changes.
---------------------------------------------------------------------------

local function UpdateSpellIcon(entry)
	local opts = entry.Options
	local spellId = opts.SpellId
	if not spellId then
		entry.Anchor:Hide()
		return
	end

	local cdInfo = C_Spell.GetSpellCooldown(spellId)
	local startTime = cdInfo and cdInfo.startTime or 0
	local duration  = cdInfo and cdInfo.duration  or 0
	local onCooldown = startTime > 0 and duration > GCD_THRESHOLD

	if entry.WasOnCooldown and not onCooldown then
		PlayEntrySound(opts)
	end
	entry.WasOnCooldown = onCooldown

	if opts.ShowOnlyWhenAvailable and onCooldown then
		entry.Container:ResetAllSlots()
		entry.Anchor:Hide()
		entry.LastStartTime = 0
		entry.LastDuration  = 0
		return
	end

	entry.Anchor:Show()

	if startTime == entry.LastStartTime and duration == entry.LastDuration then
		return
	end
	entry.LastStartTime = startTime
	entry.LastDuration  = duration

	local texture = C_Spell.GetSpellTexture(spellId)
	if not texture then return end

	local durationObject = nil
	if onCooldown then
		durationObject = CreateDuration(startTime, duration)
	end

	entry.Container:SetSlot(1, {
		Texture = texture,
		DurationObject = durationObject,
		Alpha = 1,
		Glow = opts.Glow and not onCooldown,
		GlowType = opts.GlowType,
		ReverseCooldown = opts.ReverseCooldown,
		FontScale = db.FontScale,
		SpellId = spellId,
	})
end

local function UpdateItemIcon(entry)
	local opts = entry.Options
	local itemId = opts.ItemId
	if not itemId then
		entry.Anchor:Hide()
		return
	end

	local startTime, duration = GetItemCooldown(itemId)
	if not startTime then startTime, duration = 0, 0 end
	local onCooldown = startTime > 0 and duration > GCD_THRESHOLD

	if entry.WasOnCooldown and not onCooldown then
		PlayEntrySound(opts)
	end
	entry.WasOnCooldown = onCooldown

	if opts.ShowOnlyWhenAvailable and onCooldown then
		entry.Container:ResetAllSlots()
		entry.Anchor:Hide()
		entry.LastStartTime = 0
		entry.LastDuration  = 0
		return
	end

	entry.Anchor:Show()

	if startTime == entry.LastStartTime and duration == entry.LastDuration then
		return
	end
	entry.LastStartTime = startTime
	entry.LastDuration  = duration

	local texture = C_Item.GetItemIconByID(itemId)
	if not texture then return end

	local durationObject = nil
	if onCooldown then
		durationObject = CreateDuration(startTime, duration)
	end

	entry.Container:SetSlot(1, {
		Texture = texture,
		DurationObject = durationObject,
		Alpha = 1,
		Glow = opts.Glow and not onCooldown,
		GlowType = opts.GlowType,
		ReverseCooldown = opts.ReverseCooldown,
		FontScale = db.FontScale,
	})
end

local function FindPlayerAura(spellId)
	if C_UnitAuras.GetUnitAuras then
		local helpfulAuras = C_UnitAuras.GetUnitAuras("player", "HELPFUL")
		for _, auraData in ipairs(helpfulAuras) do
			if auraData.spellId == spellId then return auraData end
		end
		local harmfulAuras = C_UnitAuras.GetUnitAuras("player", "HARMFUL")
		for _, auraData in ipairs(harmfulAuras) do
			if auraData.spellId == spellId then return auraData end
		end
	elseif C_UnitAuras.GetPlayerAuraBySpellID then
		return C_UnitAuras.GetPlayerAuraBySpellID(spellId)
	end
	return nil
end

local function UpdateBuffIcon(entry)
	local opts = entry.Options
	local spellId = opts.SpellId
	if not spellId then
		entry.Anchor:Hide()
		return
	end

	local texture = C_Spell.GetSpellTexture(spellId)
	if not texture then
		entry.Anchor:Hide()
		return
	end

	local aura = FindPlayerAura(spellId)
	local buffActive = aura ~= nil and aura.auraInstanceID ~= nil

	if entry.WasBuffActive and not buffActive then
		PlayEntrySound(opts)
	end
	entry.WasBuffActive = buffActive

	if buffActive then
		entry.Anchor:Show()

		local instanceID = aura.auraInstanceID
		if instanceID == entry.LastAuraInstanceID then
			return
		end
		entry.LastAuraInstanceID = instanceID
		entry.LastStartTime = -1

		local durationInfo = C_UnitAuras.GetAuraDuration("player", instanceID)

		entry.Container:SetSlot(1, {
			Texture = aura.icon or texture,
			DurationObject = durationInfo,
			Alpha = 1,
			Glow = opts.Glow,
			GlowType = opts.GlowType,
			ReverseCooldown = opts.ReverseCooldown,
			FontScale = db.FontScale,
			SpellId = spellId,
		})
		return
	end

	entry.LastAuraInstanceID = nil

	local cdInfo = C_Spell.GetSpellCooldown(spellId)
	local startTime = cdInfo and cdInfo.startTime or 0
	local duration  = cdInfo and cdInfo.duration  or 0
	local onCooldown = startTime > 0 and duration > GCD_THRESHOLD

	if not onCooldown then
		entry.Anchor:Show()
		if entry.LastStartTime == 0 and entry.LastDuration == 0 then
			return
		end
		entry.LastStartTime = 0
		entry.LastDuration  = 0
		entry.Container:SetSlot(1, {
			Texture = texture,
			DurationObject = nil,
			Alpha = 1,
			Glow = opts.Glow,
			GlowType = opts.GlowType,
			ReverseCooldown = opts.ReverseCooldown,
			FontScale = db.FontScale,
			SpellId = spellId,
		})
		return
	end

	if opts.ShowOnlyWhenAvailable then
		entry.Container:ResetAllSlots()
		entry.Anchor:Hide()
		entry.LastStartTime = 0
		entry.LastDuration  = 0
		return
	end

	entry.Anchor:Show()

	if startTime == entry.LastStartTime and duration == entry.LastDuration then
		return
	end
	entry.LastStartTime = startTime
	entry.LastDuration  = duration

	entry.Container:SetSlot(1, {
		Texture = texture,
		DurationObject = CreateDuration(startTime, duration),
		Alpha = 1,
		Glow = false,
		GlowType = opts.GlowType,
		ReverseCooldown = opts.ReverseCooldown,
		FontScale = db.FontScale,
		SpellId = spellId,
	})
end

---------------------------------------------------------------------------
-- Unified update
---------------------------------------------------------------------------

local function UpdateIcon(entry)
	if paused then return end

	local entryType = entry.Options.Type or "spell"
	if entryType == "buff" then
		UpdateBuffIcon(entry)
	elseif entryType == "item" then
		UpdateItemIcon(entry)
	else
		UpdateSpellIcon(entry)
	end
end

local function UpdateAllIcons()
	for _, entry in ipairs(liveEntries) do
		local ok, err = pcall(UpdateIcon, entry)
		if not ok and DevTool then
			DevTool:AddData(err, "ScreenCDs UpdateIcon error")
		end
	end
end

local function ShowTestIcons(entry)
	local opts = entry.Options
	local texture = GetEntryTexture(opts)
	if texture then
		entry.Container:SetSlot(1, {
			Texture = texture,
			DurationObject = CreateDuration(GetTime(), 30),
			Alpha = 1,
			Glow = opts.Glow,
			GlowType = opts.GlowType,
			ReverseCooldown = opts.ReverseCooldown,
			FontScale = db.FontScale,
			SpellId = opts.SpellId,
		})
	end
end

---------------------------------------------------------------------------
-- Positioning / dragging
---------------------------------------------------------------------------

local function PositionEntry(entry)
	local opts = entry.Options
	local off = opts.Offset or { X = 0, Y = 0 }
	entry.Anchor:ClearAllPoints()
	entry.Anchor:SetPoint(
		opts.Point or "CENTER",
		_G[opts.RelativeTo] or UIParent,
		opts.RelativePoint or "CENTER",
		off.X or 0,
		off.Y or 0
	)
end

local function SaveAnchorPosition(anchor)
	for _, e in ipairs(liveEntries) do
		if e.Anchor == anchor then
			local point, relativeTo, relativePoint, x, y = anchor:GetPoint()
			e.Options.Point = point
			e.Options.RelativePoint = relativePoint
			e.Options.RelativeTo = (relativeTo and relativeTo:GetName()) or "UIParent"
			if not e.Options.Offset then e.Options.Offset = {} end
			e.Options.Offset.X = x
			e.Options.Offset.Y = y
			break
		end
	end
end

local function ForwardDrag(frame, anchor, draggable)
	frame:EnableMouse(draggable)
	if draggable then
		frame:RegisterForDrag("LeftButton")
		frame:SetScript("OnDragStart", function()
			anchor:StartMoving()
		end)
		frame:SetScript("OnDragStop", function()
			anchor:StopMovingOrSizing()
			SaveAnchorPosition(anchor)
		end)
	else
		frame:RegisterForDrag()
		frame:SetScript("OnDragStart", nil)
		frame:SetScript("OnDragStop", nil)
	end
end

local function ApplyDraggable(entry, draggable)
	local anchor = entry.Anchor
	anchor:EnableMouse(draggable)
	anchor:SetMovable(draggable)

	ForwardDrag(entry.Container.Frame, anchor, draggable)

	for _, slot in ipairs(entry.Container.Slots) do
		if slot.Frame then
			ForwardDrag(slot.Frame, anchor, draggable)
		end
		if slot.Container then
			ForwardDrag(slot.Container.Frame, anchor, draggable)
			if slot.Container.Cooldown then
				ForwardDrag(slot.Container.Cooldown, anchor, draggable)
			end
		end
	end
end

---------------------------------------------------------------------------
-- Live entry management
---------------------------------------------------------------------------

local function CreateLiveEntry(entryOptions, index)
	if (entryOptions.Type or "spell") == "item" and entryOptions.ItemId then
		if C_Item.RequestLoadItemDataByID then
			C_Item.RequestLoadItemDataByID(entryOptions.ItemId)
		end
	end

	local anchor = CreateFrame("Frame", addonName .. "ScreenCD" .. index, UIParent)
	anchor:SetClampedToScreen(true)
	anchor:EnableMouse(false)
	anchor:SetMovable(false)
	anchor:RegisterForDrag("LeftButton")
	anchor:SetIgnoreParentScale(true)
	anchor:SetScript("OnDragStart", function(self) self:StartMoving() end)
	anchor:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		SaveAnchorPosition(self)
	end)

	local iconSize = tonumber(entryOptions.Size) or 40
	anchor:SetSize(iconSize, iconSize)
	local off = entryOptions.Offset or { X = 0, Y = 0 }
	anchor:SetPoint(
		entryOptions.Point or "CENTER",
		_G[entryOptions.RelativeTo] or UIParent,
		entryOptions.RelativePoint or "CENTER",
		off.X or 0,
		off.Y or 0
	)

	local container = iconSlotContainer:New(anchor, 1, iconSize)
	container.Frame:SetPoint("CENTER", anchor, "CENTER", 0, 0)
	container.Frame:Show()

	return {
		SpellId = entryOptions.SpellId,
		ItemId = entryOptions.ItemId,
		Anchor = anchor,
		Container = container,
		Options = entryOptions,
		WasOnCooldown = false,
		WasBuffActive = false,
		LastStartTime = 0,
		LastDuration = 0,
		LastAuraInstanceID = nil,
	}
end

local function HideAllEntries()
	for _, entry in ipairs(liveEntries) do
		entry.Container:ResetAllSlots()
		entry.Anchor:Hide()
	end
end

local function RebuildLiveEntries()
	HideAllEntries()

	local options = GetOptions()
	if not options then return end

	local dbEntries = options.Entries or {}

	for i, entryOpts in ipairs(dbEntries) do
		local existing = liveEntries[i]
		if existing then
			existing.SpellId = entryOpts.SpellId
			existing.ItemId = entryOpts.ItemId
			existing.Options = entryOpts
		else
			liveEntries[i] = CreateLiveEntry(entryOpts, i)
		end
	end

	for i = #dbEntries + 1, #liveEntries do
		liveEntries[i].Container:ResetAllSlots()
		liveEntries[i].Anchor:Hide()
	end
end

---------------------------------------------------------------------------
-- Module API
---------------------------------------------------------------------------

local function Pause()  paused = true  end
local function Resume() paused = false end

function M:StartTesting()
	testModeActive = true
	Pause()
	M:Refresh()
end

function M:StopTesting()
	testModeActive = false
	Resume()
	for _, entry in ipairs(liveEntries) do
		entry.Container:ResetAllSlots()
	end
	M:Refresh()
end

function M:Refresh()
	local options = GetOptions()
	if not options then return end

	if not options.Enabled or not options.Enabled.Always then
		HideAllEntries()
		return
	end

	local dbEntries = options.Entries or {}

	if #liveEntries < #dbEntries then
		RebuildLiveEntries()
	end

	local unlocked = options.Unlocked or false
	local draggable = testModeActive or unlocked

	for i = 1, #dbEntries do
		local entry = liveEntries[i]
		if entry then
			entry.SpellId = dbEntries[i].SpellId
			entry.ItemId = dbEntries[i].ItemId
			entry.Options = dbEntries[i]

			local iconSize = tonumber(entry.Options.Size) or 40
			entry.Container:SetIconSize(iconSize)
			entry.Anchor:SetSize(iconSize, iconSize)
			PositionEntry(entry)

			entry.LastStartTime = -1
			entry.LastDuration  = -1
			entry.LastAuraInstanceID = nil

			if testModeActive then
				entry.Anchor:Show()
				ShowTestIcons(entry)
			else
				pcall(UpdateIcon, entry)
			end

			ApplyDraggable(entry, draggable)
		end
	end

	for i = #dbEntries + 1, #liveEntries do
		local entry = liveEntries[i]
		if entry then
			entry.Container:ResetAllSlots()
			entry.Anchor:Hide()
		end
	end
end

function M:Init()
	db = mini:GetSavedVars()

	local options = GetOptions()
	if not options then return end

	local dbEntries = options.Entries or {}
	for i, entryOpts in ipairs(dbEntries) do
		liveEntries[i] = CreateLiveEntry(entryOpts, i)
	end

	eventsFrame = CreateFrame("Frame")

	eventsFrame:RegisterUnitEvent("UNIT_AURA", "player")
	eventsFrame:SetScript("OnEvent", function(_, event, unit, updateInfo)
		if testModeActive or paused then return end
		for _, entry in ipairs(liveEntries) do
			if (entry.Options.Type or "spell") == "buff" then
				entry.LastAuraInstanceID = nil
				pcall(UpdateIcon, entry)
			end
		end
	end)

	eventsFrame:SetScript("OnUpdate", function(self, elapsed)
		if testModeActive or paused then return end
		tickerElapsed = tickerElapsed + elapsed
		if tickerElapsed < TICKER_INTERVAL then return end
		tickerElapsed = 0
		UpdateAllIcons()
	end)

	M:Refresh()
end

---@class ScreenCDsModule
---@field Init fun(self: ScreenCDsModule)
---@field Refresh fun(self: ScreenCDsModule)
---@field StartTesting fun(self: ScreenCDsModule)
---@field StopTesting fun(self: ScreenCDsModule)
---@field DetectTrinkets fun(self: ScreenCDsModule): number[]
---@field GlowTypes string[]
---@field GetEntryTexture fun(opts: table): string?
---@field GetEntryName fun(opts: table): string

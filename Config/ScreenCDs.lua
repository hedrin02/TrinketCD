---@type string, Addon
local _, addon = ...
local mini = addon.Core.Framework
local L = addon.L
local verticalSpacing = mini.VerticalSpacing
local config = addon.Config
local screenCDsModule = addon.Modules.ScreenCDsModule

---@class ScreenCDsConfig
local M = {}
config.ScreenCDs = M

local spellListFrame
local spellEntryFrames = {}

local HEADER_H = 32
local SLIDER_W = 160
local DDL_W    = 160
local INDENT   = 16
local ROW_H    = 30
local GAP      = 6

local typeDisplayNames = {
	spell = L["Spell Cooldown"],
	item  = L["Item Cooldown"],
	buff  = L["Buff"],
}

local typeColors = {
	spell = { 0.55, 0.75, 0.95 },
	item  = { 0.85, 0.65, 0.35 },
	buff  = { 0.45, 0.85, 0.45 },
}

local function EnsureSound(ef)
	if not ef._entry.Sound then
		ef._entry.Sound = { Enabled = false, File = "Sonar.ogg", Channel = "Master" }
	end
end

---------------------------------------------------------------------------
-- Collapsible entry frame
---------------------------------------------------------------------------

local RebuildSpellList -- forward decl

local function CreateEntryFrame(parent, index)
	local ef = CreateFrame("Frame", nil, parent)
	ef:SetPoint("LEFT", parent, "LEFT", 0, 0)
	ef:SetPoint("RIGHT", parent, "RIGHT", 0, 0)

	ef._entry = nil
	ef._expanded = false

	---------------------------------------------------------------------------
	-- Header bar (always visible)
	---------------------------------------------------------------------------
	ef.Header = CreateFrame("Button", nil, ef, "BackdropTemplate")
	ef.Header:SetHeight(HEADER_H)
	ef.Header:SetPoint("TOPLEFT",  ef, "TOPLEFT",  0, 0)
	ef.Header:SetPoint("TOPRIGHT", ef, "TOPRIGHT", 0, 0)
	ef.Header:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
	ef.Header:SetBackdropColor(0.12, 0.12, 0.12, 0.85)

	local headerHL = ef.Header:CreateTexture(nil, "HIGHLIGHT")
	headerHL:SetAllPoints()
	headerHL:SetColorTexture(1, 1, 1, 0.04)

	ef.Arrow = ef.Header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	ef.Arrow:SetPoint("LEFT", ef.Header, "LEFT", 8, 0)
	ef.Arrow:SetText("|cffaaaaaa\226\150\182|r") -- right-pointing triangle

	ef.Icon = ef.Header:CreateTexture(nil, "ARTWORK")
	ef.Icon:SetSize(20, 20)
	ef.Icon:SetPoint("LEFT", ef.Arrow, "RIGHT", 10, 0)
	ef.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	ef.TypeBadge = ef.Header:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	ef.TypeBadge:SetPoint("LEFT", ef.Icon, "RIGHT", 12, 0)

	ef.Name = ef.Header:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	ef.Name:SetPoint("LEFT", ef.TypeBadge, "RIGHT", 10, 0)
	ef.Name:SetJustifyH("LEFT")

	ef.Delete = CreateFrame("Button", nil, ef.Header, "UIPanelButtonTemplate")
	ef.Delete:SetSize(54, 18)
	ef.Delete:SetPoint("RIGHT", ef.Header, "RIGHT", -8, 0)
	ef.Delete:SetText(L["Remove"])
	ef.Delete:SetScript("OnEnter", function() end) -- prevent header highlight on button hover

	---------------------------------------------------------------------------
	-- Settings body (shown when expanded)
	---------------------------------------------------------------------------
	ef.Body = CreateFrame("Frame", nil, ef, "BackdropTemplate")
	ef.Body:SetPoint("TOPLEFT",  ef.Header, "BOTTOMLEFT",  0, 0)
	ef.Body:SetPoint("TOPRIGHT", ef.Header, "BOTTOMRIGHT", 0, 0)
	ef.Body:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
	ef.Body:SetBackdropColor(0.08, 0.08, 0.08, 0.65)
	ef.Body:Hide()

	local bodyPad = 8
	local rowY = -bodyPad

	-- Icon Size
	ef.SizeSlider = mini:Slider({
		Parent = ef.Body, LabelText = L["Icon Size"],
		Min = 16, Max = 120, Step = 1, Width = SLIDER_W,
		GetValue = function() return ef._entry and ef._entry.Size or 40 end,
		SetValue = function(v)
			if not ef._entry then return end
			local nv = mini:ClampInt(v, 16, 120, 40)
			if ef._entry.Size ~= nv then ef._entry.Size = nv; config:Apply() end
		end,
	})
	ef.SizeSlider.Slider:SetPoint("TOPLEFT", ef.Body, "TOPLEFT", INDENT, rowY)

	-- Reverse swipe
	rowY = rowY - ROW_H - verticalSpacing
	ef.ReverseChk = mini:Checkbox({
		Parent = ef.Body, LabelText = L["Reverse swipe"],
		GetValue = function() return ef._entry and ef._entry.ReverseCooldown or false end,
		SetValue = function(v) if not ef._entry then return end; ef._entry.ReverseCooldown = v; config:Apply() end,
	})
	ef.ReverseChk:SetPoint("TOPLEFT", ef.Body, "TOPLEFT", INDENT, rowY)

	-- Show only when available (off cooldown)
	rowY = rowY - ROW_H
	ef.AvailableChk = mini:Checkbox({
		Parent = ef.Body,
		LabelText = L["Show only when available"],
		Tooltip = L["Only show this icon when the spell/item is off cooldown and ready to use."],
		GetValue = function()
			return ef._entry and ef._entry.ShowOnlyWhenAvailable or false
		end,
		SetValue = function(v)
			if not ef._entry then return end
			ef._entry.ShowOnlyWhenAvailable = v
			config:Apply()
			RefreshEntryWidgets(ef)
		end,
	})
	ef.AvailableChk:SetPoint("TOPLEFT", ef.Body, "TOPLEFT", INDENT, rowY)

	-- Glow
	rowY = rowY - ROW_H
	ef.GlowChk = mini:Checkbox({
		Parent = ef.Body, LabelText = L["Glow when ready"],
		GetValue = function() return ef._entry and ef._entry.Glow or false end,
		SetValue = function(v) if not ef._entry then return end; ef._entry.Glow = v; config:Apply() end,
	})
	ef.GlowChk:SetPoint("TOPLEFT", ef.Body, "TOPLEFT", INDENT, rowY)

	-- Glow Type (spaced further right)
	ef.GlowTypeLbl = ef.Body:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	ef.GlowTypeLbl:SetText(L["Glow Type"])
	ef.GlowTypeLbl:SetPoint("LEFT", ef.GlowChk, "RIGHT", 120, 0)

	ef.GlowTypeDdl = mini:Dropdown({
		Parent = ef.Body, Items = screenCDsModule.GlowTypes, Width = DDL_W,
		GetValue = function() return ef._entry and ef._entry.GlowType or "Proc Glow" end,
		SetValue = function(v) if not ef._entry then return end; ef._entry.GlowType = v; config:Apply() end,
	})
	ef.GlowTypeDdl:SetPoint("LEFT", ef.GlowTypeLbl, "RIGHT", 8, 0)
	ef.GlowTypeDdl:SetWidth(DDL_W)

	-- Sound
	rowY = rowY - ROW_H
	ef.SoundChk = mini:Checkbox({
		Parent = ef.Body, LabelText = L["Play sound when ready"],
		GetValue = function() return ef._entry and ef._entry.Sound and ef._entry.Sound.Enabled or false end,
		SetValue = function(v)
			if not ef._entry then return end
			EnsureSound(ef)
			ef._entry.Sound.Enabled = v
			if v then
				PlaySoundFile(config.MediaLocation .. (ef._entry.Sound.File or "Sonar.ogg"), ef._entry.Sound.Channel or "Master")
			end
			config:Apply()
		end,
	})
	ef.SoundChk:SetPoint("TOPLEFT", ef.Body, "TOPLEFT", INDENT, rowY)

	-- Sound file (spaced further right)
	ef.SoundLbl = ef.Body:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	ef.SoundLbl:SetText(L["Sound"])
	ef.SoundLbl:SetPoint("LEFT", ef.SoundChk, "RIGHT", 120, 0)

	ef.SoundDdl = mini:Dropdown({
		Parent = ef.Body, Items = config.SoundFiles, Width = DDL_W,
		GetValue = function() return ef._entry and ef._entry.Sound and ef._entry.Sound.File or "Sonar.ogg" end,
		SetValue = function(v)
			if not ef._entry then return end
			EnsureSound(ef)
			ef._entry.Sound.File = v
			PlaySoundFile(config.MediaLocation .. v, ef._entry.Sound.Channel or "Master")
			config:Apply()
		end,
		GetText = function(v) return v:gsub("%.ogg$", "") end,
	})
	ef.SoundDdl:SetPoint("LEFT", ef.SoundLbl, "RIGHT", 8, 0)
	ef.SoundDdl:SetWidth(DDL_W)

	rowY = rowY - ROW_H
	ef._bodyHeight = math.abs(rowY) + bodyPad

	ef.Body:SetHeight(ef._bodyHeight)

	---------------------------------------------------------------------------
	-- Bottom border accent
	---------------------------------------------------------------------------
	ef.BottomLine = ef:CreateTexture(nil, "OVERLAY")
	ef.BottomLine:SetHeight(1)
	ef.BottomLine:SetColorTexture(0.2, 0.2, 0.2, 0.5)
	ef.BottomLine:SetPoint("BOTTOMLEFT",  ef, "BOTTOMLEFT",  0, 0)
	ef.BottomLine:SetPoint("BOTTOMRIGHT", ef, "BOTTOMRIGHT", 0, 0)

	---------------------------------------------------------------------------
	-- Expand/collapse toggle
	---------------------------------------------------------------------------
	local function UpdateHeight()
		if ef._expanded then
			ef:SetHeight(HEADER_H + ef._bodyHeight)
			ef.Body:Show()
			ef.Arrow:SetText("|cffcccccc\226\150\188|r") -- down-pointing triangle
		else
			ef:SetHeight(HEADER_H)
			ef.Body:Hide()
			ef.Arrow:SetText("|cffaaaaaa\226\150\182|r") -- right-pointing triangle
		end
		if RebuildSpellList then RebuildSpellList() end
	end

	ef.Header:SetScript("OnClick", function()
		ef._expanded = not ef._expanded
		UpdateHeight()
	end)

	ef.UpdateHeight = UpdateHeight

	spellEntryFrames[index] = ef
	return ef
end

---------------------------------------------------------------------------
-- Refresh helpers
---------------------------------------------------------------------------

local function RefreshEntryWidgets(ef)
	local widgets = {
		ef.SizeSlider and ef.SizeSlider.Slider, ef.GlowChk, ef.ReverseChk,
		ef.SoundChk, ef.AvailableChk, ef.GlowTypeDdl, ef.SoundDdl,
	}
	for _, w in ipairs(widgets) do
		if w and w.MiniRefresh then w:MiniRefresh() end
	end

	local isBuff = ef._entry and (ef._entry.Type == "buff")
	if ef.AvailableChk then
		if isBuff then ef.AvailableChk:Hide() else ef.AvailableChk:Show() end
	end
end

RebuildSpellList = function()
	if not spellListFrame then return end

	local db = mini:GetSavedVars()
	local options = db.Modules.ScreenCDsModule
	local entries = options.Entries or {}

	for _, ef in ipairs(spellEntryFrames) do
		ef._entry = nil; ef:Hide()
	end

	local y = 0

	for i, entry in ipairs(entries) do
		local ef = spellEntryFrames[i] or CreateEntryFrame(spellListFrame, i)
		ef._entry = entry

		-- Set height based on collapsed/expanded state
		if ef._expanded then
			ef:SetHeight(HEADER_H + ef._bodyHeight)
			ef.Body:Show()
			ef.Arrow:SetText("|cffcccccc\226\150\188|r")
		else
			ef:SetHeight(HEADER_H)
			ef.Body:Hide()
			ef.Arrow:SetText("|cffaaaaaa\226\150\182|r")
		end

		ef:ClearAllPoints()
		ef:SetPoint("TOPLEFT", spellListFrame, "TOPLEFT", 0, y)
		ef:SetPoint("RIGHT", spellListFrame, "RIGHT", 0, 0)

		-- Header
		local texture = screenCDsModule.GetEntryTexture(entry)
		local name = screenCDsModule.GetEntryName(entry)
		local entryType = entry.Type or "spell"
		local typeName = typeDisplayNames[entryType] or entryType
		local tc = typeColors[entryType] or { 0.6, 0.6, 0.6 }
		local idStr = entryType == "item" and tostring(entry.ItemId or 0) or tostring(entry.SpellId or 0)

		ef.Icon:SetTexture(texture)
		ef.TypeBadge:SetText(string.format("|cff%02x%02x%02x[%s]|r", tc[1]*255, tc[2]*255, tc[3]*255, typeName))
		ef.Name:SetText(name .. "  |cff666666#" .. idStr .. "|r")

		ef.Delete:SetScript("OnClick", function()
			table.remove(entries, i)
			RebuildSpellList()
			config:Apply()
		end)

		RefreshEntryWidgets(ef)
		ef:Show()
		y = y - ef:GetHeight() - GAP
	end

	spellListFrame:SetHeight(math.max(1, math.abs(y)))
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------

function M:Build(panel)
	local db = mini:GetSavedVars()
	local options = db.Modules.ScreenCDsModule

	-- Global toggles
	local enabledChk = mini:Checkbox({
		Parent = panel, LabelText = L["Enabled"],
		Tooltip = L["Whether to enable or disable this module."],
		GetValue = function() return options.Enabled.Always end,
		SetValue = function(v) options.Enabled.Always = v; config:Apply() end,
	})
	enabledChk:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)

	local unlockChk = mini:Checkbox({
		Parent = panel, LabelText = L["Unlocked"],
		Tooltip = L["When unlocked, icons can be dragged to reposition them."],
		GetValue = function() return options.Unlocked end,
		SetValue = function(v) options.Unlocked = v; config:Apply() end,
	})
	unlockChk:SetPoint("LEFT", enabledChk, "RIGHT", 100, 0)

	-- Auto-detect trinkets
	local detectBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	detectBtn:SetSize(160, 24)
	detectBtn:SetPoint("TOPLEFT", enabledChk, "BOTTOMLEFT", 0, -verticalSpacing * 2)
	detectBtn:SetText(L["Detect Trinkets"])
	detectBtn:SetScript("OnClick", function()
		local added = screenCDsModule:DetectTrinkets()
		if #added > 0 then
			RebuildSpellList()
			config:Apply()
		else
			mini:Notify(L["No new on-use trinkets found."])
		end
	end)

	local detectHint = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	detectHint:SetTextColor(0.6, 0.6, 0.6)
	detectHint:SetText(L["Scans equipped trinkets for on-use effects."])
	detectHint:SetPoint("LEFT", detectBtn, "RIGHT", 10, 0)

	-- Tracked list
	local listDivider = mini:Divider({ Parent = panel, Text = L["Tracked"] })
	listDivider:SetPoint("LEFT", panel, "LEFT")
	listDivider:SetPoint("RIGHT", panel, "RIGHT")
	listDivider:SetPoint("TOP", detectBtn, "BOTTOM", 0, -verticalSpacing * 2)

	spellListFrame = CreateFrame("Frame", nil, panel)
	spellListFrame:SetPoint("TOPLEFT", listDivider, "BOTTOMLEFT", 0, -verticalSpacing)
	spellListFrame:SetPoint("RIGHT", panel, "RIGHT", 0, 0)
	spellListFrame:SetHeight(1)

	RebuildSpellList()
end

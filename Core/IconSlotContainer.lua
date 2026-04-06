---@type string, Addon
local addonName, addon = ...
local LCG = LibStub and LibStub("LibCustomGlow-1.0", true)
local cachedDb = nil

local function UpdateCooldownFontSize(cd, iconSize, fontScale)
	if not cd or not iconSize then return end
	fontScale = fontScale or 1.0
	local fontSize = math.floor(iconSize * 0.4 * fontScale)
	if not cd._FontString then
		for i = 1, cd:GetNumRegions() do
			local region = select(i, cd:GetRegions())
			if region and region:GetObjectType() == "FontString" then
				cd._FontString = region
				break
			end
		end
	end
	local fs = cd._FontString
	if fs then
		local font, _, flags = fs:GetFont()
		if font then fs:SetFont(font, fontSize, flags) end
	end
end
local frameIdCounter = 0
local function NextFrameName(frameType)
	frameIdCounter = frameIdCounter + 1
	return "TrinketCD_" .. frameType .. "_" .. frameIdCounter
end

---@class IconSlotContainer
local M = {}
M.__index = M

addon.Core.IconSlotContainer = M

local function GetDb()
	if not cachedDb then
		local mini = addon.Core.Framework
		if mini and mini.GetSavedVars then
			cachedDb = mini:GetSavedVars()
		end
	end

	return cachedDb
end

local function CreateLayer(parentFrame, level, iconSize, noBorder)
	local f = CreateFrame("Frame", NextFrameName("Layer"), parentFrame)
	f:SetAllPoints()

	if level then
		f:SetFrameLevel(level)
	end

	local icon = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	icon:SetAllPoints()

	local cd = CreateFrame("Cooldown", NextFrameName("Cooldown"), f, "CooldownFrameTemplate")
	cd:SetAllPoints()
	cd:SetDrawEdge(false)
	cd:SetDrawBling(false)
	cd:SetHideCountdownNumbers(false)
	cd:SetSwipeColor(0, 0, 0, 0.8)

	local border
	if not noBorder then
		border = f:CreateTexture(nil, "OVERLAY")
		border:SetPoint("TOPLEFT", f, "TOPLEFT", -1, 1)
		border:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 1, -1)
		border:SetTexture("Interface\\Buttons\\UI-Debuff-Overlays")
		border:SetTexCoord(0.296875, 0.5703125, 0, 0.515625)
		border:Hide()
	end

	if iconSize then
		cd.DesiredIconSize = iconSize
		cd.FontScale = 1.0
		UpdateCooldownFontSize(cd, iconSize, cd.FontScale)
	end

	return { Frame = f, Border = border, Icon = icon, Cooldown = cd }
end

local function EnsureContainer(slot, iconSize, noBorder)
	if slot.Container then
		return slot.Container
	end

	local slotLevel = slot.Frame:GetFrameLevel() or 0
	slot.Container = CreateLayer(slot.Frame, slotLevel + 1, iconSize, noBorder)

	return slot.Container
end

local function ApplyAlpha(target, alpha)
	if type(alpha) == "number" then
		target:SetAlpha(alpha)
	else
		target:SetAlphaFromBoolean(alpha)
	end
end

local function EnsureFlipbookGlow(parent)
	if parent._FlipbookGlow then
		return parent._FlipbookGlow
	end

	local cg = CreateFrame("Frame", NextFrameName("FlipbookGlow"), parent)
	cg:SetFrameLevel(parent:GetFrameLevel() + 5)

	cg.Texture = cg:CreateTexture(nil, "OVERLAY")
	cg.Texture:SetTexture("Interface\\AddOns\\" .. addonName .. "\\Textures\\FlipbookWhite.tga")
	cg.Texture:SetAllPoints()
	cg.Texture:SetBlendMode("ADD")

	cg.Anim = cg:CreateAnimationGroup()
	cg.Anim:SetLooping("REPEAT")
	local flip = cg.Anim:CreateAnimation("FlipBook")
	flip:SetChildKey("Texture")
	flip:SetFlipBookRows(6)
	flip:SetFlipBookColumns(5)
	flip:SetFlipBookFrames(30)
	flip:SetDuration(1.0)
	cg.Anim:Play()

	parent:HookScript("OnSizeChanged", function(self, width)
		if self._FlipbookGlow then
			local padding = width / 3
			self._FlipbookGlow:SetPoint("TOPLEFT", self, "TOPLEFT", -padding, padding)
			self._FlipbookGlow:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", padding, -padding)
		end
	end)

	local width = parent:GetWidth()
	local initPadding = (width and width > 0) and (width / 3) or 9
	cg:SetPoint("TOPLEFT", parent, "TOPLEFT", -initPadding, initPadding)
	cg:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", initPadding, -initPadding)

	cg:Hide()
	parent._FlipbookGlow = cg
	return cg
end

local function ClearLayerData(layer, glowFrame)
	if not layer then
		return
	end
	layer.Icon:SetTexture(nil)
	layer.Cooldown:Clear()
	if LCG then
		if glowFrame._ProcGlow and LCG.ProcGlow_Stop then
			LCG.ProcGlow_Stop(glowFrame)
		end
		if glowFrame._PixelGlow and LCG.PixelGlow_Stop then
			LCG.PixelGlow_Stop(glowFrame)
		end
		if glowFrame._AutoCastGlow and LCG.AutoCastGlow_Stop then
			LCG.AutoCastGlow_Stop(glowFrame)
		end
	end
	if glowFrame._FlipbookGlow then
		glowFrame._FlipbookGlow:Hide()
	end
end

local function UpdateGlow(layerFrame, options)
	local db = GetDb()
	local glowType = options.GlowType or (db and db.GlowType) or "Proc Glow"

	if options.Glow then
		local hasProcGlow = layerFrame._ProcGlow ~= nil
		local hasPixelGlow = layerFrame._PixelGlow ~= nil
		local hasAutoCastGlow = layerFrame._AutoCastGlow ~= nil
		local hasCustomGlow = layerFrame._FlipbookGlow ~= nil

		local colorChanged = false
		local newColorKey = nil

		if options.Color then
			newColorKey = string.format(
				"%.2f_%.2f_%.2f_%.2f",
				options.Color.r or 1,
				options.Color.g or 1,
				options.Color.b or 1,
				options.Color.a or 1
			)
		end

		if not newColorKey or not issecretvalue(newColorKey) then
			if layerFrame._GlowColorKey ~= newColorKey then
				colorChanged = true
				layerFrame._GlowColorKey = newColorKey
			end
		elseif newColorKey and issecretvalue(newColorKey) then
			colorChanged = true
		end

		local needsGlow = false
		if glowType == "Proc Glow" and (not hasProcGlow or colorChanged) then
			needsGlow = true
			if hasPixelGlow and LCG.PixelGlow_Stop then LCG.PixelGlow_Stop(layerFrame) end
			if hasAutoCastGlow and LCG.AutoCastGlow_Stop then LCG.AutoCastGlow_Stop(layerFrame) end
			if hasProcGlow and colorChanged and LCG.ProcGlow_Stop then LCG.ProcGlow_Stop(layerFrame) end
			if hasCustomGlow then layerFrame._FlipbookGlow:Hide() end
		elseif glowType == "Pixel Glow" and (not hasPixelGlow or colorChanged) then
			needsGlow = true
			if hasProcGlow and LCG.ProcGlow_Stop then LCG.ProcGlow_Stop(layerFrame) end
			if hasAutoCastGlow and LCG.AutoCastGlow_Stop then LCG.AutoCastGlow_Stop(layerFrame) end
			if hasPixelGlow and colorChanged and LCG.PixelGlow_Stop then LCG.PixelGlow_Stop(layerFrame) end
			if hasCustomGlow then layerFrame._FlipbookGlow:Hide() end
		elseif glowType == "Autocast Shine" and (not hasAutoCastGlow or colorChanged) then
			needsGlow = true
			if hasProcGlow and LCG.ProcGlow_Stop then LCG.ProcGlow_Stop(layerFrame) end
			if hasPixelGlow and LCG.PixelGlow_Stop then LCG.PixelGlow_Stop(layerFrame) end
			if hasAutoCastGlow and colorChanged and LCG.AutoCastGlow_Stop then LCG.AutoCastGlow_Stop(layerFrame) end
			if hasCustomGlow then layerFrame._FlipbookGlow:Hide() end
		elseif glowType == "Rotation Assist" and (not hasCustomGlow or colorChanged or not layerFrame._FlipbookGlow:IsShown()) then
			needsGlow = true
			if hasProcGlow and LCG.ProcGlow_Stop then LCG.ProcGlow_Stop(layerFrame) end
			if hasPixelGlow and LCG.PixelGlow_Stop then LCG.PixelGlow_Stop(layerFrame) end
			if hasAutoCastGlow and LCG.AutoCastGlow_Stop then LCG.AutoCastGlow_Stop(layerFrame) end
		end

		if needsGlow then
			local glowColor = options.Color and { options.Color.r, options.Color.g, options.Color.b, options.Color.a } or nil

			if glowType == "Pixel Glow" and LCG and LCG.PixelGlow_Start then
				LCG.PixelGlow_Start(layerFrame, glowColor)
			elseif glowType == "Autocast Shine" and LCG and LCG.AutoCastGlow_Start then
				LCG.AutoCastGlow_Start(layerFrame, glowColor)
			elseif glowType == "Rotation Assist" then
				local cg = EnsureFlipbookGlow(layerFrame)
				if options.Color then
					cg.Texture:SetVertexColor(options.Color.r or 1, options.Color.g or 1, options.Color.b or 1, options.Color.a or 1)
				else
					cg.Texture:SetVertexColor(1, 1, 1, 1)
				end
				cg:Show()
			else
				if LCG and LCG.ProcGlow_Start then
					LCG.ProcGlow_Start(layerFrame, { startAnim = false, color = glowColor })
				end
			end
		end

		local alpha = options.Alpha
		if glowType == "Proc Glow" and layerFrame._ProcGlow then
			ApplyAlpha(layerFrame._ProcGlow, alpha)
		elseif glowType == "Pixel Glow" and layerFrame._PixelGlow then
			ApplyAlpha(layerFrame._PixelGlow, alpha)
		elseif glowType == "Autocast Shine" and layerFrame._AutoCastGlow then
			ApplyAlpha(layerFrame._AutoCastGlow, alpha)
		elseif glowType == "Rotation Assist" and layerFrame._FlipbookGlow then
			ApplyAlpha(layerFrame._FlipbookGlow, alpha)
		end

	else
		if layerFrame._ProcGlow and LCG and LCG.ProcGlow_Stop then LCG.ProcGlow_Stop(layerFrame) end
		if layerFrame._PixelGlow and LCG and LCG.PixelGlow_Stop then LCG.PixelGlow_Stop(layerFrame) end
		if layerFrame._AutoCastGlow and LCG and LCG.AutoCastGlow_Stop then LCG.AutoCastGlow_Stop(layerFrame) end
		if layerFrame._FlipbookGlow then layerFrame._FlipbookGlow:Hide() end
		layerFrame._GlowColorKey = nil
	end
end

---@param parent table
---@param count number
---@param size number
---@return IconSlotContainer
function M:New(parent, count, size)
	local instance = setmetatable({}, M)

	count = count or 3
	size = size or 20

	instance.Frame = CreateFrame("Frame", NextFrameName("Container"), parent)
	instance.Frame:SetIgnoreParentScale(true)
	instance.Frame:SetIgnoreParentAlpha(true)
	instance.Slots = {}
	instance.Count = 0
	instance.Size = size
	instance.NoBorder = noBorder or false

	instance:SetCount(count)

	return instance
end

function M:Layout()
	local usedCount = 0
	for i = 1, self.Count do
		if self.Slots[i] and self.Slots[i].IsUsed then
			usedCount = usedCount + 1
		end
	end

	if usedCount == 0 then
		self.Frame:SetSize(self.Size, self.Size)
		for i = 1, self.Count do
			local slot = self.Slots[i]
			if slot then slot.Frame:Hide() end
		end
		return
	end

	self.Frame:SetSize(self.Size, self.Size)
	self.Frame:SetAlpha(1)

	local displayIndex = 0
	for i = 1, self.Count do
		local slot = self.Slots[i]
		if slot and slot.IsUsed then
			displayIndex = displayIndex + 1
			slot.Frame:ClearAllPoints()
			slot.Frame:SetPoint("CENTER", self.Frame, "CENTER", 0, 0)
			slot.Frame:SetSize(self.Size, self.Size)
			slot.Frame:Show()
		elseif slot then
			slot.Frame:Hide()
		end
	end
end

---@param newSize number
function M:SetIconSize(newSize)
	newSize = tonumber(newSize)
	if not newSize or newSize <= 0 then return end
	if self.Size == newSize then return end

	self.Size = newSize

	for i = 1, self.Count do
		local slot = self.Slots[i]
		if slot and slot.Frame then
			slot.Frame:SetSize(self.Size, self.Size)

			local layer = slot.Container
			if layer and layer.Cooldown then
				layer.Cooldown.DesiredIconSize = self.Size
				local fontScale = layer.Cooldown.FontScale or 1.0
				UpdateCooldownFontSize(layer.Cooldown, self.Size, fontScale)
			end
		end
	end

	self:Layout()
end

---@param newCount number
function M:SetCount(newCount)
	newCount = math.max(0, newCount or 0)
	if newCount == self.Count then return end

	if newCount < self.Count then
		for i = newCount + 1, #self.Slots do
			local slot = self.Slots[i]
			if slot then
				slot.IsUsed = false
				self:ClearSlot(i)
				slot.Frame:Hide()
			end
		end
	end

	self.Count = newCount

	for i = #self.Slots + 1, newCount do
		local slotFrame = CreateFrame("Frame", NextFrameName("Slot"), self.Frame)
		slotFrame:SetSize(self.Size, self.Size)
		slotFrame:EnableMouse(false)

		self.Slots[i] = {
			Frame = slotFrame,
			Container = nil,
			IsUsed = false,
		}
	end

	self:Layout()
end

---@param slotIndex number
---@param options IconLayerOptions
function M:SetSlot(slotIndex, options)
	if slotIndex < 1 or slotIndex > self.Count then return end
	if not options.Texture then return end

	local slot = self.Slots[slotIndex]
	if not slot then return end

	if not slot.IsUsed then
		slot.IsUsed = true
		self:Layout()
	end

	slot.SpellId = options.SpellId
	if options.SpellId then
		if not slot.MouseEnabled then
			slot.MouseEnabled = true
			slot.Frame:EnableMouse(true)
			slot.Frame:SetScript("OnEnter", function(f)
				if slot.SpellId then
					GameTooltip:SetOwner(f, "ANCHOR_RIGHT")
					GameTooltip:SetSpellByID(slot.SpellId)
					GameTooltip:Show()
				end
			end)
			slot.Frame:SetScript("OnLeave", function()
				GameTooltip:Hide()
			end)
		end
	elseif slot.MouseEnabled then
		slot.MouseEnabled = false
		slot.Frame:EnableMouse(false)
		slot.Frame:SetScript("OnEnter", nil)
		slot.Frame:SetScript("OnLeave", nil)
	end

	local layer = EnsureContainer(slot, self.Size, self.NoBorder)

	local db = GetDb()
	layer.Icon:SetTexture(options.Texture)
	layer.Cooldown:SetReverse(options.ReverseCooldown)
	if options.DurationObject then
		layer.Cooldown:SetCooldownFromDurationObject(options.DurationObject)
		layer.Cooldown:SetDrawSwipe(not (db and db.DisableSwipe))
	else
		layer.Cooldown:Clear()
		layer.Cooldown:SetDrawSwipe(false)
	end

	ApplyAlpha(layer.Frame, options.Alpha)

	if options.Color and layer.Border then
		layer.Border:SetVertexColor(options.Color.r or 1, options.Color.g or 1, options.Color.b or 1, options.Color.a or 1)
		layer.Border:Show()
	elseif layer.Border then
		layer.Border:Hide()
	end

	if options.FontScale then
		layer.Cooldown.FontScale = options.FontScale
		UpdateCooldownFontSize(layer.Cooldown, self.Size, options.FontScale)
	end

	UpdateGlow(layer.Frame, options)
end

---@param slotIndex number
function M:ClearSlot(slotIndex)
	if slotIndex < 1 or slotIndex > #self.Slots then return end

	local slot = self.Slots[slotIndex]
	if not slot or not slot.Container then return end

	slot.SpellId = nil
	ClearLayerData(slot.Container, slot.Container.Frame)
end

function M:ResetAllSlots()
	local needsLayout = false
	for i = 1, self.Count do
		local slot = self.Slots[i]
		if slot and slot.IsUsed then
			slot.IsUsed = false
			self:ClearSlot(i)
			needsLayout = true
		end
	end
	if needsLayout then
		self:Layout()
	end
end

---@class IconLayerOptions
---@field Texture string
---@field DurationObject table?
---@field Alpha number|boolean?
---@field Glow boolean?
---@field GlowType string?
---@field ReverseCooldown boolean?
---@field Color table?
---@field FontScale number?
---@field SpellId number?

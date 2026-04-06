---@type string, Addon
local addonName, addon = ...
local dbMigrator = addon.Config.Migrator
local mini = addon.Core.Framework
local L = addon.L
local M = addon.Config

M.MediaLocation = "Interface\\AddOns\\" .. addonName .. "\\Media\\"

M.SoundFiles = {
	"AirHorn.ogg",
	"AlertToastWarm.ogg",
	"BubblePop.ogg",
	"CinematicHit.ogg",
	"Error.ogg",
	"Notification18.ogg",
	"Notification38.ogg",
	"Sonar.ogg",
	"SuddenShock.ogg",
	"WatchOut.ogg",
	"WhooshSwing.ogg",
}

function M:Apply()
	if InCombatLockdown() then
		mini:Notify(L["Can't apply settings during combat."])
		return
	end

	addon:Refresh()
end

function M:Init()
	dbMigrator:GetAndUpgradeDb()

	local redirectPanel = CreateFrame("Frame")
	redirectPanel.name = "TrinketCD"

	local category = mini:AddCategory(redirectPanel)

	if category then
		local redirectMsg = redirectPanel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		redirectMsg:SetPoint("TOPLEFT", 16, -16)
		redirectMsg:SetText(L["Use /trinketcd or /tcd to open the TrinketCD config window."])

		local redirectBtn = CreateFrame("Button", nil, redirectPanel, "UIPanelButtonTemplate")
		redirectBtn:SetSize(200, 26)
		redirectBtn:SetPoint("TOPLEFT", redirectMsg, "BOTTOMLEFT", 0, -12)
		redirectBtn:SetText(L["Open Settings"])
		redirectBtn:SetScript("OnClick", function()
			M.Window:Show()
		end)
	end

	local version = C_AddOns.GetAddOnMetadata(addonName, "Version")
	local windowWidth = 1000
	local windowHeight = 600

	local window = mini:CreateStandaloneWindow({
		Name = addonName .. "ConfigFrame",
		Title = "TrinketCD",
		Subtitle = version,
		Width = windowWidth,
		Height = windowHeight,
	})

	M.Window = window

	local windowPreviouslyHidden = true
	window:HookScript("OnHide", function()
		windowPreviouslyHidden = true
	end)
	window:HookScript("OnShow", function(w)
		if windowPreviouslyHidden then
			windowPreviouslyHidden = false
			w:ClearAllPoints()
			w:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
		end
	end)

	local testBtn = CreateFrame("Button", nil, window.TitleBar, "UIPanelButtonTemplate")
	testBtn:SetSize(80, 22)
	testBtn:SetPoint("RIGHT", window.CloseButton, "LEFT", -8, 0)
	testBtn:SetText(L["Test"])
	testBtn:SetScript("OnClick", function()
		addon:ToggleTest()
	end)

	local contentPadding = 12
	local windowInset = 2 + contentPadding * 2 + 8
	local contentWidth = windowWidth - windowInset

	local body = window.Content

	local scrollFrame = CreateFrame("ScrollFrame", nil, body)
	scrollFrame:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -4)
	scrollFrame:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -14, 10)
	scrollFrame:EnableMouseWheel(true)
	scrollFrame:SetScript("OnMouseWheel", function(sf, delta)
		local step = 40
		local cur = sf:GetVerticalScroll()
		local maxScroll = sf:GetVerticalScrollRange()
		sf:SetVerticalScroll(delta > 0 and math.max(cur - step, 0) or math.min(cur + step, maxScroll))
	end)

	local scrollChild = CreateFrame("Frame", nil, scrollFrame)
	scrollChild:SetSize(contentWidth, 100)
	scrollFrame:SetScrollChild(scrollChild)

	local scrollBar = CreateFrame("Slider", nil, body, "BackdropTemplate")
	scrollBar:SetWidth(10)
	scrollBar:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, -6)
	scrollBar:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 12)
	scrollBar:SetMinMaxValues(0, 1)
	scrollBar:SetValue(0)
	scrollBar:SetObeyStepOnDrag(true)
	scrollBar:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	scrollBar:SetBackdropColor(0.10, 0.10, 0.10, 0.6)
	scrollBar:SetBackdropBorderColor(0.25, 0.25, 0.25, 0.8)

	local thumb = scrollBar:CreateTexture(nil, "OVERLAY")
	thumb:SetColorTexture(0.55, 0.55, 0.55, 0.85)
	scrollBar:SetThumbTexture(thumb)

	local function UpdateScrollBar()
		local frameH = scrollFrame:GetHeight()
		local childH = scrollChild:GetHeight()
		if frameH == 0 then return end
		local maxScroll = math.max(0, childH - frameH)
		if maxScroll > 0.5 then
			scrollBar:Show()
			scrollBar:SetMinMaxValues(0, maxScroll)
			scrollBar:SetValue(math.min(scrollFrame:GetVerticalScroll(), maxScroll))
			thumb:SetHeight(math.max(20, scrollBar:GetHeight() * (frameH / childH)))
		else
			scrollBar:Hide()
		end
	end

	scrollBar:SetScript("OnValueChanged", function(_, val)
		scrollFrame:SetVerticalScroll(val)
	end)
	scrollFrame:SetScript("OnScrollRangeChanged", function()
		UpdateScrollBar()
	end)
	scrollFrame:HookScript("OnMouseWheel", function()
		scrollBar:SetValue(scrollFrame:GetVerticalScroll())
	end)
	scrollBar:Hide()

	body:HookScript("OnShow", function()
		local top = scrollChild:GetTop()
		if not top then return end
		local minBottom = top
		for _, child in ipairs({ scrollChild:GetChildren() }) do
			local b = child:GetBottom()
			if b and b < minBottom then minBottom = b end
		end
		local needed = math.ceil(top - minBottom) + 20
		scrollChild:SetHeight(math.max(needed, scrollFrame:GetHeight()))
		UpdateScrollBar()
	end)

	M.ScreenCDs:Build(scrollChild)

	SLASH_TRINKETCD1 = "/trinketcd"
	SLASH_TRINKETCD2 = "/tcd"

	SlashCmdList.TRINKETCD = function(msg)
		msg = msg and msg:lower():match("^%s*(.-)%s*$") or ""

		if msg == "test" then
			addon:ToggleTest()
			return
		end

		window:Toggle()
	end
end

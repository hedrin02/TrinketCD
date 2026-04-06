---@type string, Addon
local _, addon = ...
local mini = addon.Core.Framework
local config = addon.Config
local screenCDs = addon.Modules.ScreenCDsModule
local eventsFrame
local pendingRefresh = false
local testActive = false

local function OnEvent(_, event)
	if event == "PLAYER_REGEN_DISABLED" then
		if testActive then
			testActive = false
			screenCDs:StopTesting()
			addon:Refresh()
		end
	elseif event == "PLAYER_REGEN_ENABLED" then
		if pendingRefresh then
			pendingRefresh = false
			addon:Refresh()
		end
	elseif event == "PLAYER_ENTERING_WORLD" then
		addon:Refresh()
	end
end

local function OnAddonLoaded()
	config:Init()
	screenCDs:Init()

	eventsFrame = CreateFrame("Frame")
	eventsFrame:SetScript("OnEvent", OnEvent)
	eventsFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
	eventsFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
	eventsFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
end

function addon:Refresh()
	local inCombat = InCombatLockdown()
	if inCombat then
		pendingRefresh = true
	end
	if not inCombat or screenCDs.CombatSafe then
		screenCDs:Refresh()
	end
end

function addon:ToggleTest()
	if testActive then
		testActive = false
		screenCDs:StopTesting()
	else
		testActive = true
		screenCDs:StartTesting()
	end
	addon:Refresh()
end

mini:WaitForAddonLoad(OnAddonLoaded)

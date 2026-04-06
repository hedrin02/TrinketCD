---@type string, Addon
local _, addon = ...
local mini = addon.Core.Framework

---@class Db
local dbDefaults = {
	Version = 1,
	GlowType = "Proc Glow",
	FontScale = 1.0,
	Modules = {
		---@class ScreenCDsModuleOptions
		ScreenCDsModule = {
			Enabled = {
				Always = true,
			},
			Unlocked = false,
			---@type ScreenCDEntryOptions[]
			Entries = {},
		},
	},
}

---@class DbMigrator
local M = {}
addon.Config.Migrator = M

local function SaveOpaqueCaches(vars)
	local scdModule = vars.Modules and vars.Modules.ScreenCDsModule
	return {
		_ScdEntries = scdModule and mini:CopyValueOrTable(scdModule.Entries) or {},
	}
end

local function RestoreOpaqueCaches(vars, saved)
	local scdModule = vars.Modules and vars.Modules.ScreenCDsModule
	if scdModule then
		scdModule.Entries = saved._ScdEntries or {}
	end
end

---@return Db
function M:GetAndUpgradeDb()
	if TrinketCDDB == nil then
		return mini:GetSavedVars(dbDefaults)
	end

	local vars = mini:GetSavedVars()

	if (vars.Version or 0) ~= dbDefaults.Version then
		return M:ResetToFactory()
	end

	local caches = SaveOpaqueCaches(vars)
	mini:CleanTable(vars, dbDefaults, true, true)
	RestoreOpaqueCaches(vars, caches)

	return vars
end

---@return Db
function M:ResetToFactory()
	return mini:ResetSavedVars(dbDefaults)
end

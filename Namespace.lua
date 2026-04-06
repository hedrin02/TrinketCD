local _, addon = ...
addon.L = setmetatable({}, { __index = function(_, k) return k end })
addon.Core = {}
addon.Modules = {}
addon.Config = {}

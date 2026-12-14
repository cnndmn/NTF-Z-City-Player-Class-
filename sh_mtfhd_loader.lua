-- SPDX-License-Identifier: AGPL-3.0-only
-- This file is part of MTF Nu-7 Hammer Down; see the LICENSE file in the repository root.

--[[=====================================================================
	MTF HD - mount entry point: a Z-City addon (not standalone)
	----------------------------------------------------------------------
	Requires: zcity base (3657285193), zcity content (3657294321)
	Models / weapons / equipment are not handled here; see the interface section of lua/mtfhd/sh_mtfhd.lua.
	----------------------------------------------------------------------
	Client timing: autorun runs before the client connects, and the module files only arrive via AddCSLuaFile,
	so poll until the files are present, then include them once (avoids silent failure / double registration).
=====================================================================]]

MTFHD = MTFHD or {}

local REQUIRED_ADDONS = {
	-- marker = a file that always exists inside that addon: a folder-installed Z-City is not
	-- listed in engine.GetAddons() (the workshop id may also change), so fall back to the file check
	["zcity本体"]     = { wsid = "3657285193", marker = "lua/homigrad/playerclass/sh_tier_0.lua" },
	["zcity content"] = { wsid = "3657294321", marker = "materials/overlays/ba_gasmask.vmt" },
}

-- Load order (do not reorder):
--   1) all soldier files mtfhd/soldiers/*.lua (one file per class, collected automatically)
--   2) armor mechanics -> class mechanics -> NVG -> voice
-- * Soldier files must come before the mechanics: mechanics read MTFHD.SOLDIERS / ARMOR_DEFS at load time
local function GetLoadFiles()
	local list = {}

	local soldiers = file.Find("mtfhd/soldiers/*.lua", "LUA")
	if soldiers then table.sort(soldiers) end
	for _, name in ipairs(soldiers or {}) do
		list[#list + 1] = "mtfhd/soldiers/" .. name
	end

	list[#list + 1] = "mtfhd/sh_mtfhd_armor.lua" -- armor mechanics (registers hg.armor)
	list[#list + 1] = "mtfhd/sh_mtfhd.lua"       -- class mechanics (classes + physique + loadout)
	list[#list + 1] = "mtfhd/sh_mtfhd_gear.lua"  -- NVG
	list[#list + 1] = "mtfhd/sh_mtfhd_voice.lua" -- voice
	return list
end

-- Check whether a Workshop id is mounted (works on both realms)
local function IsWorkshopMounted(wsid)
	wsid = tostring(wsid)

	if engine and engine.GetAddons then
		for _, a in ipairs(engine.GetAddons()) do
			if tostring(a.wsid) == wsid then
				return a.mounted ~= false
			end
		end
	end

	if steamworks and steamworks.GetInstalledAddons then
		for _, a in ipairs(steamworks.GetInstalledAddons()) do
			if tostring(a.wsid) == wsid and a.mounted then return true end
		end
	end

	return false
end

-- Requirement available: mounted in the workshop, or the file really exists (folder install / changed workshop id)
local function IsAddonPresent(req)
	if IsWorkshopMounted(req.wsid) then return true end
	return req.marker ~= nil and file.Exists(req.marker, "GAME")
end

local function GetMissingRequirements()
	local missing = {}
	for name, req in pairs(REQUIRED_ADDONS) do
		if not IsAddonPresent(req) then
			missing[#missing + 1] = name .. " (wsid:" .. req.wsid .. ")"
		end
	end
	return missing
end

-- All module files present + Z-City class API available
local function AllReady()
	-- * Soldier files are collected dynamically: file.Find returns empty until the client has them,
	--   so wait first; otherwise the mechanics would load with no soldier configs at all
	local soldiers = file.Find("mtfhd/soldiers/*.lua", "LUA")
	if not soldiers or #soldiers == 0 then
		return false, "mtfhd/soldiers/*.lua"
	end

	for _, path in ipairs(GetLoadFiles()) do
		if not file.Exists("lua/" .. path, "GAME") then
			return false, path
		end
	end
	if not (player and player.RegClass) then
		return false, "等待 Z-City 职业 API"
	end
	return true
end

local loaded = false

local function DoLoad()
	if loaded then return true end

	local ok, missing = AllReady()
	if not ok then return false, missing end

	loaded = true
	local loadFiles = GetLoadFiles()
	for _, path in ipairs(loadFiles) do
		if SERVER then AddCSLuaFile(path) end
		-- pcall each module: one failing module must not abort the whole addon
		local ok2, err = pcall(include, path)
		if not ok2 then
			ErrorNoHalt("[MTFHD] 模块加载失败: " .. path .. " -> " .. tostring(err) .. "\n")
		end
	end

	print("[MTFHD] 已加载: " .. table.concat(loadFiles, ", "))
	return true
end

local function LoadMTFHD()
	if loaded then return end

	local missing = GetMissingRequirements()
	if #missing > 0 then
		print("[MTFHD] 未加载：缺少前置 Z-City 插件 -> " .. table.concat(missing, ", "))
		return
	end

	local ok, missingFile = DoLoad()
	if not ok then
		print("[MTFHD] 等待模块文件到达: " .. tostring(missingFile))
	end
end

if SERVER then
	if player and player.RegClass then
		LoadMTFHD()
	else
		hook.Add("HomigradRun", "MTFHD_Load", function()
			hook.Remove("HomigradRun", "MTFHD_Load")
			LoadMTFHD()
		end)

		hook.Add("InitPostEntity", "MTFHD_Fallback", function()
			hook.Remove("InitPostEntity", "MTFHD_Fallback")
			if player and player.RegClass then LoadMTFHD() end
		end)
	end
else
	-- Client: wait for files + class API, check every 2 seconds, up to 120 seconds
	local tries = 0
	timer.Create("MTFHD_ClientLoad", 2, 60, function()
		tries = tries + 1
		local ok, missingFile = DoLoad()
		if ok or tries >= 60 then
			timer.Remove("MTFHD_ClientLoad")
			if not ok then
				print("[MTFHD] 模块文件始终未到达，客户端功能未加载: " .. tostring(missingFile))
			end
		end
	end)
end

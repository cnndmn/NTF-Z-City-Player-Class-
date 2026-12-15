--[[=====================================================================
	MTF E11 "Nine-Tailed Fox" - entry loader (Z-City extension, not standalone)

	Requirements: Z-City base 3657285193 / Z-City content 3657294321
	Model: external workshop reference 2900942625 (no model/materials bundled;
	       if it is missing we only print a warning and keep going).
	License: AGPL-3.0 (see LICENSE in the repo root); keep this notice when
	         redistributing or modifying.

	NOTE: client-side autorun runs BEFORE AddCSLuaFile-delivered files arrive,
	so we must wait until every module file exists and then include them
	atomically. Otherwise the client modules never execute and the game spams
	"armorData nil" every frame while NVG / voice / HUD all stay dead.
=====================================================================]]

E11NTF = E11NTF or {}

-- External model pack: make joining clients download it automatically
-- (models/materials are not bundled here, avoiding copyright issues).
if SERVER then resource.AddWorkshop("2900942625") end

local REQUIRED_ADDONS = {
	["Z-City base"]      = "3657285193",
	["Z-City content"]   = "3657294321",
}

local LOAD_FILES = {
	"e11ntf/sh_mtfe11.lua",        -- class main: organism fields, damage/speed/footsteps, gear (NVG + headset)
	"e11ntf/sh_mtfe11_armor.lua",  -- armor system: head+torso plates (penetration / shatter / blunt logic)
	"e11ntf/sh_mtfe11_voice.lua",   -- voice wheel: NTF voice lines on the radial menu
}

-- Check whether a workshop id is mounted (only sees .gma addons; folder-installed
-- addons are covered by the capability check inside GetMissingRequirements).
local function IsWorkshopMounted(wsid)
	wsid = tostring(wsid)

	if engine and engine.GetAddons then
		for _, a in ipairs(engine.GetAddons()) do
			if tostring(a.wsid) == wsid then
				if a.mounted == false then return false end
				return true
			end
		end
	end

	return false
end

local function GetMissingRequirements()
	-- Capability first: player.RegClass + hg means the Z-City base is loaded.
	-- Do not rely on workshop ids alone: engine.GetAddons cannot see folder
	-- installs, so an id-only check would flag a healthy server as "missing
	-- prerequisites" and block the whole addon.
	if player and player.RegClass and hg then return {} end

	local missing = {}
	for name, wsid in pairs(REQUIRED_ADDONS) do
		if not IsWorkshopMounted(wsid) then
			missing[#missing + 1] = name .. " (wsid:" .. wsid .. ")"
		end
	end
	return missing
end

-- Are all module files present? (the client has to wait for AddCSLuaFile delivery)
local function AllFilesPresent()
	for _, path in ipairs(LOAD_FILES) do
		if not file.Exists("lua/" .. path, "GAME") then
			return false, path
		end
	end
	return true
end

local loaded = false
local fileLoaded = {} -- track success per file: retry only the one that failed, never re-run the whole pack

local function DoLoad()
	if loaded then return true end

	local ok, missingFile = AllFilesPresent()
	if not ok then
		return false, missingFile   -- files not here yet; let the caller retry
	end

	-- Each module gets its own pcall; successful ones are marked done and a
	-- failed one is retried alone next time.
	-- The old code set loaded = true BEFORE including: any include error (even a
	-- harmless load-order hiccup) permanently disabled retries, killing the client.
	local failed
	for _, path in ipairs(LOAD_FILES) do
		if not fileLoaded[path] then
			if SERVER then AddCSLuaFile(path) end
			local good, err = pcall(include, path)
			if good then
				fileLoaded[path] = true
			else
				failed = path
				ErrorNoHalt("[E11NTF] failed to load module: " .. path .. " → " .. tostring(err) .. "\n")
			end
		end
	end

	if failed then return false, failed end

	loaded = true
	print("[E11NTF] loaded: " .. table.concat(LOAD_FILES, ", "))
	return true
end

local function LoadE11NTF()
	if loaded then return end

	local missing = GetMissingRequirements()
	if #missing > 0 then
		print("[E11NTF] not loaded: missing Z-City prerequisites -> " .. table.concat(missing, ", "))
		print("[E11NTF] Subscribe to the addons above on the Steam Workshop, then restart. This is a Z-City extension, not a standalone addon.")
		return
	end

	local ok, failedFile = DoLoad()
	if not ok then
		print("[E11NTF] modules not ready yet: " .. tostring(failedFile))
	end
end

-- Server: files are local, load as soon as the base is ready.
if SERVER then
	if player and player.RegClass then
		LoadE11NTF()
	else
		hook.Add("HomigradRun", "E11NTF_Load", function()
			hook.Remove("HomigradRun", "E11NTF_Load")
			LoadE11NTF()
		end)

		hook.Add("InitPostEntity", "E11NTF_Fallback", function()
			hook.Remove("InitPostEntity", "E11NTF_Fallback")
			if player and player.RegClass then LoadE11NTF() end
		end)
	end
else
	-- Client: files delivered via AddCSLuaFile only arrive AFTER connecting,
	-- while autorun has already finished. Poll and include them once they are
	-- all here (up to 60 seconds; does not affect the base and never double-registers).
	local tries = 0
	timer.Create("E11NTF_ClientLoad", 1, 60, function()
		tries = tries + 1
		local ok, failedFile = DoLoad()
		if ok or tries >= 60 then
			timer.Remove("E11NTF_ClientLoad")
			if not ok then
				print("[E11NTF] modules not loaded (gave up after 60s): " .. tostring(failedFile))
			end
		end
	end)
end

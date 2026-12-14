-- SPDX-License-Identifier: AGPL-3.0-only
-- This file is part of MTF Nu-7 Hammer Down; see the LICENSE file in the repository root.

--[[=====================================================================
	MTF HD · Night Vision Goggles (mirrors the E11 NTF ent_new_nvg_base logic)
	----------------------------------------------------------------------
	NVG = base-game ent_new_nvg_base (new equipment system, EYES slot)
	· Equip: ents.Create → SetPos → Spawn → Wear(ply) (normal equip, writes the zc_equipment array and the slot mapping)
	· No locking: does not intercept Use / Unwear —— unequip, drop and pickpocket all use base-game logic
	· Headshot: hg.ExplodeHead → the NVG goes with it
	· Radial toggle entry [new-version NVG only]:
	    only add "Night Vision: ON/OFF" when the player is wearing ent_new_nvg_base;
	    old-version NVG (face slot nightvision1) or another mod's NVG → we add no entry of ours,
	    the original zc entry / that mod's own option takes over (until the player uses the new NVG).
	· Headset / gas mask are not here: they come from ARMOR.ears / ARMOR.face in each class config
====================================================================]]

MTFHD = MTFHD or {}

if not MTFHD.SOLDIERS then return MTFHD end

local NVG_ENT   = "ent_new_nvg_base"
local EYES_SLOT = ZC_ARMOR_SLOT_EYES or 6

-- Find the NVG through the EYES slot mapping (works on both realms)
local function FindNVGEnt(ply)
	if ply.GetEquipmentBySlot then
		local ent = ply:GetEquipmentBySlot(EYES_SLOT)
		if IsValid(ent) and ent:GetClass() == NVG_ENT then return ent end
	end
	return nil
end


-- Network strings are registered on the server only (on the client util.AddNetworkString is nil and calling it aborts the include)
-- ★ Register only once on the server. Do not use util.NetworkStringToID for deduplication: it returns 0 when unregistered,
--   and in Lua 0 is truthy → not 0 is false, which skips the whole registration block (the client then reports unpooled)
if util and util.AddNetworkString and not MTFHD._netNvgToggle then
	MTFHD._netNvgToggle = true
	util.AddNetworkString("mtfhd_nvg_toggle")
end

if SERVER then
	-- Remove the NVG: strip it out of the NetVars first, then delete the entity
	--   (otherwise zc_equipment keeps an index to a deleted entity → errors while the radial menu / inventory iterates)
	local function RemoveNVG(ent)
		if not IsValid(ent) then return end

		local nvg = FindNVGEnt(ent) or ent.mtfhd_nvg
		if not IsValid(nvg) then return end

		local list = ent:GetNetVar("zc_equipment", {})
		table.RemoveByValue(list, nvg:EntIndex())
		ent:SetNetVar("zc_equipment", list)

		local bySlot = ent:GetNetVar("zc_equipment_slot", {})
		bySlot[EYES_SLOT] = nil
		ent:SetNetVar("zc_equipment_slot", bySlot)

		if ent.mtfhd_nvg == nvg then ent.mtfhd_nvg = nil end
		nvg:Remove()
	end

	local function EnsureGear(ply)
		if not IsValid(ply) or not ply:IsPlayer() then return end

		-- Skin check: if the model is not this pack's Nu-7 → do not equip the NVG (the retry chain tops it up once the model recovers)
		if MTFHD.IsActive and not MTFHD.IsActive(ply) then return end

		ply.armors = ply.armors or {}
		ply.armors_health = ply.armors_health or {}
		ply.mtfhd_gearOwner = true -- headshot ownership flag (not cleared by CLASS.Off)

		-- NVG: do not take over the EYES slot when another item already occupies it
		--   (e.g. the commander wears a Balistic Mask, which occupies HEAD / FACE / EYES at once)
		if not IsValid(FindNVGEnt(ply)) and not ply.mtfhd_headBlown then
			local occ = ply.GetEquipmentBySlot and ply:GetEquipmentBySlot(EYES_SLOT)
			if IsValid(occ) then return end

			local nvg = ents.Create(NVG_ENT)
			if IsValid(nvg) then
				nvg:SetPos(ply:GetPos()) -- set the position first so the engine does not report a Crazy origin on Spawn
				nvg:Spawn()
				nvg:Wear(ply) -- normal equip: writes the zc_equipment array and the slot mapping

				-- ★ Newer Z-City's ENT:Wear rebuilds the entity (Respawned mechanism):
				--   it creates a new instance to wear and SafeRemoveEntity's the original. So we must fetch it again by slot,
				--   we cannot keep using the local variable nvg to decide whether it is worn.
				local worn = FindNVGEnt(ply)
				if IsValid(worn) then
					ply.mtfhd_nvg = worn
				else
					nvg:Remove() -- not worn (slot conflict / base game not ready) → remove it and retry in 0.5s
				end
			end
		end
	end
	MTFHD.EnsureGear = EnsureGear

	-- Headshot: the NVG is gone with the head (on death it already moved to the corpse via ItemsTransfered, so delete it here)
	local function OwnerOf(ent)
		if not IsValid(ent) then return end
		if ent:IsPlayer() then return ent end

		local owner = hg.RagdollOwner and hg.RagdollOwner(ent)
		if IsValid(owner) then return owner end

		for _, p in ipairs(player.GetAll()) do
			if p:GetNWEntity("RagdollDeath") == ent then return p end
		end
	end

	local function WrapExplodeHead()
		if hg.MTFHD_ExplodeWrapped or not hg.ExplodeHead then return end
		hg.MTFHD_ExplodeWrapped = true

		local orig = hg.ExplodeHead
		function hg.ExplodeHead(ent, ...)
			local res = orig(ent, ...)
			local ply = OwnerOf(ent)

			-- The base game only sets headexploded inside timer.Simple(0), so wait one frame for the transfer to finish
			timer.Simple(0, function()
				if not IsValid(ply) or not ply.mtfhd_gearOwner then return end
				ply.mtfhd_headBlown = true
				RemoveNVG(ply)
			end)

			return res
		end
	end
	timer.Simple(0, WrapExplodeHead)

	--=================================================================
	-- No locking (by request): does not intercept Use / Unwear
	--   our code only does "give NU7 a new-version NVG + a radial toggle entry",
	--   unequip, drop, pickpocket, and other classes'/mods' NVGs all use base-game logic.
	--=================================================================

	-- NVG toggle: network string → the entity's own ENT:Enable
	--   ★ The base game's ENT:Enable only calls SetEnabled(not GetEnabled) after two timers of 0.4s + 0.2s,
	--     two clicks within 0.6s "toggle it and toggle it back" → it looks like nothing happened. Debounce it here.
	local lastToggle = {}
	net.Receive("mtfhd_nvg_toggle", function(len, ply)
		if not IsValid(ply) then return end
		if (lastToggle[ply] or 0) > CurTime() then return end
		lastToggle[ply] = CurTime() + 1.2

		local nvg = FindNVGEnt(ply)
		if IsValid(nvg) and nvg.Enable then nvg:Enable(ply) end
	end)

	-- Unequip on class change; on death it is NOT deleted and stays with the corpse; headshots are deleted by WrapExplodeHead; disconnect cleans up with force=true
	local function RemoveGear(ply, force)
		if not IsValid(ply) then return end

		if force or ply:Alive() then
			RemoveNVG(ply)
			ply.mtfhd_gearOwner = nil
		end
	end
	MTFHD.RemoveGear = RemoveGear

	local pending = {}
	local function TryGear(ply)
		if not IsValid(ply) or not ply:Alive() then return end
		if not MTFHD.SoldierCfg(ply) then return end

		EnsureGear(ply)

		-- No need to retry once it is worn
		if IsValid(FindNVGEnt(ply)) then return end

		pending[ply] = (pending[ply] or 0) + 1
		if pending[ply] > 10 then return end
		timer.Simple(1, function() TryGear(ply) end)
	end

	hook.Add("Player Spawn", "MTFHD_GearEquip", function(ply)
		if IsValid(ply) then
			ply.mtfhd_headBlown = nil -- allow the NVG to be issued again after respawn
			pending[ply] = nil        -- reset the retry counter so repeated respawns do not exceed the cap and stop topping it up
		end
		TryGear(ply)

		-- Force the NVG off on spawn:
		-- The NVG entity survives death (it is not removed on death, it waits to be dropped by a headshot), so if the previous life left the NVG on,
		-- it is still on after respawn; a day/outdoor map + the base NVG's projected light + DrawBloom washes out until you cannot see.
		local nvg = IsValid(ply) and FindNVGEnt(ply)
		if IsValid(nvg) and nvg.SetEnabled then
			nvg:SetEnabled(false)
		end
	end)

	hook.Add("PlayerDisconnected", "MTFHD_GearCleanup", function(ply)
		pending[ply] = nil
		lastToggle[ply] = nil
		RemoveGear(ply, true)
	end)
end

if CLIENT then
	local function SendNVGToggle()
		-- Safety: if the server has not registered this network string yet (e.g. a hot reload midway), net.Start errors out
		local ok = pcall(net.Start, "mtfhd_nvg_toggle")
		if not ok then
			if not MTFHD._warnedNvgNet then
				MTFHD._warnedNvgNet = true
				print("[MTFHD] mtfhd_nvg_toggle 尚未注册，重连服务器后夜视仪开关即可使用")
			end
			return
		end
		net.SendToServer()
	end

	-- Radial entry: both left and right click toggle it (base zc_equipment renders normally, no extra RenderOnBody needed)
	hook.Add("radialOptions", "MTFHD_NVGWheel", function()
		local ply = LocalPlayer()
		if not IsValid(ply) or not ply:Alive() then return end
		-- The client only checks the class (skin validity is the server's job; with no NVG entity we return below)
		if not MTFHD.SoldierCfg(ply) then return end

		local org = ply.organism or {}
		if org.otrub or org.canmove == false then return end

		local nvg = FindNVGEnt(ply)
		if not IsValid(nvg) then return end

		hg = hg or {}
		hg.radialOptions = hg.radialOptions or {}
		local on = nvg.GetEnabled and nvg:GetEnabled() or false
		hg.radialOptions[#hg.radialOptions + 1] = {
			-- both left and right click count as a "click": in the base radial menu right click is usually reserved for submenus,
			-- but this entry has no submenu, and accepting only left click makes right-clicking players think "nothing happened"
			[1] = function(mouseClick)
				if mouseClick == 1 or mouseClick == 2 then SendNVGToggle() end
			end,
			[2] = "Night Vision: " .. (on and "ON" or "OFF"),
		}
	end)
end

return MTFHD

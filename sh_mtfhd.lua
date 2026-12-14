-- SPDX-License-Identifier: AGPL-3.0-only
-- This file is part of MTF Nu-7 Hammer Down; see the LICENSE file in the repository root.

--[[=====================================================================
	License: GNU Affero General Public License v3.0
	      Full text: https://www.gnu.org/licenses/agpl-3.0.txt
	      (gmpublisher does not treat non-content files in the root as package content, so no LICENSE/NOTICE is placed in the package root)

	This file is original code and contains no rewritten third-party addons.
====================================================================]]

--[[=====================================================================
	MTF HD · Shared class mechanics (no per-class stats)

	All class data lives in: lua/mtfhd/soldiers/sh_mtfhd_class_*.lua
	Add a class = copy a class file (class / model / weapons / physique / armor ID + per-slot armor values)

	This file only handles: class registration, appearance, physique bookkeeping, and shared armor / NVG / voice / hook logic.
	★ API notes (checked line by line against the Z-City core source):
	  1) Class registration: player.RegClass(keyName), CLASS.On / Off / GiveEquipment.
	  2) Equipment dispatch: inside CLASS.On, call self:PlayerClassEvent("GiveEquipment", self.subClass).
	     Do not write self:GiveEquipment(...) (self is the player, not the CLASS table).
	  3) Appearance: use the core global function ApplyAppearance(ply, tbl, bRandom, bResponeIsValid, bUseCahsed);
	     there is no hg.ApplyAppearance. Fixed model = SetModel after the random appearance.
	  4) Equipment: hg.AddArmor(ply, "vest8"), looked up through hg.armor[slot][name];
	     the slots are only torso / head / face / ears. Missing addons are skipped automatically.
	  5) Giving guns: ply:GiveSwep(class or class table, mag multiplier) — built into the core, auto-fills the mag + hands out ammo.
====================================================================]]

MTFHD = MTFHD or {}
MTFHD.SOLDIERS = MTFHD.SOLDIERS or {}

-- Shared constants (each class file defines its own colors/stats; these are only fallbacks and gating values)
MTFHD.COLOR           = MTFHD.COLOR or Color(64, 64, 64) -- dark gray fallback
MTFHD.DEFAULT_SOLDIER = MTFHD.DEFAULT_SOLDIER or "MTFNU7Soldier"

-- Look up the class config for a player (not one of this package's classes -> nil)
function MTFHD.SoldierCfg(ply)
	if not IsValid(ply) then return nil end
	return MTFHD.SOLDIERS[ply.PlayerClassName]
end

-- Whether this package is "active": the class key and the current model must be exactly the Nu-7 skin referenced by this package.
--   Player switched to another skin -> all mechanics stop (CheckSkin handles the notice + cleanup).
function MTFHD.IsActive(ply)
	local cfg = MTFHD.SoldierCfg(ply)
	if not cfg or not cfg.MODEL then return nil end
	if ply:GetModel() ~= cfg.MODEL then return nil end
	return cfg
end

-- face slot whitelist: by default only cfg.ARMOR.face is allowed; extras in cfg.ARMOR.faceExtra are also permitted
--   (for example the commander allows the classic mask1 / the new entity ent_new_armor_mask1)
function MTFHD.IsFaceAllowed(cfg, name)
	if not cfg or not name then return false end

	local armor = cfg.ARMOR
	if not armor then return false end
	if armor.face and name == armor.face then return true end

	local extra = armor.faceExtra
	return istable(extra) and table.HasValue(extra, name) or false
end

--=====================================================================
-- Model source check (double check)
--   1) file.Exists: the content is actually mounted — a Workshop subscription or a local addons folder both count
--   2) engine.GetAddons: if installed from the Workshop it must be the author's entry and mounted (disabled returns false)
--   ★ Not using wsid as a hard gate: the wiki states engine.GetAddons() does not include folder-installed addons
--=====================================================================
function MTFHD.HasModelAddon(cfg)
	cfg = cfg or MTFHD.SOLDIERS[MTFHD.DEFAULT_SOLDIER]
	if not cfg or not cfg.MODEL or not file.Exists(cfg.MODEL, "GAME") then return false end

	local addons = engine and engine.GetAddons and engine.GetAddons()
	if addons then
		for _, a in ipairs(addons) do
			if tostring(a.wsid) == cfg.MODEL_WSID then
				return a.mounted ~= false -- this model mod was disabled locally -> false
			end
		end
	end

	return true -- folder install / loose gma: not in the list but the file exists, so allow it
end


--=====================================================================
-- ZC local name prefix (only touches NWString("PlayerName") + the player color)
--   zchat displays via ply:GetPlayerColor():ToColor() + GetNWString("PlayerName")
--   (zchat/sh_chat.lua:259-260) -> so the name color = the player color
--   ply:Nick() (scoreboard / Steam name) is completely unaffected
--=====================================================================
local function ZCBaseName(ply, prefix)
	local base = ply:GetNWString("PlayerName", "")
	if base == "" then return ply:Nick() end
	-- Prevent stacking duplicates
	if string.sub(base, 1, #prefix) == prefix then
		base = string.sub(base, #prefix + 1)
	end
	return base
end

function MTFHD.ZCSetName(ply)
	if not IsValid(ply) then return end
	local cfg = MTFHD.SoldierCfg(ply)
	if not cfg then return end

	-- Already switched to another ZB faction: no more prefix/color, to avoid overwriting the new faction color with dark gray
	if ply.mtfhd_role_name and ply.mtfhd_role_name ~= cfg.display then return end

	-- Record the original name/color only on first entry, so repeated calls (respawn) don't treat the prefixed name as the original
	if ply.mtfhd_zc_base_name == nil then
		ply.mtfhd_zc_base_name = ZCBaseName(ply, cfg.prefix)
	end
	if ply.mtfhd_zc_base_color == nil then
		ply.mtfhd_zc_base_color = ply:GetPlayerColor()
	end

	ply:SetNWString("PlayerName", cfg.prefix .. ply.mtfhd_zc_base_name)
	ply:SetPlayerColor((cfg.color or MTFHD.COLOR):ToVector())
end

function MTFHD.ZCRestoreName(ply)
	if not IsValid(ply) then return end

	-- Restore color and name together: otherwise the name color stays NU7 dark gray after a class/faction change
	if ply.mtfhd_zc_base_color ~= nil then
		ply:SetPlayerColor(ply.mtfhd_zc_base_color)
		ply.mtfhd_zc_base_color = nil
	end
	if ply.mtfhd_zc_base_name == nil then return end

	ply:SetNWString("PlayerName", ply.mtfhd_zc_base_name)
	ply.mtfhd_zc_base_name = nil
end

--=====================================================================
-- Appearance: run the core random appearance first (cloth / bodygroups / player name NetVar all rely on it), then override the fixed model
--=====================================================================
function MTFHD.ApplyAppearance(ply)
	if not IsValid(ply) then return end
	local cfg = MTFHD.SoldierCfg(ply)

	ApplyAppearance(ply, nil, nil, nil, true)

	if not cfg or not MTFHD.HasModelAddon(cfg) then
		if not MTFHD._modelWarned then
			MTFHD._modelWarned = true
			print("[MTFHD] 未检测到 Nu-7 模型（Workshop " .. ((cfg and cfg.MODEL_WSID) or "?") .. "），保留本体随机外观")
		end
		return
	end

	ply:SetModel(cfg.MODEL)
	ply:SetSubMaterial() -- clear the cloth material left behind by the random model
	MTFHD.ApplyBodygroups(ply)
end

-- Look up the class config by model (for non-player entities such as corpses / ragdolls)
function MTFHD.CfgByModel(model)
	for _, cfg in pairs(MTFHD.SOLDIERS) do
		if cfg.MODEL == model then return cfg end
	end
end

-- Bodygroups: match by name (Entity:GetBodyGroups' BodyGroupData has id/name), single pass
function MTFHD.ApplyBodygroups(ent, cfg)
	if not IsValid(ent) then return end
	cfg = cfg or MTFHD.SoldierCfg(ent) or MTFHD.CfgByModel(ent:GetModel())

	local want = cfg and cfg.BODYGROUPS
	if not want then return end

	for _, bg in ipairs(ent:GetBodyGroups()) do
		local v = want[bg.name]
		if v then ent:SetBodygroup(bg.id, v) end
	end
end

--=====================================================================
-- External references: clients download the Nu-7 model from the author's Workshop page (this package ships no models/materials)
--   The core declares them the same way (loader.lua top, resource.AddWorkshop x2)
--=====================================================================
if SERVER then
	local wsids = {}
	for _, cfg in pairs(MTFHD.SOLDIERS) do
		if cfg.MODEL_WSID and not wsids[cfg.MODEL_WSID] then
			wsids[cfg.MODEL_WSID] = true
			resource.AddWorkshop(cfg.MODEL_WSID)
		end
	end
end

--=====================================================================
-- Physique: overwrite the organism fields directly (idempotent, safe to call repeatedly)
--   ★ stamina is a table (org.stamina); only regen is a multiplier; range / max are recalculated by the core every frame and are untouched
--   ★ On spawn "Player Spawn" runs hg.organism.Clear which resets every field, so we re-apply once
--=====================================================================

-- Sent only to that player (net.Send), not broadcast -> won't pollute other players
local function SyncBuffs(org)
	if not SERVER or not hg.send_organism or not IsValid(org.owner) then return end

	-- fullsend = client overwrites the whole table (the force branch in the core cl_statistics.lua:35)
	org.owner.fullsend = true
	hg.send_organism(org, org.owner)
end

function MTFHD.ApplyBuffs(ply)
	local org = IsValid(ply) and ply.organism
	local cfg = MTFHD.SoldierCfg(ply)
	if not org or not cfg then return end

	-- ★ On first entering this class, record the "original field values" so leaving can restore them,
	--   instead of hard-writing constants (which would wipe values set by other addons back to defaults).
	if ply.mtfhd_buffsPrev == nil then
		ply.mtfhd_buffsPrev = {
			bleedingmul = org.bleedingmul,
			legstrength = org.legstrength,
			recoilmul = org.recoilmul,
			staminaRegen = org.stamina and org.stamina.regen or nil,
			jumpPowerMul = ply.JumpPowerMul,
		}
	end

	local phy = cfg.PHY or {}
	org.bleedingmul = phy.BLEEDINGMUL or 1
	org.legstrength = phy.LEGSTRENGTH or 1
	org.recoilmul   = phy.RECOILMUL or 1
	if org.stamina then org.stamina.regen = phy.STAMINA_REGEN or 1 end

	-- Jump power: the core sh_inertia.lua:516 reads ply.JumpPowerMul every frame (default 1)
	ply.JumpPowerMul = phy.JUMPPOWER or nil

	SyncBuffs(org)
end

function MTFHD.ClearBuffs(ply)
	local org = IsValid(ply) and ply.organism
	if not org then return end

	local prev = IsValid(ply) and ply.mtfhd_buffsPrev or nil

	org.legstrength = prev and prev.legstrength or nil       -- the core reads org.legstrength or 1
	org.recoilmul   = prev and prev.recoilmul or nil         -- the core reads org.recoilmul or 1
	org.bleedingmul = (prev and prev.bleedingmul) or 1       -- ★ must restore a number: sv_blood.lua multiplies by it directly
	if org.stamina then org.stamina.regen = (prev and prev.staminaRegen) or 1 end

	if IsValid(ply) then
		ply.JumpPowerMul = prev and prev.jumpPowerMul or nil
		ply.mtfhd_buffsPrev = nil
	end

	-- ★ The restore must be synced too, otherwise the client keeps the 0.8 recoil after leaving the class
	SyncBuffs(org)
end

--=====================================================================
-- Equipment: armor / helmet / mask / headset (non-existent ones are skipped automatically)
--   Skip when that slot already wears the same item: hg.AddArmor drops the old one as an entity first, so don't call it twice on respawn
--=====================================================================
function MTFHD.GiveGear(ply)
	if not (hg and hg.AddArmor and hg.GetArmorPlacement) then return end

	local cfg = MTFHD.SoldierCfg(ply)
	if not cfg or not cfg.ARMOR then return end

	ply.armors = ply.armors or {}

	for _, name in pairs(cfg.ARMOR) do
		local placement = name and hg.GetArmorPlacement(name)
		if placement and ply.armors[placement] ~= name then
			hg.AddArmor(ply, name) -- SyncArmor is already done internally
		end
	end
end

--=====================================================================
-- Spawn loadout: guns / melee / radio / medical (non-existent classes are skipped automatically)
--=====================================================================
-- Silently skip classes whose addon is missing (cross-package lists use weapons.GetStored to check registration)
local function GiveIfExists(ply, class)
	if weapons.GetStored(class) then ply:Give(class) end
end

function MTFHD.GiveLoadout(ply)
	local cfg = MTFHD.SoldierCfg(ply)
	if not cfg then return end

	-- Firearms: GiveSwep = built into the core, auto-fills the mag + gives reserve ammo
	--   PRIMARY / SECONDARY may both be nil (e.g. the commander is only issued one Desert Eagle)
	if cfg.PRIMARY and weapons.GetStored(cfg.PRIMARY) then ply:GiveSwep(cfg.PRIMARY, cfg.AMMO_MUL) end
	if cfg.SECONDARY and weapons.GetStored(cfg.SECONDARY) then ply:GiveSwep(cfg.SECONDARY, cfg.AMMO_MUL) end

	-- The rest: throwables / melee / medical (skip whichever addon is missing)
	for _, class in ipairs(cfg.LOADOUT or {}) do GiveIfExists(ply, class) end
end

--=====================================================================
-- Class registration: one registration per soldier class (the key in player.classList = the table key)
--=====================================================================
for classKey, cfg in pairs(MTFHD.SOLDIERS) do
	-- ★ In Lua 5.1 the loop variable is a single variable shared by closures, so copy it into a new local per iteration first
	local key, config = classKey, cfg
	local CLASS = player.RegClass(key)

	CLASS.CanEmitRNDSound     = false -- don't mix in the random chatter of ordinary people
	CLASS.CanUseDefaultPhrase = true  -- keep default voice lines for hurt / reload (unset = all disabled)

	function CLASS.On(self, data)
		if CLIENT then return end

		MTFHD.ApplyAppearance(self)
		MTFHD.ZCSetName(self) -- the appearance pass writes PlayerName, so add the prefix on the final result and refresh the name color here

		-- Armor plate template: the model was just swapped in, build it once (idempotent; only inserts on this class's model, other models untouched)
		if MTFHD.EnsureArmorLayers then MTFHD.EnsureArmorLayers(self) end

		-- Physique: defer one frame until organism is ready (On may fire before this spawn's initialization)
		timer.Simple(0, function()
			if not IsValid(self) or self.PlayerClassName ~= key then return end
			MTFHD.ApplyBuffs(self)
		end)

		-- The spawn loadout is dispatched by the core entry point (consistent with rebel / refuge)
		if not (type(data) == "table" and data.bNoEquipment) then
			self:PlayerClassEvent("GiveEquipment", self.subClass)
		end
		self.subClass = nil

		-- Melee attack speed: the WeaponEquip hook only covers "just equipped" weapons, so scan the ones in hand again here
		if MTFHD.ScaleMelee then
			local mul = (config.PHY and config.PHY.MELEE_SPEED) or 1
			for _, wep in ipairs(self:GetWeapons()) do
				MTFHD.ScaleMelee(wep, mul)
			end
		end

		if zb and zb.GiveRole then zb.GiveRole(self, config.display, config.color or MTFHD.COLOR) end
	end

	function CLASS.Off(self)
		if CLIENT then return end

		MTFHD.ZCRestoreName(self) -- leaving the class -> remove the ZC name prefix and restore the color
		self.mtfhd_role_name = nil
		if MTFHD.RemoveGear then MTFHD.RemoveGear(self) end -- remove the NVG on class change; not removed on death

		-- Physique restore: defer one frame so it doesn't race the new class's On in the same frame
		timer.Simple(0, function()
			if not IsValid(self) then return end
			MTFHD.ClearBuffs(self)
		end)

		-- Melee speed restore: weapon timings in hand go back to the core defaults, so the speed bonus doesn't follow a class change
		if MTFHD.ScaleMelee then
			for _, wep in ipairs(self:GetWeapons()) do
				if IsValid(wep) and wep.mtfhdMeleeMul then MTFHD.ScaleMelee(wep, 1) end
			end
		end

		-- Armor removal: check a frame later, remove only if the class "really changed" (re-setting the same class removes nothing)
		-- ★ key must be passed in: by the next frame PlayerClassName may already be the new class
		timer.Simple(0, function()
			if not IsValid(self) or self.PlayerClassName ~= key then
				if IsValid(self) and MTFHD.RemoveArmor then MTFHD.RemoveArmor(self, key) end
			end
		end)
	end

	function CLASS.GiveEquipment(self)
		MTFHD.GiveLoadout(self)
		MTFHD.GiveGear(self)
		if MTFHD.EnsureGear then MTFHD.EnsureGear(self) end -- night vision (ent_new_nvg_base)
	end
end

-- ZC text inner monologue: the core Combine / Gordon disable it by returning false from HG_CanThoughts.
--   Here only this package's classes return false; other classes still get the core prompts.
hook.Add("HG_CanThoughts", "MTFHD_NoThoughts", function(ply)
	if IsValid(ply) and MTFHD.IsActive(ply) then return false end
end)

--=====================================================================
-- Movement speed: take the multiplier from the player's class (no hook is registered when every class is 1.0, zero cost)
--=====================================================================
local anySpeed = false
for _, cfg in pairs(MTFHD.SOLDIERS) do
	if (cfg.PHY and cfg.PHY.SPEED_MUL or 1) ~= 1 then anySpeed = true break end
end

if anySpeed then
	-- ★ Performance: the movement hook is called dozens of times per second per player. The skin check is throttled to 0.25 s here,
	--   normally only a boolean read; the GetModel comparison happens at most 4 times per player per second.
	--   Low-frequency paths like damage / armor still use MTFHD.IsActive in real time (switching the skin stops blocking bullets immediately).
	local SKIN_CHECK_INTERVAL = 0.25

	hook.Add("HG_MovementCalc_2", "MTFHD_Speed", function(mul, ply)
		if not IsValid(ply) then return end

		local now = CurTime()
		if (ply.mtfhd_skinCheckAt or 0) <= now then
			ply.mtfhd_skinCheckAt = now + SKIN_CHECK_INTERVAL
			if MTFHD.CheckSkin then MTFHD.CheckSkin(ply) end
		end

		-- Cached check: false = skin change confirmed (CheckSkin handles cleanup and the notice)
		if ply.mtfhd_skinOK == false then return end

		local cfg = MTFHD.SoldierCfg(ply)
		if not cfg then return end

		local speed = cfg.PHY and cfg.PHY.SPEED_MUL or 1
		if speed ~= 1 then mul[1] = (mul[1] or 1) * speed end
	end)
end

--=====================================================================
-- Melee attack speed x1.15 (this class only)
--   The core weapon_melee has no per-player attack speed field (org.meleespeed is a dead field;
--   E11's MELEESPEED is actually the ply.MeleeDamageMul damage multiplier, see sh_mtfe11.lua:18).
--   So scale the timing fields per weapon instance, and restore them on class change / when someone else picks the weapon up, so others aren't affected.
--   ★ Timings only: AttackTimeLength (the hit window) is left as is, so hits aren't indirectly weakened.
--=====================================================================
if SERVER then
	local MELEE_FIELDS = { "AttackTime", "Attack2Time", "WaitTime1", "WaitTime2", "AnimTime1" }

	function MTFHD.ScaleMelee(wep, mul)
		if not IsValid(wep) then return end
		if wep.mtfhdMeleeMul == mul then return end

		local prev = wep.mtfhdMeleeMul or 1
		for _, k in ipairs(MELEE_FIELDS) do
			local v = wep[k]
			if isnumber(v) and v > 0 then
				wep[k] = v / prev * mul
			end
		end
		wep.mtfhdMeleeMul = mul
	end

	hook.Add("WeaponEquip", "MTFHD_MeleeSpeed", function(wep, ply)
		if not IsValid(wep) or not IsValid(ply) then return end

		local cfg = IsValid(ply) and MTFHD.IsActive(ply)
		local mul = cfg and cfg.PHY and cfg.PHY.MELEE_SPEED or 1

		if mul ~= 1 then
			MTFHD.ScaleMelee(wep, mul)
		elseif wep.mtfhdMeleeMul then
			MTFHD.ScaleMelee(wep, 1) -- picked up by another class -> restore
		end
	end)
end

--=====================================================================
-- Physique re-apply / pain bookkeeping (server only)
--=====================================================================
if SERVER then
	-- On spawn hg.organism.Clear resets every physique field, so re-apply here "after the clear"
	hook.Add("Player Spawn", "MTFHD_Buffs", function(ply)
		local cfg = MTFHD.SoldierCfg(ply)
		if not cfg then return end

		-- Defer one frame: wait for the core homigrad-organism Org Clear and homigrad-inventory
		-- to finish clearing stamina / armors, then re-apply physique and equipment, so load order can't overwrite them
		timer.Simple(0, function()
			if not IsValid(ply) or not MTFHD.SoldierCfg(ply) then return end
			MTFHD.ApplyBuffs(ply)
			MTFHD.GiveGear(ply)
			MTFHD.ZCSetName(ply)
		end)
	end)

	-- The core "Org Clear" (sv_organism.lua:5-59) hard-writes 100+ fields back to their defaults.
	-- Our hook registers later than the core "Main", so re-apply right here:
	--   · no longer relies on the Player Spawn timer to "guess" the ordering
	--   · cleaner than polling with our own timer (the core's own modules hook here as well)
	hook.Add("Org Clear", "MTFHD_BuffsOnClear", function(org)
		local owner = org and org.owner
		if not IsValid(owner) or not MTFHD.IsActive(owner) then return end
		MTFHD.ApplyBuffs(owner)
	end)

	-- ZB faction switch: restore the name/color when moving out of NU7; re-apply when moving back
	hook.Add("ZB_GettingRole", "MTFHD_RoleChange", function(ply, name)
		local cfg = MTFHD.SoldierCfg(ply)
		if not cfg then return end
		ply.mtfhd_role_name = name

		if name == cfg.display then
			MTFHD.ZCSetName(ply)
		else
			MTFHD.ZCRestoreName(ply)
		end
	end)

	-- Equipment restriction: the face slot only allows the gas mask (mask2); other masks / goggles / face-slot NVG are all rejected
	--   ★ Only checked for this package's classes (other players whose SoldierCfg is nil pass straight through, zero impact)
	hook.Add("CanEquipArmor", "MTFHD_ArmorRestrict", function(ply, equipment)
		local cfg = MTFHD.IsActive(ply)
		if not cfg then return end
		if not isstring(equipment) or not (hg and hg.GetArmorPlacement) then return end

		local name = string.Replace(equipment, "ent_armor_", "")
		local placement = hg.GetArmorPlacement(name)
		if placement == "face" and not MTFHD.IsFaceAllowed(cfg, name) then return false end
	end)

	-- The new equipment system (ent_new_armor_* / ent_new_nvg_base) goes through ENT:Wear
	--   and not hg.AddArmor / CanEquipArmor -> the face restriction above can't catch it.
	--   So wrap the core equipment base class's Wear here: this package's classes only allow the gas mask
	--   (classic mask2 is equipped automatically by GiveGear), and any new equipment occupying the FACE slot is refused.
	local function RestrictNewFaceWear()
		if MTFHD.EquipWearWrapped then return end

		local base = scripted_ents and scripted_ents.Get and scripted_ents.Get("ent_zcity_equipment_base")
		if not (base and isfunction(base.Wear)) then return end

		MTFHD.EquipWearWrapped = true

		local nativeWear = base.Wear
		local FACE_SLOT = ZC_ARMOR_SLOT_FACE or 5

		function base.Wear(self, entUser, ...)
			if IsValid(entUser) then
				local cfg = MTFHD.IsActive(entUser)
				if cfg then
					local slots = self.SlotOccupation
					if istable(slots) and slots[FACE_SLOT] then
						-- Whitelist: the commander may use Balistic Mask etc.; other new equipment occupying FACE is rejected
						local cls = self.GetClass and self:GetClass() or ""
						if not MTFHD.IsFaceAllowed(cfg, cls) then return end
					end
				end
			end

			return nativeWear(self, entUser, ...)
		end
	end
	RestrictNewFaceWear()
	timer.Simple(0, RestrictNewFaceWear) -- fallback: still wraps if the core equipment class registers later than this file

	-- face slot fallback: some paths (other addons writing ply.armors directly, old saves, dropped-item replacement, etc.)
	--   bypass hg.AddArmor / CanEquipArmor, so strip the wrong face item here.
	--   ★ Only handles players of this package's classes; doesn't call hg.DropArmor (which would drop an entity), clears the table + SyncArmor directly.
	local function EnforceFaceArmor(ply)
		if not IsValid(ply) then return end

		local cfg = MTFHD.IsActive(ply)
		local allowed = cfg and cfg.ARMOR and cfg.ARMOR.face
		if not allowed then return end

		local armors = ply.armors
		if not armors then return end

		local cur = armors["face"]
		if cur == nil or MTFHD.IsFaceAllowed(cfg, cur) then return end

		armors["face"] = nil
		if ply.SyncArmor then ply:SyncArmor() end
	end
	MTFHD.EnforceFaceArmor = EnforceFaceArmor

	--=================================================================
	-- Skin check: the current model must be the Nu-7 model referenced by this package, otherwise the whole set of mechanics stops
	--   Skin changed -> clear physique / remove armor / remove NVG / restore the name, and print an English console notice
	--   Back to Nu-7 -> auto-restore (physique / armor / NVG / name)
	--   Prints only on a state change, so spawn initialization doesn't spam
	--=================================================================
	function MTFHD.CheckSkin(ply)
		if not IsValid(ply) then return end

		local cfg = MTFHD.SoldierCfg(ply)
		if not cfg then
			ply.mtfhd_skinOK = nil
			return
		end

		local ok = ply:GetModel() == cfg.MODEL

		if ply.mtfhd_skinOK == nil then -- first record, silent
			ply.mtfhd_skinOK = ok
			return
		end
		if ply.mtfhd_skinOK == ok then return end
		ply.mtfhd_skinOK = ok

		if ok then
			MTFHD.ApplyBuffs(ply)
			MTFHD.GiveGear(ply)
			MTFHD.ZCSetName(ply)
			if MTFHD.EnsureGear then MTFHD.EnsureGear(ply) end

			print("[MTFHD] Nu-7 model detected for " .. tostring(ply:Nick()) .. " - MTF Nu-7 features enabled.")
			ply:PrintMessage(HUD_PRINTCONSOLE, "[MTFHD] Nu-7 model detected. MTF Nu-7 features enabled.")
		else
			MTFHD.ClearBuffs(ply)
			if MTFHD.RemoveArmor then MTFHD.RemoveArmor(ply, ply.PlayerClassName) end
			if MTFHD.RemoveGear then MTFHD.RemoveGear(ply) end
			MTFHD.ZCRestoreName(ply)

			print(string.format("[MTFHD] %s changed model to '%s' (not the Nu-7 model) - MTF Nu-7 features disabled.",
				tostring(ply:Nick()), tostring(ply:GetModel())))
			ply:PrintMessage(HUD_PRINTCONSOLE, "[MTFHD] Your player model is not the Nu-7 model. MTF Nu-7 features are disabled until you switch back.")
		end
	end

	hook.Add("Player Spawn", "MTFHD_FaceRestrict", function(ply)
		timer.Simple(0, function()
			EnforceFaceArmor(ply)
			MTFHD.CheckSkin(ply)
		end)
	end)
	hook.Add("PlayerInitialSpawn", "MTFHD_FaceRestrict", function(ply)
		timer.Simple(0.5, function()
			EnforceFaceArmor(ply)
			MTFHD.CheckSkin(ply)
		end)
	end)

	-- Low-frequency fallback sweep (every 5 seconds): face fallback + skin check; normally just a few table reads
	timer.Create("MTFHD_FaceRestrictSweep", 5, 0, function()
		for _, p in ipairs(player.GetAll()) do
			EnforceFaceArmor(p)
			MTFHD.CheckSkin(p)
		end
	end)

	--=================================================================
	-- Pain (copied from E11 NTF · sh_mtfe11.lua:564-589)
	--   Pain: org.painadd is the "pending pain" buffer the core sv_input:812 accumulates;
	--         sv_pain moves it into org.avgpain every tick -> so only reduce "the amount added this time",
	--         not the whole thing (scaling the whole thing makes sustained fire hurt less and less, and depends on snapshot timing).
	--   ★ Don't multiply org.pain directly: sv_pain:104 recalculates it from avgpain every tick,
	--     so the multiply is overwritten on the next tick (i.e. it never takes effect).
	--   Fear: not changed at all (original ZC behavior; the capping logic here has been removed)
	--=================================================================
	-- A living player or their fake corpse (downed) both count
	-- ★ Performance: damage events are a server-wide high-frequency path. It used to be "is it a player ? player : hg.RagdollOwner(ent)",
	--   which looked up the owner every time for NPCs / the world / other entities -> now only ragdolls are looked up.
	local function MTFHDOwner(ent)
		if not IsValid(ent) then return end

		if ent:IsPlayer() then
			if MTFHD.SOLDIERS[ent.PlayerClassName] then return ent end
			return
		end

		if not ent:IsRagdoll() then return end
		local ply = hg.RagdollOwner and hg.RagdollOwner(ent)
		if IsValid(ply) and MTFHD.SOLDIERS[ply.PlayerClassName] then return ply end
	end

	-- Pain snapshot: this hook runs before the core writes this damage into org.painadd (sv_input:812)
	hook.Add("PreHomigradDamage", "MTFHD_PainSnapshot", function(ply)
		local owner = MTFHDOwner(ply)
		local org = owner and owner.organism
		if org then org.mtfhd_painBefore = org.painadd or 0 end
	end)

	hook.Add("HomigradDamage", "MTFHD_Toughness", function(ply)
		local owner = MTFHDOwner(ply)
		local org = owner and owner.organism
		if not org then return end

		-- Pain resistance: only reduce the newly added part, so sustained fire doesn't hurt less and less
		local before = org.mtfhd_painBefore
		if before then
			local painadd = org.painadd or 0
			if painadd > before then
				local scfg = MTFHD.IsActive(owner)
				local pmul = scfg and ((scfg.PHY or {}).PAINMUL or 1) or 1
				org.painadd = before + (painadd - before) * pmul
			end
			org.mtfhd_painBefore = nil
		end
	end)

end

--=====================================================================
-- Footsteps: copied from SWAT (sh_swat.lua:51-67) -> zcitysnd/player/footsteps_military/
--   HG_PlayerFootstep is a server-only hook (sh_footsteps.lua:58):
--   returning a truthy value = the core no longer uses the default footstep.
--   ★ Path resolution is cached per original sound: string.Replace + SoundDuration don't need recomputing on every step
--=====================================================================
if SERVER then
	local footstepCache = {}

	hook.Add("HG_PlayerFootstep", "MTFHD_Footsteps", function(ply, pos, foot, sound, volume, rf)
		if not (IsValid(ply) and ply:Alive() and MTFHD.IsActive(ply)) then return end

		local ent = hg.GetCurrentCharacter(ply)
		if ply:IsWalking() or ply:Crouching() or ent ~= ply then return end

		local snd = footstepCache[sound]
		if snd == nil then
			snd = "zcitysnd/" .. string.Replace(sound, "player/footsteps", "player/footsteps_military/")
			if SoundDuration(snd) <= 0 then snd = sound end -- fall back to the original sound if the file is missing
			footstepCache[sound] = snd
		end

		EmitSound(snd, pos, ply:EntIndex(), CHAN_AUTO, volume, 75, nil, changePitch(math.random(95, 105)))
		return true
	end)
end

--=====================================================================
-- Client: warn once when the model is missing locally (subscription link; only speaks up when it's missing)
--=====================================================================
if CLIENT then
	hook.Add("InitPostEntity", "MTFHD_ModelWarn", function()
		local cfg = MTFHD.SOLDIERS[MTFHD.DEFAULT_SOLDIER]
		if MTFHD.HasModelAddon(cfg) then return end

		print("[MTFHD] 本地未挂载 Nu-7 模型，MTF HD 会显示 ERROR 模型")
		chat.AddText(Color(255, 160, 160), "[MTFHD] 缺少 Nu-7 模型，请订阅：https://steamcommunity.com/sharedfiles/filedetails/?id=" .. ((cfg and cfg.MODEL_WSID) or ""))
	end)

	-- For verification: client console mtfhd_recoil -> prints the local organism's recoil multiplier
	--   after switching to this class it should be 0.8; if it's still 1, the sync didn't land
	if not MTFHD._cmdRecoil then
		MTFHD._cmdRecoil = true
		concommand.Add("mtfhd_recoil", function()
			local lply = LocalPlayer()
			if not IsValid(lply) then return end
			local org = lply.organism
			print("[MTFHD] 客户端 recoilmul =", org and org.recoilmul or "nil")
		end)
	end

	-- Grappling hook compatibility layer (copied from E11): the core weapon_grapplinghook uses `if self.DatWorldModel then`,
	-- which can't detect a NULL entity, so DrawModel errors every frame once it breaks; this only wraps it, with no permanent Think
	do
		local tries = 0
		local function PatchGrapple()
			local swep = weapons.GetStored("weapon_grapplinghook")
			if not swep or not isfunction(swep.DrawWorldModel) then
				tries = tries + 1
				if tries < 8 then timer.Simple(2, PatchGrapple) end
				return
			end
			if swep.MTFHD_GrapplePatched then return end
			swep.MTFHD_GrapplePatched = true

			local origDraw = swep.DrawWorldModel
			local warned = false
			function swep:DrawWorldModel()
				if self.DatWorldModel ~= nil and not IsValid(self.DatWorldModel) then
					self.DatWorldModel = nil
				end
				local ok, err = pcall(origDraw, self)
				if not ok then
					self.DatWorldModel = nil
					if not warned then
						warned = true
						print("[MTFHD] Grappling Hook 渲染异常已拦截: " .. tostring(err))
					end
				end
			end
		end
		PatchGrapple()
	end
end

--=====================================================================
-- Test command: console mtfhd_class [player name/SteamID] [class key, default Soldier]
--   e.g. mtfhd_class "John" MTFNU7MachineGunner
--=====================================================================
if SERVER then
	if not MTFHD._cmdClass then
		MTFHD._cmdClass = true
		concommand.Add("mtfhd_class", function(ply, cmd, args)
			local target = IsValid(ply) and ply or nil

			if args[1] then
				for _, p in ipairs(player.GetAll()) do
					if p:Nick() == args[1] or p:SteamID() == args[1] then
						target = p
						break
					end
				end
			end
			if not IsValid(target) then return end

			local classKey = args[2] or MTFHD.DEFAULT_SOLDIER
			if not MTFHD.SOLDIERS[classKey] then
				if IsValid(ply) then
					ply:ChatPrint("可用兵种: " .. table.concat((function()
						local keys = {}
						for k in pairs(MTFHD.SOLDIERS) do keys[#keys + 1] = k end
						table.sort(keys)
						return keys
					end)(), ", "))
				end
				return
			end

			target:SetPlayerClass(classKey, { bNoEquipment = false })
			if IsValid(ply) then
				ply:ChatPrint("Changed class of " .. target:Name() .. " to " .. classKey)
			end
		end)
	end
end

return MTFHD

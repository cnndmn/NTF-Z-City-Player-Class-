--[[=====================================================================
	MTF E11 "Nine-Tailed Fox" - class main file
	Appearance / body stats / damage & movement speed / footsteps / loadout /
	armor equipping / NVG + headset.
	The armor system lives in sh_mtfe11_armor.lua; voice lives in
	sh_mtfe11_voice.lua (the old gear file has been merged into this one).

	NOTE - three traps:
	  1) stamina is a TABLE (org.stamina); the drain multiplier is a PLAYER
	     field (StaminaExhaustMul).
	  2) equipment is dispatched by self:PlayerClassEvent("GiveEquipment", ...);
	     never call it manually.
	  3) crouching is ply:Crouching(); there is no ply:IsCrouching().
=====================================================================]]

MTFE11 = MTFE11 or {}

MTFE11.CLASS_NAME = "MTFE11" -- registered class name; commands and checks use it

MTFE11.CFG = {
	-- Core body stats (written straight into organism fields; idempotent)
	RECOILMUL      = 0.74, -- recoil multiplier 0.74
	MELEESPEED     = 1.35, -- melee damage multiplier -> ply.MeleeDamageMul (base default 1; NOT org.meleespeed)
	-- Health is fully owned by the base: default 5000 + natural regen, never overwritten
	BLEEDINGMUL    = 0.88, -- bleeding rate multiplier (base default 1) -> 12% slower
	LEGSTRENGTH    = 1.25, -- leg strength (org.legstrength, base default 1)

	-- Pain intake multiplier (fear is untouched: E11 uses the base fear logic; the
	-- damage multiplier was already 1.0 and was removed)
	PAINMUL        = 0.85, -- pain resistance: newly added pain per hit x0.85 (cuts the org.painadd delta)

	-- Armor absorption: a bullet/buckshot that hits one of our plates has its
	-- impact force x0.72; its final health damage x0.72 ONLY if the plate blocks
	-- it. A penetrated bullet keeps full damage. Everything else (bleeding / pain
	-- / shock / organ / headshot / wound) stays full.
	ARMOR_BLUNT_KEEP = 0.72,

	-- Gas protection is not a custom hook: we simply equip the native Z-City
	-- mask2 (the base only accepts that one, sv_input.lua:1240).

	-- Stamina cap belongs to the base (range=180, max recomputed every frame);
	-- we only write the regen multiplier.
	STAMINA_REGEN  = 1.07, -- base default 1 -> +7% (independent of speed; only affects stamina regen)

	-- Movement speed +11%
	SPEED_MUL      = 1.11,
}

--=====================================================================
-- Model: external reference only (Workshop 2900942625); no model/materials are
-- bundled (copyright). Registration is in lua/autorun/mwiireyesdeadnight.lua.
-- Skeleton is still ValveBiped.Bip01_*.
--=====================================================================
local MODEL_PATH = "models/scp_cb_hd/humans/mtf/mtf_e11_pm.mdl"

local CLASS_NAME = MTFE11.CLASS_NAME
local CFG = MTFE11.CFG

-- Ownership check: either PlayerClassName or mtfe11_class counts as E11.
--   NOTE: defined only here (and shared with the armor file) to avoid five
--   hand-written copies drifting apart.
local function IsMTF(ent)
	return IsValid(ent) and (ent.PlayerClassName == CLASS_NAME or ent.mtfe11_class == CLASS_NAME)
end
E11NTF.IsMTF = IsMTF

--=====================================================================
-- Appearance check: the player must use this addon's E11 model.
--   NOTE: if the player changes their skin through the Z-City appearance menu,
--   the whole class goes dormant (body stats / armor reduction / pain
--   reduction / speed / footsteps / voice / NVG toggle all stop working).
--   Switching back to the E11 appearance restores everything automatically and
--   prints an English console notice.
--=====================================================================
local MODEL_LOWER = string.lower(MODEL_PATH)
local function ModelOK(ent)
	if not IsValid(ent) then return false end
	local m = ent:GetModel()
	if m == MODEL_PATH then return true end -- common path: direct compare, zero allocation
	return isstring(m) and string.lower(m) == MODEL_LOWER
end
E11NTF.MODEL_PATH = MODEL_PATH
E11NTF.ModelOK = ModelOK

--=====================================================================
-- Z-City display name prefix + name color (only inside Z-City; the native GMod
-- name is untouched).
--   The base fake/cl_fake.lua:567-579 defines GetPlayerName() =
--   GetNWString("PlayerName",""); zchat uses GetNWString("PlayerName",
--   ply:Nick()); SWAT / Metrocop / Combine classes also set their display name
--   with SetNWString("PlayerName", ...) inside their CLASS.On.
--   NOTE: the prefix is only this NW string; ply:Nick() (native GMod name /
--   scoreboard / Steam name) is unaffected.
--   NOTE: NWString is plain text and cannot carry color, so color goes through
--   the base PlayerColor (NWVector): cl_hud.lua:380 local name / cl_chat.lua:21
--   chat / zchat/sh_chat.lua:260 console. Rebel / SWAT / Combine classes also
--   color themselves with SetPlayerColor inside CLASS.On.
--   It only tints attachments marked bSetColor (new_appearance/cl_init.lua:155),
--   not the player model itself.
--=====================================================================
local ZC_NAME_COLOR = Color(101, 67, 33) -- dark brown #654321 (use 139,69,19 saddle brown if too dark)

-- First entry is the current prefix, the rest are legacy prefixes (so a hot
-- reload never stacks two prefixes).
local ZC_NAME_PREFIXES = { "{MTF E11 NTF} ", "E11 Nine-tailed fox " }
local ZC_NAME_PREFIX   = ZC_NAME_PREFIXES[1]

-- Get the Z-City display name BEFORE the prefix; fall back to the native name
-- if never set (Nick is only read, never modified).
local function ZCBaseName(ply)
	local base = ply:GetNWString("PlayerName", "")
	if base == "" then return ply:Nick() end
	-- Avoid double prefixes (e.g. if another path already added one)
	for _, pre in ipairs(ZC_NAME_PREFIXES) do
		if string.sub(base, 1, #pre) == pre then return string.sub(base, #pre + 1) end
	end
	return base
end

local function ZCSetName(ply)
	-- Record the original name only on first entry; a repeated On (respawn) does
	-- not treat the prefixed name as the original.
	if ply.mtfe11_zc_base_name == nil then
		ply.mtfe11_zc_base_name = ZCBaseName(ply)
	end
	ply:SetNWString("PlayerName", ZC_NAME_PREFIX .. ply.mtfe11_zc_base_name)
end

local function ZCRestoreName(ply)
	if ply.mtfe11_zc_base_name == nil then return end
	-- Restore the Z-City display name from before E11 -> other states keep their name
	ply:SetNWString("PlayerName", ply.mtfe11_zc_base_name)
	ply.mtfe11_zc_base_name = nil
end

local CLASS = player.RegClass(CLASS_NAME)

CLASS.CanEmitRNDSound = false -- no random chatter (keeps E11 out of civilian voice lines)

--=====================================================================
-- Appearance
--=====================================================================
local function ApplyAppearance(self)
	if not IsValid(self) then return end
	-- Warn when the external model is not mounted (util.IsValidModel is more
	-- accurate than file.Exists: the file existing does not mean it can load).
	if not util.IsValidModel(MODEL_PATH) then
		print("[E11NTF] Model not mounted (external addon required): " .. MODEL_PATH)
	end
	self:SetModel(MODEL_PATH)
end

--=====================================================================
-- Body stat buffs: write organism fields directly (idempotent)
--=====================================================================
local function ApplyBuffs(ply)
	local org = ply.organism
	if not org then return end

	-- Stamina: only the regen multiplier; range / max are hard base caps we do
	-- not overwrite.
	if org.stamina then org.stamina["regen"] = CFG.STAMINA_REGEN end

	-- Resistance / body stat fields (the base reads them as "xxx or 1")
	org.recoilmul      = CFG.RECOILMUL
	org.bleedingmul    = CFG.BLEEDINGMUL
	org.legstrength    = CFG.LEGSTRENGTH

	-- Only the fields above; do not overwrite strong base state fields and do not
	-- add back "flip one boolean" switches.
	-- Melee uses the player-level ply.MeleeDamageMul (org.meleespeed is a dead
	-- base field nothing consumes).
	ply.MeleeDamageMul = CFG.MELEESPEED
end

-- Buff re-apply: organism may be created a frame after this runs -> retry
-- 0.1s x 10 so we never gamble on fixed timing.
--   (Pattern borrowed from NU7 sh_mtfhd.lua:430 and the base Gordon createhev:
--   write immediately when available.)
local function ApplyBuffsWhenReady(ply, tries)
	if not IsMTF(ply) then return end -- stop retrying after a class change / death
	if ply.organism then
		ApplyBuffs(ply)
		return
	end
	tries = (tries or 0) + 1
	if tries <= 10 then
		timer.Simple(0.1, function() ApplyBuffsWhenReady(ply, tries) end)
	end
end

--=====================================================================
-- Armor equipping (torso + head)
--=====================================================================
local function ApplyArmor(ply)
	if not IsValid(ply) then return end
	ply.armors = ply.armors or {}
	ply.armors_health = ply.armors_health or {}

	ply.armors["torso"] = "mtfe11_armor"
	ply.armors["head"]  = "mtfe11_helmet"
	ply.armors_health["mtfe11_armor"] = 1   -- full durability (durability is infinite, see sh_mtfe11_armor.lua)
	ply.armors_health["mtfe11_helmet"] = 1

	if ply.SyncArmor then ply:SyncArmor() end
end

--=====================================================================
-- Face slot restriction (pattern from NU7 HD: CanEquipArmor hook + fallback cleanup)
--   E11 may only wear the gas mask (mask2); every other mask / goggles / face
--   NVG (e.g. T-7 thermal, thermalvision1) is rejected.
--   NOTE: only E11 players are checked; other players' equipment flow is untouched.
--=====================================================================
local FACE_ARMOR = "mask2"

-- Face slot fallback: other addons writing ply.armors directly (old saves, loot
-- replacement, class leftovers) bypass hg.AddArmor -> strip the wrong face piece
-- here (clear the table + SyncArmor only; do not drop the entity).
local function EnforceFaceArmor(ply)
	if not IsMTF(ply) or not ModelOK(ply) then return end
	local armors = ply.armors
	if not armors then return end
	local cur = armors["face"]
	if cur == nil or cur == FACE_ARMOR then return end
	armors["face"] = nil
	if ply.SyncArmor then ply:SyncArmor() end
end

--=====================================================================
-- NVG + headset
--   NVG     = ent_new_nvg_base (base new-equipment system, EYES slot) -> it does
--             not occupy the face slot, so the face slot stays available for the
--             gas mask (mask2); no more either/or.
--   Headset = headphones1 (base ears slot, a classic armor; MSA Sordin Supreme
--             PRO-X/L; the radio is provided by weapon_walkie_talkie).
--   Equipped / displayed / removable normally: not hidden, no interception.
--   Toggle: the radial entry only appears while the new NVG is worn; a click
--   flips the network var directly (skipping the base 0.6s delay).
--   Grant entry: CLASS.GiveEquipment below; respawn re-grant in MTFE11_Rebuff
--   on "Player Spawn".
--=====================================================================
local NVG_ENT   = "ent_new_nvg_base"
local EYES_SLOT = ZC_ARMOR_SLOT_EYES or 6
local HEADSET   = "headphones1"

-- Find the NVG by EYES slot (works on both realms)
local function FindNVG(ply)
	if not ply.GetEquipmentBySlot then return nil end
	local ent = ply:GetEquipmentBySlot(EYES_SLOT)
	if IsValid(ent) and ent:GetClass() == NVG_ENT then return ent end
	return nil
end

-- Remove the built-in NVG: clean the NetVars first, then delete the entity
-- (otherwise the radial loop would later index a removed entity and error).
--   NOTE: only remove the one WE issued (tagged mtfe11_builtin in EnsureGear):
--   hg.ExplodeHead is a global wrapper that calls this for any headshot entity,
--   so without the tag it would delete other players' shop/class NVGs too.
local function RemoveNVG(ent)
	if not IsValid(ent) then return end
	local nvg = FindNVG(ent)
	if not IsValid(nvg) or not nvg.mtfe11_builtin then return end

	local list = ent:GetNetVar("zc_equipment", {})
	table.RemoveByValue(list, nvg:EntIndex())
	ent:SetNetVar("zc_equipment", list)

	local bySlot = ent:GetNetVar("zc_equipment_slot", {})
	bySlot[EYES_SLOT] = nil
	ent:SetNetVar("zc_equipment_slot", bySlot)

	nvg:Remove()
end

local EnsureGear -- file-level local: needed by GiveEquipment and the respawn hook

if SERVER then
	-- Face slot restriction via the base CanEquipArmor hook (hg.AddArmor:58
	-- calls it and rejects on false).
	--   NOTE: only E11 is checked, and equipment may arrive as "ent_armor_mask2",
	--   so strip the prefix before resolving the slot.
	hook.Add("CanEquipArmor", "MTFE11_ArmorRestrict", function(ply, equipment)
		if not IsValid(ply) or ply.PlayerClassName ~= CLASS_NAME then return end
		if not isstring(equipment) or not (hg and hg.GetArmorPlacement) then return end
		local name = string.Replace(equipment, "ent_armor_", "")
		if hg.GetArmorPlacement(name) == "face" and name ~= FACE_ARMOR then return false end
	end)

	-- Headset goes through the base hg.AddArmor: runs CanEquipArmorPiece /
	-- CanEquipArmor / whitelistClasses / SyncArmor.
	local function EquipArmor(ply, id)
		if not hg.AddArmor then return end
		if hg.AddArmor(ply, id) then
			ply.armors_health = ply.armors_health or {}
			ply.armors_health[id] = 1
		end
	end

	EnsureGear = function(ply)
		if not IsValid(ply) or not ply:IsPlayer() then return end
		ply.armors = ply.armors or {}

		-- NVG: if the EYES slot is occupied by something else, unwear it first so
		-- two items never coexist.
		if not IsValid(FindNVG(ply)) then
			local occ = ply:GetEquipmentBySlot(EYES_SLOT)
			if IsValid(occ) and occ.GetClass and occ:GetClass() ~= NVG_ENT and occ.Unwear then
				occ:Unwear(ply)
			end
			local nvg = ents.Create(NVG_ENT)
			if IsValid(nvg) then
				nvg:SetPos(ply:GetPos()) -- set a position first so Spawn does not log "Crazy origin"
				nvg:Spawn()
				nvg:Wear(ply) -- normal wear: writes the zc_equipment array and slot mapping
			end
		end

		-- Ownership tag: only the one we issued (RemoveNVG relies on it so it can
		-- never delete another player's NVG).
		local worn = FindNVG(ply)
		if IsValid(worn) then worn.mtfe11_builtin = true end

		-- Gas mask (face slot): strip a wrong face piece first, then put on mask2
		--   (the base gas check only accepts mask2, see sv_input.lua:1240).
		EnforceFaceArmor(ply)
		if ply.armors["face"] ~= FACE_ARMOR then EquipArmor(ply, FACE_ARMOR) end
		if ply.armors["ears"] ~= HEADSET then EquipArmor(ply, HEADSET) end

		if not ply.mtfe11_gear_reported then
			ply.mtfe11_gear_reported = true
			print(string.format("[E11NTF] gear issued: nvg=%s face=%s ears=%s",
				IsValid(FindNVG(ply)) and "OK" or "MISSING",
				tostring(ply.armors["face"]), tostring(ply.armors["ears"])))
		end
	end

	-- The face slot only allows mask2 (CanEquipArmor hook + EnforceFaceArmor, above).
	-- NOTE: the built-in NVG is NOT locked: wearing/removing/swapping/dropping all
	-- go through the base ENT:CanWear / Use / Unwear (on slot conflicts the base
	-- unwears the old item and wears the new one); EnsureGear re-issues it on
	-- respawn. Pattern from the Nu-7 HD sh_mtfhd_gear.lua:9 - do not wrap the
	-- equipment prototype, one less global intrusion.

	-- Headshot: the NVG goes with the head (on death it has already been moved to
	-- the corpse by ItemsTransfered, so we just delete it here).
	local explodeWrapped = false
	local function WrapExplodeHead()
		if explodeWrapped or not hg.ExplodeHead then return end
		explodeWrapped = true
		local orig = hg.ExplodeHead
		function hg.ExplodeHead(ent, ...)
			local res = orig(ent, ...)
			-- The base only sets headexploded inside timer.Simple(0), so delete one frame later
			timer.Simple(0, function()
				RemoveNVG(ent)
			end)
			return res
		end
	end
	WrapExplodeHead()
	hook.Add("InitPostEntity", "MTFE11_WrapExplode", WrapExplodeHead)

	--=====================================================================
	-- New NVG toggle (only serves the E11 player's own ent_new_nvg_base)
	--   The base Enable() waits 0.6s and then TOGGLES (ent_new_nvg_base.lua:89-102),
	--   so double clicks cancel each other -> here we flip the network var
	--   directly, effective on click.
	--   NOTE: only reads the entity in THIS player's EYES slot; legacy
	--   nightvision1 / other mods' NVGs are never touched - their toggle stays
	--   with the base 9NVG or that mod's own entry.
	--=====================================================================
	if util and util.AddNetworkString then
		util.AddNetworkString("mtfe11_nvg_toggle")
	end

	net.Receive("mtfe11_nvg_toggle", function(len, ply)
		if not IsValid(ply) or ply.PlayerClassName ~= CLASS_NAME then return end
		if not ModelOK(ply) then return end -- not the E11 model -> NVG toggle ignored
		if not ply:Alive() or not ply.organism or ply.organism.otrub then return end

		local nvg = FindNVG(ply)
		if not IsValid(nvg) or not nvg.SetEnabled then return end

		local on = nvg.GetEnabled and nvg:GetEnabled()
		nvg:SetEnabled(not on)
		if nvg.SetBlurAfterNVG then nvg:SetBlurAfterNVG(8) end -- keep the base's opening blur
		if hg and hg.RunZManipAnim then
			hg.RunZManipAnim(ply, "visordown", on, on and 1 or 1.5)
		end
	end)
end

--=====================================================================
-- Radial entry: only shows while the NEW NVG is actually worn.
--   Legacy nightvision1 / other mods' NVGs -> we add no entry; the base 9NVG
--   or that mod's own entry handles them.
--=====================================================================
if CLIENT then
	local function SendNVGToggle()
		net.Start("mtfe11_nvg_toggle")
		net.SendToServer()
	end

	hook.Add("radialOptions", "MTFE11_NvgToggle", function()
		local ply = LocalPlayer()
		if not IsValid(ply) or not ply:Alive() then return end
		if ply.PlayerClassName ~= CLASS_NAME then return end
		if not ModelOK(ply) then return end -- not the E11 model -> no NVG toggle entry

		local org = ply.organism or {}
		if org.otrub or org.canmove == false then return end

		-- NOTE: the only criterion is "is the EYES slot our new NVG?":
		-- if not, add nothing (leave the radial to the base / other mods).
		local nvg = FindNVG(ply)
		if not IsValid(nvg) then return end

		hg.radialOptions = hg.radialOptions or {}
		hg.radialOptions[#hg.radialOptions + 1] = {
			[1] = function(mouseClick)
				if mouseClick == 1 then SendNVGToggle() end
			end,
			[2] = "Night Vision: " .. ((nvg.GetEnabled and nvg:GetEnabled()) and "ON" or "OFF"),
		}
	end)
end

--=====================================================================
-- Class enter / leave
--=====================================================================
function CLASS.Off(self)
	if CLIENT then return end

	self.mtfe11_class = nil
	self.mtfe11_modelOK = nil   -- appearance-check state is cleared with the class
	self.MeleeDamageMul = nil    -- restore the base default (read sites use "or 1")
	ZCRestoreName(self)          -- remove the Z-City display prefix, restore the pre-class name

	-- Restore the name color from before E11:
	--   only some base classes (rebel / swat / combine ...) set their own
	--   PlayerColor; switching to an uncolored class (or leaving) would otherwise
	--   keep the dark brown.
	if self.mtfe11_zc_base_color then
		self:SetPlayerColor(self.mtfe11_zc_base_color)
		self.mtfe11_zc_base_color = nil
	end

	-- The headset is a classic armor, cleared together with self.armors
	self.armors = {}
	if self.SyncArmor then self:SyncArmor() end

	-- The NVG lives in the new equipment system (zc_equipment array) and is not
	-- cleared with armors -> remove it actively.
	RemoveNVG(self)

	-- Restore stamina / body stat fields (health was never overwritten; delay a
	-- frame until the organism is ready)
	timer.Simple(0, function()
		if not IsValid(self) then return end
		local org = self.organism
		if not org then return end
		org.recoilmul = nil
		org.legstrength = nil
		-- NOTE: must be 1, not nil: sv_blood.lua:116 multiplies org.bleedingmul
		-- without an "or 1" fallback, so nil would break arithmetic when the
		-- player bleeds after a class change.
		org.bleedingmul = 1
		-- Restore the base stamina regen default 1 (range was never overwritten)
		if org.stamina then org.stamina["regen"] = 1 end
	end)
end

function CLASS.On(self, subClass)
	if CLIENT then return end

	-- Ownership marker (used by damage/speed hooks; shared code uses PlayerClassName,
	-- which the base keeps in sync)
	self.mtfe11_class = CLASS_NAME

	ApplyAppearance(self)
	-- Assume the appearance is correct initially; if an appearance addon swaps the
	-- model afterwards, MTFE11_OrgTick (Org Tick, checks every 0.33s) disables the
	-- class passives and prints a console notice.
	self.mtfe11_modelOK = true
	-- After appearance is applied: if the base appearance flow writes a display
	-- name, add the prefix based on the final result here.
	ZCSetName(self)
	-- Name color (dark brown): the base colors names only via PlayerColor, not NWString.
	--   Record the color from before entering; restore it on class change (only
	--   some base classes color themselves).
	if self.mtfe11_zc_base_color == nil then
		self.mtfe11_zc_base_color = self:GetPlayerColor()
	end
	self:SetPlayerColor(ZC_NAME_COLOR:ToVector())

	-- Body buffs + armor equip (ApplyBuffsWhenReady retries when the organism is
	-- not created yet)
	timer.Simple(0, function()
		if not IsValid(self) or self.mtfe11_class ~= CLASS_NAME then return end
		ApplyBuffsWhenReady(self)
		ApplyArmor(self)
	end)

	-- NOTE: spawn loadout - the base does NOT call CLASS.GiveEquipment
	-- automatically; every class dispatches it explicitly inside its own On
	-- (base sh_refuge.lua:261 / sh_rebel.lua:246).
	--   PlayerClassEvent is implemented as CLASS[name](self, ...)
	--   (sh_tier_0.lua:9-13).
	--   NOTE: do NOT write self:GiveEquipment(...) - self is the player while the
	--   method lives on the CLASS table, which errors with "attempt to call method
	--   'GiveEquipment' (a nil value)".
	if not (type(subClass) == "table" and subClass.bNoEquipment) then
		self:PlayerClassEvent("GiveEquipment", self.subClass)
	end
end

--=====================================================================
-- Illustrated loadout: throwables / medical items / melee (issued together with
-- the P90 and Glock).
--   NOTE: all these SWEPs come from the Z-City base; this file only calls
--   ply:Give(...) by class name - it does not reference, copy or modify any
--   external addon file or asset.
--   NOTE: GiveIfExists checks registration via weapons.GetStored, so a missing
--   addon is skipped silently, unknown SWEPs never error, and the rest of the
--   loadout still goes out.
--   NOTE: the right-hand comments are the display names from screenshots, handy
--   for cross-checking; editing the list affects no core stat.
--=====================================================================
MTFE11.EXTRA_LOADOUT = {
	-- Throwables / explosives
	"weapon_hg_rgd_tpik",           -- RGD-5 (base; replaces the old Eihandgranate, drops the waz dependency)
	"weapon_hg_f1_tpik",            -- F1 (base)
	"weapon_hg_flashbang_tpik",     -- Flashbang (base)
	"weapon_traitor_ied",           -- Improvised Explosive C / IED (base, cardboard-box C4)
	"weapon_hg_smokenade_tpik",     -- Saltpeter Smoke Bomb (base; replaces the old M18, fully drops the waz dependency)
	"weapon_hg_type59_tpik",        -- Type-59 Grenade (base)
	-- Medical (all built into the Z-City base; no fan medical mod referenced)
	"weapon_bandage_sh",            -- Bandage
	"weapon_bigbandage_sh",         -- Big bandage
	"weapon_betablock",             -- Beta-Blocker
	"weapon_bloodbag",              -- Bloodbag
	"weapon_needle",                -- Decompression needle
	"weapon_adrenaline",            -- Epinephrine Autoinjector
	"weapon_fentanyl",              -- Fentanyl
	"weapon_mannitol",              -- Mannitol
	"weapon_medkit_sh",             -- Medkit
	"weapon_morphine",              -- Morphine
	"weapon_naloxone",              -- Naloxone
	"weapon_painkillers",           -- Painkillers
	"weapon_thiamine",              -- Thiamine
	"weapon_tourniquet",            -- Tourniquet
	-- Melee
	"weapon_sogknife",              -- SOG SEAL 2000 (base)
	-- Tools
	"weapon_grapplinghook",         -- Grappling Hook (base)
	"weapon_walkie_talkie",         -- Walkie-talkie (base, replaces headset radio)
	-- Firearms
	"weapon_taser",                 -- Taser X26 (base)
}

local function GiveIfExists(ply, class)
	if weapons.GetStored(class) then
		ply:Give(class)
	end
end

--=====================================================================
-- Spawn loadout (called by CLASS.On above through PlayerClassEvent)
--   NOTE: pattern mirrors the base rebel class: sh_rebel.lua:245-247 dispatches
--   PlayerClassEvent("GiveEquipment", ...) inside On, and
--   CLASS.GiveEquipment at :298 issues with self:Give(...). Weapons / NVG /
--   headset / illustrated supplies all flow from this single entry.
--   NOTE: the gas mask is not issued here - the class is already gas-immune via
--   its mask2 equip path, so it does not need a second face-slot item.
--=====================================================================
function CLASS.GiveEquipment(self, subClass)
	local ply = self

	-- Primary weapons
	ply:Give("weapon_p90")
	ply:Give("weapon_glock18c")
	ply:Give("weapon_hands_sh")

	-- Illustrated supplies (missing addons are skipped, no errors)
	for _, class in ipairs(MTFE11.EXTRA_LOADOUT) do
		GiveIfExists(ply, class)
	end

	-- The base gives the taser only one magazine with no spare ammo
	-- (Primary.DefaultClip=1); follow the base habit of topping up taser ammo
	-- (the old sv_criresp.lua was removed in the new build, but GiveAmmo into
	-- "Taser Cartridge" still works).
	local taser = ply:GetWeapon("weapon_taser")
	if IsValid(taser) then
		ply:GiveAmmo(4, taser:GetPrimaryAmmoType(), true)
	end

	-- NVG (EYES new equipment system) + headset (ears headphones1)
	--   EnsureGear is the server-side function above, idempotent; nil on the
	--   client, so the nil check is required.
	if EnsureGear then EnsureGear(ply) end
end

-- CLASS.Think is intentionally not defined: the base PlayerClassEvent
-- (sh_tier_0.lua:9-13) nil-checks it; health and stamina caps are managed by the
-- base every frame, so the class needs no per-frame hook.

--=====================================================================
-- Movement speed x1.35 (registered on both realms, HG_MovementCalc_2, same as GOC)
--   NOTE: the value comes from CFG.SPEED_MUL; edit CFG, not this hook.
--=====================================================================
local SPEED_MUL = CFG.SPEED_MUL
hook.Add("HG_MovementCalc_2", "MTFE11_Speed", function(mul, ply, cmd, mv)
	if not IsValid(ply) or ply.PlayerClassName ~= CLASS_NAME then return end
	if not ModelOK(ply) then return end -- not the E11 model -> no speed bonus

	mul[1] = (mul[1] or 1) * SPEED_MUL
end)

if SERVER then
	-- Hoist the pain multiplier into a local: every bullet uses it, avoid a table
	-- lookup per call (CFG is static).
	local PAINMUL = CFG.PAINMUL

	-- Ownership check (uses the mtfe11_class marker set in On)
	--   NOTE: not the E11 model -> treat the class as inactive (restored when the
	--   skin is switched back).
	local function GetMTFPly(ent)
		local ply = ent:IsPlayer() and ent or (hg.RagdollOwner and hg.RagdollOwner(ent))
		if not IsValid(ply) or not ply:IsPlayer() then return end
		if ply.mtfe11_class ~= CLASS_NAME then return end
		if not ModelOK(ply) then return end
		return ply
	end

	--=====================================================================
	-- Pain snapshot: PreHomigradDamage is the first hook of the base damage chain
	-- (sv_input.lua:612) and runs before the base adds this hit's pain
	-- (sv_input:812). Record org.painadd + frame time here so HomigradDamage can
	-- cut only the newly added part.
	--   NOTE: armor absorption is settled in sh_mtfe11_armor.lua - impact force in
	--   the plate callback, the final health-damage scale in HomigradDamage (after
	--   the base's dmg_before snapshot / organ trace / affliction / wound), so this
	--   hook no longer touches dmgInfo at all. Only the pain snapshot remains here.
	--   NOTE: synchronous: no timer, network, cooldown or per-frame cache; the
	--   frame-time check prevents a stale snapshot from later melee/fall damage.
	--=====================================================================
	hook.Add("PreHomigradDamage", "MTFE11_MainResist", function(ply, dmgInfo)
		if not IsValid(dmgInfo) then return end
		local mtfPly = GetMTFPly(ply)
		if not mtfPly then return end
		local org = mtfPly.organism
		if org then
			org.mtfe11_painBefore = org.painadd or 0
			org.mtfe11_painFrame  = CurTime()
		end
	end)

	--=====================================================================
	-- Pain (uses the base organ fields; no new fields invented)
	--   Pain: org.painadd is the base "pending pain" buffer accumulated at
	--   sv_input:812; sv_pain moves it into org.avgpain every tick -> we only cut
	--   the NEWLY added part of this buffer.
	--   NOTE: why not just multiply org.pain: org.pain is recomputed by sv_pain
	--   from avgpain every tick, so a multiplication is overwritten next tick
	--   (the old approach did nothing).
	--   NOTE: fear is left completely alone - E11 uses the base logic (sv_pulse
	--   recomputes it every tick).
	--   NOTE: three paths covered:
	--     1) main chain (bullets/blasts/slashes...) -> same-frame Pre snapshot,
	--        exact per shot
	--     2) melee etc. calling HomigradDamage directly -> per-tick baseline
	--        (MTFE11_OrgTick)
	--     3) fall / physical impact -> wrapped hg.velocityDamage (the base adds
	--        pain inside it)
	--=====================================================================
	hook.Add("HomigradDamage", "MTFE11_Toughness", function(ply, dmgInfo, hitgroup, ent, harm)
		if not IsValid(dmgInfo) then return end
		local mtfPly = GetMTFPly(ply)
		if not mtfPly then return end

		local org = mtfPly.organism
		if not org then return end

		local painadd = org.painadd or 0

		-- 1) Main chain (bullets / blasts / slashes...): same-frame snapshot from
		-- the Pre hook, exact per shot
		local before = org.mtfe11_painBefore
		if before and org.mtfe11_painFrame and (CurTime() - org.mtfe11_painFrame) < 0.05 then
			if painadd > before then
				painadd = before + (painadd - before) * PAINMUL
				org.painadd = painadd
			end
			org.mtfe11_painBefore = nil
			org.mtfe11_painFrame = nil
		else
			-- 2) Melee and other damage that skips Pre: use this tick's baseline
			-- (MTFE11_OrgTick refreshes it every tick)
			local base = org.mtfe11_painBase
			if base and painadd > base then
				painadd = base + (painadd - base) * PAINMUL
				org.painadd = painadd
			end
		end

		-- Sync the baseline to the reduced value: multiple hits in one tick never
		-- get discounted twice
		org.mtfe11_painBase = painadd
	end)

	--=====================================================================
	-- Unified Org Think hook (rides the base 10Hz loop; the whole addon registers
	-- only this one)
	--   1) pain baseline: record org.painadd once per tick (reference for damage
	--      that skips Pre)
	--   2) appearance watchdog: check the model every 0.33s per player (switching
	--      skins is a low-frequency action)
	--   Merged, each organism pays one hook call per tick and non-E11 returns on
	--   the first line.
	--=====================================================================
	hook.Add("Org Think", "MTFE11_OrgTick", function(owner, org)
		if not org or not IsValid(owner) or not IsMTF(owner) then return end

		-- 2) Appearance (low frequency)
		local now = CurTime()
		if now >= (owner.mtfe11_nextModelCheck or 0) then
			owner.mtfe11_nextModelCheck = now + 0.33
			local ok = ModelOK(owner)
			if ok ~= owner.mtfe11_modelOK then
				owner.mtfe11_modelOK = ok
				if ok then
					ApplyBuffs(owner) -- appearance restored: buffs back
					local msg = "[E11NTF] " .. owner:Nick() .. " restored the E11 model - class features re-enabled."
					print(msg)
					owner:PrintMessage(HUD_PRINTCONSOLE, msg)
				else
					-- Not the E11 appearance: drop the passive buffs (the damage /
					-- speed hooks still skip instantly via ModelOK).
					org.recoilmul = nil
					org.bleedingmul = 1
					org.legstrength = nil
					if org.stamina then org.stamina["regen"] = 1 end
					owner.MeleeDamageMul = nil
					local msg = "[E11NTF] " .. owner:Nick() .. " is not using the E11 model - class features disabled until the E11 appearance is restored."
					print(msg)
					owner:PrintMessage(HUD_PRINTCONSOLE, msg)
				end
			end
		end

		-- 1) Pain baseline (not maintained with the wrong appearance; it
		-- re-syncs once restored)
		if owner.mtfe11_modelOK ~= false then
			org.mtfe11_painBase = org.painadd or 0
		end
	end)

	--=====================================================================
	-- Fall / physical impact: the base hg.velocityDamage adds pain inside itself,
	-- while its own HomigradDamage call happens BEFORE that addition -> the only
	-- way is to cut the delta after the function returns.
	--   Applies to E11 only; every other player runs vanilla.
	--=====================================================================
	local velocityWrapped = false
	local function WrapVelocityDamage()
		if velocityWrapped or not hg.velocityDamage then return end
		velocityWrapped = true
		local orig = hg.velocityDamage
		function hg.velocityDamage(ent, data)
			local org = IsValid(ent) and ent.organism
			local owner = org and org.owner
			local before = org and org.painadd
			local res = orig(ent, data)
			if before and IsMTF(owner) and ModelOK(owner) then
				local now = org.painadd or 0
				if now > before then
					org.painadd = before + (now - before) * PAINMUL
				end
				org.mtfe11_painBase = org.painadd or 0 -- keep the baseline in sync so the next path does not misjudge
			end
			return res
		end
	end
	WrapVelocityDamage()
	hook.Add("InitPostEntity", "MTFE11_WrapVelocity", WrapVelocityDamage)

	--=====================================================================
	-- Respawn re-apply: the base "Player Spawn" (homigrad-inventory hook,
	-- registered earlier) synchronously clears ply.armors. This hook registers
	-- later and re-equips in the SAME event, right after the clear, eliminating
	-- the late-equip / armor-clear race (otherwise armors ends up empty -> no
	-- damage blocking).
	--   Armor / NVG / headset / body stats / name prefix all flow from this one entry.
	--=====================================================================
	hook.Add("Player Spawn", "MTFE11_Rebuff", function(ply)
		if not IsValid(ply) then return end
		if not IsMTF(ply) then return end

		-- Body stats: the organism may not exist yet -> ApplyBuffsWhenReady retries
		--   (on respawn the base Org Clear already reset recoilmul / legstrength /
		--   bleedingmul to 1; missing one application wastes the whole life's buffs)
		ApplyBuffsWhenReady(ply)
		-- Armor must be re-equipped synchronously (delaying races the base Player
		-- Spawn armor clear)
		ApplyArmor(ply)
		-- Face slot fallback: after the base armor clear another addon may still
		-- write an old mask -> clean now and again half a second later
		EnforceFaceArmor(ply)
		timer.Simple(0.5, function()
			if IsValid(ply) then EnforceFaceArmor(ply) end
		end)
		ZCSetName(ply) -- respawn fallback: keep the Z-City display prefix while E11

		-- Re-issue gear (NVG + headset); clear "reported" so the issue result is
		-- printed once per respawn
		ply.mtfe11_gear_reported = nil
		EnsureGear(ply)
	end)

	--=====================================================================
	-- Body stat re-apply (pattern from NU7 sh_mtfhd.lua:442's Org Clear approach)
	--   Every organism rebuild hard-resets recoilmul / legstrength /
	--   bleedingmul to 1; this hook registers after the base "Main" and re-applies
	--   right after the clear -> no more guessing the timing with timers.
	--=====================================================================
	hook.Add("Org Clear", "MTFE11_BuffsOnClear", function(org)
		local owner = org and org.owner
		if not IsMTF(owner) then return end
		ApplyBuffs(owner)
	end)

	--=====================================================================
	-- (Appearance / pain baseline were merged into MTFE11_OrgTick above, so no
	-- separate Org Think hook is registered here.)
	--=====================================================================

	--=====================================================================
	-- Console command: switch class (for testing)
	--=====================================================================
	concommand.Add("mtfe11_class", function(ply, cmd, args)
		if not IsValid(ply) then return end
		local target = ply
		if args[1] then
			local found = nil
			for _, p in ipairs(player.GetAll()) do
				if p:Nick() == args[1] or p:SteamID() == args[1] then found = p break end
			end
			target = found
		end
		if not IsValid(target) then return end

		local function apply()
			target:SetPlayerClass(CLASS_NAME, { bNoEquipment = false })

			local msg = "Changed class of " .. target:Name() .. " to " .. CLASS_NAME
			if IsValid(ply) then ply:ChatPrint(msg) else print(msg) end
		end

		if target.organism and target.organism.otrub then
			timer.Simple(0.5, apply)
		else
			apply()
		end
	end)
end

--=====================================================================
-- Footsteps (HG_PlayerFootstep is a server-only hook)
--     NOTE: crouching is ply:Crouching(); the base has no ply:IsCrouching().
--=====================================================================
if SERVER then
	-- NOTE: performance - the footstep path is a static mapping, so each source
	-- sound is computed once and cached. Previously EVERY step did
	-- string.Replace + SoundDuration (the latter queries sound info and is the
	-- most expensive part of a high-frequency hook like footsteps). Results are
	-- identical, just not recomputed.
	local footstepSoundCache = {}

	hook.Add("HG_PlayerFootstep", "MTFE11_Footsteps", function(ply, pos, foot, sound, volume, rf)
		if not (ply:Alive() and ply.PlayerClassName == CLASS_NAME) then return end
		if not ModelOK(ply) then return end -- not the E11 model -> base footstep sound
		local ent = hg.GetCurrentCharacter(ply)
		if (ply:IsWalking() or ply:Crouching()) or ent ~= ply then return end

		local snd = footstepSoundCache[sound]
		if snd == nil then
			snd = "zcitysnd/" .. string.Replace(sound, "player/footsteps", "player/footsteps_military/")
			if SoundDuration(snd) <= 0 then
				snd = sound -- missing footstep sound: fall back
			end
			footstepSoundCache[sound] = snd
		end

		EmitSound(snd, pos, ply:EntIndex(), CHAN_AUTO, volume, 75, 0, changePitch(math.random(95, 105)))
		return true
	end)
end

--=====================================================================
-- Compatibility shim (client): the base weapon_grapplinghook.lua:402/:424 uses
--   `if self.DatWorldModel then` which cannot detect a NULL entity (truthy in
--   Lua), so after it becomes invalid DrawModel errors every frame and floods
--   the console. We only wrap DrawWorldModel once and clear the stale reference
--   before calling so the base's own else branch rebuilds it; no resident Think.
--=====================================================================
if CLIENT then
	do
		local tries = 0
		local function PatchGrapple()
			local swep = weapons.GetStored("weapon_grapplinghook")
			if not swep or not isfunction(swep.DrawWorldModel) then
				tries = tries + 1
				if tries < 10 then timer.Simple(1, PatchGrapple) end
				return
			end
			if swep.MTFE11_GrapplePatched then return end
			swep.MTFE11_GrapplePatched = true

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
						print("[E11NTF] Grappling Hook render error intercepted: " .. tostring(err))
					end
				end
			end
		end
		PatchGrapple()
	end
end

return CLASS

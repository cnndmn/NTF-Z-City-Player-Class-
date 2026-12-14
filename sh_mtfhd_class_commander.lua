-- SPDX-License-Identifier: AGPL-3.0-only
-- This file is part of MTF Nu-7 Hammer Down; see the LICENSE file in the repository root.

--[[=====================================================================
	Class: Commander

	This file = the complete stats for this class; it depends on no shared config:
	    - class key / display name / chat prefix / name color
	    - model + bodygroups + source workshop id
	    - physique (speed / bleeding / leg strength / stamina / pain resistance / recoil / melee speed)
	    - spawn weapons (Desert Eagle + melee + full medical set; no secondary / throwables)
	    - armor: item ids + per-zone protection + blunt absorption + complete plate layout
	        head has NO armor, torso 13.9 (chest / upper abdomen / lower abdomen / pelvis front+back / upper arms / neck)
	Copy this file and change the numbers = a new class.
====================================================================]]

MTFHD = MTFHD or {}
MTFHD.SOLDIERS = MTFHD.SOLDIERS or {}
MTFHD.ARMOR_DEFS = MTFHD.ARMOR_DEFS or {}

local YELLOW = Color(250, 255, 0)
local GOLD   = Color(255, 242, 0)

--=====================================================================
-- 1) Class / appearance / weapons / physique
--=====================================================================
MTFHD.SOLDIERS["MTFNU7Commander"] = {
	display = "MTF NU7 HD Commander",
	prefix  = "MTF NU7 HD Commander ",
	color   = Color(64, 64, 64),

	-- Nu-7 Officer model (same workshop pack 3671539653)
	MODEL = "models/player/cheddar/mtf/nu7/nu7_officer.mdl",
	MODEL_WSID = "3671539653",
	BODYGROUPS = { -- bodypart names from the actual nu7_officer.mdl (panel value - 1)
		headwear     = 0, -- panel 1/5
		headset      = 0, -- panel 1/2
		facewear     = 2, -- panel 3/4
		Gear         = 0, -- panel 1/2
		misc_gear    = 1, -- panel 2/3
		shoulders    = 0, -- panel 1/2
		holsters_right = 0, -- panel 1/4
		holsters_left  = 0, -- panel 1/3
	},

	-- Physique (vanilla defaults are all 1)
	PHY = {
	SPEED_MUL     = 1.09, -- speed +9%
		BLEEDINGMUL   = 0.85, -- bleeding rate -15%
		LEGSTRENGTH   = 1.24, -- leg strength +24%
	STAMINA_REGEN = 1.06, -- stamina regen +6%
		PAINMUL       = 0.85, -- pain resistance: new pain x0.85
		RECOILMUL     = 0.80, -- recoil -20%
		MELEE_SPEED   = 1.22, -- melee attack speed x1.22
	},

	-- Firearms: only a Desert Eagle (vanilla), no secondary weapon
	PRIMARY   = "weapon_deagle",
	SECONDARY = nil,
	AMMO_MUL  = 3,

	LOADOUT = {
		-- Throwables / explosives
		"weapon_hg_f1_tpik",           -- F1
		"weapon_hg_flashbang_tpik",    -- Flashbang
		"weapon_hg_rgd_tpik",          -- RGD-5
		"weapon_hg_type59_tpik",       -- Type-59 Grenade
		"weapon_hg_hl2nade_tpik",      -- Combine Frag Grenade
		"weapon_traitor_ied",          -- Improvised Explosive Device
		"weapon_breachcharge",         -- Breach Charge
		"weapon_hg_smokenade_tpik",    -- Saltpeter Smoke Bomb
		-- Melee (vanilla, unchanged)
		"weapon_ram",                  -- Battering Ram
		-- Tools (vanilla)
		"weapon_grapplinghook",        -- Grappling Hook (its render patch lives in sh_mtfhd.lua and is global)
		-- Medical (vanilla)
		"weapon_bandage_sh",           -- Bandage
		"weapon_betablock",            -- Beta-Blocker
		"weapon_bigbandage_sh",        -- Big bandage
		"weapon_bloodbag",             -- Bloodbag
		"weapon_needle",               -- Decompression needle
		"weapon_adrenaline",           -- Epinephrine Autoinjector
		"weapon_fentanyl",             -- Fentanyl
		"weapon_mannitol",             -- Mannitol
		"weapon_medkit_sh",            -- Medkit
		"weapon_morphine",             -- Morphine
		"weapon_naloxone",             -- Naloxone
		"weapon_painkillers",          -- Painkillers
		"weapon_thiamine",             -- Thiamine
		"weapon_tourniquet",           -- Tourniquet
	},

	-- Armor item ids: no head armor (head = nil), so only the torso item is worn
	ARMOR = {
		torso = "mtfhd_armor_commander",
		face  = "mask2",        -- gas mask (this one is equipped by default)
		ears  = "headphones1",  -- headset

		-- face slot whitelist (extra items allowed on top of face; every other face-slot item is rejected)
		--     "mask1"               = classic-armor ballistic mask
		--     "ent_new_armor_mask1" = new equipment entity Balistic Mask (occupies HEAD/FACE/EYES)
		faceExtra = { "mask1", "ent_new_armor_mask1" },
	},
}

--=====================================================================
-- 2) Armor zones and values
--    Head has NO plates -> headshots never hit an armor check, pure body damage
--    Torso 13.9: neck / chest / upper abdomen / lower abdomen / upper arms / pelvis front+back
--    Entry: { armorId, strength, offset in bone space, angle in bone space, half size, debug color,
--                     true, protection of this plate, dedupe tag }
--=====================================================================
MTFHD.ARMOR_DEFS["MTFNU7Commander"] = {
	torsoId = "mtfhd_armor_commander",
	headId  = nil, -- no head armor

	rating     = 13.9, -- torso / neck / abdomen / upper arms / pelvis (same as Soldier)
	headRating = 0,    -- head has no protection
	blunt      = 0.70, -- blunt absorption 30% (70% damage kept, same as Soldier)
	impact     = 0.70, -- impact force kept 70% (same as blunt)

	-- Aligned with vanilla new armor (ent_new_armor_* defaults): 60% when blocked / 80% when penetrated
	protectedMul  = 0.60,
	penetratedMul = 0.80,

	face = "mask2",
	ears = "headphones1",

	layers = {
		-- Head: no plates (headId = nil, no Head1 entry here)
		["ValveBiped.Bip01_Neck1"] = {
			{ "mtfhd_armor_commander", 1, Vector(0, 0, 0), Angle(0, 0, 0), Vector(4, 4, 4), YELLOW, true, 13.9, "commander_neck" },
		},
		["ValveBiped.Bip01_Spine2"] = {
			{ "mtfhd_armor_commander", 1, Vector(3, 2, 0), Angle(0, 0, 90), Vector(11, 7, 6), GOLD, true, 13.9, "commander_chest" },
		},
		["ValveBiped.Bip01_Spine1"] = {
			{ "mtfhd_armor_commander", 1, Vector(0, 0, 0), Angle(0, 0, 0), Vector(7, 7, 6), GOLD, true, 13.9, "commander_upperabdomen" },
		},
		["ValveBiped.Bip01_Spine"] = {
			{ "mtfhd_armor_commander", 1, Vector(3, 2, 0), Angle(0, 0, 0), Vector(7, 7, 8), GOLD, true, 13.9, "commander_abdomen" },
		},
		["ValveBiped.Bip01_L_UpperArm"] = {
			{ "mtfhd_armor_commander", 1, Vector(3, -1, 0), Angle(0, 0, 90), Vector(5, 4, 4), GOLD, true, 13.9, "commander_larm" },
		},
		["ValveBiped.Bip01_R_UpperArm"] = {
			{ "mtfhd_armor_commander", 1, Vector(3, -1, 0), Angle(0, 0, 90), Vector(5, 4, 4), GOLD, true, 13.9, "commander_rarm" },
		},
		-- Pelvis: front plate + back plate
		["ValveBiped.Bip01_Pelvis"] = {
			{ "mtfhd_armor_commander", 1, Vector(0, 2, 4),    Angle(0, 0, 0), Vector(5.5, 4, 1), GOLD, true, 13.9, "commander_pelvis_front" },
			{ "mtfhd_armor_commander", 1, Vector(0, 2, -5.5), Angle(0, 0, 0), Vector(5.5, 4, 1), GOLD, true, 13.9, "commander_pelvis_back" },
		},
	},
}

return MTFHD

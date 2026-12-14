-- SPDX-License-Identifier: AGPL-3.0-only
-- This file is part of MTF Nu-7 Hammer Down; see the LICENSE file in the repository root.

--[[=====================================================================
	Class: Soldier

	This file = the complete stats for this class; it depends on no shared config:
	    - class key / display name / chat prefix / name color
	    - model + bodygroups + source workshop id
	    - physique (speed / bleeding / leg strength / stamina / pain resistance / recoil / melee speed)
	    - spawn weapons (primary / secondary / throwables / melee / medical / tools / comms, full list)
	    - armor: item ids + per-zone protection + blunt absorption + complete plate layout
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
MTFHD.SOLDIERS["MTFNU7Soldier"] = {
	display = "MTF NU7 HD Soldier",
	prefix  = "MTF NU7 HD Soldier ",
	color   = Color(64, 64, 64),

	-- External reference to the Nu-7 Autorifleman model (Workshop 3671539653); no models/materials are bundled.
	MODEL = "models/player/cheddar/mtf/nu7/nu7_autorifleman.mdl",
	MODEL_WSID = "3671539653",
	BODYGROUPS = {
		headwear      = 4,
		facewear      = 0,
		NVG           = 0,
		face_shield   = 1,
		Gear          = 2,
		backpack      = 0,
		naramienniki  = 0,
		neck          = 0,
		najajnik      = 0,
		kamza         = 0,
		holsters_right = 0,
		holsters_left  = 1,
	},

	-- Physique (vanilla defaults are all 1)
	PHY = {
	SPEED_MUL     = 1.08, -- speed +8%
		BLEEDINGMUL   = 0.84, -- bleeding rate -16%
		LEGSTRENGTH   = 1.25, -- leg strength +25%
	STAMINA_REGEN = 1.05, -- stamina regen +5%
		PAINMUL       = 0.88, -- pain resistance: new pain x0.88
		RECOILMUL     = 0.80, -- recoil -20%
		MELEE_SPEED   = 1.15, -- melee attack speed x1.15
	},

	PRIMARY   = "weapon_m4a1",      -- M4A1 (vanilla)
	SECONDARY = "weapon_glock26",   -- Glock 26 (ZCity vanilla, same as the machine gunner)
	AMMO_MUL  = 3,

	LOADOUT = {
		-- Throwables / explosives (vanilla)
		"weapon_hg_f1_tpik",           -- F1
		"weapon_hg_flashbang_tpik",    -- Flashbang
		"weapon_hg_grenade_tpik",      -- M67
		"weapon_hg_rgd_tpik",          -- RGD-5
		"weapon_hg_smokenade_tpik",    -- Saltpeter Smoke Bomb
		"weapon_hg_type59_tpik",       -- Type-59 Grenade
		"weapon_breachcharge",         -- Breach Charge
		-- Melee (vanilla)
		"weapon_ram",                  -- Battering Ram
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
		-- Tools / comms (vanilla)
		"weapon_grapplinghook",        -- Grappling Hook
		"weapon_walkie_talkie",        -- Walkie-talkie
	},

	-- Armor item ids (zones and values are defined in section 2 below)
	ARMOR = {
		torso = "mtfhd_armor_soldier",
		head  = "mtfhd_helmet_soldier",
		face  = "mask2",        -- gas mask (vanilla gas immunity only checks mask2)
		ears  = "headphones1",  -- headset
	},
}

--=====================================================================
-- 2) Armor zones and values
--    Layout: head (incl. face) / neck / chest / upper abdomen / lower abdomen / upper arms / pelvis front+back
--    Entry: { armorId, strength, offset in bone space, angle in bone space, half size, debug color,
--                     true, protection of this plate, dedupe tag }
--=====================================================================
MTFHD.ARMOR_DEFS["MTFNU7Soldier"] = {
	torsoId = "mtfhd_armor_soldier",
	headId  = "mtfhd_helmet_soldier",

	rating     = 13.9, -- torso / neck / abdomen / upper arms / pelvis
	headRating = 11,   -- head (incl. face, single box)
	blunt      = 0.70, -- blunt absorption 30% (70% damage kept)
	impact     = 0.70, -- impact force kept 70% (same as blunt)

	-- Aligned with vanilla new armor (ent_new_armor_* defaults): 60% when blocked / 80% when penetrated
	protectedMul  = 0.60,
	penetratedMul = 0.80,

	face = "mask2",
	ears = "headphones1",

	layers = {
		["ValveBiped.Bip01_Head1"] = {
			{ "mtfhd_helmet_soldier", 1, Vector(3, -1.5, 0), Angle(0, 0, 0), Vector(7, 7, 5), YELLOW, true, 11, "soldier_head" },
		},
		["ValveBiped.Bip01_Neck1"] = {
			{ "mtfhd_helmet_soldier", 1, Vector(0, 0, 0), Angle(0, 0, 0), Vector(4, 4, 4), YELLOW, true, 13.9, "soldier_neck" },
		},
		["ValveBiped.Bip01_Spine2"] = {
			{ "mtfhd_armor_soldier", 1, Vector(3, 2, 0), Angle(0, 0, 90), Vector(11, 7, 6), GOLD, true, 13.9, "soldier_chest" },
		},
		["ValveBiped.Bip01_Spine1"] = {
			{ "mtfhd_armor_soldier", 1, Vector(0, 0, 0), Angle(0, 0, 0), Vector(7, 7, 6), GOLD, true, 13.9, "soldier_upperabdomen" },
		},
		["ValveBiped.Bip01_Spine"] = {
			{ "mtfhd_armor_soldier", 1, Vector(3, 2, 0), Angle(0, 0, 0), Vector(7, 7, 8), GOLD, true, 13.9, "soldier_abdomen" },
		},
		["ValveBiped.Bip01_L_UpperArm"] = {
			{ "mtfhd_armor_soldier", 1, Vector(3, -1, 0), Angle(0, 0, 90), Vector(5, 4, 4), GOLD, true, 13.9, "soldier_larm" },
		},
		["ValveBiped.Bip01_R_UpperArm"] = {
			{ "mtfhd_armor_soldier", 1, Vector(3, -1, 0), Angle(0, 0, 90), Vector(5, 4, 4), GOLD, true, 13.9, "soldier_rarm" },
		},
		-- Pelvis: front plate + back plate
		["ValveBiped.Bip01_Pelvis"] = {
			{ "mtfhd_armor_soldier", 1, Vector(0, 2, 4),    Angle(0, 0, 0), Vector(5.5, 4, 1), GOLD, true, 13.9, "soldier_pelvis_front" },
			{ "mtfhd_armor_soldier", 1, Vector(0, 2, -5.5), Angle(0, 0, 0), Vector(5.5, 4, 1), GOLD, true, 13.9, "soldier_pelvis_back" },
		},
	},
}

return MTFHD

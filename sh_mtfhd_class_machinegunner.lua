-- SPDX-License-Identifier: AGPL-3.0-only
-- This file is part of MTF Nu-7 Hammer Down; see the LICENSE file in the repository root.

--[[=====================================================================
	Class: Machine Gunner

	This file = the complete stats for this class; it depends on no shared config:
	    - class key / display name / chat prefix / name color
	    - model + bodygroups + source workshop id
	    - physique (speed / bleeding / leg strength / stamina / pain resistance / recoil / melee speed / jump)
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
MTFHD.SOLDIERS["MTFNU7MachineGunner"] = {
	display = "MTF NU7 HD Machine Gunner",
	prefix  = "MTF NU7 HD Machine Gunner ",
	color   = Color(64, 64, 64),

	-- Nu-7 Exo model (same workshop pack 3671539653)
	MODEL = "models/player/cheddar/mtf/nu7/nu7_exo.mdl",
	MODEL_WSID = "3671539653",
	BODYGROUPS = { -- bodypart names from the actual nu7_exo.mdl
		head        = 0,
		helmet      = 0,
		Gasmask     = 1,
		headset     = 0,
		NVG         = 0,
		main_body   = 0,
		backpack    = 0,
		containment_gear = 0,
		exo_suit    = 0,
	},

	-- Physique (vanilla defaults are all 1)
	PHY = {
	SPEED_MUL     = 1.04, -- speed +4%
		BLEEDINGMUL   = 0.80, -- bleeding rate -20%
		LEGSTRENGTH   = 1.5,  -- leg strength +50%
	STAMINA_REGEN = 1.04, -- stamina regen +4%
		PAINMUL       = 0.80, -- pain resistance: new pain x0.80
		RECOILMUL     = 0.70, -- recoil -30%
		MELEE_SPEED   = 1.11, -- melee attack speed x1.11
		JUMPPOWER     = 1.11, -- jump power x1.11 (vanilla sh_inertia.lua:516 reads ply.JumpPowerMul)
	},

	PRIMARY   = "weapon_m249",      -- M249 (ZCity vanilla)
	SECONDARY = "weapon_glock26",   -- Glock 26 (ZCity vanilla)
	AMMO_MUL  = 3,

	LOADOUT = {
		-- Throwables / explosives
		"weapon_hg_hl2nade_tpik",      -- Combine Frag Grenade
		"weapon_hg_flashbang_tpik",    -- Flashbang
		"weapon_hg_rgd_tpik",          -- RGD-5
		"weapon_breachcharge",         -- Breach Charge
		"weapon_traitor_ied",          -- Improvised Explosive Device
		"weapon_hg_smokenade_tpik",    -- Saltpeter Smoke Bomb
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
		torso = "mtfhd_armor_gunner",
		head  = "mtfhd_helmet_gunner",
		face  = "mask2",        -- gas mask
		ears  = "headphones1",  -- headset
	},
}

--=====================================================================
-- 2) Armor zones and values
--    Protected zones: head (incl. face) + torso (chest / upper abdomen / lower abdomen / pelvis front+back)
--    No upper arms; forearms / thighs / hands have no plates by design
--    Entry: { armorId, strength, offset in bone space, angle in bone space, half size, debug color,
--                     true, protection of this plate, dedupe tag }
--=====================================================================
MTFHD.ARMOR_DEFS["MTFNU7MachineGunner"] = {
	torsoId = "mtfhd_armor_gunner",
	headId  = "mtfhd_helmet_gunner",

	rating     = 14.4, -- torso / neck / abdomen / pelvis
	headRating = 13.6, -- head (incl. face, single box)
	blunt      = 0.60, -- blunt absorption 40% (60% damage kept)
	impact     = 0.60, -- impact force kept 60% (same as blunt)

	-- Aligned with vanilla new armor (ent_new_armor_* defaults): 60% when blocked / 80% when penetrated
	protectedMul  = 0.60,
	penetratedMul = 0.80,

	face = "mask2",
	ears = "headphones1",

	layers = {
		["ValveBiped.Bip01_Head1"] = {
			{ "mtfhd_helmet_gunner", 1, Vector(3, -1.5, 0), Angle(0, 0, 0), Vector(7, 7, 5), YELLOW, true, 13.6, "gunner_head" },
		},
		["ValveBiped.Bip01_Neck1"] = {
			{ "mtfhd_helmet_gunner", 1, Vector(0, 0, 0), Angle(0, 0, 0), Vector(4, 4, 4), YELLOW, true, 14.4, "gunner_neck" },
		},
		["ValveBiped.Bip01_Spine2"] = {
			{ "mtfhd_armor_gunner", 1, Vector(3, 2, 0), Angle(0, 0, 90), Vector(11, 7, 6), GOLD, true, 14.4, "gunner_chest" },
		},
		["ValveBiped.Bip01_Spine1"] = {
			{ "mtfhd_armor_gunner", 1, Vector(0, 0, 0), Angle(0, 0, 0), Vector(7, 7, 6), GOLD, true, 14.4, "gunner_upperabdomen" },
		},
		["ValveBiped.Bip01_Spine"] = {
			{ "mtfhd_armor_gunner", 1, Vector(3, 2, 0), Angle(0, 0, 0), Vector(7, 7, 8), GOLD, true, 14.4, "gunner_abdomen" },
		},
		-- upper arms are intentionally unprotected
		-- Pelvis: front plate + back plate
		["ValveBiped.Bip01_Pelvis"] = {
			{ "mtfhd_armor_gunner", 1, Vector(0, 2, 4),    Angle(0, 0, 0), Vector(5.5, 4, 1), GOLD, true, 14.4, "gunner_pelvis_front" },
			{ "mtfhd_armor_gunner", 1, Vector(0, 2, -5.5), Angle(0, 0, 0), Vector(5.5, 4, 1), GOLD, true, 14.4, "gunner_pelvis_back" },
		},
	},
}

return MTFHD

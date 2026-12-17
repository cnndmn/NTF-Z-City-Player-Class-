--[[=====================================================================
	MTF E11 "Nine-Tailed Fox" - armor system

	Structure mirrors the Combine armor: hg.armor[torso/head] registration +
	organism.input_list callbacks + additional hitbox layers. Protection is
	per-layer: head top/back 10.4, ears + face 4.4 (blocks up to .40 S&W),
	neck/torso/upper arms/pelvis front+back 13, stored as item 8 of each layer;
	the callback judges each plate separately.
	Head defense is DISTRIBUTED like the base SWAT helmet (top + back + ears),
	not one box over the whole head; the face plate is a separate low-rated
	plate in front of the jaw/skull.
	Pelvis only has a front and a back plate (sides and bottom are unprotected);
	thighs / calves / forearms have no layer.

	NOTE: protec() is a file-local function in the base; we re-implement the same
	formula here: prot = plate rating - bullet penetration.
	Armor absorption: a bullet that hits a plate always has its impact force
	x0.72 (CFG.ARMOR_BLUNT_KEEP); its damage is x0.72 ONLY when the plate stops
	(blocks) the bullet. If the bullet penetrates, damage is NOT reduced - only
	impact force is. The damage scale is applied in the HomigradDamage cleanup
	hook, i.e. AFTER the base's dmg_before snapshot, organ trace, wound
	settlement and affliction - so only the final health damage is reduced;
	bleeding / pain / shock / organ / headshot multiplier / wound all come
	through at full strength.
	This callback stops the bullet, converts it to blunt damage on a block,
	scales impact force and spawns hit effects.
	NOTE: GetHitBoxOrgans(model, ent) must never receive a nil ent (it
	dereferences ThatPlyIsFemale internally); otherwise this whole file aborts on
	load, no layers or input_list entries get registered, and bullets pass
	straight through.
=====================================================================]]

E11NTF = E11NTF or {}
if E11NTF.armorLoaded then return end
E11NTF.armorLoaded = true

local CFG           = (MTFE11 and MTFE11.CFG) or {}

-- Per-layer ballistic rating: head top/back 10.4, ears + face 4.4,
-- neck/torso/upper arms/pelvis 13.
--   NOTE: item 8 of each plate is that plate's own rating; MTFE11Protect reads
--   organ[8] instead of a global constant, so every body part penetrates
--   independently.
--=====================================================================
local ARMOR_RATING = 13   -- neck, torso, upper arms, pelvis main value
local HEAD_RATING  = 10.4 -- head top / back
local FACE_RATING  = 4.4  -- face + ears: blocks up to .40 S&W (4.3); .50 AE JHP (5.4) and stronger penetrate

--=====================================================================
-- 1) Armor data (torso + head)
--    Geometry/bones copied from the base cmb_armor / cmb_helmet.
--    NOTE: must live outside "if SERVER" - the client renderer also looks up
--    hg.armor[placement][id].
--=====================================================================
hg.armor = hg.armor or {}
hg.armor.torso = hg.armor.torso or {}
hg.armor.head  = hg.armor.head  or {}

hg.armor.torso["mtfe11_armor"] = {
	"torso", "", Vector(-9, 2.5, 0), Angle(0, 92, 90),
	protection = ARMOR_RATING,
	bone = "ValveBiped.Bip01_Spine2",
	model = "", femPos = Vector(0, 0, 0), scale = 1, femscale = 1,
	effect = "MetalSpark", surfaceprop = 77, mass = 8,
	ScrappersSlot = "Armor", nodrop = true, Spawnable = false,
}

hg.armor.head["mtfe11_helmet"] = {
	"head", "", Vector(1, -2, 0), Angle(180, 110, 90),
	protection = HEAD_RATING,
	bone = "ValveBiped.Bip01_Head1",
	model = "", viewmaterial = false, femPos = Vector(0, 0, 0), scale = 1, femscale = 1,
	effect = "MetalSpark", surfaceprop = 77, mass = 3,
	ScrappersSlot = "Armor", nodrop = true, Spawnable = false,
}

--=====================================================================
-- Armor layer layout
--   organ[5] is the HALF SIZE; center = LocalToWorld(organ[3], organ[4]).
--   Hits take the nearest ray intersection, so a plate box must extend beyond
--   the organ to get hit first.
--   head is split into top + back + ears + face (see below); neck/chest/flank/
--   upper arms = all directions; pelvis = front + back
--   plates only (the base Pelvis axes are X left-right / Y up-down / Z
--   front-back, with --back at Z ~ -4, so the sides and bottom are unprotected).
--   Thighs / calves / forearms get no entry.
--=====================================================================
-- A bone can carry several plates; item 8 = plate rating, item 9 = dedup tag
local ARMOR_LAYERS = {
	-- Head: distributed defense like the base SWAT helmet (ent_new_armor_helmet5):
	--   separate top / back plates (rating 10.4), ear plates and a face plate
	--   (both rating 4.4 - ears are synced with the face mask rating).
	--   Head bone local axes: X = up/down, Y = front(-)/back(+), Z = left/right.
	["ValveBiped.Bip01_Head1"] = {
		-- Top (crown + upper forehead): X 6.3~9.1, Y -6.4~3.2, Z +/-3.5
		{ "mtfe11_helmet", 1, Vector(7.7, -1.6, 0), Angle(0, 0, 0), Vector(1.4, 4.8, 3.5), Color(250, 255, 0), true, HEAD_RATING, "mtfe11_head_top" },
		-- Back of the head (occiput + nape): Y 1.9~4.3
		{ "mtfe11_helmet", 1, Vector(4.3, 3.1, 0), Angle(0, 0, 0), Vector(4.0, 1.2, 3.5), Color(250, 255, 0), true, HEAD_RATING, "mtfe11_head_back" },
		-- Ears / sides (left and right): Z +/- (2.6~4.6); rating synced with the
		-- face plate (4.4 = up to .40 S&W)
		{ "mtfe11_helmet", 1, Vector(4.5, 0.4, 3.6),  Angle(0, 0, 0), Vector(2.8, 2.6, 1.0), Color(250, 255, 0), true, FACE_RATING, "mtfe11_ear_l" },
		{ "mtfe11_helmet", 1, Vector(4.5, 0.4, -3.6), Angle(0, 0, 0), Vector(2.8, 2.6, 1.0), Color(250, 255, 0), true, FACE_RATING, "mtfe11_ear_r" },
		-- Face (front, eyes/nose/mouth/jaw): rating 4.4 = blocks up to .40 S&W.
		--   .50 AE JHP (5.4) penetrates; X -1.0~6.2, Y -7.0~-3.8, Z +/-3.2
		{ "mtfe11_helmet", 1, Vector(2.6, -5.4, 0), Angle(0, 0, 0), Vector(3.6, 1.6, 3.2), Color(250, 255, 0), true, FACE_RATING, "mtfe11_face" },
	},
	["ValveBiped.Bip01_Neck1"] = {
		{ "mtfe11_helmet", 1, Vector(0, 0, 0), Angle(0, 0, 0), Vector(4, 4, 4), Color(250, 255, 0), true, ARMOR_RATING, "mtfe11_neck" },
	},
	-- Torso / flank: all directions 13 (flank protection comes from the Spine plate)
	["ValveBiped.Bip01_Spine2"] = {
		{ "mtfe11_armor", 1, Vector(3, 2, 0), Angle(0, 0, 90), Vector(11, 7, 6), Color(255, 242, 0), true, ARMOR_RATING, "mtfe11_chest" },
	},
	["ValveBiped.Bip01_Spine1"] = {
		{ "mtfe11_armor", 1, Vector(0, 0, 0), Angle(0, 0, 0), Vector(7, 7, 6), Color(255, 242, 0), true, ARMOR_RATING, "mtfe11_upperchest" },
	},
	["ValveBiped.Bip01_Spine"] = {
		{ "mtfe11_armor", 1, Vector(3, 2, 0), Angle(0, 0, 0), Vector(7, 7, 8), Color(255, 242, 0), true, ARMOR_RATING, "mtfe11_flank" },
	},
	-- Pelvis: front + back plates only (sides and bottom unprotected), rating 13
	["ValveBiped.Bip01_Pelvis"] = {
		{ "mtfe11_armor", 1, Vector(0, 2, 4),    Angle(0, 0, 0), Vector(5.5, 4, 1), Color(255, 242, 0), true, ARMOR_RATING, "mtfe11_pelvis_front" },
		{ "mtfe11_armor", 1, Vector(0, 2, -5.5), Angle(0, 0, 0), Vector(5.5, 4, 1), Color(255, 242, 0), true, ARMOR_RATING, "mtfe11_pelvis_back" },
	},
	-- Left/right upper arms: all directions 13 (same as the torso)
	["ValveBiped.Bip01_L_UpperArm"] = {
		{ "mtfe11_armor", 1, Vector(3, -1, 0), Angle(0, 0, 90), Vector(5, 4, 4), Color(255, 242, 0), true, ARMOR_RATING, "mtfe11_larm" },
	},
	["ValveBiped.Bip01_R_UpperArm"] = {
		{ "mtfe11_armor", 1, Vector(3, -1, 0), Angle(0, 0, 90), Vector(5, 4, 4), Color(255, 242, 0), true, ARMOR_RATING, "mtfe11_rarm" },
	},
}

-- The main file uses this table for its "is the hit point inside a plate" test;
-- the main file loads first and reads it at runtime.
E11NTF.ARMOR_LAYERS = ARMOR_LAYERS

-- Shared organ templates (the two global male / female tables) only need the
-- plates inserted once. Previously every Player Spawn re-scanned the whole
-- table for the whole plate list, which was pointless.
--   NOTE: weak keys so the flag dies with a rebuilt template (on hot reload this
--   file is re-included and the flag resets anyway).
local layersInserted = setmetatable({}, { __mode = "k" })

local function InsertArmorLayers(organsTbl)
	if not organsTbl or layersInserted[organsTbl] then return end
	for bone, layers in pairs(ARMOR_LAYERS) do
		local t = organsTbl[bone]
		if t then
			-- Remove leftovers from older versions: every plate we own (tagged
			-- mtfe11_* or untagged) is dropped and re-inserted from ARMOR_LAYERS.
			--   The whole-head single box (mtfe11_head) / old pelvis all-direction
			--   box / any stale plate from a previous layout must not survive a
			--   hot reload, and the new layout is inserted right below.
			for i = #t, 1, -1 do
				local o = t[i]
				if (o[1] == "mtfe11_armor" or o[1] == "mtfe11_helmet")
					and (o[9] == nil or string.sub(o[9], 1, 7) == "mtfe11_") then
					table.remove(t, i)
				end
			end

			-- A bone can carry several plates; dedupe by the unique tag in item 9
			for _, layer in ipairs(layers) do
				local exists = false
				for _, o in ipairs(t) do
					if o[9] ~= nil and o[9] == layer[9] then exists = true break end
				end
				if not exists then
					table.insert(t, 1, table.Copy(layer))
				end
			end
		end
	end
	layersInserted[organsTbl] = true
end

-- Get the organ template from a real player entity (GetHitBoxOrgans needs an
-- ent to decide gender; nil would error).
local function EnsureArmorLayers(ent)
	if not IsValid(ent) then return end
	if not hg.organism or not hg.organism.GetHitBoxOrgans then return end
	local ok, tbl = pcall(hg.organism.GetHitBoxOrgans, ent:GetModel(), ent)
	if ok and tbl then
		InsertArmorLayers(tbl)
	elseif not ok then
		ErrorNoHalt("[E11NTF] GetHitBoxOrgans failed: " .. tostring(tbl) .. "\n")
	end
end

--=====================================================================
-- 3) Custom protec (server): mirrors the base protec formula
--=====================================================================
if SERVER then
	-- NOTE: performance - ammo -> real penetration is static data, memoized by
	-- ammoID. Previously every bullet that hit armor did game.GetAmmoName + a
	-- multi-layer table lookup; now each ammo type is looked up once. Only the
	-- lookup result is cached; formula and values are unchanged.
	local penCache = {}

	-- Per-shot bookkeeping: this shot was blocked by armor (weak keys; entries
	-- vanish once dmgInfo is collected)
	local blockedHits = setmetatable({}, { __mode = "k" })

	-- Per-shot bookkeeping: this bullet hit one of our plates (blocked or
	-- penetrated); weak keys, cleared in HomigradDamage. Used to apply the
	-- x0.72 impact force and x0.72 health-damage absorption exactly once per
	-- shot even when the bullet passes through several plates.
	local armorHit = setmetatable({}, { __mode = "k" })

	-- NOTE: burst-fire performance - every bullet of an SMG burst runs
	-- MTFE11Protect. The two most expensive cosmetic operations are throttled
	-- (armor judgement itself runs for every bullet):
	--   1) hit effects / impact sound throttled per player (max once per 0.06s)
	--   2) one shared EffectData reused instead of allocating one per bullet
	--      (GMod EffectData is an allocated userdata).
	local impactFx = EffectData()
	local FX_INTERVAL = 0.06
	local curTime = CurTime

	-- Shatter penalty: how much to subtract from effective protection
	-- (rating = the rating of the plate that was hit)
	local function ShatterPenalty(frac, rating)
		if frac <= 0 then return rating end        -- zeroed: effective protection = 0
		if frac < 0.3 then return 0.6 end         -- <30%  : -0.6
		if frac <= 0.7 then return 0.3 end        -- 30~70%: -0.3
		return 0                                   -- >70%  : normal
	end

	-- Bullet penetration lookup (same fallback chain as the base; memoized by
	-- ammo type). Used to compute prot = plate rating - penetration.
	local function BulletPen(dmgInfo)
		local inf = dmgInfo:GetInflictor()
		if IsValid(inf) and inf.bullet and inf.bullet.Penetration then
			return inf.bullet.Penetration
		end
		if IsValid(inf) and inf.Penetration then
			return inf.Penetration
		end
		-- On explosions GetActiveWeapon returns NULL (truthy in Lua), so the
		-- weapon must be validated with IsValid.
		local wep = IsValid(inf) and inf:IsPlayer() and inf:GetActiveWeapon()
		local ammoID = (IsValid(wep) and wep.GetPrimaryAmmoType and wep:GetPrimaryAmmoType())
			or dmgInfo:GetAmmoType()
		if ammoID then
			local cached = penCache[ammoID]
			if cached ~= nil then return cached end
			local an = game.GetAmmoName(ammoID)
			local t = an and hg.ammotypeshuy and hg.ammotypeshuy[an]
			local pen = (t and t.BulletSettings and t.BulletSettings.Penetration) or 1
			penCache[ammoID] = pen
			return pen
		end
		return 1
	end

	local function MTFE11Protect(org, bone, dmg, dmgInfo, placement, armorID, boneindex, dir, hit, ricochet, organ)
		local owner = org.owner
		if not IsValid(owner) then return 0 end
		-- Not the E11 model -> armor takes no part (bullets pass through, no
		-- damage reduction and no bullet stopping)
		if E11NTF.ModelOK and not E11NTF.ModelOK(owner) then return 0 end

		-- NOTE: per-layer rating - use the rating of the plate that was hit
		-- (organ[8]). The base Trace_Bullet / Trace_Blast (sv_input.lua:33 / :51)
		-- pass the hit organ as the 9th callback argument, so head top/back 10.4,
		-- ears + face 4.4 and neck/torso/upper arms 13 are judged independently.
		-- If it is missing (older layers / other paths) fall back to the main
		-- value 13.
		local rating = (organ and tonumber(organ[8])) or ARMOR_RATING

		-- NOTE: this mirrors the base Combine armor "force" mechanism
		-- (sv_equipment.lua:224-227: protec's first line checks the slot; every
		-- Combine cmb_* callback sets force = true to skip it, see :401-508):
		--   base protec starts with
		--     if not force and org.owner.armors[placement] ~= armor then return 0 end
		--   so armor still blocks bullets after death when armors was cleared or
		--   moved to the corpse.
		-- We do NOT re-check armors[placement] here: OBB generation already
		-- filtered on "is it worn", otherwise a corpse with empty armors would
		-- return 0 (corpse armor would not block anything).
		-- Penetration: physical bullets do not expose .bullet.Penetration (the
		-- inflictor is the shooting player); when missing, look it up from the
		-- attacker's current ammo (memoized in BulletPen above).
		local pen = BulletPen(dmgInfo)

		-- Armor absorption: impact force x0.72 on EVERY bullet hit on a plate
		--   (blocked or penetrated, once per shot). The damage scale x0.72 is
		--   applied at HomigradDamage only if the bullet was blocked
		--   (blockedHits), so only the final health damage is cut and bleeding /
		--   pain / shock / organ / headshot / wound stay full; a penetrated
		--   bullet is not damage-reduced at all.
		local isBullet = dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT)
		if isBullet and not armorHit[dmgInfo] then
			armorHit[dmgInfo] = true
			dmgInfo:SetDamageForce(dmgInfo:GetDamageForce() * (CFG.ARMOR_BLUNT_KEEP or 0.72))
		end

		owner.armors_health = owner.armors_health or {}
		local frac = owner.armors_health[armorID] or 1

		-- Effective protection = plate rating - shatter penalty
		-- (infinite durability -> always the plate rating)
		local effRating = math.max(rating - ShatterPenalty(frac, rating), 0)
		local prot = effRating - pen

		-- Hit effects (sparks / bullet hole / impact sound): cosmetic only; the
		-- throttle never affects armor judgement.
		local now = curTime()
		if (owner.mtfe11_armorFxAt or 0) + FX_INTERVAL <= now then
			owner.mtfe11_armorFxAt = now

			-- Base ArmorEffect: "Impact" when penetrated, the armor's
			-- effect="MetalSpark" when not penetrated
			if hg.ArmorEffect then hg.ArmorEffect(placement, armorID, dmgInfo, org, hit, prot) end

			-- Add one "Impact" bullet hole when not penetrated (the base only uses
			-- Impact on penetration), reusing the shared EffectData
			if prot >= 0 and dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT) then
				local pos = (hit and isvector(hit) and hit) or dmgInfo:GetDamagePosition()
				local n = -dmgInfo:GetDamageForce()
				if n:LengthSqr() > 0 then n:Normalize() end
				impactFx:SetOrigin(pos - n)
				impactFx:SetStart(pos + n)
				impactFx:SetNormal(n)
				impactFx:SetEntity(owner)
				impactFx:SetSurfaceProp(67)
				impactFx:SetDamageType(dmgInfo:GetDamageType())
				util.Effect("Impact", impactFx)
			end
		end

		if prot < 0 then
			-- Penetrated: the bullet keeps going; only the x0.72 impact force
			-- applies, damage is not reduced.
			blockedHits[dmgInfo] = nil
			return 0
		end

		-- Not penetrated: convert to blunt damage and stop the bullet at this
		-- layer. Bullets already scaled their force above; other damage types
		-- keep the old "blocked only" force reduction.
		blockedHits[dmgInfo] = true
		dmgInfo:SetDamageType(DMG_CLUB)
		if not isBullet then
			dmgInfo:SetDamageForce(dmgInfo:GetDamageForce() * (CFG.ARMOR_BLUNT_KEEP or 0.4))
		end

		return 0.9 -- bullet stops at this layer
	end

	hg.organism = hg.organism or {}
	hg.organism.input_list = hg.organism.input_list or {}

	-- NOTE: the 9th argument (organ) must be passed through: each plate stores
	-- its own rating in organ[8]
	hg.organism.input_list["mtfe11_armor"] = function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet, organ)
		return MTFE11Protect(org, bone, dmg, dmgInfo, "torso", "mtfe11_armor", boneindex, dir, hit, ricochet, organ)
	end

	hg.organism.input_list["mtfe11_helmet"] = function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet, organ)
		return MTFE11Protect(org, bone, dmg, dmgInfo, "head", "mtfe11_helmet", boneindex, dir, hit, ricochet, organ)
	end

	-- No wound / no bleeding when not penetrated: the base calls this hook at
	-- sv_input.lua:882 and skips AddWound at :884 when hook_info.restricted is
	-- true. Living players and corpses share the dmgInfo bookkeeping, so a
	-- corpse hit by a non-penetrating bullet also gets no bullet wound.
	hook.Add("PreHomigradDamageBulletBleedAdd", "MTFE11_NoWoundWhenBlocked", function(ent, org, dmgInfo, hitgroup, harm, hitBoxs, inputHole, hook_info)
		if not hook_info or not blockedHits[dmgInfo] then return end
		hook_info.restricted = true
		hook_info.bleed = 0
	end)

	-- Per-shot finish (HomigradDamage runs after wound settlement - guaranteed):
	--   1) blocked bullets only: apply the x0.72 health-damage absorption once,
	--      AFTER dmg_before / affliction / wound, so only the final health damage
	--      is reduced; penetrated bullets get no damage scale (only impact force);
	--   2) clear the per-shot bookkeeping.
	hook.Add("HomigradDamage", "MTFE11_BlockedCleanup", function(ply, dmgInfo)
		if not dmgInfo then return end
		if blockedHits[dmgInfo] then
			dmgInfo:ScaleDamage(CFG.ARMOR_BLUNT_KEEP or 0.72)
		end
		blockedHits[dmgInfo] = nil
		armorHit[dmgInfo] = nil
	end)

	-- Insert the organ layers: the male / female templates are shared globally,
	-- so inserting once per spawn for any player is enough
	hook.Add("Player Spawn", "MTFE11_ArmorLayerInit", EnsureArmorLayers)
	timer.Simple(1, function() -- one extra pass for players already on the server during a hot load
		for _, p in ipairs(player.GetAll()) do EnsureArmorLayers(p) end
	end)

	-- Re-equipping armor on respawn is not done here: MTFE11_Rebuff in the main
	-- file (same Player Spawn event, registered earlier) already calls
	-- ApplyArmor; registering it again would just run the same thing twice.

	-- NOTE: corpse armor retention (Combine "force" armor + base corpse item
	-- transfer, belt and braces). The base PostPlayerDeath ->
	-- hg.TransferItems(sv_inventory.lua:263-283) sets
	-- ragdoll:SetNetVar("Armor", ply.armors) and clears the player armors, but it
	-- depends on a valid RagdollDeath entity and on hook order. If that fails or
	-- is reordered, ragdoll.armors stays empty ->
	-- table.HasValue(ent.armors, organ[1]) at sh_hitboxorgans.lua:60 is false ->
	-- no armor OBB is generated at all. RagdollDeath is fired by
	-- sv_tier_0.lua:40 when the corpse organism is built; here we actively
	-- write the armor table onto the E11 corpse, sync the NetVar and insert the
	-- shared organ template again, so the corpse carries armor from the moment
	-- it is created until it is removed (CallOnRemove cleans up).
	local function ApplyCorpseArmor(ragdoll)
		if not IsValid(ragdoll) then return end
		ragdoll.armors = ragdoll.armors or {}
		ragdoll.armors["torso"] = "mtfe11_armor"
		ragdoll.armors["head"]  = "mtfe11_helmet"
		ragdoll.armors_health = ragdoll.armors_health or {}
		ragdoll.armors_health["mtfe11_armor"] = 1
		ragdoll.armors_health["mtfe11_helmet"] = 1
		ragdoll:SetNetVar("Armor", ragdoll.armors)

		-- A corpse's org.owner = ragdoll (sv_tier_0.lua:45); armor layers live in
		-- the shared template, so inserting again covers the case where
		-- ThatPlyIsFemale put the corpse on the other (female) template.
		EnsureArmorLayers(ragdoll)
	end

	hook.Add("RagdollDeath", "MTFE11_CorpseArmor", function(ply, ragdoll)
		if not IsValid(ply) or not IsValid(ragdoll) then return end

		-- Any one of the three checks is enough to identify E11 (the class-name
		-- helper comes from the main file, avoiding a duplicate implementation)
		local isMTF = (E11NTF.IsMTF and E11NTF.IsMTF(ply))
			or (ply.armors and (ply.armors["torso"] == "mtfe11_armor" or ply.armors["head"] == "mtfe11_helmet"))
		if not isMTF then return end

		ApplyCorpseArmor(ragdoll)
		-- The base hg.TransferItems may overwrite ragdoll.armors with ply.armors
		-- after this hook; if the player armors are already empty by then they
		-- would wipe the armor table -> write it again one frame later.
		timer.Simple(0, function() ApplyCorpseArmor(ragdoll) end)
	end)

	print("[E11NTF] armor module loaded: layered plates (head top/back " .. HEAD_RATING .. ", ears+face " .. FACE_RATING .. " / neck, torso, upper arms " .. ARMOR_RATING .. ") registered")

	-- Compatibility shim: the base sv_input.lua:51 Trace_Blast lacks a fallback
	-- return, so when funcInput returns nil during an explosion BlastTrace does
	-- arithmetic on nil and crashes (an upstream bug). Wrap it with "or 0" -
	-- without touching base files and without changing any damage value.
	if hg.organism and hg.organism.BlastTrace and not hg.organism.MTFE11_BlastPatched then
		hg.organism.MTFE11_BlastPatched = true
		local origBlastTrace = hg.organism.BlastTrace
		function hg.organism.BlastTrace(pos, size, dmg, boxs, organs, funcInput, ...)
			return origBlastTrace(pos, size, dmg, boxs, organs,
				function(box, amt, ...)
					return funcInput(box, amt, ...) or 0
				end, ...)
		end
	end
end

return E11NTF

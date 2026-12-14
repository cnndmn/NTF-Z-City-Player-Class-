-- SPDX-License-Identifier: AGPL-3.0-only
-- This file is part of MTF Nu-7 Hammer Down; see LICENSE in the repository root.

--[[=====================================================================
	MTF HD · Armor mechanics (contains no class-specific values)

	Structure follows the base game's Combine: hg.armor registration + organism.input_list callback + extra organ-layer boxes.
	Each class's armor piece IDs / per-part protection values / blunt absorption / layer layout are all in:
	  lua/mtfhd/soldiers/sh_mtfhd_class_*.lua, in the MTFHD.ARMOR_DEFS section

	★ Hit chain (base game source):
	   sv_input.lua builds boxs -> Trace -> Trace_Bullet(organ) -> input_list dispatches by organ entry 1
	  the callback's 9th argument organ[8] = this layer's own protection value -> different parts of one class don't affect each other
	★ Whether an armor box applies is decided by sh_hitboxorgans.lua:60's
	  table.HasValue(ent.armors, organ[1]) -> the matching armor piece must be worn first
	★ Organ templates are a globally shared table (sh_hitboxorgans_manual.lua:459),
	  so they only need to be inserted once; idempotent by the 9th-entry tag, so hot reloads don't stack duplicates
====================================================================]]

MTFHD = MTFHD or {}
MTFHD.ARMOR_DEFS = MTFHD.ARMOR_DEFS or {}
if MTFHD.armorLoaded then return end
MTFHD.armorLoaded = true

--=====================================================================
-- 1) Layer layout & class armor definitions
--    Values live in the class files: lua/mtfhd/soldiers/*.lua (the ARMOR_DEFS block)
--    This file only does: fetch tables -> register armor pieces -> insert layers -> resolve hits
--    organ structure: { armorID, strength, bone-local offset, bone-local angle, half size, debug color,
--                  true, this layer's protection, dedup tag }
--=====================================================================

-- Fallback for a class that forgot to define layers (default layout, includes upper arms)
for _, def in pairs(MTFHD.ARMOR_DEFS) do
	def.layers = def.layers or {} -- hard-coded in the class files; if absent, treat as no layers
end

-- Armor piece ID -> that class's armor definition
MTFHD.ARMOR_BY_ID = {}
for _, def in pairs(MTFHD.ARMOR_DEFS) do
	if def.torsoId then MTFHD.ARMOR_BY_ID[def.torsoId] = def end
	if def.headId then MTFHD.ARMOR_BY_ID[def.headId] = def end
end
--=====================================================================
-- 3) Armor piece registration (empty model = protection checks only, nothing rendered)
--=====================================================================
hg.armor = hg.armor or {}
hg.armor.torso = hg.armor.torso or {}
hg.armor.head  = hg.armor.head  or {}

for classKey, def in pairs(MTFHD.ARMOR_DEFS) do
	hg.armor.torso[def.torsoId] = {
		"torso", "", Vector(-9, 2.5, 0), Angle(0, 92, 90),
		protection = def.rating,
		bone = "ValveBiped.Bip01_Spine2",
		model = "", femPos = Vector(0, 0, 0), scale = 1, femscale = 1,
		effect = "MetalSpark", surfaceprop = 77, mass = 8,
		ScrappersSlot = "Armor", nodrop = true, Spawnable = false,
		whitelistClasses = { [classKey] = true },
	}

	if def.headId then
		hg.armor.head[def.headId] = {
			"head", "", Vector(1, -2, 0), Angle(180, 110, 90),
			protection = def.headRating or 0,
			bone = "ValveBiped.Bip01_Head1",
			model = "", viewmaterial = false, femPos = Vector(0, 0, 0), scale = 1, femscale = 1,
			effect = "MetalSpark", surfaceprop = 77, mass = 3,
			ScrappersSlot = "Armor", nodrop = true, Spawnable = false,
			whitelistClasses = { [classKey] = true },
		}
	end
end

--=====================================================================
-- 4) Layer insertion (idempotent, dedup by tag; purges obsolete old layers)
--=====================================================================
local function InsertArmorLayers(def, tbl)
	if not tbl then return end

	local validTags = {}
	local ownIds = { [def.torsoId] = true }
	if def.headId then ownIds[def.headId] = true end
	for _, layers in pairs(def.layers) do
		for _, layer in ipairs(layers) do
			validTags[layer[9]] = true
		end
	end

	for bone, layers in pairs(def.layers) do
		local list = tbl[bone]
		if list then
			-- Remove this class's old layers: untagged ones, or tags no longer in the current layout (deleted parts)
			for i = #list, 1, -1 do
				local o = list[i]
				if istable(o) and ownIds[o[1]] and (o[9] == nil or not validTags[o[9]]) then
					table.remove(list, i)
				end
			end

			-- Idempotent insert by the unique tag in entry 9
			for _, layer in ipairs(layers) do
				local exists = false
				for _, o in ipairs(list) do
					if o[9] ~= nil and o[9] == layer[9] then exists = true break end
				end
				if not exists then
					table.insert(list, 1, table.Copy(layer))
				end
			end
		end
	end
end

-- Resolve which layer set an entity uses: class for players, model for corpses/ragdolls
local function DefFor(ent)
	if not IsValid(ent) then return end

	if ent:IsPlayer() then
		return MTFHD.ARMOR_DEFS[ent.PlayerClassName]
	end

	for classKey, cfg in pairs(MTFHD.SOLDIERS or {}) do
		if cfg.MODEL == ent:GetModel() then return MTFHD.ARMOR_DEFS[classKey] end
	end
end

-- GetHitBoxOrgans(model, ent) needs a valid entity (ThatPlyIsFemale dereferences it internally)
local function EnsureArmorLayers(ent)
	if not IsValid(ent) then return end
	if not hg.organism or not hg.organism.GetHitBoxOrgans then return end

	-- Only build layers for entities of "our classes": organ templates are a globally shared table, inserting for every model is wasted work
	local def = DefFor(ent)
	if not def then return end

	local ok, tbl = pcall(hg.organism.GetHitBoxOrgans, ent:GetModel(), ent)
	if ok then
		InsertArmorLayers(def, tbl)
	else
		ErrorNoHalt("[MTFHD] GetHitBoxOrgans 失败: " .. tostring(tbl) .. "\n")
	end
end
MTFHD.EnsureArmorLayers = EnsureArmorLayers -- for rebuilding from class On hooks (right after the model swaps)

-- Corpse armor box availability fix:
--   The base game's ShootMatrix uses the RagdollOwner's armors for ragdolls to decide whether organ[7] is enabled,
--   but PostPlayerDeath's TransferItems clears the dead player's armors -> corpse armor boxes are skipped,
--   so bullets go straight to flesh damage -> wounds even without penetration. Here we fall back to the ragdoll's own armors.
--   Returns true only for corpses that have armors; living players / unarmored corpses are unaffected.
hook.Add("HG_OrganAvalible", "MTFHD_CorpseArmorAvailable", function(ent, name)
	if not IsValid(ent) then return end

	local rag = ent
	if ent:IsPlayer() and not ent:Alive() then
		rag = IsValid(ent.FakeRagdoll) and ent.FakeRagdoll or ent:GetNWEntity("RagdollDeath")
	end

	if not IsValid(rag) or not rag:IsRagdoll() then return end
	if rag.armors and table.HasValue(rag.armors, name) then return true end
end)

--=====================================================================
-- 5) Server: hit resolution + equipping
--=====================================================================
if SERVER then
	-- Debug switch: mtfhd_armor_debug 1 -> print which layer was hit on every hit
	-- ★ Local boolean cache: calling GetBool() on every shot in full-auto is a wasted ConVar query each time
	local armorDebug = ConVarExists("mtfhd_armor_debug") and GetConVar("mtfhd_armor_debug") or CreateConVar("mtfhd_armor_debug", "0", FCVAR_ARCHIVE, "打印 MTFHD 护甲命中判定")
	local armorDebugOn = armorDebug:GetBool()
	cvars.AddChangeCallback("mtfhd_armor_debug", function(_, _, new)
		armorDebugOn = tostring(new) == "1"
	end, "MTFHD_ArmorDebug")

	-- Penetration: physical bullets don't expose .bullet.Penetration (the inflictor is the shooting player, not the bullet),
	-- when missing, fall back to the attacker's current ammo: hg.ammotypeshuy[ammo].BulletSettings.Penetration.
	-- Memoized by ammoID: each ammo type is looked up only once.
	local penCache = {}

	-- Per-shot bookkeeping: "this shot was blocked by armor" (key = dmgInfo, weak keys; full-auto shots are independent)
	local blockedHits = setmetatable({}, { __mode = "k" })
	-- Per-shot bookkeeping: "this shot already had its damage multiplier applied" (only once when several layers overlap)
	local scaledHits = setmetatable({}, { __mode = "k" })

	-- Hit effect: throttled per player (at most once every 0.06 seconds)
	--   Every shot in full-auto still gets resolved, but the effect/impact sound won't flood the screen (no resolution is skipped).
	local FX_INTERVAL = 0.06
	local curTime = CurTime

	local function GetPenetration(dmgInfo)
		-- ★ Fast path: dmgInfo carries the ammo ID itself (native call, no entity/weapon iteration), a cache hit returns directly.
		local ammoID = dmgInfo:GetAmmoType()
		if ammoID and ammoID > 0 then
			local cached = penCache[ammoID]
			if cached ~= nil then return cached end
		end

		local inf = dmgInfo:GetInflictor()

		if IsValid(inf) and inf.bullet and inf.bullet.Penetration then
			return inf.bullet.Penetration
		end
		if IsValid(inf) and inf.Penetration then
			return inf.Penetration
		end

		-- On explosions GetActiveWeapon returns NULL (truthy in Lua), so the weapon must be checked with IsValid
		local wep = IsValid(inf) and inf:IsPlayer() and inf:GetActiveWeapon()
		ammoID = (IsValid(wep) and wep.GetPrimaryAmmoType and wep:GetPrimaryAmmoType()) or ammoID

		local cached = ammoID and penCache[ammoID]
		if cached ~= nil then return cached end
		if not ammoID then return 1 end

		local an = game.GetAmmoName(ammoID)
		local t = an and hg.ammotypeshuy and hg.ammotypeshuy[an]
		local pen = (t and t.BulletSettings and t.BulletSettings.Penetration) or 1

		penCache[ammoID] = pen
		return pen
	end

	-- Copies the base game's protec formula (protec is a file-local function in sv_equipment.lua, unreachable from outside)
	local function MTFHDProtect(org, dmgInfo, placement, armorID, hit, organ)
		local owner = org.owner
		if not IsValid(owner) then return 0 end

		-- Skin check: if the current model isn't this pack's Nu-7 -> the whole armor mechanic doesn't run
		if MTFHD.IsActive and not MTFHD.IsActive(owner) then return 0 end

		local def = MTFHD.ARMOR_BY_ID[armorID]
		local fallback = def and (def.rating or 10) or 10

		-- Use the protection value of whichever layer was hit (organ[8] is written by us)
		local rating = (organ and organ[8]) or fallback
		if type(rating) ~= "number" then
			local item = hg.armor[placement] and hg.armor[placement][armorID]
			rating = (item and item.protection) or fallback
		end

		local pen = GetPenetration(dmgInfo)

		-- Don't allocate a table: with no durability data, just use 1
		local health = owner.armors_health and owner.armors_health[armorID] or 1
		local prot = (rating - pen) * health

		if armorDebugOn then
			print(string.format("[MTFHD] 甲板=%s rating=%s pen=%.1f → %s",
				tostring(organ and organ[9]), tostring(rating), pen, prot < 0 and "击穿" or "挡住"))
		end

		-- Hit effect (sparks / impact sound): pure visuals, throttling doesn't affect armor resolution
		local now = curTime()
		if (owner.mtfhd_armorFxAt or 0) + FX_INTERVAL <= now then
			owner.mtfhd_armorFxAt = now

			-- Always metal sparks: the base game's ArmorEffect hard-requests surfaceprop 67 on penetration
			-- (impact_plastic), which spams when the content lacks that particle; here we go straight to 77
			if hg.ArmorEffectEx then
				hg.ArmorEffectEx(owner, dmgInfo, "MetalSpark", 77)
			elseif hg.ArmorEffect then
				hg.ArmorEffect(placement, armorID, dmgInfo, org, hit, prot)
			end
		end

		-- Penetrated: matches the base game's new armor (sv_equipment.lua protec):
		--   on penetration it also applies PenetratedDamageMul once, then lets the bullet through.
		if prot < 0 then
			blockedHits[dmgInfo] = nil
			if def and def.penetratedMul and not scaledHits[dmgInfo] then
				scaledHits[dmgInfo] = true
				dmgInfo:ScaleDamage(def.penetratedMul)
			end
			return 0
		end

		-- Not penetrated: convert to blunt first, then apply the reduction / impact force handling.
		-- The base game's protec uses the same order; DMG_CLUB keeps later damage derivation off the bullet path,
		-- and blockedHits makes the wound hook return restricted, double insurance against fake wounds.
		blockedHits[dmgInfo] = true
		dmgInfo:SetDamageType(DMG_CLUB)

		-- ★ Matches the base game's new armor (ProtectionDamageMul of ent_new_armor_*):
		--   when not penetrated, applies protectedMul once (only once per shot).
		if def and def.protectedMul and not scaledHits[dmgInfo] then
			scaledHits[dmgInfo] = true
			dmgInfo:ScaleDamage(def.protectedMul)
		end

		-- ★ Legacy field support: blockedKeep still works (it multiplies after protectedMul)
		if def and def.blockedKeep then
			dmgInfo:ScaleDamage(def.blockedKeep)
		end

		-- Not penetrated: impact force is scaled by the class's impact value (same as blunt; falls back to 0.4 when unset)
		local impactMul = def and (def.impact or def.blunt) or 0.4
		dmgInfo:SetDamageForce(dmgInfo:GetDamageForce() * impactMul)
		return 0.9
	end

	hg.organism = hg.organism or {}
	hg.organism.input_list = hg.organism.input_list or {}

	-- One callback per class torso/head (the 9th argument organ must be passed through)
	--   With no head piece (headId = nil, e.g. the commander's "no head armor") only the torso is registered
	for _, def in pairs(MTFHD.ARMOR_DEFS) do
		local torsoId, headId = def.torsoId, def.headId

		if torsoId then
			hg.organism.input_list[torsoId] = function(org, bone, dmg, dmgInfo, boneName, dir, hit, ricochet, organ)
				return MTFHDProtect(org, dmgInfo, "torso", torsoId, hit, organ)
			end
		end

		if headId then
			hg.organism.input_list[headId] = function(org, bone, dmg, dmgInfo, boneName, dir, hit, ricochet, organ)
				return MTFHDProtect(org, dmgInfo, "head", headId, hit, organ)
			end
		end
	end

	--=================================================================
	-- Blunt absorption pre-resolution: only applies to bullets whose "hit point falls inside a layer"
	--   The base game's sv_input.lua:612 calls this hook -> :615 snapshots GetDamage() into dmg_before
	--   -> the reduction must happen before the snapshot, otherwise bleeding / pain / shock all derive from the unreduced value.
	--   ★ hitgroup is unreliable in this build, and the arm hitgroup also covers forearms / hands;
	--     so use def.layers' bone position + half size for a local box test directly,
	--     positions without a layer (legs, hands, forearms, officer head, etc.) get no reduction at all.
	--=================================================================
	local localAng = Angle(0, 0, 0)
	local HIT_TOL = 2 -- a hit point within 2 units outside the layer surface also counts, avoiding missed edge cases

	local function HitProtectedBone(ply, def, dmgInfo)
		if not def or not def.layers then return false end

		local body = hg.GetCurrentCharacter and hg.GetCurrentCharacter(ply) or ply
		if not IsValid(body) then return false end

		local armors = ply.armors
		if not armors then return false end

		local dmgPos = dmgInfo:GetDamagePosition()
		for boneName, layers in pairs(def.layers) do
			local boneIndex = body:LookupBone(boneName)
			if boneIndex then
				local bonePos, boneAng = body:GetBonePosition(boneIndex)
				if bonePos then
					local localPos = WorldToLocal(dmgPos, localAng, bonePos, boneAng)
					for _, layer in ipairs(layers) do
						local armorID, _, offset, _, halfSize = layer[1], layer[2], layer[3], layer[4], layer[5]
						if (armors["torso"] == armorID or armors["head"] == armorID) and offset and halfSize then
							if math.abs(localPos.x - offset.x) <= halfSize.x + HIT_TOL
								and math.abs(localPos.y - offset.y) <= halfSize.y + HIT_TOL
								and math.abs(localPos.z - offset.z) <= halfSize.z + HIT_TOL then
								return true
							end
						end
					end
				end
			end
		end
		return false
	end

	hook.Add("PreHomigradDamage", "MTFHD_ArmorBlunt", function(ply, dmgInfo)
		if not IsValid(dmgInfo) then return end
		if not dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT) then return end

		local def = IsValid(ply) and MTFHD.ARMOR_DEFS[ply.PlayerClassName]
		if not def then return end
		-- Skin check: if the current model isn't this pack's Nu-7 -> no blunt absorption
		if MTFHD.IsActive and not MTFHD.IsActive(ply) then return end
		if not HitProtectedBone(ply, def, dmgInfo) then return end

		dmgInfo:ScaleDamage(def.blunt or 1)
	end)

	--=================================================================
	-- Not penetrated -> no bullet wound decal
	--   The base game's sv_input.lua:882 calls this hook, :884 skips whenever hook_info.restricted is true
	--=================================================================
	hook.Add("PreHomigradDamageBulletBleedAdd", "MTFHD_NoWoundWhenBlocked", function(ent, org, dmgInfo, hitgroup, harm, hitBoxs, inputHole, hook_info)
		if not hook_info or not blockedHits[dmgInfo] then return end

		hook_info.restricted = true
		hook_info.bleed = 0
	end)

	-- Clean up per-shot flags: HomigradDamage runs after wound resolution so it always fires; the weak table is an extra leak guard
	hook.Add("HomigradDamage", "MTFHD_BlockedCleanup", function(ply, dmgInfo)
		if dmgInfo then blockedHits[dmgInfo] = nil end
	end)

	--=================================================================
	-- Unequip (equipping always goes through MTFHD.GiveGear in sh_mtfhd.lua -> hg.AddArmor)
	--=================================================================
	function MTFHD.RemoveArmor(ply, classKey)
		if not IsValid(ply) or not ply.armors then return end

		-- classKey: on a class change PlayerClassName is already the new class next tick, so the caller must pass it
		local def = MTFHD.ARMOR_DEFS[classKey or ply.PlayerClassName]
		if not def then return end

		local changed = false
		if ply.armors["torso"] == def.torsoId then ply.armors["torso"] = nil changed = true end
		if def.headId and ply.armors["head"] == def.headId then ply.armors["head"] = nil changed = true end

		-- Also remove the mask / headset, otherwise they linger after a class change
		if def.face and ply.armors["face"] == def.face then ply.armors["face"] = nil changed = true end
		if def.ears and ply.armors["ears"] == def.ears then ply.armors["ears"] = nil changed = true end

		if changed and ply.SyncArmor then ply:SyncArmor() end
	end

	-- Organ template init: build layers only for our classes/models (globally shared table, don't insert for every model)
	hook.Add("PlayerInitialSpawn", "MTFHD_ArmorLayerInit", EnsureArmorLayers)
	hook.Add("Player Spawn", "MTFHD_ArmorLayerInit", EnsureArmorLayers)

	timer.Simple(1, function()
		for _, p in ipairs(player.GetAll()) do EnsureArmorLayers(p) end
	end)

	--=================================================================
	-- Corpses keep their armor (matches the Combine's force semantics)
	--=================================================================
	local function ApplyCorpseArmor(ragdoll, def)
		if not IsValid(ragdoll) or not def then return end

		ragdoll.armors = ragdoll.armors or {}
		ragdoll.armors["torso"] = def.torsoId
		if def.headId then ragdoll.armors["head"] = def.headId end

		ragdoll.armors_health = ragdoll.armors_health or {}
		ragdoll.armors_health[def.torsoId] = 1
		if def.headId then ragdoll.armors_health[def.headId] = 1 end

		ragdoll:SetNetVar("Armor", ragdoll.armors)
		EnsureArmorLayers(ragdoll)
	end

	hook.Add("RagdollDeath", "MTFHD_CorpseArmor", function(ply, ragdoll)
		if not IsValid(ply) or not IsValid(ragdoll) then return end

		local def = MTFHD.ARMOR_DEFS[ply.PlayerClassName]
		if not def then return end

		-- Ragdoll sync: model and bodygroups (helmet / mask / headset, etc.) match the living player
		if ragdoll:GetModel() ~= ply:GetModel() then ragdoll:SetModel(ply:GetModel()) end
		if MTFHD.ApplyBodygroups then MTFHD.ApplyBodygroups(ragdoll) end

		ApplyCorpseArmor(ragdoll, def)
		timer.Simple(0, function() ApplyCorpseArmor(ragdoll, def) end)
	end)

	for classKey, def in pairs(MTFHD.ARMOR_DEFS) do
		print(string.format("[MTFHD] 护甲已加载 %s：头部 %s / 其余 %s，钝伤吸收 %d%%",
			classKey, tostring(def.headRating or 0), tostring(def.rating or 0), math.Round((1 - (def.blunt or 1)) * 100)))
	end
end

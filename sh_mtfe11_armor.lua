--[[=====================================================================
	九尾狐（MTF-E11）· 护甲系统

	结构照 Combine：hg.armor[torso/head] 注册 + organism.input_list 回调 +
	additional 碰撞盒层。防护值【分层】：头部 10.4 / 颈·躯干·上臂·骨盆前后板 13，
	写在各层第 8 项，回调按命中板独立判定。
	骨盆只有前板+后板（左右侧、底面不设防）；大腿/小腿/前臂不挂层。

	★ protec() 是本体的文件局部函数，这里按同一公式自行实现：
	    prot = 命中板 rating - 子弹穿透值
	  伤害削减（钝伤 28% + 身体 1.0）统一在 sh_mtfe11.lua 的 PreHomigradDamage
	  前置结算；本回调只负责转钝伤 / 停子弹 / 削冲击力 / 命中特效。
	★ GetHitBoxOrgans(model, ent) 的 ent 不能传 nil（内部 ThatPlyIsFemale 会解引用），
	  否则整个文件加载中断 → 护甲层与 input_list 全不注册、子弹直接穿身。
=====================================================================]]

E11NTF = E11NTF or {}
if E11NTF.armorLoaded then return end
E11NTF.armorLoaded = true

local CFG           = (MTFE11 and MTFE11.CFG) or {}

-- 分层防弹指数：头部 10.4 / 颈·躯干·左右上臂·骨盆 13
--   ★ 每块护甲板的第 8 项 = 该板自己的防弹指数，MTFE11Protect 从 organ[8] 读，
--     而不是用全局常量 → 不同部位穿透判定各自独立。
--=====================================================================
local ARMOR_RATING = 13   -- 颈、躯干、左右上臂、骨盆主值
local HEAD_RATING  = 10.4 -- 头部（整头一个盒子，不再分面部）

--=====================================================================
-- 1) 护甲数据（躯干 + 头部）
--    几何/骨骼照抄本体的 cmb_armor / cmb_helmet
--    ★ 必须放在 if SERVER 之外（客户端渲染也查 hg.armor[placement][id]）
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
-- 护甲层布局
--   organ[5] 是【半尺寸】，中心 = LocalToWorld(organ[3], organ[4])；
--   命中取射线最近交点 → 护甲盒要比器官更外扩才会先命中。
--   头/颈/胸/侧腹/上臂 = 全向；骨盆 = 只有前板+后板（本体 Pelvis 轴向
--   X 左右 / Y 上下 / Z 前后、--back 在 Z≈-4 → 左右侧与底面不设防）；
--   大腿/小腿/前臂不写入。
--=====================================================================
-- 每根骨骼可挂多块板；第 8 项 = 该板防弹指数，第 9 项 = 去重标签
local ARMOR_LAYERS = {
	-- 头部：整头一个盒子（13），不再分面部板
	--   恢复完整尺寸：中心 (3,-1.5,0) + 半尺寸 (7,7,5)
	--   → 前后 Y -8.5 ~ +5.5、左右 Z ±5、上下 X ±7，后脑勺/耳朵都包住
	["ValveBiped.Bip01_Head1"] = {
		{ "mtfe11_helmet", 1, Vector(3, -1.5, 0), Angle(0, 0, 0), Vector(7, 7, 5), Color(250, 255, 0), true, HEAD_RATING, "mtfe11_head" },
	},
	["ValveBiped.Bip01_Neck1"] = {
		{ "mtfe11_helmet", 1, Vector(0, 0, 0), Angle(0, 0, 0), Vector(4, 4, 4), Color(250, 255, 0), true, ARMOR_RATING, "mtfe11_neck" },
	},
	-- 躯干 / 侧腹：全向 13（侧腹保护由 Spine 这一块提供）
	["ValveBiped.Bip01_Spine2"] = {
		{ "mtfe11_armor", 1, Vector(3, 2, 0), Angle(0, 0, 90), Vector(11, 7, 6), Color(255, 242, 0), true, ARMOR_RATING, "mtfe11_chest" },
	},
	["ValveBiped.Bip01_Spine1"] = {
		{ "mtfe11_armor", 1, Vector(0, 0, 0), Angle(0, 0, 0), Vector(7, 7, 6), Color(255, 242, 0), true, ARMOR_RATING, "mtfe11_upperchest" },
	},
	["ValveBiped.Bip01_Spine"] = {
		{ "mtfe11_armor", 1, Vector(3, 2, 0), Angle(0, 0, 0), Vector(7, 7, 8), Color(255, 242, 0), true, ARMOR_RATING, "mtfe11_flank" },
	},
	-- 骨盆：只有前板 + 后板（侧面、底面不设防），防护 13
	["ValveBiped.Bip01_Pelvis"] = {
		{ "mtfe11_armor", 1, Vector(0, 2, 4),    Angle(0, 0, 0), Vector(5.5, 4, 1), Color(255, 242, 0), true, ARMOR_RATING, "mtfe11_pelvis_front" },
		{ "mtfe11_armor", 1, Vector(0, 2, -5.5), Angle(0, 0, 0), Vector(5.5, 4, 1), Color(255, 242, 0), true, ARMOR_RATING, "mtfe11_pelvis_back" },
	},
	-- 左右大胳膊（上臂）：全向 13（与躯干统一）
	["ValveBiped.Bip01_L_UpperArm"] = {
		{ "mtfe11_armor", 1, Vector(3, -1, 0), Angle(0, 0, 90), Vector(5, 4, 4), Color(255, 242, 0), true, ARMOR_RATING, "mtfe11_larm" },
	},
	["ValveBiped.Bip01_R_UpperArm"] = {
		{ "mtfe11_armor", 1, Vector(3, -1, 0), Angle(0, 0, 90), Vector(5, 4, 4), Color(255, 242, 0), true, ARMOR_RATING, "mtfe11_rarm" },
	},
}

-- 主文件据此做“命中点是否落在甲板内”判定；主文件先加载，运行时再读这张表
E11NTF.ARMOR_LAYERS = ARMOR_LAYERS

-- 共享器官模板（male / female 两张全局表）只插一次板：
--   以前每次 Player Spawn 都会把 9 块板在整张表里重扫一遍，没必要。
--   ★ 键用弱引用表，模板被重建时会自然失效（热重载时本文件重新 include，标志也重置）
local layersInserted = setmetatable({}, { __mode = "k" })

local function InsertArmorLayers(organsTbl)
	if not organsTbl or layersInserted[organsTbl] then return end
	for bone, layers in pairs(ARMOR_LAYERS) do
		local t = organsTbl[bone]
		if t then
			-- 清掉旧版残留：
			--   1) 未带标签的老层（骨盆全向大盒会让"侧面不设防"失效）
			--   2) 已删除的 mtfe11_face 面部板（带标签，热重载时不会被新表覆盖，必须主动清）
			for i = #t, 1, -1 do
				local o = t[i]
				if (o[1] == "mtfe11_armor" or o[1] == "mtfe11_helmet")
					and (o[9] == nil or o[9] == "mtfe11_face") then
					table.remove(t, i)
				end
			end

			-- 同一骨骼可插入多块板，按第 9 项唯一标签幂等去重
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

-- 用真实玩家实体取得器官模板（GetHitBoxOrgans 需要 ent 才能判性别，nil 会报错）
local function EnsureArmorLayers(ent)
	if not IsValid(ent) then return end
	if not hg.organism or not hg.organism.GetHitBoxOrgans then return end
	local ok, tbl = pcall(hg.organism.GetHitBoxOrgans, ent:GetModel(), ent)
	if ok and tbl then
		InsertArmorLayers(tbl)
	elseif not ok then
		ErrorNoHalt("[E11NTF] GetHitBoxOrgans 失败: " .. tostring(tbl) .. "\n")
	end
end

--=====================================================================
-- 3) 自定义 protec（服务端）：参考本体的 protec 公式实现
--=====================================================================
if SERVER then
	-- ★ 性能优化：弹药 → 真实穿透值是静态数据，按 ammoID 记忆化。
	--   原来【每次子弹命中护甲】都要 game.GetAmmoName + 多层表查找；
	--   现在同一弹种只查一次。缓存的只是查表结果，判定公式与数值完全不变。
	local penCache = {}

	-- 逐发记账：这一发被护甲挡住（弱键，dmgInfo 回收后自动清）
	local blockedHits = setmetatable({}, { __mode = "k" })

	-- ★ 突甲性能：冲锋枪连射时每发子弹都会走 MTFE11Protect。这里把两处最贵的
	--   纯表现操作压掉（护甲判定本身一发都不少）：
	--   1) 命中特效/撞击声按玩家节流（0.06 秒最多一次）；
	--   2) 复用同一个 EffectData，避免每发新建 userdata（GMod 的 EffectData 是分配出来的）。
	local impactFx = EffectData()
	local FX_INTERVAL = 0.06
	local curTime = CurTime

	-- 碎裂惩罚：返回要从有效防护里减掉的量（rating = 命中那块板自己的防弹指数）
	local function ShatterPenalty(frac, rating)
		if frac <= 0 then return rating end        -- 归零：有效防护 = 0
		if frac < 0.3 then return 0.6 end         -- <30%  : -0.6
		if frac <= 0.7 then return 0.3 end        -- 30~70%: -0.3
		return 0                                   -- >70%  : 正常
	end

	local function MTFE11Protect(org, bone, dmg, dmgInfo, placement, armorID, boneindex, dir, hit, ricochet, organ)
		local owner = org.owner
		if not IsValid(owner) then return 0 end
		-- 外观不是九尾狐模型 → 护甲不参与判定（子弹直接穿过去，不减伤不停弹）
		if E11NTF.ModelOK and not E11NTF.ModelOK(owner) then return 0 end

		-- ★ 分层防弹指数：命中哪块板就用哪块板的 rating（organ[8]）。
		--   本体 sv_input.lua:33 / :51 的 Trace_Bullet / Trace_Blast 都把命中的
		--   organ 作为第 9 个参数传进回调 → 头部 10.4 / 颈·躯干·左右上臂 13 各自判定；
		--   拿不到（旧版层 / 其它路径）时回退到主值 13。
		local rating = (organ and tonumber(organ[8])) or ARMOR_RATING

		-- ★ 参考本体【联合军】护甲的 force 机制（sv_equipment.lua:224-227 的 protec 首行
		--   槽位检查，联合军各 cmb_* 回调前 force=true 跳过，见 :401-508）：
		--   本体 protec 首行是
		--     if not force and org.owner.armors[placement] ~= armor then return 0 end
		--   Combine 的每个 input_list.cmb_* 调用前都设 force=true 跳过这次槽位检查，
		--   所以死亡后 armors 被清空或转移给尸体时，护甲照样挡弹。
		-- 不在这里二次检查 armors[placement]：OBB 生成条件已筛过"是否穿着"，
		--   否则尸体 armors 为空时会直接 return 0（尸体不防弹）。
		-- 穿透值：物理子弹拿不到 .bullet.Penetration（inflictor 是开枪玩家），
		--   缺失时从攻击者当前弹药反查 hg.ammotypeshuy[弹药].BulletSettings.Penetration。
		local inf = dmgInfo:GetInflictor()
		local pen = 1
		if IsValid(inf) and inf.bullet and inf.bullet.Penetration then
			pen = inf.bullet.Penetration
		elseif IsValid(inf) and inf.Penetration then
			pen = inf.Penetration
		else
			-- 爆炸时 GetActiveWeapon 返回 NULL（Lua 里 truthy），必须 IsValid 判武器
			local wep = IsValid(inf) and inf:IsPlayer() and inf:GetActiveWeapon()
			local ammoID = (IsValid(wep) and wep.GetPrimaryAmmoType and wep:GetPrimaryAmmoType())
				or dmgInfo:GetAmmoType()
			if ammoID then
				local cached = penCache[ammoID]
				if cached ~= nil then
					pen = cached
				else
					local an = game.GetAmmoName(ammoID)
					local t = an and hg.ammotypeshuy and hg.ammotypeshuy[an]
					pen = (t and t.BulletSettings and t.BulletSettings.Penetration) or 1
					penCache[ammoID] = pen
				end
			end
		end

		owner.armors_health = owner.armors_health or {}
		local frac = owner.armors_health[armorID] or 1

		-- 有效防护 = 该板 rating - 碎裂惩罚（耐久无限 → 恒为该板 rating）
		local effRating = math.max(rating - ShatterPenalty(frac, rating), 0)
		local prot = effRating - pen

		-- 命中特效（火花 / 弹孔 / 撞击声）：纯表现，节流不影响护甲判定
		local now = curTime()
		if (owner.mtfe11_armorFxAt or 0) + FX_INTERVAL <= now then
			owner.mtfe11_armorFxAt = now

			-- 本体 ArmorEffect：击穿用 "Impact"，未击穿用护甲数据里的 effect="MetalSpark"
			if hg.ArmorEffect then hg.ArmorEffect(placement, armorID, dmgInfo, org, hit, prot) end

			-- 未击穿再补一次 "Impact" 弹孔（本体只在击穿时用 Impact），复用同一个 EffectData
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
			-- 击穿：伤害削减已由 PreHomigradDamage 结算，这里只放行子弹
			blockedHits[dmgInfo] = nil
			return 0
		end

		-- 未击穿：转钝伤并把子弹停在这一层（不要再 ScaleDamage，会二次扣减）
		-- 冲击力按 CFG.ARMOR_BLUNT_KEEP 削减（与钝伤吸收同值，旧 IMPACT_KEEP 已并入）
		blockedHits[dmgInfo] = true
		local impactMul = CFG.ARMOR_BLUNT_KEEP or 0.4 -- 与钝伤同值（旧 IMPACT_KEEP 已并入）
		dmgInfo:SetDamageType(DMG_CLUB)
		dmgInfo:SetDamageForce(dmgInfo:GetDamageForce() * impactMul)

		return 0.9 -- 子弹停在这层
	end

	hg.organism = hg.organism or {}
	hg.organism.input_list = hg.organism.input_list or {}

	-- ★ 第 9 个参数 organ 必须透传：每块护甲板自己的防弹指数存在 organ[8]
	hg.organism.input_list["mtfe11_armor"] = function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet, organ)
		return MTFE11Protect(org, bone, dmg, dmgInfo, "torso", "mtfe11_armor", boneindex, dir, hit, ricochet, organ)
	end

	hg.organism.input_list["mtfe11_helmet"] = function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet, organ)
		return MTFE11Protect(org, bone, dmg, dmgInfo, "head", "mtfe11_helmet", boneindex, dir, hit, ricochet, organ)
	end

	-- 未击穿不留伤口 / 不流血：本体 sv_input.lua:882 调本钩子，:884 只要
	-- hook_info.restricted 为真就跳过 AddWound。活人和尸体共用 dmgInfo 记账，
	-- 所以尸体被未击穿的子弹打中也同样不留枪伤。
	hook.Add("PreHomigradDamageBulletBleedAdd", "MTFE11_NoWoundWhenBlocked", function(ent, org, dmgInfo, hitgroup, harm, hitBoxs, inputHole, hook_info)
		if not hook_info or not blockedHits[dmgInfo] then return end
		hook_info.restricted = true
		hook_info.bleed = 0
	end)

	-- 清理逐发标记：HomigradDamage 排在 wound 结算之后，必定跑到
	hook.Add("HomigradDamage", "MTFE11_BlockedCleanup", function(ply, dmgInfo)
		if dmgInfo then blockedHits[dmgInfo] = nil end
	end)

	-- 插入器官层：male / female 模板全局共享，任何一名玩家出生时确保一次即可
	hook.Add("Player Spawn", "MTFE11_ArmorLayerInit", EnsureArmorLayers)
	timer.Simple(1, function() -- 补一次：热加载时已经在场上的玩家
		for _, p in ipairs(player.GetAll()) do EnsureArmorLayers(p) end
	end)

	-- 重生补穿护甲不在这里做：主文件 MTFE11_Rebuff（同一个 Player Spawn 事件、
	--   注册更早）已经调用 ApplyArmor，重复注册只会让同一件事跑两遍。

	-- ★ 尸体防弹保留机制（联合军 force 护甲 + 本体尸体数据转移的双保险）
	--   本体 PostPlayerDeath → hg.TransferItems(sv_inventory.lua:263-283) 会
	--   ragdoll:SetNetVar("Armor", ply.armors) 并清空玩家 armors；但它依赖
	--   RagdollDeath 实体有效且 hook 时序靠后，一旦失效或顺序颠倒，
	--   ragdoll.armors 为空 → sh_hitboxorgans.lua:60 的
	--   table.HasValue(ent.armors, organ[1]) 不成立 → 护甲 OBB 根本不生成。
	--   RagdollDeath 由 sv_tier_0.lua:40 在尸体 organism 建立时触发；这里主动
	--   给九尾狐的尸体补写护甲表 + 同步 NetVar + 再插一次共享器官模板，
	--   保证尸体从生成起就带护甲层，直到尸体被删（CallOnRemove 清理）。
	local function ApplyCorpseArmor(ragdoll)
		if not IsValid(ragdoll) then return end
		ragdoll.armors = ragdoll.armors or {}
		ragdoll.armors["torso"] = "mtfe11_armor"
		ragdoll.armors["head"]  = "mtfe11_helmet"
		ragdoll.armors_health = ragdoll.armors_health or {}
		ragdoll.armors_health["mtfe11_armor"] = 1
		ragdoll.armors_health["mtfe11_helmet"] = 1
		ragdoll:SetNetVar("Armor", ragdoll.armors)

		-- 尸体的 org.owner = ragdoll（sv_tier_0.lua:45）；护甲层是全局共享模板，
		-- 再插一次可覆盖尸体被 ThatPlyIsFemale 判为 female 而拿到另一张模板的情况
		EnsureArmorLayers(ragdoll)
	end

	hook.Add("RagdollDeath", "MTFE11_CorpseArmor", function(ply, ragdoll)
		if not IsValid(ply) or not IsValid(ragdoll) then return end

		-- 三选一即可认定为九尾狐（类名 helper 由主文件提供，避免重复实现）
		local isMTF = (E11NTF.IsMTF and E11NTF.IsMTF(ply))
			or (ply.armors and (ply.armors["torso"] == "mtfe11_armor" or ply.armors["head"] == "mtfe11_helmet"))
		if not isMTF then return end

		ApplyCorpseArmor(ragdoll)
		-- 本体的 hg.TransferItems 可能在本次 hook 之后才用 ply.armors 覆盖
		-- ragdoll.armors；若那时玩家 armors 已清空会把护甲表冲掉 → 一帧后补写
		timer.Simple(0, function() ApplyCorpseArmor(ragdoll) end)
	end)

	print("[E11NTF] 护甲模块已加载：分层防弹 (头部 " .. HEAD_RATING .. " / 颈·躯干·左右上臂 " .. ARMOR_RATING .. ") 已注册")

	-- 兼容层：本体 sv_input.lua:51 Trace_Blast 缺兜底 return，爆炸时
	--   funcInput 返回 nil 会让 BlastTrace 拿 nil 做算术崩溃（本体固有 bug）。
	--   这里包一层 or 0，不改本体文件、不改伤害数值。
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

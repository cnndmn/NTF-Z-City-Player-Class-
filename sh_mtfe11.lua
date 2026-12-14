--[[=====================================================================
	九尾狐（MTF-E11）· 职业主文件
	外观 / 体质 / 伤害与移速 / 脚步音 / 武器发放 / 护甲穿戴 / 夜视仪+耳机。
	护甲系统在 sh_mtfe11_armor.lua，语音在 sh_mtfe11_voice.lua（gear 已并入本文件）

	★ 三个坑：体力是表(org.stamina)，消耗倍率在【玩家字段】StaminaExhaustMul；
	  装备由 self:PlayerClassEvent("GiveEquipment", ...) 派发，别手动调；
	  蹲下是 ply:Crouching()，没有 IsCrouching()。
=====================================================================]]

MTFE11 = MTFE11 or {}

MTFE11.CLASS_NAME = "MTFE11" -- 注册名，命令/判定都靠它

MTFE11.CFG = {
	-- 核心体质字段（直接覆写 organism 字段，幂等）
	RECOILMUL      = 0.74, -- 后座倍率 0.74
	MELEESPEED     = 1.35, -- 近战伤害乘区 → ply.MeleeDamageMul（本体默认 1；不是 org.meleespeed）
	-- 血量完全交给本体：默认 5000 + 本体自然回血，不再覆写、不再每帧补段
	BLEEDINGMUL    = 0.88, -- 流血速率乘区（本体默认 1）→ 比默认慢 12%
	LEGSTRENGTH    = 1.25, -- 腿力（org.legstrength，本体默认 1）

	-- 痛苦入账倍率（恐惧不再改动：九尾狐走本体原版的 fear；受伤倍率本就是 1.0，已删）
	PAINMUL        = 0.85, -- 抗疼：每次受伤「新增」的痛觉 ×0.85（削 org.painadd 的 delta）

	-- 护甲钝伤吸收 28%（只作用于穿护甲 + 子弹/霰弹，PreHomigradDamage 前置结算）
	--   同一数值也用于"未击穿时冲击力削减"（旧 IMPACT_KEEP 已并入，避免两处同值漂移）
	ARMOR_BLUNT_KEEP = 0.72,

	-- 防毒不做自定义 hook：直接装备 Z-City 原生 mask2（本体只认它，sv_input.lua:1240）

	-- 耐力上限交给本体（range=180、max 每帧重算），这里只写回复乘区
	STAMINA_REGEN  = 1.07, -- 本体默认 1 → +7%（独立于移速，改这里只影响体力回复）

	-- 移速 +11%
	SPEED_MUL      = 1.11,
}

--=====================================================================
-- 模型只写外部引用（Workshop 2900942625），本包不含模型/材质（版权）
--   登记见 lua/autorun/mwiireyesdeadnight.lua；骨骼仍是 ValveBiped.Bip01_*
--=====================================================================
local MODEL_PATH = "models/scp_cb_hd/humans/mtf/mtf_e11_pm.mdl"

local CLASS_NAME = MTFE11.CLASS_NAME
local CFG = MTFE11.CFG

-- 归属判定：PlayerClassName 或 mtfe11_class 任一命中都算九尾狐。
--   ★ 全文件（以及护甲文件）只此一处定义，避免 5 处手写判定漂移。
local function IsMTF(ent)
	return IsValid(ent) and (ent.PlayerClassName == CLASS_NAME or ent.mtfe11_class == CLASS_NAME)
end
E11NTF.IsMTF = IsMTF

--=====================================================================
-- 外观校验：必须是本包引用的九尾狐模型
--   ★ 玩家用 Z-City 外观菜单换成别的皮肤 → 整个职业被动停摆
--     （体质 / 护甲减伤 / 疼痛削减 / 移速 / 脚步音 / 语音 / 夜视仪开关全部不生效）；
--     换回九尾狐外观后自动恢复，并在控制台打印英文提示。
--=====================================================================
local MODEL_LOWER = string.lower(MODEL_PATH)
local function ModelOK(ent)
	if not IsValid(ent) then return false end
	local m = ent:GetModel()
	if m == MODEL_PATH then return true end -- 常见路径：直接比较，零分配
	return isstring(m) and string.lower(m) == MODEL_LOWER
end
E11NTF.MODEL_PATH = MODEL_PATH
E11NTF.ModelOK = ModelOK

--=====================================================================
-- Z-City 显示名前缀 + 名字颜色（只作用于 Z-City 内，不改 GMod 原生名称）
--   本体 fake/cl_fake.lua:567-579 定义 GetPlayerName() = GetNWString("PlayerName","")；
--   zchat 用 GetNWString("PlayerName", ply:Nick())；SWAT / Metrocop / Combine 等职业
--   也都在自己的 CLASS.On 里用 SetNWString("PlayerName", ...) 设显示名。
--   ★ 前缀只写这条 NW 字符串；ply:Nick()（GMod 原生名 / 计分板 / Steam 名）不受影响。
--   ★ NWString 是纯文本，装不下颜色 → 颜色走本体统一的 PlayerColor（NWVector）：
--     cl_hud.lua:380 自己名字 / cl_chat.lua:21 聊天 / zchat/sh_chat.lua:260 控制台
--     Rebel / SWAT / Combine 等职业也都是在 CLASS.On 里 SetPlayerColor 上色。
--     它只给"标记了 bSetColor 的配件"染色（new_appearance/cl_init.lua:155），不染本体模型。
--=====================================================================
local ZC_NAME_COLOR = Color(101, 67, 33) -- 深棕 #654321（嫌暗可换 139,69,19 鞍棕）

-- 首位是当前前缀，后面是旧版前缀（热重载后不会叠成两层）
local ZC_NAME_PREFIXES = { "{MTF E11 NTF} ", "E11 Nine-tailed fox " }
local ZC_NAME_PREFIX   = ZC_NAME_PREFIXES[1]

-- 取「加前缀前」的 Z-City 显示名；从未设过则回退到原生名（只读 Nick，不改它）
local function ZCBaseName(ply)
	local base = ply:GetNWString("PlayerName", "")
	if base == "" then return ply:Nick() end
	-- 防止重复叠加（例如别的路径已经带过前缀）
	for _, pre in ipairs(ZC_NAME_PREFIXES) do
		if string.sub(base, 1, #pre) == pre then return string.sub(base, #pre + 1) end
	end
	return base
end

local function ZCSetName(ply)
	-- 只在首次进入时记录原名；重复 On（如重生）不会把带前缀的名字当成原名
	if ply.mtfe11_zc_base_name == nil then
		ply.mtfe11_zc_base_name = ZCBaseName(ply)
	end
	ply:SetNWString("PlayerName", ZC_NAME_PREFIX .. ply.mtfe11_zc_base_name)
end

local function ZCRestoreName(ply)
	if ply.mtfe11_zc_base_name == nil then return end
	-- 还原到进入九尾狐之前的 Z-City 显示名 → 其它状态下名称保持不变
	ply:SetNWString("PlayerName", ply.mtfe11_zc_base_name)
	ply.mtfe11_zc_base_name = nil
end

local CLASS = player.RegClass(CLASS_NAME)

CLASS.CanEmitRNDSound = false -- 不发随机闲聊音（避免混入普通人语音）

--=====================================================================
-- 外观
--=====================================================================
local function ApplyAppearance(self)
	if not IsValid(self) then return end
	-- 外部模型未挂载时给一条提示（util.IsValidModel 比 file.Exists 准：文件在 ≠ 能加载）
	if not util.IsValidModel(MODEL_PATH) then
		print("[E11NTF] Model not mounted (external addon required): " .. MODEL_PATH)
	end
	self:SetModel(MODEL_PATH)
end

--=====================================================================
-- 体质增益：直接覆写 organism 字段（幂等）
--=====================================================================
local function ApplyBuffs(ply)
	local org = ply.organism
	if not org then return end

	-- 耐力：只写回复乘区；range / max 是本体硬上限，不覆写
	if org.stamina then org.stamina["regen"] = CFG.STAMINA_REGEN end

	-- 抗性 / 体质类字段（本体读取格式为 xxx or 1）
	org.recoilmul      = CFG.RECOILMUL
	org.bleedingmul    = CFG.BLEEDINGMUL
	org.legstrength    = CFG.LEGSTRENGTH

	-- 只写上面这几项；不覆写本体强势状态字段，也别补回"改一个布尔就能开"的开关。
	-- 近战走玩家级 ply.MeleeDamageMul（org.meleespeed 是本体不消费的死字段）
	ply.MeleeDamageMul = CFG.MELEESPEED
end

-- 体质补挂：organism 可能晚于本函数一帧才建好 → 重试 0.1s×10，不靠固定次数猜时序
--   （结构参考 NU7 sh_mtfhd.lua:430 与本体 Gordon 的 createhev 写法：能拿到就立刻写）
local function ApplyBuffsWhenReady(ply, tries)
	if not IsMTF(ply) then return end -- 换职业/死亡后自动停止重试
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
-- 护甲穿戴（躯干 + 头部）
--=====================================================================
local function ApplyArmor(ply)
	if not IsValid(ply) then return end
	ply.armors = ply.armors or {}
	ply.armors_health = ply.armors_health or {}

	ply.armors["torso"] = "mtfe11_armor"
	ply.armors["head"]  = "mtfe11_helmet"
	ply.armors_health["mtfe11_armor"] = 1   -- 满耐久（耐久设为无限，见 sh_mtfe11_armor.lua）
	ply.armors_health["mtfe11_helmet"] = 1

	if ply.SyncArmor then ply:SyncArmor() end
end

--=====================================================================
-- face 槽限制（照 NU7 HD 的写法：CanEquipArmor 钩子 + 兜底清理）
--   九尾狐只能戴防毒面具 mask2；其它面罩 / 护目镜 / 面槽夜视仪
--   （如 T-7 热成像 thermalvision1）一律拒绝。
--   ★ 只判九尾狐：其它玩家的穿戴流程零影响。
--=====================================================================
local FACE_ARMOR = "mask2"

-- face 槽兜底：别的插件直接写 ply.armors（旧存档 / 掉落替换 / 换职业残留）
--   会绕过 hg.AddArmor → 这里把戴错的 face 件摘掉（只清表 + SyncArmor，不掉实体）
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
-- 夜视仪 + 耳机
--   夜视仪 = ent_new_nvg_base（本体【新装备系统】EYES 槽）→ 不占 face 槽，
--            所以 face 槽可以留给防毒面具 mask2，两者不再二选一
--   耳机   = headphones1（本体 ears 槽经典护甲，MSA Sordin Supreme PRO-X/L；
--             对讲由 weapon_walkie_talkie 提供）
--   正常装备、正常显示、正常可脱下：不隐藏、不加任何拦截
--   开关：轮盘项只在新版夜视仪戴着时出现；点击直接切网络变量（跳过本体 0.6s 延迟）
--   发放入口：下面的 CLASS.GiveEquipment；重生补发在 "Player Spawn" 的 MTFE11_Rebuff
--=====================================================================
local NVG_ENT   = "ent_new_nvg_base"
local EYES_SLOT = ZC_ARMOR_SLOT_EYES or 6
local HEADSET   = "headphones1"

-- 按 EYES 槽找夜视仪（双端可用）
local function FindNVG(ply)
	if not ply.GetEquipmentBySlot then return nil end
	local ent = ply:GetEquipmentBySlot(EYES_SLOT)
	if IsValid(ent) and ent:GetClass() == NVG_ENT then return ent end
	return nil
end

-- 移除内置夜视仪：先从 NetVar 摘干净再删实体（否则轮盘遍历会拿到已删实体的索引而报错）
--   ★ 只删【我们自己发的】那台（EnsureGear 里打 mtfe11_builtin 标记）：
--     hg.ExplodeHead 是全局包装，会对任何爆头实体调用本函数，
--     不加标记会把别人（点商店 / 其它职业）的新版夜视仪一起删掉。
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

local EnsureGear -- 文件级 local：GiveEquipment 与重生钩子都要用

if SERVER then
	-- face 槽限制：走本体 CanEquipArmor 钩子（hg.AddArmor:58 调它，返回 false 拒绝）
	--   ★ 只判九尾狐，且 equipment 可能是 "ent_armor_mask2" 形式，先去前缀再判槽位
	hook.Add("CanEquipArmor", "MTFE11_ArmorRestrict", function(ply, equipment)
		if not IsValid(ply) or ply.PlayerClassName ~= CLASS_NAME then return end
		if not isstring(equipment) or not (hg and hg.GetArmorPlacement) then return end
		local name = string.Replace(equipment, "ent_armor_", "")
		if hg.GetArmorPlacement(name) == "face" and name ~= FACE_ARMOR then return false end
	end)

	-- 耳机走本体 hg.AddArmor：经过 CanEquipArmorPiece / CanEquipArmor / whitelistClasses / SyncArmor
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

		-- 夜视仪：EYES 槽已被别的装备占用时先卸下，避免两件并存
		if not IsValid(FindNVG(ply)) then
			local occ = ply:GetEquipmentBySlot(EYES_SLOT)
			if IsValid(occ) and occ.GetClass and occ:GetClass() ~= NVG_ENT and occ.Unwear then
				occ:Unwear(ply)
			end
			local nvg = ents.Create(NVG_ENT)
			if IsValid(nvg) then
				nvg:SetPos(ply:GetPos()) -- 先给坐标，避免 Spawn 时引擎报 Crazy origin
				nvg:Spawn()
				nvg:Wear(ply) -- 正常穿戴：写 zc_equipment 数组与槽位映射
			end
		end

		-- 归属标记：只认我们自己发的这台（RemoveNVG 会据此判断，避免误删别人的夜视仪）
		local worn = FindNVG(ply)
		if IsValid(worn) then worn.mtfe11_builtin = true end

		-- 防毒面具（face 槽）：先摘掉戴错的 face 件，再穿 mask2
		--   （本体原生防毒判定只认 mask2，见 sv_input.lua:1240）
		EnforceFaceArmor(ply)
		if ply.armors["face"] ~= FACE_ARMOR then EquipArmor(ply, FACE_ARMOR) end
		if ply.armors["ears"] ~= HEADSET then EquipArmor(ply, HEADSET) end

		if not ply.mtfe11_gear_reported then
			ply.mtfe11_gear_reported = true
			print(string.format("[E11NTF] 装备发放: nvg=%s face=%s ears=%s",
				IsValid(FindNVG(ply)) and "OK" or "MISSING",
				tostring(ply.armors["face"]), tostring(ply.armors["ears"])))
		end
	end

	-- face 槽只允许 mask2（CanEquipArmor 钩子 + EnforceFaceArmor，见上）。
	-- ★ 内置夜视仪【不锁】：脱戴、交换、丢弃全走本体 ENT:CanWear / Use / Unwear
	--   （本体在槽位冲突时会自动脱下旧件再穿新件）；重生时 EnsureGear 会补回来。
	--   参考落锤 sh_mtfhd_gear.lua:9 —— 不包装装备原型，少一处全局侵入。

	-- 爆头：夜视仪随脑袋一起没（死亡时已随 ItemsTransfered 转移到尸体上，这里直接删）
	local explodeWrapped = false
	local function WrapExplodeHead()
		if explodeWrapped or not hg.ExplodeHead then return end
		explodeWrapped = true
		local orig = hg.ExplodeHead
		function hg.ExplodeHead(ent, ...)
			local res = orig(ent, ...)
			-- 本体在 timer.Simple(0) 里才置 headexploded，延后一帧再删
			timer.Simple(0, function()
				RemoveNVG(ent)
			end)
			return res
		end
	end
	WrapExplodeHead()
	hook.Add("InitPostEntity", "MTFE11_WrapExplode", WrapExplodeHead)

	--=====================================================================
	-- 新版夜视仪开关（只服务九尾狐自己那台 ent_new_nvg_base）
	--   本体 Enable() 是 0.6 秒延迟 + 取反（ent_new_nvg_base.lua:89-102），连点会互相取消
	--   → 这里直接切网络变量，点一下立即生效。
	--   ★ 只按 EYES 槽取「本玩家自己的」实体；旧版 nightvision1 / 别的 mod 的夜视仪
	--     一律不碰，它们的开关仍由本体 9NVG 或那个 mod 自己的入口负责。
	--=====================================================================
	if util and util.AddNetworkString then
		util.AddNetworkString("mtfe11_nvg_toggle")
	end

	net.Receive("mtfe11_nvg_toggle", function(len, ply)
		if not IsValid(ply) or ply.PlayerClassName ~= CLASS_NAME then return end
		if not ModelOK(ply) then return end -- 外观不是九尾狐 → 夜视仪开关不响应
		if not ply:Alive() or not ply.organism or ply.organism.otrub then return end

		local nvg = FindNVG(ply)
		if not IsValid(nvg) or not nvg.SetEnabled then return end

		local on = nvg.GetEnabled and nvg:GetEnabled()
		nvg:SetEnabled(not on)
		if nvg.SetBlurAfterNVG then nvg:SetBlurAfterNVG(8) end -- 保留本体开场那一下模糊
		if hg and hg.RunZManipAnim then
			hg.RunZManipAnim(ply, "visordown", on, on and 1 or 1.5)
		end
	end)
end

--=====================================================================
-- 轮盘入口：只在「新版夜视仪真的戴着」时出现
--   旧版 nightvision1 / 其他 mod 的夜视仪 → 我们不出项，由本体 9NVG 或那个 mod 接管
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
		if not ModelOK(ply) then return end -- 外观不是九尾狐 → 不出夜视仪开关

		local org = ply.organism or {}
		if org.otrub or org.canmove == false then return end

		-- ★ 判据只看「EYES 槽是不是我们的新版夜视仪」：
		--   没有就不加这一项（把轮盘让给本体/别的 mod）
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
-- 职业进入 / 离开
--=====================================================================
function CLASS.Off(self)
	if CLIENT then return end

	self.mtfe11_class = nil
	self.mtfe11_modelOK = nil   -- 外观校验状态随职业一起清掉
	self.MeleeDamageMul = nil    -- 恢复本体默认（读取处 or 1）
	ZCRestoreName(self)          -- 移除 Z-City 显示名前缀，还原进职业前的名字

	-- 名字颜色还原成进入九尾狐之前的值：
	--   本体只有 rebel / swat / combine 等部分职业会自己 SetPlayerColor，
	--   换到无上色的职业（或退出职业）时会残留深棕色
	if self.mtfe11_zc_base_color then
		self:SetPlayerColor(self.mtfe11_zc_base_color)
		self.mtfe11_zc_base_color = nil
	end

	-- 耳机走经典护甲，随 self.armors 一并清掉
	self.armors = {}
	if self.SyncArmor then self:SyncArmor() end

	-- 夜视仪走新装备系统（zc_equipment 数组），不会随 armors 清空 → 主动移除
	RemoveNVG(self)

	-- 还原体力/体质字段（血量本就没覆写，无需还原；延迟一帧等 organism 就绪）
	timer.Simple(0, function()
		if not IsValid(self) then return end
		local org = self.organism
		if not org then return end
		org.recoilmul = nil
		org.legstrength = nil
		-- ★ 必须恢复成 1，不能置 nil：sv_blood.lua:116 直接乘 org.bleedingmul，
		--   没有 or 1 兜底，nil 会让换职业后带伤流血时算术崩溃
		org.bleedingmul = 1
		-- 耐力回复还原本体默认 1（range 没覆写过，不用还原）
		if org.stamina then org.stamina["regen"] = 1 end
	end)
end

function CLASS.On(self, subClass)
	if CLIENT then return end

	-- 归属标记（伤害/移速钩子判定用；共享端用 PlayerClassName，本体同步）
	self.mtfe11_class = CLASS_NAME

	ApplyAppearance(self)
	-- 外观初始视为正确；若外观插件随后把模型换成别的皮肤，
	--   MTFE11_OrgTick（Org Think，0.33 秒检查一次）会关闭职业被动并在控制台提示。
	self.mtfe11_modelOK = true
	-- 放在外观应用之后：若本体外观流程会写显示名，这里基于最终结果加前缀
	ZCSetName(self)
	-- 名字颜色（深棕）：本体给名字上色只认 PlayerColor，不是 NWString
	--   记下进入前的颜色，换职业时还原（本体只有部分职业会自己上色）
	if self.mtfe11_zc_base_color == nil then
		self.mtfe11_zc_base_color = self:GetPlayerColor()
	end
	self:SetPlayerColor(ZC_NAME_COLOR:ToVector())

	-- 体质增益 + 护甲穿戴（organism 未就绪时由 ApplyBuffsWhenReady 自动重试）
	timer.Simple(0, function()
		if not IsValid(self) or self.mtfe11_class ~= CLASS_NAME then return end
		ApplyBuffsWhenReady(self)
		ApplyArmor(self)
	end)

	-- ★ 出生武器发放：本体的 CLASS.GiveEquipment【不会】被框架自动调用，
	--   各职业都是在自己的 On 里显式派发（本体 sh_refuge.lua:261 / sh_rebel.lua:246）。
	--   PlayerClassEvent 的实现是 CLASS[name](self, ...)（sh_tier_0.lua:9-13）。
	--   ★ 不能写 self:GiveEquipment(...)：self 是玩家，方法定义在 CLASS 表上，
	--     那样会报 "attempt to call method 'GiveEquipment' (a nil value)"。
	if not (type(subClass) == "table" and subClass.bNoEquipment) then
		self:PlayerClassEvent("GiveEquipment", self.subClass)
	end
end

--=====================================================================
-- 图示装备清单：投掷物 / 医疗物资 / 近战（与 P90、格洛克一起发放）
--   ★ 这些 SWEP 全部来自 Z-City 本体；本文件只按 class 名调用 ply:Give(...)，
--     不引用、不复制、不修改任何外部插件的文件与资源。
--   ★ GiveIfExists 用 weapons.GetStored 判注册：某插件没挂载时静默跳过，
--     不会因为未知 SWEP 报错，也不影响其它装备发放。
--   ★ 右侧注释是截图里的显示名，便于核对；改清单不影响任何核心数值。
--=====================================================================
MTFE11.EXTRA_LOADOUT = {
	-- 投掷物 / 爆炸物
	"weapon_hg_rgd_tpik",           -- RGD-5（本体；替换原 Eihandgranate，去掉 waz 依赖）
	"weapon_hg_f1_tpik",            -- F1（本体）
	"weapon_hg_flashbang_tpik",     -- Flashbang（本体）
	"weapon_traitor_ied",           -- Improvised Explosive C / IED（本体，纸盒装 C4）
	"weapon_hg_smokenade_tpik",     -- Saltpeter Smoke Bomb（本体；替换原 M18，彻底去掉 waz 依赖）
	"weapon_hg_type59_tpik",        -- Type-59 Grenade（本体）
	-- 医疗（全部 Z-City 本体内置，不再引用同人医疗mod）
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
	-- 近战
	"weapon_sogknife",              -- SOG SEAL 2000（本体）
	-- 工具
	"weapon_grapplinghook",         -- Grappling Hook（本体）
	"weapon_walkie_talkie",         -- Walkie-talkie（本体，替代耳机对讲）
	-- 枪械
	"weapon_taser",                 -- Taser X26 / 泰瑟 X26（本体）
}

local function GiveIfExists(ply, class)
	if weapons.GetStored(class) then
		ply:Give(class)
	end
end

--=====================================================================
-- 出生装备发放（由上面 CLASS.On 的 PlayerClassEvent 调用）
--   ★ 写法参照本体 rebel 职业：sh_rebel.lua:245-247 在 On 里派发
--     PlayerClassEvent("GiveEquipment", ...)，:298 的 CLASS.GiveEquipment
--     里用 self:Give(...) 发放。武器 / 夜视仪 / 耳机 / 图示物资都在这一个入口。
--   ★ 不再发放防毒面具：角色已内置防毒免疫，无需占用 face 槽
--=====================================================================
function CLASS.GiveEquipment(self, subClass)
	local ply = self

	-- 主武器
	ply:Give("weapon_p90")
	ply:Give("weapon_glock18c")
	ply:Give("weapon_hands_sh")

	-- 图示装备物资（缺哪个插件就跳过哪个，不报错）
	for _, class in ipairs(MTFE11.EXTRA_LOADOUT) do
		GiveIfExists(ply, class)
	end

	-- 泰瑟枪本体只给 1 发弹匣、没有备用弹（Primary.DefaultClip=1），
	--   照本体给泰瑟补备用弹匣的惯例补一点（旧版 sv_criresp.lua 已在新构建中移除，
	--   但 GiveAmmo 到 "Taser Cartridge" 的写法仍然有效）
	local taser = ply:GetWeapon("weapon_taser")
	if IsValid(taser) then
		ply:GiveAmmo(4, taser:GetPrimaryAmmoType(), true)
	end

	-- 夜视仪（EYES 新装备系统）+ 耳机（ears headphones1）
	--   EnsureGear 是上面本文件里的服务端函数，幂等；客户端为 nil，判空即可
	if EnsureGear then EnsureGear(ply) end
end

-- CLASS.Think 刻意不定义：本体 PlayerClassEvent(sh_tier_0.lua:9-13) 有判空；
-- 血量与耐力上限都由本体自己每帧管理，职业不需要每帧钩子。

--=====================================================================
-- 移速 ×1.35（双端注册，HG_MovementCalc_2，GOC 同款）
--   ★ 数值取自 CFG.SPEED_MUL，改 CFG 即可，这里不用动
--=====================================================================
local SPEED_MUL = CFG.SPEED_MUL
hook.Add("HG_MovementCalc_2", "MTFE11_Speed", function(mul, ply, cmd, mv)
	if not IsValid(ply) or ply.PlayerClassName ~= CLASS_NAME then return end
	if not ModelOK(ply) then return end -- 外观不是九尾狐 → 不给移速加成

	mul[1] = (mul[1] or 1) * SPEED_MUL
end)

if SERVER then
	-- 抗疼系数提成 local：每发子弹都要用，避免每次表查找（CFG 是静态的）
	local PAINMUL = CFG.PAINMUL

	-- 归属判定（用 On 里设置的 mtfe11_class 标记）
	--   ★ 外观不是九尾狐模型 → 视为"职业未生效"（皮肤换回去后自动恢复）
	local function GetMTFPly(ent)
		local ply = ent:IsPlayer() and ent or (hg.RagdollOwner and hg.RagdollOwner(ent))
		if not IsValid(ply) or not ply:IsPlayer() then return end
		if ply.mtfe11_class ~= CLASS_NAME then return end
		if not ModelOK(ply) then return end
		return ply
	end

	-- 是否穿着九尾狐护甲：单参，活人传玩家、尸体传自己（调用处按需传两次）
	--   ★ 外观不对时护甲也不再计算减伤（尸体同理，尸体模型＝死前模型）
	local function HasMTFArmor(ent)
		return IsValid(ent) and ent.armors ~= nil and ModelOK(ent)
			and (ent.armors["torso"] == "mtfe11_armor" or ent.armors["head"] == "mtfe11_helmet")
	end

	-- 命中点是否落在甲板局部盒内（只在这里吃钝伤吸收）。
	-- hitgroup 在本体这版不可靠，而且手臂 hitgroup 会把前臂/手也算进去；
	-- 直接按甲板骨骼位置 + 半尺寸判定，没甲的腿/手/前臂完全不吃减伤。
	local localAng = Angle(0, 0, 0)
	local HIT_TOL = 2

	-- ★ 性能：LookupBone 的结果只跟模型有关（骨骼名静态）→ 按模型缓存索引。
	--   原来每发子弹都要做 9 次引擎查找，现在每个模型只查一次。
	local boneIndexCache = {} -- [model] = { [boneName] = index | false }
	local function ArmorBoneIndex(body, model, boneName)
		local map = boneIndexCache[model]
		if not map then
			map = {}
			boneIndexCache[model] = map
		end
		local idx = map[boneName]
		if idx == nil then
			idx = body:LookupBone(boneName) or false
			map[boneName] = idx
		end
		return idx or nil
	end

	local function HitProtectedBone(ply, dmgInfo)
		local layers = E11NTF and E11NTF.ARMOR_LAYERS
		if not layers then return false end

		local body = hg.GetCurrentCharacter and hg.GetCurrentCharacter(ply) or ply
		if not IsValid(body) then return false end
		local armors = ply.armors
		if not armors then return false end

		local dmgPos = dmgInfo:GetDamagePosition()
		local model = body:GetModel()
		for boneName, defs in pairs(layers) do
			local boneIndex = ArmorBoneIndex(body, model, boneName)
			if boneIndex then
				local bonePos, boneAng = body:GetBonePosition(boneIndex)
				if bonePos then
					local localPos = WorldToLocal(dmgPos, localAng, bonePos, boneAng)
					for _, layer in ipairs(defs) do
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

	--=====================================================================
	-- 主缩放层：PreHomigradDamage（本体整条伤害链的最前置钩子 = 最高计算优先级）
	--   ★ 为什么放这里：本体 sv_input.lua:612 调本钩子，紧接着 :615 就把
	--     dmgInfo:GetDamage() 快照进 dmg_before，之后 DamageTypeAffliction 靠它算
	--     流血/疼痛/休克等真实伤害。如果把护甲削减放到器官层回调（Trace 之后），
	--     dmg_before 已经取好，削减会被漏掉 → 密集命中时表现就是"防弹机制没生效"。
	--   ★ 本钩子是同步直算：无 timer、无网络、无冷却、无按帧缓存，
	--     每一发子弹都独立即时结算，高频射击不会互相挤掉。
	--=====================================================================
	hook.Add("PreHomigradDamage", "MTFE11_MainResist", function(ply, dmgInfo, hitgroup, ent, harm)
		if not IsValid(dmgInfo) then return end

		-- ★ 先人后甲（Gordon / 联合军同结构）：非九尾狐且两边都没穿九尾狐甲 → 直接走人
		local mtfPly = GetMTFPly(ply)
		local armored = HasMTFArmor(ply) or HasMTFArmor(ent)
		if not mtfPly and not armored then return end

		-- ★ 疼痛快照：本钩子跑在本体把本次伤害的痛觉写进 org.painadd（sv_input:965）之前，
		--   先记下当前值 + 本帧时间；HomigradDamage 里只削「本次新增」的那一段。
		--   校验帧时间是为了防止：本次流程提前 return（没走到 HomigradDamage）时，
		--   旧快照被后面的「不经过 Pre 的伤害」误用（近战 / 摔伤）。
		local org = mtfPly and mtfPly.organism
		if org then
			org.mtfe11_painBefore = org.painadd or 0
			org.mtfe11_painFrame  = CurTime()
		end

		-- ★ 护甲钝伤吸收 28%，只作用于命中点落在甲板内的子弹（腿/手/前臂/板外不吃）
		--   例：穿透指数 15、伤害 100 的子弹（躯干防护 13 时会被击穿；
		--       头部 10.4 / 颈·躯干·上臂 13 同理按各自防护值判定）
		--   100 → 护甲扣 28 → 72（身体端不再额外乘任何系数）
		if dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT)
			and HitProtectedBone(mtfPly or ply, dmgInfo) then
			dmgInfo:ScaleDamage(CFG.ARMOR_BLUNT_KEEP)
		end
	end)

	--=====================================================================
	-- 疼痛（走本体自己的 organ 字段，不新造字段）
	--   疼痛：org.painadd 是本体在 sv_input:812 累加的「待入账痛觉」缓冲，
	--         sv_pain 每 tick 从它往 org.avgpain 里搬 → 只削这个缓冲的「本次新增量」。
	--   ★ 为什么不能直接乘 org.pain：org.pain 由 sv_pain 每 tick 用 avgpain 重算，
	--     乘完下一 tick 就被覆盖（旧写法等于没生效）。
	--   ★ 恐惧：不做任何修改，九尾狐完全走本体原版（sv_pulse 每 tick 重算）。
	--   ★ 覆盖三条路径：
	--     ① 主链（子弹/爆炸/割伤…）→ Pre 同帧快照，精确到"这一发"
	--     ② 近战等直接调 HomigradDamage 的 → 每 tick 基线（MTFE11_OrgTick）
	--     ③ 摔伤/物理撞击 → 包装 hg.velocityDamage（本体在它内部才加痛）
	--=====================================================================
	hook.Add("HomigradDamage", "MTFE11_Toughness", function(ply, dmgInfo, hitgroup, ent, harm)
		if not IsValid(dmgInfo) then return end
		local mtfPly = GetMTFPly(ply)
		if not mtfPly then return end

		local org = mtfPly.organism
		if not org then return end

		local painadd = org.painadd or 0

		-- ① 主链（子弹 / 爆炸 / 割伤…）：用 Pre 钩子的同帧快照，精确到"这一发"
		local before = org.mtfe11_painBefore
		if before and org.mtfe11_painFrame and (CurTime() - org.mtfe11_painFrame) < 0.05 then
			if painadd > before then
				painadd = before + (painadd - before) * PAINMUL
				org.painadd = painadd
			end
			org.mtfe11_painBefore = nil
			org.mtfe11_painFrame = nil
		else
			-- ② 近战这类不经过 Pre 的伤害：用本 tick 基线（MTFE11_OrgTick 每 tick 刷新）
			local base = org.mtfe11_painBase
			if base and painadd > base then
				painadd = base + (painadd - base) * PAINMUL
				org.painadd = painadd
			end
		end

		-- 基线同步到削减后的值：同一 tick 内多次伤害不会二次打折
		org.mtfe11_painBase = painadd
	end)

	--=====================================================================
	-- Org Think 统一钩子（搭本体 10Hz 便车，整包只注册这一个）
	--   ① 疼痛基线：每 tick 记一次 org.painadd（给不走 Pre 的伤害当参照）
	--   ② 外观看门狗：每人每 0.33 秒才检查一次模型（换皮肤是低频操作）
	--   合并后每个 organism 每 tick 只付一次钩子调用，且非九尾狐在首行就返回。
	--=====================================================================
	hook.Add("Org Think", "MTFE11_OrgTick", function(owner, org)
		if not org or not IsValid(owner) or not IsMTF(owner) then return end

		-- ② 外观（低频）
		local now = CurTime()
		if now >= (owner.mtfe11_nextModelCheck or 0) then
			owner.mtfe11_nextModelCheck = now + 0.33
			local ok = ModelOK(owner)
			if ok ~= owner.mtfe11_modelOK then
				owner.mtfe11_modelOK = ok
				if ok then
					ApplyBuffs(owner) -- 外观换回来了：体质补回
					local msg = "[E11NTF] " .. owner:Nick() .. " restored the E11 model - class features re-enabled."
					print(msg)
					owner:PrintMessage(HUD_PRINTCONSOLE, msg)
				else
					-- 外表不是九尾狐：撤掉体质被动（各伤害/移速钩子仍会按 ModelOK 即时跳过）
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

		-- ① 疼痛基线（外观不对时不维护；缓冲会在恢复后重新同步）
		if owner.mtfe11_modelOK ~= false then
			org.mtfe11_painBase = org.painadd or 0
		end
	end)

	--=====================================================================
	-- 摔伤 / 物理撞击：本体 hg.velocityDamage 内部才给 painadd 加值，而它自己的
	--   HomigradDamage 调用发生在加值之前 → 只能在函数返回后按 delta 补削。
	--   只对九尾狐生效，其他玩家完全走原版。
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
				org.mtfe11_painBase = org.painadd or 0 -- 基线跟着走，避免下一条路径误判
			end
			return res
		end
	end
	WrapVelocityDamage()
	hook.Add("InitPostEntity", "MTFE11_WrapVelocity", WrapVelocityDamage)

	--=====================================================================
	-- 重生补挂：本体 "Player Spawn"（homigrad-inventory 钩子，先注册）会同步
	--     清空 ply.armors。本钩子后注册，在同一次事件里"清空之后"同步补穿，
	--     彻底消除延迟补挂与清甲的竞态（否则 armors 最终为空 → 护甲不挡伤）。
	--     护甲 / 夜视仪 / 耳机 / 体质 / 名字前缀 全在这一个入口补。
	--=====================================================================
	hook.Add("Player Spawn", "MTFE11_Rebuff", function(ply)
		if not IsValid(ply) then return end
		if not IsMTF(ply) then return end

		-- 体质：organism 可能还没建好 → ApplyBuffsWhenReady 自带重试
		--   （重生时本体 Org Clear 已把 recoilmul / legstrength / bleedingmul 重置成 1，
		--     漏一次就等于这一条命体质全废）
		ApplyBuffsWhenReady(ply)
		-- 护甲必须同步补穿（延后会与本体 Player Spawn 清空 armors 产生竞态）
		ApplyArmor(ply)
		-- face 槽兜底：本体清甲后别的插件仍可能写入旧面罩 → 当场 + 半秒后各清一次
		EnforceFaceArmor(ply)
		timer.Simple(0.5, function()
			if IsValid(ply) then EnforceFaceArmor(ply) end
		end)
		ZCSetName(ply) -- 重生兜底：确保九尾狐状态下 Z-City 显示名前缀始终在

		-- 装备补发（夜视仪 + 耳机）；reported 置空 → 每次重生重新打印一次发装结果
		ply.mtfe11_gear_reported = nil
		EnsureGear(ply)
	end)

	--=====================================================================
	-- 体质重挂（参考 NU7 sh_mtfhd.lua:442 的 Org Clear 写法）
	--   本体每次重建 organism 都会把 recoilmul / legstrength / bleedingmul 硬写回 1；
	--   本钩子注册晚于本体 "Main"，在"清空之后"紧接着重挂 → 不再靠 timer 猜时序。
	--=====================================================================
	hook.Add("Org Clear", "MTFE11_BuffsOnClear", function(org)
		local owner = org and org.owner
		if not IsMTF(owner) then return end
		ApplyBuffs(owner)
	end)

	--=====================================================================
	-- （外观 / 疼痛基线已合并到上面的 MTFE11_OrgTick，这里不再单独挂 Org Think）
	--=====================================================================

	--=====================================================================
	-- 控制台指令：切换职业（便于测试）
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
-- 脚步音（HG_PlayerFootstep 为纯服务端钩子）
--     ★ 蹲下是 ply:Crouching()，本体没有 ply:IsCrouching()
--=====================================================================
if SERVER then
	-- ★ 性能优化：脚步音路径是静态映射，每种原始音只算一次并缓存。
	--   原来【每一步】都做 string.Replace + SoundDuration（后者要查音效信息，
	--   是脚步这种高频钩子里最贵的一处）。结果完全一致，只是不再重复计算。
	local footstepSoundCache = {}

	hook.Add("HG_PlayerFootstep", "MTFE11_Footsteps", function(ply, pos, foot, sound, volume, rf)
		if not (ply:Alive() and ply.PlayerClassName == CLASS_NAME) then return end
		if not ModelOK(ply) then return end -- 外观不是九尾狐 → 用回本体脚步音
		local ent = hg.GetCurrentCharacter(ply)
		if (ply:IsWalking() or ply:Crouching()) or ent ~= ply then return end

		local snd = footstepSoundCache[sound]
		if snd == nil then
			snd = "zcitysnd/" .. string.Replace(sound, "player/footsteps", "player/footsteps_military/")
			if SoundDuration(snd) <= 0 then
				snd = sound -- 缺失脚步音兜底
			end
			footstepSoundCache[sound] = snd
		end

		EmitSound(snd, pos, ply:EntIndex(), CHAN_AUTO, volume, 75, 0, changePitch(math.random(95, 105)))
		return true
	end)
end

--=====================================================================
-- 兼容层（客户端）：本体 weapon_grapplinghook.lua:402/:424 用
--   `if self.DatWorldModel then` 判不住 NULL 实体（Lua 里 truthy），
--   失效后每帧 DrawModel 报错刷屏。只包一层 DrawWorldModel，
--   调用前把失效引用清成 nil，让本体自己的 else 分支重建；无常驻 Think。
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
						print("[E11NTF] Grappling Hook 渲染异常已拦截: " .. tostring(err))
					end
				end
			end
		end
		PatchGrapple()
	end
end

return CLASS

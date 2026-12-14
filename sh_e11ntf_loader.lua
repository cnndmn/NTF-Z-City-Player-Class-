--[[=====================================================================
	九尾狐（MTF-E11）· 挂载入口（Z-City 扩展，非独立插件）

	前置：zcity本体 3657285193 / zcity content 3657294321
	模型：外部引用 Workshop 2900942625（本包不含模型材质，缺失只提示不阻断）
	许可：AGPL-3.0（见仓库根目录 LICENSE）；转载 / 修改请保留本声明。
	★ 客户端 autorun 早于 AddCSLuaFile 文件到达 → 必须等文件到齐再原子 include，
	  否则客户端模块从未执行，会每帧报 armorData nil 且夜视仪/语音/HUD 全失效。
=====================================================================]]

E11NTF = E11NTF or {}

-- 外部模型包：让连进来的客户端自动下载（模型/材质不在本包内，避免版权问题）
if SERVER then resource.AddWorkshop("2900942625") end

local REQUIRED_ADDONS = {
	["zcity本体"]     = "3657285193",
	["zcity content"] = "3657294321",
}

local LOAD_FILES = {
	"e11ntf/sh_mtfe11.lua",        -- 职业主文件：organism 字段覆写 + 伤害/移速/脚步/护甲穿戴 + 夜视仪·耳机
	"e11ntf/sh_mtfe11_armor.lua",  -- 护甲系统：头部+躯干全防护（穿透/碎裂/钝伤逻辑）
	"e11ntf/sh_mtfe11_voice.lua",   -- 语音轮盘：行动轮盘随机播放 NTF 语音
}

-- 检测某个 Workshop 编号是否已挂载（只看 .gma；文件夹安装靠 GetMissingRequirements 的能力检测）
local function IsWorkshopMounted(wsid)
	wsid = tostring(wsid)

	if engine and engine.GetAddons then
		for _, a in ipairs(engine.GetAddons()) do
			if tostring(a.wsid) == wsid then
				if a.mounted == false then return false end
				return true
			end
		end
	end

	return false
end

local function GetMissingRequirements()
	-- ★ 能力优先：player.RegClass + hg 就位 = Z-City 本体已加载。
	--   不再只认工坊编号——engine.GetAddons 看不到"文件夹安装"的插件，
	--   只按编号判会把正常的服务器判成"缺前置"，整个包都不加载。
	if player and player.RegClass and hg then return {} end

	local missing = {}
	for name, wsid in pairs(REQUIRED_ADDONS) do
		if not IsWorkshopMounted(wsid) then
			missing[#missing + 1] = name .. " (wsid:" .. wsid .. ")"
		end
	end
	return missing
end

-- 全部模块文件是否都已就位（客户端要等 AddCSLuaFile 的文件到达）
local function AllFilesPresent()
	for _, path in ipairs(LOAD_FILES) do
		if not file.Exists("lua/" .. path, "GAME") then
			return false, path
		end
	end
	return true
end

local loaded = false
local fileLoaded = {} -- 按文件记成功：失败了只重试失败的那个，不整包重跑

local function DoLoad()
	if loaded then return true end

	local ok, missingFile = AllFilesPresent()
	if not ok then
		return false, missingFile   -- 文件还没到齐 → 交给重试
	end

	-- ★ 每个模块独立 pcall；成功的打勾，失败的下次只重试它。
	--   原来的写法是"先把 loaded 置 true 再 include"：任何一次 include 抛错
	--   （哪怕只是加载时序问题）都会让整包永远不再重试 → 客户端功能全灭。
	local failed
	for _, path in ipairs(LOAD_FILES) do
		if not fileLoaded[path] then
			if SERVER then AddCSLuaFile(path) end
			local good, err = pcall(include, path)
			if good then
				fileLoaded[path] = true
			else
				failed = path
				ErrorNoHalt("[E11NTF] 模块加载失败: " .. path .. " → " .. tostring(err) .. "\n")
			end
		end
	end

	if failed then return false, failed end

	loaded = true
	print("[E11NTF] 已加载: " .. table.concat(LOAD_FILES, ", "))
	return true
end

local function LoadE11NTF()
	if loaded then return end

	local missing = GetMissingRequirements()
	if #missing > 0 then
		print("[E11NTF] 未加载：缺少前置 Z-City 插件 → " .. table.concat(missing, ", "))
		print("[E11NTF] 请在 Steam 创意工坊订阅并挂载上述插件后重启，本扩展为 Z-City 扩展而非独立插件。")
		return
	end

	local ok, failedFile = DoLoad()
	if not ok then
		print("[E11NTF] 模块未就绪: " .. tostring(failedFile))
	end
end

-- 服务端：文件是本地的，前置就绪后直接加载
if SERVER then
	if player and player.RegClass then
		LoadE11NTF()
	else
		hook.Add("HomigradRun", "E11NTF_Load", function()
			hook.Remove("HomigradRun", "E11NTF_Load")
			LoadE11NTF()
		end)

		hook.Add("InitPostEntity", "E11NTF_Fallback", function()
			hook.Remove("InitPostEntity", "E11NTF_Fallback")
			if player and player.RegClass then LoadE11NTF() end
		end)
	end
else
	-- 客户端：AddCSLuaFile 发来的文件要等【连上服务器】才到达，
	--   而 autorun 早已执行完 → 这里轮询重试，等文件到齐后一次性 include。
	--   （最多 60 秒；期间不影响本体运行，也不会重复注册）
	local tries = 0
	timer.Create("E11NTF_ClientLoad", 1, 60, function()
		tries = tries + 1
		local ok, failedFile = DoLoad()
		if ok or tries >= 60 then
			timer.Remove("E11NTF_ClientLoad")
			if not ok then
				print("[E11NTF] 模块未加载（60 秒重试结束）: " .. tostring(failedFile))
			end
		end
	end)
end

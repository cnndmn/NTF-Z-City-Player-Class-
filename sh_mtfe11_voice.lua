--[[=====================================================================
	九尾狐（MTF-E11）· 语音：劫持本体 "Do Phrase" 轮盘项
	  左键随机播一段 NTF 台词，右键展开具名列表；点新的会先停掉旧的。
	  客户端只替换本机九尾狐那一项，服务端另有 HG_CanDoPhrase 兜底，
	  两条路径都判 PlayerClassName → 其他玩家语音不受影响。
	  MP3 采样率必须 44100/22050/11025，否则引擎拒绝且无 Lua 报错。
=====================================================================]]

E11NTF = E11NTF or {}
-- 类名单一来源：主文件 MTFE11.CLASS_NAME（缺省才回退字符串，避免两处硬编码漂移）
E11NTF.CLASS_NAME = (MTFE11 and MTFE11.CLASS_NAME) or "MTFE11"

-- 网络串：只在【服务端】注册 —— GMod 会把服务端的网络串表自动同步给客户端，
--   客户端 net.Start 用名字即可发送，无需（也不能）在客户端调用 util.AddNetworkString。
--   ★ util.AddNetworkString 在客户端是 nil，直接调用会让整个 include 中断，
--     导致本模块在客户端完全加载失败（语音轮盘、装备栏等全部失效）。
--   这里写成"函数存在才调用"，服务端注册、客户端安全跳过。
if util and util.AddNetworkString then
	util.AddNetworkString("mtfe11_voice")
end

E11NTF.NAMED_VOICES = {
	{ name = "hit-1",          snd = "ntf_vo/hit1.mp3" },
	{ name = "hit-2",          snd = "ntf_vo/hit2.mp3" },
	{ name = "anger-1",        snd = "ntf_vo/pissedoff.mp3" },
	{ name = "reloading",      snd = "ntf_vo/reloading2.mp3" },
	{ name = "searching",      snd = "ntf_vo/searching3.mp3" },
	{ name = "stop-1",         snd = "ntf_vo/stop3.mp3" },
	{ name = "stop-2",         snd = "ntf_vo/stop5.mp3" },
	{ name = "what-1",         snd = "ntf_vo/swear1.wav" },
	{ name = "what-2",         snd = "ntf_vo/swear2.wav" },
	{ name = "aim died-1",     snd = "ntf_vo/targetterminated9.mp3" },
	{ name = "oh you run away", snd = "ntf_vo/targetlost3.mp3" },
	{ name = "spotted-1",      snd = "ntf_vo/spotted1.mp3" },
	{ name = "exit cell refuse-1", snd = "ntf_vo/exitcellrefuse1.mp3" },
}

-- ★ 添加/替换语音文件前先确认采样率：GMod 只接受 44100 / 22050 / 11025 Hz 的 MP3，
--   48000 Hz 会被引擎直接拒绝（控制台 "Invalid sample rate (48000)"）且没有任何
--   Lua 报错，表现为"点了没声音"。包内曾有一个语音文件踩过这个坑（已换 44100Hz 版）。

E11NTF.VALID_SOUNDS = {}
for _, v in ipairs(E11NTF.NAMED_VOICES) do
	E11NTF.VALID_SOUNDS[v.snd] = true
end

local CLASS_NAME = E11NTF.CLASS_NAME

-- 聊天 / 开麦 / 闭麦事件音；闭麦复用聊天音
local CHAT_SOUND  = "ntf_vo/chat_send.mp3"
local VOICE_START = "ntf_vo/voice_start.mp3"

-- 痛呼替换音：不加入 NAMED_VOICES 轮盘表，只替换本体痛呼路径
local PAIN_SOUND = "ntf_vo/pain.mp3"

-- 外观校验：沿用主文件的 E11NTF.ModelOK（主文件先加载；缺失时视为通过，避免旧版本报错）
local function ModelOK(ply)
	return not E11NTF.ModelOK or E11NTF.ModelOK(ply)
end

local function IsPainPhrase(phrase)
	if not isstring(phrase) then return false end
	return string.find(phrase, "vo/npc/male01/pain", 1, true) ~= nil
		or string.find(phrase, "vo/npc/female01/pain", 1, true) ~= nil
		or string.find(phrase, "vo/npc/female01/ow", 1, true) ~= nil
		or string.find(phrase, "vo/npc/male01/moan", 1, true) ~= nil
		or string.find(phrase, "vo/npc/female01/moan", 1, true) ~= nil
		or string.find(phrase, "cit_pain", 1, true) ~= nil
end

local function PlayEventSound(ply, snd)
	if not IsValid(ply) or ply.PlayerClassName ~= CLASS_NAME or not ply:Alive() then return end
	if not ModelOK(ply) then return end -- 外观不是九尾狐 → 不播事件音
	if ply.organism and ply.organism.otrub then return end
	ply:EmitSound(snd, 75, 100, 1, CHAN_AUTO)
end

if SERVER then
	-- ★ 语音替换（点哪条替哪条）：
	--   ply.mtfe11_currentVoice 只记【本模块】当前正在播的那条，不复用本体 lastPhr
	--   （本体 sv_phrases.lua 用 lastPhr/phrCld 管自动短语和死亡停音，别搅在一起）。
	--   点新语音 → StopSound(上一条) → EmitSound(新的一条) → 更新记录，
	--   所以任何时刻最多一条九尾播报在响；不检查 phrCld，随时点都能立刻打断。
	local function PlayVoice(ply, snd)
		if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return end
		if ply.PlayerClassName ~= CLASS_NAME then return end
		if not ModelOK(ply) then return end -- 外观不是九尾狐 → 不发 NTF 语音
		-- 白名单校验：只允许具名 NTF 音，防注入任意音效
		if not E11NTF.VALID_SOUNDS[snd] then return end
		-- ★ 不做文件存在性校验：sound.Exists 是【客户端专用】，服务端为 nil，
		--   直接调用会让本 net 回调崩溃、语音全部失效。白名单已限定路径；
		--   MP3 采样率须为 44100/22050/11025（见上面的说明）。

		local prev = ply.mtfe11_currentVoice
		if prev and prev ~= "" then
			ply:StopSound(prev) -- 上一条已经播完时这也是无害的空操作
		end

		ply:EmitSound(snd, 85, 100, 1, CHAN_AUTO)
		ply.mtfe11_currentVoice = snd

		-- lastPhr 让本体 StopPhrOnDeath / StopPhrOnOtrub 能顺带停掉我们的播报；
		-- phrCld 只用于短暂压制本体的自动短语（避免和播报叠在一起），
		-- 【不再】用来拦截本模块的点击。
		ply.lastPhr = snd
		ply.phrCld = CurTime() + 0.8
	end

	net.Receive("mtfe11_voice", function(len, ply)
		PlayVoice(ply, net.ReadString())
	end)

	-- 文字聊天发出时播放；只判九尾狐，其他职业不受影响
	hook.Add("HG_PlayerSay", "MTFE11_ChatSound", function(ply)
		PlayEventSound(ply, CHAT_SOUND)
	end)

	-- 痛呼替换：只接管本体 pain / moan / ow 路径，轮盘句库不变
	hook.Add("HG_ReplacePhrase", "MTFE11_PainVoice", function(ply, phrase, muffed, pitch)
		if not IsValid(ply) or ply.PlayerClassName ~= CLASS_NAME then return end
		if not ModelOK(ply) then return end -- 外观不是九尾狐 → 痛呼走本体原版
		if not IsPainPhrase(phrase) then return end
		return ply, PAIN_SOUND, muffed, pitch
	end)

	-- 烧伤惨叫也走同一条痛呼音
	hook.Add("HG_ReplaceBurnPhrase", "MTFE11_BurnPainVoice", function(ply)
		if not IsValid(ply) or ply.PlayerClassName ~= CLASS_NAME then return end
		if not ModelOK(ply) then return end
		return ply, PAIN_SOUND
	end)

	-- 极度疼痛自动痛呼：参考本体 furry/sv_furry.lua:130-142 的 Org Think 原生写法
	-- pain >= 60 是本体 "Yell in pain" 阈值；随机触发 + 10~25 秒冷却，避免连喊。
	hook.Add("Org Think", "MTFE11_AutoPainVoice", function(owner, org)
		if not IsValid(owner) or owner.PlayerClassName ~= CLASS_NAME then return end
		if not ModelOK(owner) then return end -- 外观不是九尾狐 → 不自动痛呼
		if not org or not owner:Alive() or org.otrub or (org.pain or 0) < 60 then return end
		if (owner.mtfe11_autoPainCD or 0) > CurTime() then return end
		if math.random(1, 50) ~= 1 then return end

		local muffed = owner.armors and owner.armors["face"] == "mask2"
		owner:EmitSound(PAIN_SOUND, muffed and 65 or 75, owner.VoicePitch or 100, 1, CHAN_AUTO, 0, muffed and 16 or 0)
		owner.mtfe11_autoPainCD = CurTime() + math.Rand(10, 25)
		owner.lastPhr = PAIN_SOUND
	end)

	-- 兜底：若客户端轮盘项替换没生效（hook 顺序），本体仍会发 hg_phrase /
	--   hg_phrase_context；两个入口都跑 HG_CanDoPhrase(sv_phrases.lua:292/452)。
	--   九尾狐 → 播 NTF 音并 return true 拒绝本体；其他玩家直接放行（零影响）。
	--   ★ 极度疼痛时（pain > 60）【不劫持】：轮盘走本体 "Yell in pain" /
	--     "Moan in pain"（sv_phrases.lua:313-319），再由 HG_ReplacePhrase 把原版
	--     pain / moan 音换成九尾狐专属 PAIN_SOUND；变调与 mask2 闷音保留。
	hook.Add("HG_CanDoPhrase", "MTFE11_PhraseHijack", function(ply)
		if not IsValid(ply) or ply.PlayerClassName ~= CLASS_NAME then return end
		if not ModelOK(ply) then return end -- 外观不是九尾狐 → 交给本体原版短语
		if not ply:Alive() or (ply.organism and ply.organism.otrub) then return true end
		if ply.organism and (ply.organism.pain or 0) > 60 then return end -- 痛呼走本体原版
		local v = E11NTF.NAMED_VOICES[math.random(#E11NTF.NAMED_VOICES)]
		PlayVoice(ply, v.snd)
		return true
	end)
end

if CLIENT then
	local function SendVoice(snd)
		net.Start("mtfe11_voice")
		net.WriteString(snd)
		net.SendToServer()
	end

	-- 开麦 / 闭麦事件音；闭麦复用聊天音
	hook.Add("PlayerStartVoice", "MTFE11_VoiceStartSound", function(ply)
		PlayEventSound(ply, VOICE_START)
	end)

	hook.Add("PlayerEndVoice", "MTFE11_VoiceEndSound", function(ply)
		PlayEventSound(ply, CHAT_SOUND)
	end)

	-- 只【替换】本体 "Do Phrase" 项（sh_phrases.lua:314-336），不再额外加一项。
	-- hook 名以 zz 开头，尽量排在本体 "4" 之后；若顺序不巧没匹配到，
	-- 服务端 HG_CanDoPhrase 兜底仍会把语音换成 NTF（只是右键列表仍是本体的）。
	hook.Add("radialOptions", "zz_MTFE11_VoiceWheel", function()
		local ply = LocalPlayer()
		if not IsValid(ply) or not ply:Alive() then return end
		if ply.PlayerClassName ~= CLASS_NAME then return end
		if not ModelOK(ply) then return end -- 外观不是九尾狐 → 轮盘保留本体 "Do Phrase"

		local org = ply.organism or {}
		if org.otrub or org.canmove == false then return end
		-- ★ 极度疼痛时轮盘由本体接管（标签变成 "Yell in pain" / "Moan in pain"），
		--   这里不替换，原版痛呼照常走（服务端也同步放行，见 MTFE11_PhraseHijack）
		if (org.pain or 0) > 60 then return end

		local opts = hg.radialOptions
		if not opts then return end

		for _, o in ipairs(opts) do
			if isstring(o[2]) and string.find(o[2], "Do Phrase", 1, true) then
				o[2] = "MTF Voice Lines\nRight Click - Voice List"
				o[1] = function(mouseClick)
					if mouseClick == 1 then
						local v = E11NTF.NAMED_VOICES[math.random(#E11NTF.NAMED_VOICES)]
						SendVoice(v.snd)
					else
						local sub = {}
						for _, v in ipairs(E11NTF.NAMED_VOICES) do
							sub[#sub + 1] = {
								[1] = function() SendVoice(v.snd) end,
								[2] = v.name
							}
						end
						hg.CreateRadialMenu(sub)
					end
				end
				break
			end
		end
	end)
end

return E11NTF

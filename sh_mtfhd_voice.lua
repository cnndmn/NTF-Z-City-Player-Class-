-- SPDX-License-Identifier: AGPL-3.0-only
-- This file is part of MTF Nu-7 Hammer Down; see the LICENSE file in the repository root.

--[[=====================================================================
	MTF HD · Voice: hijacks the base-game "Do Phrase" radial entry
	----------------------------------------------------------------------
	Left click plays a random line, right click opens the named list; clicking a new one stops the old one first.
	Both paths check that PlayerClassName is a class registered by this pack (MTFNU7Soldier / MTFNU7MachineGunner etc.):
	  1) The client only replaces the radial entry on the local player
	  2) The server's HG_CanDoPhrase blocks ZC's original automatic phrases / monologues (the custom wheel goes through mtfhd_voice)
	→ Other players' voice lines are completely unaffected.

	★ Audio formats (hard GMod limits):
	  Only WAV / MP3 (44100 / 22050 / 11025 Hz) / OGG.
	  An MP3 with the wrong sample rate is rejected outright by the engine with no Lua error, and just shows up as no sound when clicked.
	====================================================================]]

MTFHD = MTFHD or {}

local COMM_START = "nu7vo/start_output.wav" -- mic on start
local COMM_END   = "nu7vo/end_output.wav"   -- mic off / end of typing
local PAIN_SND   = "nu7vo/pain.wav"         -- pain voice (not in the radial voice table)

-- Register the network string: util.AddNetworkString is server-only,
-- calling it on the client aborts the whole include (E11 fell into this trap). Only call it when the function exists.
-- ★ Register only once on the server (same reason as gear: NetworkStringToID returns 0 when unregistered, and 0 is truthy)
if util and util.AddNetworkString and not MTFHD._netVoice then
	MTFHD._netVoice = true
	util.AddNetworkString("mtfhd_voice")
end

if not MTFHD.SOLDIERS then return MTFHD end

-- Pain voice: not in MTFHD.VOICES / VALID_VOICES (it never appears in the wheel), used only for replacement
local PAIN_PATTERNS = {
	"vo/npc/male01/pain", "vo/npc/female01/pain",
	"vo/npc/male01/moan", "vo/npc/female01/moan",
	"vo/npc/male01/mygut", "vo/npc/female01/mygut",
	"vo/npc/male01/myarm", "vo/npc/female01/myarm",
	"vo/npc/male01/myleg", "vo/npc/female01/myleg",
	"vo/npc/female01/ow",
	"zcitysnd/male/pain_", "zcitysnd/female/pain_",
}

local function IsZCPainSound(snd)
	snd = string.lower(snd or "")
	for _, pat in ipairs(PAIN_PATTERNS) do
		if string.find(snd, pat, 1, true) then return true end
	end
	return false
end

local function PainOwner(ent)
	if not IsValid(ent) then return nil end
	if ent:IsPlayer() then return ent end
	local owner = hg and hg.RagdollOwner and hg.RagdollOwner(ent)
	if IsValid(owner) and owner:IsPlayer() then return owner end
	return nil
end

-- Passive pain cries: ZC's native pain sounds are swapped for the Hammer Down pain sound before they play (both realms, following the base-game EntityEmitSound pattern)
hook.Add("EntityEmitSound", "MTFHD_PainReplace", function(data)
	local ply = PainOwner(data.Entity)
	if not ply or not MTFHD.IsActive(ply) then return end
	if not IsZCPainSound(data.SoundName) then return end

	local muffed = ply.armors and ply.armors["face"] == "mask2"
	data.SoundName  = PAIN_SND
	data.SoundLevel = muffed and 65 or 75
	data.Pitch      = ply.VoicePitch or 100
	data.DSP        = muffed and 14 or 0
	return true
end)

-- Named voice table: radial display name = the original file name; snd = path relative to sound/ (without the sound/ prefix)
MTFHD.VOICES = {
	{ name = "FIGHT1",    snd = "nu7vo/fight1.wav" },
	{ name = "FIND1",     snd = "nu7vo/find1.wav" },
	{ name = "FIND2",     snd = "nu7vo/find2.wav" },
	{ name = "GO1",       snd = "nu7vo/go1.wav" },
	{ name = "GO2",       snd = "nu7vo/go2.wav" },
	{ name = "JOKE1",     snd = "nu7vo/joke1.wav" },
	{ name = "SEE YOU 1", snd = "nu7vo/seeyou1.wav" },
	{ name = "SEEYOU 3",  snd = "nu7vo/seeyou3.wav" },
	{ name = "SEEYOU 4",  snd = "nu7vo/seeyou4.wav" },
	{ name = "SEEYOU5",   snd = "nu7vo/seeyou5.wav" },
}

-- Whitelist: the server only accepts paths from this table, preventing clients from injecting arbitrary sounds
MTFHD.VALID_VOICES = {}
for _, v in ipairs(MTFHD.VOICES) do
	MTFHD.VALID_VOICES[v.snd] = true
end

if SERVER then
	-- Register the audio as downloadable resources (a server running the addon from a local folder uses this to send it to clients;
	-- with a Workshop install it ships with the addon automatically, so this is a second safety net)
	for _, v in ipairs(MTFHD.VOICES) do
		resource.AddFile("sound/" .. v.snd)
	end
	for _, snd in ipairs({ COMM_START, COMM_END, PAIN_SND }) do
		resource.AddFile("sound/" .. snd)
	end

	-- A new line stops the old one: only track what this module itself played, leave the base lastPhr cooldown alone
	local function PlayVoice(ply, snd)
		if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return end
		if not MTFHD.IsActive(ply) then return end
		if not MTFHD.VALID_VOICES[snd] then return end

		local prev = ply.mtfhd_currentVoice
		if prev and prev ~= "" then
			ply:StopSound(prev) -- harmless no-op when the previous line has already finished
		end

		ply:EmitSound(snd, 85, 100, 1, CHAN_AUTO)
		ply.mtfhd_currentVoice = snd

		-- lastPhr lets the base game stop it on death/down; phrCld only briefly suppresses the base automatic phrases
		ply.lastPhr = snd
		ply.phrCld = CurTime() + 0.8
	end

	net.Receive("mtfhd_voice", function(len, ply)
		PlayVoice(ply, net.ReadString())
	end)

	-- Sent by typing: Combine-style comm end sound (does not trigger for commands starting with / or !)
	hook.Add("HG_PlayerSay", "MTFHD_ChatComms", function(ply, txtTbl, text)
		if not IsValid(ply) or not MTFHD.IsActive(ply) then return end
		if not ply:Alive() or (ply.organism and ply.organism.otrub) then return end
		if isstring(text) and (string.sub(text, 1, 1) == "/" or string.sub(text, 1, 1) == "!") then return end

		ply:EmitSound(COMM_END, 75, 100, 1, CHAN_AUTO)
	end)

	-- Single entry point for pain sounds: the manual wheel and the automatic pain cries both go through here, avoiding duplicate stacking
	local function PlayPain(ply)
		if not IsValid(ply) or not MTFHD.IsActive(ply) then return end
		if not ply:Alive() or (ply.organism and ply.organism.otrub) then return end

		local ent = hg.GetCurrentCharacter and hg.GetCurrentCharacter(ply) or ply
		local muffed = ply.armors and ply.armors["face"] == "mask2"
		ent:EmitSound(PAIN_SND, muffed and 65 or 75, ply.VoicePitch or 100, 1, CHAN_AUTO, 0, muffed and 14 or 0)
		ply.lastPhr = PAIN_SND
		ply.phrCld = CurTime() + (SoundDuration(PAIN_SND) or 8)
		ply.mtfhd_painAutoCD = CurTime() + math.random(12, 20)
	end

	-- Automatic pain cries at extreme pain: follows the base-class Org Think pattern, for Hammer Down classes only.
	-- pain > 60 matches the threshold of the radial "Yell / Moan in pain"; the cooldown stops it firing every tick.
	hook.Add("Org Think", "MTFHD_AutoPain", function(owner, org)
		if not IsValid(owner) or not MTFHD.IsActive(owner) then return end
		if not org or not owner:Alive() or org.otrub then return end
		if (org.pain or 0) <= 60 then return end
		if (owner.mtfhd_painAutoCD or 0) > CurTime() then return end
		if (owner.phrCld or 0) > CurTime() then return end

		PlayPain(owner)
	end)

	-- Disable ZC's original automatic phrases / monologues: this class keeps only the custom voice wheel (mtfhd_voice).
	--   Yell / Moan in pain is replaced by the Hammer Down pain sound; all other ZC phrases are rejected.
	hook.Remove("HG_CanDoPhrase", "MTFHD_PhraseHijack")
	hook.Add("HG_CanDoPhrase", "MTFHD_BlockPhrase", function(ply)
		if not IsValid(ply) or not MTFHD.IsActive(ply) then return end
		if not ply:Alive() or (ply.organism and ply.organism.otrub) then return true end

		if ply.organism and (ply.organism.pain or 0) > 60 then
			PlayPain(ply)
			return true
		end

		return true -- reject all other ZC original random phrases / automatic monologues
	end)
end

if CLIENT then
	-- Mic on / off: Combine-style comm sounds (client events, following the sh_combine.lua pattern)
	local function IsMTFHDVoice(ply)
		return IsValid(ply) and ply:Alive() and MTFHD.IsActive(ply)
	end

	hook.Add("PlayerStartVoice", "MTFHD_CommStart", function(ply)
		if IsMTFHDVoice(ply) then
			ply:EmitSound(COMM_START, 75, 100, 1, CHAN_AUTO)
		end
	end)
	hook.Add("PlayerEndVoice", "MTFHD_CommEnd", function(ply)
		if IsMTFHDVoice(ply) then
			ply:EmitSound(COMM_END, 75, 100, 1, CHAN_AUTO)
		end
	end)

	local function SendVoice(snd)
		-- Safety: if the server has not registered this network string yet (e.g. a hot reload midway), net.Start errors out
		local ok = pcall(net.Start, "mtfhd_voice")
		if not ok then
			if not MTFHD._warnedVoiceNet then
				MTFHD._warnedVoiceNet = true
				print("[MTFHD] mtfhd_voice 尚未注册，重连服务器后语音即可使用")
			end
			return
		end
		net.WriteString(snd)
		net.SendToServer()
	end

	-- Only replace the base-game "Do Phrase" entry, never add another one (avoids two voice menus)
	-- The zz_ prefix on the hook name tries to sort after the base "4"; if nothing matches, the server side is the fallback
	hook.Add("radialOptions", "zz_MTFHD_VoiceWheel", function()
		local ply = LocalPlayer()
		if not IsValid(ply) or not ply:Alive() then return end
		if not MTFHD.IsActive(ply) then return end

		local org = ply.organism or {}
		if org.otrub or org.canmove == false then return end

		-- ★ At extreme pain keep the base-game radial entry (it shows "Yell in pain" / "Moan in pain"
		--   and plays the original pain yell based on pain), do not replace it here
		if (org.pain or 0) > 60 then return end

		local opts = hg and hg.radialOptions
		if not opts then return end

		for _, o in ipairs(opts) do
			if isstring(o[2]) and string.find(o[2], "Do Phrase", 1, true) then
				o[2] = "MTF Voice\nRMB - List"
				o[1] = function(mouseClick)
					if mouseClick == 1 then
						local v = MTFHD.VOICES[math.random(#MTFHD.VOICES)]
						SendVoice(v.snd)
					else
						local sub = {}
						for _, v in ipairs(MTFHD.VOICES) do
							sub[#sub + 1] = {
								[1] = function() SendVoice(v.snd) end,
								[2] = v.name,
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

return MTFHD

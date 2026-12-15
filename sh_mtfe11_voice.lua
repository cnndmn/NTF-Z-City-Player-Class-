--[[=====================================================================
	MTF E11 "Nine-Tailed Fox" - voice: hijacks the base "Do Phrase" radial entry
	  Left click plays a random NTF line; right click opens the named list.
	  Starting a new line stops the previous one first.
	  The client only replaces the local E11 player's entry; the server also has
	  an "HG_CanDoPhrase" fallback. Both paths check PlayerClassName, so other
	  players' voice is never affected.
	  MP3 sample rate MUST be 44100/22050/11025 Hz, otherwise the engine rejects
	  the file silently (no Lua error at all).
=====================================================================]]

E11NTF = E11NTF or {}
-- Single source of truth for the class name: main file's MTFE11.CLASS_NAME
-- (string fallback only if that is missing, avoiding two hardcoded copies).
E11NTF.CLASS_NAME = (MTFE11 and MTFE11.CLASS_NAME) or "MTFE11"

-- Network string: register on the SERVER only. GMod syncs the server's network
-- string table to clients automatically, so clients can just net.Start with the
-- name; they must NOT call util.AddNetworkString.
--   NOTE: util.AddNetworkString is nil on the client - calling it would abort
--   this whole include, so the module would never load client-side (voice wheel,
--   equipment UI, everything dies). Hence "call only if the function exists".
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

-- NOTE: check the sample rate before adding/replacing a voice file. GMod only
-- accepts 44100 / 22050 / 11025 Hz MP3s; 48000 Hz is rejected by the engine
-- (console: "Invalid sample rate (48000)") with no Lua error - it just plays
-- nothing. One bundled file used to hit this (now re-encoded at 44100 Hz).

E11NTF.VALID_SOUNDS = {}
for _, v in ipairs(E11NTF.NAMED_VOICES) do
	E11NTF.VALID_SOUNDS[v.snd] = true
end

local CLASS_NAME = E11NTF.CLASS_NAME

-- Chat / voice-start / voice-end event sounds; voice-end reuses the chat sound.
local CHAT_SOUND  = "ntf_vo/chat_send.mp3"
local VOICE_START = "ntf_vo/voice_start.mp3"

-- Pain sound replacement: not part of the NAMED_VOICES wheel list, it only
-- replaces the base pain phrases.
local PAIN_SOUND = "ntf_vo/pain.mp3"

-- Appearance check: reuses E11NTF.ModelOK from the main file (loaded first;
-- if missing, treat as OK so an older version cannot error here).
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
	if not ModelOK(ply) then return end -- not the E11 model -> no event sound
	if ply.organism and ply.organism.otrub then return end
	ply:EmitSound(snd, 75, 100, 1, CHAN_AUTO)
end

if SERVER then
	-- Voice replacement (clicking a line replaces the previous one):
	--   ply.mtfe11_currentVoice only tracks what THIS module is playing; we do
	--   not reuse the base lastPhr (sv_phrases.lua uses lastPhr/phrCld for auto
	--   phrases and death stop - keep those separate).
	--   New line -> StopSound(previous) -> EmitSound(new) -> update record, so at
	--   most one E11 line plays at a time; phrCld is not checked, so a click can
	--   always interrupt immediately.
	local function PlayVoice(ply, snd)
		if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return end
		if ply.PlayerClassName ~= CLASS_NAME then return end
		if not ModelOK(ply) then return end -- not the E11 model -> no NTF voice
		-- Whitelist: only named NTF sounds, preventing arbitrary sound injection.
		if not E11NTF.VALID_SOUNDS[snd] then return end
		-- NOTE: no file-existence check. sound.Exists is CLIENT-ONLY and nil on
		-- the server; calling it would crash this net callback and kill all voice.
		-- The whitelist already limits paths; MP3 sample rate must be 44100/22050/11025.

		local prev = ply.mtfe11_currentVoice
		if prev and prev ~= "" then
			ply:StopSound(prev) -- harmless no-op if the previous line already finished
		end

		ply:EmitSound(snd, 85, 100, 1, CHAN_AUTO)
		ply.mtfe11_currentVoice = snd

		-- lastPhr lets the base StopPhrOnDeath / StopPhrOnOtrub also stop our
		-- broadcast; phrCld only mutes the base auto phrases briefly (so they do
		-- not overlap ours) and is NOT used to block our own clicks.
		ply.lastPhr = snd
		ply.phrCld = CurTime() + 0.8
	end

	net.Receive("mtfe11_voice", function(len, ply)
		PlayVoice(ply, net.ReadString())
	end)

	-- Played when the player sends a chat message; E11 only, other classes unaffected.
	hook.Add("HG_PlayerSay", "MTFE11_ChatSound", function(ply)
		PlayEventSound(ply, CHAT_SOUND)
	end)

	-- Pain phrase replacement: only takes over the base pain / moan / ow paths,
	-- the wheel phrase list stays untouched.
	hook.Add("HG_ReplacePhrase", "MTFE11_PainVoice", function(ply, phrase, muffed, pitch)
		if not IsValid(ply) or ply.PlayerClassName ~= CLASS_NAME then return end
		if not ModelOK(ply) then return end -- not the E11 model -> vanilla pain sound
		if not IsPainPhrase(phrase) then return end
		return ply, PAIN_SOUND, muffed, pitch
	end)

	-- Burn screams use the same pain sound.
	hook.Add("HG_ReplaceBurnPhrase", "MTFE11_BurnPainVoice", function(ply)
		if not IsValid(ply) or ply.PlayerClassName ~= CLASS_NAME then return end
		if not ModelOK(ply) then return end
		return ply, PAIN_SOUND
	end)

	-- Auto pain scream at extreme pain: mirrors the base furry/sv_furry.lua:130-142
	-- Org Think pattern. pain >= 60 is the base "Yell in pain" threshold; random
	-- trigger with a 10-25s cooldown to avoid spamming.
	hook.Add("Org Think", "MTFE11_AutoPainVoice", function(owner, org)
		if not IsValid(owner) or owner.PlayerClassName ~= CLASS_NAME then return end
		if not ModelOK(owner) then return end -- not the E11 model -> no auto scream
		if not org or not owner:Alive() or org.otrub or (org.pain or 0) < 60 then return end
		if (owner.mtfe11_autoPainCD or 0) > CurTime() then return end
		if math.random(1, 50) ~= 1 then return end

		local muffed = owner.armors and owner.armors["face"] == "mask2"
		owner:EmitSound(PAIN_SOUND, muffed and 65 or 75, owner.VoicePitch or 100, 1, CHAN_AUTO, 0, muffed and 16 or 0)
		owner.mtfe11_autoPainCD = CurTime() + math.Rand(10, 25)
		owner.lastPhr = PAIN_SOUND
	end)

	-- Fallback: if the client-side radial replacement did not apply (hook order),
	-- the base still fires hg_phrase / hg_phrase_context; both entries run
	-- HG_CanDoPhrase (sv_phrases.lua:292/452).
	--   E11 -> play the NTF line and return true to reject the vanilla phrase;
	--   everyone else passes through (zero impact).
	--   NOTE: at extreme pain (pain > 60) we do NOT hijack: the wheel uses the
	--   base "Yell in pain" / "Moan in pain" (sv_phrases.lua:313-319), and
	--   HG_ReplacePhrase swaps the vanilla pain / moan sound for PAIN_SOUND;
	--   pitch variation and mask2 muffling are preserved.
	hook.Add("HG_CanDoPhrase", "MTFE11_PhraseHijack", function(ply)
		if not IsValid(ply) or ply.PlayerClassName ~= CLASS_NAME then return end
		if not ModelOK(ply) then return end -- not the E11 model -> vanilla phrases
		if not ply:Alive() or (ply.organism and ply.organism.otrub) then return true end
		if ply.organism and (ply.organism.pain or 0) > 60 then return end -- pain goes through the base path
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

	-- Voice start / end event sounds; end reuses the chat sound.
	hook.Add("PlayerStartVoice", "MTFE11_VoiceStartSound", function(ply)
		PlayEventSound(ply, VOICE_START)
	end)

	hook.Add("PlayerEndVoice", "MTFE11_VoiceEndSound", function(ply)
		PlayEventSound(ply, CHAT_SOUND)
	end)

	-- Only REPLACE the base "Do Phrase" entry (sh_phrases.lua:314-336); we do not
	-- add an extra item. The hook name starts with "zz" to sort after the base's
	-- "4"; if the order ever prevents matching, the server HG_CanDoPhrase
	-- fallback still swaps the sound (only the right-click list stays vanilla).
	hook.Add("radialOptions", "zz_MTFE11_VoiceWheel", function()
		local ply = LocalPlayer()
		if not IsValid(ply) or not ply:Alive() then return end
		if ply.PlayerClassName ~= CLASS_NAME then return end
		if not ModelOK(ply) then return end -- not the E11 model -> keep vanilla "Do Phrase"

		local org = ply.organism or {}
		if org.otrub or org.canmove == false then return end
		-- NOTE: at extreme pain the base takes over the wheel (label becomes
		-- "Yell in pain" / "Moan in pain"); we leave it alone and the vanilla
		-- pain path runs (the server side does the same, see MTFE11_PhraseHijack).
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

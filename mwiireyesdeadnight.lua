-- Model is EXTERNALLY referenced only: this pack bundles no model/materials, the
-- hosting addon must provide them.
--   The class actually uses MODEL_PATH in sh_mtfe11.lua; these two lines only
--   register the model for player_manager / viewmodel hands.
--   NOTE: the model pack (Workshop 2900942625) autorun already registers the same
--   two entries; this is the fallback in case that autorun is trimmed.
--   AddValidModel / AddValidHands are idempotent table writes, so re-registering
--   costs nothing. We intentionally do NOT guard on "model exists": a wrong
--   guess there would break the viewmodel hands after switching models.
player_manager.AddValidModel( "ntfrepm_operator", "models/scp_cb_hd/humans/mtf/mtf_e11_pm.mdl" )
player_manager.AddValidHands( "ntfrepm_operator", "models/scp_cb_hd/humans/mtf/c_arms_mtfre.mdl", 0, "00000000" )

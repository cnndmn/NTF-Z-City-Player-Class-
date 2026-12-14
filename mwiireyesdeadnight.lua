-- 模型仅【外部引用】：本包不内置模型/材质，需由外部已挂载的 addon 提供
--   职业实际用的路径在 sh_mtfe11.lua 的 MODEL_PATH；这里登记给 player_manager 与手臂。
--   ★ 模型包（Workshop 2900942625）的 autorun 已注册同样两行：这里是"包内 autorun 被裁剪"
--     时的兜底。AddValidModel / AddValidHands 都是幂等写表，重复注册零成本；
--     不做"模型存在才注册"的判断 —— 一旦误判会让换人后的手部模型/V 模手臂失效。
player_manager.AddValidModel( "ntfrepm_operator", "models/scp_cb_hd/humans/mtf/mtf_e11_pm.mdl" )
player_manager.AddValidHands( "ntfrepm_operator", "models/scp_cb_hd/humans/mtf/c_arms_mtfre.mdl", 0, "00000000" )

local planterConfig = {
    maxSteepnessDegrees = 15,
    portablePlanters = {
        ashfall_planter_clay_01 = true,
        ashfall_planter_clay_hand = true,
    },
    seedlingBlacklist = {
        ["ingred_bc_hypha_facia"] = true,
        ["ingred_bc_bungler's_bane"] = true,
        ["ingred_bc_coda_flower"] = true,
        ["t_ingflor_honeylily_02"] = true,
        ["t_ingflor_thorntailflower_01"] = true,
        ["t_ingflor_monkshoodrootpulp_01"] = true,
    },
    plantBlacklist = {
        flora_bm_holly_05 = true,
        flora_bm_holly_06 = true,
        ab_f_tramavine_01 = true,
        ab_f_tramavine_02 = true,
        ab_f_tramavine_03 = true,
        ab_f_comberryhbundle = true,
        ab_f_goldkanhbundle = true,
        ["ab_f_hackle-lohbundle"] = true,
        ab_f_marshmbundle1_o = true,
        ab_f_marshmbundle2_o = true,
        ab_o_ashlscathecraw = true,
    },
    floraPatterns = {
        "flora_",
        "shrub_,",
        "ab_f_",
    },
    plantConfigs = {},
}

return planterConfig
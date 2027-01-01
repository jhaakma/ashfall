local DropConfig = {
    waterContainer = {
        "liquid",
        "tea"
    },
    node = {
        ASHFALL_FLOUR_PILE = { "makeDough", useDropCursor = true },
        ASHFALL_OVEN = { "firewood", "douse", "lightFire" },
        ASHFALL_KILN = {
            "firewood",
            "douse",
            "lightFire",
            "groundUtensil",
            "supports",
            "heatWater",
        },
        ASHFALL_PLANTER  = {
            "waterPlant",
            "plantSeedling",
        },
        DROP_WOODSTACK = {
            "woodStack"
        },
        FILTER_WATER = {
            "filterWater"
        },
        DROP_GROUND_UTENSIL = {
            "groundUtensil",
            "supports",
        },
        ASHFALL_FIREBASE = {
            "firewood",
            "douse",
            "lightFire",
            "groundUtensil",
            "supports",
            "heatWater",
            "salt",
        },
        DROP_HANG_UTENSIL = {
            "hangUtensil"
        },
        HANG_UTENSIL = {
            "liquid",
            "tea",
            "ladle",
            "ingredient",
        },
        COOKING_POT = {
            "liquid",
            "ladle",
            "ingredient",
        },
        KETTLE = {
            "liquid",
            "tea",
        },
        ATTACH_GRILL = {
            "heatWater",
            "grillFood",
        },
        ASHFALL_GRILLER = {
            "heatWater",
            "grillFood",
        },
        TEA_WARMER = {
            "warmWater",
        },
    }
}

return DropConfig

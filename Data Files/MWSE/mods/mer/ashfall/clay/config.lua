---@class Ashfall.Clay.Config
local clayConfig = {}

local common = require("mer.ashfall.common.common")
local logger = common.createLogger("clayConfig")
local Kiln = require("mer.ashfall.clay.Kiln")
local Brick = require("mer.ashfall.clay.Brick")
local RawClay = require("mer.ashfall.clay.RawClay")
local bushcraftingConfig = require("mer.ashfall.bushcrafting.config")
local OilLampRecords = require("mer.ashfall.clay.OilLampRecords")
local planterConfig = require("mer.ashfall.items.planter.config")

clayConfig.baking = {
    quern = "ashfall_quern_01",
    quernSound = "Stone Door Open 1",
    quernSpinDuration = 2,
    outletPositionTolerance = 0.05,
    outletScaleTolerance = 0.001,
    grain = "ingred_wickwheat_01",
    grainPerFlour = 5,
    flour = "ashfall_flour_01",
    waterPerLoaf = 25,
    mixSeconds = 0.65,
    mixAnimationMesh = "ashfall\\clay\\dough_a.nif",
    bread = "ingred_bread_01",
    dough = "ashfall_dough_01",
    hoursPerLoaf = 1,
    oven = {
        id = "ashfall_oven_01",
        finiteFuel = true,
        maxFuel = 8,
        bakingSurfaceZ = 40,
        bakingSurfaceTolerance = 0.1,
        bakingProbeDistance = 100,
    },
}

local kilnBrickCount = 40
local function kilnRecipe(id, name, material)
    return {
        id = id,
        name = name,
        craftableId = "ashfall_kiln_01",
        description = "A kiln for firing pottery. Builds made from clay or raw bricks harden during firing.",
        materials = { { material = material, count = kilnBrickCount } },
        category = "Structures",
        soundPath = "ashfall/brick_lo.wav",
        deconstructionSoundPath = "ashfall/brick_lo.wav",
        timeTaken = 1,
        noMenu = true,
        skillRequirements = { { skill = "Bushcrafting", requirement = 20 } },
        placeCallback = function(_, e)
            local materials = e.reference.data.materialsUsed
            if materials and materials[RawClay.rawClayId] == kilnBrickCount then
                -- Recovery uses construction bricks. CF retains the actual clay payment for refunds.
                e.reference.data.materialsUsed = { [Brick.rawId] = kilnBrickCount }
            end
            Kiln:new(e.reference):updateVisuals()
        end,
        craftCallback = function(_, e)
            e.reference.data.fuelLevel = 0
            event.trigger("Ashfall:registerReference", { reference = e.reference })
            logger:info("Crafted Brick Kiln: %s", e.reference.id)
        end,
    }
end

local directKiln = kilnRecipe(Brick.directKilnRecipeId, "Brick Kiln (Raw Clay)", RawClay.rawClayId)
directKiln.toolRequirements = { { tool = Brick.mouldToolId, allowNearby = true } }

---@type CraftingFramework.Recipe.data[]
clayConfig.brickRecipes = {
    {
        id = "brick:press_raw_brick",
        name = "Raw Brick",
        craftableId = Brick.rawId,
        category = "Materials",
        materials = { { material = RawClay.rawClayId, count = 1 } },
        soundPath = "ashfall/brick_lo.wav",
    },
    {
        id = "brick:reclaim_raw_clay",
        name = "Raw Clay from Brick",
        craftableId = RawClay.rawClayId,
        category = "Materials",
        materials = { { material = Brick.rawId, count = 1 } },
    },
    directKiln,
    kilnRecipe("brick:kiln_from_fired_bricks", "Brick Kiln (Fired Bricks)", Brick.firedId),
    kilnRecipe("brick:ashfall_kiln_01", "Brick Kiln", Brick.rawId),
}

-- Preserve existing wall instances and their recovery while the wall is deferred.
clayConfig.legacyBrickWallRecipe = {
    name = "Brick Wall",
    id = "brick:ashfall_wall_01",
    craftableId = "ashfall_wall_01",
    description = "A section of wall made from fired bricks.",
    materials = { { material = Brick.firedId, count = 16 } },
    deconstructionSoundPath = "ashfall/brick_lo.wav",
    category = "Structures",
    timeTaken = 0.5,
    skillRequirements = { { skill = "Bushcrafting", requirement = 10 } },
}

-- Camera-relative degrees. Negative X shows the top, Y rolls and Z turns.
-- Omitted angles inherit from tuning.iconOrientation, e.g. { fired = { z = 90 } }.
---@type Ashfall.PotteryRecipe.data[]
clayConfig.potteryRecipes = {
    --cup
    {
        name = "Cup",
        crackDensity = "coarse",
        shape = "ashfall:cup",
        id = "ashfall_raw_cup_01",
        brokenId = "ashfall_cup_break_01",
        firedItemId = "ashfall_clay_cup_01",
        clayAmount = 1,
        animationMesh = "Ashfall\\pot\\cup1_anim.nif",
        craftingMethod = "wheel",
        difficulty = 25,
        canDecorate = true
    },
    {
        name = "Bowl",
        shape = "ashfall:bowl",
        id = "ashfall_raw_bowl_wheel",
        brokenId = "ashfall_bowl_break_wheel",
        firedItemId = "ashfall_clay_bowl_wheel",
        clayAmount = 1,
        animationMesh = "ashfall\\clay\\bowl_wheel_a.nif",
        craftingMethod = "wheel",
        difficulty = 25,
        canDecorate = true,
    },
    --goblet
    {
        name = "Goblet",
        crackDensity = "coarse",
        shape = "ashfall:goblet",
        id = "ashfall_raw_gob_01",
        brokenId = "ashfall_gob_break_01",
        firedItemId = "ashfall_clay_gob_01",
        clayAmount = 1,
        animationMesh = "Ashfall\\pot\\gob_anim.nif",
        craftingMethod = "wheel",
        difficulty = 30,
        canDecorate = true
    },
    {
        name = "Plate",
        shape = "ashfall:plate",
        iconOrientation = { x = -90, y = 0, z = 0 },
        id = "ashfall_raw_plate_01",
        artworkLayout = "dish",
        firedItemId = "ashfall_clay_plate_01",
        brokenId = "ashfall_plate_break_01",
        clayAmount = 1,
        animationMesh = "Ashfall\\clay\\plate_anim_01.nif",
        craftingMethod = "wheel",
        difficulty = 30,
        canDecorate = true,
    },
    {
        name = "Flask",
        shape = "ashfall:flask",
        id = "ashfall_raw_flask_01",
        firedItemId = "ashfall_clay_flask_01",
        brokenId = "ashfall_flask_break_01",
        clayAmount = 1,
        animationMesh = "Ashfall\\pot\\flask_anim.nif",
        craftingMethod = "wheel",
        difficulty = 30,
        canDecorate = true,
    },
    {
        name = "Plant Pot",
        crackDensity = "fine",
        shape = "ashfall:plant-pot",
        id = "ashfall_planter_raw_01",
        artworkLayout = "vessel",
        firedItemId = "ashfall_planter_clay_01",
        brokenId = "ashfall_planter_break_01",
        maxSteepness = math.rad(planterConfig.maxSteepnessDegrees),
        clayAmount = 1,
        animationMesh = "ashfall\\clay\\plantpot_wheel_a.nif",
        craftingMethod = "wheel",
        difficulty = 25,
        canDecorate = true,
        description = "Fire this pot, then plant a seed and water it to grow crops.",
    },

    --Large
    {
        name = "Water Jug",
        crackDensity = "fine",
        largeCracks = true,
        id = "ashfall_raw_jug_01",
        artworkLayout = "jug",
        iconOrientation = { x = -12, z = 0 },
        firedItemId = "ashfall_clay_jug_01",
        brokenId = "ashfall_jug_break_01",
        clayAmount = 2,
        animationMesh = "Ashfall\\pot\\jug_anim.nif",
        craftingMethod = "wheel",
        difficulty = 35,
        canDecorate = true,
    },
    {
        name = "Cooking Pot",
        shape = "ashfall:cooking-pot",
        largeCracks = true,
        id = "ashfall_pot1_raw",
        firedItemId = "ashfall_pot1",
        brokenId = "ashfall_pot1_break",
        clayAmount = 2,
        animationMesh = "Ashfall\\pot\\pot1_anim.nif",
        craftingMethod = "wheel",
        difficulty = 35,
        canDecorate = true,
    },
    {
        name = "Teapot",
        largeCracks = true,
        iconOrientation = { x = -20, z = 4 },
        id = "ashfall_teapot_raw_01",
        firedItemId = "ashfall_teapot_clay_01",
        brokenId = "ashfall_teapot_break_01",
        rawBrokenId = "ashfall_teapot_rawbreak_01",
        clayAmount = 2,
        animationMesh = "ashfall\\clay\\teapot2_a.nif",
        craftingMethod = "wheel",
        difficulty = 45,
        canDecorate = true,
        description = "Set this teapot on a hot grill to brew tea. Holds 100 units.",
    },
    {
        name = "Amphora",
        crackDensity = "dense",
        largeCracks = true,
        iconOrientation = { z = 0 },
        id = "ashfall_amphora_raw_01",
        artworkLayout = "vessel",
        firedItemId = "ashfall_amphora_clay_01",
        brokenId = "ashfall_amphora_break_01",
        clayAmount = 3,
        animationMesh = "ashfall\\clay\\amphora_a.nif",
        craftingMethod = "wheel",
        difficulty = 50,
        canDecorate = true,
        description = "A large workshop vessel that holds 300 units of water after firing.",
    },


    --Hand shaped
    {
        name = "Bowl",
        shape = "ashfall:bowl",
        id = "ashfall_raw_bowl_01",
        firedItemId = "ashfall_clay_bowl_01",
        brokenId = "ashfall_bowl_break_01",
        clayAmount = 1,
        animationMesh = "ashfall\\clay\\bowl_hand_a.nif",
        craftingMethod = "hand",
        difficulty = 10,
        canDecorate = true,
    },
    {
        name = "Cup",
        crackDensity = "coarse",
        shape = "ashfall:cup",
        id = "ashfall_raw_cup_hand",
        firedItemId = "ashfall_clay_cup_hand",
        brokenId = "ashfall_cup_break_hand",
        clayAmount = 1,
        animationMesh = "ashfall\\clay\\cup_hand_a.nif",
        craftingMethod = "hand",
        difficulty = 10,
        canDecorate = true,
    },
    {
        name = "Plant Pot",
        crackDensity = "fine",
        shape = "ashfall:plant-pot",
        id = "ashfall_planter_raw_hand",
        firedItemId = "ashfall_planter_clay_hand",
        brokenId = "ashfall_planter_break_hand",
        maxSteepness = math.rad(planterConfig.maxSteepnessDegrees),
        clayAmount = 1,
        animationMesh = "ashfall\\clay\\plantpot_h_a.nif",
        craftingMethod = "hand",
        difficulty = 15,
        canDecorate = true,
        description = "Fire this pot, then plant a seed and water it to grow crops.",
    },
    {
        name = "Flask",
        shape = "ashfall:flask",
        id = "ashfall_raw_flask_hand",
        firedItemId = "ashfall_clay_flask_hand",
        brokenId = "ashfall_flask_break_hand",
        clayAmount = 1,
        animationMesh = "ashfall\\clay\\flask_hand_a.nif",
        craftingMethod = "hand",
        difficulty = 20,
        canDecorate = true,
    },
    {
        name = "Goblet",
        crackDensity = "coarse",
        shape = "ashfall:goblet",
        id = "ashfall_raw_gob_hand",
        firedItemId = "ashfall_clay_gob_hand",
        brokenId = "ashfall_gob_break_hand",
        clayAmount = 1,
        animationMesh = "ashfall\\clay\\gob_hand_a.nif",
        craftingMethod = "hand",
        difficulty = 20,
        canDecorate = true,
    },
    {
        name = "Oil Lamp",
        crackDensity = "coarse",
        id = "ashfall_oillamp_raw_01",
        firedItemId = OilLampRecords.id,
        brokenId = "ashfall_oillamp_break_01",
        clayAmount = 1,
        animationMesh = "ashfall\\clay\\oillamp_a.nif",
        craftingMethod = "hand",
        difficulty = 25,
        canDecorate = true,
        description = "Fire this clay lamp, then fuel it with lamp oil or resin for up to eight hours of light.",
    },
    {
        name = "Brick Mould",
        iconOrientation = { x = -52, y = 0, z = -46 },
        previewPitchOffset = -15,
        id = "ashfall_brick_mold_raw",
        firedItemId = "ashfall_brick_mold_fired",
        brokenId = "ashfall_brmold_break",
        clayAmount = 1,
        animationMesh = "ashfall\\clay\\brmold_a.nif",
        craftingMethod = "hand",
        breakResistance = 0.50,
        canDecorate = false,
        description = "Making bricks using a brick mould takes less time than shaping it by hand.",
    },
    {
        name = "Plate",
        shape = "ashfall:plate",
        iconOrientation = { x = -90, y = 0, z = 0 },
        id = "ashfall_raw_plate_hand",
        firedItemId = "ashfall_clay_plate_hand",
        brokenId = "ashfall_plate_break_hand",
        clayAmount = 1,
        animationMesh = "ashfall\\clay\\plate_hand_a.nif",
        craftingMethod = "hand",
        difficulty = 15,
        canDecorate = true,
    },
    {
        name = "Cooking Pot",
        shape = "ashfall:cooking-pot",
        largeCracks = true,
        id = "ashfall_pot_hand_raw",
        firedItemId = "ashfall_pot_hand",
        brokenId = "ashfall_pot_hand_break",
        clayAmount = 2,
        animationMesh = "ashfall\\clay\\pot_hand_a.nif",
        craftingMethod = "hand",
        difficulty = 20,
        canDecorate = true,
    },

    --Firing only, no recipe

    {
        name = "Brick",
        id = "ashfall_brick_raw_01",
        firedItemId = "ashfall_brick_fired_01",
        clayAmount = 1,
        craftingMethod = "none",
        breakResistance = 1.0,
        isBasic = true,
        canDecorate = false,
        description = "A simple brick made from clay. Can be fired in a kiln to create a sturdy building material."
    }
}

---@type Ashfall.Campfire.CampfireData[]
clayConfig.kilnDatas = {
    {
        id = "ashfall_kiln_01",
        heatMultiplier = 1.75,
        damageChanceMultiplier = 0.75,
        fuelBurnMultiplier = 0.65,
        maxFuel = 18,
        bellowsHours = 14,
        finiteFuel = true,
        potteryChamber = { halfWidth = 22, halfDepth = 23, bottom = 41, top = 89 },
    }
}



clayConfig.spinningWheels = {
    "ashfall_spin_wheel_01"
}

clayConfig.clayWorkingActivatorIds = {
    "ashfall_raw_clay_01",
    "ashfall_clay_tempered",
    "ashfall_clay_broken_01",
    "ashfall_brick_raw_01",
}

---@type Ashfall.Clay.PotteryDecals.data[]
clayConfig.potteryDecals = {
    {
        id = "temper",
        texturePath = "textures\\Ashfall\\clay\\temper.dds",
        uvIndex = 0,
    },
    {
        id = "cracks",
        texturePath = "textures\\Ashfall\\clay\\cracks.dds",
        uvIndex = 1,
    },
    { id = "crack-branch", texturePath = "textures\\Ashfall\\clay\\crack-branch.dds", uvIndex = 1 },
    { id = "crack-rim", texturePath = "textures\\Ashfall\\clay\\crack-rim.dds", uvIndex = 1 },
    { id = "crack-crossgrain", texturePath = "textures\\Ashfall\\clay\\crack-crossgrain.dds", uvIndex = 1 },
    { id = "crack-fork", texturePath = "textures\\Ashfall\\clay\\crack-fork.dds", uvIndex = 1 },
    { id = "crack-wide-branch", texturePath = "textures\\Ashfall\\clay\\crack-wide-branch.dds", uvIndex = 1 },
    { id = "crack-wide-split", texturePath = "textures\\Ashfall\\clay\\crack-wide-split.dds", uvIndex = 1 },
    { id = "crack-wide-rimfall", texturePath = "textures\\Ashfall\\clay\\crack-wide-rimfall.dds", uvIndex = 1 },
    { id = "crack-wide-shear", texturePath = "textures\\Ashfall\\clay\\crack-wide-shear.dds", uvIndex = 1 },
}

for _, density in ipairs{ "coarse", "fine", "dense" } do
    for index = 1, 2 do
        local id = ("crack-%s-%d"):format(density, index)
        table.insert(clayConfig.potteryDecals, {
            id = id,
            texturePath = "textures\\Ashfall\\clay\\" .. id .. ".dds",
            uvIndex = 1,
        })
    end
end

---@type Ashfall.Clay.DecorationData[]
clayConfig.decorations = {

    {
        id = "slip_1",
        name = "Charcoal Slip 1",
        description = "A clay slip made from charcoal with a primitive pattern.",
        textures = {
            raw = "textures\\Ashfall\\clay\\chaslip_r.dds",
            fired = "textures\\Ashfall\\clay\\chaslip_f.dds",
        },
        skillRequirement = 10,
        firingStage = "firing",
        ingredients = {
            ashfall_ingred_coal_01 = 1,
        }
    },
    {
        id = "charcoalslip2",
        name = "Charcoal Slip 2",
        description = "Pale chevrons and short strokes rubbed onto a dark charcoal slip.",
        textures = {
            raw = "textures\\Ashfall\\clay\\charcoal-slip-2_r.dds",
            fired = "textures\\Ashfall\\clay\\charcoal-slip-2_f.dds",
        },
        skillRequirement = 10,
        firingStage = "firing",
        ingredients = {
            ashfall_ingred_coal_01 = 1,
        },
    },
    {
        id = "slip_2",
        name = "Clay Slip 1",
        usesFootAccentLayout = true,
        description = "A white clay slip with black painted geometric pattern.",
        textures = {
            raw = "textures\\Ashfall\\clay\\pttn_1_r.dds",
            fired = "textures\\Ashfall\\clay\\pttn_1_f.dds",
        },
        skillRequirement = 15,
        firingStage = "firing",
        ingredients = {
            ashfall_ingred_coal_01 = 1,
            ashfall_raw_clay_01 = 1,
        }
    },
    {
        id = "slip_3",
        name = "Clay Slip 2",
        usesFootAccentLayout = true,
        description = "A white clay slip with black painted geometric pattern.",
        textures = {
            raw = "textures\\Ashfall\\clay\\pttn_2_r.dds",
            fired = "textures\\Ashfall\\clay\\pttn_2_f.dds",
        },
        skillRequirement = 15,
        firingStage = "firing",
        ingredients = {
            ashfall_ingred_coal_01 = 1,
            ashfall_raw_clay_01 = 1,
        }
    },

    {
        id = "bonemealslip",
        name = "Bonemeal Slip 1",
        usesFootAccentLayout = true,
        description = "Bonemeal leaves a pale maze of angled lines on exposed clay.",
        textures = {
            raw = "textures\\Ashfall\\clay\\bonemeal-slip_r.dds",
            fired = "textures\\Ashfall\\clay\\bonemeal-slip_f.dds",
        },
        skillRequirement = 15,
        firingStage = "firing",
        ingredients = {
            ingred_bonemeal_01 = 1,
        }
    },
    {
        id = "bonemealslip2",
        name = "Bonemeal Slip 2",
        usesFootAccentLayout = true,
        description = "Bonemeal paints a band of hooked waves in ivory over bare clay.",
        textures = {
            raw = "textures\\Ashfall\\clay\\bonemeal-slip-2_r.dds",
            fired = "textures\\Ashfall\\clay\\bonemeal-slip-2_f.dds",
        },
        skillRequirement = 15,
        firingStage = "firing",
        ingredients = {
            ingred_bonemeal_01 = 1,
        },
    },
    {
        id = "scaleimprint",
        name = "Scale Imprint",
        usesFootAccentLayout = true,
        description = "Overlapping scallops pressed into the clay with scales.",
        textures = {
            raw = "textures\\Ashfall\\clay\\scale-imprint_r.dds",
            fired = "textures\\Ashfall\\clay\\scale-imprint_f.dds",
        },
        skillRequirement = 15,
        firingStage = "firing",
        ingredients = {
            ingred_scales_01 = 1,
        }
    },
    {
        id = "heatherimprint",
        name = "Heather Imprint",
        usesFootAccentLayout = true,
        description = "Small heather bells pressed into the clay.",
        textures = {
            raw = "textures\\Ashfall\\clay\\heather-imprint_r.dds",
            fired = "textures\\Ashfall\\clay\\heather-imprint_f.dds",
        },
        skillRequirement = 15,
        firingStage = "firing",
        ingredients = { ingred_heather_01 = 1 },
    },
    {
        id = "goldkanetimprint",
        name = "Golden Kanet Imprint",
        usesFootAccentLayout = true,
        description = "Rounded golden kanet petals pressed into the clay.",
        textures = {
            raw = "textures\\Ashfall\\clay\\gold-kanet-imprint_r.dds",
            fired = "textures\\Ashfall\\clay\\gold-kanet-imprint_f.dds",
        },
        skillRequirement = 15,
        firingStage = "firing",
        ingredients = { ingred_gold_kanet_01 = 1 },
    },
    {
        id = "stoneflowerimprint",
        name = "Stoneflower Imprint",
        usesFootAccentLayout = true,
        description = "Pointed stoneflower petals pressed into the clay.",
        textures = {
            raw = "textures\\Ashfall\\clay\\stoneflower-imprint_r.dds",
            fired = "textures\\Ashfall\\clay\\stoneflower-imprint_f.dds",
        },
        skillRequirement = 15,
        firingStage = "firing",
        ingredients = { ingred_stoneflower_petals_01 = 1 },
    },
    {
        id = "ashwash",
        name = "Ash Wash",
        description = "A wash of wood ash, giving a subtle green tint to the clay.",
        textures = {
            raw = "textures\\Ashfall\\clay\\ashwash_r.dds",
            fired = "textures\\Ashfall\\clay\\ashwash_f.dds",
        },
        skillRequirement = 15,
        firingStage = "firing",
        ingredients = {
            ashfall_ingred_woodash_01 = 1,
        }
    },
    {
        id = "ashsaltglaze",
        name = "Ash Glaze",
        description = "Ash salts fire to a smoky glaze with bronze mineral runs.",
        textures = {
            raw = "textures\\Ashfall\\clay\\ash-salts-glaze_r.dds",
            fired = "textures\\Ashfall\\clay\\ash-salts-glaze_f.dds",
        },
        skillRequirement = 25,
        firingStage = "glazing",
        ingredients = {
            ingred_ash_salts_01 = 1,
        }
    },
    {
        id = "firesaltglaze",
        name = "Fire Glaze",
        description = "Fire salts give the fired glaze a deep red finish with bright red drips.",
        textures = {
            raw = "textures\\Ashfall\\clay\\glazefire_r.dds",
            fired = "textures\\Ashfall\\clay\\glazefire_f.dds",
        },
        skillRequirement = 25,
        firingStage = "glazing",
        ingredients = {
            ingred_fire_salts_01 = 1,
        }
    },
    {
        id = "frostsaltglaze",
        name = "Frost Glaze",
        description = "Frost salts give the fired glaze a blue finish with pale, icy drips.",
        textures = {
            raw = "textures\\Ashfall\\clay\\glazefrost_r.dds",
            fired = "textures\\Ashfall\\clay\\glazefrost_f.dds",
        },
        skillRequirement = 30,
        firingStage = "glazing",
        ingredients = {
            ingred_frost_salts_01 = 1,
        }
    },
    {
        id = "voidsaltglaze",
        name = "Void Glaze",
        description = "Void salts give the fired glaze a dark violet finish with muted lilac drips.",
        textures = {
            raw = "textures\\Ashfall\\clay\\glazevoid_r.dds",
            fired = "textures\\Ashfall\\clay\\glazevoid_f.dds",
        },
        skillRequirement = 35,
        firingStage = "glazing",
        ingredients = {
            ingred_void_salts_01 = 1,
        }
    }
}

return clayConfig

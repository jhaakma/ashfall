local CraftingFramework = require("CraftingFramework")
local ClayDeposit = require("mer.ashfall.clay.ClayDeposit")
local DepositActivator = require("mer.ashfall.clay.DepositActivator")
local PotteryRecipe = require("mer.ashfall.clay.PotteryRecipe")
local PotteryDecals = require("mer.ashfall.clay.Visuals.PotteryDecals")
local clayConfig = require("mer.ashfall.clay.config")
local FiringController = require("mer.ashfall.clay.FiringController")
local UnfiredPottery = require("mer.ashfall.clay.UnfiredPottery")
local FiredPottery = require("mer.ashfall.clay.FiredPottery")
local PotteryWheel = require("mer.ashfall.clay.PotteryWheel")
local RawClay = require("mer.ashfall.clay.RawClay")
local ClayWorking = require("mer.ashfall.clay.ClayWorking")
local Campfire = require("mer.ashfall.camping.campfire.Campfire")
local PotteryBreaking = require("mer.ashfall.clay.PotteryBreaking")
local Temper = require("mer.ashfall.clay.Temper")
local HeatedItem = require("mer.ashfall.clay.HeatedItem")
local Decoration = require("mer.ashfall.clay.Decoration.Decoration")
local Painting = require("mer.ashfall.clay.Decoration.Painting")
local Artwork = require("mer.ashfall.clay.Decoration.Artwork")
local BrickMould = require("mer.ashfall.clay.BrickMould")
local Brick = require("mer.ashfall.clay.Brick")
local Kiln = require("mer.ashfall.clay.Kiln")
local PotteryIcons = require("mer.ashfall.clay.Visuals.PotteryIcons")
local Baking = require("mer.ashfall.clay.Baking")
--Event registrations
event.register("itemTileUpdated", PotteryIcons.onItemTileUpdated)
-- Assign the image before UI Expansion (100) or Ashfall lays out the header.
event.register("uiObjectTooltip", PotteryIcons.onObjectTooltip, { priority = 110 })
event.register("Ashfall:Activator_tooltip", PotteryIcons.onActivatorTooltip, { priority = 110 })
event.register("uiActivated", PotteryIcons.onInventorySelect, { filter = "MenuInventorySelect", priority = -20 })
event.register("UIEXP:updatedInventorySelectTiles", PotteryIcons.onSelectionFiltered)
event.register("filterInventorySelect", PotteryIcons.onFilterInventorySelect)
event.register("uiActivated", PotteryIcons.onQuickMenu, { filter = "MenuQuick" })
event.register("cellChanged", ClayDeposit.addClayToLoadedTerrain)
event.register("loaded", FiringController.onLoaded)

--Activate toolipts
event.register("activate", HeatedItem.onActivate)
event.register("activate", PotteryBreaking.onActivateBroken)
event.register("activate", DepositActivator.onActivate)
event.register("activate", UnfiredPottery.onActivate)
event.register("activate", BrickMould.onActivate)
event.register("activate", Baking.onActivate, { priority = -10 })
event.register("CraftingFramework:StaticActivatorIndicator", Baking.onQuernIndicator)
event.register("itemDropped", Baking.onDropped)
event.register("uiObjectTooltip", Baking.onTooltip)
event.register("calcRestInterrupt", Baking.updateAll)
event.register("Ashfall:RestFinished", Baking.updateAll)
event.register("loaded", Baking.onLoaded)


--Tooltips - Higher priority = lower on tooltip
event.register("uiObjectTooltip", UnfiredPottery.onUiObjectTooltip, { priority = 10 })
event.register("uiObjectTooltip", FiredPottery.onUiObjectTooltip, { priority = 20 })
event.register("Ashfall:Activator_tooltip", FiredPottery.onActivatorTooltip, { filter = "waterContainer", priority = 10 })
event.register("Ashfall:Activator_tooltip", FiredPottery.onActivatorTooltip, { filter = "planter", priority = 10 })
event.register("uiObjectTooltip", Temper.onUiObjectTooltip, { priority = 30 })
event.register("uiObjectTooltip", HeatedItem.onUiObjectTooltip, { priority = 40 })
event.register("uiObjectTooltip", DepositActivator.uiObjectTooltip)

Temper.registerTemperCompatibleItem(RawClay.rawClayId)


PotteryBreaking.initialise()
Temper.initialise()
Brick.initialise()
Kiln.initialise()
ClayWorking.initialise()

for _, recipeData in ipairs(clayConfig.potteryRecipes) do
    PotteryRecipe.registerRecipe(recipeData)
    if not recipeData.isBasic then
        Temper.registerTemperCompatibleItem(recipeData.id)
    end
end

for _, decalData in ipairs(clayConfig.potteryDecals) do
    PotteryDecals.register(decalData)
end

for _, potteryWheel in ipairs(clayConfig.spinningWheels) do
    PotteryWheel.registerSpinningWheel(potteryWheel)
end

Campfire.registerCampfire(clayConfig.baking.oven)
for _, kilnData in ipairs(clayConfig.kilnDatas) do
    Campfire.registerCampfire(kilnData)
    Kiln.register(kilnData.id)
end

for _, activatorId in ipairs(clayConfig.clayWorkingActivatorIds) do
    ClayWorking.registerActivatorId(activatorId)
end

for _, decorationData in ipairs(clayConfig.decorations) do
    Decoration.registerDecoration(decorationData)
end

Brick.menuActivator:registerRecipes(clayConfig.brickRecipes)
CraftingFramework.Recipe:new(clayConfig.legacyBrickWallRecipe)

event.trigger("Ashfall:PotteryReady", {
    version = 8,
    colors = Artwork.colors,
    registerPainter = function(painter)
        UnfiredPottery.artworkButton = Painting.register(painter)
        if painter.supportsInventory then
            event.register("equip", UnfiredPottery.onEquip)
        end
    end,
})

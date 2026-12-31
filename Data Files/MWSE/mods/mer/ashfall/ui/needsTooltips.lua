local common = require("mer.ashfall.common.common")
local logger = common.createLogger("needsTooltips")
local CampfireUtil = require("mer.ashfall.camping.campfire.CampfireUtil")
local teaConfig = common.staticConfigs.teaConfig
local thirstController = require('mer.ashfall.needs.thirstController')
local foodConfig = common.staticConfigs.foodConfig
local itemTooltips = require("mer.ashfall.ui.itemTooltips")
local LiquidContainer = require("mer.ashfall.liquid.LiquidContainer")
local Bellows = require("mer.ashfall.camping.Bellows")
local CampfireUI = require("mer.ashfall.camping.campfire.CampfireUI")
local OilLampRecords = require("mer.ashfall.clay.OilLampRecords")
local RawClay = require("mer.ashfall.clay.RawClay")
local ActivatorController = require("mer.ashfall.activators.activatorController")
local StaticActivator = require("CraftingFramework").StaticActivator

local function updateFoodTile(e)
    if foodConfig.getGrillValues(e.item) then
        local maxHeight = 32
        local indicatorBlock = e.element:createThinBorder()
        indicatorBlock.consumeMouseEvents = false
        indicatorBlock.absolutePosAlignX = 0.1
        indicatorBlock.absolutePosAlignY = 1.0
        indicatorBlock.width = 8
        indicatorBlock.height = maxHeight
        indicatorBlock.paddingAllSides = 2

        --Food shows cooked amount
        local hasCookedValue = (
            e.itemData and
            e.itemData.data and
            e.itemData.data.cookedAmount and
            e.itemData.data.cookedAmount > 0
        )
        if hasCookedValue then
            local cookedAmount =  e.itemData.data.cookedAmount
            local capacity = 100

            local indicatorImage = "textures/menu_bar_red.dds"
            if e.itemData.data.grillState == "burnt" then
                indicatorImage = "textures/menu_bar_gray.dds"
            end
            local levelIndicator = indicatorBlock:createImage({ path = indicatorImage })

            levelIndicator.consumeMouseEvents = false
            levelIndicator.width = 6
            levelIndicator.height = maxHeight * ( cookedAmount / capacity )
            levelIndicator.scaleMode = true
            levelIndicator.absolutePosAlignY = 1.0
        end
    end
end

local function updateWaterTile(e)
   --bottles show water amount
   local liquidContainer = LiquidContainer.createFromInventory(e.item, e.itemData)
   if liquidContainer then

        logger:trace("Updating bottle data tile")
        local heightRatio = math.clamp(liquidContainer.capacity / common.staticConfigs.capacities.MAX, 0.33, 1)
        local maxHeight = 32 * heightRatio

        local indicatorBlock = e.element:createThinBorder{ id = "Ashfall:waterGauge" }
        indicatorBlock.consumeMouseEvents = false
        indicatorBlock.absolutePosAlignX = 0.1
        indicatorBlock.absolutePosAlignY = 1.0
        indicatorBlock.width = 8
        indicatorBlock.height = maxHeight
        indicatorBlock.paddingAllSides = 2

        local levelIndicator = indicatorBlock:createImage({ path = "textures/menu_bar_blue.dds" })

        --Add brown tinge to dirty water
        local colors = {
            dirty = { 0.7, 0.7, 0.5 },
            tea = teaConfig.tooltipColor,
            stew =  { 1.0, 0.8, 0.4 }
        }

        local liquidType = liquidContainer:getLiquidType()
        local color = colors[liquidType]
        if color then
            levelIndicator.color = color
        end

        levelIndicator.consumeMouseEvents = false
        levelIndicator.width = 6
        levelIndicator.height = maxHeight * (liquidContainer.waterAmount / liquidContainer.capacity )
        levelIndicator.scaleMode = true
        levelIndicator.absolutePosAlignY = 1.0
   end
end

--Adds fillbar showing how much water is left in a bottle.
-- The border scales with capacity up to the height of the inventory icon.
local function updateFoodAndWaterTile(e)
        if not common.data then
            return
        end
        updateFoodTile(e)
        updateWaterTile(e)
end
event.register( "itemTileUpdated", updateFoodAndWaterTile )

-- UI Expansion can refresh the picker before the initial activation handler.
local function ensureWaterGauge(e)
    if common.data and not e.element:findChild("Ashfall:waterGauge") then
        updateWaterTile(e)
    end
end

local function onMenuInventorySelectMenu(e)
    local scrollpane = e.element:findChild(tes3ui.registerID("MenuInventorySelect_scrollpane"))
    local itemList = scrollpane:findChild(tes3ui.registerID("PartScrollPane_pane"))

    --Disable UI EXP filtering for tea brewing and grilling
    if common.data.inventorySelectTeaBrew or common.data.inventorySelectStew or common.data.inventorySelectTrinket then
        local uiEXPFilterID = tes3ui.registerID("UIEXP:FiltersearchBlock")
        local filterBlock = scrollpane:findChild(uiEXPFilterID)
        if filterBlock then filterBlock.parent.parent.visible = false end
    end

    for _, block in pairs(itemList.children) do

        local obj = block:getPropertyObject("MenuInventorySelect_object")
        local itemData = block:getPropertyObject("MenuInventorySelect_extra", "tes3itemData")

        local tileID = tes3ui.registerID("MenuInventorySelect_icon_brick")
        local iconBlock = block:findChild(tileID)
        local textID = tes3ui.registerID("MenuInventorySelect_item_brick")
        local textBlock = block:findChild(textID)

        local tile = { item = obj, itemData = itemData, element = iconBlock }
        updateFoodTile(tile)
        ensureWaterGauge(tile)

        -- if common.data.inventorySelectTeaBrew then
        --     local teaData = teaConfig.teaTypes[obj.id:lower()]
        --     local itemText = block:findChild(tes3ui.registerID("MenuInventorySelect_item_brick"))
        --     itemText.text = teaData.teaName
        -- end

    end
    scrollpane:updateLayout()

end
event.register("uiActivated", onMenuInventorySelectMenu, { priority = -10, filter = "MenuInventorySelect"})

local function showAimedAttachmentTooltip(reference, tooltip)
    if tes3ui.menuMode() then return false end

    local hit = StaticActivator.getLookingAt()
    if not hit or hit.reference ~= reference or not hit.object then return false end

    local config = ActivatorController.getActivatorMenuConfig(reference, hit.object.parent)
    if not config or not config.replaceNativeTooltip then return false end

    local title = tooltip:findChild("HelpMenu_name")
    local name = ActivatorController.getAttachmentName(reference, config)
    if not title or not name then return false end

    title.text = name
    if config.tooltipExtra then
        config.tooltipExtra(reference, tooltip)
    end
    return true
end

local function createNeedsTooltip(e)
    local tooltip = e.tooltip
    if not e.tooltip then
        return
    end
    if not e.object then
        return
    end

    --used for item and campfire tooltips
    itemTooltips.addItemTooltips{
        item = e.object,
        itemData = e.itemData,
        reference = e.reference,
        tooltip = tooltip
    }
    if e.object.id:lower() == RawClay.rawClayId then
        common.helper.addLabelToTooltip(tooltip, "Place and activate to shape")
    end

    local icon = e.tooltip:findChild(tes3ui.registerID("HelpMenu_icon"))
    if icon then
        updateFoodAndWaterTile{
            itemData = e.itemData,
            element = icon,
            item = e.object
        }
    end
    --Bellows
     if Bellows.isBellows(e.object.id) then
        common.helper.addLabelToTooltip(tooltip,
            string.format("%sx Fuel burn", Bellows.MAX_FUEL_DRAIN) )
        common.helper.addLabelToTooltip(tooltip,
            string.format("%sx Heat", Bellows.MAX_HEAT_EFFECT) )
    end

    -- Oil lamps have their own fuel tooltip.
    if e.reference and e.itemData and e.itemData.data.fuelLevel and not OilLampRecords.isOilLamp(e.object) then
        if not showAimedAttachmentTooltip(e.reference, tooltip) then
            CampfireUI.createTooltip(e.reference, tooltip)
        end
    end
end

event.register('uiObjectTooltip', createNeedsTooltip)

---Tea tooltips inside inventory select menu
local function teaBrewingTooltip(e)
    local tooltip = e.tooltip:getContentElement()

    --Tea brewing tooltips
    if common.data.inventorySelectTeaBrew then
        local teaData = teaConfig.teaTypes[e.object.id:lower()]
        if teaData then

            --Remove everything already there
            for i = 2, #tooltip.children do
                tooltip.children[i].visible = false
            end
            tooltip.children[1].text = teaData.teaName or tooltip.children[1].text

            local textBlock = tooltip:createBlock{ id = tes3ui.registerID("Ashfall:TeaDescription")}
            textBlock.flowDirection = "top_to_bottom"
            --textBlock.maxWidth = 310
            textBlock.paddingAllSides = 6
            textBlock.autoHeight = true
            textBlock.autoWidth = true


            local teaDescription = textBlock:createLabel{ text = teaData.teaDescription }
            teaDescription.wrapText = true
            teaDescription.maxWidth = 350

            --Tea description
            local effectBlock = tooltip:createBlock{}
            effectBlock.childAlignX = 0.5
            effectBlock.autoHeight = true
            effectBlock.autoWidth = true
            effectBlock.flowDirection = "left_to_right"

            local icon = effectBlock:createImage{ path = "Icons/ashfall/spell/teaBuff.dds" }
            icon.height = 16
            icon.width = 16
            icon.scaleMode = true
            icon.borderAllSides = 1


            local effectLabelText = teaData.effectDescription
            local effectLabel = effectBlock:createLabel{ text = effectLabelText }
            effectLabel.borderLeft = 4
        end
    end
end

event.register("uiObjectTooltip", teaBrewingTooltip, { priority = -101})

return { ensureWaterGauge = ensureWaterGauge }

local waterMulti = 5.0 --per 100 units
local cookedMulti = 1.5
local stewMulti = 2.0
local dirtyMulti = 0.2
local common = require ("mer.ashfall.common.common")
local PotteryRecipe = require("mer.ashfall.clay.PotteryRecipe")
local Decoration = require("mer.ashfall.clay.Decoration.Decoration")
local logger = common.createLogger("priceController")
local teaConfig = common.staticConfigs.teaConfig
local potteryValue = require("mer.ashfall.clay.tuning").value

local function roundGold(value)
    return math.floor(value + 0.5)
end

local function getPotteryContentsValue(data)
    local value = math.max(0, data.waterAmount or 0) * (waterMulti - 1) / 100
    if data.waterType == "dirty" then
        return value * dirtyMulti
    end
    local tea = teaConfig.teaTypes[data.waterType]
    if tea then
        return value * (tea.priceMultiplier or 4)
    end
    if data.stewLevels then
        return value * stewMulti
    end
    return value
end

local function getPotteryValues(item, itemData)
    local recipe = item and PotteryRecipe.getRecipeByFiredItemId(item.id)
    if not recipe or recipe.isBasic then return end

    local data = itemData and itemData.data or {}
    local pottery = data.Ashfall_FiredPottery or {}
    local quality = math.max(0, math.min(1, pottery.quality or 0))
    local vesselValue = math.max(item.value, 1) * (1 + potteryValue.craftsmanshipBonus * quality)
    local finish = Decoration.getDecoration(pottery.decorationId)
    if finish then
        local ingredientValue = 0
        for id, count in pairs(finish.ingredients or {}) do
            local ingredient = tes3.getObject(id)
            ingredientValue = ingredientValue + (ingredient and ingredient.value or 0) * count
        end
        vesselValue = vesselValue + math.max(1, math.ceil(ingredientValue * potteryValue.finishMarkup))
    end
    if pottery.cracked then
        vesselValue = vesselValue * potteryValue.crackedFactor
    end
    return math.max(1, roundGold(vesselValue)), getPotteryContentsValue(data)
end

local function calcItemDataPrice(e)
    local vesselValue, contentsValue = getPotteryValues(e.item, e.itemData)
    if vesselValue then
        -- Reprice the vessel through the merchant and carry over other event modifiers.
        local count = math.max(1, e.count or 1)
        local basePrice = math.abs(e.basePrice or 0)
        local vesselTotal = vesselValue * count
        local adjustment = vesselTotal - basePrice
        if e.mobile and adjustment ~= 0 then
            local originalQuote = tes3.calculatePrice{ merchant = e.mobile, buying = e.buying, basePrice = basePrice }
            local revisedQuote = tes3.calculatePrice{ merchant = e.mobile, buying = e.buying, basePrice = vesselTotal }
            adjustment = revisedQuote - originalQuote
        end
        e.price = math.max(1, roundGold(e.price + adjustment + contentsValue * count))
        return
    end
    if e.itemData then

        local itemPrice = 1

        --Water amount
        local waterAmount = e.itemData.data.waterAmount
        if waterAmount then
            local multi = math.remap(waterAmount, 0, 100, 1.0, waterMulti)
            itemPrice = itemPrice * multi
        end

        --Dirty water
        if e.itemData.data.waterType == "dirty" then
            itemPrice = itemPrice * dirtyMulti
        end

        --Tea
        local teaData = teaConfig.teaTypes[e.itemData.data.waterType]
        if teaData then
            local teaMulti = teaData.priceMultiplier or 4.0
            itemPrice = itemPrice * teaMulti
        end

        --Stew
        if e.itemData.data.stewLevels then
            itemPrice = itemPrice * stewMulti
        end

        --Cooked food
        local cookedAmount = e.itemData.data.cookedAmount
        if cookedAmount then
            local multi = math.remap(cookedAmount, 0, 100, 1.0, cookedMulti)
            itemPrice = itemPrice * multi
        end

        logger:debug("priceController.lua - Water Price: %s", itemPrice)
        e.price = e.price + math.max(1, itemPrice)
    end
end

event.register("calcBarterPrice", calcItemDataPrice)

local function updatePotteryTooltipValue(e)
    local itemData = e.reference and e.reference.itemData or e.itemData
    local vesselValue, contentsValue = getPotteryValues(e.object, itemData)
    if not vesselValue or not e.tooltip then return end
    local value = tostring(roundGold(vesselValue + contentsValue))
    local vanillaValue = e.tooltip:findChild(tes3ui.registerID("HelpMenu_value"))
    if vanillaValue then
        vanillaValue.text = vanillaValue.text:gsub("%d+%s*$", value)
    end
    local goldBlock = e.tooltip:findChild(tes3ui.registerID("UIEXP_Tooltip_IconGoldBlock"))
    local uiExpansionValue = goldBlock and goldBlock.children[2]
    if uiExpansionValue then
        uiExpansionValue.text = value
    end
end

event.register("uiObjectTooltip", updatePotteryTooltipValue, { priority = -100 })

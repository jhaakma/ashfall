local common = require("mer.ashfall.common.common")
local LiquidContainer = require("mer.ashfall.liquid.LiquidContainer")

-- The fire owns the live contents until removal. Keep pottery metadata
-- separate so the campfire itself never becomes a fired pottery item.
local HangingUtensil = {}
local liquidFields = {
    "waterAmount", "waterHeat", "waterType", "stewLevels", "stewProgress", "stewBuffs", "teaProgress",
}
local timestamps = { "lastWaterUpdated", "lastWaterHeatUpdated", "lastStewUpdated", "lastBrewUpdated" }

-- Read the selected instance before its native item data or reference is deleted.
function HangingUtensil.snapshot(holder)
    local data = holder and holder.data or {}
    local state = {
        utensilPottery = data.Ashfall_FiredPottery,
        utensilPatinaAmount = data.patinaAmount,
        ladle = data.ladle,
    }
    if data.waterAmount then
        for _, key in ipairs(liquidFields) do state[key] = data[key] end
    end
    return table.deepcopy(state)
end

local function takeLadle()
    for id in pairs(common.staticConfigs.ladles) do
        local ladle = tes3.getObject(id)
        if ladle and common.helper.getItemCount{ reference = tes3.player, item = ladle } > 0 then
            if common.helper.removeItem{ reference = tes3.player, item = ladle, playSound = false } == 1 then
                return id:lower()
            end
        end
    end
end

function HangingUtensil.attach(campfire, id, state)
    local config = common.staticConfigs.utensils[id]
    local data = campfire.data
    data.utensil = config.type
    data.utensilId = id
    data.utensilPatinaAmount = state.utensilPatinaAmount
    data.utensilPottery = state.utensilPottery
    data.waterCapacity = config.capacity or 100
    data.ladle = state.ladle
    if config.type == "cookingPot" and not data.ladle then data.ladle = takeLadle() end
    for _, key in ipairs(liquidFields) do data[key] = state[key] end
    for _, key in ipairs(timestamps) do data[key] = nil end
    event.trigger("Ashfall:registerReference", { reference = campfire })
    event.trigger("Ashfall:UpdateAttachNodes", { reference = campfire })
end

function HangingUtensil.remove(campfire)
    local data = campfire.data
    local id = data.utensilId
    if not id or LiquidContainer.isPickupBlockedByWater(campfire) then return end
    local count, _, itemData = tes3.addItem{
        reference = tes3.player, item = id, count = 1, playSound = false, updateGUI = false,
    }
    if count ~= 1 then return end
    if data.utensilPatinaAmount or data.utensilPottery or data.waterAmount or data.ladle then
        itemData = itemData or tes3.addItemData{ to = tes3.player, item = id, updateGUI = false }
        local result = itemData.data
        result.patinaAmount = data.utensilPatinaAmount
        result.Ashfall_FiredPottery = data.utensilPottery
        result.ladle = data.ladle
        if data.waterAmount then
            for _, key in ipairs(liquidFields) do result[key] = data[key] end
            for _, key in ipairs(timestamps) do result[key] = data[key] end
        end
    end
    event.trigger("Ashfall:Campfire_clear_utensils", { campfire = campfire, removeUtensil = true })
    tes3ui.forcePlayerInventoryUpdate()
    tes3.playSound{ reference = tes3.player, sound = "Item Misc Up" }
end

return HangingUtensil

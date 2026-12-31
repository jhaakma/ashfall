local common = require ("mer.ashfall.common.common")
local stewer = require("mer.ashfall.camping.stewerController")
local LiquidContainer = require("mer.ashfall.liquid.LiquidContainer")
local foodConfig = common.staticConfigs.foodConfig
return {
    text = function(campfire)
        local stewName = foodConfig.isStewNotSoup(campfire.data.stewLevels) and "Stew" or "Soup"
        return string.format("Eat %s", stewName)
    end,
    showRequirements = function(reference)

        if not reference.supportsLuaData then return false end
        return (
            reference.data.stewLevels and
            reference.data.stewProgress and
            reference.data.stewProgress == 100
        )
    end,
    enableRequirements = function(reference)
        return not LiquidContainer.requiresServingFromReference(reference) and stewer.canEatStew()
    end,
    tooltipDisabled = function(reference)
        return { text = LiquidContainer.requiresServingFromReference(reference)
            and common.messages.serveBeforeEating or "You are full." }
    end,
    callback = function(reference)
        if LiquidContainer.requiresServingFromReference(reference) then return end
        event.trigger("Ashfall:eatStew", { data = reference.data})
        event.trigger("Ashfall:UpdateAttachNodes", { reference = reference})
    end
}

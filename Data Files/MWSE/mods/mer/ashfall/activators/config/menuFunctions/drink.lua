local common = require ("mer.ashfall.common.common")
local logger = common.createLogger("action:drink")
local CampfireUtil = require ("mer.ashfall.camping.campfire.CampfireUtil")
local LiquidContainer = require("mer.ashfall.liquid.LiquidContainer")
local thirstController = require("mer.ashfall.needs.thirstController")
local teaConfig = common.staticConfigs.teaConfig

---@param liquidContainer Ashfall.LiquidContainer
local function canDrink(liquidContainer)
    if not liquidContainer then return false end
    if not liquidContainer:hasWater() then
        return false
    end
    if liquidContainer:isWater() then
        return true
    end
    if liquidContainer:isBrewedTea() then
        return true
    end
    return false
end

return {
    text = "Drink",
    ---@param reference tes3reference
    showRequirements = function(reference)
        local liquidContainer = LiquidContainer.createFromReference(reference)
        return canDrink(liquidContainer)
    end,
    ---@param reference tes3reference
    enableRequirements = function(reference)
        local liquidContainer = LiquidContainer.createFromReference(reference)
        if not liquidContainer or liquidContainer:requiresTeaServing() then return false end
        if not liquidContainer:isBoiling() then
            return true
        end
        local isKettle = CampfireUtil.refIsKettle(reference)
        local isCookingPot = CampfireUtil.refIsCookingPot(reference)
        return not (isKettle or isCookingPot)
    end,
    tooltipDisabled = function(reference)
        local liquidContainer = LiquidContainer.createFromReference(reference)
        if liquidContainer and liquidContainer:requiresTeaServing() then
            return { text = common.messages.serveBeforeDrinkingTea }
        end
        return { text = "It is too hot to drink. Wait for it to cool down or transfer to a smaller vessel first." }
    end,
    ---@param reference tes3reference
    callback = function(reference)

        local safeRef = tes3.makeSafeObjectHandle(reference)
        if not safeRef then
            logger:error("Could not create safe reference")
            return
        end

        local function doDrink()
            if not safeRef:valid() then
                logger:error("Reference is not valid")
                return
            end

            local liquidContainer = LiquidContainer.createFromReference(safeRef:getObject())
            if not liquidContainer then
                logger:error("Could not create liquid container from reference %s", reference.id)
                return
            end
            if liquidContainer:requiresTeaServing() then return end

            local teaType = liquidContainer:isBrewedTea() and liquidContainer.waterType
            local heat = liquidContainer.waterHeat
            local amountDrank = thirstController.drinkAmount{
                amount = liquidContainer.waterAmount, waterType = liquidContainer:getLiquidType(),
            }
            local consumed = liquidContainer:reduce(amountDrank)
            if teaType and consumed > 0 then
                event.trigger("Ashfall:DrinkTea", { teaType = teaType, amountDrank = consumed, heat = heat })
            end
            event.trigger("Ashfall:UpdateAttachNodes", { reference = reference})
        end

        local utensilNames = {
            kettle = "Kettle",
            cookingPot = "Cooking Pot"
        }
        if reference.data.waterType == "dirty" then
            tes3ui.showMessageMenu{
                message = "This water is dirty.",
                buttons = {
                    {
                        text = "Drink Anyway",
                        callback = function() doDrink() end
                    },
                },
                cancels = true,
            }
        else
            doDrink()
        end
    end
}

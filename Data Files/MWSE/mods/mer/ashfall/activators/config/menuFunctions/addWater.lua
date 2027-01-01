local common = require ("mer.ashfall.common.common")
local config = require("mer.ashfall.config").config
local thirstController = require("mer.ashfall.needs.thirstController")
local LiquidContainer   = require("mer.ashfall.liquid.LiquidContainer")
local campfireUtil = require("mer.ashfall.camping.campfire.CampfireUtil")
local teaConfig = common.staticConfigs.teaConfig
local logger = common.createLogger("MenuFunction:AddWater")

return {
    text = "Add Water",
    showRequirements = function(reference)

        if not reference.supportsLuaData then return false end
        local maxCapacity = campfireUtil.getUtensilCapacity{
            dataHolder = reference,
            object = reference.object
        }

        local needsWater = (not reference.data.waterAmount)
            or reference.data.waterAmount < maxCapacity

        local isTea = teaConfig.teaTypes[reference.data.waterType] ~= nil
        return needsWater and campfireUtil.isWaterContainer(reference) and not isTea
    end,
    tooltip = function()
        return common.helper.showHint(
            "You can add water by dragging and dropping a water-filled container directly onto the target."
        )
    end,
    callback = function(reference)
        local to = LiquidContainer.createFromReference(reference)
        if to == nil then
            logger:error("Could not create liquid container from reference %s", reference.id)
            return
        end
        timer.delayOneFrame(function()
            common.helper.showInventorySelectMenu{
                title = "Select Water Container:",
                noResultsText = ("You don't have any %s."):format(to:getLiquidName()),
                filter = function(e)
                    local from = LiquidContainer.createFromInventory(e.item, e.itemData)
                    return from and from:canTransfer(to) or false
                end,
                callback = function(e)
                    if e.item then
                        local from = LiquidContainer.createFromInventory(e.item, e.itemData)
                        if not from then logger:error("Unable to create liquid container from %s", e.item.id) return end

                        local capacityRemainingInPot = to.capacity - to.waterAmount
                        local maxAmount = math.min(from.waterAmount, capacityRemainingInPot)
                        local sliderMax = math.floor(maxAmount)
                        if sliderMax < 1 then return end
                        local t = { amount = sliderMax }
                        common.helper.createSliderPopup{
                            label = "Add water",
                            min = sliderMax > 1 and 1 or 0,
                            max = sliderMax,
                            varId = "amount",
                            table = t,
                            okayCallback = function()
                                if t.amount == 0 then
                                    return
                                end
                                -- The native slider uses whole units. Its top position fills to the exact limit.
                                local amount = t.amount == sliderMax and maxAmount or t.amount
                                from:transferLiquid(to, amount)
                            end
                        }
                    end
                end
            }
        end)

    end
}

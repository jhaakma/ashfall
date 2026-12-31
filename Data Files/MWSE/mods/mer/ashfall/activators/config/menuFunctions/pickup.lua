local common = require ("mer.ashfall.common.common")
local LiquidContainer = require("mer.ashfall.liquid.LiquidContainer")

return {
    text = "Pick Up",
    showRequirements = function(reference)

        if not reference.supportsLuaData then return false end
        return reference.data.utensilId == nil
            and common.staticConfigs.bottleList[reference.object.id:lower()] ~= nil
    end,
    enableRequirements = function(reference)
        return not LiquidContainer.isPickupBlockedByWater(reference)
    end,
    tooltipDisabled = { text = "Empty the container before picking it up." },
    tooltip = function()
        return common.helper.showHint(string.format(
            "You can pick this up directly by holding %s and activating.",
            common.helper.getModifierKeyString()
        ))
    end,
    callback = function(reference)
        local safeRef = tes3.makeSafeObjectHandle(reference)
        timer.delayOneFrame(function()
            if safeRef and safeRef:valid() then
                local target = safeRef:getObject()
                if not LiquidContainer.isPickupBlockedByWater(target) then
                    common.helper.pickUpToInventory(target, true)
                end
            end
        end)
    end
}

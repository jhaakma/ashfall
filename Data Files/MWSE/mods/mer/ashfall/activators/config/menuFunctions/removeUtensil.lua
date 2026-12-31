local common = require ("mer.ashfall.common.common")
local logger = common.createLogger("removeUtensil")
local HangingUtensil = require("mer.ashfall.camping.campfire.HangingUtensil")
local LiquidContainer = require("mer.ashfall.liquid.LiquidContainer")

local function isStaticCampfire(campfire)
    return campfire.data.dynamicConfig and campfire.data.dynamicConfig[campfire.data.utensil] == "static"
end

return  {
    text = function(reference)

        if not reference.supportsLuaData then return false end
        local utensilId = reference.data.utensilId
        if utensilId then
            logger:debug("utensilId: %s", utensilId)
            local utensil = tes3.getObject(utensilId)
            return string.format("Remove %s", common.helper.getGenericUtensilName(utensil) or "Utensil")
        end
    end,
    showRequirements = function(reference)
        if isStaticCampfire(reference) then
            logger:debug("It's a static campfire, can not remove")
            return false
        else
            return  reference.data.utensilId ~= nil
        end
    end,
    enableRequirements = function(reference)
        return not LiquidContainer.isPickupBlockedByWater(reference)
    end,
    tooltipDisabled = {
        text = "Empty the cooking pot before removing it."
    },
    tooltip = function()
        return common.helper.showHint(string.format(
            "You can pick this up directly by holding %s and activating.",
            common.helper.getModifierKeyString()
        ))
    end,
    callback = HangingUtensil.remove
}

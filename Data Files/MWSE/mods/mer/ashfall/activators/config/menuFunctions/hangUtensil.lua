local common = require ("mer.ashfall.common.common")
local CampfireUtil = require("mer.ashfall.camping.campfire.CampfireUtil")
local HangingUtensil = require("mer.ashfall.camping.campfire.HangingUtensil")

local function utensilSelect(campfire)
    timer.delayOneFrame(function()
        common.helper.showInventorySelectMenu{
            title = "Select Utensil",
            noResultsText = "You do not have any utensils.",
            filter = function(e)
                return CampfireUtil.itemCanBeHanged(e.item)
            end,
            callback = function(e)
                if not e.item or campfire.data.utensilId then return end
                local id = e.item.id:lower()
                local state = HangingUtensil.snapshot(e.itemData)
                local removed = tes3.removeItem{
                    reference = e.reference, item = e.item, itemData = e.itemData, playSound = false,
                }
                if removed == 1 then
                    HangingUtensil.attach(campfire, id, state)
                end
            end
        }
    end)
end

return {
    text = "Hang Utensil",
    showRequirements = function(reference)
        if not reference.supportsLuaData then return false end
        return
            reference.sceneNode:getObjectByName("HANG_UTENSIL")
                and not reference.data.utensil
    end,
    enableRequirements = function()
        for id in pairs(common.staticConfigs.utensils) do
            local utensil = tes3.getObject(id)
            if utensil then
                if common.helper.getItemCount{ reference = tes3.player, item = utensil} > 0 then
                    return true
                end
            end
        end
        return false
    end,
    tooltip = function()
        return common.helper.showHint("You can hang a utensil by dropping it directly onto the supports.")
    end,
    tooltipDisabled = {
        text = "You don't have any suitable utensils."
    },
    callback = utensilSelect
}

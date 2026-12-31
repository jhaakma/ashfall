local common = require ("mer.ashfall.common.common")
local HangingUtensil = require("mer.ashfall.camping.campfire.HangingUtensil")
local CampfireUtil = require ("mer.ashfall.camping.campfire.CampfireUtil")

return {
    dropText = function(campfire, item, itemData)
        return string.format("Attach %s", common.helper.getGenericUtensilName(item))
    end,
    canDrop = function(campfire, item, itemData)
        --This one is basically to stop being able to attach to misc supports
        --(TODO: allow this and handle all the jazz that goes with it)
        local canAttachSupports = CampfireUtil.refCanHangUtensil(campfire)
        if not canAttachSupports then
            return false
        end
        local canBeAttached = CampfireUtil.itemCanBeHanged(item)
        if not canBeAttached then
            return false
        end
        local campfireHasRoom = not campfire.data.utensilId
        if not campfireHasRoom then
            return false, "Campfire already has a utensil."
        end
        return true
    end,
    onDrop = function(campfire, reference)
        if campfire.data.utensilId then return end
        local id = reference.object.id:lower()
        local name = common.helper.getGenericUtensilName(reference.object)
        local state = HangingUtensil.snapshot(reference)
        local remaining = common.helper.reduceReferenceStack(reference, 1)
        if remaining > 0 then common.helper.pickUp(reference) end
        HangingUtensil.attach(campfire, id, state)
        tes3.messageBox("Attached %s", name)
    end
}

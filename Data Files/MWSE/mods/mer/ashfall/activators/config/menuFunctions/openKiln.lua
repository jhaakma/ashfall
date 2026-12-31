local FiringController = require("mer.ashfall.clay.FiringController")

return {
    text = "Open Kiln",
    showRequirements = function(reference)
        if not reference.supportsLuaData then return false end
        if reference.data.kilnOpen then return false end
        return reference.sceneNode and reference.sceneNode:getObjectByName("SWITCH_KILN")
    end,
    callback = function(reference)
        FiringController.updateKilnContents(reference)
        tes3.playSound{ reference = reference, soundPath = "ashfall/brick_hi.wav" }
        reference.data.kilnOpen = true
        event.trigger("Ashfall:UpdateAttachNodes", { reference = reference})
    end
}

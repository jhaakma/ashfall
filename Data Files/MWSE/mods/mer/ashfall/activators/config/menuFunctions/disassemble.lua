local common = require ("mer.ashfall.common.common")
local Campfire = require("mer.ashfall.camping.campfire.Campfire")
local CraftingFramework = require("CraftingFramework")
local Kiln = require("mer.ashfall.clay.Kiln")
local clayConfig = require("mer.ashfall.clay.config")

local logger = common.createLogger("DisassembleMenuFunction")

--Destroy and recover all materials from placed craftable
return {
    text = "Disassemble",
    ---@param reference tes3reference
    showRequirements = function(reference)
        if Campfire.canDisassemble(reference) and not reference.data.isLit
            and reference.baseObject.id:lower() == clayConfig.baking.oven.id then
            return true
        end
        return Campfire.canDisassemble(reference)
            and reference.supportsLuaData
            and not reference.data.isLit
            and not reference.data.bellowsId
            and not (reference.data.dynamicConfig and reference.data.dynamicConfig.campfire == "static")
            and Kiln.isKiln(reference.baseObject.id)
    end,
    ---@param reference tes3reference
    callback = function(reference)
        logger:debug("Disassembling reference: %s", reference.id)
        local craftable = CraftingFramework.Craftable.getPlacedCraftable(reference.baseObject.id)
        craftable.materialRecovery = 100
        craftable:destroy(reference)
    end
}

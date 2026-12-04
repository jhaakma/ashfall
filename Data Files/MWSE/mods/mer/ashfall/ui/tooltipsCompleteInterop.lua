
local common = require("mer.ashfall.common.common")
local logger = common.createLogger("tooltipsCompleteInterop")

local function registerTooltips()
    local tooltipsComplete = include("Tooltips Complete.interop")
    if not tooltipsComplete then return end

    -- Tooltips Complete only provides description tables for these object types.
    local supportedObjectTypes = {
        [tes3.objectType.alchemy] = true,
        [tes3.objectType.ammunition] = true,
        [tes3.objectType.apparatus] = true,
        [tes3.objectType.armor] = true,
        [tes3.objectType.book] = true,
        [tes3.objectType.clothing] = true,
        [tes3.objectType.creature] = true,
        [tes3.objectType.ingredient] = true,
        [tes3.objectType.light] = true,
        [tes3.objectType.lockpick] = true,
        [tes3.objectType.miscItem] = true,
        [tes3.objectType.probe] = true,
        [tes3.objectType.repairItem] = true,
        [tes3.objectType.weapon] = true,
    }
    local itemDescriptions = require("mer.ashfall.config.itemDescriptions")

    for id, description in pairs(itemDescriptions) do
        local object = tes3.getObject(id)
        if object and supportedObjectTypes[object.objectType] then
            local success, err = pcall(tooltipsComplete.addTooltip, id, description)
            if not success then
                logger:warn("Could not register tooltip for %s: %s", id, err)
            end
        end
    end
end

-- An optional integration must not prevent the rest of Ashfall from initializing.
local success, err = pcall(registerTooltips)
if not success then
    logger:warn("Could not initialize Tooltips Complete integration: %s", err)
end

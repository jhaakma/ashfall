local common = require("mer.ashfall.common.common")
local logger = common.createLogger("Brick")
local CraftingFramework = require("CraftingFramework")
local Material = CraftingFramework.Material

---@exact
---@class Ashfall.Clay.Brick
---@field menuActivator CraftingFramework.MenuActivator
local Brick = {
    rawId = "ashfall_brick_raw_01",
    firedId = "ashfall_brick_fired_01",
    mouldId = "ashfall_brick_mold_fired",
    mouldToolId = "ashfall_brick_mould",
    directKilnRecipeId = "brick:kiln_from_clay",
    menuEvent = "Ashfall:BrickMenu"
}


--Check if an object is a raw or fired clay brick
---@param item tes3item|nil
---@return boolean
function Brick.isBrick(item)
    if not item then return false end
    local id = item.id:lower()
    if id == Brick.rawId then
        return true
    end
    if id == Brick.firedId then
        return true
    end

    return false
end

--Check if raw brick
---@param item tes3item|nil
---@return boolean
function Brick.isRawBrick(item)
    if not item then return false end
    return item.id:lower() == Brick.rawId
end

--Check if fired brick
---@param item tes3item|nil
---@return boolean
function Brick.isFiredBrick(item)
    if not item then return false end
    return item.id:lower() == Brick.firedId
end

-- True permits any value for a bookkeeping field. Other entries permit only
-- the listed default value, so heat history and pottery condition are retained.
local plainRawBrickData = {
    Ashfall_UnfiredPottery = {
        cachedShelterStatus = true,
        lastShelterCheck = true,
        lastFiredTimestamp = true,
        lastDryingSources = true,
    },
    Ashfall_HeatedItem = {
        currentTemperature = 0,
        highestTemperature = 0,
        targetHeat = 0,
        lastTemperatureUpdate = true,
        lastHadHeatSource = false,
    },
    Ashfall_DampComponent = {
        dampness = 0,
        lastUpdateTime = true,
    },
}

---@param e activateEventData
local function clearPlainRawBrickData(e)
    local reference = e.target
    if e.activator ~= tes3.player or not Brick.isRawBrick(reference.object) or not reference.supportsLuaData then
        return
    end

    local data = reference.data
    for key, fields in pairs(plainRawBrickData) do
        for field, value in pairs(data[key] or {}) do
            local allowedValue = fields[field]
            if allowedValue ~= true and value ~= allowedValue then
                return
            end
        end
    end

    for key in pairs(plainRawBrickData) do
        data[key] = nil
    end
end


---@type CraftingFramework.MenuActivator.data
local menuData = {
    name = "Brick Crafting",
    type = "event",
    id = "BrickCraftingMenu",
    recipes = {},
    doesTimePass = function()
        return require("mer.ashfall.config").config.craftingTakesTime
    end
}

---@type CraftingFramework.Material.data
local brickMaterialData = {
    name = "Brick",
    id = "brick",
    ids = {
        Brick.rawId,
        Brick.firedId,
    }
}

function Brick.initialise()
    Material:registerMaterials{brickMaterialData}
    CraftingFramework.Tool:new{ id = Brick.mouldToolId, name = "Brick Mould", ids = { Brick.mouldId } }

    -- Run before helper.pickUp claims activation for bricks on the mould.
    event.register("activate", clearPlainRawBrickData, { priority = 1000001 })

    Brick.menuActivator = CraftingFramework.MenuActivator:new(menuData)

    event.register("equip", function(e)
        if e.reference ~= tes3.player or not e.item then return end
        if e.item.id:lower() == Brick.mouldId or Brick.isBrick(e.item) then
            Brick.menuActivator:openMenu()
            return false
        end
    end)
end

return Brick

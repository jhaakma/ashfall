local CraftingFramework = require("CraftingFramework")
local Temper = require("mer.ashfall.clay.Temper")
local Ingredients = require("mer.ashfall.clay.Ingredients")
local logger = require("mer.ashfall.common.common").createLogger("RawClay")

---Class for managing raw clay, from tooltips, tempering, and data management
---@class Ashfall.Clay.RawClay
local RawClay = {
    rawClayId = "ashfall_raw_clay_01",
    brokenClayId = "ashfall_clay_broken_01",
}

-- Returns the number of clay in the player's inventory.
---@return number
function RawClay.getPlayerClayInInventory()
    return CraftingFramework.CarryableContainer.getItemCount{ reference = tes3.player, item = RawClay.rawClayId }
end


---Keep plain stacks and instances with temper separate at each source.
function RawClay.getPlayerClayLots(refresh, options)
    local lots = { raw = {}, tempered = {}, rawCount = 0, temperedCount = 0 }
    local function add(source, tempered)
        if source.count <= 0 then return end
        local kind = tempered and "tempered" or "raw"
        lots[kind][#lots[kind] + 1] = source
        lots[kind .. "Count"] = lots[kind .. "Count"] + source.count
    end
    for _, source in ipairs(Ingredients.getSources(RawClay.rawClayId, refresh, options)) do
        local plainCount = source.count
        for _, data in ipairs(source.itemDatas or {}) do
            -- Inventory variables each describe one item. The stack itself
            -- carries the total, even when its contents came from a world stack.
            local count = math.min(plainCount, 1)
            plainCount = plainCount - count
            add({ item = source.item, itemData = data, storedIn = source.storedIn,
                storageInstance = source.storageInstance, count = count },
                Temper.isTempered{ item = source.item, itemData = data })
        end
        add({ item = source.item, storedIn = source.storedIn, storageInstance = source.storageInstance,
            count = plainCount }, false)
    end
    return lots
end

---Return clay from an older wheel or an interrupted shaping action.
function RawClay.returnClay(count, tempered)
    if count < 1 then return 0 end
    local added = tes3.addItem{ reference = tes3.player, item = RawClay.rawClayId, count = count, playSound = false }
    for _ = 1, tempered and added or 0 do
        local itemData = tes3.addItemData{ to = tes3.player, item = RawClay.rawClayId }
        if itemData then
            local clay = Temper:new{ item = tes3.getObject(RawClay.rawClayId), itemData = itemData }
            if clay then clay:addTemper() end
        else
            logger:error("Could not restore temper on returned clay")
        end
    end
    CraftingFramework.CarryableContainer.refreshInventoryStats(tes3.player)
    return added
end

---Take matching clay from accessible sources at shaping time.
function RawClay.takePlayerClay(count, tempered)
    local group = tempered and "tempered" or "raw"
    local receipt = Ingredients.take(RawClay.getPlayerClayLots(true)[group], count)
    return receipt ~= nil, receipt
end

return RawClay

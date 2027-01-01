local CraftingFramework = require("CraftingFramework")
local MaterialStorage = CraftingFramework.MaterialStorage
local logger = require("mer.ashfall.common.common").createLogger("PotteryIngredients")

local Ingredients = {}
local scope = require("mer.ashfall.clay.tuning").nearbyIngredients
local carriedScope = { maxDistance = 0, ignoreNearbyContainers = true }

function Ingredients.getStored(refresh, carriedOnly)
    if refresh then MaterialStorage.clearNearbyMaterialsCache() end
    return MaterialStorage.getNearbyMaterials(carriedOnly and carriedScope or scope)
end

function Ingredients.getSources(id, refresh, options)
    local sources = {}
    id = id:lower()
    local carriedOnly = options and options.carriedOnly
    local excluded = options and options.excludeReference
    for _, row in ipairs(Ingredients.getStored(refresh, carriedOnly)) do
        local source = row.storedIn
        if row.item.id:lower() == id and (not excluded or source ~= excluded)
            and (not carriedOnly or source and not source.deleted and not source.disabled) then
            sources[#sources + 1] = row
        end
    end
    return sources
end

function Ingredients.getCount(id)
    local count = 0
    for _, source in ipairs(Ingredients.getSources(id)) do count = count + source.count end
    return count
end

local function refreshInventory()
    MaterialStorage.clearNearbyMaterialsCache()
    CraftingFramework.Material.refreshInventory()
end

local function remove(source, count)
    if source.storedIn.deleted or source.storedIn.disabled then return 0 end
    return source.storageInstance:removeItem{
        reference = source.storedIn, item = source.item, itemData = source.itemData, count = count,
    }
end

local function restoreInInventory(ref, source, count, data)
    local ok, added = pcall(tes3.addItem, {
        reference = ref, item = source.item, count = count, playSound = false, updateGUI = false,
    })
    if not ok then
        logger:error("Could not return %s to its source: %s", source.item.id, added)
        return 0
    end
    if type(added) ~= "number" then return 0 end
    if data then
        for _ = 1, added do
            local restored = tes3.addItemData{ to = ref, item = source.item, updateGUI = false }
            if restored then
                for key, value in pairs(data) do restored.data[key] = table.deepcopy(value) end
            else
                logger:error("Could not restore item data for %s", source.item.id)
            end
        end
    end
    return added
end

function Ingredients.refund(receipt)
    if not receipt then return end
    for _, debit in ipairs(receipt) do
        local source, count = debit.source, debit.count
        local ref = debit.handle and debit.handle:valid() and debit.handle:getObject()
        if ref and not ref.deleted and not ref.disabled and source.storageInstance.removeItem == MaterialStorage.removeItem then
            count = count - restoreInInventory(ref, source, count, debit.data)
        end
        if count > 0 and restoreInInventory(tes3.player, source, count, debit.data) < count then
            logger:error("Could not refund %d %s", count, source.item.id)
        end
    end
    if #receipt > 0 then refreshInventory() end
end

function Ingredients.take(sources, count)
    local available = 0
    for _, source in ipairs(sources) do available = available + math.floor(source.count) end
    if available < count then return end

    local receipt = {}
    for _, source in ipairs(sources) do
        if count <= 0 then break end
        local requested = math.min(count, math.floor(source.count))
        if requested > 0 then
            local itemData = source.itemData
            local data = itemData and itemData.data and table.deepcopy(itemData.data)
            local handle = tes3.makeSafeObjectHandle(source.storedIn)
            local ok, removed = pcall(remove, source, requested)
            if not ok then logger:error("Could not take %s: %s", source.item.id, removed) end
            if ok and type(removed) == "number" and removed > 0 and removed % 1 == 0 then
                receipt[#receipt + 1] = { source = source, count = removed, data = data, handle = handle }
            end
            if not ok or removed ~= requested then
                Ingredients.refund(receipt)
                return
            end
            count = count - removed
        end
    end
    if #receipt > 0 then refreshInventory() end
    return receipt
end

function Ingredients.withdraw(id, count)
    return Ingredients.take(Ingredients.getSources(id, true), count)
end

return Ingredients

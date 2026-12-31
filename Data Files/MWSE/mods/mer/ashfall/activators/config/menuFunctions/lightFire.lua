local common = require ("mer.ashfall.common.common")
local CraftingFramework = include("CraftingFramework")
local logger = common.createLogger("lightFire")
local DURATION_COST = 10
local NO_FIRESTARTER = "You do not have anything to light the fire."

local function isBlacklisted(e)
    return common.staticConfigs.lightFireBlacklist[e.item.id:lower()] ~= nil
end

local function hasDuration(e)
    return (not e.itemData)
        or e.itemData and e.itemData.timeLeft
        and e.itemData.timeLeft > DURATION_COST
end

local function isLight(e)
    return e.item.objectType == tes3.objectType.light
        and hasDuration(e)
end

local function isFireStarter(e)
    return common.staticConfigs.firestarters[e.item.id:lower()] ~= nil
end

local function filterConsumable(e)
    return not isBlacklisted(e) and isLight(e)
end

local function playerHasFlintAndSteel(inventory)
    --check inventory for flint
    local hasFlint = false
    for _, entry in ipairs(inventory) do
        local flint = CraftingFramework.Material.getMaterial("flint")
        if flint and flint:itemIsMaterial(entry.stack.object.id) then
            hasFlint = true
            break
        end
    end
    --Check for any short or long blade (as the "steel")
    local hasSteel = false
    local steelWeapon = nil
    for _, entry in ipairs(inventory) do
        local stack = entry.stack
        if stack.object.objectType == tes3.objectType.weapon then
            local validWeaponTypes = {
                [tes3.weaponType.shortBladeOneHand] = true,
                [tes3.weaponType.longBladeOneHand] = true,
                [tes3.weaponType.longBladeTwoClose] = true,
                [tes3.weaponType.axeOneHand] = true,
                [tes3.weaponType.axeTwoHand] = true,
            }
            if validWeaponTypes[stack.object.type] then
                local invalidIdPatterns = {
                    "flint", "chitin", "stone", "glass"
                }
                local invalid = false
                for _, pattern in pairs(invalidIdPatterns) do
                    if stack.object.id:lower():find(pattern) then
                        invalid = true
                        break
                    end
                end
                if not invalid then
                    hasSteel = true
                    steelWeapon = stack.object
                    break
                end
            end
            local validSteelMaterials = {
                metal = true,
                steel = true,
                iron = true
            }
            for material, _ in pairs(validSteelMaterials) do
                local material = CraftingFramework.Material.getMaterial(material)
                if material and material:itemIsMaterial(stack.object.id) then
                    hasSteel = true
                    break
                end
            end
        end
    end
    return (hasFlint and hasSteel), steelWeapon
end

local function getConsumables(inventory)
    local options = {}
    local function add(option)
        if filterConsumable(option) then
            options[#options + 1] = option
        end
        return #options > 1
    end
    for _, entry in ipairs(inventory) do
        local stack = entry.stack
        local variables = stack.variables or {}
        if #variables < stack.count and add{ item = stack.object, reference = entry.ownerRef } then
            break
        end
        for _, itemData in ipairs(variables) do
            if add{ item = stack.object, itemData = itemData, reference = entry.ownerRef } then
                return options
            end
        end
    end
    return options
end

local function lightWith(reference, option)
    if not option.item then return end
    local itemData = option.itemData or tes3.addItemData{ to = option.reference, item = option.item }
    if not itemData then
        tes3.messageBox(NO_FIRESTARTER)
        return
    end
    event.trigger("Ashfall:fuelConsumer_Alight", { fuelConsumer = reference, lighterData = itemData })
end

local menuConfig = {
    text = "Light Fire",
    enableRequirements = function(reference)
        return not common.helper.getRefUnderwater(reference)
    end,
    showRequirements = function(reference)
        if not reference.supportsLuaData then return false end
        return (
            not reference.data.isLit and
            reference.data.fuelLevel and
            reference.data.fuelLevel > 0.5
        )
    end,
    tooltip = function()
        return common.helper.showHint("You can light the fire by dropping a flint and steel or a torch directly onto it.")
    end,
    callback = function(reference)
        timer.delayOneFrame(function()
            local inventory = CraftingFramework.CarryableContainer.getInventory()
            for _, entry in ipairs(inventory) do
                local source = { item = entry.stack.object }
                if isFireStarter(source) and not isBlacklisted(source) then
                    tes3.messageBox("You light the fire with a flint and steel.")
                    event.trigger("Ashfall:fuelConsumer_Alight", { fuelConsumer = reference })
                    return
                end
            end
            local hasFlintAndSteel, weapon = playerHasFlintAndSteel(inventory)
            if hasFlintAndSteel then
                if weapon then
                    tes3.messageBox(string.format("You strike a piece of flint against %s", weapon.name))
                else
                    tes3.messageBox("You light the fire with a flint and steel.")
                end
                event.trigger("Ashfall:fuelConsumer_Alight", { fuelConsumer = reference })
                return
            end
            local options = getConsumables(inventory)
            if #options == 0 then
                tes3.messageBox(NO_FIRESTARTER)
                return
            elseif #options == 1 then
                lightWith(reference, options[1])
                return
            end
            logger:debug("Opening Inventory Select Menu")
            common.helper.showInventorySelectMenu{
                title = "Select Firestarter",
                noResultsText = NO_FIRESTARTER,
                filter = filterConsumable,
                callback = function(e)
                    lightWith(reference, e)
                end,
            }
        end)
    end,
}

return menuConfig

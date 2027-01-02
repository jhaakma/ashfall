local common = require("mer.ashfall.common.common")
local HeatedItem = require("mer.ashfall.clay.HeatedItem")
local FiredPottery = require("mer.ashfall.clay.FiredPottery")
local OilLampRecords = require("mer.ashfall.clay.OilLampRecords")
local Material = require("CraftingFramework").Material

local fuelCapacity = OilLampRecords.fuel.capacity
local fuelMaterials = OilLampRecords.fuel.materials

local midnightOil = include("mer.midnightOil.interop")
if midnightOil and midnightOil.addToBlacklist then
    midnightOil.addToBlacklist(OilLampRecords.id)
end

local function isFuel(item)
    if not item then return false end
    for _, materialId in ipairs(fuelMaterials) do
        local material = Material.getMaterial(materialId)
        if material and material:itemIsMaterial(item.id) then return true end
    end
    return false
end

local function hasFuelInInventory()
    for _, stack in pairs(common.helper.getInventory()) do
        if isFuel(stack.object) then return true end
    end
    return false
end

local function hasFuel(holder)
    return holder ~= nil and (holder.data.fuelLevel or 0) > 0
end

local function canRefuel(reference)
    return not reference.deleted and not reference.disabled
        and common.helper.getStackCount(reference) == 1
        and (reference.data.fuelLevel or 0) < fuelCapacity
end

local function extinguish(reference)
    if reference.data.isLit then
        event.trigger("Ashfall:fuelConsumer_Extinguish", { fuelConsumer = reference, keepFuel = true })
        reference.data.lastFuelUpdated = nil
    end
end

local function preparePickup(reference)
    if HeatedItem.onActivate{ target = reference } == false then return false end
    extinguish(reference)
    return true
end

local function pickUp(reference)
    if preparePickup(reference) then
        common.helper.pickUpToInventory(reference, true)
    end
end

local function carriedEmpty(item, itemData)
    local stack = tes3.player.object.inventory:findItemStack(item, itemData)
    if not stack then return false end
    if itemData then return not hasFuel(itemData) end
    return not stack.variables or #stack.variables < stack.count
end

local function chooseFuel(lampHandle, item, itemData)
    local filled = false
    common.helper.showInventorySelectMenu{
        title = "Select Lamp Fuel",
        noResultsText = "You have no lamp oil or resin.",
        delayFrame = lampHandle ~= nil,
        filter = function(e) return isFuel(e.item) end,
        callback = function(e)
            if filled or not isFuel(e.item) then return end
            local holder
            if lampHandle then
                if not lampHandle:valid() then return end
                holder = lampHandle:getObject()
                if not canRefuel(holder) then return end
            else
                if not carriedEmpty(item, itemData) then return end
                holder = itemData or tes3.addItemData{ to = tes3.player, item = item, updateGUI = false }
                if not holder then return end
            end
            local used = tes3.removeItem{
                reference = e.reference or tes3.player,
                item = e.item,
                itemData = e.itemData,
                count = 1,
                playSound = false,
            }
            if used ~= 1 then
                if item and not itemData then
                    tes3.removeItemData{ from = tes3.player, item = item, itemData = holder, ignoreOwnership = false }
                end
                return
            end
            filled = true
            holder.data.fuelLevel = fuelCapacity
            if lampHandle then
                event.trigger("Ashfall:registerReference", { reference = holder })
            else
                tes3ui.forcePlayerInventoryUpdate()
            end
            tes3.playSound{ reference = tes3.player, sound = "Item Misc Up" }
        end,
    }
end

local function openMenu(reference)
    local handle = tes3.makeSafeObjectHandle(reference)
    local function withLamp(action)
        return function()
            if handle:valid() then action(handle:getObject()) end
        end
    end
    tes3ui.showMessageMenu{
        message = "Oil Lamp",
        cancels = true,
        buttons = {
            {
                text = "Add Fuel",
                showRequirements = function() return canRefuel(reference) end,
                enableRequirements = hasFuelInInventory,
                tooltipDisabled = { text = "Requires lamp oil or resin." },
                callback = function() chooseFuel(handle) end,
            },
            {
                text = "Light",
                showRequirements = function() return hasFuel(reference) and not reference.data.isLit end,
                callback = withLamp(function(lamp)
                    if not hasFuel(lamp) or lamp.data.isLit then return end
                    lamp.data.lastFuelUpdated = tes3.getSimulationTimestamp()
                    event.trigger("Ashfall:fuelConsumer_Alight", { fuelConsumer = lamp })
                end),
            },
            {
                text = "Extinguish",
                showRequirements = function() return reference.data.isLit == true end,
                callback = withLamp(extinguish),
            },
            { text = "Pick Up", callback = withLamp(pickUp) },
        },
    }
end

event.register("activate", function(e)
    local target = e.target
    if e.activator ~= tes3.player or not OilLampRecords.isOilLamp(target.baseObject)
        or not target.supportsLuaData or common.helper.getStackCount(target) ~= 1 then return end
    if tes3ui.menuMode() then
        if not preparePickup(target) then return false end
        -- Let the original click pick up the lamp through the inventory cursor.
        return
    end
    if common.helper.isModifierKeyPressed() then
        pickUp(target)
    else
        openMenu(target)
    end
    return false
end, { priority = 10 })

local pendingEquip
event.register("equip", function(e)
    if e.reference ~= tes3.player or not OilLampRecords.isOilLamp(e.item) then return end
    if not hasFuel(e.itemData) then
        if not tes3ui.menuMode() then
            tes3.messageBox("Equip the empty oil lamp from your inventory to add fuel.")
            return false
        end
        -- Let the native equip operation release its item pointers first.
        local item, itemData = e.item, e.itemData
        local request = {}
        pendingEquip = request
        timer.delayOneFrame(function()
            if pendingEquip ~= request then return end
            pendingEquip = nil
            if tes3ui.menuMode() and carriedEmpty(item, itemData) then
                chooseFuel(nil, item, itemData)
            end
        end, timer.real)
        return false
    end
    if tes3.mobilePlayer.underwater then
        tes3.messageBox("You cannot light the oil lamp underwater.")
        return false
    end
end)

local trackedItem
local lastHeldUpdate
local heldNodes = setmetatable({}, { __mode = "k" })

local function getFlameSwitch(node)
    return node and node:getObjectByName("SWITCH_FIRE")
end

local function setFlame(switch, branch)
    if not switch then return end
    for index, child in ipairs(switch.children) do
        if child.name == branch then
            switch.switchIndex = index - 1
            return
        end
    end
end

local function removePlacedLight(reference)
    local light = reference.light
    if light then reference:deleteDynamicLightAttachment(light.parent ~= nil) end
end

local function suppressUnlitPlacedLamp(reference)
    if not reference or reference.deleted or not reference.cell or not reference.sceneNode
        or not OilLampRecords.isOilLamp(reference.baseObject) or reference.data.isLit then return end
    removePlacedLight(reference)
    setFlame(getFlameSwitch(reference.sceneNode), "UNLIT")
end

local function updateHeldVisuals(reference, item, pottery)
    if not reference then return end
    local manager = reference.bodyPartManager
    local switch
    if manager then
        local part = manager:getActiveBodyPartForItem(item)
        switch = part and getFlameSwitch(part.node)
        if not switch then
            local attachment = manager.attachNodes[tes3.bodyPartAttachment.leftHand + 1]
            switch = attachment and getFlameSwitch(attachment.node)
        end
    end
    switch = switch or getFlameSwitch(reference.sceneNode)
    if not switch or heldNodes[switch] then return end
    setFlame(switch, "LIT")
    if pottery and switch.parent then
        local body = switch.parent:getObjectByName("POTTERY_BODY")
        if body then FiredPottery.applyDecals(body, pottery, item) end
    end
    heldNodes[switch] = true
end

local function updateHeldLamp()
    local mobile = tes3.mobilePlayer
    local slot = mobile and mobile.torchSlot
    local itemData = slot and OilLampRecords.isOilLamp(slot.object) and slot.itemData or nil
    if trackedItem ~= itemData then
        trackedItem = itemData
        lastHeldUpdate = nil
        heldNodes = setmetatable({}, { __mode = "k" })
    end
    if not itemData then return end
    if not hasFuel(itemData) or mobile.underwater then
        mobile:unequip{ item = slot.object, itemData = itemData }
        return
    end
    local now = tes3.getSimulationTimestamp()
    if lastHeldUpdate and now > lastHeldUpdate then
        local consumed = (now - lastHeldUpdate) * OilLampRecords.fuel.burnMultiplier
        local data = itemData.data
        data.fuelLevel = math.max(0, data.fuelLevel - consumed)
        if data.fuelLevel == 0 then
            mobile:unequip{ item = slot.object, itemData = itemData }
            tes3.messageBox("The oil lamp has run out of fuel.")
            return
        end
    end
    lastHeldUpdate = now
    updateHeldVisuals(tes3.player, slot.object, itemData.data.Ashfall_FiredPottery)
    updateHeldVisuals(mobile.firstPersonReference, slot.object, itemData.data.Ashfall_FiredPottery)
end

event.register("simulate", updateHeldLamp)
event.register("equipped", function(e)
    if e.reference == tes3.player and OilLampRecords.isOilLamp(e.item) then
        timer.delayOneFrame(updateHeldLamp, timer.real)
    end
end)
event.register("loaded", function()
    pendingEquip = nil
    trackedItem = nil
    lastHeldUpdate = nil
    heldNodes = setmetatable({}, { __mode = "k" })
    for _, cell in pairs(tes3.getActiveCells()) do
        for reference in cell:iterateReferences(tes3.objectType.light) do
            suppressUnlitPlacedLamp(reference)
        end
    end
end)

event.register("referenceActivated", function(e)
    suppressUnlitPlacedLamp(e.reference)
end)

event.register("referenceSceneNodeCreated", function(e)
    if not OilLampRecords.isOilLamp(e.reference.baseObject) then return end
    local handle = tes3.makeSafeObjectHandle(e.reference)
    -- Native light setup can finish after the scene-node callback.
    timer.delayOneFrame(function()
        if handle:valid() then suppressUnlitPlacedLamp(handle:getObject()) end
    end, timer.real)
end)

event.register("itemDropped", function(e)
    local reference = e.reference
    if not OilLampRecords.isOilLamp(reference.baseObject) then return end
    reference.data.isLit = false
    reference.data.lastFuelUpdated = nil
    suppressUnlitPlacedLamp(reference)
end)

event.register("CraftingFramework:EndPlacement", function(e)
    local reference = e.reference
    if not reference or reference.deleted or not reference.sceneNode
        or not OilLampRecords.isOilLamp(reference.baseObject) then return end

    -- The Positioner restores the base mesh and adds a native light.
    removePlacedLight(reference)
    event.trigger("Ashfall:UpdateAttachNodes", { reference = reference })

    local pottery = reference.data.Ashfall_FiredPottery
    if pottery then FiredPottery.applyDecals(reference.sceneNode, pottery, reference.baseObject) end
end)

event.register("uiObjectTooltip", function(e)
    if not OilLampRecords.isOilLamp(e.object) then return end
    local holder = e.reference or e.itemData
    local data = holder and holder.data
    local fuel = data and data.fuelLevel or 0
    local slot = tes3.mobilePlayer and tes3.mobilePlayer.torchSlot
    local equipped = not e.reference and e.itemData and slot and slot.itemData == e.itemData
    local status = (equipped or data and data.isLit) and "Lit" or "Unlit"
    common.helper.addLabelToTooltip(e.tooltip, string.format("%s (%d%% fuel)", status, math.floor(100 * fuel / fuelCapacity + 0.5)))
end)

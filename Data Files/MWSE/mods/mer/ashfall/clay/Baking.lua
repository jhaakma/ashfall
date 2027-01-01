local common = require("mer.ashfall.common.common")
local config = require("mer.ashfall.clay.config").baking
local Campfire = require("mer.ashfall.camping.campfire.Campfire")
local FuelModel = require("mer.ashfall.camping.FuelModel")
local HeatCurve = require("mer.ashfall.heat.HeatCurve")
local PotteryHeat = require("mer.ashfall.heat.PotteryHeat")
local LiquidContainer = require("mer.ashfall.liquid.LiquidContainer")
local CraftingFramework = require("CraftingFramework")
local Ingredients = require("mer.ashfall.clay.Ingredients")
local ShapingAnimation = require("mer.ashfall.clay.ShapingAnimation")

local Baking = {}
local logger = common.createLogger("Baking")

local function has(item, count)
    return Ingredients.getCount(item) >= count
end

local pickups = setmetatable({}, { __mode = "k" })
local pendingMix, pendingVessel
local lastAim, lastHandle, lastMilling

local function pickUpFlour(handle)
    if not handle:valid() then return end
    local ref = handle:getObject()
    local pending = pickups
    if pending[ref] or pendingMix or ref.deleted or ref.disabled then return end
    pending[ref] = true
    common.helper.pickUpToInventory(ref, true, function() return pickups == pending end)
    -- Keep duplicate requests blocked through the native pickup frame.
    timer.frame.delayOneFrame(function()
        timer.frame.delayOneFrame(function() pending[ref] = nil end)
    end)
end

local function outlet(quern)
    return quern.sceneNode and quern.sceneNode:getObjectByName("ASHFALL_FLOUR_OUTPUT")
end

local function reservoirPile(quern, position)
    local output = quern.data.flourOutput
    local handle = quern.tempData.flourOutput
    local known = handle and handle:valid() and handle:getObject()
    local previous = output and output.x and tes3vector3.new(output.x, output.y, output.z)
    local recover = not handle and previous and position:distance(previous) < config.outletPositionTolerance
    local scale = output and output.scale or 1
    local found
    for ref in quern.cell:iterateReferences(tes3.objectType.miscItem, false) do
        if not ref.deleted and not ref.disabled and ref.baseObject.id:lower() == config.flour
            and position:distance(ref.position) < config.outletPositionTolerance then
            -- Dynamic references can all have form ID zero. Never count a stack
            -- as our output unless we know it or can recover its exact signature.
            local isOwn = math.abs(ref.scale - scale) < config.outletScaleTolerance and (ref == known
                or (recover and ref.stackSize == output.count))
            if found or not isOwn or pickups[ref] then return nil, true end
            found = ref
        end
    end
    return found
end

local function millFlour(quern)
    local node = outlet(quern)
    if not node or not quern.cell then return end
    local position = node.worldTransform.translation
    local pile, blocked = reservoirPile(quern, position)
    if blocked then
        tes3.messageBox("Clear the flour from the quern outlet before milling again.")
        return
    end
    local count = pile and pile.stackSize or 0
    local previousScale = pile and pile.scale
    if count >= 2147483647 then return end
    local grain = Ingredients.withdraw(config.grain, config.grainPerFlour)
    if not grain then
        tes3.messageBox("You need %d available Wickwheat to finish milling.", config.grainPerFlour)
        return
    end
    local ok, failure = pcall(function()
        if not pile then
            pile = assert(tes3.createReference{
                object = config.flour, cell = quern.cell, position = position,
                orientation = quern.orientation, scale = 1,
            }, "Could not place flour")
        end
        quern.tempData.flourOutput = tes3.makeSafeObjectHandle(pile)
        if count > 0 then
            pile.stackSize = count + 1
            if pile.scale ~= 1 then pile.scale = 1 end
        end
        quern.data.flourOutput = {
            x = position.x, y = position.y, z = position.z, scale = 1, count = count + 1,
        }
    end)
    if not ok then
        if pile and not pile.deleted then
            if count == 0 then
                pile:delete()
            else
                pile.stackSize = count
                if pile.scale ~= previousScale then pile.scale = previousScale end
            end
        end
        Ingredients.refund(grain)
        error(failure)
    end
end

local finishMilling

local function blockMillingSave()
    return false
end

local function spinQuern(handle)
    local reference = handle:getObject()
    local player, previousControls, completion
    local marker, preview, crest
    local finish, invalidated
    local function growFlour()
        if not completion then return end
        if not handle:valid() or reference.disabled or outlet(reference) ~= marker then
            finish()
            return
        end
        local progress = math.min(1, math.max(0, 1 - completion.timeLeft / config.quernSpinDuration))
        -- On repeat grinds a smaller deposit settles into the existing pile.
        -- Never resize the physical stack or change its count during the spin.
        if crest then
            preview.scale = (0.01 + 0.47 * math.sin(math.pi * progress)) / marker.worldTransform.scale
        else
            preview.scale = math.max(0.01, progress) / marker.worldTransform.scale
        end
        preview:update()
    end
    finish = function()
        if finishMilling ~= finish then return end
        finishMilling = nil
        event.unregister("objectInvalidated", invalidated)
        event.unregister("load", finish)
        event.unregister("simulate", growFlour)
        if completion then completion:cancel() end
        if previousControls then
            event.unregister("save", blockMillingSave)
            if tes3.mobilePlayer == player then
                for field, disabled in pairs(previousControls) do
                    player[field] = disabled
                end
            end
        end
        if preview and preview.parent == marker then
            marker:detachChild(preview)
            marker:update()
            marker:updateEffects()
        end
    end
    invalidated = function(e)
        if e.object == reference then finish() end
    end
    finishMilling = finish
    event.register("objectInvalidated", invalidated)
    event.register("load", finish)

    -- Like the pottery wheel, start the animation on the next simulation frame.
    timer.delayOneFrame(function()
        if finishMilling ~= finish then return end
        player = tes3.mobilePlayer
        if not handle:valid() or reference.disabled or not player or player.controlsDisabled then
            finish()
            return
        end
        previousControls = {
            controlsDisabled = player.controlsDisabled,
            jumpingDisabled = player.jumpingDisabled,
            attackDisabled = player.attackDisabled,
            magicDisabled = player.magicDisabled,
            mouseLookDisabled = player.mouseLookDisabled,
        }
        local ok, err = pcall(function()
            event.register("save", blockMillingSave)
            common.helper.disableControls()
            player.mouseLookDisabled = previousControls.mouseLookDisabled
            marker = outlet(reference)
            if not marker then return finish() end
            local flour = tes3.getObject(config.flour)
            local mesh = tes3.loadMesh(flour.mesh)
            -- Attach just the visible shape, excluding the water drop receiver.
            preview = mesh:getObjectByName("Flour"):clone()
            local markerScale = marker.worldTransform.scale
            preview.name, preview.scale = "Ashfall_FlourPreview", 0.01 / markerScale
            local existing = reservoirPile(reference, marker.worldTransform.translation)
            if existing then
                crest = flour.boundingBox.max.z * 0.9 * existing.scale / markerScale
                preview.translation = tes3vector3.new(0, 0, crest)
            end
            marker:attachChild(preview)
            marker:update()
            marker:updateEffects()
            event.register("simulate", growFlour)
            tes3.playAnimation{
                reference = reference,
                group = tes3.animationGroup.idle2,
                loopCount = 0,
                startFlag = tes3.animationStartFlag.immediate,
            }
            if finishMilling ~= finish then return end
            tes3.playSound{ reference = reference, sound = config.quernSound }
            if finishMilling ~= finish then return end
            completion = timer.start{
                type = timer.simulate,
                duration = config.quernSpinDuration,
                callback = function()
                    if finishMilling ~= finish then return end
                    completion = nil
                    local completed, failure = pcall(function()
                        if not handle:valid() or reference.disabled or tes3.mobilePlayer ~= player then return end
                        millFlour(reference)
                    end)
                    finish()
                    if not completed then logger:error("Could not finish milling: %s", failure) end
                end,
            }
        end)
        if not ok then
            finish()
            logger:error("Could not start the quern: %s", err)
        end
    end)
end

local function mill(handle)
    local player = tes3.mobilePlayer
    if finishMilling then
        tes3.messageBox("The quern is already turning.")
        return
    end
    if not player or player.controlsDisabled or not handle:valid() or not outlet(handle:getObject()) then
        tes3.messageBox("You cannot turn the quern right now.")
        return
    end
    if not has(config.grain, config.grainPerFlour) then
        tes3.messageBox("You need %d Wickwheat to mill flour.", config.grainPerFlour)
        return
    end
    spinQuern(handle)
end

function Baking.canMixDough(liquid)
    return liquid and liquid:getLiquidType() == "clean" and liquid.waterAmount >= config.waterPerLoaf
end

local function findWater(selected)
    for _, stack in pairs(tes3.player.object.inventory) do
        for _, data in pairs(stack.variables or {}) do
            if not selected or data == selected then
                local liquid = LiquidContainer.createFromInventory(stack.object, data)
                if Baking.canMixDough(liquid) then return liquid, data, stack.object.name end
            end
        end
    end
end

local function findDoughWater()
    local _, selected, name = findWater()
    if selected then return function() return findWater(selected) end, name end

    for _, row in ipairs(Ingredients.getStored()) do
        for _, data in ipairs(row.itemDatas or {}) do
            local water = LiquidContainer.createFromInventory(row.item, data)
            if Baking.canMixDough(water) then
                local source = tes3.makeSafeObjectHandle(row.storedIn)
                local function storedWater()
                    if not source:valid() then return end
                    for _, current in ipairs(Ingredients.getStored(true)) do
                        if current.storedIn == source:getObject() and current.item == row.item then
                            for _, instance in ipairs(current.itemDatas or {}) do
                                if instance == data then return LiquidContainer.createFromInventory(current.item, instance) end
                            end
                        end
                    end
                end
                return storedWater, row.item.name
            end
        end
    end
end

-- Both ref.data and ref.tempData allocate item data. Keep the visuals and
-- the first heat sample on the active reference manager so fresh dough stacks.
local doughRefs = CraftingFramework.ReferenceManager:new{
    requirements = function(_, ref) return ref.baseObject.id:lower() == config.dough end,
}

local function stateFor(ref)
    -- itemDropped can precede referenceActivated.
    if not doughRefs.references[ref] then doughRefs:addReference(ref) end
    return doughRefs.references[ref]
end

local function savedBatch(ref)
    local itemData = ref.itemData
    return itemData and itemData.data.Ashfall_Baking
end

-- The first vertex of the growth track gives the loaf's three scale factors.
-- Always deform from the game's original bread, never from the previous pose.
local function shapeLoaf(state, loaf, scale)
    local bread = tes3.getObject(config.bread)
    local model = bread and tes3.loadMesh(bread.mesh)
    local source = model and model.children[1]
    if not source or not source.data or not source.data.normals then return end
    local data = state.breadGeometry
    if not data or data ~= loaf.data then
        data = source.data:copy{ colors = false }
        state.breadGeometry = data
        loaf.data = data
    end
    local offset = source.translation
    local base = bread.boundingBox.min.z
    local vertices, normals = data.vertices, data.normals
    local original, directions = source.data.vertices, source.data.normals
    for i = 1, data.vertexCount do
        local p, v = original[i], vertices[i]
        v.x = (p.x + offset.x) * scale.x
        v.y = (p.y + offset.y) * scale.y
        v.z = (p.z + offset.z - base) * scale.z
        local n, out = directions[i], normals[i]
        out.x, out.y, out.z = n.x / scale.x, n.y / scale.y, n.z / scale.z
        out:normalize()
    end
    data:updateModelBound()
    data:markAsChanged()
end

local function showBatch(ref)
    local loaf = ref.sceneNode and ref.sceneNode:getObjectByName("Loaf Dough")
    local growth = ref.sceneNode and ref.sceneNode:getObjectByName("Bread Growth")
    local rise = growth and growth.controller
    local crust = loaf and loaf.materialProperty and loaf.materialProperty.controller
    if not rise or not crust then return end
    -- Both tracks start at zero and have zero frequency in the NIF. Phase
    -- selects the pose without letting the engine clock advance either track.
    local state = stateFor(ref)
    local batch = savedBatch(ref)
    local time = (batch and batch.progress or 0) * rise.highKeyFrame
    rise.phase, crust.phase = time, time
    growth:update{ time = time, controllers = true }
    local scale = growth.data.vertices[1]
    if not state.breadGeometry or state.breadGeometry ~= loaf.data then
        shapeLoaf(state, loaf, scale)
    end
    -- The engine evaluates morphs just before drawing, not during update().
    -- Length increases throughout this track. Wait for the first rendered change.
    state.pendingRise = time > 0 and (state.pendingRise or scale.x) or nil
    loaf:update{ time = time, controllers = true }
end

function doughRefs:onActivated(ref)
    -- Discard only the old visual cache and zero-progress marker. Native
    -- stacking still decides whether ownership or other item data is needed.
    local itemData = ref.itemData
    if itemData then
        local cache = itemData.tempData
        if cache.breadGeometry then
            cache.breadGeometry, cache.pendingRise = nil, nil
        end
        local batch = itemData.data.Ashfall_Baking
        if batch and batch.progress == 0 then
            local known = true
            for key in pairs(batch) do
                if key ~= "progress" and key ~= "snapshot" then known = false end
            end
            if known then itemData.data.Ashfall_Baking = nil end
        end
    end
    showBatch(ref)
end

local function applyRise(ref, state)
    local before = state.pendingRise
    if not before then return end
    local growth = ref.sceneNode:getObjectByName("Bread Growth")
    local scale = growth and growth.data.vertices[1]
    if not scale or scale.x == before then return end
    state.pendingRise = nil
    local loaf = ref.sceneNode:getObjectByName("Loaf Dough")
    if loaf then
        shapeLoaf(state, loaf, scale)
        loaf:update()
    end
end

event.register("simulate", function()
    doughRefs:iterateReferences(applyRise)
end)

-- Use the grill's ground ray. Only the slab is a cooking surface on this oven.
local function ovenFor(dough)
    local hit = common.helper.getGroundBelowRef{
        ref = dough, maxDistance = config.oven.bakingProbeDistance, accurateSkinned = false,
    }
    local oven = hit and hit.reference
    if not oven or oven.baseObject.id:lower() ~= config.oven.id or not oven.sceneNode then return end
    -- Both the visible slab and its collision surface are at the same height.
    local inverse, valid = oven.sceneNode.worldTransform:invert()
    if valid and math.abs((inverse * hit.intersection).z - config.oven.bakingSurfaceZ) < config.oven.bakingSurfaceTolerance then
        return oven
    end
end

-- Only a continuous interval inside the same oven can bake a loaf. Fuel is
-- charged by the shared controller, which may run before or after a wait.
local function advance(ref, state)
    local batch = savedBatch(ref)
    if batch and batch.progress >= 1 then return end
    local oven = ovenFor(ref)
    if not oven then
        state.snapshot = nil
        if batch then batch.snapshot = nil end
        return
    end
    local previous = batch and batch.snapshot or state.snapshot
    local current = PotteryHeat.snapshotContact(oven)
    -- RestFinished can precede the fuel timer. Project the pending burn into
    -- the next interval's snapshot only. The timer owns the oven's fuel.
    local lastDrain = oven.data.lastFuelUpdated
    if current.isLit and lastDrain and lastDrain < current.timestamp then
        local pending = FuelModel.burnOverHours(FuelModel.snapshot(oven, lastDrain), current.timestamp - lastDrain)
        current.fuelLevel = math.max(0, current.fuelLevel - pending)
        current.isLit = current.fuelLevel > 0
    end
    if batch then batch.snapshot = current else state.snapshot = current end
    if not previous or previous.sourceKey ~= current.sourceKey then return end
    local stop = math.min(current.timestamp, current.extinguishedAt or current.timestamp)
    local elapsed = stop - previous.timestamp
    if elapsed <= 0 or not previous.isLit then return end
    local minimum = Campfire.STAGES.cooking.minTemp
    if HeatCurve.heatAt(previous, elapsed) < minimum then
        elapsed = math.min(elapsed, HeatCurve.hoursAbove(previous, minimum))
    end
    if elapsed <= 0 then return end
    local starting = not batch
    if starting then
        batch = { progress = 0, snapshot = current }
        state.snapshot = nil
        ref.data.Ashfall_Baking = batch
    end
    batch.progress = math.min(1, batch.progress + elapsed / config.hoursPerLoaf)
    if batch.progress >= 1 then batch.snapshot = nil end
    if starting then
        tes3.messageBox("%s begins to bake.", ref.object.name)
        tes3.playSound{ sound = "potion fail", pitch = 0.8, reference = ref }
    end
    showBatch(ref)
end

local function copyOwner(ref, replacement)
    local owner, requirement = tes3.getOwner{ reference = ref }
    if owner then
        tes3.setOwner{
            reference = replacement, owner = owner,
            requiredRank = type(requirement) == "number" and requirement or nil,
            requiredGlobal = type(requirement) ~= "number" and requirement or nil,
        }
    end
end

-- Create first, as with fired pottery. A failed replacement leaves the finished
-- portion in place for the next update, including ready dough from older saves.
local function finish(ref, state)
    local bread = tes3.getObject(config.bread)
    if not bread then return end
    local loaf
    state.replacingDough = true
    local ok, err = pcall(function()
        -- Dough rests on its origin. Bread's pivot is above its base.
        local pivot = tes3vector3.new(0, 0, -bread.boundingBox.min.z)
        loaf = tes3.createReference{
            object = bread, cell = ref.cell, scale = ref.scale,
            position = ref.sceneNode.worldTransform * pivot,
            orientation = ref.orientation:copy(),
        }
        if not loaf or loaf.deleted then return end
        copyOwner(ref, loaf)
        ref:delete()
    end)
    if not ref.deleted then
        if loaf and not loaf.deleted then loaf:delete() end
        state.replacingDough = nil
    elseif loaf and not loaf.deleted then
        tes3.playSound{ sound = "potion fail", pitch = 0.7, reference = loaf }
        tes3.messageBox("%s is fully baked", loaf.object.name)
    end
    if not ok then logger:error("Could not replace dough with bread: %s", err) end
end

function Baking.update(ref)
    if ref.deleted or ref.disabled or not ref.sceneNode or common.helper.getStackCount(ref) ~= 1 then return end
    local state = stateFor(ref)
    if state.replacingDough then return true end
    advance(ref, state)
    local batch = savedBatch(ref)
    if batch and batch.progress >= 1 then
        finish(ref, state)
        return true
    end
    if tes3.getPlayerTarget() == ref then tes3ui.refreshTooltip() end
end

function Baking.updateAll()
    doughRefs:iterateReferences(Baking.update)
end

local updateTimer
function Baking.onLoaded()
    pendingMix = nil
    pendingVessel = nil
    lastAim = nil
    pickups = setmetatable({}, { __mode = "k" })
    if updateTimer then updateTimer:cancel() end
    updateTimer = timer.start{
        type = timer.simulate, duration = 0.25, iterations = -1, callback = Baking.updateAll,
    }
end

local function mix(flour, water)
    -- The pour sound already played when the morph started.
    water:setPlaySound(false)
    local before, dough = water.waterAmount
    local ok, err = pcall(function()
        dough = tes3.createReference{
            object = config.dough, cell = flour.cell, scale = 1,
            position = flour.position:copy(), orientation = flour.orientation:copy(),
        }
        if not dough or dough.deleted then return end
        copyOwner(flour, dough)
        if water:reduce(config.waterPerLoaf) == config.waterPerLoaf then flour:delete() end
    end)
    if not flour.deleted then
        if dough and not dough.deleted then dough:delete() end
        if water.waterAmount < before then water:increase(before - water.waterAmount) end
    elseif dough and not dough.deleted then
        tes3.messageBox("You successfully create Bread Dough")
    end
    if not ok then logger:error("Could not prepare dough: %s", err) end
end

local function canReturnVessel(ref)
    local inventory = tes3ui.menuMode() and tes3ui.findMenu("MenuInventory")
    return inventory and inventory.visible and not tes3ui.getCursorTile()
        and not ref.deleted and not ref.disabled and not LiquidContainer.isPickupBlockedByWater(ref)
end

-- itemDropped arrives after the engine has already made a new world reference.
-- Hold the exact jug instance across that transition, not its former location.
local function onReservedVesselDropped(ref)
    local vessel = pendingVessel
    if not vessel or ref.baseObject ~= vessel.object or ref.itemData ~= vessel.itemData then return false end
    if vessel.redropped and vessel.redropped:valid() and vessel.redropped:getObject() == ref then return true end

    local handle = tes3.makeSafeObjectHandle(ref)
    vessel.redropped = handle
    common.helper.pickUp(ref, false, function(target)
        return pendingVessel == vessel and vessel.redropped == handle and target.itemData == vessel.itemData
            and canReturnVessel(target)
    end)
    return true
end

event.register("Ashfall:BeforeDropDispatch", function(e)
    if not e.handled then e.handled = onReservedVesselDropped(e.reference) end
end)

-- Just Drop It places the vessel at its support before our itemDropped handler.
local function flourUnder(vessel)
    if not vessel.sceneNode or vessel.disabled or vessel.deleted then return end
    local hit = common.helper.getGroundBelowRef{
        ref = vessel, rootHeight = vessel.object.boundingBox.min.z + 1,
        maxDistance = 2 * vessel.scale, accurateSkinned = false,
    }
    local ref = hit and hit.reference
    if ref and ref.baseObject.id:lower() == config.flour then return ref end
end

local function prepare(handle, getWater, cursorHit)
    if pendingMix or not handle:valid() then return end
    local function check()
        if pendingMix ~= handle or not handle:valid() then return end
        local flour = handle:getObject()
        if pickups[flour] or flour.deleted or flour.disabled or not flour.sceneNode
            or common.helper.getStackCount(flour) ~= 1 then return end
        local water = getWater(flour)
        if Baking.canMixDough(water) then return flour, water end
    end
    pendingMix = handle
    local function startMix()
        if pendingMix ~= handle then return end
        local flour, water = check()
        local flourMesh = flour and flour.sceneNode:getObjectByName("Flour")
        if not flourMesh or tes3.mobilePlayer.controlsDisabled then
            pendingMix = nil
            return
        end
        if cursorHit then
            local vessel = { itemData = water.reference.itemData, object = water.reference.baseObject }
            if not vessel.itemData then pendingMix = nil return end
            pendingVessel = vessel
            common.helper.pickUp(water.reference, false, function(ref)
                return pendingVessel == vessel and ref.itemData == vessel.itemData and canReturnVessel(ref)
            end)
            getWater = function()
                local carried = findWater(vessel.itemData)
                if carried then return carried end
                local handle = vessel.redropped
                if not handle or not handle:valid() then return end
                local ref = handle:getObject()
                if not ref.deleted and not ref.disabled and ref.sceneNode and ref.itemData == vessel.itemData
                    and common.helper.getStackCount(ref) == 1 then
                    return LiquidContainer.createFromReference(ref)
                end
            end
        end
        local function finishMix(success)
            if pendingMix ~= handle then return end
            local currentFlour, currentWater
            if success then currentFlour, currentWater = check() end
            pendingVessel = nil
            if currentFlour then mix(currentFlour, currentWater) end
            pendingMix = nil
        end
        -- Inventory drops already paused the world. Keep the inventory open
        -- and advance the visible flour morph in real time behind the menu.
        local started = ShapingAnimation.play{
            reference = flour,
            source = flourMesh,
            path = config.mixAnimationMesh,
            duration = config.mixSeconds,
            preserveControls = cursorHit,
            onFinish = finishMix,
        }
        if started then
            water:playSound()
        else
            finishMix(false)
        end
    end
    if cursorHit then
        startMix()
    else
        timer.delayOneFrame(startMix, timer.simulate)
    end
end

local splitFlour = "Place one portion of flour at a time to make dough."

local function openFlour(ref)
    local handle = tes3.makeSafeObjectHandle(ref)
    local single = common.helper.getStackCount(ref) == 1
    local getWater, name = findDoughWater()
    local source = name and (" from " .. name) or " from one available vessel"
    tes3ui.showMessageMenu{
        message = single and string.format("Mix the flour with %d clean water%s?", config.waterPerLoaf, source) or splitFlour,
        buttons = {
            {
                text = "Make Dough",
                enableRequirements = function() return single and getWater ~= nil and Baking.canMixDough(getWater()) or false end,
                callback = function() if getWater then prepare(handle, getWater) end end,
            },
            {
                text = "Pick Up",
                callback = function()
                    -- Like Work Clay, wait for the world to resume before the
                    -- shared pickup helper queues the native activation.
                    timer.delayOneFrame(function() pickUpFlour(handle) end)
                end,
            },
        },
        cancels = true,
    }
end

local function millingActionText()
    return string.format("Mill Flour (%d/%d Wickwheat)", config.grainPerFlour, Ingredients.getCount(config.grain))
end

function Baking.openQuern(ref)
    if finishMilling then return end
    local handle = tes3.makeSafeObjectHandle(ref)
    local buttons = {
        {
            text = millingActionText(),
            enableRequirements = function()
                return handle:valid() and outlet(handle:getObject()) ~= nil and has(config.grain, config.grainPerFlour)
            end,
            callback = function() mill(handle) end,
        },
    }
    if ref.data.materialsUsed then
        table.insert(buttons, {
            text = "Disassemble",
            callback = function()
                if handle:valid() then
                    CraftingFramework.Craftable.getPlacedCraftable(config.quern):destroy(handle:getObject())
                end
            end,
        })
    end
    tes3ui.showMessageMenu{
        header = "Quern",
        buttons = buttons, cancels = true,
    }
end

local function hitQuernHandle(hit, ref)
    if not hit or hit.reference ~= ref then return false end
    local node = hit.object
    while node do
        if node.name == "Wooden peg" then return true end
        node = node.parent
    end
    return false
end

local function lookingAtHandle(ref)
    return hitQuernHandle(CraftingFramework.StaticActivator.getLookingAt(), ref)
end

function Baking.onQuernIndicator(e)
    local ref = e.reference
    if not ref or ref.baseObject.id:lower() ~= config.quern or tes3ui.menuMode() then
        lastAim = nil
        return
    end
    local handle = hitQuernHandle(e.rayResult, ref)
    local milling = finishMilling ~= nil
    if ref == lastAim and (handle ~= lastHandle or milling ~= lastMilling) then
        tes3ui.refreshTooltip()
    end
    lastAim, lastHandle, lastMilling = ref, handle, milling
end

function Baking.activateQuern(ref)
    if lookingAtHandle(ref) then
        mill(tes3.makeSafeObjectHandle(ref))
    else
        Baking.openQuern(ref)
    end
end

function Baking.onActivate(e)
    if e.activator ~= tes3.player or e.target.deleted or tes3ui.menuMode() then return end
    local ref = e.target
    local id = ref.baseObject.id:lower()
    if id == config.flour then
        if not pendingMix and not pickups[ref] and not ref.disabled then openFlour(ref) end
        return false
    end
    if id == config.quern then
        Baking.activateQuern(ref)
        return false
    end
    if id ~= config.dough or common.helper.getStackCount(ref) ~= 1 then return end
    if Baking.update(ref) then return false end
    local batch = savedBatch(ref)
    stateFor(ref).snapshot = nil
    -- Native pickup carries progress into inventory, never the oven clock.
    if batch then batch.snapshot = nil end
end

function Baking.dropOnFlour(flour, ref, cursorHit)
    -- Inventory placement can displace the jug from the selected pile.
    -- Only drops without a live cursor hit need a physical support check.
    if not cursorHit and flourUnder(ref) ~= flour then return end
    if common.helper.getStackCount(flour) ~= 1 then
        tes3.messageBox(splitFlour)
        return
    end
    local vessel = tes3.makeSafeObjectHandle(ref)
    prepare(tes3.makeSafeObjectHandle(flour), function(target)
        if not vessel:valid() then return end
        local bottle = vessel:getObject()
        if bottle.deleted or bottle.disabled or not bottle.sceneNode then return end
        if common.helper.getStackCount(bottle) == 1 and (cursorHit or flourUnder(bottle) == target) then
            return LiquidContainer.createFromReference(bottle)
        end
    end, cursorHit)
end

function Baking.onDropped(e)
    local ref = e.reference
    if not ref or ref.deleted or ref.baseObject.id:lower() ~= config.dough then return end
    local count = common.helper.getStackCount(ref)
    if count > 1 then
        if ref.disabled or not ref.sceneNode or not ovenFor(ref) then return end
        -- As on a grill, keep the original reference and its item data on the slab.
        local returned = tes3.addItem{ reference = tes3.player, item = config.dough, count = count - 1, playSound = false }
        if returned <= 0 then return end
        common.helper.reduceReferenceStack(ref, returned)
        event.trigger("Ashfall:registerReference", { reference = ref })
        tes3ui.forcePlayerInventoryUpdate()
        if returned < count - 1 then return end
    end
    stateFor(ref).snapshot = nil
    local batch = savedBatch(ref)
    if batch then
        batch.snapshot = nil
        showBatch(ref)
    end
    Baking.update(ref)
end

function Baking.onTooltip(e)
    if not e.object then return end
    local id = e.object.id:lower()
    if id == config.quern and e.reference then
        if finishMilling then
            common.helper.addLabelToTooltip(e.tooltip, "Milling flour...")
        elseif lookingAtHandle(e.reference) then
            common.helper.addLabelToTooltip(e.tooltip, millingActionText())
        end
        return
    end
    if id == config.flour then
        common.helper.addLabelToTooltip(e.tooltip, string.format(
            "Place one portion, then activate it or drop a vessel with %d clean water onto it.", config.waterPerLoaf))
        return
    end
    if id ~= config.dough then return end
    local holder = e.reference and e.reference.itemData or e.itemData
    local batch = holder and holder.data and holder.data.Ashfall_Baking
    local state = e.reference and doughRefs.references[e.reference]
    local snapshot = e.reference and batch and batch.snapshot or state and state.snapshot
    local percent = math.floor((batch and batch.progress or 0) * 100)
    local label = "Can be baked by placing in a clay oven"
    if percent >= 100 then
        label = e.reference and "Bread is ready." or "Place the finished loaf in the world."
    elseif snapshot then
        if not snapshot.isLit then
            label = string.format("Baking paused at %d%% (oven unlit)", percent)
        elseif HeatCurve.heatAt(snapshot, 0) < Campfire.STAGES.cooking.minTemp then
            label = string.format("Baking paused at %d%% (oven too cool)", percent)
        else
            label = string.format("Baking: %d%%", percent)
        end
    elseif percent > 0 then
        label = string.format("Baking paused at %d%%. Return to the oven slab.", percent)
    end
    common.helper.addLabelToTooltip(e.tooltip, label)
end

return Baking

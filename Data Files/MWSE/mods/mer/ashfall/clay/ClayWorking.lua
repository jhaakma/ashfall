local common = require("mer.ashfall.common.common")
local logger = common.createLogger("ClayTemper")
local RawClay = require("mer.ashfall.clay.RawClay")
local Ingredients = require("mer.ashfall.clay.Ingredients")
local PotteryRecipe = require("mer.ashfall.clay.PotteryRecipe")
local UnfiredPottery = require("mer.ashfall.clay.UnfiredPottery")
local Temper = require("mer.ashfall.clay.Temper")
local MortarAndPestle = require("mer.ashfall.clay.MortarAndPestle")
local ShapingMenu = require("mer.ashfall.clay.ShapingMenu")
local ShapingAnimation = require("mer.ashfall.clay.ShapingAnimation")
local DampVisuals = require("mer.ashfall.clay.Dampness.DampVisuals")
local Decals = require("mer.ashfall.clay.Visuals.PotteryDecals")

---@class Ashfall.Clay.TemperData
---@field id string The object ID of the ingredient used as temper
---@field name string The name of the temper
---@field description string The description of the temper


---Class for managing the clayworking menu
---triggered by equipping raw clay
---@class Ashfall.Clay.ClayWorking
local ClayWorking    = {
    ---@type table<string, boolean>
    animationActivatorIds = {},
    SHAPING_HOURS_PASSED = 0.1,
    SHAPING_SECONDS_TAKEN = 3,
}



function ClayWorking.getCraftMenuAnimationActivatorIds()
    return ClayWorking.animationActivatorIds
end


function ClayWorking.registerActivatorId(id)
    ClayWorking.animationActivatorIds[id:lower()] = true
    logger:debug("Registered clay working activator id: %s", id)
end

local function updatePreviewTemper(mesh, tempered)
    local decal = Decals.get("temper")
    if not decal then return end
    if tempered then decal:applyDecal(mesh) else decal:removeDecal(mesh) end
end

---Run the hand-shaping action and award practice after a shape is created.
function ClayWorking.shapeByHand(reference, recipe, createShape, options)
    if reference.deleted or not recipe or recipe.craftingMethod ~= "hand" or not recipe:canCraft() then return false end
    local handle = tes3.makeSafeObjectHandle(reference)
    local function create()
        if handle:valid() and not reference.deleted and createShape(reference) then
            common.skills.pottery:exercise(recipe.difficulty)
            return true
        end
    end
    -- Recipes registered by other mods can still omit a hand animation.
    if not recipe.animationMesh then
        tes3.playSound{ reference = reference, sound = "corpDRAG" }
        common.helper.fadeTimeOut(ClayWorking.SHAPING_HOURS_PASSED, ClayWorking.SHAPING_SECONDS_TAKEN, nil, nil, create)
        return true
    end
    options = options or {}
    local started = ShapingAnimation.play{
        reference = reference,
        path = recipe.animationMesh,
        duration = ClayWorking.SHAPING_SECONDS_TAKEN,
        parent = options.parent,
        preview = options.preview,
        source = options.source,
        prepareMesh = function(mesh)
            DampVisuals.update(mesh, 1.0)
            if options.tempered then updatePreviewTemper(mesh, true) end
        end,
        onFinish = function(success, changedSave)
            if success then
                if create() then
                    local gameHour = tes3.findGlobal("gameHour")
                    gameHour.value = gameHour.value + ClayWorking.SHAPING_HOURS_PASSED
                end
            elseif options.onCancel then
                options.onCancel(changedSave)
            end
        end,
    }
    if started then tes3.playSound{ reference = reference, sound = "corpDRAG" } end
    return started
end

--Open the clay working menu
function ClayWorking.openCraftMenu(reference)
    local handle = tes3.makeSafeObjectHandle(reference)
    if not handle:valid() or reference.deleted or reference.disabled then return end
    local function getClaySupply(refresh)
        if not handle:valid() or reference.deleted or reference.disabled then return 0, false end
        local placed = common.helper.getStackCount(reference)
        local tempered = Temper.isTempered{ reference = reference } == true
        local group = tempered and "tempered" or "raw"
        local lots = RawClay.getPlayerClayLots(refresh, { carriedOnly = true, excludeReference = reference })
        return placed + lots[group .. "Count"], tempered, placed, lots[group]
    end
    local clayAmount, isTempered = getClaySupply(true)

    local preview
    local previewEvents = {}
    local function takePreview()
        local selected = preview
        if preview then
            preview = nil
            for name, callback in pairs(previewEvents) do event.unregister(name, callback) end
        end
        return selected
    end
    local function clearPreview()
        local selected = takePreview()
        if selected then
            ShapingAnimation.removePreview(selected, not handle:valid() or reference.sceneNode ~= selected.parent)
        end
    end
    previewEvents.load = clearPreview
    previewEvents.cellChanged = clearPreview
    previewEvents.objectInvalidated = function(e)
        if e.object == reference then clearPreview() end
    end
    previewEvents.referenceDeactivated = function(e)
        if e.reference == reference then clearPreview() end
    end
    local function setGroundPreview(recipe, tempered)
        tempered = tempered == true
        local scene = handle:valid() and not reference.deleted and not reference.disabled and reference.sceneNode
        local path = recipe and recipe.animationMesh
        if not path then
            clearPreview()
            return true
        end
        if not scene then
            clearPreview()
            return false
        end
        if not preview or preview.id ~= recipe.id or preview.parent ~= scene or preview.mesh.parent ~= scene then
            clearPreview()
            local ok, err = pcall(function()
                preview = ShapingAnimation.createPreview(path, true, scene.worldTransform.scale)
                preview.id, preview.tempered = recipe.id, false
                DampVisuals.update(preview.mesh, 1.0)
                ShapingAnimation.attachPreview(preview, scene, scene)
            end)
            if not ok then
                clearPreview()
                logger:error("Cannot preview %s: %s", recipe.id, err)
                return false
            end
            for name, callback in pairs(previewEvents) do event.register(name, callback) end
        end
        if preview.tempered ~= tempered then
            updatePreviewTemper(preview.mesh, tempered)
            preview.tempered = tempered
            scene:updateEffects()
        end
        return true
    end

    local recipes = PotteryRecipe.getAllRecipesByMethod("hand")
    for _, recipe in ipairs(PotteryRecipe.getAllRecipesByMethod("wheel")) do
        table.insert(recipes, recipe)
    end
    ShapingMenu:new{
        title = "Clay Working",
        clayId = RawClay.rawClayId,
        recipes = recipes,
        clayAmount = clayAmount,
        getClaySupply = getClaySupply,
        setGroundPreview = setGroundPreview,
        okayCallback = function(results)
            local recipe = PotteryRecipe.getRecipeByRawItemId(results.selectedShapeId)
            local available, selectedTemper = getClaySupply(true)
            if not recipe or recipe.craftingMethod ~= "hand" or recipe.clayAmount > available or not recipe:canCraft()
                or (results.tempered ~= nil and results.tempered ~= selectedTemper) then
                clearPreview()
                return
            end
            local previewTempered = selectedTemper or results.applyTemper == true
            if not setGroundPreview(recipe, previewTempered) then return end
            local selected = takePreview()
            local needed = recipe.clayAmount
            local started = ClayWorking.shapeByHand(reference, recipe, function(clay)
                local currentAmount, tempered, placed, carried = getClaySupply(true)
                if not recipe:canCraft() then return end
                if currentAmount < needed or tempered ~= selectedTemper then
                    tes3.messageBox("You no longer have enough matching clay.")
                    return
                end
                local applyTemper = results.applyTemper and not tempered
                if applyTemper and not MortarAndPestle.playerHasMortarAndPestle() then
                    tes3.messageBox("You need a mortar and pestle to add temper.")
                    return
                end
                local fromPlaced = math.min(needed, placed)
                local extra = needed - fromPlaced
                local carriedDebit = extra > 0 and Ingredients.take(carried, extra)
                if extra > 0 and not carriedDebit then
                    tes3.messageBox("You no longer have enough matching clay.")
                    return
                end
                local shards
                if applyTemper then
                    local consumed
                    consumed, shards = Temper.consume(needed)
                    if not consumed then
                        Ingredients.refund(carriedDebit)
                        tes3.messageBox("You no longer have enough broken pottery to add temper.")
                        return
                    end
                end
                local ok, pottery = pcall(UnfiredPottery.createPotteryRef, {
                    objectId = recipe.id,
                    cell = clay.cell,
                    position = clay.position,
                    orientation = clay.orientation,
                    tempered = tempered or applyTemper,
                })
                if not ok then logger:error("Could not finish shaping %s: %s", recipe.id, pottery) end
                if not ok or not pottery then
                    Ingredients.refund(shards)
                    Ingredients.refund(carriedDebit)
                    return
                end
                common.helper.reduceReferenceStack(clay, fromPlaced)
                if applyTemper then common.skills.pottery:exercise(2) end
                return pottery
            end, { preview = selected, source = reference.sceneNode, tempered = previewTempered })
            if not started then ShapingAnimation.removePreview(selected) end
        end,
        hasTemper = isTempered,
    }:show()
end

function ClayWorking.isClay(reference)
    if not reference then return false end
    return reference.object.id:lower() == RawClay.rawClayId:lower()
end

---On activate: Show message box with:
--- - Work Clay
--- - Pick Up
--- - Cancel
---@param e activateEventData
function ClayWorking.onActivate(e)
    if tes3ui.menuMode() then return end
    if common.helper.isModifierKeyPressed() then return end

    local clayRef = e.target
    if not ClayWorking.isClay(clayRef) then
        return
    end
    if not clayRef.supportsLuaData then
        return
    end

    tes3ui.showMessageMenu{
        message = "Clay Working",
        buttons = {
            {
                text = "Work Clay",
                callback = function()
                    timer.delayOneFrame(function()
                        ClayWorking.openCraftMenu(clayRef)
                    end)
                end,
            },
            {
                text = "Pick Up",
                callback = function()
                    timer.delayOneFrame(function()
                        common.helper.pickUpToInventory(clayRef, true)
                    end)
                end
            }
        },
        cancels = true
    }
    return false
end


function ClayWorking.initialise()
    event.register("activate", ClayWorking.onActivate)
end

return ClayWorking

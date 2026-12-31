local common = require("mer.ashfall.common.common")
local logger = common.createLogger("ClayTemper")
local RawClay = require("mer.ashfall.clay.RawClay")
local Ingredients = require("mer.ashfall.clay.Ingredients")
local PotteryRecipe = require("mer.ashfall.clay.PotteryRecipe")
local UnfiredPottery = require("mer.ashfall.clay.UnfiredPottery")
local Temper = require("mer.ashfall.clay.Temper")
local MortarAndPestle = require("mer.ashfall.clay.MortarAndPestle")
local ShapingMenu = require("mer.ashfall.clay.ShapingMenu")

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

---Run the hand-shaping action and award practice after a shape is created.
function ClayWorking.shapeByHand(reference, recipe, createShape)
    if reference.deleted or not recipe or recipe.craftingMethod ~= "hand" or not recipe:canCraft() then return false end
    local handle = tes3.makeSafeObjectHandle(reference)
    tes3.playSound{ reference = reference, sound = "corpDRAG" }
    common.helper.fadeTimeOut(ClayWorking.SHAPING_HOURS_PASSED,
        ClayWorking.SHAPING_SECONDS_TAKEN, nil, nil, function()
            if not handle:valid() or reference.deleted then return end
            if createShape(reference) then
                common.skills.pottery:exercise(recipe.difficulty)
            end
        end)
    return true
end

--Open the clay working menu
function ClayWorking.openCraftMenu(reference)
    local handle = tes3.makeSafeObjectHandle(reference)
    if not handle:valid() or reference.deleted then return end
    local isTempered = Temper.isTempered{ reference = reference }
    local clayAmount = 1

    ShapingMenu:new{
        title = "Clay Working",
        clayId = RawClay.rawClayId,
        recipes = PotteryRecipe.getAllRecipesByMethod("hand"),
        clayAmount = clayAmount,
        okayCallback = function(results)
            local recipe = PotteryRecipe.getRecipeByRawItemId(results.selectedShapeId)
            if not handle:valid() or not recipe or recipe.clayAmount ~= clayAmount then return end
            ClayWorking.shapeByHand(reference, recipe, function(clay)
                if not recipe:canCraft() or common.helper.getStackCount(clay) < clayAmount then return end
                local tempered = Temper.isTempered{ reference = clay }
                local applyTemper = results.applyTemper and not tempered
                local shards
                if applyTemper then
                    if not MortarAndPestle.playerHasMortarAndPestle() then
                        tes3.messageBox("You need a mortar and pestle to add temper.")
                        return
                    end
                    local consumed
                    consumed, shards = Temper.consume(clayAmount)
                    if not consumed then
                        tes3.messageBox("You no longer have enough broken pottery to add temper.")
                        return
                    end
                end
                local ok, pottery = pcall(UnfiredPottery.createPotteryRef, {
                    objectId = recipe.id,
                    cell = clay.cell,
                    position = clay.position,
                    tempered = tempered or applyTemper,
                })
                if not ok then logger:error("Could not finish shaping %s: %s", recipe.id, pottery) end
                if not ok or not pottery then
                    Ingredients.refund(shards)
                    return
                end
                common.helper.reduceReferenceStack(clay, clayAmount)
                if applyTemper then common.skills.pottery:exercise(2) end
                return pottery
            end)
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

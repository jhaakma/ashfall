local common = require("mer.ashfall.common.common")
local logger = common.createLogger("BrickMould")
local RawClay = require("mer.ashfall.clay.RawClay")
local BrickShed = require("mer.ashfall.items.brickShed")

---@class Ashfall.Clay.BrickMould
local BrickMould = {
    CRAFT_SECONDS_PLACEMENT = 0.15,
    CRAFT_SECONDS_MOVE = 0.25,
}


--Check if an object is a brick mould
---@param item tes3item|nil
function BrickMould.isMould(item)
    if not item then return false end
    local id = item.id:lower()
    if id == "ashfall_brick_mold_fired" then
        return true
    end
    return false
end

function BrickMould.craftBrick(mouldRef)
    local attachClayNode = mouldRef.sceneNode and mouldRef.sceneNode:getObjectByName("ATTACH_CLAY")
    if not attachClayNode then return end
    --remove clay from player inventory
    local removed = common.helper.removeItem{
        reference = tes3.player,
        item = RawClay.rawClayId,
        count = 1,
        playSound = false,
    }
    if removed ~= 1 then return end
    --create unfired brick reference at ATTACH_CLAY position
    local brick = tes3.createReference{
        object = "ashfall_brick_raw_01",
        position = attachClayNode.worldTransform.translation,
        orientation = mouldRef.orientation,
        cell = mouldRef.cell,
    }

    tes3.playSound{
        reference = tes3.player,
        sound = "corpDRAG"
    }
    return brick
end

---Check if there's aready a clay brick at the ATTACH_CLAY position of the mould
---@param mouldRef tes3reference The reference of the brick mould to check
---@return tes3reference|nil The reference of the brick if found, nil if not
function BrickMould.findBrickAtAttachPosition(mouldRef)
    local attachClayNode = mouldRef.sceneNode:getObjectByName("ATTACH_CLAY")
    if not attachClayNode then
        logger:error("No ATTACH_CLAY node found on mould reference: %s", mouldRef)
        return nil
    end

    local attachPosition = attachClayNode.worldTransform.translation
    for ref in mouldRef.cell:iterateReferences(tes3.objectType.miscItem, false) do
        if ref.object and ref.object.id:lower() == "ashfall_brick_raw_01" then
            local distance = attachPosition:distance(ref.position)
            if distance < 1 then -- If the brick is within 1 units of the attach position, consider it the same brick
                return ref
            end
        end
    end
end

---Display a simple "Press Activate to cancel" menu
function BrickMould.showBrickCraftingUI()

    local MenuMulti = tes3ui.findMenu("MenuMulti")
    if not MenuMulti then
        logger:error("MenuMulti not found when trying to show brick crafting UI")
        return
    end

    local menu = MenuMulti:createThinBorder{
        id = "Ashfall_BrickCraftingMenu",
    }
    menu.autoHeight = true
    menu.autoWidth = true
    menu.absolutePosAlignX = 0.5
    menu.absolutePosAlignY = 0.03
    menu:createLabel{
        text = "Crafting Bricks... Press any key to cancel.",
    }
end

function BrickMould.hideBrickCraftingUI()
    logger:debug("Hiding brick crafting UI")
    local MenuMulti = tes3ui.findMenu("MenuMulti")
    if not MenuMulti then
        logger:error("MenuMulti not found when trying to hide brick crafting UI")
        return
    end
    local menu = MenuMulti:findChild("Ashfall_BrickCraftingMenu")
    if menu then
        menu:destroy()
    end
end



function BrickMould.startCrafting(mouldRef)
    local safeRef = tes3.makeSafeObjectHandle(mouldRef)
    local pending
    local function finishCrafting()
        event.unregister("keyDown", finishCrafting)
        event.unregister("load", finishCrafting)
        if pending then
            pending:cancel()
            pending = nil
        end
        BrickMould.hideBrickCraftingUI()
        common.helper.enableControls()
    end

    local function craft()
        pending = nil
        if not safeRef or not safeRef:valid() then return finishCrafting() end
        if not BrickShed.getNearby(1000, true) then
            tes3.messageBox("You need a nearby Brick Shed with free space.")
            return finishCrafting()
        end
        if RawClay.getPlayerClayInInventory() <= 0 then
            tes3.messageBox("You have no raw clay to craft bricks.")
            return finishCrafting()
        end
        local brick = BrickMould.craftBrick(mouldRef)
        if not brick then return finishCrafting() end
        local safeBrick = tes3.makeSafeObjectHandle(brick)
        pending = timer.start{
            type = timer.real,
            duration = BrickMould.CRAFT_SECONDS_PLACEMENT,
            callback = function()
                pending = nil
                if not safeRef:valid() or not safeBrick or not safeBrick:valid() then return finishCrafting() end
                -- Leave the physical brick on the mould if storage became unavailable.
                local shed = BrickShed.getNearby(1000, true)
                if not shed or not shed:hasCapacity() then return finishCrafting() end
                shed:addBricks(1)
                brick:disable()
                brick:delete()
                tes3.playSound{ reference = tes3.player, soundPath = "ashfall/brick_lo.wav" }
                pending = timer.start{
                    type = timer.real,
                    duration = BrickMould.CRAFT_SECONDS_MOVE,
                    callback = craft,
                }
            end,
        }
    end

    common.helper.disableControls()
    tes3.mobilePlayer.mouseLookDisabled = false
    BrickMould.showBrickCraftingUI()
    event.register("keyDown", finishCrafting)
    event.register("load", finishCrafting)
    craft()
end


---@param e activateEventData
function BrickMould.onActivate(e)
        if tes3ui.menuMode() then return end
    if common.helper.isModifierKeyPressed() then return end
    if not BrickMould.isMould(e.target.object) then return end

    local existingBrick = BrickMould.findBrickAtAttachPosition(e.target)
    if existingBrick then
        common.helper.pickUp(existingBrick, true)
        return false
    end

    tes3ui.showMessageMenu{
        message = "Brick Mould",
        buttons = {
            {
                text = "Make Bricks (Auto)",
                enableRequirements = function()
                    return BrickShed.getNearby(1000, true) ~= nil
                        and RawClay.getPlayerClayInInventory() > 0
                end,
                tooltip = function()
                    return {
                        header = "Brick Crafting",
                        text = "Begin crafting bricks and placing them in a brick shed.",
                    }
                end,
                tooltipDisabled = function()
                    local missing = {}
                    if RawClay.getPlayerClayInInventory() <= 0 then
                        table.insert(missing, "- 1x Raw Clay")
                    end
                    if not BrickShed.getNearby(1000, true) then
                        table.insert(missing, "- A nearby Brick Shed with free space")
                    end
                    return {
                        header = "Missing requirements:",
                        text = table.concat(missing, "\n"),
                    }
                end,
                callback = function()
                    BrickMould.startCrafting(e.target)
                end
            },
            {
                text = "Make Brick",
                enableRequirements = function()
                    return RawClay.getPlayerClayInInventory() > 0
                end,
                tooltip = function()
                    return {
                        header = "Requirements:",
                        text = "- 1x Raw Clay",
                    }
                end,
                tooltipDisabled = function()
                    return {
                        header = "Requirements:",
                        text = "- 1x Raw Clay",
                    }
                end,
                callback = function()
                    BrickMould.craftBrick(e.target)
                end,
            },
            {
                text = "Pick Up",
                callback = function()
                    timer.delayOneFrame(function()
                        common.helper.pickUp(e.target)
                    end)
                end,
            }
        },
        cancels = true,
    }

    return false
end

return BrickMould

local common = require("mer.ashfall.common.common")
local logger = common.createLogger("BrickMould")
local RawClay = require("mer.ashfall.clay.RawClay")
local Brick = require("mer.ashfall.clay.Brick")
local Ingredients = require("mer.ashfall.clay.Ingredients")

---@class Ashfall.Clay.BrickMould
local BrickMould = {}

function BrickMould.isMould(item)
    return item and item.id:lower() == Brick.mouldId
end

local function getAccessibleMould(handle)
    local reference = handle and handle:valid() and handle:getObject()
    local player = tes3.player
    if not reference or reference.deleted or reference.disabled or not reference.sceneNode
        or not BrickMould.isMould(reference.baseObject) or not player
        or reference.position:distance(player.position) > tes3.getPlayerActivationDistance()
        or not tes3.hasOwnershipAccess{ target = reference } then return end
    return reference
end

function BrickMould.craftBrick(mouldRef)
    local attachClayNode = mouldRef.sceneNode and mouldRef.sceneNode:getObjectByName("ATTACH_CLAY")
    if not attachClayNode or BrickMould.findBrickAtAttachPosition(mouldRef) then return end
    local receipt = Ingredients.withdraw(RawClay.rawClayId, 1)
    if not receipt then return end

    local ok, brick = pcall(tes3.createReference, {
        object = Brick.rawId,
        position = attachClayNode.worldTransform.translation,
        orientation = mouldRef.orientation,
        cell = mouldRef.cell,
    })
    if not ok or not brick then
        Ingredients.refund(receipt)
        return
    end

    tes3.playSound{ reference = tes3.player, sound = "corpDRAG" }
    return brick
end

---Check if there's aready a clay brick at the ATTACH_CLAY position of the mould
---@param mouldRef tes3reference The reference of the brick mould to check
---@return tes3reference|nil The reference of the brick if found, nil if not
function BrickMould.findBrickAtAttachPosition(mouldRef)
    local attachClayNode = mouldRef.sceneNode and mouldRef.sceneNode:getObjectByName("ATTACH_CLAY")
    if not attachClayNode then
        logger:error("No ATTACH_CLAY node found on mould reference: %s", mouldRef)
        return nil
    end

    local attachPosition = attachClayNode.worldTransform.translation
    for ref in mouldRef.cell:iterateReferences(tes3.objectType.miscItem, false) do
        if not ref.disabled and not ref.deleted and Brick.isRawBrick(ref.object) then
            local distance = attachPosition:distance(ref.position)
            if distance < 1 then -- If the brick is within 1 units of the attach position, consider it the same brick
                return ref
            end
        end
    end
end

---@param e activateEventData
function BrickMould.onActivate(e)
    if e.activator ~= tes3.player or tes3ui.menuMode() or common.helper.isModifierKeyPressed() then return end
    if not BrickMould.isMould(e.target.object) then return end

    local handle = tes3.makeSafeObjectHandle(e.target)
    local mould = getAccessibleMould(handle)
    if not mould then return end
    local existingBrick = BrickMould.findBrickAtAttachPosition(mould)
    if existingBrick then
        common.helper.pickUpToInventory(existingBrick, true)
        return false
    end

    tes3ui.showMessageMenu{
        message = "Brick Mould",
        buttons = {
            {
                text = "Open Brick Crafting",
                callback = function() Brick.menuActivator:openMenu() end,
            },
            {
                text = "Make Brick",
                enableRequirements = function()
                    return Ingredients.getCount(RawClay.rawClayId) > 0
                end,
                tooltip = function() return { text = "1x Raw Clay" } end,
                tooltipDisabled = function() return { text = "Needs raw clay" } end,
                callback = function()
                    local current = getAccessibleMould(handle)
                    if current then BrickMould.craftBrick(current) end
                end,
            },
            {
                text = "Pick Up",
                callback = function()
                    timer.delayOneFrame(function()
                        local current = getAccessibleMould(handle)
                        if current then common.helper.pickUpToInventory(current) end
                    end)
                end,
            },
        },
        cancels = true,
    }

    return false
end

return BrickMould

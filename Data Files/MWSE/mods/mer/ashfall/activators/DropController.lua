--[[
    Controller for dropping items onto a campfire
    Examples include dropping firewood to increase fuel, adding ingredients to stews etc
]]
local ActivatorController = require "mer.ashfall.activators.activatorController"
local common = require("mer.ashfall.common.common")
local logger = common.createLogger("dropAttach")

local function resolveDropOption(dropOption)
    if type(dropOption) == "string" then
        return require('mer.ashfall.activators.config.dropConfigs.' .. dropOption)
    else
        return dropOption
    end
end

local function getReceiver(droppedRef)
    local target = ActivatorController.currentRef
    local node = ActivatorController.parentNode
    local config = target and node and ActivatorController.getDropConfig(target, node)
    local inventory = tes3ui.menuMode() and tes3ui.findMenu("MenuInventory")
    if inventory and inventory.visible then
        -- The indicator is polled every 0.15s. Repeat Crafting Framework's
        -- cursor pick at drop time, ignoring the item now under the cursor.
        local cursor = tes3.getCursorPosition()
        local camera = tes3.worldController.worldCamera.camera
        local origin, direction = camera:windowPointToRay{ cursor.x, cursor.y }
        local hit = direction and tes3.rayTest{
            position = origin, direction = direction, ignore = { tes3.player, droppedRef },
            maxDistance = tes3.getPlayerActivationDistance(), accurateSkinned = true,
        }
        local receiver = hit and hit.reference and hit.object and hit.object.parent
        local picked = receiver and ActivatorController.getDropConfig(hit.reference, receiver)
        if picked and picked.useDropCursor then return hit.reference, picked, true end
        if config and config.useDropCursor then return end
    end
    return target, config
end

local function onDrop(e)
    logger:debug("item dropped: %s", e.reference.object.id)
    local droppedRef = e.reference
    -- Active interactions can claim an exact instance before receiver selection.
    local drop = { reference = droppedRef, handled = false }
    event.trigger("Ashfall:BeforeDropDispatch", drop)
    if drop.handled then return end
    local target, dropConfig, cursorHit = getReceiver(droppedRef)
    if not target then
        logger:debug("no target!")
        return
    end

    logger:debug("CurrentRef: %s", target.object.id)

    if not dropConfig then
        logger:debug("No drop config for %s", target.object.id)
        return
    end
    logger:debug("Drop config found")
    for _, option in ipairs(dropConfig) do
        option = resolveDropOption(option)
        local canDrop, errorMsg = option.canDrop(target, droppedRef.object, droppedRef.itemData)
        if canDrop then
            logger:debug("Can drop")
            if option.onDrop then
                option.onDrop(target, droppedRef, cursorHit)
            end
        else
            if errorMsg then
                logger:debug("Showing can't drop message")
                tes3.messageBox(errorMsg)
                common.helper.pickUp(droppedRef)
            end
            logger:debug("Can't drop")
        end
    end
end
event.register("itemDropped", onDrop)

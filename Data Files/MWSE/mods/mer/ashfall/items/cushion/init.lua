local common = require("mer.ashfall.common.common")
local animCtrl = require("mer.ashfall.animation.animationController")
local skipActivate

-- Set to false to keep your current heading when sitting on a cushion.
local turnAroundWhenSitting = false

---@class Ashfall.Cushion.config
---@field id string The id of the cushion
---@field height number The height of the cushion
---@field seatCompression? number How far the player settles into the cushion in model units
---@field seatForward? number How far forward to place the seated player in actor model units

---@class Ashfall.Cushion
local Cushion = {
    registeredCushions = {}
}


--- Register a cushion
---@param e Ashfall.Cushion.config
function Cushion.register(e)
    Cushion.registeredCushions[e.id:lower()] = {
        height = e.height,
        seatCompression = e.seatCompression,
        seatForward = e.seatForward
    }
end

local function canRest()
    return tes3.canRest()
end

local function cushionMenu(e)
    local groundRotation = tes3.mobilePlayer.animationController.groundPlaneRotation
    local facing = groundRotation:toEulerXYZ().z + (turnAroundWhenSitting and math.pi or 0)
    local ref = e.ref
    local activator = e.activator
    local message = ref.object.name or activator.name
    local buttons = {
        {
            text = "Sit Down",
            enableRequirements = canRest,
            callback = function()
                local config = Cushion.registeredCushions[ref.object.id:lower()]
                local compression = config and config.seatCompression or 0
                local forward = config and config.seatForward or 0
                local player = tes3.player
                if forward ~= 0 then
                    forward = forward * player.object.weight * player.scale
                end
                local seatZ = ref.position.z + (ref.object.boundingBox.max.z - compression) * ref.scale
                local location = {
                    position = tes3vector3.new(
                        ref.position.x + forward * math.sin(facing),
                        ref.position.y + forward * math.cos(facing),
                        seatZ
                    ),
                    orientation = {
                        0,
                        0,
                        facing,
                    },
                    cell = ref.cell
                }
                local collisionRef
                if activator then collisionRef = ref end
                animCtrl.showFastTimeMenu{
                    message = "Sit Down",
                    anim = "sitting",
                    location = location,
                    recovering = true,
                    speeds = { 2, 5, 10 },
                    seatRef = ref,
                    collisionRef = collisionRef
                }
            end,
            tooltipDisabled = {
                text = "You can't wait here; enemies are nearby."
            },
        },
        {
            text = "Pick up",
            showRequirements = function()
                return not activator
            end,
            callback = function()
                timer.delayOneFrame(function()
                    skipActivate = true
                    tes3.player:activate(ref)
                end)
            end
        },
    }
    tes3ui.showMessageMenu{
        message = message,
        buttons = buttons,
        cancels = true
    }
end


local function activateCushion(e)
    if not (e.activator == tes3.player) then return end
    --Check if it's a misc tent ref
    if Cushion.registeredCushions[e.target.object.id:lower()] then
        --Skip if picking up
        if skipActivate then
            skipActivate = false
            return
        end
        --Pick up if activating while in inventory
        if tes3ui.menuMode() then
            return
        end
        --Pick up if underwater
        if common.helper.getRefUnderwater(e.target) then
            return
        end

        cushionMenu({ ref = e.target })
        return false
    end
end
event.register("activate", activateCushion)


event.register(
    "Ashfall:ActivatorActivated",
    cushionMenu,
    { filter = "cushion" }
)


return Cushion

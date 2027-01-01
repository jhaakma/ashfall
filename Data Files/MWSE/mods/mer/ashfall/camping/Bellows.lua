local common = require("mer.ashfall.common.common")
local logger = common.createLogger("Bellows")

local ReferenceManager = require("CraftingFramework").ReferenceManager
local Campfire = require("mer.ashfall.camping.campfire.Campfire")

---Class for managing bellows attached to campfire
---@class Ashfall.Camping.Bellows
local Bellows = {}

Bellows.BELLOWS_EFFECT_DURATION_HOURS = 5.0
Bellows.MAX_FIRE_SCALE = 1.4
Bellows.ANIMATION_DURATION = 3.333
Bellows.MAX_HEAT_EFFECT = 1.75
Bellows.MAX_FUEL_DRAIN = 1.15


local bellowsRefManager = ReferenceManager:new{
    requirements = function(self, ref)
        return ref.supportsLuaData and Bellows.hasBellows(ref)
    end,
}

-- Keep the authored native playback rate while pumping. Idle meshes use the
-- same parked controller state as a newly attached bellows.
local function updateControllers(attachNode, elapsed, setFrequency)
    for node in table.traverse{ attachNode } do
        local controller = node.controller
        while controller do
            if controller:isInstanceOfType(ni.type.NiGeomMorpherController) then
                if setFrequency then
                    controller.frequency = elapsed and 1 or 0
                end
                controller.lastScaledTime = elapsed or (controller.highKeyFrame + 10)
            end
            controller = controller.nextController
        end
    end
end

local function getElapsed(reference)
    local started = reference.tempData.bellowsAnimStartTime
    if started then
        local elapsed = os.clock() - started
        if elapsed >= 0 and elapsed < Bellows.ANIMATION_DURATION then return elapsed end
    end
end

event.register("simulate", function()
    bellowsRefManager:iterateReferences(function(reference)
        local elapsed = getElapsed(reference)
        local attachNode = Bellows.getAttachNode(reference)
        if attachNode then
            updateControllers(attachNode, elapsed, not elapsed)
        end
        if not elapsed then
            reference.tempData.bellowsAnimStartTime = nil
            bellowsRefManager:removeReference(reference)
        end
    end)
end)

---Return the remaining boost and its full duration at a simulation timestamp.
function Bellows.getRemainingHours(reference, timestamp)
    local lastUse = reference.data.lastBellowsUseTime
    if not lastUse or not Bellows.getBellowsData(reference) then return 0, 0 end
    local campfire = Campfire.getCampfire(reference.object.id)
    local duration = (campfire and campfire.bellowsHours) or Bellows.BELLOWS_EFFECT_DURATION_HOURS
    local elapsed = (timestamp or tes3.getSimulationTimestamp()) - lastUse
    return math.clamp(duration - elapsed, 0, duration), duration
end

function Bellows.getTimeFactor(reference)
    local remaining, duration = Bellows.getRemainingHours(reference)
    return remaining > 0 and remaining / duration or 0
end

function Bellows.isBellowsActive(reference)
    return Bellows.getRemainingHours(reference) > 0
end

function Bellows.getScaledFuelDrainEffect(reference)
    return 1 + (Bellows.MAX_FUEL_DRAIN - 1) * Bellows.getTimeFactor(reference)
end

function Bellows.getScaledHeatEffect(reference)
    local factor = Bellows.getTimeFactor(reference)
    if factor > 0 then return 1 + (Bellows.MAX_HEAT_EFFECT - 1) * factor end
end

---Get bellows data for fuel consumer
---@param reference tes3reference The fuel consumer reference with bellows attached
---@return Ashfall.Bellows.Data|nil Bellows data or nil if no bellows attached
function Bellows.getBellowsData(reference)
    local bellowsId = reference.data.bellowsId
    if bellowsId then
        return common.staticConfigs.bellows[bellowsId]
    end
    return nil
end


---Scale fire according to animation time, starting at 1, quickly
---ramping up to max scale, then slowly back down to 1
---@param reference tes3reference The fuel consumer reference with bellows attached
---@return number Scale multiplier for fire
function Bellows.getFireScaleEffect(reference)
    local animationTime = Bellows.getAnimationTime(reference)
    if animationTime <= 0 or animationTime >= 1 then
        return 1.0
    end

    --Use a curve to scale fire size
    local scaleEffect = 1.0
    if animationTime < 0.3 then
        scaleEffect = math.remap(animationTime, 0.0, 0.3, 1.0, Bellows.MAX_FIRE_SCALE)
    else
        scaleEffect = math.remap(animationTime, 0.3, 1.0, Bellows.MAX_FIRE_SCALE, 1.0)
    end
    return scaleEffect
end

function Bellows.reset(reference)
    reference.data.lastBellowsUseTime = nil
end

---Use the bellows on the fuel consumer
---@param reference tes3reference The fuel consumer reference with bellows attached
function Bellows.use(reference)
    logger:debug("Using bellows on reference: %s", reference.id)
    if Bellows.isAnimating(reference) then
        logger:debug("Bellows is already animating, aborting use")
        return
    end

    local attachNode = Bellows.getAttachNode(reference)
    if not attachNode then
        logger:error("No attach node found on bellows reference: %s", reference.id)
        return
    end

    reference.tempData.bellowsAnimStartTime = os.clock()
    updateControllers(attachNode, 0, true)

    if reference.data.isLit then
        tes3.playSound{
            reference = tes3.player,
            soundPath = "ashfall/bellows.wav"
        }
    end
    reference.data.lastBellowsUseTime = tes3.getSimulationTimestamp()
    bellowsRefManager:addReference(reference)
end

---Get the attach node for bellows on fuel consumer
---@param reference tes3reference The fuel consumer reference with bellows attached
---@return niNode|nil The attach node or nil if not found
function Bellows.getAttachNode(reference)
    local sceneNode = reference.sceneNode
    return sceneNode and sceneNode:getObjectByName("ATTACH_BELLOWS")
end

function Bellows.isAnimating(reference)
    return getElapsed(reference) ~= nil
end

---Return the visual pump's normalized progress independently of native updates.
function Bellows.getAnimationTime(reference)
    return (getElapsed(reference) or 0) / Bellows.ANIMATION_DURATION
end

---Check if id is bellows
---@param id string The item id to check
---@return boolean True if id is bellows
function Bellows.isBellows(id)
    return common.staticConfigs.bellows[id:lower()] ~= nil
end

function Bellows.hasBellows(reference)
    local bellowsId = reference.data.bellowsId
    return bellowsId ~= nil
end

---Park a newly attached mesh or resume an in-progress pump after a scene rebuild.
function Bellows.attach(reference, attachNode)
    if not attachNode then return end
    reference.data.bellowsAnimStartTime = nil -- Remove old saved process timestamps.
    updateControllers(attachNode, getElapsed(reference), true)
end

function Bellows.remove(reference)
    reference.tempData.bellowsAnimStartTime = nil
    bellowsRefManager:removeReference(reference)
    reference.data.bellowsId = nil
    reference.data.lastBellowsUseTime = nil
end

return Bellows

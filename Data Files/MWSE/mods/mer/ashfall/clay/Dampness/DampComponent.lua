local common = require("mer.ashfall.common.common")
local logger = common.createLogger("Dampness")
local ItemInstance = require("CraftingFramework.carryableContainers.components.ItemInstance")
local DampVisuals = require("mer.ashfall.clay.Dampness.DampVisuals")
local Campfire = require("mer.ashfall.camping.campfire.Campfire")

---Class for managing dampness effect on pottery
---@class Ashfall.Clay.DampComponent : ItemInstance
---@field data Ashfall.Clay.DampComponent.data
---@field _dryRate number Dampness decrease rate per hour when drying
---@field _moistureRate number Dampness increase rate per hour when moistening
local DampComponent = {
    DATA_KEY = "Ashfall_DampComponent",
    DEFAULT_DRY_PER_HOUR = 0.1, -- Base dampness change per hour when drying without heat
    HEATED_DRY_PER_HOUR = 0.8, -- Dampness change per hour when on a heat source
    MOISTURE_PER_HOUR = 2.0, -- Dampness increase per hour when exposed to moisture
}

---@class Ashfall.Clay.DampComponent.data
---@field dampness number Dampness level from 0 (dry) to 1 (fully damp)
---@field lastUpdateTime number Last time the dampness was updated

---@class Ashfall.Clay.DampComponent.new.params : ItemInstance.new.params
---@field dryRate nil|number Override the default dry rate
---@field moistureRate nil|number Override the default moisture rate

---Constructor
---@param e Ashfall.Clay.DampComponent.new.params
---@return Ashfall.Clay.DampComponent
function DampComponent.new(e)
    local dampComponent = ItemInstance:new{
        item = e.item,
        itemData = e.itemData,
        reference = e.reference,
        dataKey = DampComponent.DATA_KEY,
    }
    setmetatable(dampComponent, { __index = DampComponent })
    ---@cast dampComponent Ashfall.Clay.DampComponent
    dampComponent._dryRate = e.dryRate or DampComponent.DEFAULT_DRY_PER_HOUR
    dampComponent._moistureRate = e.moistureRate or DampComponent.MOISTURE_PER_HOUR
    return dampComponent
end

function DampComponent:updateVisuals()
    if not (self.reference and self.reference.sceneNode) then
        logger:warn("No reference or sceneNode to update damp visuals")
        return
    end
    local dampness = self.data.dampness or 0
    DampVisuals.update(self.reference.sceneNode, dampness)
end

function DampComponent:getDryRate(heat)
    local heatFactor = math.clamp((heat or 0) / Campfire.STAGES.firing.minTemp, 0, 1)
    return self._dryRate + (self.HEATED_DRY_PER_HOUR - self._dryRate) * heatFactor
end

---Forecast time to a moisture threshold under cover, without advancing the item.
---Use the same heat samples as a wait. Once the fire dies, finish at the air rate.
function DampComponent:hoursUntil(threshold, heatAt, stepHours)
    local remaining = (self.data.dampness or 0) - threshold
    local hours = 0
    while remaining > 0 do
        local heat = heatAt and heatAt(hours) or 0
        local rate = self:getDryRate(heat)
        if heat <= 0 or remaining <= rate * stepHours then
            return hours + remaining / rate
        end
        remaining = remaining - rate * stepHours
        hours = hours + stepHours
    end
    return hours
end

---Calculate dampness change toward a target value
---@param targetDampness number Target dampness level (0-1)
---@param dtHours number Time elapsed in hours
function DampComponent:stepTowardTargetDampness(targetDampness, dtHours, timestamp, heat)
    local currentDampness = self.data.dampness or 0
    local dampDifference = targetDampness - currentDampness

    -- Use different rates depending on whether we're drying or moistening
    local rate = (dampDifference > 0) and self._moistureRate or self:getDryRate(heat)
    local maxDampChange = rate * dtHours
    local dampChange = math.clamp(dampDifference, -maxDampChange, maxDampChange)
    local newDampness = math.clamp(currentDampness + dampChange, 0, 1)

    self.data.dampness = newDampness
    self.data.lastUpdateTime = timestamp or tes3.getSimulationTimestamp()

    logger:trace(
        "Dampness step: dt=%.3fh current=%.3f target=%.3f change=%.3f new=%.3f",
        dtHours,
        currentDampness,
        targetDampness,
        dampChange,
        newDampness
    )
end




return DampComponent

local Bellows = require("mer.ashfall.camping.Bellows")
local Campfire = require("mer.ashfall.camping.campfire.Campfire")
local fuelConfig = require("mer.ashfall.config.fuelConsumers")

---@class Ashfall.FuelModel
local FuelModel = {}

---@class Ashfall.FuelModel.Snapshot
---@field timestamp number
---@field id string
---@field isLit boolean
---@field fuelLevel number
---@field isInfinite boolean
---@field burnPerHour number Base burn rate before bellows
---@field bellowsRemaining number
---@field bellowsDuration number

function FuelModel.getRainEffect(fuelConsumer)
    if fuelConsumer.tempData and fuelConsumer.tempData.ashfallIsSheltered then return 1 end
    local weather = tes3.getCurrentWeather()
    if weather and weather.index == tes3.weather.rain then return fuelConfig.rainBurnMultiplier end
    if weather and weather.index == tes3.weather.thunder then return fuelConfig.thunderBurnMultiplier end
    return 1
end

---@param fuelConsumer tes3reference
---@param timestamp? number Start of the burn interval
---@return Ashfall.FuelModel.Snapshot
function FuelModel.snapshot(fuelConsumer, timestamp)
    local id = fuelConsumer.object.id
    local data = fuelConsumer.data
    local config = Campfire.getCampfire(id)
    timestamp = timestamp or tes3.getSimulationTimestamp()
    local remaining, duration = Bellows.getRemainingHours(fuelConsumer, timestamp)
    -- Existing kilns have a static attachment, but still consume all their wood.
    local static = data.staticCampfireInitialised or (data.dynamicConfig and data.dynamicConfig.campfire == "static")
    local consumer = fuelConfig.byId[id:lower()]
    local baseRate = consumer and consumer.burnMultiplier or (config and config.fuelBurnMultiplier or 1)
    local weatherRate = consumer and consumer.ignoresWeather and 1 or FuelModel.getRainEffect(fuelConsumer)
    local rate = baseRate * weatherRate
    return {
        timestamp = timestamp,
        id = id,
        isLit = data.isLit == true,
        fuelLevel = data.fuelLevel or 0,
        isInfinite = static == true and not (config and config.finiteFuel),
        burnPerHour = data.isLit and rate or 0,
        bellowsRemaining = remaining,
        bellowsDuration = duration,
    }
end

---The extra drain falls linearly to zero. Integrate just the portion before
---expiry so one long rest costs the same fuel as several shorter waits.
---@param snap Ashfall.FuelModel.Snapshot
---@param hours number
function FuelModel.burnOverHours(snap, hours)
    local remaining = snap.bellowsRemaining or 0
    if remaining > 0 then
        local boosted = math.min(remaining, hours)
        local average = (remaining - boosted / 2) / snap.bellowsDuration
        hours = hours + boosted * average * (Bellows.MAX_FUEL_DRAIN - 1)
    end
    return hours * (snap.burnPerHour or 0)
end

function FuelModel.getBurnPerHour(fuelConsumer)
    if not fuelConsumer or not fuelConsumer.data or not fuelConsumer.data.isLit then return 0 end
    return FuelModel.snapshot(fuelConsumer).burnPerHour * Bellows.getScaledFuelDrainEffect(fuelConsumer)
end

function FuelModel.getFuelDeltaOverHours(fuelConsumer, hours)
    if (hours or 0) <= 0 then return 0 end
    return FuelModel.burnOverHours(FuelModel.snapshot(fuelConsumer), hours)
end

return FuelModel

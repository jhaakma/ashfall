--[[
    Iterates over Fuel Consumers and updates their fuel level
]]

local common = require ("mer.ashfall.common.common")
local logger = common.createLogger("fuelConsumerController")
local ReferenceController = require("mer.ashfall.referenceController")

local FuelModel = require("mer.ashfall.camping.FuelModel")
local FUEL_UPDATE_INTERVAL = 0.001

ReferenceController.registerReferenceController{
    id = "fuelConsumer",
    requirements = function(_, ref)
        return ref.supportsLuaData
        and ref.data
        and ref.data.fuelLevel
    end
}

local function updateFuelConsumer(fuelConsumer)
    local data = fuelConsumer.data
    if not data.isLit then
        data.lastFuelUpdated = nil
        return
    end
    local timestamp = tes3.getSimulationTimestamp()
    local lastUpdate = data.lastFuelUpdated or timestamp
    data.lastFuelUpdated = timestamp
    local difference = timestamp - lastUpdate
    if difference < 0 then
        logger:error("Fuel timestamp %.4f ahead of game clock %.4f", lastUpdate, timestamp)
        return
    end
    local snapshot = FuelModel.snapshot(fuelConsumer, lastUpdate)
    local burned = FuelModel.burnOverHours(snapshot, difference)
    if not snapshot.isInfinite then
        burned = math.min(burned, math.max(0, data.fuelLevel))
    end
    data.charcoalLevel = (data.charcoalLevel or 0) + burned
    data.fuelLevel = math.max(snapshot.isInfinite and 1 or 0, data.fuelLevel - burned)
    if data.fuelLevel <= 0 then
        event.trigger("Ashfall:fuelConsumer_Extinguish", {fuelConsumer = fuelConsumer, playSound = difference < 0.01})
    end
end

local function updateShelteredCampfire(ref)
    ref.tempData.ashfallIsSheltered = common.helper.checkRefSheltered(ref)
end

event.register("loaded", function()
    timer.start{
        duration = FUEL_UPDATE_INTERVAL,
        iterations = -1,
        callback = function()
            ReferenceController.iterateReferences("fuelConsumer", updateFuelConsumer)
        end
    }
    timer.start{
        duration = common.helper.getUpdateIntervalInSeconds(),
        iterations = -1,
        callback = function()
            ReferenceController.iterateReferences("fuelConsumer", function(ref)
                updateShelteredCampfire(ref)
            end)
        end
    }
end)

---@param e referenceDeactivatedEventData
event.register("referenceActivated", function(e)
    if ReferenceController.isReference("fuelConsumer", e.reference) then
        updateShelteredCampfire(e.reference)
    end
end)

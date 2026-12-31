local Bellows = require("mer.ashfall.camping.Bellows")
local Campfire = require("mer.ashfall.camping.campfire.Campfire")
local Activator = require("mer.ashfall.activators.Activator")
local FuelModel = require("mer.ashfall.camping.FuelModel")

---@class Ashfall.HeatCurve
local HeatCurve = {}

---@class Ashfall.HeatCurve.Snapshot : Ashfall.FuelModel.Snapshot
---@field weakEffect number
---@field isColdEffect number
---@field heatMultiplier number

---@param heatSource tes3reference
---@param heatType? string
---@param timestamp? number
---@return Ashfall.HeatCurve.Snapshot
function HeatCurve.snapshotFuelConsumer(heatSource, heatType, timestamp)
    local snap = FuelModel.snapshot(heatSource, timestamp)
    local isWeak = heatType == "weak" or Activator.registeredActivators.teaWarmer:isActivator(heatSource)
    local config = Campfire.getCampfire(snap.id)
    snap.weakEffect = isWeak and 0.1 or 1
    snap.isColdEffect = heatSource.data.hasColdFlame and -1 or 1
    snap.heatMultiplier = config and config.heatMultiplier or 1
    return snap
end

local function fuelAt(snap, hours)
    local infinite = snap.isInfinite
    if infinite and snap.bellowsRemaining == nil and snap.id then
        -- Snapshots from older saves treated every kiln as an infinite fire.
        local config = Campfire.getCampfire(snap.id)
        if config and config.finiteFuel then infinite = false end
    end
    return math.max(infinite and 1 or 0, snap.fuelLevel - FuelModel.burnOverHours(snap, hours))
end

---@param snap Ashfall.HeatCurve.Snapshot|nil
---@param tHours number
---@return number targetHeat
function HeatCurve.heatAt(snap, tHours)
    if not snap or not snap.isLit then return 0 end
    local t = math.max(tHours or 0, 0)
    local remaining = (snap.bellowsRemaining or 0) - t
    local boost = remaining > 0 and (Bellows.MAX_HEAT_EFFECT - 1) * remaining / snap.bellowsDuration or 0
    return fuelAt(snap, t) * (1 + boost)
        * (snap.weakEffect or 1)
        * (snap.isColdEffect or 1)
        * (snap.heatMultiplier or 1)
end

function HeatCurve.snapshotThermalSource(source, heatType, timestamp)
    local snap = HeatCurve.snapshotFuelConsumer(source, heatType, timestamp)
    if not snap.isLit then
        local oldCooldown = source.data.ashfallCooldown
        snap.extinguishedAt = source.data.ashfallExtinguishedAt or (oldCooldown and oldCooldown.started)
    end
    return snap
end

function HeatCurve.atDistance(heat, distance, range)
    return heat * math.max(0, 1 - distance / range)
end

---Use the earlier fuel state across waits, ending its heat at an explicit extinguish.
function HeatCurve.makeIntervalHeatFn(previous, current, startTimestamp)
    if not current then return HeatCurve.makeConstantTargetHeatFn(0) end
    return function(hours)
        local time = startTimestamp + hours
        if current.extinguishedAt and time >= current.extinguishedAt then
            return 0
        end
        if previous then
            return HeatCurve.heatAt(previous, time - (previous.timestamp or startTimestamp))
        end
        return HeatCurve.heatAt(current, 0)
    end
end

---At fixed weather the fire can only cool. Find the last time the threshold
---is still met, including any time after the bellows have worn off.
---@param snap Ashfall.HeatCurve.Snapshot
---@param minTemp number
---@return number hours
function HeatCurve.hoursAbove(snap, minTemp)
    if HeatCurve.heatAt(snap, 0) < minTemp then return 0 end
    local burn = snap.burnPerHour or 0
    local high = math.max(snap.bellowsRemaining or 0, burn > 0 and snap.fuelLevel / burn or 0)
    if HeatCurve.heatAt(snap, high) >= minTemp then return math.huge end
    local low = 0
    for _ = 1, 24 do
        local mid = (low + high) / 2
        if HeatCurve.heatAt(snap, mid) >= minTemp then low = mid else high = mid end
    end
    return low
end

function HeatCurve.makeTargetHeatFn(snap)
    return function(tHours)
        return HeatCurve.heatAt(snap, tHours)
    end
end

function HeatCurve.makeConstantTargetHeatFn(targetHeat)
    return function() return targetHeat or 0 end
end

---Advance fuel and bellows together when a vessel finishes partway through a wait.
---@param snap Ashfall.HeatCurve.Snapshot|nil
---@param offsetHours number
---@return Ashfall.HeatCurve.Snapshot|nil
function HeatCurve.advanceSnapshot(snap, offsetHours)
    if not snap then return nil end
    local dt = math.max(offsetHours or 0, 0)
    local advanced = table.copy(snap)
    advanced.timestamp = (snap.timestamp or 0) + dt
    if snap.isLit then
        advanced.fuelLevel = fuelAt(snap, dt)
        advanced.isLit = advanced.fuelLevel > 0
        if snap.bellowsRemaining then
            advanced.bellowsRemaining = math.max(0, snap.bellowsRemaining - dt)
        end
    end
    return advanced
end

return HeatCurve

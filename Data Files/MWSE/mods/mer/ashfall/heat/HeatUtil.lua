local common = require ("mer.ashfall.common.common")
local logger = common.createLogger("HeatUtil")
local Bellows = require("mer.ashfall.camping.Bellows")
local Campfire = require("mer.ashfall.camping.campfire.Campfire")
local Activator = require("mer.ashfall.activators.Activator")
---@class Ashfall.HeatUtil
local HeatUtil = {}
local HeatCurve = require("mer.ashfall.heat.HeatCurve")
local liquidHeating = require("mer.ashfall.config.liquidHeating")
local waterRest = {}
local MAX_WATER_HEAT = 100.9


--[[
    Get heat based on fuel level and modifiers
]]
---@param reference tes3reference
---@param heatType "strong"|"weak"?
function HeatUtil.getHeat(reference, heatType)
    if not reference then return 0 end

    local data = reference.data
    local bellowsEffect = Bellows.getScaledHeatEffect(reference) or 1.0
    local isLit = data.isLit
    local fuelLevel = data.fuelLevel or 0
    local isWeak = Activator.registeredActivators.teaWarmer:isActivator(reference)
    if heatType == "weak" then
        isWeak = true
    end
    local weakEffect = isWeak and 0.1 or 1.0

    local campfireData = Campfire.getCampfire(reference.object.id)
    if campfireData then
        logger:trace("Getting heat multiplier from campfire data for %s: %s", reference.object.id, campfireData.heatMultiplier )
    end
    local heatMultiplier = campfireData and campfireData.heatMultiplier or 1.0


    if (not isLit) or (fuelLevel <= 0) then
        return 0
    else
        local isColdEffect = data.hasColdFlame and -1 or 1
        local finalHeat = (fuelLevel * bellowsEffect * weakEffect * isColdEffect * heatMultiplier)
        return finalHeat
    end
end

---Updates the heat of a liquid container, triggering any node updates and sounds if necessary
---@param refData table
---@param newHeat number
---@param reference tes3reference?
function HeatUtil.setHeat(refData, newHeat, reference)
    logger:trace("Setting heat of %s to %s", reference or "[unknown]", newHeat)
    local heatBefore = refData.waterHeat or 0
    refData.waterHeat = math.clamp(newHeat, 0, MAX_WATER_HEAT)
    local heatAfter = refData.waterHeat
    --add sound if crossing the boiling barrior
    if reference and not reference.disabled then
        if heatBefore < common.staticConfigs.hotWaterHeatValue and heatAfter > common.staticConfigs.hotWaterHeatValue then
            event.trigger("Ashfall:UpdateAttachNodes", { reference = reference})
        end
        --remove boiling sound
        if heatBefore > common.staticConfigs.hotWaterHeatValue and heatAfter < common.staticConfigs.hotWaterHeatValue then
            logger:debug("No longer hot")
            event.trigger("Ashfall:UpdateAttachNodes", { reference = reference})
        end
    end
    if refData.waterHeat == 0 then
        refData.waterHeat = nil
    end
end


local minFuelWaterHeat = 5--min fuel multiplier on water heating
local maxFuelWaterHeat = 10--max fuel multiplier on water heating

---@param item tes3object
---@return boolean
function HeatUtil.canHeatWater(item)
    local id = item.id:lower()
    local bottle = common.staticConfigs.bottleList[id]
    return common.staticConfigs.utensils[id] ~= nil or (bottle ~= nil and bottle.canReheat == true)
end

local function getWaterHeatSource(liquid)
    local ref = liquid.reference
    if not ref then return end
    if ref.data.isLit then return ref, "hanging" end

    local heater, kind = common.helper.getHeatFromBelow(ref)
    if not heater or not heater.data.isLit then return end
    if kind == "strong" and HeatUtil.canHeatWater(ref.object)
        or kind == "weak" and not common.staticConfigs.cookingPots[ref.object.id:lower()] then
        return heater, kind
    end
end

local function heatEffect(liquid, heat, kind)
    if kind == "weak" then return -0.01 end
    if not kind then return -1 end
    local maxFuel = kind == "hanging" and Campfire.getMaxFuel(liquid.itemId) or Campfire.defaults.maxFuel
    local magnitude = math.remap(math.abs(heat), 0, maxFuel, minFuelWaterHeat, maxFuelWaterHeat)
    return heat < 0 and -magnitude or magnitude
end

local HEAT_LOSS_EMPTY = 2.5
local HEAT_LOSS_FULL = 1.0
local WATER_HEAT_RATE = 40--base water heat/cooling speed
local function getWaterHeatRate(liquid)
    -- Water volume, rather than vessel capacity, determines thermal mass.
    local filled = math.min(liquid.waterAmount / 100, 1)
    return math.remap(filled, 0, 1, HEAT_LOSS_EMPTY, HEAT_LOSS_FULL) * WATER_HEAT_RATE
end

---@param liquidContainer Ashfall.LiquidContainer
function HeatUtil.updateWaterHeat(liquidContainer)
    if liquidContainer.waterAmount == 0 or HeatUtil.isWaterRestPending(liquidContainer.reference) then return end
    local now = tes3.getSimulationTimestamp()
    local last = liquidContainer.lastWaterUpdated or now
    liquidContainer.lastWaterUpdated = now
    local heater, kind = getWaterHeatSource(liquidContainer)
    local effect = heatEffect(liquidContainer, HeatUtil.getHeat(heater), kind)
    local heatChange = (now - last) * effect * getWaterHeatRate(liquidContainer)
    HeatUtil.setHeat(liquidContainer.data, liquidContainer.waterHeat + heatChange, liquidContainer.reference)
end

function HeatUtil.isWaterRestPending(reference)
    return reference ~= nil and waterRest[reference] ~= nil
end

function HeatUtil.clearWaterRest()
    waterRest = {}
end

function HeatUtil.beginWaterRest(liquid)
    local ref = liquid.reference
    if HeatUtil.isWaterRestPending(ref) or liquid.waterAmount <= 0 then return end
    local source, kind = getWaterHeatSource(liquid)
    local now = tes3.getSimulationTimestamp()
    local snapshot
    if source then
        local lastDrain = source.data.lastFuelUpdated
        if lastDrain and lastDrain < now then
            snapshot = HeatCurve.advanceSnapshot(HeatCurve.snapshotFuelConsumer(source, kind, lastDrain), now - lastDrain)
        else
            snapshot = HeatCurve.snapshotFuelConsumer(source, kind)
        end
    end
    waterRest[ref] = {
        kind = kind, snapshot = snapshot, source = source,
        volume = liquid.waterAmount, itemId = liquid.itemId, timestamp = now,
    }
end

-- Split the step at the hot threshold and at the maximum temperature, then
-- integrate the existing linear cooking rate over the hot portion.
local function hotExposure(before, unclamped, after, hours, threshold)
    if math.max(before, unclamped) < threshold then return 0 end
    local hotHours = hours
    if math.min(before, unclamped) < threshold then
        hotHours = hours * (math.max(before, unclamped) - threshold) / math.abs(unclamped - before)
    end
    local cappedHours = unclamped > MAX_WATER_HEAT and hours * (unclamped - MAX_WATER_HEAT) / (unclamped - before) or 0
    local averageHeat = (math.max(before, threshold) + math.max(after, threshold)) / 2
    local effect = common.helper.calculateWaterHeatEffect
    return (hotHours - cappedHours) * effect(averageHeat) + cappedHours * effect(MAX_WATER_HEAT)
end

function HeatUtil.finishWaterRest(liquid, hours)
    local ref = liquid.reference
    local sample = waterRest[ref]
    if not sample then return 0 end
    waterRest[ref] = nil
    local now = tes3.getSimulationTimestamp()
    liquid.lastWaterUpdated = now
    liquid.lastStewUpdated = now
    liquid.lastBrewUpdated = now
    if sample.volume ~= liquid.waterAmount or sample.itemId ~= liquid.itemId then return 0 end
    local elapsed = math.min(hours, math.max(0, now - sample.timestamp))
    if elapsed <= 0 then return 0 end

    local static = common.staticConfigs
    local temperature, threshold = liquid.waterHeat, static.hotWaterHeatValue
    local id = ref.object.id:lower()
    local stewing = liquid.stewLevels and liquid.stewProgress < 100
        and (ref.data.utensil == "cookingPot" or static.cookingPots[id])
    local brewing = liquid:isTea() and liquid.teaProgress < 100
        and (ref.data.utensil == "kettle" or static.kettles[id])
    local rate = getWaterHeatRate(liquid)
    local exposure, boiled = 0, temperature > threshold
    local step = sample.snapshot and 0.01 or elapsed
    local heatAt = sample.snapshot and HeatCurve.makeTargetHeatFn(sample.snapshot)
        or HeatCurve.makeConstantTargetHeatFn(0)
    local extinguishedAt = sample.source and not sample.source.deleted and sample.source.data.ashfallExtinguishedAt
    local unclamped
    local simulator = require("CraftingFramework.components.TimeGapSimulator")
    simulator.advance(elapsed, {
        startTimestamp = sample.timestamp,
        stepHours = step,
        targetValueAt = function(t)
            local midpoint = t + math.min(step, elapsed - t) / 2
            if extinguishedAt and sample.timestamp + midpoint >= extinguishedAt then return 0 end
            return heatAt(midpoint)
        end,
        getCurrentValue = function() return temperature end,
        stepTowardTarget = function(before, heat, dt)
            local kind = heat ~= 0 and sample.kind or nil
            unclamped = before + dt * rate * heatEffect(liquid, heat, kind)
            temperature = math.clamp(unclamped, 0, MAX_WATER_HEAT)
        end,
        onStep = function(e)
            boiled = boiled or temperature > threshold
            if stewing or brewing then
                exposure = exposure + hotExposure(e.oldValue, unclamped, temperature, e.dtHours, threshold)
            end
            -- A sampled fire can only cool further.
            if temperature == 0 and e.targetValue == 0 then return false end
        end,
    })
    if stewing and exposure > 0 then
        liquid.stewProgress = math.min(100, liquid.stewProgress + liquidHeating.stewRate * exposure)
    end
    if brewing and exposure > 0 then
        liquid.teaProgress = math.min(100, liquid.teaProgress + liquidHeating.brewRate * exposure)
    end
    if boiled and liquid:getLiquidType() == "dirty" then liquid.waterType = nil end
    HeatUtil.setHeat(liquid.data, temperature, ref)
    return elapsed
end

return HeatUtil

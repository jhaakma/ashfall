local common = require("mer.ashfall.common.common")
local logger = common.createLogger("PotteryDamage")
local PotteryBreaking = require("mer.ashfall.clay.PotteryBreaking")
local Campfire = require("mer.ashfall.camping.campfire.Campfire")

---Shared break/crack mechanics used by multiple pottery types.
---
---This module focuses on *chance calculation* and *roll/apply* helpers.
---Pottery classes provide the inputs (quality/progress/temper, recipe, etc.).
---@class Ashfall.Clay.PotteryDamage
local PotteryDamage = {}

local tuning = require("mer.ashfall.clay.tuning").damage

-- Roll helper constants.
local MAX_PER_HOUR_PROBABILITY = 0.99

---Temperature at/under which it is safe to pick up a hot pottery item.
---Items at cooking stage or higher are too hot to pick up.
---@return number
function PotteryDamage.getSafePickupTemperature()
    return Campfire.STAGES.cooking.minTemp - 0.01 -- Just below cooking stage
end

---@class Ashfall.Clay.PotteryDamage.ApplyParams
---@field reference tes3reference
---@field data table -- must contain `cracked` boolean?
---@field recipe Ashfall.PotteryRecipe|nil
---@field shouldNotifyPlayer boolean
---@field decals Ashfall.Clay.PotteryDecals[]

---If already cracked, break; otherwise crack.
---@param e Ashfall.Clay.PotteryDamage.ApplyParams
---@return "none"|"cracked"|"broken"
function PotteryDamage.applyCrackOrBreak(e)
    if not e.reference then
        return "none"
    end

    if e.data and e.data.cracked then
        local replaced = PotteryBreaking.breakPottery{
            reference = e.reference,
            recipe = e.recipe,
            shouldNotifyPlayer = e.shouldNotifyPlayer,
            decals = e.decals,
        }
        return replaced and "broken" or "none"
    end

    PotteryBreaking.crackPottery(e.reference, e.data, e.shouldNotifyPlayer)
    return "cracked"
end

---@class Ashfall.Clay.PotteryDamage.UnderfireParams
---@field currentTemperature number
---@field highestTemperature number
---@field firingMinTemp number
---@field dampness number? -- 0 dry, 1 wet
---@field firingProgress number -- 0..1
---@field quality number -- 0..1 (0 terrible, 1 perfect)
---@field tempered boolean
---@field kilnMultiplier number
---@field breakResistance number
---@field cracked boolean
---@field crackChanceMultiplier number
---@field perHourBreakModifier number

---Generalised version of unfired pottery under-firing/uneven-firing break chance.
---Returns a per-hour probability (0..1).
---@param e Ashfall.Clay.PotteryDamage.UnderfireParams
---@return number chancePerHour
function PotteryDamage.calculateUnderfireChance(e)
    local hasStartedFiring = (e.highestTemperature or 0) >= e.firingMinTemp
    local currentTemp = e.currentTemperature or 0
    local tempRisk
    if not hasStartedFiring or (e.firingProgress or 0) == 0 then
        -- Trapped moisture can damage a piece even before the finish starts firing.
        if currentTemp <= tuning.safeWetClayHeat or (e.dampness or 0) <= tuning.minimumDampnessAtRisk then return 0 end
        tempRisk = math.min(1, (currentTemp - tuning.safeWetClayHeat) / tuning.moistureHeatRange) * e.dampness
    elseif currentTemp >= e.firingMinTemp then
        tempRisk = 1
    else
        local tempDeficit = e.firingMinTemp - currentTemp
        tempRisk = 1 + math.pow(tempDeficit / tuning.underfireDeficitScale, tuning.underfireDeficitExponent)
    end

    local quality = math.clamp(e.quality or 0.0, 0.0, 1.0)
    local qualityModifier = math.remap(quality, 0.0, 1.0, 1.0, 0.0)

    local temperModifier = e.tempered and tuning.underfireTemperFactor or 1.0

    local combinedRisk = tempRisk * qualityModifier * temperModifier
    local progressModifier = 1.0 + ((e.firingProgress or 0) * tuning.underfireProgressRisk)

    local kilnMultiplier = e.kilnMultiplier or 1.0
    local perHour = e.perHourBreakModifier or 0.1
    local resistance = e.breakResistance or 0.0

    local chance = combinedRisk * progressModifier * perHour * kilnMultiplier * (1 - resistance)
    chance = math.clamp(chance, 0, 1)

    if not e.cracked then
        chance = chance * (e.crackChanceMultiplier or 1.0)
    end

    return math.clamp(chance, 0, 1)
end

---Roll a per-hour chance over an arbitrary time period.
---Uses: P(event in n hours) = 1 - (1 - p)^n
---@param hours number
---@param chancePerHour number
---@return boolean triggered
function PotteryDamage.rollChanceOverHours(hours, chancePerHour)
    if (chancePerHour or 0) <= 0 then
        return false
    end

    local p = math.clamp(chancePerHour, 0, MAX_PER_HOUR_PROBABILITY)
    local totalChance = 1 - math.pow(1 - p, hours)
    logger:trace("Rolling damage: p/h=%.4f over %.6fh -> %.4f", p, hours, totalChance)
    return math.random() < totalChance
end

---A single breakage roll for firing-hot pottery moved into substantially cooler surroundings.
function PotteryDamage.calculateRemovalShockChance(e)
    local shock = tuning.removalShock
    local drop = e.currentTemperature - e.targetTemperature
    if e.currentTemperature < e.firingMinTemp or drop < e.firingMinTemp * shock.minimumDropRatio then return 0 end
    local severity = math.clamp(drop / e.firingMinTemp, 0, 1)
    local quality = math.clamp(e.quality or shock.fallbackQuality, 0, 1)
    local qualityFactor = shock.roughQualityFactor - shock.qualityReduction * quality
    local temper = e.tempered and shock.temperFactor or 1
    return math.min(shock.maximumChance,
        shock.damageFactor * severity * qualityFactor * temper * (1 - (e.breakResistance or 0)))
end

return PotteryDamage

local HeatCurve = require("mer.ashfall.heat.HeatCurve")
local ReferenceController = require("mer.ashfall.referenceController")
local Campfire = require("mer.ashfall.camping.campfire.Campfire")
local common = require("mer.ashfall.common.common")

local PotteryHeat = {}

local drying = require("mer.ashfall.clay.tuning").drying

local function sourceKey(source)
    local pos = source.position
    local cell = source.cell
    if not pos then return source.object.id:lower() end
    return string.format("%s:%s:%.3f:%.3f:%.3f", source.object.id:lower(),
        cell and cell.id or "", pos.x, pos.y, pos.z)
end

function PotteryHeat.getContact(reference)
    local kiln = require("mer.ashfall.clay.Kiln").getPotteryChamber(reference)
    if kiln then return kiln, "strong" end
    local source, kind = common.helper.getHeatFromBelow(reference, "strong")
    local config = source and Campfire.getCampfire(source.object.id)
    if config and (config.potteryChamber or config.bakingSurfaceZ) then return nil end
    return source, kind
end

function PotteryHeat.findPreviousChamber(snapshot)
    local kiln = require("mer.ashfall.clay.Kiln").findReference(function(reference)
        return sourceKey(reference) == snapshot.sourceKey
    end)
    if not kiln or not kiln.sceneNode then return nil end
    local _, valid = kiln.sceneNode.worldTransform:invert()
    return valid and kiln or nil
end

function PotteryHeat.snapshotContact(source, kind)
    if not source or kind == "weak" then return nil end
    local snapshot = HeatCurve.snapshotThermalSource(source, kind)
    snapshot.sourceKey = sourceKey(source)
    local config = Campfire.getCampfire(source.object.id)
    snapshot.isChamber = config and config.potteryChamber ~= nil or nil
    return snapshot
end

function PotteryHeat.contactCurve(previous, current, start)
    if not current then return HeatCurve.makeConstantTargetHeatFn(0) end
    if previous and (previous.sourceKey or previous.id:lower()) ~= current.sourceKey then
        previous = nil
    end
    return HeatCurve.makeIntervalHeatFn(previous, current, start)
end

function PotteryHeat.nearbySources(ref, previous)
    local sources = {}
    if not ref or not ref.cell then return sources end
    local cell = ref.cell
    ReferenceController.iterateReferences("fuelConsumer", function(source)
        local sourceCell = source.cell
        if source.disabled or not sourceCell
            or (sourceCell ~= cell and (sourceCell.isInterior or cell.isInterior)) then return end
        local distance = ref.position:distance(source.position)
        if distance >= drying.radiantRange then return end
        local key = sourceKey(source)
        if not (source.data.isLit or (previous and previous[key])) then return end
        local snapshot = HeatCurve.snapshotThermalSource(source)
        sources[key] = { snapshot = snapshot, distance = distance }
    end)
    return sources
end

function PotteryHeat.dryingCurve(contactHeatAt, previous, current, start)
    local nearby = {}
    for key, source in pairs(current) do
        local old = previous and previous[key]
        nearby[#nearby + 1] = {
            scale = HeatCurve.atDistance(drying.radiantFraction, source.distance, drying.radiantRange),
            heatAt = HeatCurve.makeIntervalHeatFn(old and old.snapshot, source.snapshot, start),
        }
    end
    return function(hours)
        local heat = math.max(0, contactHeatAt(hours))
        for _, source in ipairs(nearby) do
            heat = math.max(heat, math.min(drying.maxRadiantHeat, source.heatAt(hours) * source.scale))
        end
        return heat
    end
end

function PotteryHeat.activeDryingSources(sources)
    local active = {}
    for key, source in pairs(sources) do
        if HeatCurve.heatAt(source.snapshot, 0) > 0 then active[key] = source end
    end
    return next(active) and active or nil
end

return PotteryHeat

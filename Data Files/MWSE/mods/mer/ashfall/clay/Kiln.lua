local common = require("mer.ashfall.common.common")
local logger = common.createLogger("Kiln")
local CraftingFramework = require("CraftingFramework")
local ReferenceManager = CraftingFramework.ReferenceManager
local ItemInstance = require("CraftingFramework.carryableContainers.components.ItemInstance")
local HeatUtil = require("mer.ashfall.heat.HeatUtil")
local HeatCurve = require("mer.ashfall.heat.HeatCurve")
local Campfire = require("mer.ashfall.camping.campfire.Campfire")
local Brick = require("mer.ashfall.clay.Brick")
local refManager

---@class Ashfall.Clay.Kiln.data
---@field firingProgress number Progress towards firing, from 0 to 1
---@field hourLastUpdated number Game hour when firing progress was last updated

---@class Ashfall.Clay.Kiln : ItemInstance
local Kiln = {
    registeredKilns = {},
    raw_texture = niSourceTexture.createFromPath("textures\\ashfall\\clay\\raw_clay.dds"),
    fired_texture = niSourceTexture.createFromPath("textures\\ashfall\\clay\\fired_clay.dds"),
    PROGRESS_PER_HOUR = 0.25
}


function Kiln:checkAtFiringTemperature()
    local heat = HeatUtil.getHeat(self.reference)
    local firingHeat = Campfire.STAGES.firing.minTemp
    return heat >= firingHeat
end

---@param reference tes3reference
function Kiln:new(reference)
    local instance = ItemInstance:new{
        reference = reference,
        dataKey = "Ashfall_Kiln"
    }
    setmetatable(instance, self)
    self.__index = self
    return instance --[[@as Ashfall.Clay.Kiln]]
end

function Kiln:isFired()
    if (self.data.firingProgress and self.data.firingProgress >= 1) then
        return true
    end
    --otherwise, check materialsUsed
    local materialsUsed = self.reference.data.materialsUsed or {}
    local firedBrickCount = materialsUsed[Brick.firedId] or 0
    if firedBrickCount > 0 then
        return true
    end

    return false
end

function Kiln:updateVisuals()
    logger:debug("Updating visuals for kiln reference: %s", self.reference)
    local sceneNode = self.reference.sceneNode
    if not sceneNode then
        logger:error("No scene node found for kiln reference: %s", self.reference)
        return
    end
    local texture = self:isFired() and Kiln.fired_texture or Kiln.raw_texture
    ---@param triShape niTriShape
    for triShape in sceneNode:traverse{ type = ni.type.triShape} do
        if triShape.texturingProperty and triShape.name == "KILN_CLAY" then
            triShape.texturingProperty = triShape.texturingProperty:clone()
            triShape.texturingProperty.baseMap.texture = texture
            triShape:updateProperties()
        end
    end
end

function Kiln:fireMaterials()
    -- A kiln placed without a crafting record has no construction bricks to convert.
    local materials = self.reference.data.materialsUsed
    if not materials or not materials[Brick.rawId] then return end
    materials[Brick.firedId] = (materials[Brick.firedId] or 0) + materials[Brick.rawId]
    materials[Brick.rawId] = nil
end

function Kiln:progressFiring()
    local now = tes3.getSimulationTimestamp()
    local elapsed = now - (self.data.hourLastUpdated or now)
    -- Use the fuel present at the start of the gap. The live controller may
    -- already have consumed the entire load by the time this frame runs.
    local snap = self.data.lastHeatSourceSnapshot
    self.data.hourLastUpdated = now
    self.data.lastHeatSourceSnapshot = self.reference.data.isLit and HeatCurve.snapshotFuelConsumer(self.reference) or nil
    if not snap or elapsed <= 0 then return end
    local threshold = Campfire.STAGES.firing.minTemp
    local hotHours = elapsed
    if HeatCurve.heatAt(snap, elapsed) < threshold then
        hotHours = HeatCurve.hoursAbove(snap, threshold)
    end
    local progress = (self.data.firingProgress or 0) + hotHours * Kiln.PROGRESS_PER_HOUR
    self.data.firingProgress = math.min(progress, 1)
end

function Kiln.register(id)
    logger:debug("Registering kiln with id: %s", id)
    Kiln.registeredKilns[id:lower()] = true
end

function Kiln.isKiln(id)
    return Kiln.registeredKilns[id:lower()] ~= nil
end

function Kiln.findReference(matches)
    if not refManager then return nil end
    local result
    refManager:iterateReferences(function(reference)
        if not result and matches(reference) then result = reference end
    end)
    return result
end

function Kiln.isInsidePotteryChamber(kiln, pottery)
    if kiln.disabled or not kiln.sceneNode or not kiln.cell or not pottery.cell
        or (kiln.cell ~= pottery.cell and (kiln.cell.isInterior or pottery.cell.isInterior)) then return false end
    local config = Campfire.getCampfire(kiln.baseObject.id)
    local bounds = config and config.potteryChamber
    if not bounds then return false end
    local inverse, valid = kiln.sceneNode.worldTransform:invert()
    if not valid then return false end
    local position = inverse * pottery.position
    return math.abs(position.x) <= bounds.halfWidth and math.abs(position.y) <= bounds.halfDepth
        and position.z >= bounds.bottom and position.z < bounds.top
end

---Resolve the chamber even when a fire or door mesh changes.
function Kiln.getPotteryChamber(pottery)
    return Kiln.findReference(function(kiln)
        return Kiln.isInsidePotteryChamber(kiln, pottery)
    end)
end

function Kiln.initialise()
    refManager = ReferenceManager:new{
        requirements = function(_, reference)
            return Kiln.registeredKilns[reference.baseObject.id:lower()] ~= nil
        end,
        onActivated = function(_, reference)
            local kiln = Kiln:new(reference)
            if kiln then
                kiln:updateVisuals()
            end
        end
    }
    event.register("simulate", function(e)
        refManager:iterateReferences(function(reference)
            local kiln = Kiln:new(reference)
            if kiln then
                local isFired = kiln:isFired()
                if isFired then return end
                kiln:progressFiring()
                if kiln:isFired() then
                    logger:trace("Kiln %s has reached firing temperature, updating visuals", reference)
                    kiln:fireMaterials()
                    kiln:updateVisuals()
                end
            else
                logger:error("Failed to create kiln instance for reference: %s", reference)
            end
        end)
    end)
end

return Kiln

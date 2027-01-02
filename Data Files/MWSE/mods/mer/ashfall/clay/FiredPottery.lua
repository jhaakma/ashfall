local common = require("mer.ashfall.common.common")
local logger = common.createLogger("FiredPottery")
local ItemInstance = require("CraftingFramework.carryableContainers.components.ItemInstance")
local PotteryRecipe = require("mer.ashfall.clay.PotteryRecipe")
local PotteryBreaking = require("mer.ashfall.clay.PotteryBreaking")
local PotteryDecals = require("mer.ashfall.clay.Visuals.PotteryDecals")
local Decoration = require("mer.ashfall.clay.Decoration.Decoration")
local Campfire = require("mer.ashfall.camping.campfire.Campfire")
local HeatedItem = require("mer.ashfall.clay.HeatedItem")
local PotteryDamage = require("mer.ashfall.clay.PotteryDamage")
local HeatCurve = require("mer.ashfall.heat.HeatCurve")
local PotteryHeat = require("mer.ashfall.heat.PotteryHeat")
local PotteryTooltips = require("mer.ashfall.clay.PotteryTooltips")
local LiquidContainer = require("mer.ashfall.liquid.LiquidContainer")

---Class for managing instances of fired pottery items
---@class Ashfall.FiredPottery : ItemInstance
---@field data Ashfall.FiredPotteryData
local FiredPottery = {
    ---The rate at which temperature changes per hour (degrees per hour)
    TEMP_CHANGE_RATE = 5,
}

---@class Ashfall.FiredPotteryData
---@field cracked boolean? Whether the pottery is cracked
---@field crackVariant string? Persistent decal selected on the first crack
---@field quality number? (optional) Copied from unfired pottery on successful firing.
---@field tempered boolean? (optional) Copied from unfired pottery on successful firing.
---@field decorationId string? (optional) The ID of the decoration applied to this pottery.
---@field lastHotPlacement { x: number, y: number, z: number, cell: string? }? Last confirmed hot placement

---Construct from reference
---@param e ItemInstance.new.params
---@return Ashfall.FiredPottery?
function FiredPottery:new(e)
    if e.reference and not e.reference.supportsLuaData then return end

    local item = e.item or e.reference.baseObject

    logger:trace("FiredPottery:new() called for reference: %s", item.id)
    if not FiredPottery.isFiredItem(item) then
        logger:error("Attempted to create FiredPottery from non-fired item: " .. item.id)
        return nil
    end
    local firedPottery = ItemInstance:new{
        item = item,
        itemData = e.itemData,
        reference = e.reference,
        dataKey = "Ashfall_FiredPottery",
    }
    setmetatable(firedPottery, self)
    self.__index = self
    return firedPottery --[[@as Ashfall.FiredPottery]]
end

---clear data table if all values are nil or false, to allow inventory stacking
function FiredPottery:clearDataIfEmpty()
    if self.data and (
        self.data.cracked or
        self.data.quality or
        self.data.tempered or
        self.data.lastHotPlacement or
        self.data.decorationId
    ) then
        return
    end
    logger:trace("Clearing empty data table for %s", self.item.id)
    self.dataHolder.data.Ashfall_FiredPottery = nil
end

---Get the shared heated-item state for this pottery.
---@return Ashfall.Clay.HeatedItem?
function FiredPottery:getHeatedItem()
    return HeatedItem:new{
        item = self.item,
        itemData = self.dataHolder,
        reference = self.reference,
        tempChangeRate = self.TEMP_CHANGE_RATE,
    }
end

---@param heated Ashfall.Clay.HeatedItem
---@return Ashfall.Clay.HeatedItem.UpdateOptions
function FiredPottery:getHeatUpdateOptions(heated)
    return {
        onHeatUpdated = function(h)
            h:updateVisuals()
        end
    } --[[@as Ashfall.Clay.HeatedItem.UpdateOptions]]
end

---Updates the diffuse material color from white to red based on temperature
function FiredPottery:updateGlow()
    logger:trace("FiredPottery:updateGlow() called")
    if not self.reference then
        logger:warn("FiredPottery:updateGlow() called but no reference present")
        return
    end
    local heated = self:getHeatedItem()
    if heated then
        heated:updateVisuals()
    end
end


---Reset the last temperature update to nil
function FiredPottery:resetLastTemperatureUpdate()
    logger:trace("FiredPottery:resetLastTemperatureUpdate() called")
    local heated = self:getHeatedItem()
    if heated then
        heated:resetLastTemperatureUpdate()
    end
end

---Calculate what the new temperature would be given a target temperature
---@param targetTemperature number
---@return number
function FiredPottery:calculateNewTemperature(targetTemperature)
    local heated = self:getHeatedItem()
    if not heated then
        return 0
    end
    return heated:calculateNewTemperature(targetTemperature)
end

---Set the temperature of the pottery item
---@param newTemperature number
function FiredPottery:setTemperature(newTemperature)
    local heated = self:getHeatedItem()
    if heated then
        heated:setTemperature(newTemperature)
    end
end

function FiredPottery:hasDecoration()
    return self.data.decorationId ~= nil
end

---Return tooltip labels for this fired pottery item.
---@return (string|{text: string, color: number[]?})[]
function FiredPottery:getTooltips()
    local labels = {}
    if self.reference then
        local heated = self:getHeatedItem()
        if heated and heated:getCurrentTemperature() >= Campfire.STAGES.cooking.minTemp then
            local source = PotteryHeat.getContact(self.reference)
            local contact = PotteryHeat.snapshotContact(source)
            if not contact or not contact.isLit then
                local hours = heated:hoursUntilCool(HeatCurve.makeTargetHeatFn(contact))
                if hours then
                    table.insert(labels, "Safe to handle in ~" .. PotteryTooltips.formatTime(hours))
                end
            end
        end
    end

    local crackedLabel = PotteryTooltips.getCrackedLabel(self.data.cracked, "Cracked")
    if crackedLabel then
        table.insert(labels, crackedLabel)
    end

    local qualityLabel = PotteryTooltips.getQualityLabel(self.data.quality, { includeWhenNil = false })
    if qualityLabel then
        table.insert(labels, qualityLabel)
    end
    return labels
end

---Update temperature (and glow) based on an optional nearby heat source
---@param heatSource tes3reference|nil
function FiredPottery:updateHeat(heatSource)
    logger:trace("FiredPottery:updateHeat() called")
    local heated = self:getHeatedItem()
    if not heated then
        return
    end

    local now = tes3.getSimulationTimestamp()
    local lastUpdate = heated.data.lastTemperatureUpdate or now
    local hoursElapsed = now - lastUpdate
    if hoursElapsed < 0 then
        hoursElapsed = 0
    end

    local recipe = (self.reference and self.reference.baseObject)
        and PotteryRecipe.getRecipeByFiredItemId(self.reference.baseObject.id)
        or nil
    local resistance = recipe and recipe.breakResistance or 0.0

    local updateOptions = self:getHeatUpdateOptions(heated)
    local stepHours = 0.25

    local contact = PotteryHeat.snapshotContact(heatSource)
    local targetHeatAt = PotteryHeat.contactCurve(heated.data.lastHeatSourceSnapshot, contact, lastUpdate)
    local previous = heated.data.lastHeatSourceSnapshot
    local position = self.reference.position
    local cell = self.reference.cell and self.reference.cell.id
    local placement = self.data.lastHotPlacement
    local moved = placement and (placement.x ~= position.x or placement.y ~= position.y
        or placement.z ~= position.z or placement.cell ~= cell)
    local departed = moved and previous and previous.sourceKey and (not contact or previous.sourceKey ~= contact.sourceKey)
    local previousChamber = departed and previous.isChamber and PotteryHeat.findPreviousChamber(previous)
    local uncertain = departed and previous.isChamber and not previousChamber
    if departed and not uncertain then
        local oldHeatAt = HeatCurve.makeIntervalHeatFn(previous, previous, lastUpdate)
        if previousChamber then
            oldHeatAt = PotteryHeat.contactCurve(previous, PotteryHeat.snapshotContact(previousChamber), lastUpdate)
        end
        heated:advance(hoursElapsed, {
            stepHours = stepHours,
            targetHeatAt = oldHeatAt,
            startTimestamp = lastUpdate,
        })
        hoursElapsed = 0
        self.data.lastHotPlacement = nil
        local chance = PotteryDamage.calculateRemovalShockChance{
            currentTemperature = heated:getCurrentTemperature(),
            targetTemperature = HeatCurve.heatAt(contact, 0),
            firingMinTemp = Campfire.STAGES.firing.minTemp,
            breakResistance = resistance,
            quality = self.data.quality,
            tempered = self.data.tempered,
        }
        if chance > 0 and math.random() < chance then
            local replaced = PotteryBreaking.breakPottery{
                reference = self.reference,
                recipe = recipe,
                shouldNotifyPlayer = true,
                decals = self:getDecals(),
            }
            if replaced then
                self.reference = nil
                return
            end
        end
    end

    heated:advance(hoursElapsed, {
        stepHours = stepHours,
        targetHeatAt = targetHeatAt,
        updateOptions = updateOptions,
        startTimestamp = lastUpdate,
        onStep = function(_, e)
            if not self.reference then
                return false
            end
            logger:trace(
                "FiredPottery heat step: dt=%.3fh oldTemp=%.2f targetHeat=%.2f newTemp=%.2f",
                e.dtHours,
                e.oldTemperature,
                e.targetHeat or 0,
                e.newTemperature
            )



            -- Check if pottery has reached firing temperature and contains liquid
            if e.newTemperature >= Campfire.STAGES.firing.minTemp then
                logger:trace("Boil check: Pottery reached firing temperature: %.2f", e.newTemperature)
                local liquidContainer = LiquidContainer.createFromReference(self.reference)
                if liquidContainer and liquidContainer:hasWater() then
                    logger:debug("Boiling away liquid from pottery at firing temperature (%.2f)", e.newTemperature)
                    liquidContainer:empty()
                    tes3.messageBox("The liquid in the %s boils away completely.", self.reference.baseObject.name or "pottery")
                else
                    logger:trace("Boil check: No liquid to boil away.")
                end
            end

            return true
        end,
    })

    if not self.reference then
        return
    end

    local stillHot = heated:getCurrentTemperature() >= Campfire.STAGES.firing.minTemp
    -- Retain the last confirmed placement through a temporary scene-data gap.
    if uncertain and not contact and stillHot then return end

    -- Persist heat-source presence/snapshot for the next update.
    heated.data.lastHadHeatSource = heatSource and true or nil
    heated.data.lastHeatSourceSnapshot = contact
    if contact and stillHot then
        self.data.lastHotPlacement = { x = position.x, y = position.y, z = position.z, cell = cell }
    else
        self.data.lastHotPlacement = nil
        self:clearDataIfEmpty()
    end

    heated:clearDataIfEmpty()
end

---Update heat/glow for fired items that should not retain FiredPottery data.
---Uses HeatedItem only and skips damage/decoration mechanics.
---@param reference tes3reference
---@param heatSource tes3reference|nil
function FiredPottery.updateHeatSimple(reference, heatSource)
    if not reference or not reference.supportsLuaData then
        return
    end

    local heated = HeatedItem:new{
        reference = reference,
        tempChangeRate = FiredPottery.TEMP_CHANGE_RATE,
    }
    if not heated then
        return
    end

    local now = tes3.getSimulationTimestamp()
    local lastUpdate = heated.data.lastTemperatureUpdate or now
    local hoursElapsed = now - lastUpdate
    if hoursElapsed < 0 then
        hoursElapsed = 0
    end

    local contact = PotteryHeat.snapshotContact(heatSource)
    local targetHeatAt = PotteryHeat.contactCurve(heated.data.lastHeatSourceSnapshot, contact, lastUpdate)

    heated:advance(hoursElapsed, {
        stepHours = 0.25,
        targetHeatAt = targetHeatAt,
        updateOptions = {
            onHeatUpdated = function(h)
                h:updateVisuals()
            end,
        },
        startTimestamp = lastUpdate,
    })

    heated.data.lastHadHeatSource = heatSource and true or nil
    heated.data.lastHeatSourceSnapshot = contact
    heated:clearDataIfEmpty()
end

---@param data Ashfall.FiredPotteryData
---@param recipe Ashfall.PotteryRecipe?
---@return Ashfall.Clay.PotteryDecals[]
local function firedDecals(data, recipe)
    local decals = {}
    local decoration = Decoration.getDecoration(data.decorationId)
    if decoration then
        table.insert(decals, decoration:getFiredDecal())
    end
    -- As on a fresh impact, the cracks must render above the finish.
    if data.cracked then
        table.insert(decals, PotteryDecals.getCrackDecal(data.crackVariant, recipe))
    end
    return decals
end

function FiredPottery:getDecals()
    return firedDecals(self.data, PotteryRecipe.getRecipeByFiredItemId(self.item.id))
end

-- A hanging pot is a mesh on the campfire, without a reference of its own.
---@param node niNode
---@param data Ashfall.FiredPotteryData
---@param recipe Ashfall.PotteryRecipe?
function FiredPottery.applyDecals(node, data, recipe)
    for _, decal in ipairs(firedDecals(data, recipe)) do
        decal:applyDecal(node)
    end
end

function FiredPottery:setDecals()
    if not self.reference or not self.reference.sceneNode then return end
    local recipe = PotteryRecipe.getRecipeByFiredItemId(self.item.id)
    FiredPottery.applyDecals(self.reference.sceneNode, self.data, recipe)
end

---Returns true if item is a fired pottery item
---@param item tes3item
---@return boolean
function FiredPottery.isFiredItem(item)
    logger:trace("FiredPottery.isFiredItem() called for item: %s", item and item.id or "nil")
    local isFired = PotteryRecipe.isFiredPotteryItem(item)
    if isFired then
        local recipe = PotteryRecipe.getRecipeByFiredItemId(item.id)
        if recipe and recipe.isBasic then
            isFired = false
        end
    end
    logger:trace("Is fired pottery: %s", isFired)
    return isFired
end

-- Water containers also use Ashfall's world indicator when the native
-- tooltip is absent, including while another item is on the cursor.
function FiredPottery.onActivatorTooltip(e)
    local ref = e.reference
    if not e.tooltip or not ref or not FiredPottery.isFiredItem(ref.baseObject) then return end
    local pottery = FiredPottery:new{ reference = ref }
    if not pottery then return end

    local labels = pottery:getTooltips()
    if HeatedItem.isHeatedItem(ref) then
        local heat = PotteryTooltips.getTemperatureLabel(pottery:getHeatedItem(), { kind = "fired" })
        if heat then table.insert(labels, 1, heat) end
    end
    for _, label in ipairs(labels) do
        local text = type(label) == "table" and label.text or label
        local line = e.tooltip:createLabel{ text = text }
        if type(label) == "table" and label.color then line.color = label.color end
    end
end

---If pottery, add cracked status to tooltip
---@param e uiObjectTooltipEventData
function FiredPottery.onUiObjectTooltip(e)
    if not FiredPottery.isFiredItem(e.object) then
        return
    end

    local pottery = FiredPottery:new{ item = e.object, itemData = e.itemData, reference = e.reference }
    if pottery then
        PotteryTooltips.addLabelsToTooltip(e.tooltip, pottery:getTooltips())
    end
end

return FiredPottery

local common = require ("mer.ashfall.common.common")
local skillsConfig = require("mer.ashfall.config.skillConfigs")
local logger = common.createLogger("cooking")
local LiquidContainer = require("mer.ashfall.liquid.LiquidContainer")
local HeatCurve = require("mer.ashfall.heat.HeatCurve")
local Campfire = require("mer.ashfall.camping.campfire.Campfire")
local HeatUtil = require("mer.ashfall.heat.HeatUtil")
local foodConfig = common.staticConfigs.foodConfig
local hungerController = require("mer.ashfall.needs.hungerController")
local patinaController = require("mer.ashfall.camping.patinaController")
local ReferenceController = require("mer.ashfall.referenceController")
local StaggeredRefProcessor = require("mer.ashfall.common.StaggeredRefProcessor")
----------------------------
--Grilling
-----------------------------


--How much fuel level affects grill cook speed
local function calculateCookMultiplier(heatLevel)
    return 350 * math.min(math.remap(heatLevel, 0, 10, 0, 2.5), 2.5)
end

--How much ingredient weight affects grill cook speed
local function calculateCookWeightModifier(ingredObject)
    return math.clamp(math.remap(ingredObject.weight, 1, 2, 1, 0.5), 0.25, 4.0)
end

local function addGrillPatina(campfire,interval)
    if campfire.sceneNode and campfire.data.grillId then

        local grillNode = campfire.sceneNode:getObjectByName("ATTACH_STAND")
            or campfire.sceneNode:getObjectByName("ATTACH_GRILL")
        local patinaAmount = campfire.data.grillPatinaAmount or 0
        local newAmount = math.clamp(patinaAmount+ interval * 100, 0, 100)
        local didAddPatina = patinaController.addPatina(grillNode, newAmount)
        if didAddPatina then
            campfire.data.grillPatinaAmount = newAmount
            logger:trace("Added patina to %s node, new amount: %s",grillNode, campfire.data.grillPatinaAmount)
        else
            logger:trace("Mesh incompatible with patina mechanic, did not apply")
        end
    end
end

---For fire spells, mages with a high destruction skill
--- Can reduce the chance of burning food.
local function getDestructionBurnChanceMultiplier()
    local destructionSkill = math.clamp(tes3.mobilePlayer.skills[tes3.skill.destruction + 1].current, 0, 80)
    local destructionEffect = math.remap(destructionSkill, 0, 80, 1.5, 0.3)
    return destructionEffect
end

--Get the burn chance multiplier from a campfire
---@param campfire tes3reference
---@return number
local function getGrillBurnChanceMultiplier(campfire)
    --Chance to burn lower if campfire has a grill
    local grillEffect = campfire.data.hasGrill and 0.25 or 1
    --but wooden grills aren't as good
    local grillId = campfire.data.grillId
    if grillId then
        logger:debug("grillId: %s", grillId)
        local grillData = common.staticConfigs.grills[grillId:lower()]
        if grillData and grillData.materials then
            logger:debug("Using bushcrafted grill")
            grillEffect = 0.5
        end
    end
    return grillEffect
end

---@return number survivalEffect The effect of survival skill on burn chance
local function getSurvivalBurnChanceMultiplier()
    local survivalSkill = common.skills.survival.current
    --Lower survival skill increases burn chance
    local survivalEffect = math.remap(survivalSkill, 0, 100, 1.0, 0.5)
    return survivalEffect
end

--Check whether the player burns the food based on survival skill and whether campfire has grill
---@param burnChanceMultiplier number
local function checkIfBurned(burnChanceMultiplier)
    local burnChance = 1
    --Roll for burn chance
    local roll = math.random()
    local burnChance = burnChance * burnChanceMultiplier
    logger:debug("burnChanceMultiplier: %s", burnChanceMultiplier)
    logger:debug("Burn chance: %s", burnChance)
    logger:debug("Roll: %s", roll)
    if roll < burnChance then
        logger:debug("Burned")
        return true
    else
        logger:debug("Did not burn")
        return false
    end
end


---@param ingredReference tes3reference # The ingredient reference to cook
---@param showMessage boolean #Whether to show the "is fully cooked" message
local function doCook(ingredReference, showMessage)
    ingredReference.data.grillState = "cooked"
    ingredReference.data.cookedAmount = 100
    tes3.playSound{ sound = "potion fail", pitch = 0.7, reference = ingredReference }
    common.skills.survival:exercise(skillsConfig.survival.grill.skillGain)
    event.trigger("Ashfall:ingredCooked", { reference = ingredReference})
    if showMessage then
        tes3.messageBox("%s is fully cooked.", ingredReference.object.name)
    end
end

---@param ingredReference tes3reference # The ingredient reference to burn
---@param showMessage boolean #Whether to show the "has become burnt" message
local function doBurn(ingredReference, showMessage)
    if ingredReference.data.grillState == "burnt" then
        return
    end
    ingredReference.data.grillState = "burnt"
    ingredReference.data.cookedAmount = 100
    tes3.playSound{ sound = "potion fail", pitch = 0.9, reference = ingredReference }
    event.trigger("Ashfall:ingredCooked", { reference = ingredReference})
    if showMessage then
        tes3.messageBox("%s has become burnt.", ingredReference.object.name)
    end
end


---@param e { reference: tes3reference, burnChanceMultiplier: number, showMessage: boolean }
local function attemptCook(e)
    local burnChanceMultiplier = e.burnChanceMultiplier or 1
    local showMessage = e.showMessage ~= false
    if checkIfBurned(burnChanceMultiplier) then
        doBurn(e.reference, showMessage)
    else
        doCook(e.reference, showMessage)
    end
end


-- Fuel is updated independently of ingredients. After a wait the fire
-- may already be out. Use the previous sample until the next timestamp.
local function advanceGrilling(ref, fire, snapshot, hours)
    if hours <= 0 then return end
    local data = ref.data
    local weight = calculateCookWeightModifier(ref.object)
    local limit = hungerController.getBurnLimit()
    local amount = (data.cookedAmount or 0) + (ref.tempData.ashfallOvercook or 0)
    local elapsed = 0
    -- Do not round the last fraction of a log down to zero during a long wait.
    if not snapshot.isInfinite and snapshot.burnPerHour > 0 then
        hours = math.min(hours, snapshot.fuelLevel / snapshot.burnPerHour)
    end
    -- The midpoint gives the exact average for a steadily declining fire.
    -- Short slices also follow bellows decay, the cooking speed cap and burnout.
    while elapsed < hours and amount < limit do
        local dt = math.min(0.025, hours - elapsed)
        local heat = HeatCurve.heatAt(snapshot, elapsed + dt / 2)
        if heat <= 0 then break end
        amount = amount + dt * calculateCookMultiplier(heat) * weight
        elapsed = elapsed + dt
    end
    -- Inventory bars and resale prices expect 0–100. Track extra exposure
    -- separately for as long as the cooked item stays on this grill.
    data.cookedAmount = math.min(amount, 100)
    ref.tempData.ashfallOvercook = amount > 100 and amount - 100 or nil
    local showMessage = hours <= 0.01
    if amount >= limit then
        doBurn(ref, showMessage)
    elseif amount >= 100 and data.grillState ~= "cooked" then
        attemptCook{
            reference = ref,
            burnChanceMultiplier = getGrillBurnChanceMultiplier(fire) * getSurvivalBurnChanceMultiplier(),
            showMessage = showMessage,
        }
    end
end

---@param ref tes3reference
local function updateGrillFoodHeatSource(ref)
    if not ref.supportsLuaData then return end
    local temp = ref.tempData
    local previous = temp.ashfallGrillHeat
    local fire = common.helper.getHeatFromBelow(ref, "strong")
    if not fire and not previous then return end
    if fire ~= temp.ashfallHeatSource then temp.ashfallOvercook = nil end
    local data = ref.data
    if previous and fire and temp.ashfallHeatSource == fire
        and not data.preventBurning and data.grillState ~= "burnt" then
        advanceGrilling(ref, fire, previous, tes3.getSimulationTimestamp() - previous.timestamp)
    end

    local heat = fire and HeatUtil.getHeat(fire) or 0
    if heat <= 0 or data.preventBurning or data.grillState == "burnt" then
        temp.ashfallHeatSource = nil
        temp.ashfallGrillHeat = nil
        temp.ashfallOvercook = nil
    else
        if common.helper.isStack(ref) then
            local count = ref.attachments.variables.count
            mwscript.addItem{ reference = tes3.player, item = ref.object, count = count - 1 }
            ref.attachments.variables.count = 1
            event.trigger("Ashfall:registerReference", { reference = ref })
            tes3ui.forcePlayerInventoryUpdate()
        end
        if heat >= Campfire.STAGES.firing.minTemp then
            doBurn(ref, true)
            temp.ashfallHeatSource = nil
            temp.ashfallGrillHeat = nil
        else
            if temp.ashfallHeatSource ~= fire then
                tes3.messageBox{ message = string.format("%s begins to cook.", ref.object.name) }
                tes3.playSound{ sound = "potion fail", pitch = 0.8, reference = ref }
            end
            temp.ashfallHeatSource = fire
            temp.ashfallGrillHeat = HeatCurve.snapshotFuelConsumer(fire, "strong")
        end
    end
    if tes3.getPlayerTarget() == ref then
        tes3ui.refreshTooltip()
    end
end

local function grillFoodItem(ref)
    if ref.supportsLuaData and ref.tempData.ashfallHeatSource then
        updateGrillFoodHeatSource(ref)
    end
end

-- Refresh the heat after last-minute refuelling. Either the normal timers
-- or the rest event may run first on resume. Both consume the same sample.
event.register("calcRestInterrupt", function()
    ReferenceController.iterateReferences("grillableFood", updateGrillFoodHeatSource)
end)
event.register("Ashfall:RestFinished", function()
    ReferenceController.iterateReferences("grillableFood", grillFoodItem)
end)

---@param processor StaggeredRefProcessor
local function fillProcessor(processor)
    logger:trace("Filling processor: %s", processor)
    ReferenceController.iterateReferences("grillableFood", function(ref)
        logger:trace("Adding grillable food to processor: %s", ref)
        processor:add(ref)
    end)
end

local heatSourceProcessor = StaggeredRefProcessor.new{
    callback = updateGrillFoodHeatSource,
    interval = 0.1,
    refsPerFrame = 1,
    removeAfterProcessing = false,
    onEmpty = fillProcessor,
}

local grillFoodProcessor = StaggeredRefProcessor.new{
    callback = grillFoodItem,
    interval = 0.1,
    refsPerFrame = 5,
    removeAfterProcessing = false,
    onEmpty = fillProcessor,
}

event.register("loaded", function()
    ReferenceController.iterateReferences("grillableFood", updateGrillFoodHeatSource)

    heatSourceProcessor:stop()
    heatSourceProcessor:clear()
    fillProcessor(heatSourceProcessor)
    heatSourceProcessor:start()

    grillFoodProcessor:stop()
    grillFoodProcessor:clear()
    fillProcessor(grillFoodProcessor)
    grillFoodProcessor:start()
end)

local function doPlaced(ref)
    if ref.supportsLuaData and foodConfig.getGrillValues(ref.object) then
        ref.data.preventBurning = nil
        ref.data.lastCookUpdated = nil -- Legacy saves stored the timer on the item.
        updateGrillFoodHeatSource(ref)
    end
end

--Place food on a grill or into a pot
local function foodPlaced(e)
    if e.reference and e.reference.object then
        local isIngredient = e.reference.object.objectType == tes3.objectType.ingredient
        if not isIngredient then return end
        local safeRef = tes3.makeSafeObjectHandle(e.reference)
        timer.frame.delayOneFrame(function()
            if safeRef and safeRef:valid() then
                doPlaced(safeRef:getObject())
            end
        end)
    end
end
event.register("referenceActivated" , foodPlaced)


local function clearUtensilData(e)
    e.utensil = nil
    e.ladle = nil
    e.utensilId = nil
    e.utensilData = nil
    e.utensilPatinaAmount = nil
    e.utensilPottery = nil
    e.waterCapacity = nil
end

--Empty a cooking pot or kettle, reseting all data
local function clearCampfireUtensilData(e)

    logger:debug("Clearing Utensil Data")
    local campfire = e.campfire
    LiquidContainer.createFromReference(campfire):empty()

    if e.removeUtensil then
        clearUtensilData(campfire.data)
    end
    event.trigger("Ashfall:UpdateAttachNodes", { reference = campfire})
end
event.register("Ashfall:Campfire_clear_utensils", clearCampfireUtensilData)


local function doFireVfx(ingredRef)
    tes3.createVisualEffect {
        position = ingredRef.position,
        object = "VFX_DestructHit",
        lifespan = 1,
        scale = 0.1,
        verticalOffset = -80
    }
end

---Cook food by casting an on-touch fire spell at it
---@param e magicCastedEventData
local function onMagicCasted(e)
    if e.caster ~= tes3.player then return end
    local isFireTouch
    for _, effect in ipairs(e.source.effects) do
        if effect.rangeType == tes3.effectRange.touch then
            if effect.id == tes3.effect.fireDamage then
                isFireTouch = true
                break
            end
        end
    end
    if not isFireTouch  then return end

    logger:debug("%s", isFireTouch and "Cast fire" or "Cast frost")
    local target = tes3.getPlayerTarget()
    local isGrillable = target
        and common.staticConfigs.foodConfig.getGrillValues(target.object)
        and not common.helper.isStack(target)
        and target.data
        and target.data.grillState ~= "burnt"
        and target.data.grillState ~= "cooked"

    if target and isGrillable then
        local burnChanceMulti = getDestructionBurnChanceMultiplier()
        attemptCook{
            reference = target,
            burnChanceMultiplier = burnChanceMulti,
            showMessage = true
        }
        doFireVfx(target)
    end
end
event.register("magicCasted", onMagicCasted)


---Cook food by shooting fire at it
---@param e projectileExpireEventData
event.register("projectileExpire", function(e)
    if not (e.mobile.reference and e.mobile.spellInstance) then return end
    local isFireSpell
    local rangeFeet = 1
    for _, effect in ipairs(e.mobile.spellInstance.source.effects) do
        if effect.rangeType == tes3.effectRange.target then
            rangeFeet = effect.radius
            if effect.id == tes3.effect.fireDamage then
                isFireSpell = true
                break
            end
        end
    end
    if not isFireSpell then return end
    logger:debug("on target %s spell expired", isFireSpell and "fire" or "frost")
    local spellRef = e.mobile.reference
    ---@param ingredReference tes3reference
    ReferenceController.iterateReferences("grillableFood", function(ingredReference)
        local uncooked = ingredReference.sceneNode
            and ingredReference.data
            and ingredReference.data.grillState ~= "burnt"
            and ingredReference.data.grillState ~= "cooked"

        if uncooked and not common.helper.isStack(ingredReference) then
            local distance = ingredReference.position:distance(spellRef.position)
            -- Convert feet to units
            -- 64 units = 1 yard = 3 feet
            local rangeYards = rangeFeet / 3
            local rangeUnits = rangeYards * 64
            logger:debug("Distance: %s, spell range: %s", distance, rangeUnits)
            if distance < rangeUnits then
                local burnChanceMulti = getDestructionBurnChanceMultiplier()
                attemptCook{
                    reference = ingredReference,
                    burnChanceMultiplier = burnChanceMulti,
                    showMessage = true
                }
                doFireVfx(ingredReference)
            end
        end
    end)
end)

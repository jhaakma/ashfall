

---@class Ashfall.Interop
local Interop = {}

local branchInterop = require "mer.ashfall.branch.branchInterop"

local common = require("mer.ashfall.common.common")
local logger = common.createLogger("interop")
local staticConfigs = common.staticConfigs
local foodConfig = staticConfigs.foodConfig
local ratingsConfig = require('mer.ashfall.tempEffects.ratings.ratingsConfig')
local climateConfig = require('mer.ashfall.config.weatherRegionConfig')
local teaConfig = require('mer.ashfall.config.teaConfig')
local ActivatorController = require("mer.ashfall.activators.activatorController")
local Activator = require("mer.ashfall.activators.Activator")
local WoodAxe = require("mer.ashfall.items.woodaxe")
local backpackConfig = require("mer.ashfall.items.backpack.config")
local overrides = require("mer.ashfall.config.overrides")
local LiquidContainer = require("mer.ashfall.liquid.LiquidContainer")

local function listValidActivatorTypes()
    local message = '\n'
    local seen = {}
    -- Collect unique types from all registered activators
    for _, activator in pairs(Activator.registeredActivators) do
        if activator.type and not seen[activator.type] then
            seen[activator.type] = true
            message = message .. '\n' .. activator.type
        end
    end
    return message
end

local function listValidWaterContainers()
    local message = '\n'
    for typeString, _ in pairs(staticConfigs.bottleConfig) do
        message = message .. '\n' .. typeString
    end
    return message
end

local function listValidFoodTypes()
    local message = '\n'
    for typeString, _ in pairs(foodConfig.type) do
        message = message .. '\n' .. typeString
    end
    return message
end

local function listValidClimateTypes()
    local message = '\n'
    for typeString, _ in pairs(climateConfig.climate) do
        message = message .. '\n' .. typeString
    end
    return message
end



--Block or unblock hunger, thirst and sleep
Interop.blockNeeds = function()
    if common.data then
        common.data.blockNeeds = true
        return true
    end
end

Interop.unblockNeeds = function()
    if common.data then
        common.data.blockNeeds = false
        return true
    end
end

--block or unblock sleep
Interop.blockSleepLoss = function()
    if common.data then
        common.data.blockSleepLoss = true
        return true
    end
end

Interop.unblockSleepLoss = function()
    if common.data then
        common.data.blockSleepLoss = false
        return true
    end
end

--block or unblock hunger
Interop.blockHunger = function()
    if common.data then
        common.data.blockHunger = true
        return true
    end
end

Interop.unblockHunger = function()
    if common.data then
        common.data.blockHunger = false
        return true
    end
end

--block or unblock thirst
Interop.blockThirst = function()
    if common.data then
        common.data.blockThirst = true
        return true
    end
end
Interop.unblockThirst = function()
    if common.data then
        common.data.blockThirst = false
        return true
    end
end

local conditionConfig = common.staticConfigs.conditionConfig
--Getters and Setters for Conditions
Interop.getHunger = function()
    return conditionConfig.hunger:getValue()
end
Interop.setHunger = function(value)
    return conditionConfig.hunger:setValue(value)
end
Interop.getThirst = function()
    return conditionConfig.thirst:getValue()
end
Interop.setThirst = function(value)
    return conditionConfig.thirst:setValue(value)
end
Interop.getTiredness = function()
    return conditionConfig.tiredness:getValue()
end
Interop.setTiredness = function(value)
    return conditionConfig.tiredness:setValue(value)
end
Interop.getTemp = function()
    return conditionConfig.temp:getValue()
end
Interop.setTemp = function(value)
    return conditionConfig.temp:setValue(value)
end
Interop.getWetness = function()
    return conditionConfig.wetness:getValue()
end
Interop.setWetness = function(value)
    return conditionConfig.wetness:setValue(value)
end


--object registrations
Interop.registerActivatorType = function(e)
    assert(type(e.id) == 'string', "registerActivatorType: Missing id")
    assert(type(e.name) == 'string', "registerActivatorType: Missing name")
    assert(type(e.type) == 'string', "registerActivatorType: missing type")
    if e.ids then
        assert(type(e.ids) == 'table')
    end
    if e.patterns then
        assert(type(e.patterns) == 'table')
    end
    logger:debug("Registering '%s' as a new Activator Type", e.type)

    local idList = {}
    if e.ids then
        for _, id in ipairs(e.ids) do
            idList[id] = true
        end
    end
    local patternList = {}
    if e.patterns then
        for _, id in ipairs(e.patterns) do
            patternList[id] = true
        end
    end

    if Activator.registeredActivators[e.id] then
        error(string.format("registerActivatorType: %s already exists as an activator type", e.id))
    end

    Activator:new{
        id = e.id,
        name = e.name,
        type = e.type,
        ids = idList,
        patterns = patternList
    }

    return true
end


local function registerActivator(id, activatorType, usePatterns)
    assert(type(id) == 'string', "registerActivator(): Invalid id. Must be a string.")

    local activator = Activator.registeredActivators[activatorType]
    assert(activator, string.format("registerActivator(): %s is an invalid activator type. Valid types include: %s",
            activatorType, listValidActivatorTypes()))

    if usePatterns then
        activator:addPattern(id)
    else
        activator:addId(id)
    end
    logger:debug("    %s as %s", id, activatorType)
end

Interop.registerActivators = function(data, usePatterns)
    logger:debug("Registering the following activator %s: ", (usePatterns and "patterns" or "ids"))
    for id, activatorType in pairs(data) do
        registerActivator(id, activatorType, usePatterns)
    end
    return true
end

Interop.registerWaterSource = function(data)
    assert(type(data.name) == "string", "registerWaterSource(): No name string provided")
    assert(type(data.ids) == "table", "registerWaterSource(): No table of ids provided")
    local waterType = data.isDirty and "dirtyWaterSource" or "waterSource"

    local idList = {}
    for _, id in ipairs(data.ids) do
        idList[id] = true
    end
    Activator:new{
        id = data.name,
        name = data.name,
        type = waterType,
        ids = idList
    }
    return true
end

Interop.registerWaterContainers = function(e, includeOverrides)
    logger:debug("Registering the following water containers:")
    for id, data in pairs(e) do
        assert(type(id) == "string", "Water container ID must be a string.")
        id = id:lower()
        if type(data) == "table" then
            --Table for manual values
            assert(data.capacity, "Water container data must include a capacity.")
            assert(type(data.capacity) == "number", "Capacity must be a number.")
            staticConfigs.bottleList[id] = {
                capacity = data.capacity,
                weight = data.weight,
                value = data.value,
                holdsStew = data.holdsStew,
                canReheat = data.canReheat,
                emptyToPickUp = data.emptyToPickUp,
                waterMaxHeight = data.waterMaxHeight,
                waterMinHeight = data.waterMinHeight,
                minSteamHeight = data.minSteamHeight,
                waterMaxScale = data.waterMaxScale,
                waterScales = data.waterScales,
            }
            logger:debug("    %s: { capacity: %d%s%s%s }",
                id,
                data.capacity,
                data.weight and string.format(", weight: %s", data.weight) or "",
                data.value and string.format(", weight: %s", data.value) or "",
                data.holdsStew and string.format(", holdsStew: %s", data.holdsStew) or ""
            )
            if data.type then
                Interop.registerUtensil{ id = id, data = data }
            end
        elseif type(data) == "number" then
            --Number for just setting a capacity
            staticConfigs.bottleList[id] = { capacity = data }
            logger:debug("    %s: { capacity: %s }", id, data)
        elseif type(data) == "string" then
            --String for using existing bottle type
            local thisBottleConfig = staticConfigs.bottleConfig[data]

            assert(
                thisBottleConfig,
                string.format("%s is not a valid water container type. Valid types include: %s",
                    data, listValidWaterContainers())
            )

            --add to config
            staticConfigs.bottleList[id] = {
                capacity = thisBottleConfig.capacity,
                holdsStew = thisBottleConfig.holdsStew,
                value = includeOverrides and thisBottleConfig.value or nil,
                weight = includeOverrides and thisBottleConfig.weight or nil,
            }
            local finalConfig = staticConfigs.bottleList[id]
            logger:debug("    %s: { capacity: %d%s%s }",
                id,
                finalConfig.capacity,
                finalConfig.weight and string.format(", weight: %s", finalConfig.weight) or "",
                finalConfig.value and string.format(", weight: %s", finalConfig.value) or "",
                finalConfig.holdsStew and string.format(", holdsStew: %s", finalConfig.holdsStew) or ""
            )
        end
        Activator.registeredActivators.waterContainer:addId(id)
    end
    return true
end



Interop.registerFoods = function(data)
    logger:debug("Registering the following food items: ")
    for id, foodType in pairs(data) do
        assert(type(id) == "string", "Water container ID must be a string.")
        assert(foodConfig.type[foodType], string.format("%s is not a valid food type. Valid types include: %s", foodType, listValidFoodTypes() ))

        foodConfig.addFood(id, foodType)
        logger:debug("    %s: %s", id, foodType)
    end
    return true
end


Interop.registerHeatSources = function(data)
    logger:debug("Registering the following heat sources: ")
    for id, temp in pairs(data) do
        assert(type(id) == "string", "RegisterHeatSources: id must be a string")
        assert(type(temp) == "number", "RegisterHeatSources: temp value must be a number")
        staticConfigs.heatSourceValues[id:lower()] = temp
        logger:debug("    %s: %s", id, temp)
    end
end

Interop.registerTeas = function(data)
    for id, teaData in pairs(data) do
        assert(type(id) == 'string', "id must be a valid string")
        assert(type(teaData.teaName) == 'string', "teaData.teaName must be a string")
        assert(type(teaData.teaDescription) == 'string', "teaData.teaDescription must be a string")
        assert(type(teaData.effectDescription) == 'string', "teaData.effectDescription must be a string")
        local spell = teaData.spell
        if spell then
            assert(type(spell.id) == 'string', "spell id must be string")
            assert(type(spell.effects) == 'table', "Spell effects must be table")
        end
        teaConfig.teaTypes[id:lower()] = teaData
    end
    return true
end

--Survival skill
Interop.progressSurvivalSkill = function(amount)
    if common.skills.survival then
        common.skills.survival:exercise(amount)
        assert(type(amount) == 'number', "progressSurvivalSkill: amount must be a number")
        logger:debug("Progressing skill by %s points", amount)
        return true
    end
end

Interop.getSurvivalSkill = function()
    if common.skills.survival then
        local skillValue = common.skills.survival.current
        logger:debug("getSurvivalSkill: Getting survival skill: %s", skillValue)
        return skillValue
    end
end

--Weather
Interop.registerClimates = function(e)
    logger:debug("Registering climate data for the following regions: ")
    for region, data in pairs(e) do
        region = region:lower()
        if type(data) == 'table' then
            assert(data.min, "Missing min climate value.")
            assert(data.max, "Missing max climate value.")
            climateConfig.regions[region] = data
            logger:debug("    %s: { min: %d, max: %d }", region, data.min, data.max)
        elseif type(data) == 'string' then
            local climateType = data:lower()
            local climateData = climateConfig.climate[climateType]
            assert(climateData, string.format("Invalid Climate type. Must be ones of the following: %s", listValidClimateTypes()))
            climateConfig.regions[region] = climateData
            logger:debug("    %s: { min: %d, max: %d }", region, climateData.min, climateData.max)
        else
            logger:error("Invalid climate data. Must be a table with min/max values, a string matching the following: " .. listValidClimateTypes())
        end
    end
    return true
end

Interop.getSunlight = function()
    return common.data and common.data.sunTemp or 0
end

Interop.getSunlightNormalized = function()
    local normalisedSunlight = 0
    if common.data then
        normalisedSunlight = math.clamp( (common.data.sunTemp / common.staticConfigs.maxSunTemp), 0, 1)
    end
    return normalisedSunlight
end

Interop.registerTreeBranches = branchInterop.registerTreeBranches

Interop.registerOverrides = function(data)
    local success = true
    for id, override in pairs(data) do
        if type(override) == 'table' then
            --check override has a weight or value field
            assert(override.weight or override.value, "Override must have a weight or value field")
            logger:debug("Registering override for %s", id)
            overrides[id] = override

        else
            logger:error("Invalid override data. Must be a table.")
            success = false
        end
    end
    return success
end

---@param data { id: string, data: Ashfall.UtensilConfig|Ashfall.waterContainerData }
Interop.registerUtensil = function(data)
    local id = data.id
    local utensilData = data.data
    logger:debug("Registering utensil %s", id)
    if utensilData.type == "kettle" or utensilData.type == "cookingPot" then
        staticConfigs.utensils[id:lower()] = utensilData
        staticConfigs.bottleList[id:lower()] = utensilData
        staticConfigs[utensilData.type .. "s"][id] = utensilData
        Activator.registeredActivators[utensilData.type]:addId(id)
    elseif utensilData.type == "grill" then
        staticConfigs.grills[data.id:lower()] = utensilData
        staticConfigs.groundUtensils[data.id:lower()] = utensilData
    end
end

Interop.bushcrafting = require("mer.ashfall.bushcrafting.config")

Interop.LiquidContainer = require("mer.ashfall.liquid.LiquidContainer")

Interop.isPlayerNearCampfire = function(maxDistance)
    return common.helper.getPlayerNearLitCampfire{
        maxDistance = maxDistance
    }
end

local Cushion = require("mer.ashfall.items.cushion")
Interop.registerCushion = Cushion.register

local tentConfig = require("mer.ashfall.items.tents.tentConfig")
Interop.getMiscTentIds = function ()
    local tentIds = {}
    for miscId in pairs(tentConfig.tentMiscToActiveMap) do
        table.insert(tentIds, miscId)
    end
    return tentIds
end
Interop.getMiscTentCoverIds = function ()
    local tentCoverIds = {}
    for miscId in pairs(tentConfig.coverToMeshMap) do
        table.insert(tentCoverIds, miscId)
    end
    return tentCoverIds
end

----------------------------------------
--- Wood Axes
----------------------------------------

-- Get a list of registered woodAxe IDs
Interop.getWoodAxeIds = function()
    return table.copy(WoodAxe.harvestConfig)
end

Interop.getBackPackWoodAxeIds = function()
    return table.copy(backpackConfig.woodAxes)
end

---@param data { id: string, registerForBackpacks: boolean }[]
function Interop.registerWoodAxes(data)
    logger:info("Registering Wood Axes")
    for _, v in pairs(data) do
        if type(v) == "string" then
            logger:trace("as string")
            WoodAxe.registerForHarvesting(v)
        elseif type(v) == "table" then
            logger:trace("as table")
            local id = v.id
            assert(id)
            WoodAxe.registerForHarvesting(id)
            if v.registerForBackpacks then
                logger:trace("Register for backpacks")
                WoodAxe.registerForBackpack(id)
            end
        else
            logger:error("Invalid values passed to registerWoodAxes")
        end
    end
    return true
end


---@param data { id: string }
function Interop.registerSunshade(data)
    common.helper.registerSunshade(data.id)
end

local Campfire = require("mer.ashfall.camping.campfire.Campfire")
---@param data Ashfall.Campfire.CampfireData
function Interop.registerCampfire(data)
    Campfire.registerCampfire(data)
end


---------------------------------------
---- Other
---------------------------------------

Interop.getFirewoodIds = function()
    return {
        ashfall_firewood = true
    }
end


--- Check if the player has tea in their inventory
--- id: string - The id of the tea to check for. If nil, will return true if any tea is found
--- brewedOnly: boolean - (Default: true). If true, will only check for brewed tea
---@param e { id: string?, brewedOnly: boolean|nil } | nil
function Interop.hasTea(e)
    if type(e) == "string" then
        e = { id = e }
    end
    e = e or {}
    for _, stack in pairs(tes3.player.object.inventory) do
        if stack.variables then
            for _, data in pairs(stack.variables) do
                local liquid = LiquidContainer.createFromInventory(stack.object, data)
                if liquid then
                    local isTeaMethod = (e.brewedOnly == false) and liquid.isTea or liquid.isBrewedTea
                    local isTea = isTeaMethod(liquid)
                    if isTea then
                        if e.id then
                            if liquid.waterType == e.id:lower() then
                                return true
                            end
                        else
                            return true
                        end
                    end
                end
            end
        end
    end
    return false
end

return Interop

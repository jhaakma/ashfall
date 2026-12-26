--Common
---@class Ashfall.Common
local this = {}
this.staticConfigs = require("mer.ashfall.config.staticConfigs")
this.helper = require("mer.ashfall.common.helperFunctions")
this.defaultValues = require ("mer.ashfall.MCM.defaultConfig")
this.messages = require("mer.ashfall.messages.messages")
local config = require("mer.ashfall.config").config
--set up logger
local logger = require("CraftingFramework.components.logger")
---@type CFLogger
this.log = logger.new{
    name = "Ashfall",
    modName = "Ashfall",
    moduleName = "Common",
    --outputFile = "Ashfall.log",
    logLevel = config.logLevel,
}
this.loggers = {this.log}
this.createLogger = function(serviceName)
    local logger = logger.new{
        name = "Ashfall:" .. serviceName,
        logLevel = config.logLevel,
    }
    table.insert(this.loggers, logger)
    return logger
end
this.helper.logger = this.createLogger("Helper")

--[[
    Skills
]]
---@class Ashfall.config.skills
---@field survival SkillsModule.Skill
---@field bushcrafting SkillsModule.Skill
---@field pottery SkillsModule.Skill
this.skills = {}

local function initData()
    tes3.player.data.Ashfall = tes3.player.data.Ashfall or {}
    local data = tes3.player.data.Ashfall
    data.currentStates = data.currentStates or {}
    data.wateredCells = data.wateredCells or {}
    data.trinketEffects = data.trinketEffects or {}
    data.backpacks = data.backpacks or {}
    data.woodAxesForHarvesting = data.woodAxesForHarvesting or {}
    data.woodAxesForBackpack = data.woodAxesForBackpack or {}
    data.sacks = data.sacks or {}
    data.sunshades = data.sunshades or {}
    data.clayDepositProcessedCells = data.clayDepositProcessedCells or {}
end

-- common.data is read/written many times per frame. Running initData() (which does a
-- userdata write plus 8 sub-table checks) on every access was pure overhead. The
-- Ashfall data table is only ever created (never replaced or cleared) within a
-- session, so cache its reference and only re-run initData() when the reference
-- actually changes. The identity check against the live tes3.player.data.Ashfall is
-- self-correcting across loads / new games (the player, and thus its data table, is a
-- different reference each save) without depending on load-event ordering.
local cachedData
local function getData()
    if not (tes3.player and tes3.player.data) then return nil end
    local data = tes3.player.data.Ashfall
    if data ~= nil and data == cachedData then
        return data
    end
    initData()
    cachedData = tes3.player.data.Ashfall
    return cachedData
end

---@class Ashfall.playerData
---@field temp number
---@field baseTemp number
---@field tempLimit number
---@field sunTemp number
---@field weatherTemp number
---@field fireTemp number
---@field currentStates table<string, Ashfall.Condition> A list of the current condition states
---@field wateredCells table<string, boolean> A list of cells that have been watered
---@field trinketEffects table
---@field insideTent boolean
---@field insideCoveredBedroll boolean
---@field hasTentCover boolean
---@field tentTempMulti number
---@field globalColdEffect number
---@field globalWarmEffect number
---@field isSleeping boolean
---@field isWaiting boolean
---@field recoveringFatigue boolean
---@field cellBranchList table<string, true|"minerals"> Cells with all debris or only stone and flint processed
---@field teaDrank string
---@field teaBuffTimeLeft number
---@field lastTeaBuffUpdated number
---@field stewWarmEffect number
---@field fadeBlock boolean
---@field mealTime number
---@field mealBuff number
---@field blockNeeds boolean
---@field blockHunger boolean
---@field blockThirst boolean
---@field blockSleepLoss boolean
---@field hungerEffect number
---@field thirstEffect number
---@field drinkingRain boolean
---@field drinkingWaterType string
---@field isSheltered boolean
---@field wetness number
---@field hazardTemp number
---@field sunShaded boolean
---@field nearCampfire boolean
---@field survivalEffect number
---@field lastTimeScriptsUpdated number The time in game hours at which the last update was run
---@field lastTimeTimerScriptsUpdated number The time in game hours at which the last timed update was run
---@field diedOfHunger boolean Set to true when the player is killed by hunger, to prevent the death message from showing multiple times
---@field valuesInitialised boolean Set to true when ScriptTimer updates have run at least once on this save
---@field inventorySelectTeaBrew boolean Set to true when the player is currently selecting a tea to brew
---@field backpacks table<string, boolean> a map of backpack objects which are to be registered on load
---@field sunshades table<string, boolean> a map of sunshade objects which are to be registered on load
---@field sacks table<string, boolean> a map of sack objects which are to be registered as materials on load
---@field woodAxesForHarvesting table<string, boolean> a map of woodaxe objects which are to be registered for harvesting on load
---@field woodAxesForBackpack table<string, boolean> a map of woodaxe objects which are to be registered for backpack display on load
---@field inventorySelectStew boolean True while in the inventory select menu for adding ingredients to stew
---@field inventorySelectTrinket boolean True while in the inventory select menu for adding trinkets to the trinket bag
---@field clayDepositProcessedCells table<string, boolean> A mapping of terrain data to clay deposit activators
this.data = setmetatable({}, {
    __index = function(t, key)
        local data = getData()
        if not data then
            return nil
        end
        return data[key]
    end,
    __newindex = function(t, key, value)
        local data = getData()
        if not data then
            logger:error("Could not save data to player, tes3.player not available")
            return
        end
        data[key] = value
    end
})

local function doUpgrades()
    --this.log:debug("Doing upgrades from previous version")
end

--INITIALISE COMMON--
local dataLoadedOnce = false
local function onLoaded()
    doUpgrades()
    this.log:info("Common Data loaded successfully")
    event.trigger("Ashfall:dataLoaded")
    if not dataLoadedOnce then
        dataLoadedOnce = true
        event.trigger("Ashfall:dataLoadedOnce")
    end
    --Now that the data is loaded, we need to update the food/water tiles
    tes3ui.updateInventoryTiles()
end
event.register("loaded", onLoaded)


return this

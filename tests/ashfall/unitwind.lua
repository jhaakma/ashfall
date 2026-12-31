-- Stand-alone LuaJIT suite. Run from the live Data Files directory.
local testFolder = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])") or "./"
local unitwindLib = arg[1] or "MWSE/lib"
local dataFiles = arg[2] or "."
package.path = unitwindLib .. "/?/init.lua;" .. unitwindLib .. "/?.lua;"
    .. "./MWSE/core/lib/?.lua;" .. package.path

local function deepcopy(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for key, child in pairs(value) do
        copy[key] = deepcopy(child)
    end
    return copy
end
table.deepcopy = table.deepcopy or deepcopy

local UnitWind = require("unitwind")
local suite = UnitWind.new{ highlight = false }
suite:start("Ashfall regressions")

-- Load actual mod modules in a fresh environment without sharing package.loaded.
local function ashfallLoader(globals, modules)
    local environment = setmetatable(globals, { __index = _G })
    function environment.require(name)
        if modules[name] then return modules[name] end
        local prefix = "mer.ashfall."
        assert(name:sub(1, #prefix) == prefix, name)
        local shortName = name:sub(#prefix + 1)
        if not modules[shortName] then
            local path = dataFiles .. "/MWSE/mods/" .. name:gsub("%.", "/") .. ".lua"
            modules[shortName] = setfenv(assert(loadfile(path)), environment)()
        end
        return modules[shortName]
    end
    return function(name)
        return environment.require("mer.ashfall." .. name)
    end
end

local function noop() end
local function makeLogger()
    return { debug = noop, trace = noop }
end

local function restFixture(startingTiredness)
    local callbacks, timers = {}, {}
    local tiredness, awakeHungerHours, completions = startingTiredness, 0, 0
    local clock = { daysPassed = { value = 1 }, hour = { value = 10 } }
    local event = {}
    function event.register(name, callback)
        callbacks[name] = callbacks[name] or {}
        table.insert(callbacks[name], callback)
    end
    function event.unregister(name, callback)
        for i, fn in ipairs(callbacks[name] or {}) do
            if fn == callback then table.remove(callbacks[name], i) return end
        end
    end
    function event.trigger(name, data)
        for _, callback in ipairs(callbacks[name] or {}) do callback(data) end
    end
    local function inactive() return false end
    local common = {
        data = { tempLimit = 0, lastTimeScriptsUpdated = 34 },
        createLogger = makeLogger,
        helper = { getIsSleeping = inactive, getIsWaiting = inactive, getIsTraveling = inactive },
        staticConfigs = { conditionConfig = {
            temp = { states = { veryCold = {}, veryHot = {} } },
            tiredness = {
                states = { rested = { min = 20 }, exhausted = { min = 80 } },
                getValue = function() return tiredness end,
                setValue = function(_, value) tiredness = value end,
                isActive = function() return true end,
            },
        } },
    }
    local modules = {
        ["common.common"] = common,
        config = { config = { gainSleepBed = 60, gainSleepRate = 30, loseSleepRate = 60, loseSleepWaiting = 30 } },
        temperatureController = {
            calculate = noop,
            registerBaseTempMultiplier = noop,
            registerExternalHeatSource = noop,
        },
        ["needs.hungerController"] = {
            calculate = function(hours) awakeHungerHours = awakeHungerHours + hours end,
        },
    }
    for _, name in ipairs({
        "needs.needsUI", "animation.animationController", "needs.statsEffect",
        "needs.thirstController", "needs.sicknessController", "conditions.conditionController",
        "tempEffects.weather", "tempEffects.wetness", "tempEffects.torch", "tempEffects.raceEffects",
        "tempEffects.fireEffect", "tempEffects.magicEffects", "tempEffects.hazardEffects",
        "tempEffects.sunEffect", "effects.frostBreath",
    }) do
        modules[name] = { calculate = noop }
    end
    local loadAshfall = ashfallLoader({
        event = event,
        tes3 = { player = {}, mobilePlayer = {}, worldController = clock },
        timer = { simulate = "simulate", real = "real", start = function(spec) timers[spec.type] = spec.callback end },
        math = setmetatable({ clamp = function(value, low, high) return math.max(low, math.min(high, value)) end },
            { __index = math }),
    }, modules)
    loadAshfall("scriptTimer")
    event.register("Ashfall:RestFinished", function(data)
        completions = completions + 1
        suite:expect(data.hours).toBe(clock.hour.value - 10)
    end)
    event.trigger("loaded")
    return function(bed, resting, hours, timerFirst, expected)
        event.trigger("uiShowRestMenu", { scripted = bed, allowRest = resting })
        event.trigger("calcRestInterrupt", { resting = resting })
        clock.hour.value = clock.hour.value + hours
        if timerFirst then timers.simulate() end
        event.trigger("menuExit")
        event.trigger("menuExit")
        timers.simulate()
        suite:expect(tiredness).toBe(expected)
        suite:expect(awakeHungerHours).toBe(0)
        suite:expect(completions).toBe(1)
    end
end

suite:test("Ground rest accounts for hours once when the timer resumes first", function()
    restFixture(35)(false, true, 4, true, 23)
end)
suite:test("Ground rest stops at Rested when recovery crosses the threshold", function()
    restFixture(35)(false, true, 8, false, 20)
end)
suite:test("Ground rest preserves a Well Rested character's lower tiredness", function()
    restFixture(10)(false, true, 8, false, 10)
end)
suite:test("Interrupted bed rest uses elapsed hours in either callback order", function()
    for _, timerFirst in ipairs({ true, false }) do
        restFixture(35)(true, true, 1, timerFirst, 29)
    end
end)
suite:test("Waiting uses the wait rate once even if the timer resumes first", function()
    restFixture(35)(false, false, 4, true, 47)
end)

local function debrisFixture()
    local settings, queue = { enableBranchPlacement = true }, {}
    local loadAshfall = ashfallLoader({
        json = { encode = function() return "" end },
        tes3 = { objectType = { static = 1 }, getSimulationTimestamp = function() return 100 end },
    }, {
        ["common.common"] = { createLogger = makeLogger, data = { cellBranchList = {} } },
        ["common.StaggeredRefProcessor"] = { new = function()
            return { add = function(_, ref) table.insert(queue, ref.object.id) end }
        end },
        config = { config = settings },
    })
    local activator = loadAshfall("activators.Activator")
    activator:new{
        id = "stoneSource", type = "stoneSource",
        patterns = { terrain_rock = true, terrain_ashland_rock = true },
        ids = { mod_ore_bc_01 = true },
    }
    activator:new{ id = "tree", type = "tree", patterns = { ["^tree_"] = true } }
    activator:new{ id = "deadTree", type = "deadTree" }
    local config = loadAshfall("branch.branchConfig")
    local debris = loadAshfall("branch.Debris")
    local interop = loadAshfall("branch.branchInterop")
    return function(id)
        local object = { id = id }
        local reference = { object = object, baseObject = object, cell = { region = { id = "Bitter Coast Region" } } }
        suite:expect(debris.isDebrisSource(reference)).toBe(true)
        return debris.getBranchGroup(reference)
    end, config, interop, debris, settings, queue
end

suite:test("Vanilla rocks and registered stone sources cannot use wood rules", function()
    local group, config, interop = debrisFixture()
    interop.registerTreeBranches{
        treeIds = { "terrain_rock_bc_14", "mod_ore_bc_01" },
        branchIds = { "ashfall_branch_bc_01" },
    }
    for _, id in ipairs({ "terrain_rock_bc_14", "terrain_rock_wg_02", "terrain_ashland_rock_05", "mod_ore_bc_01" }) do
        suite:expect(group(id)).toBe(config.branchGroups.flint_stone)
    end
end)
suite:test("A registered stone source bypasses regional fallback without a rock ID pattern", function()
    local group, config = debrisFixture()
    suite:expect(group("mod_ore_bc_01").ids[1]).toBe(config.branchGroups.flint_stone.ids[1])
end)
suite:test("Kelp uses flint and trees retain their regional wood rules", function()
    local group, config, interop = debrisFixture()
    interop.registerTreeBranches{ treeIds = { "tree_override" }, branchIds = { "ashfall_branch_ac_01" } }
    suite:expect(group("flora_kelp_01")).toBe(config.branchGroups.flint_kelp)
    suite:expect(group("tree_wg_01")).toBe(config.branchGroups.westGash)
    suite:expect(group("tree_01")).toBe(config.branchGroups.bitterCoast)
    suite:expect(group("tree_override").ids[1]).toBe("ashfall_branch_ac_01")
end)

suite:test("Disabling branches preserves stone and kelp without rerolling them on re-enable", function()
    local _, _, _, debris, settings, queue = debrisFixture()
    local cell = { editorName = "Coast (-2, -10)" }
    function cell:iterateReferences()
        local i, ids = 0, { "tree_bc_01", "terrain_rock_bc_14", "flora_kelp_01" }
        return function()
            i = i + 1
            if not ids[i] then return end
            local obj = { id = ids[i] }
            return { object = obj, baseObject = obj, cell = cell }
        end
    end
    settings.enableBranchPlacement = false
    debris:registerDebrisSources(cell)
    debris:registerDebrisSources(cell)
    suite:expect(table.concat(queue, ",")).toBe("terrain_rock_bc_14,flora_kelp_01")
    settings.enableBranchPlacement = true
    debris:registerDebrisSources(cell)
    debris:registerDebrisSources(cell)
    suite:expect(table.concat(queue, ",")).toBe("terrain_rock_bc_14,flora_kelp_01,tree_bc_01")
end)

suite:test("Collected branches only respawn while dynamic placement is enabled", function()
    local _, _, _, debris, settings = debrisFixture()
    local branch = { disabled = true, data = { lastPickedUp = 1 }, enable = function(ref) ref.disabled = false end }
    settings.enableBranchPlacement = false
    debris:restoreDebris(branch)
    suite:expect(branch.disabled).toBe(true)
    settings.enableBranchPlacement = true
    debris:restoreDebris(branch)
    suite:expect(branch.disabled).toBe(false)
end)

dofile(testFolder .. "settings.lua")(suite, ashfallLoader, makeLogger)
for _, name in ipairs({ "needs", "world", "camp" }) do
    local run = assert(loadfile(testFolder .. name .. ".lua"))
    run(suite, dataFiles)
end

local passed = suite.totalTests > 0 and suite.testsFailed == 0
suite:finish()
assert(passed, "Ashfall UnitWind suite failed")

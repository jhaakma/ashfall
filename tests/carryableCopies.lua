-- Run from Data Files with LuaJIT. Optional arguments are UnitWind's library root and Data Files.
local lib, root = arg[1] or "MWSE/lib", arg[2] or "."
package.path = lib .. "/?/init.lua;" .. lib .. "/?.lua;MWSE/core/lib/?.lua;" .. package.path
local function deepcopy(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for key, child in pairs(value) do copy[key] = deepcopy(child) end
    return copy
end
table.deepcopy = table.deepcopy or deepcopy
local suite = require("unitwind").new{ highlight = false }
suite:start("Ashfall carryable copies")
local function noop() end

local function fixture()
    local hooks, objects = {}, {}
    local function register(name, callback, options)
        hooks[name] = hooks[name] or {}
        local callbacks = hooks[name]
        local priority = options and options.priority or 0
        local index = #callbacks + 1
        while index > 1 and callbacks[index - 1].priority < priority do index = index - 1 end
        table.insert(callbacks, index, { callback = callback, priority = priority })
    end
    local function fire(name, data)
        for _, hook in ipairs(hooks[name]) do hook.callback(data) end
    end
    local function add(id)
        local obj = { id = id, mesh = "pack_gnd.nif", parts = { {} }, objectType = 1 }
        objects[id:lower()] = obj
        return obj
    end
    local function logger() return { trace = noop, debug = noop, warn = noop, error = noop } end
    local static = { shadeEquipment = { ashfall_pack_05 = true } }
    local common = { staticConfigs = static, createLogger = logger, data = { backpacks = {}, sunshades = {} } }
    local modules = {
        ["mer.ashfall.common.common"] = common,
        ["mer.ashfall.config.staticConfigs"] = static,
        ["mer.ashfall.config"] = { config = {} },
        ["mer.ashfall.items.backpack.config"] = { backpacks = { ashfall_pack_05 = true } },
        ["mer.ashfall.items.tents.tentConfig"] = {},
        ["mer.ashfall.harvest.config"] = {},
        ["mer.ashfall.referenceController"] = {},
        ["mer.ashfall.common.tooltip"] = {},
        ["logging.logger"] = { new = logger },
        CraftingFramework = { CarryableContainer = { register = noop }, ReferenceManager = { new = noop } },
    }
    local player = { object = { equipment = {} } }
    local env = setmetatable({
        require = function(name) return assert(modules[name], name) end, include = noop,
        event = { register = register },
        tes3 = {
            player = player, objectType = { clothing = 1, armor = 2 },
            getObject = function(id) return objects[id:lower()] end,
            addClothingSlot = noop, getActiveCells = function() return {} end,
        },
        tes3ui = { registerID = noop }, tes3vector3 = { new = noop },
        tes3matrix33 = { new = function() return { fromEulerXYZ = noop } end },
    }, { __index = _G })
    local function loadModule(path)
        local chunk = assert(loadfile(root .. "/MWSE/mods/mer/ashfall/" .. path .. ".lua"))
        return setfenv(chunk, env)()
    end
    local base = add("ashfall_pack_05")
    common.helper = loadModule("common/helperFunctions")
    local backpack = loadModule("items/backpack/init")
    modules["mer.ashfall.items.backpack"] = backpack
    loadModule("integrations/carryableContainers")
    local function loadSave(backpacks, sunshades)
        common.data = { backpacks = backpacks or {}, sunshades = sunshades or {} }
        fire("loaded")
    end
    return { add = add, fire = fire, load = loadSave, base = base, player = player,
        common = common, backpack = backpack, shade = common.helper.isSunshade }
end

suite:test("Created copies inherit both properties and survive a reload of their save", function()
    local f = fixture()
    local copy = f.add("copy_a")
    f.fire("objectCreated", { copiedFrom = f.base, object = copy })
    suite:expect(f.backpack.isBackpack(copy)).toBe(true)
    suite:expect(f.shade(copy.id)).toBe(true)
    local saved = f.common.data
    f.load()
    f.load(saved.backpacks, saved.sunshades)
    suite:expect(f.backpack.isBackpack(copy)).toBe(true)
    suite:expect(f.shade(copy.id)).toBe(true)
end)

suite:test("Loading another character removes old backpack IDs before they can be copied", function()
    local f = fixture()
    local copy = f.add("copy_a")
    f.fire("objectCreated", { copiedFrom = f.base, object = copy })
    f.load()
    f.fire("objectCreated", { copiedFrom = copy, object = f.add("child") })
    suite:expect(f.common.data.backpacks.child).toBe(nil)
    suite:expect(f.backpack.isBackpack(copy)).toBe(false)
end)

suite:test("Only the loaded character's sunshades affect equipment checks", function()
    local f = fixture()
    f.add("copy_a")
    f.add("copy_b")
    f.load({}, { copy_a = true })
    f.load({}, { copy_b = true })
    suite:expect(f.shade("copy_a")).toBe(nil)
    suite:expect(f.common.staticConfigs.shadeEquipment.copy_a).toBe(nil)
    suite:expect(f.shade("copy_b")).toBe(true)
end)

suite:test("Overlapping save IDs cannot erase static registrations", function()
    local f = fixture()
    local extra = f.add("other_mod")
    f.backpack.registerBackpack(extra.id)
    f.common.helper.registerSunshade(extra.id)
    f.load({ other_mod = true }, { other_mod = true })
    local late = f.add("late")
    f.fire("objectCreated", { copiedFrom = f.base, object = late })
    f.common.helper.registerSunshade(late.id)
    f.backpack.registerBackpack(late.id)
    f.load()
    for _, item in ipairs({ f.base, extra, late }) do
        suite:expect(f.backpack.isBackpack(item)).toBe(true)
        suite:expect(f.shade(item.id)).toBe(true)
    end
end)

suite:test("Missing legacy IDs are skipped while valid copies still register", function()
    local f = fixture()
    local valid = f.add("valid")
    f.load({ missing = true, valid = true }, { missing = true, valid = true })
    suite:expect(f.shade("missing")).toBe(nil)
    suite:expect(f.backpack.isBackpack(valid)).toBe(true)
    suite:expect(f.shade(valid.id)).toBe(true)
    suite:expect(f.common.data.backpacks.missing).toBe(true)
end)

suite:test("Restored copies are registered before the equipped backpack is refreshed", function()
    local f = fixture()
    local copy = f.add("Copy_A")
    local updates = 0
    local parent = { getObjectByName = noop, updateNodeEffects = noop, update = function() updates = updates + 1 end }
    f.player.sceneNode = { getObjectByName = function(_, key) if key == "Bip01 Spine1" then return parent end end,
        update = noop, updateNodeEffects = noop }
    f.player.object.equipment = { { object = copy } }
    f.load({ copy_a = true })
    suite:expect(updates).toBe(1)
    f.load()
    suite:expect(updates).toBe(1)
end)

local success = suite.totalTests > 0 and suite.testsFailed == 0
suite:finish()
os.exit(success and 0 or 1)

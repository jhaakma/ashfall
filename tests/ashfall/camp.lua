local suite, dataFiles = ...

local function noop() end
local function fixture()
    local f = {
        player = { data = {} }, companion = { data = {} },
        hunger = 10, thirst = 10, wood = 1, removed = 0, now = 14,
        config = { enableHunger = true, enableThirst = true, modifierHotKey = {}, stewBaseCost = 5 },
        fire = { supportsLuaData = true, tempData = {}, object = { id = "fire" }, baseObject = { id = "fire" },
            data = { isLit = true, fuelLevel = 1, lastFuelUpdated = 2 }, deleteDynamicLightAttachment = noop },
    }
    local function delay(fn) table.insert(f.queue, fn) end
    f.queue = {}
    function f.advance()
        local pending = f.queue
        f.queue = {}
        for _, fn in ipairs(pending) do fn() end
    end
    local callbacks = {}
    local event = {}
    function event.register(key, fn)
        callbacks[key] = callbacks[key] or {}
        table.insert(callbacks[key], fn)
    end
    function event.trigger(key, params)
        if key == "Ashfall:eatStew" and f.blockMeal then return end
        for _, fn in ipairs(callbacks[key] or {}) do
            if fn(params) == false then return false end
        end
    end
    f.trigger = event.trigger
    event.register("Ashfall:DrinkTea", function(e) f.tea = e end)
    event.register("Ashfall:Campfire_clear_utensils", function(e)
        if f.modules["cooking.init"] then return end
        f.load("liquid.LiquidContainer").createFromReference(e.campfire):empty()
    end)
    local food = {
        type = { meat = "meat", vegetable = "vegetable", mushroom = "mushroom",
            seasoning = "seasoning", herb = "herb" },
        getStewBuffList = function() return { meat = { id = "hearty", stewNutrition = 1 } } end,
        getNutritionForFoodType = function() return 10 end,
        isStewNotSoup = function() return true end,
    }
    local static = {
        hotWaterHeatValue = 80, DEFAULT_EAT_AMOUNT = 20, DEFAULT_DRINK_AMOUNT = 20,
        firewoodFuelMulti = 1.5, ladles = { spare = true },
        bellows = { bellows = {} },
        utensils = { pot = { type = "cookingPot" } }, kettles = { kettle = true },
        bottleList = {
            kettle = { capacity = 100 }, pot = { capacity = 100, holdsStew = true },
            bowl = { capacity = 60, holdsStew = true },
        },
        teaConfig = { teaTypes = { herb = { teaName = "Tea" } } }, foodConfig = food,
        conditionConfig = {
            hunger = { getValue = function() return f.hunger end },
            thirst = { getValue = function() return f.thirst end },
        },
    }
    local function removeItem() f.removed = f.removed + 1 end
    local helper = {
        getGenericUtensilName = function() return "utensil" end,
        getItemCount = function() return 1 end, removeItem = removeItem,
        getUpdateIntervalInSeconds = function() return 1 end, getIsBlocked = noop,
        reduceReferenceStack = function() removeItem() return 0 end,
        showInventorySelectMenu = function(e) e.callback({ item = { id = "herb" } }) end,
        createSliderPopup = function(e) f.slider = e end,
        clampmap = function() return 1 end, isInnkeeper = function() return true end,
        calculateStewBuffStrength = function() return 10 end,
        calculateStewWarmthBuff = function() return 15 end,
        calculateStewBuffDuration = function(heat) return (heat or 0) >= 80 and 12 or 6 end,
    }
    local common = {
        data = {}, staticConfigs = static, helper = helper, messages = {},
        skills = { survival = { current = 0, exercise = noop } },
        createLogger = function() return { debug = noop, trace = noop, info = noop, error = noop } end,
    }
    f.common = common
    local globals = setmetatable({
        table = setmetatable({ copy = function(from, to)
            to = to or {}
            for key, value in pairs(from) do to[key] = value end
            return to
        end }, { __index = table }),
        niSourceTexture = { createFromPath = noop },
        event = event,
        timer = { delayOneFrame = delay, frame = { delayOneFrame = delay },
            start = function(spec) if spec.duration == 0.001 then f.tick = spec.callback end end },
        math = setmetatable({
            clamp = function(value, low, high) return math.max(low, math.min(value, high)) end,
            round = function(value) return value end, remap = function() return 1 end,
        }, { __index = math }),
        tes3 = {
            player = f.player, mobilePlayer = { personality = { current = 100 },
                friendlyActors = { { reference = f.companion } } },
            iterate = function(t) local i = 0 return function() i = i + 1 return t[i] end end,
            aiPackage = { follow = 1 }, getCurrentAIPackageId = function() return 1 end,
            objectType = { alchemy = 1 }, worldController = { inputController = { isKeyDown = noop } },
            getObject = function(id) return { id = id, name = id, effects = { {} } } end,
            makeSafeObjectHandle = function(ref)
                return { valid = function() return true end, getObject = function() return ref end }
            end,
            getSimulationTimestamp = function() return f.now end, getCurrentWeather = function() return f.weather end,
            weather = { rain = 1, thunder = 2 },
            getPlayerGold = function() return f.gold or 100 end,
            messageBox = noop, addSpell = noop, removeItem = removeItem, removeSound = noop,
            playSound = function(e) if e.sound == "Torch Out" then f.torchOut = true end end,
        },
        tes3ui = { menuMode = noop, updateInventoryTiles = noop, updateContentsMenuTiles = noop, updateBarterMenuTiles = noop,
            forcePlayerInventoryUpdate = noop, showMessageMenu = function(menu) f.menu = menu end },
        mwse = { activeLuaMods = {} },
        mwscript = { addSpell = noop, removeSpell = noop, removeItem = removeItem },
    }, { __index = _G })
    local wood = {
        getCount = function() return f.wood end,
        use = function(_, n)
            local used = math.min(n, f.wood)
            f.wood = f.wood - used
            return { ashfall_firewood = used }
        end,
    }
    local merchant = { name = "Publican", disposition = 100 }
    local dialog = {
        getPropertyObject = function() return { object = merchant, reference = { object = merchant } } end,
        createTextSelect = function(_, params)
            f.service = params
            params.register = function(self, key, fn) self[key] = fn end
            return params
        end,
        registerAfter = noop,
    }
    local modules = {
        ["common.common"] = common, config = { config = f.config },
        ["config.staticConfigs"] = static, ["config.foodConfig"] = food, ["config.teaConfig"] = static.teaConfig,
        ["config.skillConfigs"] = { survival = { brewTea = { skillGain = 1 } } },
        ["bushcrafting.config"] = { customRequirements = {} }, ["clay.Brick"] = {},
        ["camping.campfire.Campfire"] = {
            getCampfire = noop, getMaxFuel = function() return 14 end,
        },
        ["camping.campfire.CampfireUtil"] = { getPlacedOnContainer = noop }, ["activators.Activator"] = {
            registeredActivators = { teaWarmer = { isActivator = function() return false end } },
        },
        ["merchants.merchantMenu"] = {
            getDialogMenu = function() return dialog end, getButtonBlock = function() return dialog end,
            getMerchantObject = function() return merchant end, guids = {},
        },
        referenceController = {
            registerReferenceController = noop,
            iterateReferences = function(kind, fn)
                if kind == "fuelConsumer" then fn(f.fire) end
            end,
        },
        ["needs.hungerController"] = { eatAmount = function(n)
            if not f.config.enableHunger then return 20 end
            local eaten = math.min(f.hunger, n)
            f.hunger = f.hunger - eaten
            return eaten
        end },
        ["needs.thirstController"] = {
            getBottleData = function(id) return static.bottleList[id] end,
            drinkAmount = function(e)
                if not f.config.enableThirst then return 20 end
                local drank = math.min(f.thirst, e.amount)
                f.thirst = f.thirst - drank
                return drank
            end,
        },
    }
    f.modules, f.globals = modules, globals
    function globals.require(name)
        if name == "CraftingFramework" then
            return {
                TileDropper = f.tileDropper,
                Material = { getMaterial = function() return wood end },
                ReferenceManager = { new = function() return { iterateReferences = noop } end },
            }
        end
        if name == "CraftingFramework.carryableContainers.components.ItemInstance" then return {} end
        return f.load(assert(name:match("^mer%.ashfall%.(.+)$")))
    end
    function f.load(name)
        if not modules[name] then
            local path = dataFiles .. "/MWSE/mods/mer/ashfall/" .. name:gsub("%.", "/") .. ".lua"
            modules[name] = setfenv(assert(loadfile(path)), globals)() or true
        end
        return modules[name]
    end
    return f
end

local function vessel(id, data)
    local item = { id = id, objectType = 2 }
    return { object = item, baseObject = item, data = data, supportsLuaData = true,
        attachments = { variables = { count = 1 } } }
end

local actions = "activators.config.menuFunctions."
local drops = "activators.config.dropConfigs."
local function drinkingVessels(existing)
    local f = existing or fixture()
    for _, name in ipairs({
        "branch.branchInterop", "tempEffects.ratings.ratingsConfig", "config.weatherRegionConfig",
        "activators.activatorController", "items.woodaxe", "items.backpack.config", "config.overrides",
        "items.cushion", "items.tents.tentConfig",
    }) do f.modules[name] = {} end
    local static = f.common.staticConfigs
    static.bottleConfig = setmetatable({}, { __index = function() return { capacity = 25 } end })
    f.registered = {}
    f.modules["activators.Activator"].registeredActivators.waterContainer = {
        addId = function(_, id) f.registered[id] = true end,
    }
    f.load("integrations.waterContainers")
    return f, f.load("liquid.LiquidContainer")
end

suite:test("Only fired cups and goblets accept water and brewed tea, preserving the finish", function()
    local f, liquid = drinkingVessels()
    for _, shape in ipairs({ "cup", "gob" }) do
        local id = "ashfall_clay_" .. shape .. "_01"
        assert(f.registered[id])
        assert(not f.registered["ashfall_raw_" .. shape .. "_01"])
        assert(not f.registered["ashfall_" .. shape .. "_break_01"])
        local pottery = { quality = 0.8, decorationId = "slip", cracked = true }
        local ref = vessel(id, { Ashfall_FiredPottery = pottery })
        local placed = liquid.createFromReference(ref)
        suite:expect(placed.capacity).toBe(25)
        suite:expect(liquid.createInfiniteWaterSource():transferLiquid(placed)).toBe(25)
        local carried = liquid.createFromInventory(ref.object, ref)
        local flask = liquid.createFromReference(vessel("ashfall_waterskin", {}))
        suite:expect(carried:transferLiquid(flask)).toBe(25)
        local stew = liquid.createFromReference(vessel("pot", {
            waterAmount = 20, stewLevels = { meat = 1 }, stewProgress = 100,
        }))
        suite:expect(stew:transferLiquid(placed)).toBe(0)
        local kettle = liquid.createFromReference(vessel("kettle", {
            waterAmount = 30, waterType = "herb", teaProgress = 100, waterHeat = 70,
        }))
        suite:expect(kettle:transferLiquid(placed)).toBe(25)
        assert(carried:isBrewedTea())
        suite:expect(carried.waterHeat).toBe(70)
        suite:expect(carried:empty()).toBe(25)
        assert(ref.data.Ashfall_FiredPottery == pottery)
    end
end)

suite:test("A standing clay teapot heats on a lit grill, brews and pours into a cup", function()
    local f = fixture()
    f.modules["camping.Bellows"] = { getScaledHeatEffect = noop }
    local _, liquid = drinkingVessels(f)
    local id = "ashfall_teapot_clay_01"
    local registered = {}
    local activators = f.modules["activators.Activator"].registeredActivators
    activators.kettle = { addId = function(_, key) registered[key] = true end }
    activators.cookingPot = { addId = noop }
    f.modules["activators.config.activatorConfig"] = {}
    f.modules["conditions.conditionConfig"] = {}
    f.modules["config.campfireConfig"] = {}
    f.modules["config.staticConfigs"] = nil
    local config = f.load("config.staticConfigs")
    assert(registered[id] and registered.ashfall_kettle_08 and registered.ashfall_kettle_09)
    assert(not registered.ashfall_teapot_raw_01 and not registered.ashfall_teapot_break_01)
    local static = f.common.staticConfigs
    static.kettles, static.utensils, static.cookingPots = config.kettles, config.utensils, config.cookingPots
    static.bottleList[id] = config.bottleList[id]
    static.hotWaterHeatValue = config.hotWaterHeatValue
    f.modules["camping.campfire.CampfireUtil"] = nil
    local util = f.load("camping.campfire.CampfireUtil")
    f.globals.tes3.loadMesh = function(mesh)
        return { getObjectByName = function(_, key)
            if mesh == "fitted" and key == "ATTACH_POINT" then return {} end
        end }
    end
    static.utensils.hooked = { type = "kettle" }
    assert(util.itemCanBeHanged{ id = "hooked", mesh = "fitted" })
    assert(not util.itemCanBeHanged{ id = id, mesh = "ashfall/clay/teapot_f.nif" })
    local finish = { decorationId = "slip", quality = 0.8 }
    local ref = vessel(id, { Ashfall_FiredPottery = finish })
    local pot = liquid.createFromReference(ref)
    suite:expect(liquid.createInfiniteWaterSource():transferLiquid(pot)).toBe(100)

    f.modules["camping.campfire.Campfire"].defaults = { maxFuel = 14 }
    f.common.helper.getHeatFromBelow = function(item)
        assert(item == ref)
        return f.fire, "strong"
    end
    f.globals.math.remap = function(value, a, b, low, high)
        return low + (value - a) * (high - low) / (b - a)
    end
    local heat = f.load("heat.HeatUtil")
    local drop = f.load(drops .. "tea")
    local leaf = vessel("herb", {})
    assert(drop.canDrop(ref, leaf.object))
    drop.onDrop(ref, leaf)
    heat.updateWaterHeat(pot)
    f.now = f.now + 1
    heat.updateWaterHeat(pot)
    assert(pot.waterHeat >= static.hotWaterHeatValue)
    local controller = f.modules.referenceController
    controller.registerReferenceController = function(opts)
        if opts.id == "brewer" then assert(opts.requirements(nil, ref)) end
    end
    controller.iterateReferences = function(kind, callback)
        if kind == "brewer" then callback(ref) end
    end
    f.modules.temperatureController = { registerBaseTempMultiplier = noop }
    f.common.helper.calculateWaterHeatEffect = function() return 1 end
    f.load("camping.brewerController")
    f.globals.event.trigger("simulate", {})
    f.now = f.now + 1
    f.globals.event.trigger("simulate", {})
    assert(pot:isBrewedTea())
    local cup = liquid.createFromReference(vessel("ashfall_clay_cup_01", {}))
    suite:expect(pot:transferLiquid(cup)).toBe(25)
    suite:expect(pot.waterAmount).toBe(75)
    assert(cup:isBrewedTea() and ref.data.Ashfall_FiredPottery == finish)
end)

suite:test("A fired clay bowl accepts cooked stew and keeps its finish when emptied", function()
    local f, liquid = drinkingVessels()
    assert(f.registered.ashfall_clay_bowl_01 and not f.registered.ashfall_raw_bowl_01)
    local pottery = { quality = 0.7, tempered = true }
    local ref = vessel("ashfall_clay_bowl_01", { Ashfall_FiredPottery = pottery })
    local bowl = liquid.createFromReference(ref)
    local pot = liquid.createFromReference(vessel("pot", {
        waterAmount = 80, waterHeat = 70, stewLevels = { meat = 2 }, stewProgress = 90,
    }))
    suite:expect(pot:transferLiquid(bowl)).toBe(0)
    pot.stewProgress = 100
    suite:expect(pot:transferLiquid(bowl)).toBe(60)
    suite:expect(pot.waterAmount).toBe(20)
    local carried = liquid.createFromInventory(ref.object, ref)
    assert(carried:isCookedStew())
    suite:expect(carried.stewLevels.meat).toBe(2)
    suite:expect(carried.waterHeat).toBe(70)
    suite:expect(carried:empty()).toBe(60)
    assert(ref.data.Ashfall_FiredPottery == pottery)
end)

suite:test("Water transfers between a placed jug, carried flask and clay cup conserve volume", function()
    local f, liquid = drinkingVessels()
    assert(f.registered.ashfall_clay_jug_01 and not f.registered.ashfall_raw_jug_01)
    assert(f.registered.ashfall_clay_flask_01 and not f.registered.ashfall_raw_flask_01)
    local jug = liquid.createFromReference(vessel("ashfall_clay_jug_01", {}))
    local flask = liquid.createFromInventory({ id = "ashfall_clay_flask_01" }, { data = {} })
    local cup = liquid.createFromReference(vessel("ashfall_clay_cup_01", {}))
    suite:expect(liquid.createInfiniteWaterSource():transferLiquid(jug)).toBe(200)
    suite:expect(jug:transferLiquid(flask)).toBe(90)
    suite:expect(flask:transferLiquid(cup)).toBe(25)
    suite:expect(jug.waterAmount).toBe(110)
    suite:expect(flask.waterAmount).toBe(65)
    suite:expect(cup:transferLiquid(jug)).toBe(25)
    suite:expect(flask:transferLiquid(jug)).toBe(65)
    suite:expect(jug.waterAmount).toBe(200)
end)

suite:test("The amphora stores 300 units, fills only when placed, and can only be picked up empty", function()
    local f, liquid = drinkingVessels()
    local pickup = f.load(actions .. "pickup")
    assert(f.registered.ashfall_amphora_clay_01)
    assert(not f.registered.ashfall_amphora_raw_01 and not f.registered.ashfall_amphora_break_01)
    local pottery = { quality = 0.8, decorationId = "slip_1" }
    local ref = vessel("ashfall_amphora_clay_01", { Ashfall_FiredPottery = pottery })
    local amphora = liquid.createFromReference(ref)
    local jug = vessel("ashfall_clay_jug_01", {})
    local pickupCount = 0
    f.common.helper.pickUpToInventory = function() pickupCount = pickupCount + 1 end

    local carried = liquid.createFromInventory(ref.object, ref)
    local source = liquid.createFromData({ waterAmount = 50 })
    local transferred, reason = source:transferLiquid(carried)
    suite:expect(transferred).toBe(0)
    suite:expect(reason).toBe("Place the container before filling it.")
    suite:expect(carried:increase(1)).toBe(0)
    suite:expect(source.waterAmount).toBe(50)
    suite:expect(carried.waterAmount).toBe(0)

    suite:expect(liquid.createInfiniteWaterSource():transferLiquid(amphora)).toBe(300)
    transferred = source:transferLiquid(amphora)
    suite:expect(transferred).toBe(0)
    suite:expect(source.waterAmount).toBe(50)
    suite:expect(amphora:transferLiquid(liquid.createFromReference(jug))).toBe(200)
    suite:expect(amphora.waterAmount).toBe(100)
    assert(pickup.showRequirements(ref) and not pickup.enableRequirements(ref))
    assert(pickup.enableRequirements(jug))
    f.common.helper.isModifierKeyPressed = function() return true end
    local drop = f.load(drops .. "liquid")
    local canDrop, dropReason = drop.canDrop(jug, ref.object)
    suite:expect(canDrop).toBe(false)
    suite:expect(dropReason).toBe(reason)

    suite:expect(amphora:empty()).toBe(100)
    assert(pickup.enableRequirements(ref))
    pickup.callback(ref)
    amphora:increase(1)
    f.advance()
    suite:expect(pickupCount).toBe(0)

    amphora:empty()
    pickup.callback(ref)
    f.advance()
    suite:expect(pickupCount).toBe(1)
    assert(ref.data.Ashfall_FiredPottery == pottery)
end)

suite:test("Grills reheat clay drinking vessels and cooking pots but leave waterskins cool", function()
    local f, liquid = drinkingVessels()
    f.modules["camping.campfire.Campfire"].defaults = { maxFuel = 14 }
    f.common.staticConfigs.cookingPots = { pot = true }
    f.common.helper.isModifierKeyPressed = function() return false end
    f.common.helper.getHeatFromBelow = function() return f.fire, "strong" end
    local heat = f.load("heat.HeatUtil")
    local drop = f.load(drops .. "heatWater")
    for _, id in ipairs({ "ashfall_clay_cup_01", "ashfall_clay_gob_01", "pot", "ashfall_waterskin" }) do
        local ref = vessel(id, { waterAmount = 15, waterHeat = 20, lastWaterUpdated = f.now - 0.25 })
        local canHeat = id ~= "ashfall_waterskin"
        suite:expect(drop.canDrop(f.fire, ref.object, ref)).toBe(canHeat)
        local contents = assert(liquid.createFromReference(ref))
        heat.updateWaterHeat(contents)
        suite:expect(contents.waterHeat > 20).toBe(canHeat)
    end
end)

suite:test("Firewood slider respects stock when there is spare room", function()
    local f = fixture()
    f.load(actions .. "addFirewood").callback(f.fire)
    suite:expect(f.slider.max).toBe(1)
    assert(f.slider.max > f.slider.min, "MWSE requires a non-empty slider range")
    f.slider.table.count = 0
    f.slider.okayCallback()
    suite:expect(f.wood).toBe(1)
    suite:expect(f.fire.data.fuelLevel).toBe(1)
end)
suite:test("Only fuel removed from storage is credited after stock changes", function()
    local f = fixture()
    f.wood = 4
    f.load(actions .. "addFirewood").callback(f.fire)
    f.slider.table.count = 4
    f.wood = 1
    f.slider.okayCallback()
    suite:expect(f.wood).toBe(0)
    suite:expect(f.fire.data.fuelLevel).toBe(2.5)
end)

suite:test("Add Water uses whole slider units and transfers the exact amount at the maximum", function()
    local f = fixture()
    local fractionalMax = 94.360968333855
    local cases = {
        { source = fractionalMax, sliderMax = 94, selected = 94, transferred = fractionalMax },
        { source = fractionalMax, sliderMax = 94, selected = 20, transferred = 20 },
        { source = fractionalMax, sliderMax = 94, selected = 94, refill = 98.6, transferred = 1.4 },
        { source = 1.2, sliderMax = 1, selected = 0, transferred = 0 },
        { source = 1.2, sliderMax = 1, selected = 1, transferred = 1.2 },
    }
    for _, case in ipairs(cases) do
        local source = vessel("kettle", { waterAmount = case.source })
        local target = vessel("pot", {})
        local selection = { item = source.object, itemData = source }
        f.common.helper.showInventorySelectMenu = function(menu)
            assert(menu.filter(selection))
            menu.callback(selection)
        end
        f.load(actions .. "addWater").callback(target)
        f.advance()
        suite:expect(f.slider.max).toBe(case.sliderMax)
        suite:expect(f.slider.table.amount).toBe(case.sliderMax)
        assert(f.slider.max > f.slider.min)
        f.slider.table.amount = case.selected
        target.data.waterAmount = case.refill
        f.slider.okayCallback()
        assert(math.abs((target.data.waterAmount or 0) - (case.refill or 0) - case.transferred) < 1e-9)
        assert(math.abs((source.data.waterAmount or 0) - case.source + case.transferred) < 1e-9)
    end
end)

suite:test("Carried and placed vessel tooltips show one liquid heading with state and amount", function()
    local f = fixture()
    local food = f.modules["config.foodConfig"]
    food.getFoodType = noop
    food.getStewBuffForFoodType = function() return { id = "test" } end
    food.isStewNotSoup = function(levels) return levels.meat ~= nil end
    f.common.staticConfigs.cookingPots = {}
    f.globals.tes3ui.findMenu = noop
    f.globals.tes3ui.menuMode = noop
    f.globals.tes3ui.getPalette = noop
    f.globals.tes3.getObject = function(id)
        return { name = id, effects = { { object = { icon = "test.dds" }, id = 1, attribute = -1, skill = -1 } } }
    end
    f.globals.tes3.findGMST = function() return { value = "Fortify" } end
    f.common.helper.calculateTeaBuffDuration = function(duration) return duration end
    f.common.staticConfigs.teaConfig.teaTypes.herb = { teaName = "Comberry Tea", effectDescription = "Cures Disease", duration = 2 }
    f.globals.tes3ui.registerID = function(id) return id end
    f.globals.tes3matrix33 = { new = noop }
    f.globals.include = noop
    f.modules["items.tents.tentConfig"] = {}
    f.modules["common.tooltip"] = {}
    local requireModule = f.globals.require
    f.globals.require = function(name)
        if name == "logging.logger" then return { new = f.common.createLogger } end
        if name == "CraftingFramework" then
            return { CarryableContainer = {}, ReferenceManager = { new = noop } }
        end
        return requireModule(name)
    end
    f.common.helper.addLabelToTooltip = f.load("common.helperFunctions").addLabelToTooltip
    f.modules["items.woodStack"] = {}
    f.modules["heat.HeatUtil"] = {}
    local item = { id = "bowl" }
    local ref = { supportsLuaData = true, baseObject = item, object = item }
    local function element(id, text)
        local child = { id = id, text = text, updateLayout = noop }
        function child:createBlock(spec)
            local block = element(spec and spec.id)
            table.insert(self, block)
            return block
        end
        function child:createLabel(spec)
            local label = element(nil, spec.text)
            table.insert(self, label)
            return label
        end
        function child:findChild(childId)
            for _, entry in ipairs(self) do
                if entry.id == childId then return entry end
            end
        end
        function child:reorderChildren(insertBefore, from, count)
            assert(count == 1 and from == -1)
            local last = table.remove(self)
            table.insert(self, insertBefore + 1, last)
        end
        child.createImage = child.createBlock
        return child
    end
    local function collectRows(node, rows)
        if node.text then rows[#rows + 1] = node.text end
        for _, child in ipairs(node) do collectRows(child, rows) end
    end
    local function check(data, name, label, detail)
        ref.data = data
        for _, location in ipairs{ "inventory", "world" } do
            local tooltip = element()
            local main = tooltip
            if location == "inventory" then
                for _ = 1, 3 do main = main:createBlock{ id = "PartHelpMenu_main" } end
            end
            main:createLabel{ text = "Native item name" }
            local e = { tooltip = tooltip }
            if location == "world" then
                e.reference = ref
            else
                e.item, e.itemData = item, { data = data }
            end
            f.load("ui.itemTooltips").addItemTooltips(e)
            local rows, headings = {}, {}
            collectRows(tooltip, rows)
            for _, text in ipairs(rows) do
                if text:sub(1, #name) == name then headings[#headings + 1] = text end
            end
            local rendered = table.concat(rows, "|")
            assert(#headings == 1 and headings[1] == label, location .. " " .. rendered)
            if detail then assert(rendered:find(detail, 1, true), location .. " " .. rendered) end
        end
    end
    check({}, "Water", "Water: 0/60")
    check({ waterAmount = 20, waterType = "dirty" }, "Dirty water", "Dirty water: 20/60")
    check({ waterAmount = 40, unfilteredWater = 12, waterHeat = 100 },
        "Water", "Water: 40/60", "Unfiltered Water: 12/60|Water: 40/60|Heat: 100/100")
    check({ waterAmount = 35, waterType = "herb" }, "Comberry Tea", "Comberry Tea (Unbrewed): 35/60")
    check({ waterAmount = 35, waterType = "herb", teaProgress = 25 }, "Comberry Tea", "Comberry Tea (25% Brewed): 35/60")
    check({ waterAmount = 35, waterType = "herb", teaProgress = 100, waterHeat = 20 },
        "Comberry Tea", "Comberry Tea (Cold): 35/60", "Heat: 20/100|Comberry Tea (Cold): 35/60|Cures Disease for 2 hours")
    check({ waterAmount = 35, waterType = "herb", teaProgress = 100, waterHeat = 100, unfilteredWater = 4 },
        "Comberry Tea", "Comberry Tea: 35/60", "Unfiltered Water: 4/60|Heat: 100/100|Comberry Tea: 35/60|Cures Disease for 2 hours")
    check({ waterAmount = 17, stewLevels = { meat = 25 } },
        "Stew", "Stew (0% Cooked): 17/60", "Stew (0% Cooked): 17/60|(25% meat)")
    check({ waterAmount = 17, stewLevels = { meat = 25 }, stewProgress = 100, waterHeat = 100 },
        "Stew", "Stew (Cooked): 17/60", "Heat: 100/100|Stew (Cooked): 17/60|test (25% meat): Fortify 10 pts for 12 hours")
    check({ waterAmount = 22, stewLevels = { vegetable = 25 }, stewProgress = 100, waterHeat = 20 },
        "Soup", "Soup (Cold): 22/60", "Heat: 20/100|Soup (Cold): 22/60|test (25% vegetable): Fortify 10 pts for 6 hours")
end)

suite:test("Fire lighting prefers free sources and only opens a selector for multiple usable consumables", function()
    local f = fixture()
    local tes = f.globals.tes3
    local material = { itemIsMaterial = function(_, id) return id == "flint" end }
    local available, menu, alight, message, allocated
    f.globals.include = function()
        return { Material = { getMaterial = function(id) if id == "flint" then return material end end },
            CarryableContainer = { getInventory = function() return available end } }
    end
    tes.objectType = { light = 1, weapon = 2 }
    tes.weaponType = { shortBladeOneHand = 1, longBladeOneHand = 2, longBladeTwoClose = 3, axeOneHand = 4, axeTwoHand = 5 }
    tes.messageBox = function(text) message = text end
    tes.addItemData = function(args)
        allocated = args
        return { timeLeft = 100 }
    end
    f.common.staticConfigs.firestarters = { flintsteel = true }
    f.common.staticConfigs.lightFireBlacklist = { blacklisted = true }
    f.common.helper.showInventorySelectMenu = function(options) menu = options end
    f.globals.event.register("Ashfall:fuelConsumer_Alight", function(e) alight = e end)
    local action = f.load(actions .. "lightFire")
    local torch, spent = { id = "torch", objectType = 1 }, { id = "spent", objectType = 1 }
    local otherTorch = { id = "otherTorch", objectType = 1 }
    local bag = {}
    local function entry(item, variables, owner, count)
        return { ownerRef = owner or f.player, stack = { object = item, count = count or 1, variables = variables } }
    end
    local function activate(entries)
        available, menu, alight, message, allocated = entries, nil, nil, nil, nil
        action.callback(f.fire)
        f.advance()
    end
    local ready, expired = { timeLeft = 30 }, { timeLeft = 10 }
    activate{ entry(torch, { ready }), entry(otherTorch), entry{ id = "flintsteel" }, entry{ id = "flint" },
        entry{ id = "iron_knife", objectType = 2, type = 1, name = "Iron Knife" } }
    assert(alight.fuelConsumer == f.fire and not alight.lighterData and not menu and not allocated)
    suite:expect(message).toBe("You light the fire with a flint and steel.")
    activate{ entry(torch), entry{ id = "flint" }, entry{ id = "iron_knife", objectType = 2, type = 1, name = "Iron Knife" } }
    assert(alight and not alight.lighterData and not menu)
    suite:expect(message).toBe("You strike a piece of flint against Iron Knife")
    activate{ entry(spent, { expired }), entry{ id = "blacklisted", objectType = 1 } }
    assert(not alight and not menu)
    suite:expect(message).toBe("You do not have anything to light the fire.")
    activate{ entry(torch, { ready }), entry(spent, { expired }) }
    assert(alight.lighterData == ready and not menu and not allocated)
    activate{ entry(torch, nil, bag, 5) }
    assert(not menu and alight.lighterData.timeLeft == 100 and allocated.to == bag and allocated.item == torch)
    activate{ entry(torch), entry(otherTorch, { ready }) }
    assert(menu and not alight and not allocated and not menu.filter{ item = spent, itemData = expired })
    menu.callback{}
    assert(not alight)
    menu.callback{ item = otherTorch, itemData = ready }
    assert(alight.lighterData == ready and not allocated)
end)

local function fuelFixture(f)
    f = f or fixture()
    f.load("camping.fuelConsumerController")
    f.trigger("loaded")
    f.load("camping.campfire.campfireLighting")
    return f
end
suite:test("Long gaps only credit the fuel that could have burned", function()
    local f = fuelFixture()
    f.tick()
    suite:expect(f.fire.data.fuelLevel).toBe(0)
    suite:expect(f.fire.data.charcoalLevel).toBe(1)
end)

suite:test("Oil lamps stay silent through ignition, cell re-entry and snuffing while campfires keep their sounds", function()
    local function soundsFor(id)
        local f = fixture()
        local ref = f.fire
        ref.object.id, ref.baseObject.id = id, id
        ref.data.isLit = false
        ref.sceneNode = { getObjectByName = function(_, name) return name == "SWITCH_FIRE" or nil end }
        f.globals.tes3.event = { referenceActivated = "referenceActivated", loaded = "loaded" }
        f.modules.referenceController = nil
        local refs = f.load("referenceController")
        refs.iterateReferences = function(_, callback) callback(ref) end
        f.modules["config.skillConfigs"].survival.lightFire = { skillGain = 1 }
        f.modules["camping.Bellows"] = { reset = noop }
        f.common.createLogger = function() return { debug = noop, warn = noop } end
        local sounds = {}
        f.globals.tes3.playSound = function(e) table.insert(sounds, e.sound) end
        f.globals.tes3.getSoundPlaying = function() return false end
        f.load("camping.campfire.campfireLighting")
        f.trigger("Ashfall:fuelConsumer_Alight", { fuelConsumer = ref })
        assert(ref.data.isLit)
        f.trigger("cellChanged")
        f.advance()
        f.trigger("Ashfall:fuelConsumer_Extinguish", { fuelConsumer = ref })
        f.advance()
        assert(not ref.data.isLit)
        return table.concat(sounds, ",")
    end
    suite:expect(soundsFor("fire")).toBe("ashfall_light_fire,Fire,Fire,Torch Out")
    suite:expect(soundsFor("ashfall_oillamp_clay_01")).toBe("")
end)

local function lampFixture()
    local f = fixture()
    local createLogger = f.common.createLogger
    f.common.createLogger = function()
        local logger = createLogger()
        logger.warn = noop
        return logger
    end
    f.modules.referenceController.controllers = { campfire = { isReference = function() return false end } }
    local lamp = f.fire
    lamp.object.id, lamp.baseObject.id = "ashfall_oillamp_clay_01", "ashfall_oillamp_clay_01"
    lamp.data = {}
    lamp.sceneNode = { getObjectByName = noop }
    fuelFixture(f)

    local resin = { id = "ingred_resin_01" }
    local materialItems = {
        resin = { [resin.id] = true },
        lamp_oil = { t_ingspice_oliveoil_01 = true, test_oil = true },
    }
    local getModule = f.globals.require
    f.globals.require = function(name)
        if name == "CraftingFramework" then
            return { Material = { getMaterial = function(materialId)
                local ids = assert(materialItems[materialId])
                return { itemIsMaterial = function(_, id) return ids[id:lower()] end }
            end } }
        end
        return getModule(name)
    end
    f.modules["clay.HeatedItem"] = { onActivate = noop }
    f.modules["clay.FiredPottery"] = { applyDecals = noop }
    f.globals.include = noop
    f.globals.tes3ui.menuMode = function() return false end
    f.stock, f.resin = 1, resin
    f.globals.tes3.removeItem = function(e)
        assert(e.count == 1 and not e.playSound)
        f.debit = e
        local used = math.min(f.stock, e.count)
        f.stock = f.stock - used
        return used
    end
    f.common.helper.getInventory = function() return f.stock > 0 and { { object = resin, count = f.stock } } or {} end
    f.common.helper.getStackCount = function() return f.stack or 1 end
    f.common.helper.isModifierKeyPressed = function() return false end
    f.common.helper.showInventorySelectMenu = function(e) f.fuelMenu = e end
    f.common.helper.pickUpToInventory = function(ref) f.pickedUp = ref == lamp end
    f.load("items.oilLamp")

    f.trigger("activate", { activator = f.player, target = lamp })
    return f, lamp, resin
end

suite:test("Empty equip refuels only the selected lamp or one plain member of a stack", function()
    local f, lamp, resin = lampFixture()
    local decorated = { data = { fuelLevel = 0, Ashfall_FiredPottery = {} } }
    local pottery = decorated.data.Ashfall_FiredPottery
    local stack = { count = 3, variables = { decorated } }
    f.player.object = { inventory = { findItemStack = function(_, item, data)
        assert(item == lamp.object)
        if not data then return stack end
        for _, current in ipairs(stack.variables) do if data == current then return stack end end
    end } }
    local env, open = f.globals, true
    env.tes3ui.menuMode = function() return open end
    env.tes3.addItemData = function(e)
        assert(e.to == f.player and e.item == lamp.object and e.updateGUI == false)
        local new = { data = {} }
        table.insert(stack.variables, new)
        return new
    end
    env.tes3.removeItemData = function(e)
        assert(e.itemData == stack.variables[#stack.variables] and e.ignoreOwnership == false)
        table.remove(stack.variables)
    end
    local function equip(data)
        f.fuelMenu = nil
        f.trigger("equip", { reference = f.player, item = lamp.object, itemData = data })
        assert(not f.fuelMenu)
    end
    f.stock = 3
    equip(decorated)
    f.advance()
    f.fuelMenu.callback{}
    suite:expect(f.stock).toBe(3)
    equip(decorated)
    f.advance()
    stack.variables = {}
    f.fuelMenu.callback{ item = resin }
    suite:expect(f.stock).toBe(3)
    stack.variables = { decorated }
    equip(decorated)
    f.advance()
    f.fuelMenu.callback{ item = resin }
    suite:expect(decorated.data.fuelLevel).toBe(4)
    assert(decorated.data.Ashfall_FiredPottery == pottery)
    equip(decorated)
    f.advance()
    assert(not f.fuelMenu)
    equip()
    f.advance()
    f.fuelMenu.callback{ item = resin }
    f.fuelMenu.callback{ item = resin }
    suite:expect(f.stock).toBe(1)
    suite:expect(#stack.variables).toBe(2)
    suite:expect(stack.variables[2].data.fuelLevel).toBe(4)
    equip()
    f.advance()
    stack.count = 2
    f.fuelMenu.callback{ item = resin }
    suite:expect(f.stock).toBe(1)
    stack.count, f.stock = 3, 0
    equip()
    f.advance()
    f.fuelMenu.callback{ item = resin }
    suite:expect(#stack.variables).toBe(2)
    equip()
    open = false
    f.advance()
    assert(not f.fuelMenu)
end)

suite:test("Partial lit and unlit lamps accept one selected fuel without resetting burn time", function()
    local f, lamp, resin = lampFixture()
    local add = f.menu.buttons[1]
    f.stock = 3
    lamp.data.fuelLevel = 3.99
    assert(add.showRequirements() and add.enableRequirements())
    add.callback()
    local selectFuel = f.fuelMenu.callback
    selectFuel{ item = { id = "ashfall_firewood" } }
    f.stack = 2
    selectFuel{ item = resin }
    suite:expect(f.debit == nil).toBe(true)
    f.stack = 1
    selectFuel{ item = resin }
    suite:expect(lamp.data.fuelLevel).toBe(4)
    suite:expect(not lamp.data.isLit).toBe(true)
    selectFuel{ item = resin }
    suite:expect(f.stock).toBe(2)
    f.menu.buttons[2].callback()
    f.now = f.now + 1
    f.tick()
    local timestamp = lamp.data.lastFuelUpdated
    local pottery = {}
    lamp.data.Ashfall_FiredPottery = pottery
    assert(add.showRequirements() and add.enableRequirements())
    add.callback()
    local oil, holder, data = { id = "test_oil" }, {}, {}
    f.now = f.now + 0.25
    f.fuelMenu.callback{ item = oil, reference = holder, itemData = data }
    assert(f.debit.item == oil and f.debit.reference == holder and f.debit.itemData == data)
    suite:expect(f.stock).toBe(1)
    suite:expect(lamp.data.fuelLevel).toBe(4)
    assert(lamp.data.isLit and lamp.data.Ashfall_FiredPottery == pottery and not add.showRequirements())
    suite:expect(lamp.data.lastFuelUpdated).toBe(timestamp)
    f.tick()
    suite:expect(lamp.data.fuelLevel).toBe(3.875)
    f.stock = 0
    assert(not add.enableRequirements())
    f.fuelMenu.callback{ item = resin }
    suite:expect(lamp.data.fuelLevel).toBe(3.875)
end)

suite:test("A placed oil lamp burns for eight hours and keeps its fuel when snuffed or moved", function()
    local f, lamp, resin = lampFixture()
    local buttons = f.menu.buttons
    assert(buttons[1].showRequirements() and buttons[1].enableRequirements())
    assert(not buttons[2].showRequirements())
    buttons[1].callback()
    assert(f.fuelMenu.filter{ item = resin })
    assert(f.fuelMenu.filter{ item = { id = "T_IngSpice_OliveOil_01" } })
    assert(f.fuelMenu.filter{ item = { id = "test_oil" } })
    assert(not f.fuelMenu.filter{ item = { id = "ashfall_firewood" } })
    f.fuelMenu.callback{ item = resin, reference = f.player }
    suite:expect(lamp.data.fuelLevel).toBe(4)
    assert(not buttons[1].showRequirements() and buttons[2].showRequirements())

    buttons[2].callback()
    suite:expect(lamp.data.isLit).toBe(true)
    f.now = f.now + 1
    f.tick()
    suite:expect(lamp.data.fuelLevel).toBe(3.5)
    buttons[3].callback()
    suite:expect(lamp.data.isLit).toBe(false)
    suite:expect(lamp.data.fuelLevel).toBe(3.5)
    f.now = f.now + 1
    f.tick()
    suite:expect(lamp.data.fuelLevel).toBe(3.5)
    buttons[2].callback()
    buttons[4].callback()
    assert(f.pickedUp and not lamp.data.isLit)
    suite:expect(lamp.data.fuelLevel).toBe(3.5)
    buttons[2].callback()
    f.now = f.now + 6.5
    f.tick()
    assert(lamp.data.isLit)
    suite:expect(lamp.data.fuelLevel).toBe(0.25)
    f.now = f.now + 0.5
    f.tick()
    assert(not lamp.data.isLit and buttons[1].showRequirements())
    suite:expect(lamp.data.fuelLevel).toBe(0)
end)

local function holdLamp(f, lamp)
    local itemData = { data = { fuelLevel = 4 } }
    local mobile = f.globals.tes3.mobilePlayer
    mobile.torchSlot = { object = lamp.object, itemData = itemData }
    function mobile:unequip(e)
        assert(e.item == lamp.object and e.itemData == itemData)
        self.torchSlot = nil
    end
    return mobile, itemData
end

suite:test("A carried oil lamp lasts eight hours from a full refill", function()
    local f, lamp = lampFixture()
    local mobile, itemData = holdLamp(f, lamp)

    f.trigger("simulate")
    suite:expect(itemData.data.fuelLevel).toBe(4)
    f.now = f.now + 7.5
    f.trigger("simulate")
    assert(mobile.torchSlot)
    suite:expect(itemData.data.fuelLevel).toBe(0.25)
    f.now = f.now + 0.5
    f.trigger("simulate")
    assert(not mobile.torchSlot)
    suite:expect(itemData.data.fuelLevel).toBe(0)
end)

suite:test("Rain and thunder shorten campfire burn time while placed and held lamps still last eight hours", function()
    for index, weatherBurn in ipairs({ 1.4, 1.6 }) do
        local placed, lamp, resin = lampFixture()
        placed.weather = { index = index }
        placed.menu.buttons[1].callback()
        placed.fuelMenu.callback{ item = resin }
        placed.menu.buttons[2].callback()

        local carried, heldLamp = lampFixture()
        carried.weather = { index = index }
        local mobile, itemData = holdLamp(carried, heldLamp)
        carried.trigger("simulate")

        placed.now, carried.now = placed.now + 7.5, carried.now + 7.5
        placed.tick()
        carried.trigger("simulate")
        suite:expect(lamp.data.fuelLevel).toBe(0.25)
        suite:expect(itemData.data.fuelLevel).toBe(0.25)
        assert(lamp.data.isLit and mobile.torchSlot)

        placed.now, carried.now = placed.now + 0.5, carried.now + 0.5
        placed.tick()
        carried.trigger("simulate")
        assert(not lamp.data.isLit and not mobile.torchSlot)

        local camp = fuelFixture()
        camp.weather = { index = index }
        camp.fire.data.fuelLevel, camp.fire.data.lastFuelUpdated = 4, camp.now
        camp.now = camp.now + 1
        camp.tick()
        assert(math.abs(camp.fire.data.fuelLevel - (4 - weatherBurn)) < 1e-9)
    end
end)

-- Use the real placement, fuel and staggered cooking callbacks. The two
-- cooking timers can resume in either order after the wait menu closes.
local function grillFixture(fuel)
    local f = fixture()
    f.modules["camping.campfire.Campfire"] = nil
    fuelFixture(f)
    f.now = 2
    local env = f.globals
    local fire = f.fire
    fire.cell = {}
    fire.data.fuelLevel = fuel
    fire.data.hasGrill, fire.data.grillId = true, "ashfall_grill_wood"
    local meat = vessel("ingred_crab_meat_01", {})
    meat.sceneNode, meat.tempData, meat.object.weight = {}, {}, 1
    f.meat = meat
    env.tes3.objectType.ingredient = meat.object.objectType
    env.tes3.getPlayerTarget = noop
    env.math.random = function() return 0.99 end
    env.math.remap = function(x, a, b, c, d) return c + (d - c) * (x - a) / (b - a) end
    f.common.helper.isStack = function() return false end
    f.common.helper.getHeatFromBelow = function(_, kind)
        assert(kind == "strong")
        return f.below
    end
    f.common.staticConfigs.grills = { ashfall_grill_wood = { materials = {} } }
    f.common.staticConfigs.foodConfig.getGrillValues = function() return true end
    f.modules["camping.patinaController"] = {}
    f.modules["needs.hungerController"].getBurnLimit = function() return 150 end
    f.modules["config.skillConfigs"].survival.grill = { skillGain = 1 }
    local refs = f.modules.referenceController
    refs.isReference = function(kind, ref) return kind == "fuelConsumer" and ref == fire end
    local iterate = refs.iterateReferences
    refs.iterateReferences = function(kind, fn)
        if kind == "grillableFood" then fn(meat) else iterate(kind, fn) end
    end
    local timers = {}
    local start = env.timer.start
    env.timer.start = function(spec)
        if spec.duration == 0.1 then table.insert(timers, spec.callback) else start(spec) end
    end
    f.load("cooking.init")
    f.trigger("loaded")
    f.below = fire
    f.trigger("referenceActivated", { reference = meat })
    f.advance()
    function f.step(hours, reverse)
        f.now = f.now + hours
        f.tick()
        assert(#timers == 2)
        for i = 1, #timers do timers[reverse and #timers + 1 - i or i]() end
    end
    return f
end

suite:test("A wood fire at 0.1 fuel starts cooking and stops when empty", function()
    local f = grillFixture(0.1)
    assert(f.meat.tempData.ashfallHeatSource == f.fire, "Low fire missed on placement")
    f.step(0.05)
    assert(f.meat.data.cookedAmount > 0)
    f.step(1)
    local total = f.meat.data.cookedAmount
    assert(math.abs(total - 0.4375) < 0.001)
    f.step(1)
    suite:expect(f.meat.data.cookedAmount).toBe(total)
    suite:expect(f.meat.tempData.ashfallHeatSource == nil).toBe(true)
end)

suite:test("Grilling uses heat throughout a wait even when the fire dies before either timer runs", function()
    for _, reverse in ipairs({ false, true }) do
        local f = grillFixture(1.6)
        f.step(2, reverse)
        suite:expect(f.fire.data.isLit).toBe(false)
        suite:expect(f.meat.data.grillState).toBe("cooked")
    end
end)

suite:test("Cooked meat stays at 100 percent and burns if left on the grill", function()
    local f = grillFixture(2)
    f.step(0.9)
    suite:expect(f.meat.data.grillState).toBe("cooked")
    suite:expect(f.meat.data.cookedAmount).toBe(100)
    f.step(0.4)
    suite:expect(f.meat.data.grillState).toBe("burnt")
end)

suite:test("A one-hour wait cooks the same amount as short intervals as the fire cools", function()
    local a, b = grillFixture(1.5), grillFixture(1.5)
    a.step(1)
    for _ = 1, 100 do b.step(0.01) end
    local amount = a.meat.data.cookedAmount
    assert(amount and math.abs(amount - 87.5) < 0.01, "Expected 87.5% after heat fell from 1.5 to 0.5")
    assert(math.abs(amount - b.meat.data.cookedAmount) < 0.01)
end)

suite:test("Waiting after adding wood uses the new heat once, including an interrupted wait", function()
    for _, timersFirst in ipairs({ true, false }) do
        local f = grillFixture(0.1)
        f.fire.data.fuelLevel = 2
        f.trigger("calcRestInterrupt", { resting = timersFirst })
        if timersFirst then
            f.step(0.5)
        else
            f.now = f.now + 0.5
            f.tick()
        end
        f.trigger("Ashfall:RestFinished", { hours = 0.5, isResting = timersFirst })
        f.step(0)
        assert(math.abs(f.meat.data.cookedAmount - 76.5625) < 0.01)
    end
end)

suite:test("Moving food off the grill and back preserves progress without cooking it away from the fire", function()
    local f = grillFixture(3)
    f.step(0.05)
    local before = f.meat.data.cookedAmount
    f.below = nil
    f.step(1)
    f.below = f.fire
    f.step(0.1)
    suite:expect(f.meat.data.cookedAmount).toBe(before)
    f.step(0.1)
    assert(f.meat.data.cookedAmount > before)
end)

suite:test("The grill tooltip identifies a low flame without showing zero fuel or heat", function()
    local f = grillFixture(0.09)
    local labels, tooltip = {}, {}
    function tooltip:createBlock() return self end
    function tooltip:createLabel(e) labels[e.text] = e return e end
    f.load("camping.campfire.CampfireUI").createTooltip(f.fire, tooltip)
    assert(labels["Fuel: <0.1"] and labels["Heat: <0.1"])
    suite:expect(labels.Cooking.color).toBe(f.load("camping.campfire.Campfire").STAGES.cooking.color)
end)

suite:test("Kilns show each heat threshold once, replacing targets with durations as the kiln heats", function()
    local f = grillFixture(10)
    f.load("clay.Kiln").register(f.fire.object.id)
    local function read(heat)
        f.fire.data.fuelLevel = heat
        local labels, tooltip = {}, {}
        function tooltip:createLabel(e) table.insert(labels, e.text) return e end
        f.load("camping.campfire.CampfireUI").createTooltip(f.fire, tooltip)
        suite:expect(#labels).toBe(4)
        return table.concat(labels, "\n")
    end
    local cold, warm, hot = read(10), read(20), read(26)
    assert(cold:find("Firing at 15") and cold:find("Glazing at 25"), cold)
    assert(warm:find("Firing heat ~") and warm:find("Glazing at 25"), warm)
    assert(hot:find("Firing heat ~") and hot:find("Glazing heat ~"), hot)
end)

suite:test("Cold and unlit grills never cook, while very hot or unattended food burns", function()
    for _, condition in ipairs({ "cold", "unlit" }) do
        local f = grillFixture(0)
        f.fire.data.fuelLevel = 3
        f.fire.data.isLit = condition == "cold"
        f.fire.data.hasColdFlame = condition == "cold"
        f.step(0.1)
        suite:expect(f.meat.data.cookedAmount == nil).toBe(true)
    end
    local hot = grillFixture(15)
    suite:expect(hot.meat.data.grillState).toBe("burnt")
    local slow = grillFixture(4)
    slow.step(1)
    suite:expect(slow.meat.data.grillState).toBe("burnt")
end)

local function bellowsFixture()
    local f = fixture()
    local ref = f.fire
    ref.data.bellowsId = "bellows"
    f.clock = 4
    f.globals.os = { clock = function() return f.clock end }
    f.globals.ni = { type = { NiGeomMorpherController = "Morph" } }
    f.globals.table.traverse = function(nodes) return f.globals.tes3.iterate(nodes) end
    local function controller()
        return { active = true, frequency = 1, phase = 0, lowKeyFrame = 0, highKeyFrame = 3.333333, lastScaledTime = 0,
            isInstanceOfType = function(_, class) return class == "Morph" end }
    end
    function f.attachMesh()
        local head, next = controller(), controller()
        head.nextController = next
        local mesh = { controller = head, update = noop, traverse = function(self) return f.globals.tes3.iterate{ self } end }
        ref.sceneNode = { getObjectByName = function() return mesh end }
        return mesh
    end
    local active = true -- Crafting Framework registers saved references with attached bellows.
    local requireModule = f.globals.require
    f.globals.require = function(name)
        if name == "CraftingFramework" then
            return { ReferenceManager = { new = function(_, args) return {
                iterateReferences = function(manager, func)
                    if active and args.requirements(manager, ref) and ref.sceneNode then func(ref) end
                end,
                addReference = function() active = true end,
                removeReference = function() active = false end,
            } end } }
        end
        return requireModule(name)
    end
    local previousPlay = f.globals.tes3.playSound
    f.globals.tes3.playSound = function(e)
        if e.soundPath == "ashfall/bellows.wav" then f.pumps = (f.pumps or 0) + 1 end
        previousPlay(e)
    end
    f.bellows = f.load("camping.Bellows")
    return f
end

suite:test("Bellows stays idle when attached or loaded with an old process clock", function()
    local f = bellowsFixture()
    local ref, bellows = f.fire, f.bellows
    ref.data.bellowsAnimStartTime, ref.data.lastBellowsUseTime = 80, f.now - 1
    local mesh = f.attachMesh()
    bellows.attach(ref, mesh)
    f.clock = 81
    f.trigger("simulate")
    suite:expect(mesh.controller.frequency).toBe(0)
    suite:expect(mesh.controller.nextController.frequency).toBe(0)
    assert(mesh.controller.lastScaledTime > mesh.controller.highKeyFrame)
    assert(mesh.controller.nextController.lastScaledTime > mesh.controller.nextController.highKeyFrame)
    suite:expect(bellows.isAnimating(ref)).toBe(false)
    suite:expect(bellows.getRemainingHours(ref)).toBe(4)
    suite:expect(f.pumps).toBe(nil)
end)

suite:test("Deliberate bellows use advances both tracks through a mesh rebuild and returns to idle", function()
    local f = bellowsFixture()
    local ref, bellows = f.fire, f.bellows
    local mesh = f.attachMesh()
    bellows.attach(ref, mesh)
    bellows.use(ref)
    bellows.use(ref)
    suite:expect(f.pumps).toBe(1)
    suite:expect(bellows.isAnimating(ref)).toBe(true)
    suite:expect(mesh.controller.frequency).toBe(1)
    suite:expect(mesh.controller.nextController.frequency).toBe(1)
    suite:expect(mesh.controller.phase).toBe(0)
    suite:expect(mesh.controller.lastScaledTime).toBe(0)

    f.clock = 5
    f.trigger("simulate")
    suite:expect(mesh.controller.lastScaledTime).toBe(1)
    suite:expect(mesh.controller.nextController.lastScaledTime).toBe(1)
    mesh = f.attachMesh()
    bellows.attach(ref, mesh)
    suite:expect(mesh.controller.frequency).toBe(1)
    suite:expect(mesh.controller.lastScaledTime).toBe(1)
    f.clock = 8
    f.trigger("simulate")
    suite:expect(mesh.controller.frequency).toBe(0)
    assert(mesh.controller.lastScaledTime > mesh.controller.highKeyFrame)
    suite:expect(bellows.isAnimating(ref)).toBe(false)
    suite:expect(bellows.getRemainingHours(ref)).toBe(5)

    bellows.use(ref)
    suite:expect(f.pumps).toBe(2)
    suite:expect(mesh.controller.active).toBe(true)
    suite:expect(mesh.controller.frequency).toBe(1)
    suite:expect(mesh.controller.lastScaledTime).toBe(0)
    f.clock = 1 -- A backwards process clock cannot replay a pump.
    f.trigger("simulate")
    suite:expect(bellows.isAnimating(ref)).toBe(false)
    bellows.use(ref)
    bellows.reset(ref)
    suite:expect(bellows.isAnimating(ref)).toBe(true)
    suite:expect(bellows.getRemainingHours(ref)).toBe(0)
    bellows.remove(ref)
    suite:expect(bellows.isAnimating(ref)).toBe(false)
    suite:expect(bellows.getRemainingHours(ref)).toBe(0)
end)

suite:test("Aimed bellows advertise Shift and share the Use menu and modifier action", function()
    local f = bellowsFixture()
    local ref = f.fire
    f.attachMesh()
    local labels, activeNode = {}, { name = "ATTACH_BELLOWS", parent = {} }
    local tooltip = { createLabel = function(_, spec)
        labels[#labels + 1] = spec.text
        return {}
    end }
    f.globals.tes3.scanCode = { lShift = 42, rShift = 54, lAlt = 56 }
    f.config.modifierHotKey.keyCode = 42
    f.common.helper.getModifierKeyString = function() return "Alt" end
    f.common.helper.isModifierKeyPressed = function() return f.modified end
    f.globals.tes3.messageBox = function(text) f.message = text end
    f.globals.tes3ui.findHelpLayerMenu = noop
    f.globals.table.size = function(items) return #items end
    f.modules["ui.itemTooltips"] = {}
    f.modules["ui.uiCommon"] = { getTooltipContentsBlock = function() return tooltip end, updateTooltipHeader = noop }
    f.modules["camping.campfire.CampfireUI"] = { createTooltip = noop }
    f.modules["activators.config.activatorConfig"] = {}
    f.modules["activators.config.DropConfig"] = {}
    local activator = f.modules["activators.Activator"]
    activator.getCurrent = function() return { type = "fuelConsumer" } end
    activator.getForReference = noop
    activator.currentRef, activator.parentNode = ref, activeNode
    f.player.mobile = {}
    f.globals.tes3ui.menuMode = function() return false end

    local controller = f.load("activators.activatorController")
    f.load("activators.ActivatorTooltip")
    f.load("activators.activatorMenu")
    f.trigger("Ashfall:Activator_tooltip", { reference = ref, parentNode = activeNode, tooltip = tooltip })
    suite:expect(labels[1]).toBe("Shift+Activate to use")
    f.config.modifierHotKey.keyCode = 56
    f.trigger("Ashfall:Activator_tooltip", { reference = ref, parentNode = activeNode, tooltip = tooltip })
    suite:expect(labels[2]).toBe("Alt+Activate to use")

    f.trigger("Ashfall:Activator_tooltip", { reference = ref, parentNode = { parent = {} }, tooltip = tooltip })
    suite:expect(#labels).toBe(2)
    controller.doTriggerActivate()
    suite:expect(f.menu.buttons[1].text).toBe("Use")
    suite:expect(f.menu.buttons[2].text).toBe("Remove Bellows")
    suite:expect(f.menu.buttons[1].enableRequirements()).toBe(true)
    f.globals.event.register("Ashfall:UpdateAttachNodes", function(e)
        assert(e.reference == ref)
        f.bellows.attach(ref, f.attachMesh())
    end)
    f.menu.buttons[1].callback()
    suite:expect(f.pumps).toBe(1)
    suite:expect(f.bellows.getAttachNode(ref).controller.frequency).toBe(1)
    suite:expect(f.menu.buttons[1].enableRequirements()).toBe(false)
    f.trigger("Ashfall:Activator_tooltip", { reference = ref, parentNode = activeNode, tooltip = tooltip })
    suite:expect(#labels).toBe(2)

    f.modified = true
    controller.doTriggerActivate()
    suite:expect(f.pumps).toBe(1)
    suite:expect(f.message).toBe("Wait for the bellows to finish pumping.")
    f.clock = f.clock + 4
    f.menu = nil
    controller.doTriggerActivate()
    suite:expect(f.pumps).toBe(2)
    suite:expect(f.menu).toBe(nil)
end)

suite:test("Native kiln tooltip selects the aimed bellows without replacing the kiln body tooltip", function()
    local f = bellowsFixture()
    local ref = f.fire
    ref.object.id, ref.object.name = "ashfall_kiln_01", "Brick Kiln"
    ref.data.fuelLevel = 7.8
    f.attachMesh()
    f.globals.tes3.scanCode = { lShift = 42, rShift = 54, lAlt = 56 }
    f.config.modifierHotKey.keyCode = 42
    f.common.helper.getModifierKeyString = function() return "Alt" end
    f.common.helper.getGenericUtensilName = function() return "Bellows" end
    f.globals.tes3ui.registerID = function(id) return id end
    f.globals.tes3ui.menuMode = function() return f.inMenu == true end
    f.modules["ui.itemTooltips"] = { addItemTooltips = noop }
    f.modules["ui.uiCommon"] = {}
    f.modules["clay.OilLampRecords"] = { id = "oil-lamp", isOilLamp = function() return false end }
    f.modules["clay.RawClay"] = { rawClayId = "raw-clay" }
    f.modules["activators.config.activatorConfig"] = {}
    f.modules["activators.config.DropConfig"] = {}
    f.modules["activators.Activator"].getForReference = noop
    f.modules["camping.campfire.CampfireUI"] = { createTooltip = function(_, tooltip)
        tooltip:createLabel{ text = "Fuel: 7.8" }
        tooltip:createLabel{ text = "Glazing at 25" }
    end }
    local requireModule = f.globals.require
    f.globals.require = function(name)
        local module = requireModule(name)
        if name == "CraftingFramework" then
            module.StaticActivator = { getLookingAt = function() return f.hit end }
        end
        return module
    end
    f.load("ui.needsTooltips")

    local root = { name = "kiln_01.nif" }
    local kiln = { name = "ASHFALL_KILN", parent = root }
    local attached = { name = "ATTACH_BELLOWS", parent = kiln }
    local mesh = { name = "bellows_01.nif", parent = attached }
    local bellows = { name = "BELLOWS_ANIM", parent = { name = "misc_bellows10", parent = mesh } }
    local kilnClay = { name = "KILN_CLAY", parent = kiln }
    local function render(hitReference, hitObject)
        f.hit = { reference = hitReference, object = hitObject }
        local title = { text = ref.object.name }
        local lines = {}
        local tooltip = {
            findChild = function(_, id) if id == "HelpMenu_name" then return title end end,
            getContentElement = function(self) return self end,
            createLabel = function(_, spec) lines[#lines + 1] = spec.text return {} end,
        }
        f.trigger("uiObjectTooltip", {
            tooltip = tooltip, object = ref.object, reference = ref, itemData = { data = ref.data },
        })
        return title.text, table.concat(lines, "|")
    end
    local title, rows = render(ref, bellows)
    suite:expect(title).toBe("Bellows")
    suite:expect(rows).toBe("Shift+Activate to use")
    f.config.modifierHotKey.keyCode = 56
    title, rows = render(ref, bellows)
    suite:expect(title).toBe("Bellows")
    suite:expect(rows).toBe("Alt+Activate to use")

    title, rows = render(ref, kilnClay)
    suite:expect(title).toBe("Brick Kiln")
    suite:expect(rows).toBe("Fuel: 7.8|Glazing at 25")
    title, rows = render({}, bellows)
    suite:expect(title).toBe("Brick Kiln")
    suite:expect(rows).toBe("Fuel: 7.8|Glazing at 25")
    f.inMenu = true
    title, rows = render(ref, bellows)
    suite:expect(title).toBe("Brick Kiln")
    f.inMenu = false

    ref.object.id, ref.object.name = "campfire", "Campfire"
    attached.parent = { name = "ALIGN_GROUND", parent = { name = "Campfire_01.nif" } }
    title, rows = render(ref, bellows)
    suite:expect(title).toBe("Bellows")
    suite:expect(rows).toBe("Alt+Activate to use")

    f.bellows.use(ref)
    title, rows = render(ref, bellows)
    suite:expect(title).toBe("Bellows")
    suite:expect(rows).toBe("")
end)

local function kilnFixture()
    local f = fuelFixture()
    f.now = 2
    f.curve = f.load("heat.HeatCurve")
    local config = f.load("clay.config").kilnDatas[1]
    f.load("camping.campfire.Campfire").getCampfire = function(id) if id == config.id then return config end end
    f.fire.object.id = config.id
    local data = f.fire.data
    data.dynamicConfig = { campfire = "static" }
    data.fuelLevel = config.maxFuel - 0.5
    data.bellowsId, data.lastBellowsUseTime = "bellows", f.now
    function f.wait(hours)
        f.now = f.now + hours
        f.tick()
        return f.load("heat.HeatUtil").getHeat(f.fire)
    end
    return f
end

suite:test("Firing moves a raw kiln?s recovery ledger to fired bricks once", function()
    local f = kilnFixture()
    local Brick = f.load("clay.Brick")
    Brick.rawId, Brick.firedId = "ashfall_brick_raw_01", "ashfall_brick_fired_01"
    local Kiln = f.load("clay.Kiln")
    local materials = { [Brick.rawId] = 40 }
    local kiln = setmetatable({ reference = { data = { materialsUsed = materials } }, data = {} }, { __index = Kiln })
    suite:expect(kiln:isFired()).toBe(false)
    kiln:fireMaterials()
    suite:expect(materials[Brick.rawId]).toBe(nil)
    suite:expect(materials[Brick.firedId]).toBe(40)
    suite:expect(kiln:isFired()).toBe(true)
    kiln:fireMaterials()
    suite:expect(materials[Brick.firedId]).toBe(40)
end)

suite:test("One long burn matches short waits and a snapshot advanced at firing completion", function()
    local a, b = kilnFixture(), kilnFixture()
    local snap = a.curve.snapshotFuelConsumer(a.fire)
    local mid = a.curve.advanceSnapshot(snap, 6.25)
    local expected = a.curve.heatAt(snap, 16)
    suite:expect(math.abs(a.curve.heatAt(mid, 9.75) - expected) < 1e-6).toBe(true)
    suite:expect(math.abs(a.wait(16) - expected) < 1e-6).toBe(true)
    for _ = 1, 63 do b.wait(0.25) end
    suite:expect(math.abs(b.wait(0.25) - expected) < 1e-6).toBe(true)
    suite:expect(math.abs(a.fire.data.fuelLevel - b.fire.data.fuelLevel) < 1e-6).toBe(true)
    suite:expect(a.load("camping.Bellows").isBellowsActive(a.fire)).toBe(false)
end)

suite:test("The glazing forecast follows actual bellows decay, weather and shelter", function()
    local f = kilnFixture()
    local function hours()
        return f.curve.hoursAbove(f.curve.snapshotFuelConsumer(f.fire), 25)
    end
    local dry = hours()
    suite:expect(dry > 7 and dry < 14).toBe(true)
    f.weather = { index = 1 }
    suite:expect(hours() < dry).toBe(true)
    f.fire.tempData = { ashfallIsSheltered = true }
    suite:expect(hours()).toBe(dry)
    suite:expect(f.wait(dry - 0.01) > 25).toBe(true)
    suite:expect(f.wait(0.02) < 25).toBe(true)
    suite:expect(hours()).toBe(0)
end)

suite:test("A full kiln covers small glazes and one top-up covers large glazes across Survival levels", function()
    local f = kilnFixture()
    local wood = f.load("camping.Firewood")
    local capacity = f.load("clay.config").kilnDatas[1].maxFuel
    f.common.helper.clampmap = function(x, a, b, c, d) return c + (d - c) * (x - a) / (b - a) end
    for survival = 0, 100 do
        f.common.skills.survival.current = survival
        local perLog = wood.getWoodFuel()
        local snap = f.curve.snapshotFuelConsumer(f.fire)
        snap.fuelLevel = math.floor(capacity / perLog) * perLog - 0.5
        -- Include time to warm the vessel before the six or ten hour firing.
        assert(f.curve.hoursAbove(snap, 25) > 6.6)
        assert(f.curve.hoursAbove(snap, 15) > 10.6)
        local refill = f.curve.advanceSnapshot(snap, 6)
        refill.fuelLevel = refill.fuelLevel + math.floor((capacity - refill.fuelLevel) / perLog) * perLog
        assert(f.curve.hoursAbove(refill, 25) > 4.6)
    end
end)

suite:test("Kilns convert construction bricks once and tolerate absent crafting data", function()
    local f = kilnFixture()
    local brick = f.load("clay.Brick")
    brick.rawId, brick.firedId = "raw", "fired"
    local kiln = setmetatable({ reference = f.fire }, { __index = f.load("clay.Kiln") })
    kiln:fireMaterials()
    assert(not f.fire.data.materialsUsed)
    local materials = { raw = 38, fired = 2, other = 3 }
    f.fire.data.materialsUsed = materials
    kiln:fireMaterials()
    kiln:fireMaterials()
    assert(not materials.raw and materials.fired == 40 and materials.other == 3)
end)

suite:test("A legacy kiln burns out and finishes its bricks using pre-wait fuel", function()
    local f = kilnFixture()
    local kiln = setmetatable({ reference = f.fire, data = {} }, { __index = f.load("clay.Kiln") })
    f.load("camping.campfire.Campfire").STAGES = { firing = { minTemp = 15 } }
    kiln:progressFiring()
    suite:expect(f.wait(40)).toBe(0)
    kiln:progressFiring()
    suite:expect(kiln:isFired()).toBe(true)
    suite:expect(f.fire.data.fuelLevel).toBe(0)
    suite:expect(f.fire.data.charcoalLevel).toBe(17.5)
    suite:expect(f.fire.data.isLit).toBe(false)
end)

suite:test("Static campfires retain their fuel floor and ordinary bellows duration", function()
    local f = kilnFixture()
    f.fire.object.id = "fire"
    local snapshot = f.curve.snapshotFuelConsumer(f.fire)
    suite:expect(snapshot.bellowsDuration).toBe(5)
    suite:expect(f.curve.hoursAbove(snapshot, 1)).toBe(math.huge)
    suite:expect(f.curve.heatAt(snapshot, 40)).toBe(1)
    suite:expect(f.wait(40)).toBe(1)
end)
suite:test("Clock rollback cannot create fuel or negative charcoal", function()
    local f = fuelFixture()
    f.now = 1
    f.tick()
    suite:expect(f.fire.data.fuelLevel).toBe(1)
    suite:expect(f.fire.data.charcoalLevel or 0).toBe(0)
    suite:expect(f.fire.data.lastFuelUpdated).toBe(1)
end)
suite:test("Time skips suppress Torch Out without silencing normal extinguishes", function()
    local f = fuelFixture()
    f.tick()
    f.advance()
    suite:expect(f.torchOut == true).toBe(false)
    f.fire.data.isLit = true
    f.trigger("Ashfall:fuelConsumer_Extinguish", { fuelConsumer = f.fire })
    f.advance()
    suite:expect(f.torchOut).toBe(true)
end)
suite:test("Extinguishing a kiln stops its heat output and player warmth immediately", function()
    local f = fixture()
    local distance = 170
    f.common.helper.getPlayerNearLitCampfire = function()
        return not f.fire.disabled and f.fire.data.isLit and distance < 340, distance
    end
    f.common.staticConfigs.conditionConfig.temp = { isActive = function() return true end }
    f.modules.temperatureController = { registerExternalHeatSource = noop }
    f.fire.object.id = "ashfall_kiln_01"
    f.fire.data.isLit = true
    f.fire.data.fuelLevel = 14
    local fireEffect = f.load("tempEffects.fireEffect")
    fireEffect.calculateFireEffect()
    suite:expect(f.common.data.fireTemp).toBe(30)
    f.load("camping.campfire.campfireLighting")
    f.trigger("Ashfall:fuelConsumer_Extinguish", { fuelConsumer = f.fire, playSound = false })
    suite:expect(f.fire.data.isLit).toBe(false)
    suite:expect(f.fire.data.ashfallExtinguishedAt).toBe(f.now)
    -- A residual curve from an older save must not reintroduce heat.
    f.fire.data.ashfallCooldown = { heat = 14, started = f.now, rate = 9 }
    fireEffect.calculateFireEffect()
    suite:expect(f.common.data.fireTemp).toBe(0)
    local curve = f.load("heat.HeatCurve")
    suite:expect(curve.heatAt(curve.snapshotThermalSource(f.fire), 0)).toBe(0)
end)

suite:test("Dropping a pot with its own ladle leaves the spare in inventory", function()
    local f = fixture()
    local hang = f.load(drops .. "hangUtensil")
    hang.onDrop(f.fire, vessel("pot", { ladle = "original" }))
    suite:expect(f.fire.data.ladle).toBe("original")
    suite:expect(f.removed).toBe(1) -- only the pot
end)

local function hangingFixture()
    local f = fixture()
    f.modules["camping.patinaController"] = {}
    f.load("cooking.init") -- exercise the actual clear-utensils handler
    local static, api = f.common.staticConfigs, f.globals.tes3
    static.utensils.ashfall_pot1 = { type = "cookingPot", capacity = 120 }
    static.bottleList.ashfall_pot1 = { type = "cookingPot", holdsStew = true, capacity = 120 }
    local util = f.modules["camping.campfire.CampfireUtil"]
    util.itemCanBeHanged = function(item) return static.utensils[item.id] ~= nil end
    util.refCanHangUtensil = function() return true end
    f.common.helper.showInventorySelectMenu = function(opts) f.select = opts end
    api.removeItem = function(e)
        assert(e.itemData == f.selected and e.reference == f.player)
        if f.reject then return 0 end
        f.removed = f.removed + 1
        -- The selected native itemData is no longer valid after removal.
        if e.itemData then e.itemData.data = nil end
        return 1
    end
    api.addItem = function(e)
        assert(e.reference == f.player and not f.returned)
        f.returned = e.item
        return 1
    end
    api.addItemData = function(e)
        assert(e.to == f.player and e.item == f.returned and not f.result)
        f.result = { data = {} }
        return f.result
    end
    function f.hang(route, id, data)
        local ref = vessel(id, data)
        if route == "drop" then
            local drop = f.load(drops .. "hangUtensil")
            assert(drop.canDrop(f.fire, ref.object))
            drop.onDrop(f.fire, ref)
        else
            f.load(actions .. "hangUtensil").callback(f.fire)
            f.advance()
            f.selected = data and { data = data }
            local event = { reference = f.player, item = ref.object, itemData = f.selected }
            assert(f.select.filter(event))
            f.select.callback(event)
        end
    end
    return f
end

for _, route in ipairs({ "menu", "drop" }) do
    suite:test("A decorated cooking pot hung via " .. route .. " keeps its finish, ladle and current stew", function()
        local f = hangingFixture()
        local pottery = { quality = 0.67, decorationId = "slip_1", cracked = true, tempered = true }
        local levels = { meat = 23 }
        f.hang(route, "ashfall_pot1", {
            Ashfall_FiredPottery = pottery, ladle = "original", waterAmount = 70,
            waterType = "stew", waterHeat = 68, stewProgress = 20, stewLevels = levels,
        })
        suite:expect(f.removed).toBe(1)
        local fire = f.fire.data
        assert(fire.utensilPottery ~= pottery and fire.stewLevels ~= levels)
        suite:expect(fire.utensilPottery.decorationId).toBe("slip_1")
        suite:expect(fire.waterCapacity).toBe(120)
        suite:expect(fire.stewProgress).toBe(20)
        f.fire.data = table.deepcopy(fire) -- save and reload the attached state
        fire = f.fire.data
        fire.waterHeat, fire.stewProgress, fire.stewLevels.meat = 96, 100, 37
        local liquid = f.load("liquid.LiquidContainer")
        local source = liquid.createFromReference(f.fire)
        local bowl = liquid.createFromData({}, { capacity = 45, holdsStew = true })
        suite:expect(source:transferLiquid(bowl)).toBe(45)
        suite:expect(bowl.stewLevels.meat).toBe(37)
        suite:expect(bowl.stewProgress).toBe(100)
        suite:expect(bowl.waterHeat).toBe(96)
        local remove = f.load(actions .. "removeUtensil")
        assert(not remove.enableRequirements(f.fire))
        remove.callback(f.fire)
        assert(not f.returned)
        suite:expect(source.waterAmount).toBe(25)
        source:reduce(25)
        assert(remove.enableRequirements(f.fire))
        remove.callback(f.fire)
        suite:expect(f.returned).toBe("ashfall_pot1")
        local data = f.result.data
        for key, value in pairs(pottery) do suite:expect(data.Ashfall_FiredPottery[key]).toBe(value) end
        suite:expect(data.ladle).toBe("original")
        assert(not data.waterAmount and not data.stewLevels)
        assert(not fire.utensilId and not fire.utensilPottery and not fire.waterAmount and not fire.ladle)
        suite:expect(fire.fuelLevel).toBe(1)
    end)
    suite:test("A metal pot hung via " .. route .. " keeps patina and its own ladle", function()
        local f = hangingFixture()
        f.hang(route, "pot", { ladle = "original", patinaAmount = 16, waterAmount = 40, waterHeat = 71 })
        suite:expect(f.removed).toBe(1)
        local remove = f.load(actions .. "removeUtensil")
        assert(not remove.enableRequirements(f.fire))
        remove.callback(f.fire)
        assert(not f.returned)
        suite:expect(f.fire.data.waterAmount).toBe(40)
        f.load("liquid.LiquidContainer").createFromReference(f.fire):empty()
        assert(remove.enableRequirements(f.fire))
        remove.callback(f.fire)
        local data = f.result.data
        assert(not data.Ashfall_FiredPottery)
        suite:expect(data.patinaAmount).toBe(16)
        suite:expect(data.ladle).toBe("original")
        assert(not data.waterAmount and not data.waterHeat)
    end)
end

suite:test("Only a spare ladle actually removed from inventory comes back with an empty pot", function()
    for _, removed in ipairs({ 0, 1 }) do
        local f = hangingFixture()
        f.common.helper.removeItem = function(e)
            assert(e.item.id == "spare")
            return removed
        end
        f.hang("menu", "pot", nil)
        local expected = removed == 1 and "spare" or nil
        suite:expect(f.fire.data.ladle).toBe(expected)
        f.load(actions .. "removeUtensil").callback(f.fire)
        suite:expect(f.result and f.result.data.ladle).toBe(expected)
        assert(not f.fire.data.waterCapacity and not f.fire.data.ladle)
    end
end)

suite:test("A previously hung clay teapot can be recovered with its finish and tea", function()
    local f = hangingFixture()
    local id = "ashfall_teapot_clay_01"
    f.common.staticConfigs.utensils[id] = { type = "kettle", capacity = 100 }
    f.common.staticConfigs.bottleList[id] = { capacity = 100 }
    f.fire.data = {
        utensil = "kettle", utensilId = id, waterCapacity = 100,
        utensilPottery = { quality = 0.7, decorationId = "slip", cracked = true },
        waterAmount = 75, waterType = "herb", teaProgress = 100,
    }
    local remove = f.load(actions .. "removeUtensil")
    assert(remove.showRequirements(f.fire))
    remove.callback(f.fire)
    suite:expect(f.returned).toBe(id)
    local data = f.result.data
    suite:expect(data.Ashfall_FiredPottery.decorationId).toBe("slip")
    assert(data.Ashfall_FiredPottery.cracked and not f.fire.data.utensilPottery)
    suite:expect(data.waterAmount).toBe(75)
    suite:expect(data.waterType).toBe("herb")
    suite:expect(data.teaProgress).toBe(100)
end)

suite:test("A hanging kettle restarts its timers and retains tea without borrowing a ladle", function()
    local f = hangingFixture()
    f.common.staticConfigs.utensils.kettle = { type = "kettle" }
    f.fire.data.lastBrewUpdated = 12
    f.hang("drop", "kettle", { waterAmount = 21, waterType = "herb", teaProgress = 32, lastBrewUpdated = 8 })
    assert(not f.fire.data.ladle and not f.fire.data.lastBrewUpdated)
    f.fire.data.teaProgress = 100
    f.load(actions .. "removeUtensil").callback(f.fire)
    suite:expect(f.result.data.waterType).toBe("herb")
    suite:expect(f.result.data.waterAmount).toBe(21)
    suite:expect(f.result.data.teaProgress).toBe(100)
end)

suite:test("Emptying a hanging pot preserves its pottery data until removal", function()
    local f = hangingFixture()
    f.common.helper.getItemCount = function() return 0 end
    f.hang("drop", "ashfall_pot1", {
        Ashfall_FiredPottery = { quality = 0.4 }, waterAmount = 40, stewLevels = { meat = 10 },
    })
    f.trigger("Ashfall:Campfire_clear_utensils", { campfire = f.fire })
    assert(f.fire.data.utensilPottery and not f.fire.data.waterAmount)
    f.load(actions .. "removeUtensil").callback(f.fire)
    suite:expect(f.result.data.Ashfall_FiredPottery.quality).toBe(0.4)
    assert(not f.result.data.stewLevels and not f.fire.data.utensilPottery)
end)

suite:test("Failed pot removal from inventory leaves the campfire and spare ladle untouched", function()
    local f = hangingFixture()
    f.reject = true
    f.hang("menu", "ashfall_pot1", { Ashfall_FiredPottery = { quality = 0.6 } })
    assert(not f.fire.data.utensilId and not f.fire.data.utensilPottery)
    suite:expect(f.removed).toBe(0)
end)

for _, route in ipairs({ "menu", "drop" }) do
    suite:test("Cold kettle brews via " .. route .. " and consumes one herb", function()
        local f = fixture()
        local liquid = f.load("liquid.LiquidContainer")
        local kettle = vessel("kettle", {})
        liquid.createInfiniteWaterSource():transferLiquid(liquid.createFromReference(kettle))
        if route == "menu" then
            local brew = f.load(actions .. "brewTea")
            assert(brew.showRequirements(kettle))
            brew.callback(kettle)
            f.advance()
        else
            local brew = f.load(drops .. "tea")
            local herb = vessel("herb", {})
            assert(brew.canDrop(kettle, herb.object))
            brew.onDrop(kettle, herb)
        end
        suite:expect(kettle.data.waterType).toBe("herb")
        suite:expect(kettle.data.waterHeat or 0).toBe(0)
        suite:expect(f.removed).toBe(1)
    end)
end
for _, kind in ipairs({ "stewer", "brewer" }) do
    suite:test("Loading with a stale frame timestamp preserves " .. kind .. " progress", function()
        local f = fixture()
        local isPot = kind == "stewer"
        local progress = isPot and "stewProgress" or "teaProgress"
        local last = isPot and "lastStewUpdated" or "lastBrewUpdated"
        local data = {
            waterHeat = 100, waterAmount = 50, waterType = isPot and "stew" or "herb",
            stewLevels = isPot and { meat = 30 } or nil, [last] = 1000, [progress] = 25,
        }
        local ref = vessel(isPot and "pot" or "kettle", data)
        f.common.data = {}
        f.common.helper.calculateWaterHeatEffect = function() return 1 end
        f.modules["camping.Bellows"] = {}
        f.modules.temperatureController = { registerBaseTempMultiplier = noop }
        f.modules.referenceController.iterateReferences = function(name, fn)
            if name == kind then fn(ref) end
        end
        f.load("camping." .. kind .. "Controller")
        f.now = 1000
        for _, stale in ipairs({ 10, 2000 }) do
            f.trigger("simulate", { timestamp = stale })
            f.trigger("simulate", { timestamp = 1000 })
            suite:expect(data[progress]).toBe(25)
        end
        f.now = 1000.25
        f.trigger("simulate", { timestamp = 1000.25 })
        suite:expect(data[progress]).toBe(isPot and 35 or 65)
    end)
end

suite:test("Drinking the last sip from the world retains tea identity and heat", function()
    local f = fixture()
    local kettle = vessel("kettle", { waterType = "herb", waterAmount = 10, waterHeat = 50, teaProgress = 100 })
    f.load(actions .. "drink").callback(kettle)
    suite:expect(kettle.data.waterAmount == nil).toBe(true)
    assert(f.tea, "The final sip did not trigger a tea effect")
    suite:expect(f.tea.teaType).toBe("herb")
    suite:expect(f.tea.heat).toBe(50)
    suite:expect(f.tea.amountDrank).toBe(10)
end)
suite:test("Inventory tea with thirst disabled grants only the available serving", function()
    local f = fixture()
    f.config.enableThirst, f.thirst = false, 0
    local kettle = vessel("kettle", { waterType = "herb", waterAmount = 8, waterHeat = 50, teaProgress = 100 })
    f.load("needs.waterController")
    f.trigger("equip", { item = kettle.object, itemData = kettle, reference = f.player })
    f.menu.buttons[1].callback()
    assert(f.tea, "No tea effect when thirst is disabled")
    suite:expect(f.tea.amountDrank).toBe(8)
end)

suite:test("Loose and attached teapots must serve brewed tea into another vessel", function()
    for _, attached in ipairs({ false, true }) do
        local f, liquid = drinkingVessels()
        f.thirst = 20
        f.common.messages = f.load("messages.eng")
        f.common.staticConfigs.bottleList.teapot = { capacity = 100, type = "kettle", isTeapot = true }
        local teapot = vessel(attached and "fire" or "teapot", {
            waterType = "herb", waterAmount = 50, waterHeat = 55, teaProgress = 100,
            utensilId = attached and "teapot" or nil, utensil = attached and "kettle" or nil,
        })
        local cup = vessel("ashfall_clay_cup_01", {})
        local drink = f.load(actions .. "drink")
        local fill = f.load(actions .. "fillContainer")
        assert(drink.showRequirements(teapot) and not drink.enableRequirements(teapot))
        suite:expect(drink.tooltipDisabled(teapot).text).toBe(f.common.messages.serveBeforeDrinkingTea)
        drink.callback(teapot)
        suite:expect(teapot.data.waterAmount).toBe(50)
        suite:expect(f.thirst).toBe(20)
        assert(not f.tea and not liquid.isPickupBlockedByWater(teapot))
        f.modules["needs.thirstController"].fillContainer = function(params)
            suite:expect(params.source:transferLiquid(liquid.createFromReference(cup), 20)).toBe(20)
        end
        assert(fill.showRequirements(teapot))
        fill.callback(teapot)
        assert(drink.enableRequirements(cup))
        drink.callback(cup)
        suite:expect(teapot.data.waterAmount).toBe(30)
        suite:expect(f.thirst).toBe(0)
        suite:expect(f.tea.teaType).toBe("herb")
        suite:expect(f.tea.heat).toBe(55)
    end
end)

suite:test("Equipping a filled teapot forces serving even when the player is thirsty", function()
    local f, liquid = drinkingVessels()
    f.common.messages = f.load("messages.eng")
    f.common.staticConfigs.bottleList.teapot = { capacity = 100, type = "kettle", isTeapot = true }
    local teapot = vessel("teapot", { waterType = "herb", waterAmount = 20, waterHeat = 55, teaProgress = 100 })
    local cup = vessel("ashfall_clay_cup_01", {})
    f.modules["needs.thirstController"].fillContainer = function(params)
        suite:expect(params.source:transferLiquid(liquid.createFromInventory(cup.object, cup))).toBe(20)
    end
    f.load("needs.waterController")
    f.trigger("equip", { item = teapot.object, itemData = teapot, reference = f.player })
    assert(f.menu, "Teapot equip must present serving options")
    local drink = f.menu.buttons[1]
    assert(drink.text == "Drink" and drink.showRequirements() and not drink.enableRequirements())
    suite:expect(drink.tooltipDisabled.text).toBe(f.common.messages.serveBeforeDrinkingTea)
    drink.callback()
    suite:expect(teapot.data.waterAmount).toBe(20)
    suite:expect(f.thirst).toBe(10)
    assert(not f.tea)
    f.menu.buttons[4].callback()
    assert(not teapot.data.waterAmount)
    f.trigger("equip", { item = cup.object, itemData = cup, reference = f.player })
    assert(f.tea, "Drinking the tea after serving should apply the effect")
    suite:expect(f.tea.amountDrank).toBe(10)
    suite:expect(cup.data.waterAmount).toBe(10)
end)

suite:test("Ordinary water is still drinkable from a teapot", function()
    local f = fixture()
    f.common.staticConfigs.bottleList.teapot = { capacity = 100, type = "kettle", isTeapot = true }
    local teapot = vessel("teapot", { waterAmount = 20 })
    local drink = f.load(actions .. "drink")
    assert(drink.showRequirements(teapot) and drink.enableRequirements(teapot))
    f.load("needs.waterController")
    f.trigger("equip", { item = teapot.object, itemData = teapot, reference = f.player })
    assert(not f.menu and not f.tea)
    suite:expect(teapot.data.waterAmount).toBe(10)
    suite:expect(f.thirst).toBe(0)
end)

local function stew(amount, id)
    return vessel(id or "bowl", { waterAmount = amount, waterHeat = 100, stewLevels = { meat = 100 }, stewProgress = 100 })
end

local function heldVesselFixture()
    local f = fixture()
    local ui = f.globals.tes3ui
    f.inventory = { visible = true }
    f.tiles = {}
    ui.menuMode = function() return f.inventory ~= nil end
    ui.findMenu = function(id) assert(id == "MenuInventory") return f.inventory end
    ui.getCursorTile = function() return f.held end
    f.tileDropper = {
        getInventoryTiles = function() return f.tiles end,
        resetTiles = noop,
    }
    f.load("camping.stewerController")
    f.load("needs.waterController")
    function f.addTile(vessel, count, equipped)
        local tile = { item = vessel.object, itemData = vessel, count = count or 1, isEquipped = equipped }
        table.insert(f.tiles, { tile = tile, element = { triggerEvent = function(_, eventName)
            assert(eventName == "mouseClick" and not f.held)
            f.held = tile
        end } })
        return tile
    end
    function f.use(vessel)
        f.trigger("equip", { item = vessel.object, itemData = vessel, reference = f.player })
        f.held = nil -- Native equip releases the cursor before the next frame.
    end
    return f
end

suite:test("Using a held tea cup repeatedly consumes only that cup and keeps it held when empty", function()
    local f = heldVesselFixture()
    local cup = vessel("kettle", { waterType = "herb", waterAmount = 16, waterHeat = 50, teaProgress = 100 })
    local spare = vessel("kettle", { waterAmount = 40 })
    spare.object = cup.object
    f.addTile(spare)
    local tile = f.addTile(cup)
    f.use(cup)
    f.advance()
    assert(f.held == tile)
    suite:expect(cup.data.waterAmount).toBe(6)
    f.thirst = 10
    f.use(cup)
    f.advance()
    assert(f.held == tile and cup.data.waterAmount == nil)
    suite:expect(f.tea.amountDrank).toBe(6)
    suite:expect(spare.data.waterAmount).toBe(40)
    f.use(cup)
    f.advance()
    assert(not f.held, "An already empty cup must stay native")
end)

suite:test("A vessel prompt stays in inventory and never replaces a different cursor item", function()
    local f = heldVesselFixture()
    local cup = vessel("kettle", { waterAmount = 10, waterType = "dirty" })
    local other = vessel("kettle", { waterAmount = 20, waterType = "dirty" })
    other.object = cup.object
    local otherTile = f.addTile(other)
    f.addTile(cup)
    f.use(cup)
    suite:expect(f.menu.leaveMenuMode).toBe(false)
    assert(f.menu.cancels and cup.data.waterAmount == 10)
    f.advance()
    assert(not f.held and cup.data.waterAmount == 10, "Cancel must not schedule cursor pickup")
    f.held = otherTile
    f.menu.buttons[1].callback()
    f.advance()
    assert(f.held == otherTile and cup.data.waterAmount == nil)
    suite:expect(other.data.waterAmount).toBe(20)

    f.thirst = 20
    f.use(other)
    f.menu.buttons[1].callback()
    f.advance()
    assert(f.held == otherTile and other.data.waterAmount == nil)
end)

suite:test("Holding a bowl serves a meal without bypassing pot or teapot serving requirements", function()
    local f = heldVesselFixture()
    f.common.staticConfigs.bottleList.pot.type = "cookingPot"
    f.common.staticConfigs.bottleList.teapot = { capacity = 100, type = "kettle", isTeapot = true }
    local pot = stew(20, "pot")
    f.addTile(pot)
    f.use(pot)
    assert(not f.menu.buttons[2].enableRequirements())
    f.menu.buttons[2].callback()
    suite:expect(pot.data.waterAmount).toBe(20)

    local teapot = vessel("teapot", { waterAmount = 20, waterType = "herb", teaProgress = 100 })
    f.addTile(teapot)
    f.use(teapot)
    assert(not f.menu.buttons[1].enableRequirements())
    f.menu.buttons[1].callback()
    suite:expect(teapot.data.waterAmount).toBe(20)

    local bowl = stew(10)
    local tile = f.addTile(bowl)
    f.use(bowl)
    f.advance()
    assert(f.held == tile and bowl.data.waterAmount == nil)
    suite:expect(f.hunger).toBe(0)
end)

suite:test("Vessel use leaves equipped items, stacks and closed inventory alone", function()
    for _, condition in ipairs({ "equipped", "stacked", "closed", "replaced" }) do
        local f = heldVesselFixture()
        local cup = vessel("kettle", { waterAmount = 5 })
        f.addTile(cup, condition == "stacked" and 2 or 1, condition == "equipped")
        if condition == "closed" then f.inventory = nil end
        f.use(cup)
        if condition == "replaced" then f.inventory = { visible = true } end
        f.advance()
        assert(not f.held and cup.data.waterAmount == nil, condition)
    end
end)

suite:test("Cursor return waits for the configurable Quick Equip key and does not drink again", function()
    local f = heldVesselFixture()
    local equipKey = 41
    local shiftKey = 42
    f.config.modifierHotKey.keyCode = shiftKey
    local heldKeys = { [equipKey] = true }
    f.globals.tes3.scanCode = { lAlt = 56 }
    f.globals.mwse.activeLuaMods["mer.shiftequip"] = { initialized = true }
    f.globals.mwse.loadConfig = function(name)
        assert(name == "shiftEquip")
        return { enabled = true, hotkey = { keyCode = equipKey } }
    end
    f.globals.tes3.worldController.inputController.isKeyDown = function(_, key) return heldKeys[key] end
    local cup = vessel("kettle", { waterAmount = 30 })
    local tile = f.addTile(cup)
    local nativeClick = f.tiles[1].element.triggerEvent
    f.tiles[1].element.triggerEvent = function(element, eventName)
        if heldKeys[equipKey] then
            -- Quick Equip would intercept Ashfall's synthetic click and equip the item again.
            f.use(cup)
        else
            nativeClick(element, eventName)
        end
    end
    f.use(cup)
    f.advance()
    assert(not f.held and not f.menu)
    suite:expect(cup.data.waterAmount).toBe(20)
    heldKeys[equipKey] = nil
    f.advance()
    assert(f.held == tile and not f.menu)
    suite:expect(cup.data.waterAmount).toBe(20)

    f.thirst = 10
    heldKeys[shiftKey] = true
    f.use(cup)
    assert(f.menu and f.menu.buttons[1].text == "Drink")
    suite:expect(cup.data.waterAmount).toBe(20)
end)

suite:test("Player gets hot stew duration even after the bowl empties", function()
    local f = fixture()
    f.load("camping.stewerController")
    f.trigger("Ashfall:eatStew", stew(10))
    f.advance()
    suite:expect(f.player.data.stewBuffTimeLeft).toBe(12)
end)
suite:test("Companion gets hot stew duration after the bowl empties", function()
    local f = fixture()
    f.load(actions .. "companionEatStew").callback(stew(10))
    f.advance()
    suite:expect(f.companion.data.stewBuffTimeLeft).toBe(12)
end)
suite:test("Stew still hydrates when hunger is off", function()
    local f = fixture()
    f.config.enableHunger, f.hunger = false, 0
    f.load("camping.stewerController")
    f.trigger("Ashfall:eatStew", stew(40))
    suite:expect(f.thirst).toBe(0)
end)
suite:test("Disabled thirst does not inflate the amount of stew eaten", function()
    local f = fixture()
    f.config.enableThirst, f.thirst = false, 0
    f.load("camping.stewerController")
    local bowl = stew(40)
    f.trigger("Ashfall:eatStew", bowl)
    suite:expect(bowl.data.waterAmount).toBe(30)
end)
suite:test("A full but thirsty player can eat from a placed bowl", function()
    local f = fixture()
    f.hunger = 0
    suite:expect(f.load(actions .. "eatStew").enableRequirements(stew(40))).toBe(true)
end)
suite:test("Loose cooking pot pickup checks the new volume again on the native pickup frame", function()
    local f = fixture()
    f.common.staticConfigs.bottleList.pot.type = "cookingPot"
    local pot = vessel("pot", { waterAmount = 20, waterType = "dirty" })
    local pickup = f.load(actions .. "pickup")
    local pickedUp = 0
    f.common.helper.pickUpToInventory = function(ref, _, canPickUp)
        f.globals.timer.delayOneFrame(function()
            if canPickUp(ref) then pickedUp = pickedUp + 1 end
        end)
    end
    assert(pickup.showRequirements(pot) and not pickup.enableRequirements(pot))
    pickup.callback(pot)
    f.advance()
    suite:expect(pickedUp).toBe(0)
    pot.data.waterAmount = 0
    assert(pickup.enableRequirements(pot))
    pickup.callback(pot)
    f.advance()
    pot.data.waterAmount = 5
    f.advance()
    suite:expect(pickedUp).toBe(0)
    pot.data.waterAmount = 0
    pickup.callback(pot)
    f.advance()
    f.advance()
    suite:expect(pickedUp).toBe(1)
end)

suite:test("Modifier and inventory-mode native activation block picking up a filled pot", function()
    local f = fixture()
    f.common.staticConfigs.bottleList.pot.type = "cookingPot"
    f.modules["ui.itemTooltips"], f.modules["activators.activatorController"] = {}, {}
    local modifier, menuMode, notices = false, false, 0
    f.common.helper.isModifierKeyPressed = function() return modifier end
    f.globals.tes3ui.menuMode = function() return menuMode end
    f.globals.tes3ui.showNotifyMenu = function() notices = notices + 1 end
    f.load("activators.activatorMenu")
    local pot = stew(25, "pot")
    local activation = { activator = f.player, target = pot }
    modifier = true
    suite:expect(f.trigger("activate", activation)).toBe(false)
    modifier, menuMode = false, true
    suite:expect(f.trigger("activate", activation)).toBe(false)
    pot.data.waterAmount = 0
    suite:expect(f.trigger("activate", activation)).toBe(nil)
    suite:expect(notices).toBe(2)
end)

suite:test("A cooked serving from a loose or hung pot can be eaten from a bowl", function()
    for _, hung in ipairs({ false, true }) do
        local f = fixture()
        f.common.staticConfigs.bottleList.pot.type = "cookingPot"
        local source = stew(40, hung and "fire" or "pot")
        if hung then source.data.utensil, source.data.utensilId = "cookingPot", "pot" end
        local bowl = vessel("bowl", {})
        local liquid = f.load("liquid.LiquidContainer")
        local eat, feed = f.load(actions .. "eatStew"), f.load(actions .. "companionEatStew")
        assert(eat.showRequirements(source) and not eat.enableRequirements(source))
        assert(feed.showRequirements(source) and not feed.enableRequirements(source))
        eat.callback(source)
        feed.callback(source)
        suite:expect(source.data.waterAmount).toBe(40)
        suite:expect(f.hunger).toBe(10)
        assert(not f.companion.data.stewBuffTimeLeft)
        suite:expect(liquid.createFromReference(source):transferLiquid(liquid.createFromReference(bowl), 20)).toBe(20)
        assert(eat.enableRequirements(bowl))
        eat.callback(bowl)
        f.advance()
        suite:expect(f.hunger).toBe(0)
        assert(f.player.data.stewBuffTimeLeft)
    end
end)

suite:test("A legacy carried pot offers serving and emptying without eating from the pot", function()
    local f = fixture()
    local bottleList = f.common.staticConfigs.bottleList
    bottleList.pot.type = "cookingPot"
    local liquid = f.load("liquid.LiquidContainer")
    local bowl = vessel("bowl", {})
    f.modules["needs.thirstController"].fillContainer = function(params)
        params.source:transferLiquid(liquid.createFromInventory(bowl.object, bowl))
    end
    f.load("camping.stewerController")
    f.load("needs.waterController")
    local pot = stew(80, "pot")
    f.trigger("equip", { item = pot.object, itemData = pot, reference = f.player })
    assert(f.menu and f.menu.buttons[2].text == "Eat" and not f.menu.buttons[2].enableRequirements())
    f.menu.buttons[2].callback()
    suite:expect(pot.data.waterAmount).toBe(80)
    suite:expect(f.hunger).toBe(10)
    f.menu.buttons[4].callback()
    suite:expect(bowl.data.waterAmount).toBe(60)
    suite:expect(pot.data.waterAmount).toBe(20)
    f.trigger("equip", { item = bowl.object, itemData = bowl, reference = f.player })
    suite:expect(f.hunger).toBe(0)
    f.menu.buttons[5].callback()
    assert(not pot.data.waterAmount)
end)

suite:test("Fill Container checks actual stew recipients even when inventory stacks have no item data", function()
    local f = fixture()
    f.modules["needs.thirstController"] = nil
    f.modules["conditions.conditionController"], f.modules["needs.statsEffect"] = {}, {}
    f.modules.temperatureController = { registerBaseTempMultiplier = noop }
    local thirst = f.load("needs.thirstController")
    local liquid = f.load("liquid.LiquidContainer")
    local bottleList = f.common.staticConfigs.bottleList
    bottleList.pot.type = "cookingPot"
    bottleList.cup = { capacity = 30 }
    bottleList.stonebowl = { capacity = 80, type = "cookingPot", holdsStew = true, serveWhenLoose = true }
    local inventory = { { object = { id = "cup" }, count = 4 }, { object = { id = "pot" }, count = 1 } }
    f.common.helper.getInventory = function() return inventory end
    local source = liquid.createFromReference(stew(40, "pot"))
    assert(not thirst.playerHasFillableContainers(source))
    table.insert(inventory, { object = { id = "stoneBowl" }, count = 1 })
    assert(thirst.playerHasFillableContainers(source))
    local stoneBowl = vessel("stoneBowl", { waterAmount = 40 })
    assert(not liquid.isPickupBlockedByWater(stoneBowl))
    stoneBowl.data.utensil = "cookingPot"
    assert(liquid.isPickupBlockedByWater(stoneBowl))
end)
suite:test("A hungry player can buy a hot meal with thirst disabled", function()
    local f = fixture()
    f.config.enableThirst = false
    f.load("camping.stewerController")
    f.load("merchants.stewMerchant")
    f.trigger("uiActivated")
    assert(f.service, "The innkeeper has no Hot Meal service")
    f.service.mouseClick()
    f.menu.buttons[1].callback()
    suite:expect(f.hunger).toBe(0)
    suite:expect(f.removed).toBe(1)
end)
suite:test("Thirst-only players cannot be charged when fully hydrated", function()
    local f = fixture()
    f.config.enableHunger, f.thirst = false, 0
    f.load("camping.stewerController")
    f.load("merchants.stewMerchant")
    f.trigger("uiActivated")
    f.service.mouseClick()
    if f.menu then f.menu.buttons[1].callback() end
    suite:expect(f.removed).toBe(0)
    suite:expect(f.load(actions .. "eatStew").enableRequirements(stew(20))).toBe(false)
end)
suite:test("Hot meal purchase checks gold again when selecting the dish", function()
    local f = fixture()
    f.load("camping.stewerController")
    f.load("merchants.stewMerchant")
    f.trigger("uiActivated")
    f.service.mouseClick()
    f.gold = 0
    f.menu.buttons[1].callback()
    suite:expect(f.removed).toBe(0)
    suite:expect(f.hunger).toBe(10)
end)
suite:test("The innkeeper only charges if the meal was consumed", function()
    local f = fixture()
    f.load("camping.stewerController")
    f.load("merchants.stewMerchant")
    f.trigger("uiActivated")
    f.service.mouseClick()
    f.blockMeal = true
    f.menu.buttons[1].callback()
    suite:expect(f.removed).toBe(0)
end)

local function liquidTimelineFixture(existing, ref, fuel)
    local f = existing
    f.modules["camping.campfire.Campfire"].defaults = { maxFuel = 14 }
    f.modules["camping.patinaController"] = { addPatina = noop }
    f.modules.temperatureController = { registerBaseTempMultiplier = noop }
    local function remap(value, a, b, low, high)
        return low + (value - a) * (high - low) / (b - a)
    end
    f.globals.math.remap = remap
    f.common.staticConfigs.cookingPots = { pot = true }
    f.common.staticConfigs.utensils.kettle = { type = "kettle" }
    local requireModule = f.globals.require
    f.globals.require = function(name)
        if name == "CraftingFramework.components.TimeGapSimulator" then
            local path = "MWSE/mods/CraftingFramework/components/TimeGapSimulator.lua"
            return setfenv(assert(loadfile(path)), f.globals)()
        end
        return requireModule(name)
    end
    f.globals.tes3ui.refreshTooltip = noop
    f.common.helper.calculateWaterHeatEffect = function(heat)
        return remap(heat, f.common.staticConfigs.hotWaterHeatValue, 100, 1, 10)
    end
    f.fire.data.isLit = true
    f.fire.data.fuelLevel = fuel
    f.fire.data.lastFuelUpdated = f.now
    f.fire.sceneNode = { getObjectByName = noop }
    f.support, f.supportKind = f.fire, "strong"
    f.common.helper.getHeatFromBelow = function(target)
        assert(target == ref)
        return f.support, f.supportKind
    end
    f.modules.referenceController.iterateReferences = function(kind, callback)
        if kind == "boiler" or kind == "stewer" or kind == "brewer" then callback(ref) end
        if kind == "fuelConsumer" then callback(f.fire) end
    end
    local start = f.globals.timer.start
    f.globals.timer.start = function(opts)
        if opts.duration == 1 and opts.iterations == -1 and (not f.boil or f.boil == opts.callback) then
            f.boil = opts.callback
            return { cancel = noop }
        end
        return start(opts)
    end
    f.load("camping.boilerController")
    f.load("camping.fuelConsumerController")
    f.load("camping.campfire.campfireLighting")
    f.load("camping.stewerController")
    f.load("camping.brewerController")
    f.trigger("loaded")
    return f
end

local function cookingVessel(kind, amount)
    if kind == "stew" then
        return vessel("pot", { waterAmount = amount, waterType = "stew", stewLevels = { meat = 30 } })
    end
    return vessel("kettle", { waterAmount = amount, waterType = kind == "tea" and "herb" or kind == "dirty" and "dirty" or nil })
end

local function readThermalState(ref)
    return ref.data.waterHeat or 0, ref.data.stewProgress or ref.data.teaProgress or 0
end

suite:test("Rest integrates cold-to-hot stew and cooling after the fire runs out in either update order", function()
    local function run(mode)
        local ref = cookingVessel("stew", 100)
        local f = liquidTimelineFixture(fixture(), ref, 0.44)
        if mode == "ticks" then f.boil() else f.trigger("calcRestInterrupt") end
        local start = f.now
        if mode == "ticks" then
            for i = 1, 400 do
                f.now = start + i / 100
                f.tick()
                f.boil()
                f.trigger("simulate", { timestamp = f.now })
            end
        else
            f.now = start + 4
            if mode == "timer-first" then
                f.tick()
                f.boil()
                f.trigger("simulate", { timestamp = f.now })
                suite:expect(ref.data.waterHeat or 0).toBe(0)
                suite:expect(ref.data.stewProgress or 0).toBe(0)
            end
            f.trigger("Ashfall:RestFinished", { hours = 4, isResting = true })
            if mode == "rest-first" then f.tick() end
            local heat, progress = readThermalState(ref)
            f.boil()
            f.trigger("simulate", { timestamp = f.now })
            suite:expect(ref.data.stewProgress).toBe(progress)
            suite:expect(ref.data.waterHeat or 0).toBe(heat)
        end
        suite:expect(f.fire.data.fuelLevel).toBe(0)
        suite:expect(ref.data.waterHeat or 0).toBe(0)
        assert(ref.data.stewProgress > 0 and ref.data.stewProgress < 100)
        suite:expect(ref.data.stewLevels.meat).toBe(30)
        return ref.data.stewProgress
    end

    local timerFirst, restFirst, ordinary = run("timer-first"), run("rest-first"), run("ticks")
    assert(math.abs(timerFirst - restFirst) < 1e-8)
    assert(math.abs(restFirst - ordinary) < 1.25)
end)

suite:test("An interrupted wait warms cold water and credits only the part spent above the stew threshold", function()
    local ref = cookingVessel("stew", 100)
    local f = liquidTimelineFixture(fixture(), ref, 2)
    f.trigger("calcRestInterrupt")
    f.now = f.now + 0.40
    f.trigger("Ashfall:RestFinished", { hours = 0.40, isResting = false })
    assert(ref.data.waterHeat > 80 and ref.data.waterHeat < 100)
    assert(ref.data.stewProgress > 0 and ref.data.stewProgress < 25)
    local heat, progress = readThermalState(ref)
    f.tick()
    f.boil()
    suite:expect(ref.data.stewProgress).toBe(progress)
    suite:expect(ref.data.waterHeat).toBe(heat)
    f.trigger("calcRestInterrupt")
    f.now = f.now + 0.6
    f.tick()
    f.boil()
    f.trigger("Ashfall:RestFinished", { hours = 0.6, isResting = false })
    suite:expect(ref.data.stewProgress).toBe(100)
end)

suite:test("A hung pot uses its own fuel and retains partial stew across a clock reset", function()
    local f = fixture()
    local ref = f.fire
    ref.data.utensil, ref.data.utensilId = "cookingPot", "pot"
    ref.data.waterAmount, ref.data.stewLevels, ref.data.stewProgress = 100, { meat = 30 }, 25
    ref.data.waterHeat, ref.data.lastWaterUpdated, ref.data.lastStewUpdated = 24, 1000, 1000
    liquidTimelineFixture(f, ref, 0.22)
    f.trigger("simulate", { timestamp = 2000 })
    suite:expect(ref.data.waterHeat).toBe(24)
    suite:expect(ref.data.stewProgress).toBe(25)
    f.trigger("calcRestInterrupt")
    f.now = f.now + 2
    f.tick()
    f.boil()
    f.trigger("Ashfall:RestFinished", { hours = 2, isResting = true })
    suite:expect(ref.data.stewProgress).toBe(25) -- too little wood to reach 80
    suite:expect(ref.data.waterHeat or 0).toBe(0)
end)

suite:test("Water that boils during a wait stays clean after the fire dies and the kettle cools", function()
    local dirty = cookingVessel("dirty", 100)
    local f = liquidTimelineFixture(fixture(), dirty, 0.60)
    f.trigger("calcRestInterrupt")
    f.now = f.now + 4
    f.tick()
    f.trigger("Ashfall:RestFinished", { hours = 4, isResting = true })
    suite:expect(dirty.data.waterHeat or 0).toBe(0)
    suite:expect(dirty.data.waterType).toBe(nil)
end)


suite:test("A later rest samples the new support and continues an interrupted tea brew only once", function()
    local ref = cookingVessel("tea", 100)
    local f = liquidTimelineFixture(fixture(), ref, 3)
    f.support = nil
    f.trigger("calcRestInterrupt")
    f.now = f.now + 1
    f.tick()
    f.boil()
    f.trigger("Ashfall:RestFinished", { hours = 1, isResting = false })
    suite:expect(ref.data.waterHeat or 0).toBe(0)
    suite:expect(ref.data.teaProgress or 0).toBe(0)

    f.support = f.fire
    f.trigger("calcRestInterrupt")
    f.now = f.now + 0.40
    f.trigger("Ashfall:RestFinished", { hours = 0.40, isResting = false })
    local heat, progress = readThermalState(ref)
    assert(heat > 80 and progress > 0 and progress < 100)
    f.tick()
    f.trigger("simulate", { timestamp = f.now })
    suite:expect(ref.data.teaProgress).toBe(progress)
    f.trigger("calcRestInterrupt")
    f.now = f.now + 0.6
    f.tick()
    f.trigger("Ashfall:RestFinished", { hours = 0.6, isResting = true })
    suite:expect(ref.data.teaProgress).toBe(100)
end)

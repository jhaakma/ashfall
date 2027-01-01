local suite, root = ...

local function noop() end
local function fixture()
    local f = { data = { tempLimit = 0 }, handlers = {}, spells = {}, active = {}, messages = {} }
    local event = {}
    function event.register(name, callback)
        f.handlers[name] = f.handlers[name] or {}
        table.insert(f.handlers[name], callback)
    end
    function event.unregister(name, callback)
        for i, fn in ipairs(f.handlers[name] or {}) do
            if fn == callback then table.remove(f.handlers[name], i) return end
        end
    end
    function event.trigger(name, data)
        for _, callback in ipairs(f.handlers[name] or {}) do callback(data) end
    end
    f.trigger = event.trigger
    local mobile = {
        attributes = {{base=40}, {base=30}, {base=20}, {}, {base=40}, {base=80}},
        health = {base=100, current=40}, fatigue = {base=100, current=100}, magicka = {base=100, current=100},
        resistBlightDisease = 0,
        isAffectedByObject = function(_, spell) return f.active[spell.id] end,
    }
    f.mobile = mobile
    local tes3 = {
        player = { data = { Ashfall = f.data }, mobile = mobile }, mobilePlayer = mobile,
        worldController = { daysPassed = {value=1}, hour = {value=10} },
        effect = {drainAttribute=17, fortifyAttribute=79}, attribute = {strength=0, intelligence=1, willpower=2, speed=4, endurance=5},
        objectType = {spell=1}, scanCode = {}, event = {loaded="loaded"},
        getObject = function(id) return f.spells[id] end,
        iterateObjects = function() return noop end,
        addSpell = function(p) f.active[p.spell.id or p.spell] = true end,
        removeSpell = function(p) f.active[p.spell.id] = nil end,
        messageBox = function(m) table.insert(f.messages, type(m) == "table" and m.message or m) end,
        setStatistic = function(p) p.reference[p.name].base = p.base end,
        getEffectMagnitude = function() return 0 end,
        findGlobal = function() return {value=20} end,
        getPlayerCell = function() return { hasWater = false } end,
        getCurrentWeather = noop,
        menuMode = noop,
        wakeUp = function()
            assert(mobile.waiting)
            mobile.waiting = false
            f.woke = true
        end,
    }
    f.clock = tes3.worldController.hour
    local env = setmetatable({
        event = event, tes3 = tes3, mwscript = {addSpell = tes3.addSpell}, timer = { start = noop },
        tes3ui = { menuMode = noop, registerID = function(id) return id end },
        table = setmetatable({choice = function(t) return t[1] end}, {__index=table}),
        math = setmetatable({
            random = function() return 2 end,
            clamp = function(n, lo, hi) return math.max(lo, math.min(n, hi)) end,
            remap = function(x, a, b, c, d) return c + (x - a) / (b - a) * (d - c) end,
        }, {__index=math}),
    }, {__index=_G})
    local common = {
        data = f.data, createLogger = function() return {trace=noop, debug=noop} end,
        helper = {
            getIsSleeping=noop, getIsWaiting=noop, getIsTraveling=noop, getInTent=noop,
            checkRefSheltered=noop, getInside=function() return not f.outside end,
        },
        staticConfigs = {},
    }
    local modules = {
        ["common.common"] = common,
        ["needs.needsUI"] = {addNeedsBlockToMenu=noop},
        ["animation.animationController"] = {},
    }
    function env.require(name)
        local key = assert(name:match("^mer%.ashfall%.(.+)$"), name)
        if not modules[key] then
            local path = root .. "/MWSE/mods/" .. name:gsub("%.", "/") .. ".lua"
            modules[key] = setfenv(assert(loadfile(path)), env)()
        end
        return modules[key]
    end
    f.config = env.require("mer.ashfall.MCM.defaultConfig")
    modules.config = {config=f.config}
    f.conditions = env.require("mer.ashfall.conditions.conditionConfig")
    common.staticConfigs.conditionConfig = f.conditions
    f.stats = env.require("mer.ashfall.needs.statsEffect")
    f.sleep = env.require("mer.ashfall.needs.sleepController")
    f.temp = env.require("mer.ashfall.temperatureController")
    f.wetness = env.require("mer.ashfall.tempEffects.wetness")
    function f.rest(resting, hours)
        f.trigger("uiShowRestMenu", {scripted=resting, allowRest=resting})
        f.trigger("calcRestInterrupt", {resting=resting, waiting=not resting})
        tes3.worldController.hour.value = tes3.worldController.hour.value + hours
        f.trigger("menuExit")
    end
    function f.menu(allowRest)
        local controls = {}
        local menu = { updateLayout = noop }
        function menu:findChild(id)
            controls[id] = controls[id] or {visible=true, registerBefore=noop, parent={children={{},{}}}}
            return controls[id]
        end
        f.trigger("uiShowRestMenu", {scripted=false, allowRest=allowRest})
        f.trigger("uiActivated", {element=menu})
        return controls
    end
    return f
end

suite:test("Scorching, flu, dysentery and warmth scale each attribute separately", function()
    local f = fixture()
    local function check(condition, value, id, effect, attr1, amount1, attr2, amount2)
        local effects = {{id=effect, attribute=attr1}, {id=effect, attribute=attr2}}
        f.spells[id] = {id=id, effects=effects}
        condition:setValue(value)
        condition:scaleSpellValues()
        suite:expect(effects[1].min).toBe(amount1)
        suite:expect(effects[1].max).toBe(amount1)
        suite:expect(effects[2].min).toBe(amount2)
        suite:expect(effects[2].max).toBe(amount2)
    end
    check(f.conditions.temp, 90, "fw_cond_scorching", 17, 5,24, 0,4)
    check(f.conditions.flu, 90, "ashfall_d_flu", 17, 5,16, 1,3)
    check(f.conditions.dysentery, 90, "ashfall_d_dysentry", 17, 4,8, 2,4)
    check(f.conditions.temp, 30, "fw_cond_warm", 79, 5,4, 2,1)
end)

suite:test("Blight survives condition refresh and stays gone after a cure", function()
    local f = fixture()
    local blight = f.conditions.blightness
    local id = "ash-chancre"
    f.spells[id] = {id=id, name="Ash Chancre"}
    blight:setValue(100)
    blight:conditionChanged()
    suite:expect(f.messages[1]).toBe("You have contracted Ash Chancre.")
    suite:expect(blight:getValue()).toBe(0)
    blight:updateConditionEffects()
    suite:expect(f.active[id]).toBe(true)
    f.active[id] = nil
    blight:updateConditionEffects()
    suite:expect(f.active[id]).toBe(nil)
end)

suite:test("Awake tiredness follows the configured hourly rate", function()
    local f = fixture()
    f.sleep.calculate(1)
    suite:expect(f.conditions.tiredness:getValue()).toBe(f.config.loseSleepRate / 10)
end)

suite:test("Werewolf tiredness only scales new gains, independently of tick size", function()
    local f = fixture()
    f.mobile.werewolf = true
    local tiredness = f.conditions.tiredness
    for _, count in ipairs({1, 4}) do
        tiredness:setValue(40)
        for i=1,count do f.sleep.calculate(1/count) end
        suite:expect(tiredness:getValue()).toBe(43)
    end
    f.rest(false, 5)
    suite:expect(tiredness:getValue()).toBe(52)
    f.rest(true, 1)
    suite:expect(tiredness:getValue()).toBe(46)
end)

suite:test("Long vanilla waits stop tiredness at Exhausted and notify once", function()
    local f = fixture()
    f.conditions.tiredness:setValue(79)
    f.rest(false, 8)
    f.trigger("menuExit")
    suite:expect(f.conditions.tiredness:getValue()).toBe(80)
    suite:expect(#f.messages).toBe(1)
    suite:expect(f.messages[1]).toBe("You are exhausted.")
end)

suite:test("A vanilla Wait ends at the first exhausted hour and accounts for only elapsed time", function()
    local f = fixture()
    local tired = f.conditions.tiredness
    tired:setValue(75)
    f.mobile.waiting = true
    f.trigger("calcRestInterrupt", { waiting = true, resting = false })
    f.clock.value = 11
    f.trigger("enterFrame")
    suite:expect(f.mobile.waiting).toBe(true)
    f.clock.value = 12
    f.trigger("enterFrame")
    suite:expect(f.woke == true).toBe(true)
    suite:expect(tired:getValue()).toBe(75)
    f.trigger("menuExit")
    suite:expect(tired:getValue()).toBe(80)
    suite:expect(#f.messages).toBe(1)
    suite:expect(#(f.handlers.enterFrame or {})).toBe(0)
end)

suite:test("Exhausted players cannot wait again, including forced outdoor waits", function()
    for _, outside in ipairs({true, false}) do
        local f = fixture()
        f.outside = outside
        f.conditions.tiredness:setValue(80)
        local controls = f.menu(outside)
        suite:expect(controls.MenuRestWait_wait_button.visible).toBe(false)
    end
end)

suite:test("Temperature warnings name the actual rest or wait action", function()
    for _, mode in ipairs({"rest", "wait", "forced"}) do
        local f = fixture()
        f.outside = mode == "forced"
        f.data.tempLimit = -90
        local controls = f.menu(mode ~= "wait")
        local action = mode == "rest" and "rest" or "wait"
        suite:expect(controls.MenuRestWait_label_text.text).toBe("It is too cold to "..action..", you must find shelter!")
    end
end)

suite:test("Rest Until Healed applies the hunger cap once in either activation order", function()
    for _, reverse in ipairs({false, true}) do
        local f = fixture()
        f.conditions.hunger:setValue(70)
        local handlers = f.handlers.uiActivated
        if reverse then handlers[1], handlers[2] = handlers[2], handlers[1] end
        local controls = f.menu(true)
        suite:expect(controls.MenuRestWait_untilhealed_button.visible).toBe(true)
        suite:expect(f.stats.getMaxStat("health")).toBe(50)
        f.mobile.health.current = 50
        suite:expect(f.menu(true).MenuRestWait_untilhealed_button.visible).toBe(false)
        f.stats.calculate()
        suite:expect(f.mobile.health.base).toBe(100)
    end
end)

suite:test("Loading another character discards temporary rest health and pending wait", function()
    local f = fixture()
    f.conditions.hunger:setValue(70)
    f.menu(false)
    f.trigger("calcRestInterrupt", { waiting = true, resting = false })
    f.mobile.health = { current = 20, base = 150 }
    f.trigger("loaded")
    f.stats.calculate()
    suite:expect(f.mobile.health.base).toBe(150)
    suite:expect(#(f.handlers.enterFrame or {})).toBe(0)
end)

suite:test("Wetness slows warming and speeds cooling at either internal heat level", function()
    local f = fixture()
    f.temp.registerInternalHeatSource("warmth")
    f.temp.registerExternalHeatSource("ambient")
    f.data.coverageRating = 0
    for _, warmth in ipairs({0, 10}) do
        for _, wet in ipairs({0, 50, 100}) do
            f.data.baseTemp, f.data.warmth = warmth, warmth
            f.conditions.wetness:setValue(wet)
            f.wetness.calculateWetTemp(0)
            -- Offset the separate cooling effect to isolate the rate of change.
            suite:expect(f.data.wetTemp).toBe(-35 * wet / 100)
            f.data.ambient = -warmth - f.data.wetTemp
            f.data.temp = -30
            f.temp.calculate(0.01)
            suite:expect(f.data.temp).toBe(-30 + 3 * (1 - 0.5 * wet / 100))
            f.data.temp = 30
            f.temp.calculate(0.01)
            suite:expect(f.data.temp).toBe(30 - 3 * (1 + wet / 100))
        end
    end
end)

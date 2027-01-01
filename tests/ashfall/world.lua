local testFolder = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])") or "./"
local suite, dataFiles = ...

local function noop() end
local function fixture()
    local hooks, queue = {}, {}
    local event = { death = "death", uiObjectTooltip = "uiObjectTooltip" }
    function event.register(name, callback)
        hooks[name] = hooks[name] or {}
        hooks[name][callback] = true
    end
    function event.unregister(name, callback)
        if hooks[name] then hooks[name][callback] = nil end
    end
    function event.count(name)
        local count = 0
        for _ in pairs(hooks[name] or {}) do count = count + 1 end
        return count
    end
    function event.trigger(name, data)
        for callback in pairs(hooks[name] or {}) do
            if callback(data) == false then return false end
        end
        return true
    end
    local timer = { real = "real" }
    function timer.start(spec)
        function spec:cancel() self.cancelled = true end
        table.insert(queue, spec)
        return spec
    end
    function timer.tick()
        local spec = assert(table.remove(queue, 1))
        if not spec.cancelled then spec.callback() end
    end
    function timer.drain()
        for _ = 1, 30 do
            if #queue == 0 then return end
            timer.tick()
        end
        error("Unexpected timer loop")
    end
    local tes3 = {
        player = {}, mobilePlayer = {}, event = event, messageBox = noop, playSound = noop,
        makeSafeObjectHandle = function(ref)
            return { valid = function() return not ref.deleted end, getObject = function() return ref end }
        end,
    }
    local helper = {
        daysToHours = function(n) return n * 24 end,
        weeksToHours = function(n) return n * 168 end,
        enableControls = function() tes3.controlsDisabled = false end,
        disableControls = function() tes3.controlsDisabled = true end,
    }
    local common = {
        createLogger = function() return { trace = noop, debug = noop, warn = noop, error = noop } end,
        helper = helper, skills = { survival = { current = 100 }, pottery = { exercise = noop } },
    }
    local storage = {
        new = noop,
        clearNearbyMaterialsCache = noop,
        getNearbyMaterials = function() return {} end,
        removeItem = function(_, e) return tes3.removeItem(e) end,
    }
    local cf = { ReferenceManager = { new = noop }, MaterialStorage = storage,
        Material = { refreshInventory = noop }, CarryableContainer = {} }
    local modules = {
        ["mer.ashfall.common.common"] = common, CraftingFramework = cf,
        ["CraftingFramework.carryableContainers.components.ItemInstance"] = {},
    }
    local env = setmetatable({
        tes3 = tes3, event = event, timer = timer, include = function(name) return modules[name] end,
        math = setmetatable({
            clamp = function(v, low, high) return math.max(low, math.min(high, v)) end,
            random = function(_, max) return max end,
        }, { __index = math }),
    }, { __index = _G })
    function env.require(name)
        if not modules[name] then
            local root = name:match("^mer%.ashfall%.") and dataFiles or "."
            local base = root .. "/MWSE/mods/" .. name:gsub("%.", "/")
            local chunk = loadfile(base .. ".lua") or assert(loadfile(base .. "/init.lua"))
            modules[name] = setfenv(chunk, env)() or true
        end
        return modules[name]
    end
    function env.stub(names)
        for _, name in ipairs(names) do modules["mer.ashfall." .. name] = {} end
    end
    env.common, env.cf, env.modules = common, cf, modules
    function env.setMaterialSource(getItems, remove)
        storage.getNearbyMaterials = function()
            local rows = {}
            for id, count in pairs(getItems()) do
                rows[#rows + 1] = { item = { id = id }, count = count, storedIn = tes3.player,
                    storageInstance = storage }
            end
            return rows
        end
        storage.removeItem = function(_, e) return remove(e.item.id, e.count) end
    end
    return env
end

local wheelRecipe = { id = "pot", name = "Pot", clayAmount = 2, difficulty = 20,
    craftingMethod = "wheel", canCraft = function() return true end }
assert(loadfile(testFolder .. "pottery.lua"))(suite, fixture)

local handRecipe = { id = "lamp", name = "Oil Lamp", clayAmount = 1, difficulty = 15,
    craftingMethod = "hand", canCraft = function() return true end }

local function wheelFixture()
    local f = fixture()
    f.stub{ "clay.UnfiredPottery", "clay.PotteryRecipe", "clay.MortarAndPestle", "clay.RawClay",
        "clay.Visuals.PotteryDecals", "clay.Dampness.DampVisuals", "clay.Util.NormalsHack" }
    f.modules["CraftingFramework.components.PreviewPane"] = {}
    f.timer.delayOneFrame = function(callback) f.timer.start{ callback = callback } end
    f.common.helper.fadeTimeOut = function(_, _, _, _, onDark)
        if onDark then f.timer.start{ type = f.timer.real, callback = onDark } end
    end
    f.xp, f.refunded, f.shaped, f.spins = 0, 0, 0, 0
    f.common.skills.pottery.exercise = function(_, points) f.xp = f.xp + points end
    f.shards, f.hasMortar = 2, true
    f.require("mer.ashfall.clay.MortarAndPestle").playerHasMortarAndPestle = function() return f.hasMortar end
    local temper = f.require("mer.ashfall.clay.Temper")
    f.setMaterialSource(function() return { [temper.temperId] = f.shards } end, function(id, count)
        assert(id == temper.temperId and count <= f.shards)
        local removed = math.min(count, f.maxShardsRemoved or count)
        f.shards = f.shards - removed
        return removed
    end)
    f.cf.CarryableContainer.refreshInventoryStats = noop
    f.tes3.addItem = function(e)
        if e.item.testClay then
            return f.require("mer.ashfall.clay.RawClay").returnClay(e.count, e.item.tempered)
        end
        assert(e.item.id == temper.temperId)
        f.shards = f.shards + e.count
        return e.count
    end
    local recipes = f.require("mer.ashfall.clay.PotteryRecipe")
    recipes.getAllRecipesByMethod = function(method) return { method == "hand" and handRecipe or wheelRecipe } end
    recipes.getRecipeByRawItemId = function(id) return id == handRecipe.id and handRecipe or wheelRecipe end
    local rawClay = f.require("mer.ashfall.clay.RawClay")
    f.lots = { rawCount = 2, temperedCount = 2 }
    rawClay.getPlayerClayLots = function() return f.lots end
    rawClay.takePlayerClay = function(count, tempered)
        local key = tempered and "temperedCount" or "rawCount"
        if f.lots[key] < count then return false end
        f.lots[key] = f.lots[key] - count
        return true, { { source = { storedIn = f.tes3.player, storageInstance = f.cf.MaterialStorage,
            item = { testClay = true, tempered = tempered } }, count = count } }
    end
    rawClay.returnClay = function(count, tempered)
        local key = tempered and "temperedCount" or "rawCount"
        f.lots[key] = f.lots[key] + count
        f.refunded = f.refunded + count
        return count
    end
    f.require("mer.ashfall.clay.UnfiredPottery").createPotteryRef = function(e)
        f.shaped = f.shaped + 1
        f.pottery = e
        return {}
    end
    local wheel = f.require("mer.ashfall.clay.PotteryWheel")
    local shapingAnimation = f.require("mer.ashfall.clay.ShapingAnimation")
    f.tes3.niType = { NiTriShape = 1, NiGeomMorpherController = 2 }
    f.table = setmetatable({
        traverse = function(nodes)
            f.walks = (f.walks or 0) + 1
            local i = 0
            return function()
                i = i + 1
                return nodes[1].children[i]
            end
        end,
    }, { __index = table })
    local function isType(self, kind) return self.kind == kind end
    local function morph()
        return { kind = 2, active = true, isInstanceOfType = isType }
    end
    f.stages = { { kind = 1, data = {}, isInstanceOfType = isType, controller = morph() } }
    f.require("mer.ashfall.clay.Util.NormalsHack").prepare = function(data, preserveEnds)
        data.preserveEnds = preserveEnds
        data.markAsChanged = function() data.changed = true end
        return function() data.updates = (data.updates or 0) + 1 end
    end
    local node = { getObjectByName = function() return { children = f.stages } end }
    local instance = setmetatable({
        reference = { tempData = {} }, data = {},
        attachAnimNode = function(self)
            return shapingAnimation.prepareNormals(self:getAttachNode():getObjectByName("Ashfall_ClayAnimMesh"))
        end,
        removeAnimNode = noop,
        spin = function() f.spins = f.spins + 1 end,
        getAttachNode = function() return node end,
        getAttachNodeGlobalPosition = function() return {} end,
        setPreviewClay = function(_, recipe, tempered)
            f.previewCount, f.previewTempered = recipe and recipe.clayAmount or 0, tempered
        end,
    }, { __index = wheel })
    return f, instance
end

suite:test("Wheel previews matching clay for both recipe sizes and clears it when the menu closes", function()
    local f, wheel = wheelFixture()
    local menuClass = f.require("mer.ashfall.clay.ShapingMenu")
    local destroy
    f.tes3ui = {
        createMenu = function()
            return {
                id = "menu", getContentElement = function() return {} end,
                registerBefore = function(_, event, callback) if event == "destroy" then destroy = callback end end,
            }
        end,
        enterMenuMode = noop,
    }
    local menu = menuClass:new{ wheel = wheel, recipes = { wheelRecipe, handRecipe } }
    menu:createMenu()
    menu.results.selectedShapeId = wheelRecipe.id
    menu:updateWheelClay()
    suite:expect(f.previewCount).toBe(2)
    suite:expect(menu:checkRequirements()).toBe(true)
    menu.results.selectedShapeId = handRecipe.id
    menu:updateWheelClay()
    suite:expect(f.previewCount).toBe(1)
    destroy()
    suite:expect(f.previewCount).toBe(0)
    suite:expect(f.lots.rawCount).toBe(2)
    suite:expect(f.lots.temperedCount).toBe(2)
    suite:expect(wheel.data.clayAmount == nil).toBe(true)
end)

suite:test("Wheel applies an optional preview pitch before rendering the tempered mould", function()
    local f = wheelFixture()
    local menuClass = f.require("mer.ashfall.clay.ShapingMenu")
    local mould = { id = "mould", previewPitchOffset = -15 }
    local node, defaultRotation = {}, {}
    local tilt, refreshes = nil, 0
    f.tes3.getObject = function(id) return { id = id } end
    f.tes3matrix33 = { new = function()
        tilt = setmetatable({ toRotationX = function(self, angle) self.angle = angle end }, {
            __mul = function(rotation, base) return { rotation = rotation, base = base } end,
        })
        return tilt
    end }
    f.require("mer.ashfall.clay.Visuals.PotteryDecals").get = function(id)
        assert(id == "temper")
        return { applyDecal = function(_, target) target.tempered = true end }
    end
    local preview = {
        updatePreview = function(_, data)
            assert(data.rotationAxis == "z")
            node.rotation, node.tempered = defaultRotation, false
        end,
        getNifElement = function() return { sceneNode = node } end,
        rotate = function(_, delta)
            assert(delta == 0 and node.tempered and node.rotation.rotation == tilt)
            refreshes = refreshes + 1
        end,
    }
    local menu = setmetatable({ previewPane = preview, applyTemper = true,
        results = { selectedShapeId = mould.id }, recipeDict = { mould = mould, pot = wheelRecipe } },
        { __index = menuClass })

    menu:updatePreview()
    assert(tilt and tilt.angle == math.rad(-15) and node.rotation.base == defaultRotation and refreshes == 1)
    menu.results.selectedShapeId = wheelRecipe.id
    menu:updatePreview()
    assert(node.tempered and node.rotation == defaultRotation and refreshes == 1)
end)

suite:test("Wheel selects available temper automatically and disallows mixed two-lump recipes", function()
    local f, wheel = wheelFixture()
    local menuClass = f.require("mer.ashfall.clay.ShapingMenu")
    local menu = menuClass:new{ wheel = wheel, recipes = { wheelRecipe } }
    menu.results.selectedShapeId = wheelRecipe.id
    f.lots.rawCount = 1
    menu:updateWheelClay()
    suite:expect(f.previewTempered).toBe(true)
    suite:expect(f.previewCount).toBe(2)
    f.lots.temperedCount = 1
    menu:updateWheelClay()
    suite:expect(f.previewCount).toBe(2)
    suite:expect(menu:checkRequirements()).toBe(false)
end)

local function shapingControls(f)
    f.tes3.uiState = { normal = 0, disabled = 1 }
    local buttons = {}
    local block = {
        createBlock = function(self) return self end,
        createThinBorder = function(self) return self end,
        updateLayout = noop, destroy = noop,
        createButton = function(_, e)
            local button = { text = e.text, widget = {}, register = function(self, event, fn) self[event] = fn end }
            buttons[e.id] = button
            return button
        end,
    }
    return block, buttons
end

local function selectionFixture(extraHandRecipe, useRegisteredCups)
    local f, wheel = wheelFixture()
    local block, buttons = shapingControls(f)
    local menu = f.require("mer.ashfall.clay.ShapingMenu")
    menu.createTitle = noop
    menu.createPreview, menu.updatePreview = noop, noop
    block.getContentElement = function() return {} end
    block.registerBefore = function(_, name, fn) if name == "destroy" then block.destroy = fn end end
    block.createVerticalScrollPane, block.createTextSelect = block.createBlock, block.createButton
    block.destroyChildren = function() f.labels = {} end
    block.createLabel = function(_, label)
        f.labels[label.text] = label
        return label
    end
    f.tes3.getObject = function(id) return { id = id } end
    f.tes3.palette = { headerColor = "header", disabledColor = "disabled" }
    f.tes3ui = { findMenu = function() return block end, createMenu = function() return block end,
        enterMenuMode = noop, leaveMenuMode = noop, getPalette = function(color) return color end }
    local first = { id = "cup", name = "Cup", shape = "cup", clayAmount = 1, craftingMethod = "wheel",
        animationMesh = "cup.nif", canCraft = function() return true end, difficulty = 1 }
    local second = { id = "tea", name = "Teapot", clayAmount = 2, craftingMethod = "wheel",
        animationMesh = "tea.nif", canCraft = function() return f.common.skills.pottery.current >= 25 end, difficulty = 25 }
    local recipes = f.require("mer.ashfall.clay.PotteryRecipe")
    if useRegisteredCups then
        f.stub{ "clay.Kiln", "clay.Brick", "bushcrafting.config", "bushcrafting.featureFlags" }
        f.modules["mer.ashfall.clay.PotteryRecipe"] = nil
        f.table.copy = table.deepcopy
        f.table.copymissing = function(values, defaults)
            for key, value in pairs(defaults) do if values[key] == nil then values[key] = value end end
        end
        local logger = f.common.createLogger()
        logger.assert = function(_, condition, message) assert(condition, message) end
        f.common.createLogger = function() return logger end
        local registeredRecipes = f.require("mer.ashfall.clay.PotteryRecipe")
        for _, recipe in ipairs(f.require("mer.ashfall.clay.config").potteryRecipes) do
            if recipe.name == "Cup" then registeredRecipes.registerRecipe(recipe) end
        end
        recipes.getAllRecipesByMethod = registeredRecipes.getAllRecipesByMethod
        recipes.getRecipeByRawItemId = registeredRecipes.getRecipeByRawItemId
    else
        recipes.getAllRecipesByMethod = function(method)
            return method == "wheel" and { second, first } or { handRecipe, extraHandRecipe }
        end
        recipes.getRecipeByRawItemId = function(id)
            return ({ cup = first, tea = second, lamp = handRecipe })[id] or extraHandRecipe and extraHandRecipe.id == id and extraHandRecipe
        end
    end
    f.require("mer.ashfall.clay.Dampness.DampVisuals").update = function(node) node.damp = true end
    f.require("mer.ashfall.clay.Visuals.PotteryDecals").get = function()
        return { applyDecal = function(_, node) node.temper = true end,
            removeDecal = function(_, node) node.temper = false end }
    end
    local isType = f.stages[1].isInstanceOfType
    f.tes3.loadMesh = function(path, cache)
        assert(cache == false)
        assert(path == "cup.nif" or path == "tea.nif"
            or path:lower() == "ashfall\\pot\\cup1_anim.nif"
            or path == "ashfall\\clay\\cup_hand_a.nif" or path == "hand.nif"
            or path == "ashfall\\clay\\clay_base.nif" or path == "ashfall\\clay\\clay_base_2.nif")
        if f.missing then return nil end
        local off = { active = false }
        local morph = { active = true, kind = 2, isInstanceOfType = isType, nextController = off, lowKeyFrame = 0, highKeyFrame = 3 }
        local vis = { active = true, isInstanceOfType = isType, nextController = morph, lowKeyFrame = 0, highKeyFrame = 3 }
        local child = { data = {}, kind = 1, isInstanceOfType = isType, controller = vis }
        return { path = path, scale = 1, children = { child }, vis = vis, morph = morph, off = off, update = noop }
    end
    local attach = {
        worldTransform = { scale = 1 },
        attachChild = function(self, node)
            assert(not f.node and not node.vis.active and not node.morph.active)
            f.node, node.parent = node, self
        end,
        detachChild = function(_, node) assert(node == f.node); f.node, node.parent = nil, nil end,
        getObjectByName = function(_, name) if f.node and f.node.name == name then return f.node end end,
        update = noop, updateEffects = noop,
    }
    wheel.attachAnimNode, wheel.removeAnimNode, wheel.setPreviewClay = nil, nil, nil
    wheel.getAttachNode = function() return attach end
    f.common.skills.pottery.current = useRegisteredCups and 24 or 25
    wheel:openMoldingMenu()
    return f, wheel, buttons
end

suite:test("The configured wheel Cup opens at Pottery 25 and stays the sole Cup at 24", function()
    local f, _, buttons = selectionFixture(nil, true)
    local wheelCup = buttons["Ashfall:PotteryShapeButton_ashfall_raw_cup_01"]
    local confirm = buttons["Ashfall:ShapingMenuConfirmButton"]

    wheelCup.mouseClick()
    assert(confirm.disabled and wheelCup.widget.state == f.tes3.uiState.disabled)
    assert(f.labels["Pottery Skill: 24/25"].color == "disabled")
    confirm.mouseClick()
    f.timer.drain()
    assert(f.shaped == 0 and f.lots.rawCount == 2 and f.shards == 2)

    assert(not buttons["Ashfall:PotteryShapeButton_ashfall_raw_cup_hand"])

    f.common.skills.pottery.current = 25
    wheelCup.mouseClick()
    assert(not confirm.disabled and f.labels["Pottery Skill: 25/25"].color == nil)
    assert(f.node.path:lower() == "ashfall\\pot\\cup1_anim.nif")
    confirm.mouseClick()
    f.timer.drain()
    suite:expect(f.shaped).toBe(1)
    suite:expect(f.pottery.objectId).toBe("ashfall_raw_cup_01")
    suite:expect(f.lots.rawCount).toBe(1)
    suite:expect(f.xp).toBe(27)
end)

suite:test("Selecting built-in hand morphs freezes the first pose and reuses the same attached clip", function()
    local recipe = { id = "hand_clay", name = "Hand clay", clayAmount = 1, craftingMethod = "hand",
        animationMesh = "hand.nif", canCraft = function() return true end, difficulty = 10 }
    local f, wheel, buttons = selectionFixture(recipe)
    wheel.reference.sceneNode = {}
    wheel:getAttachNode().worldTransform.scale = 1.5
    local mobile = f.tes3.mobilePlayer
    mobile.controlsDisabled, mobile.jumpingDisabled, mobile.attackDisabled, mobile.magicDisabled = false, false, false, false
    local clock = { value = 1 }
    f.tes3.findGlobal = function() return clock end
    buttons["Ashfall:PotteryShapeButton_hand_clay"].mouseClick()
    local frozen = f.node
    assert(frozen.path == recipe.animationMesh and frozen.morph.frequency == 0)
    assert(not frozen.morph.active and not frozen.vis.active and frozen.scale == 2 / 3)
    buttons["Ashfall:ShapingMenuConfirmButton"].mouseClick()
    f.timer.tick()
    assert(f.node == frozen and frozen.name == "Ashfall_ShapingAnimation" and not wheel.preview)
    assert(frozen.morph.active and frozen.vis.active and frozen.morph.phase == 0 and frozen.scale == 2 / 3)
    f.event.trigger("enterFrame", { delta = 1.5 })
    assert(frozen.morph.phase == 1.5 and f.shaped == 0 and f.spins == 0)
    f.event.trigger("enterFrame", { delta = 1.5 })
    assert(frozen.morph.phase == 3 and f.shaped == 0)
    f.event.trigger("enterFrame", { delta = 0.01 })
    assert(f.shaped == 1 and f.spins == 0 and not f.node and not wheel:isAnimating())
    assert(f.pottery.objectId == recipe.id and clock.value == 1.1 and not mobile.controlsDisabled)
end)

suite:test("Selecting a recipe pauses its own mesh and confirmation resumes the same controllers", function()
    local f, wheel, buttons = selectionFixture()
    local confirm = buttons["Ashfall:ShapingMenuConfirmButton"]
    assert(confirm.text == "Temper and Shape")
    assert(f.node.path == "cup.nif" and f.node.damp and f.node.temper)
    f.common.skills.pottery.current = 15
    buttons["Ashfall:PotteryShapeButton_tea"].mouseClick()
    local tea = f.node
    assert(tea.path == "tea.nif" and confirm.disabled and not tea.morph.active)
    assert(confirm.text == "Shape")
    f.common.skills.pottery.current = 25
    buttons["Ashfall:WheelAddTemper"].mouseClick()
    assert(f.node == tea and not tea.temper and not tea.vis.active)
    assert(confirm.text == "Shape Without Temper")
    buttons["Ashfall:WheelClayType"].mouseClick()
    assert(f.node == tea and tea.temper and not confirm.disabled)
    assert(confirm.text == "Shape Tempered Clay")
    confirm.mouseClick()
    assert(f.node == tea and not tea.vis.active and f.lots.temperedCount == 2)
    f.timer.tick()
    assert(f.node == tea and tea.morph.active and tea.vis.active and not tea.off.active)
    assert(tea.temper and tea.name == "Ashfall_ClayAnimMesh" and f.lots.temperedCount == 0)
    f.timer.drain()
    assert(f.shaped == 1 and not f.node and not wheel.preview)
end)

suite:test("Wheel refreshes a stale temper confirmation and waits for the revised action", function()
    local f, wheel, buttons = selectionFixture()
    local confirm = buttons["Ashfall:ShapingMenuConfirmButton"]
    f.cf.MaterialStorage.clearNearbyMaterialsCache = function() f.shards = 0 end

    assert(confirm.text == "Temper and Shape")
    confirm.mouseClick()
    f.timer.drain()
    assert(confirm.text == "Shape Without Temper" and not confirm.disabled)
    assert(f.lots.rawCount == 2 and f.lots.temperedCount == 2 and f.shaped == 0 and wheel.preview)

    confirm.mouseClick()
    f.timer.drain()
    assert(f.lots.rawCount == 1 and f.lots.temperedCount == 2 and f.pottery.tempered == false)
end)

suite:test("Wheel never substitutes raw clay on a stale stored-tempered confirmation", function()
    local f, wheel, buttons = selectionFixture()
    buttons["Ashfall:WheelClayType"].mouseClick()
    local confirm = buttons["Ashfall:ShapingMenuConfirmButton"]
    assert(confirm.text == "Shape Tempered Clay")
    f.lots.temperedCount = 0
    f.shards = 0

    confirm.mouseClick()
    f.timer.drain()
    assert(confirm.text == "Shape Without Temper" and not confirm.disabled)
    assert(f.lots.rawCount == 2 and f.shaped == 0 and wheel.preview)
end)

suite:test("Grey wheel recipes stay selectable and explain skill and matching-clay shortages", function()
    local f, _, buttons = selectionFixture()
    local cup = buttons["Ashfall:PotteryShapeButton_cup"]
    local tea = buttons["Ashfall:PotteryShapeButton_tea"]
    local confirm = buttons["Ashfall:ShapingMenuConfirmButton"]

    f.common.skills.pottery.current = 15
    cup.mouseClick()
    assert(cup.widget.state == f.tes3.uiState.normal and tea.widget.state == f.tes3.uiState.disabled)
    tea.mouseClick()
    assert(confirm.disabled and f.labels["Pottery Skill: 15/25"].color == "disabled")
    assert(f.labels["Raw Clay x2"] and f.labels["Raw Clay x2"].color == nil)

    f.common.skills.pottery.current = 25
    f.lots.rawCount, f.lots.temperedCount = 1, 1
    cup.mouseClick()
    assert(tea.widget.state == f.tes3.uiState.disabled)
    tea.mouseClick()
    assert(confirm.disabled and f.labels["Raw Clay x2"].color == "disabled")
    assert(f.labels["More matching clay needed"])
    assert(f.labels["Pottery Skill: 25/25"].color == nil)

    f.lots.temperedCount = 2
    tea.mouseClick()
    assert(not confirm.disabled and tea.widget.state == f.tes3.uiState.normal)
    assert(f.labels["Tempered Clay x2"] and f.labels["Tempered Clay x2"].color == nil)
end)

suite:test("Changing wheel selections, missing materials and cancelling leave no stale preview", function()
    local f, wheel, buttons = selectionFixture()
    local selectTea = buttons["Ashfall:PotteryShapeButton_tea"].mouseClick
    f.lots.rawCount, f.lots.temperedCount = 1, 1
    selectTea()
    local tea = f.node
    assert(tea.path == "tea.nif" and buttons["Ashfall:ShapingMenuConfirmButton"].disabled)
    buttons["Ashfall:PotteryShapeButton_lamp"].mouseClick()
    assert(f.node.path == "ashfall\\clay\\clay_base.nif" and not f.node.vis.active)
    selectTea()
    assert(f.node ~= tea and f.node.path == "tea.nif")
    buttons["Ashfall:ShapingMenuCancelButton"].mouseClick()
    assert(not f.node and not wheel.preview and f.spins == 0 and f.lots.rawCount == 1 and f.shards == 2)
end)

suite:test("Hand recipes on the wheel preview the required clay size without spending it", function()
    local f, wheel, buttons = selectionFixture{
        id = "large", name = "Large mould", clayAmount = 2, craftingMethod = "hand", canCraft = function() return true end,
    }
    buttons["Ashfall:PotteryShapeButton_large"].mouseClick()
    assert(f.node.path == "ashfall\\clay\\clay_base_2.nif" and f.node.damp and f.node.temper)
    buttons["Ashfall:WheelAddTemper"].mouseClick()
    assert(not f.node.temper)
    buttons["Ashfall:PotteryShapeButton_lamp"].mouseClick()
    assert(f.node.path == "ashfall\\clay\\clay_base.nif" and not f.node.temper)
    buttons["Ashfall:ShapingMenuCancelButton"].mouseClick()
    assert(not f.node and not wheel.preview and f.lots.rawCount == 2 and f.shards == 2)
end)

suite:test("Hand shaping keeps the wheel lump through fade-out until the pottery swap", function()
    local f, wheel, buttons = selectionFixture()
    buttons["Ashfall:PotteryShapeButton_lamp"].mouseClick()
    local lump, fades = f.node, 0
    assert(buttons["Ashfall:ShapingMenuConfirmButton"].text == "Temper and Shape by Hand")
    f.common.helper.fadeTimeOut = function(_, _, _, _, onDark)
        assert(f.node == lump and f.shaped == 0)
        fades = fades + 1
        f.timer.start{ type = f.timer.real, callback = onDark }
    end
    buttons["Ashfall:ShapingMenuConfirmButton"].mouseClick()
    assert(lump and f.node == lump and fades == 0 and f.lots.rawCount == 2)
    f.timer.tick()
    assert(f.node == lump and fades == 1 and f.lots.rawCount == 1 and wheel:isAnimating())
    f.timer.tick()
    assert(f.shaped == 1 and not f.node and not wheel.preview and not wheel:isAnimating())
    assert(fades == 1 and f.lots.rawCount == 1 and f.spins == 0)
end)

suite:test("Failed and interrupted hand shaping clear the wheel lump", function()
    for _, failure in ipairs({ "busy", "debit", "invalidated", "fade" }) do
        local f, wheel, buttons = selectionFixture()
        buttons["Ashfall:PotteryShapeButton_lamp"].mouseClick()
        buttons["Ashfall:ShapingMenuConfirmButton"].mouseClick()
        if failure == "busy" then wheel:setAnimatingState(true) end
        if failure == "debit" then f.lots.rawCount = 0 end
        if failure == "fade" then f.common.helper.fadeTimeOut = function() error("failed fade") end end
        f.timer.tick()
        if failure == "invalidated" then
            assert(f.node and wheel:isAnimating())
            f.event.trigger("objectInvalidated", { object = wheel.reference })
        end
        assert(not f.node and not wheel.preview)
        f.timer.drain()
        assert(f.shaped == 0 and f.lots.rawCount == (failure == "debit" and 0 or 2) and f.shards == 2)
    end
end)

suite:test("The wheel lists one Cup and previews hand-only and wheel-only shapes directly", function()
    local f, _, buttons = selectionFixture{
        id = "cup_hand", name = "Cup", shape = "cup", clayAmount = 1, craftingMethod = "hand",
        canCraft = function() return true end,
    }
    local wheelCup = buttons["Ashfall:PotteryShapeButton_cup"]
    local confirm = buttons["Ashfall:ShapingMenuConfirmButton"]
    assert(wheelCup.text == "Cup" and not buttons["Ashfall:PotteryShapeButton_cup_hand"])
    assert(not buttons["Ashfall:PotteryShapeTab_hand"] and not buttons["Ashfall:PotteryShapeTab_wheel"])
    assert(f.node.path == "cup.nif" and confirm.text == "Temper and Shape")

    buttons["Ashfall:PotteryShapeButton_lamp"].mouseClick()
    assert(f.node.path == "ashfall\\clay\\clay_base.nif" and confirm.text == "Temper and Shape by Hand")

    buttons["Ashfall:PotteryShapeButton_tea"].mouseClick()
    assert(f.node.path == "tea.nif" and confirm.text == "Temper and Shape")
    assert(f.lots.rawCount == 2 and f.shards == 2 and f.shaped == 0 and f.spins == 0)
end)

suite:test("A bad wheel mesh or failed debit never leaves clay attached", function()
    local f, wheel, buttons = selectionFixture()
    local selectTea = buttons["Ashfall:PotteryShapeButton_tea"].mouseClick
    f.missing = true
    selectTea()
    local confirm = buttons["Ashfall:ShapingMenuConfirmButton"]
    assert(not f.node and confirm.disabled)
    f.missing = false
    selectTea()
    confirm.mouseClick()
    f.lots.rawCount = 0
    f.timer.drain()
    assert(not f.node and not wheel.preview and f.spins == 0 and f.shards == 2)
end)


local function openWorkClay(shards, hasMortar, includeCup)
    local f = wheelFixture()
    f.shards, f.hasMortar = shards, hasMortar
    local block, buttons = shapingControls(f)
    f.tes3ui = { findMenu = function() return block end, leaveMenuMode = noop,
        getPalette = function(color) return color end }
    f.tes3.getObject = function(id) return { id = id } end
    f.tes3.palette = { headerColor = "header", disabledColor = "disabled" }
    f.common.skills.pottery.current = 100
    local menu = f.require("mer.ashfall.clay.ShapingMenu")
    menu.createMenu = function(self)
        self.elements.menu = block
        return block
    end
    menu.createTitle, menu.createCancelButton = noop, noop
    block.createVerticalScrollPane, block.createTextSelect = block.createBlock, block.createButton
    block.destroyChildren = function() f.labels = {} end
    block.createLabel = function(_, label)
        f.labels[label.text] = label
        return label
    end
    menu.createPreview = function(self)
        self.previewPane = {
            updatePreview = function(_, preview) f.previewedItem = preview and preview.item.id end,
            getNifElement = noop,
            destroy = noop,
        }
    end
    f.common.helper.createTooltip = function(e) f.tooltip = e.header end
    local expected = handRecipe
    if includeCup then
        local handCup = { id = "cup_hand", name = "Cup", shape = "cup", clayAmount = 1, craftingMethod = "hand", difficulty = 10,
            canCraft = function() return true end }
        local wheelCup = { id = "cup_wheel", name = "Cup", shape = "cup", clayAmount = 1, craftingMethod = "wheel", difficulty = 25,
            canCraft = function() return true end }
        local recipes = f.require("mer.ashfall.clay.PotteryRecipe")
        recipes.getAllRecipesByMethod = function(method)
            if method == "wheel" then return { wheelCup, wheelRecipe } end
            return { handRecipe, handCup }
        end
        recipes.getRecipeByRawItemId = function(id)
            return ({ [handCup.id] = handCup, [wheelCup.id] = wheelCup,
                [wheelRecipe.id] = wheelRecipe, [handRecipe.id] = handRecipe })[id]
        end
        expected = handCup
    end
    f.require("mer.ashfall.clay.Temper").isTempered = function() return false end
    f.common.helper.getStackCount = function(clay) return clay.count end
    f.common.helper.reduceReferenceStack = function(clay, count) clay.count = clay.count - count end
    local clay = { count = 1 }
    f.require("mer.ashfall.clay.ClayWorking").openCraftMenu(clay)
    assert(not buttons["Ashfall:PotteryShapeTab_hand"] and not buttons["Ashfall:PotteryShapeTab_wheel"])
    local function confirm()
        buttons["Ashfall:ShapingMenuConfirmButton"].mouseClick()
        f.timer.drain()
        suite:expect(clay.count).toBe(0)
        suite:expect(f.pottery.objectId).toBe(expected.id)
    end
    return f, buttons["Ashfall:HandAddTemper"], confirm, buttons["Ashfall:ShapingMenuConfirmButton"], buttons, clay
end

suite:test("Work Clay picks the hand Cup and previews wheel-only shapes without spending materials", function()
    local f, temper, confirm, action, buttons, clay = openWorkClay(1, true, true)
    local handCup = buttons["Ashfall:PotteryShapeButton_cup_hand"]
    local wheelOnly = buttons["Ashfall:PotteryShapeButton_pot"]
    assert(handCup.text == "Cup" and not buttons["Ashfall:PotteryShapeButton_cup_wheel"])
    assert(f.previewedItem == "cup_hand" and not action.disabled)
    assert(wheelOnly.widget.state == f.tes3.uiState.disabled)

    wheelOnly.help()
    assert(f.tooltip == "Requires pottery wheel")
    wheelOnly.mouseClick()
    assert(f.previewedItem == wheelRecipe.id and action.disabled and temper.disabled)
    assert(f.labels["Requires pottery wheel"].color == "disabled")
    action.mouseClick()
    f.timer.drain()
    assert(f.shaped == 0 and clay.count == 1 and f.lots.rawCount == 2 and f.shards == 1)

    handCup.mouseClick()
    assert(f.previewedItem == "cup_hand" and action.text == "Temper and Shape by Hand")
    confirm()
    assert(f.shaped == 1 and f.lots.rawCount == 2 and f.shards == 0)
end)

suite:test("Work Clay selects temper by default with a shard and mortar", function()
    local f, button, confirm, action = openWorkClay(1, true)
    suite:expect(button.text).toBe("Use Raw Clay")
    suite:expect(button.disabled).toBe(false)
    suite:expect(action.text).toBe("Temper and Shape by Hand")
    suite:expect(f.shards).toBe(1)
    confirm()
    suite:expect(f.pottery.tempered).toBe(true)
    suite:expect(f.shards).toBe(0)
end)

suite:test("Work Clay asks again when a carried mortar is lost before confirmation", function()
    local f, _, confirm, action = openWorkClay(1, true)
    f.hasMortar = false
    action.mouseClick()
    f.timer.drain()
    assert(action.text == "Shape by Hand Without Temper" and not action.disabled)
    assert(f.shaped == 0 and f.shards == 1)
    confirm()
    assert(f.pottery.tempered == false and f.shards == 1)
end)

suite:test("Work Clay disables Add Temper without a shard or without a mortar", function()
    for _, ingredients in ipairs({ { shards = 0, mortar = true }, { shards = 1, mortar = false } }) do
        local f, button, confirm = openWorkClay(ingredients.shards, ingredients.mortar)
        suite:expect(button.text).toBe("Add Temper")
        suite:expect(button.disabled).toBe(true)
        button.mouseClick()
        confirm()
        suite:expect(f.pottery.tempered).toBe(false)
        suite:expect(f.shards).toBe(ingredients.shards)
    end
end)

suite:test("Work Clay honors Use Raw Clay and keeps the available shard", function()
    local f, button, confirm = openWorkClay(1, true)
    suite:expect(button.text).toBe("Use Raw Clay")
    button.mouseClick()
    suite:expect(button.text).toBe("Add Temper")
    suite:expect(button.disabled).toBe(false)
    confirm()
    suite:expect(f.pottery.tempered).toBe(false)
    suite:expect(f.shards).toBe(1)
end)

suite:test("Wheel defaults to temper when eligible and remembers using raw clay as recipes change", function()
    local f, wheel = wheelFixture()
    local menuClass = f.require("mer.ashfall.clay.ShapingMenu")
    local column, buttons = shapingControls(f)
    local menu = menuClass:new{ wheel = wheel, recipes = { wheelRecipe, handRecipe } }
    menu.update = menu.updateWheelClay
    menu:createWheelControls(column)
    local addTemper = buttons["Ashfall:WheelAddTemper"]
    f.shards = 1
    menu.results.selectedShapeId = handRecipe.id
    menu:update()
    suite:expect(f.previewCount).toBe(1)
    suite:expect(f.previewTempered).toBe(true)
    suite:expect(addTemper.disabled).toBe(false)
    menu.results.selectedShapeId = wheelRecipe.id
    menu:update()
    suite:expect(f.previewCount).toBe(2)
    suite:expect(f.previewTempered).toBe(false)
    suite:expect(addTemper.disabled).toBe(true)
    suite:expect(menu:checkRequirements()).toBe(true)
    addTemper.mouseClick()
    menu.results.selectedShapeId = handRecipe.id
    menu:update()
    suite:expect(f.previewTempered).toBe(true)
    addTemper.mouseClick()
    f.hasMortar = false
    menu:update()
    suite:expect(addTemper.disabled).toBe(true)
    suite:expect(menu:checkRequirements()).toBe(true)
    f.hasMortar = true
    menu.results.selectedShapeId = wheelRecipe.id
    f.shards = 2
    menu:update()
    suite:expect(addTemper.disabled).toBe(false)
    suite:expect(f.previewTempered).toBe(false)
    buttons["Ashfall:WheelClayType"].mouseClick()
    suite:expect(menu:checkRequirements()).toBe(true)
    suite:expect(menu.hasTemper).toBe(true)
    suite:expect(f.lots.rawCount).toBe(2)
    suite:expect(f.lots.temperedCount).toBe(2)
    suite:expect(f.shards).toBe(2)
end)

suite:test("Adding temper at either shaping method spends one shard per raw lump and awards practice once", function()
    for _, recipe in ipairs({ wheelRecipe, handRecipe }) do
        local f, wheel = wheelFixture()
        local menu
        f.require("mer.ashfall.clay.ShapingMenu").show = function(self) menu = self end
        wheel:openMoldingMenu()
        menu.okayCallback{ selectedShapeId = recipe.id, tempered = false, applyTemper = true }
        suite:expect(f.lots.rawCount).toBe(2)
        suite:expect(f.shards).toBe(2)
        f.timer.tick()
        suite:expect(f.lots.rawCount).toBe(2 - recipe.clayAmount)
        suite:expect(f.lots.temperedCount).toBe(2)
        suite:expect(f.shards).toBe(2 - recipe.clayAmount)
        f.timer.drain()
        suite:expect(f.pottery.tempered).toBe(true)
        suite:expect(f.xp).toBe(recipe.difficulty + 2)
    end
end)

suite:test("A partial temper debit and a failed shape both refund the raw clay and shards", function()
    local f, wheel = wheelFixture()
    f.maxShardsRemoved = 1
    wheel:startSpinning(wheelRecipe, false, true)
    suite:expect(f.shards).toBe(2)
    suite:expect(f.lots.rawCount).toBe(2)
    suite:expect(f.spins).toBe(0)
    f.maxShardsRemoved = nil
    f.require("mer.ashfall.clay.UnfiredPottery").createPotteryRef = noop
    wheel:startSpinning(wheelRecipe, false, true)
    f.timer.drain()
    suite:expect(f.shards).toBe(2)
    suite:expect(f.lots.rawCount).toBe(2)
    suite:expect(f.lots.temperedCount).toBe(2)
    suite:expect(f.xp).toBe(0)
end)

suite:test("Wheel menu includes hand recipes and spends one matching lump when hand shaping starts", function()
    local f, wheel = wheelFixture()
    local menuClass = f.require("mer.ashfall.clay.ShapingMenu")
    local menu
    menuClass.show = function(self) menu = self end
    wheel:openMoldingMenu()
    suite:expect(#menu.recipes).toBe(2)
    menu.okayCallback{ selectedShapeId = handRecipe.id, tempered = true }
    suite:expect(f.lots.temperedCount).toBe(2)
    f.timer.tick()
    suite:expect(f.lots.temperedCount).toBe(1)
    suite:expect(f.event.trigger("save")).toBe(false)
    f.timer.drain()
    suite:expect(f.shaped).toBe(1)
    suite:expect(f.pottery.objectId).toBe(handRecipe.id)
    suite:expect(f.pottery.tempered).toBe(true)
    suite:expect(f.spins).toBe(0)
    suite:expect(f.xp).toBe(15)
    suite:expect(f.event.trigger("save")).toBe(true)
    suite:expect(wheel.data.clayAmount == nil).toBe(true)
end)

suite:test("Wheel normals follow the visible morph and leave the clay blank alone", function()
    local f, wheel = wheelFixture()
    local final = f.stages[1]
    local blank = { kind = 1, data = {}, isInstanceOfType = final.isInstanceOfType,
        controller = { isInstanceOfType = final.isInstanceOfType } }
    local forming = { name = "Forming Clay", kind = 1, data = {}, isInstanceOfType = final.isInstanceOfType,
        controller = { isInstanceOfType = final.isInstanceOfType, nextController = final.controller } }
    f.stages = { final, blank, forming }
    final.appCulled, forming.appCulled = true, true
    wheel:startSpinning(wheelRecipe, true)
    f.event.trigger("simulate")
    assert(not forming.data.updates and not final.data.updates)
    forming.appCulled = false
    f.event.trigger("simulate")
    forming.appCulled, final.appCulled = true, false
    f.event.trigger("simulate")
    f.timer.drain()
    f.event.trigger("simulate")
    suite:expect(f.walks).toBe(1)
    suite:expect(forming.data.updates).toBe(1)
    suite:expect(final.data.updates).toBe(1)
    assert(not blank.data.updates and not blank.data.changed)
    assert(final.data.changed and forming.data.changed)
    assert(forming.data.preserveEnds and not final.data.preserveEnds)
end)

suite:test("Wheel normals clear every frame and blend only smooth UV seams", function()
    local f = fixture()
    local ffi = require("ffi")
    f.modules.ffi = ffi
    f.mwse = { memory = { addressOf = function(data) return data end } }
    local normals = f.require("mer.ashfall.clay.Util.NormalsHack")
    local data = ffi.new("NiTriShapeData[1]")
    -- Two UV islands share the origin and form unequal areas. A third
    -- island has a deliberately separate normal at the same position.
    local vertices = ffi.new("NiPoint3[9]", {
        {0,0,0}, {2,0,0}, {0,1,0},
        {0,0,0}, {0,1,0}, {0,0,1},
        {0,0,0}, {0,0,1}, {1,0,0},
    })
    local faces = ffi.new("Triangle[3]", { {0,1,2}, {3,4,5}, {6,7,8} })
    local values = ffi.new("NiPoint3[10]")
    for i = 0, 5 do values[i].z = 1 end
    for i = 6, 8 do values[i].y = 1 end
    values[9].x = 23
    data[0].vertexCount, data[0].triangleCount = 9, 3
    data[0].vertex, data[0].triangleList, data[0].normal = vertices, faces, values
    data[0].normal = nil
    assert(not pcall(normals.prepare, data))
    data[0].normal = values
    faces[2].v2 = 9
    assert(not pcall(normals.prepare, data))
    faces[2].v2 = 8
    local keepEnds = normals.prepare(data, true)
    keepEnds()
    assert(values[0].x == 0 and values[0].z == 1)
    local update = normals.prepare(data)
    update()
    for _, i in ipairs{ 0, 3 } do
        assert(math.abs(values[i].x - 1 / math.sqrt(5)) < 1e-6)
        assert(math.abs(values[i].z - 2 / math.sqrt(5)) < 1e-6)
    end
    vertices[1].x = 1
    values[8].z = 500
    update()
    assert(math.abs(values[0].z - 1 / math.sqrt(2)) < 1e-6)
    assert(values[6].y == 1 and values[6].z == 0)
    assert(values[8].z == 0 and values[8].y == 1 and values[9].x == 23)
end)

suite:test("A normal spin spends the selected clay once and restores input and saves", function()
    local f, wheel = wheelFixture()
    wheel:startSpinning(wheelRecipe, true)
    suite:expect(f.lots.temperedCount).toBe(0)
    suite:expect(f.lots.rawCount).toBe(2)
    f.event.trigger("simulate")
    suite:expect(f.stages[1].data.updates).toBe(1)
    f.timer.drain()
    suite:expect(f.shaped).toBe(1)
    suite:expect(f.pottery.tempered).toBe(true)
    suite:expect(f.xp).toBe(20)
    suite:expect(f.event.trigger("save")).toBe(true)
    suite:expect(f.tes3.controlsDisabled).toBe(false)
end)

suite:test("Missing animation geometry or matching clay leaves inventory and saves available", function()
    local f, wheel = wheelFixture()
    local getAttachNode = wheel.getAttachNode
    wheel.getAttachNode = noop
    wheel:startSpinning(wheelRecipe, true)
    suite:expect(f.lots.temperedCount).toBe(2)
    wheel.getAttachNode = getAttachNode
    f.lots.temperedCount = 1
    wheel:startSpinning(wheelRecipe, true)
    suite:expect(f.lots.temperedCount).toBe(1)
    suite:expect(f.spins).toBe(0)
    suite:expect(f.event.trigger("save")).toBe(true)
end)

suite:test("A failed shape refunds the selected inventory clay without XP", function()
    local f, wheel = wheelFixture()
    f.require("mer.ashfall.clay.UnfiredPottery").createPotteryRef = noop
    wheel:startSpinning(wheelRecipe, true)
    f.timer.drain()
    suite:expect(f.lots.temperedCount).toBe(2)
    suite:expect(f.refunded).toBe(2)
    suite:expect(f.xp).toBe(0)
    suite:expect(f.tes3.controlsDisabled).toBe(false)
    suite:expect(f.event.trigger("save")).toBe(true)
end)

suite:test("Invalidating the wheel cancels either method and refunds the clay", function()
    local f, wheel = wheelFixture()
    wheel:startSpinning(wheelRecipe, true)
    f.event.trigger("objectInvalidated", { object = wheel.reference })
    suite:expect(f.tes3.controlsDisabled).toBe(false)
    wheel:startHandShaping(handRecipe, false)
    f.event.trigger("objectInvalidated", { object = wheel.reference })
    f.timer.drain()
    suite:expect(f.shaped).toBe(0)
    suite:expect(f.refunded).toBe(3)
    suite:expect(f.event.trigger("save")).toBe(true)
end)

suite:test("Loading a save during spinning clears its hooks without refunding into the new save", function()
    local f, wheel = wheelFixture()
    wheel:startSpinning(wheelRecipe, true)
    suite:expect(f.event.trigger("save")).toBe(false)
    f.event.trigger("loaded", {})
    suite:expect(f.event.trigger("save")).toBe(true)
    suite:expect(f.event.count("simulate")).toBe(0)
    suite:expect(f.refunded).toBe(0)
end)

suite:test("Legacy loaded or interrupted wheel clay is returned once", function()
    local f, wheel = wheelFixture()
    wheel.data.clayAmount = 2
    wheel.data.isClayTempered = true
    wheel:returnLegacyClay()
    wheel:returnLegacyClay()
    suite:expect(f.lots.temperedCount).toBe(4)
    wheel.data.clayAmount = 0
    wheel.data.itemBeingProcessed = wheelRecipe.id
    wheel:returnLegacyClay()
    wheel:returnLegacyClay()
    suite:expect(f.lots.rawCount).toBe(4)
    suite:expect(wheel.data.clayAmount == nil and wheel.data.itemBeingProcessed == nil).toBe(true)
end)

suite:test("Taking nearby clay removes exact lots and refunds a partial debit to the container", function()
    local f = fixture()
    f.stub{ "clay.Temper" }
    local rawClay = f.require("mer.ashfall.clay.RawClay")
    local bag, data = {}, {}
    local clay = { id = rawClay.rawClayId }
    f.require("mer.ashfall.clay.Temper").isTempered = function() return false end
    f.cf.MaterialStorage.getNearbyMaterials = function()
        return {
            { storedIn = bag, item = clay, count = 1, itemDatas = { data }, storageInstance = f.cf.MaterialStorage },
            { storedIn = f.tes3.player, item = clay, count = 1, storageInstance = f.cf.MaterialStorage },
        }
    end
    f.cf.CarryableContainer.refreshInventoryStats = noop
    f.tes3.removeItem = function(e)
        if e.reference == bag and e.itemData == data and e.count == 1 then return 1 end
        return 0
    end
    local returned, refundSource
    f.tes3.addItem = function(e) returned, refundSource = e.count, e.reference return e.count end
    suite:expect(rawClay.takePlayerClay(2, false)).toBe(false)
    suite:expect(returned).toBe(1)
    suite:expect(refundSource == bag).toBe(true)
end)

suite:test("Pottery uses Crafting Framework's registered stock and safe nearby containers", function()
    local f = fixture()
    local player, containerType = f.tes3.player, 1
    player.tempData, player.object = {}, { name = "Player", inventory = {} }
    player.position = { distance = function(_, position) return position.distance end }
    f.tes3.objectType = { container = containerType }
    f.timer.delayOneFrame = noop
    f.table = setmetatable({ copy = table.deepcopy }, { __index = table })
    local mapper = { references = {}, iterateReferences = function(self, visit)
        for ref in pairs(self.references) do visit(ref) end
    end }
    local carryable = { new = noop, isBrokenStorage = function(ref) return ref.broken end,
        getCarryableContainersInInventory = function() return {} end }
    f.modules["CraftingFramework.util.Util"] = { createLogger = function()
        return setmetatable({ assert = function(_, ok, message) assert(ok, message) end },
            { __index = function() return noop end })
    end }
    f.modules["CraftingFramework.components.ReferenceManager"] = { new = function() return mapper end }
    f.modules["CraftingFramework.carryableContainers.components.CarryableContainer"] = carryable
    local storage = f.require("CraftingFramework.components.MaterialStorage")
    f.cf.MaterialStorage = storage
    local item = { id = "clay", name = "Clay" }
    local function container(options)
        options.position = { distance = options.distance or 80 }
        options.object = { name = "Chest", objectType = containerType, inventory = { { object = item, count = 2 } } }
        return options
    end
    local chest = container{}
    local locked = container{ locked = true }
    local owned = container{ owned = true }
    local far = container{ distance = 1001 }
    local trapped = container{ trapped = true }
    local worldRefs = { chest, locked, owned, far, trapped }
    f.tes3.getActiveCells = function()
        return { { iterateReferences = function()
            local i = 0
            return function() i = i + 1 return worldRefs[i] end
        end } }
    end
    f.tes3.getLocked = function(e) return e.reference.locked end
    f.tes3.getTrap = function(e) return e.reference.trapped end
    f.tes3.getOwner = function(e) return e.reference.owned end
    f.tes3.hasOwnershipAccess = function(e) return not e.target.owned end
    local pile = { object = { name = "Registered storage" }, baseObject = { id = "stock" },
        position = { distance = 100 }, count = 1 }
    storage:new{
        isStorage = function(_, ref) return ref == pile end,
        getMaterials = function(self, ref)
            return { { item = item, storedIn = ref, count = ref.count, storageInstance = self } }
        end,
        removeItem = function(_, e)
            local removed = e.count + (pile.extraDebit or 0)
            e.reference.count = e.reference.count - removed
            return removed
        end,
    }
    mapper.references[pile] = true
    f.tes3.removeItem = function(e)
        local stack = e.reference.object.inventory[1]
        stack.count = stack.count - e.count
        return e.count
    end
    local ingredients = f.require("mer.ashfall.clay.Ingredients")
    suite:expect(ingredients.getCount("clay")).toBe(3)
    chest.locked = true
    suite:expect(ingredients.withdraw("clay", 3)).toBe(nil)
    suite:expect(pile.count).toBe(1)
    chest.locked = false
    local receipt = ingredients.withdraw("clay", 3)
    suite:expect(#receipt).toBe(2)
    suite:expect(pile.count).toBe(0)
    suite:expect(chest.object.inventory[1].count).toBe(0)
    for _, excluded in ipairs({ locked, owned, far, trapped }) do
        suite:expect(excluded.object.inventory[1].count).toBe(2)
    end
    pile.count, pile.extraDebit = 2, 1
    local refunded = 0
    f.tes3.addItem = function(e)
        assert(e.reference == player and e.item == item)
        refunded = e.count
        return e.count
    end
    suite:expect(ingredients.withdraw("clay", 1)).toBe(nil)
    suite:expect(refunded).toBe(2)
end)

local function brickFixture()
    local f = fixture()
    f.stub{ "clay.Temper" }
    f.clay = 3
    f.common.helper.isModifierKeyPressed = function() return f.modifier end
    f.common.helper.pickUpToInventory = function(ref) f.pickedUp = ref end
    f.tes3ui = {
        menuMode = function() return false end,
        showMessageMenu = function(menu) f.menu = menu end,
    }
    f.tes3.objectType = { miscItem = 1 }
    f.tes3.hasOwnershipAccess = function(e) return not e.target.owned end
    f.tes3.getPlayerActivationDistance = function() return 100 end
    local position = { distance = function() return 0 end }
    local mount = { worldTransform = { translation = position } }
    f.tes3.player.position = position
    f.cf.Material.registerMaterials = noop
    local function copy(source)
        local result = {}
        for key, value in pairs(source) do result[key] = value end
        return result
    end
    f.table = setmetatable({ copy = copy }, { __index = table })
    f.cf.MenuActivator = { new = function(_, data)
        data.openMenu = function(self) f.opened = self end
        return data
    end }
    f.tes3.getObject = function(id) return { id = id } end
    local raw = f.require("mer.ashfall.clay.RawClay").rawClayId
    f.setMaterialSource(function() return { [raw] = f.clay } end, function(id, count)
        assert(id == raw and count <= f.clay)
        f.clay = f.clay - count
        return count
    end)
    f.tes3.addItem = function(e)
        assert(e.item.id == raw)
        f.clay = f.clay + e.count
        return e.count
    end
    f.modules["CraftingFramework.util.Util"] = { createLogger = f.common.createLogger, validate = noop }
    f.modules["CraftingFramework.components.MaterialStorage"] = f.cf.MaterialStorage
    f.cf.MaterialStorage.defaultSearchDistance = 1000
    f.table.keys = function(items)
        local keys = {}
        for id in pairs(items) do keys[#keys + 1] = id end
        return keys
    end
    f.table.size = function(items) return #f.table.keys(items) end
    f.cf.Tool = f.require("CraftingFramework.components.Tool")
    f.stub{ "clay.Kiln", "bushcrafting.config", "clay.OilLampRecords" }
    local brick = f.require("mer.ashfall.clay.Brick")
    brick.initialise()
    local config = f.require("mer.ashfall.clay.config")
    brick.menuActivator.recipes = config.brickRecipes
    local mould = f.require("mer.ashfall.clay.BrickMould")
    local object = { id = brick.mouldId }
    local ref = {
        object = object, baseObject = object, position = position,
        sceneNode = { getObjectByName = function() return mount end },
        cell = { iterateReferences = function()
            local returned
            return function()
                if not returned then returned = true return f.brick end
            end
        end },
    }
    f.tes3.createReference = function(params)
        if f.failCreate then return end
        f.brick = { object = { id = params.object }, position = position }
        return f.brick
    end
    f.brickType, f.mould, f.ref = brick, mould, ref
    function f.activate()
        return mould.onActivate{ activator = f.tes3.player, target = ref }
    end
    return f
end

suite:test("Equipping the fired mould opens Brick Crafting only for the player", function()
    local f = brickFixture()
    local item = f.ref.object
    suite:expect(f.event.trigger("equip", { reference = {}, item = item })).toBe(true)
    suite:expect(f.opened).toBe(nil)
    suite:expect(f.event.trigger("equip", { reference = f.tes3.player, item = item })).toBe(false)
    suite:expect(f.opened).toBe(f.brickType.menuActivator)
    suite:expect(f.opened.name).toBe("Brick Crafting")
end)

suite:test("Placed and carried moulds open the same Brick Crafting tool requirement", function()
    local f = brickFixture()
    suite:expect(f.activate()).toBe(false)
    suite:expect(f.menu.buttons[1].text).toBe("Open Brick Crafting")
    suite:expect(f.menu.buttons[2].text).toBe("Make Brick")
    suite:expect(f.menu.buttons[3].text).toBe("Pick Up")
    suite:expect(#f.menu.buttons).toBe(3)
    f.menu.buttons[1].callback()
    local brick = f.brickType
    suite:expect(f.opened).toBe(brick.menuActivator)
    local direct
    for _, recipe in ipairs(f.opened.recipes) do
        if recipe.id == brick.directKilnRecipeId then direct = recipe end
    end
    suite:expect(direct.customRequirements).toBe(nil)
    local obj = { id = brick.mouldId, objectType = f.tes3.objectType.miscItem }
    f.tes3.getObject = function(id) if id == obj.id then return obj end end
    f.tes3.player.object = { inventory = { findItemStack = noop } }
    local cell = { isInterior = true }
    local other = { baseObject = obj, sceneNode = {}, position = 400, cell = cell, stackSize = 1 }
    f.tes3.player.cell = cell
    f.tes3.player.position = { distance = function(_, d) return d end }
    f.tes3.getActiveCells = function() return { cell } end
    cell.iterateReferences = function()
        local returned
        return function() if not returned then returned = true return other end end
    end
    local req = f.require("CraftingFramework.components.ToolRequirement"):new(direct.toolRequirements[1])
    f.ref.disabled = true
    suite:expect(req:hasTool()).toBe(true)
    other.owned = true
    suite:expect(req:hasTool()).toBe(false)
    suite:expect(f.event.trigger("equip", { reference = f.tes3.player, item = obj })).toBe(false)
    suite:expect(f.opened).toBe(brick.menuActivator)
    f.tes3.player.object.inventory.findItemStack = function() return { count = 1, object = obj } end
    suite:expect(req:hasTool()).toBe(true)
end)

suite:test("Physical mould pressing spends one clay and refunds failed placement", function()
    local f = brickFixture()
    f.activate()
    f.failCreate = true
    f.menu.buttons[2].callback()
    suite:expect(f.clay).toBe(3)
    f.failCreate = false
    f.menu.buttons[2].callback()
    suite:expect(f.clay).toBe(2)
    suite:expect(f.brick.object.id).toBe(f.brickType.rawId)
    f.menu.buttons[2].callback()
    suite:expect(f.clay).toBe(2)
    suite:expect(f.activate()).toBe(false)
    suite:expect(f.pickedUp).toBe(f.brick)
    f.modifier = true
    suite:expect(f.activate()).toBe(nil)
end)

local function planterFixture()
    local f = fixture()
    f.stub{ "items.planter.config", "items.planter.Seedling", "liquid.LiquidContainer", "activators.activatorController" }
    local planter = f.require("mer.ashfall.items.planter.Planter")
    return setmetatable({ logger = planter.logger, waterAmount = 1, plantId = "test", plantProgress = 1,
        timeUntilHarvestable = 144, updateDirtWater = noop, updatePlantMesh = noop }, { __index = planter })
end

suite:test("Placed planters show water when dry and watered on both tooltip routes", function()
    local f = fixture()
    f.stub{ "items.planter.Seedling", "liquid.LiquidContainer", "activators.activatorController",
        "referenceController" }
    f.tes3.objectType = {}
    f.tes3.iterateObjects = function() return next, {} end
    f.tes3.getObject = function() return { name = "Arrowroot" } end
    f.common.createLogger = function() return { doLog = noop } end
    f.modules["mer.ashfall.referenceController"].registerReferenceController = noop
    local activator
    f.modules["mer.ashfall.activators.activatorController"].registerActivator = function(spec)
        activator = spec
        return spec
    end
    local function addLabel(tooltip, message)
        table.insert(tooltip, message)
        return {}
    end
    f.common.helper.addLabelToTooltip = addLabel
    f.require("mer.ashfall.items.planter")

    local tooltip = { createLabel = function(self, spec) return addLabel(self, spec.text) end }
    local ref = {
        object = { id = "ashfall_planter_clay_01" },
        supportsLuaData = true,
        data = {},
        sceneNode = { getObjectByName = function(_, name)
            return (name == "ASHFALL_SOIL" or name == "ATTACH_PLANT") and {} or nil
        end },
    }
    local function check(expected)
        f.event.trigger("uiObjectTooltip", { reference = ref, tooltip = tooltip })
        suite:expect(table.concat(tooltip, "|")).toBe(expected)
        for i = #tooltip, 1, -1 do tooltip[i] = nil end
        activator.menuConfig.tooltipExtra(ref, tooltip)
        suite:expect(table.concat(tooltip, "|")).toBe(expected)
        for i = #tooltip, 1, -1 do tooltip[i] = nil end
    end
    check("Water: 0/50")
    ref.data = { waterAmount = 0, plantId = "arrowroot", plantProgress = 0.25 }
    check("Water: 0/50|Growth: 25%|Arrowroot")
    ref.data.waterAmount = 37.9
    check("Water: 37/50|Growth: 25%|Arrowroot")
end)

suite:test("One water accelerates only the first of 24 growth hours", function()
    local p = planterFixture()
    p.plantProgress = 0
    p:grow(24)
    suite:expect(p.plantProgress).toBe(27 / 336)
    suite:expect(p.waterAmount).toBe(0)
end)

suite:test("Watered recovery counts each hour once at the configured rate", function()
    local p = planterFixture()
    p:recover(24)
    suite:expect(p.timeUntilHarvestable).toBe(144 - 27)
    suite:expect(p.waterAmount).toBe(0)
end)

suite:test("Recovery only uses water up to the next harvest", function()
    local p = planterFixture()
    p.waterAmount, p.timeUntilHarvestable = 10, 8
    p:recover(24)
    suite:expect(p.timeUntilHarvestable).toBe(0)
    suite:expect(p.waterAmount).toBe(8)
end)

suite:test("Maximum survival rolls cannot exceed odd configured yields", function()
    local f = fixture()
    f.stub{ "config.skillConfigs", "harvest.config", "activators.Activator", "harvest.validator",
        "harvest.weaponHandler", "harvest.destructionManager" }
    local service = f.require("mer.ashfall.harvest.service")
    for _, count in ipairs{ 1, 3, 8, 15 } do
        suite:expect(service.calcNumHarvested{ count = count }).toBe(count)
    end
end)

local function skinFixture(transferCount)
    local f = fixture()
    local t = f.tes3
    t.weaponType = { shortBladeOneHand = 1 }
    t.player.mobile = { readiedWeapon = { object = { type = 1 } } }
    local stack = { object = { name = "sword" }, count = 2, variables = { { condition = 3 } } }
    local corpse = { mobile = { isDead = true }, object = { inventory = { stack } }, data = {},
        delete = function(self) self.deleted = true end, enable = function(self) self.enabled = true end }
    t.getPlayerTarget = function() return corpse end
    t.addItem = noop
    t.transferItem = function(e)
        assert(e.from == corpse and e.to == t.player and e.item == stack.object and e.itemData == nil)
        corpse.requested = e.count
        return transferCount
    end
    f.modules["mer.ashfall.config"] = { config = { enableSkinning = true } }
    f.modules["mer.ashfall.skinning.config"] = { extraSkinnables = {} }
    f.modules["mer.ashfall.harvest.service"] = { checkHarvested = noop, degradeWeapon = noop,
        getAccumulatedStrength = noop, accumulateStrength = function() return true end }
    f.modules["mer.ashfall.harvest.destructionManager"] = {
        getDestructionLimit = function() return 1 end, getRefHeight = noop,
        isExhausted = function() return true end, demolish = function(e) e.callback(corpse) end,
    }
    f.modules["mer.ashfall.skinning.service"] = {
        getSkinnableIngredients = function() return { meat = true } end, harvest = noop,
    }
    f.stub{ "interop" }
    f.table = setmetatable({ size = function() return 1 end }, { __index = table })
    f.require("mer.ashfall.skinning")
    f.event.trigger("attackHit", { reference = t.player })
    return corpse
end

suite:test("Skinning moves whole stacks through MWSE including individual item data", function()
    local corpse = skinFixture(2)
    suite:expect(corpse.requested).toBe(2)
    suite:expect(corpse.deleted).toBe(true)
end)

suite:test("A partial loot transfer leaves the corpse accessible", function()
    local corpse = skinFixture(1)
    suite:expect(corpse.enabled).toBe(true)
    suite:expect(corpse.deleted == true).toBe(false)
end)

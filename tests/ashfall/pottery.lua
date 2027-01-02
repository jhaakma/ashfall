local suite, fixture = ...
local function noop() end

-- Exercise the installed recipe registry, item data proxy and firing transition.
local function potteryFixture(simulate)
    local f = fixture()
    local function get(name) return f.require("mer.ashfall." .. name) end
    f.stub{
        "bushcrafting.featureFlags", "clay.Visuals.PotteryDecals", "clay.Visuals.GlowVisuals",
        "clay.Dampness.DampVisuals", "clay.Decoration.DecorationMenu", "clay.ShapingMenu",
        "clay.MortarAndPestle", "camping.campfire.Campfire", "heat.HeatUtil", "referenceController",
        "liquid.LiquidContainer", "clay.Kiln", "bushcrafting.config", "clay.Util.NormalsHack",
    }
    get("bushcrafting.config").customRequirements = {}
    get("bushcrafting.featureFlags").isEnabled = function() return false end
    get("clay.MortarAndPestle").playerHasMortarAndPestle = function() return true end
    if not simulate then
        f.stub{ "clay.Dampness.DampComponent" }
        get("clay.Dampness.DampComponent").new = noop
    end
    get("clay.Dampness.DampVisuals").update = noop
    get("clay.Visuals.GlowVisuals").update = noop
    get("clay.Visuals.PotteryDecals").get = function() return { applyDecal = noop } end
    get("clay.Visuals.PotteryDecals").getCrackDecal = function(variant)
        return get("clay.Visuals.PotteryDecals").get(variant or "cracks")
    end
    get("camping.campfire.Campfire").STAGES = {
        cooking = { minTemp = 1 }, firing = { name = "Firing", minTemp = 15 },
        glazing = { name = "Glazing", minTemp = 25 },
    }
    get("camping.campfire.Campfire").getCampfire = noop
    get("clay.Kiln").getPotteryChamber = noop
    get("clay.Kiln").findReference = function(matches)
        local kiln = f.testKiln
        return kiln and matches(kiln) and kiln or nil
    end
    get("referenceController").iterateReferences = function(kind, visit)
        for _, source in ipairs(f.nearbyFires or {}) do
            assert(kind == "fuelConsumer")
            visit(source)
        end
    end
    get("liquid.LiquidContainer").createFromReference = noop
    f.stub{ "activators.Activator" }
    get("activators.Activator").registeredActivators = { teaWarmer = { isActivator = noop } }
    f.curve = get("heat.HeatCurve")
    if simulate then
        f.math.random = function() return 1 end
    end
    f.modules["CraftingFramework.carryableContainers.components.ItemInstance"] = nil
    local logger = f.common.createLogger()
    logger.assert = function(_, ok, msg) assert(ok, msg) end
    f.common.createLogger = function() return logger end
    f.modules["logging.logger"] = { new = f.common.createLogger }
    f.table = setmetatable({
        copy = table.deepcopy,
        copymissing = function(t, defaults)
            for k, v in pairs(defaults) do if t[k] == nil then t[k] = v end end
        end,
    }, { __index = table })
    f.tes3.niType = { NiTriShape = "shape", NiGeomMorpherController = "morph" }
    local function isType(node, kind) return node.kind == kind end
    f.table.traverse = function(roots)
        local nodes = {}
        local function add(node)
            nodes[#nodes + 1] = node
            for _, child in ipairs(node.children or {}) do add(child) end
        end
        for _, root in ipairs(roots) do add(root) end
        local i = 0
        return function()
            i = i + 1
            return nodes[i]
        end
    end
    get("clay.Util.NormalsHack").prepare = function() return noop end
    function f.makeShapingScene()
        local source = { kind = "shape", appCulled = false, isInstanceOfType = isType }
        return {
            children = { source }, original = source, worldTransform = { scale = 1 },
            isInstanceOfType = isType, getObjectByName = function(_, name) if name == "Flour" then return source end end,
            attachChild = function(self, mesh)
                assert(not self.overlay)
                table.insert(self.children, mesh)
                self.overlay, mesh.parent = mesh, self
            end,
            detachChild = function(self, mesh)
                assert(self.overlay == mesh and self.children[#self.children] == mesh)
                table.remove(self.children)
                self.overlay, mesh.parent = nil, nil
            end,
            update = noop, updateEffects = noop,
        }
    end
    f.tes3.loadMesh = function(path, cached)
        assert(cached == false)
        f.shapingPlays = (f.shapingPlays or 0) + 1
        f.shapingPath = path
        local controller = { kind = "morph", active = true, isInstanceOfType = isType, lowKeyFrame = 0, highKeyFrame = 3 }
        local shape = { kind = "shape", appCulled = false, isInstanceOfType = isType,
            controller = controller, data = { markAsChanged = noop } }
        return {
            scale = 1, children = { shape }, isInstanceOfType = isType,
            update = function(_, args)
                assert(args.controllers and controller.active and controller.frequency == 0)
                f.shapingPhase = controller.phase
            end,
        }
    end
    function f.shapingFrame(delta) f.event.trigger("enterFrame", { delta = delta }) end
    local drain = f.timer.drain
    f.timer.drain = function()
        drain()
        if f.event.count("enterFrame") > 0 then
            f.shapingFrame(3)
            f.shapingFrame(0.01)
            drain()
        end
    end
    local player = f.tes3.mobilePlayer
    player.controlsDisabled, player.jumpingDisabled, player.attackDisabled, player.magicDisabled = false, false, false, false
    f.gameHour = { value = 10 }
    f.tes3.findGlobal = function() return f.gameHour end
    f.math.remap = function(x, a, b, c, d) return c + (x-a)*(d-c)/(b-a) end
    f.now = 1
    f.tes3.getSimulationTimestamp = function() return f.now end
    f.tes3.getCurrentWeather = noop
    f.common.helper.getHeatFromBelow = noop
    f.common.helper.checkRefSheltered = function() return false end
    f.tes3.getObject = function(id) return { id = id, supportsLuaData = true } end
    f.tes3.createReference = function(e)
        local item = type(e.object) == "string" and f.tes3.getObject(e.object) or e.object
        local vec = { x = 0, y = 0, z = 0, copy = table.deepcopy }
        f.last = {
            baseObject = item, object = item, data = {}, tempData = {}, position = vec, orientation = vec,
            supportsLuaData = true, delete = function(ref) ref.deleted = true end,
        }
        if item.id == "ashfall_raw_clay_01" or item.id == "ashfall_flour_01" then
            f.last.sceneNode = f.makeShapingScene()
        end
        return f.last
    end
    f.xp = {}
    f.skill = f.common.skills.pottery
    f.skill.current = 10
    f.skill.exercise = function(_, amount) table.insert(f.xp, amount) end
    f.common.skills.bushcrafting = { current = 90 }
    f.common.helper.fadeTimeOut = function(_, _, _, _, onDark)
        if onDark then f.timer.start{ type = f.timer.real, callback = onDark } end
    end
    f.common.helper.getStackCount = function(ref) return ref.count or 1 end
    f.common.helper.reduceReferenceStack = function(ref, count) ref.count = ref.count - count end
    f.temper = get("clay.Temper")
    f.recipes = get("clay.PotteryRecipe")
    f.modules["CraftingFramework.components.PositioningConfig"] = { register = function(placement)
        assert(placement.id and type(placement.maxSteepness) == "number")
    end }
    for _, recipe in ipairs(get("clay.config").potteryRecipes) do
        f.recipes.registerRecipe(recipe)
        if not recipe.isBasic then f.temper.registerTemperCompatibleItem(recipe.id) end
    end
    f.temper.registerTemperCompatibleItem("ashfall_raw_clay_01")
    f.raw, f.fired = get("clay.UnfiredPottery"), get("clay.FiredPottery")
    f.working, f.heated = get("clay.ClayWorking"), get("clay.HeatedItem")
    get("clay.ShapingMenu").new = function(_, args) f.menu = args return { show = noop } end
    f.decoration = get("clay.Decoration.Decoration")
    local slip = setmetatable({ id = "slip", name = "Slip", skillRequirement = 10,
        ingredients = { coal = 1 } }, { __index = f.decoration })
    f.decoration.registeredDecorations.slip = slip
    f.decoration.registeredDecorations.glaze = setmetatable({
        id = "glaze", name = "Glaze", firingStage = "glazing",
    }, { __index = f.decoration })
    return f
end

suite:test("Hand-shaped cups and bowls unlock at Pottery 10 and wheel variants at 25", function()
    local f = potteryFixture()
    local expected = {
        hand = { ashfall_raw_cup_hand = "Cup", ashfall_raw_bowl_01 = "Bowl" },
        wheel = { ashfall_raw_cup_01 = "Cup", ashfall_raw_bowl_wheel = "Bowl" },
    }
    for method, names in pairs(expected) do
        local found = {}
        for _, recipe in ipairs(f.recipes.getAllRecipesByMethod(method)) do
            if names[recipe.id] then
                assert(recipe.name == names[recipe.id] and recipe.clayAmount == 1)
                local requiredSkill = method == "wheel" and 25 or 10
                f.skill.current = requiredSkill - 1
                suite:expect(recipe:canCraft()).toBe(false)
                f.skill.current = requiredSkill
                suite:expect(recipe:canCraft()).toBe(true)
                assert(f.recipes.getRecipeByFiredItemId(recipe.firedItemId) == recipe)
                assert(f.recipes.registeredBrokenActivators[recipe.brokenId])
                assert(recipe.animationMesh)
                found[recipe.id] = true
            end
        end
        for id in pairs(names) do assert(found[id], id) end
    end
    local water = {}
    f.modules["mer.ashfall.interop"] = { registerWaterContainers = function(records)
        for id, data in pairs(records) do water[id] = data end
    end }
    f.require("mer.ashfall.integrations.waterContainers")
    assert(water.ashfall_clay_cup_hand.capacity == 25 and water.ashfall_clay_cup_hand.canReheat)
    assert(water.ashfall_clay_bowl_wheel.capacity == 60 and water.ashfall_clay_bowl_wheel.holdsStew)
    assert(not water.ashfall_raw_cup_hand and not water.ashfall_raw_bowl_wheel)
end)

local function bakery()
    local f = potteryFixture()
    local function get(name) return f.require("mer.ashfall." .. name) end
    local config = get("clay.config").baking
    f.cf.ReferenceManager.new = function(_, manager)
        f.manager = manager
        manager.references = {}
        function manager:addReference(ref) self.references[ref] = {} end
        function manager:iterateReferences(callback)
            if self:requirements(f.dough) then callback(f.dough, self.references[f.dough]) end
        end
        return manager
    end
    f.tes3.animationGroup, f.tes3.animationStartFlag = { idle2 = 1 }, { immediate = 1 }
    f.timer.delayOneFrame = function(callback, timerType)
        assert(timerType == nil or timerType == f.timer.simulate)
        f.timer.start{ callback = callback }
    end
    f.timer.frame = { delayOneFrame = f.timer.delayOneFrame }
    f.spins = 0
    f.tes3.playAnimation = function(e)
        assert(e.group == 1 and e.startFlag == 1 and e.loopCount == 0 and e.reference == f.quern)
        f.spins = f.spins + 1
    end
    -- Capture this module's frame callback in isolation from campfire listeners.
    local register = f.event.register
    f.event.register = function(name, callback)
        if name == "simulate" then f.simulate = callback end
        return register(name, callback)
    end
    f.config, f.baking = config, get("clay.Baking")
    f.event.register = register
    f.quern = f.tes3.createReference{ object = config.quern }
    f.tes3.objectType = { miscItem = 7, activator = 8 }
    f.cf.StaticActivator = { getLookingAt = noop }
    f.cf.Positioner = {}
    f.outputs = {}
    f.quern.scale = 1.25
    f.quern.cell = { iterateReferences = function(_, kind)
        local i = 0
        if kind == f.tes3.objectType.activator then
            return function() i = i + 1 if i == 1 then return f.quern end end
        end
        return function() i = i + 1 return f.outputs[i] end
    end }
    f.outlet = { x = 20, y = -15.9, z = 2.55, distance = function(a,b) return math.abs(a.x - b.x) end }
    f.outletScale = 0.54 * f.quern.scale
    local marker = {
        update = noop, updateEffects = noop,
        attachChild = function(self, child)
            assert(not f.preview and child.name == "Ashfall_FlourPreview")
            f.preview, child.parent = child, self
        end,
        detachChild = function(self, child)
            assert(child == f.preview and child.parent == self)
            f.preview, child.parent = nil, nil
        end,
    }
    f.quern.sceneNode = { getObjectByName = function(_, name)
        assert(name == "ASHFALL_FLOUR_OUTPUT")
        marker.worldTransform = { translation = f.outlet, scale = f.outletScale }
        if not f.noOutlet then return marker end
    end }
    f.oven = f.tes3.createReference{ object = config.oven.id }
    f.oven.data = { isLit = true, fuelLevel = 4, dynamicConfig = { campfire = "static" } }
    f.nearbyFires = { f.oven }
    f.dough = f.tes3.createReference{ object = config.dough }
    f.dough.object.name = "Bread Dough"
    -- MWSE attaches itemData even for a read of reference.data or tempData.
    f.dough.data, f.dough.tempData = nil, nil
    setmetatable(f.dough, {
        __index = function(ref, key)
            if key == "data" or key == "tempData" then
                ref.itemData = ref.itemData or { data = {}, tempData = {} }
                return ref.itemData[key]
            end
        end,
        __newindex = function(ref, key, value)
            if key == "data" or key == "tempData" then
                ref.itemData = ref.itemData or { data = {}, tempData = {} }
                ref.itemData[key] = value
            else
                rawset(ref, key, value)
            end
        end,
    })
    f.manager:addReference(f.dough)
    f.dough.scale, f.dough.cell = 2, {}
    f.dough.orientation = { x = 0.1, y = -0.2, z = 0.3, copy = table.deepcopy }
    f.tes3vector3 = { new = function(x, y, z) return { x = x, y = y, z = z } end }
    local bread = { id = config.bread, name = "Bread", mesh = "bread.nif", boundingBox = { min = { z = -3 } } }
    local getObject, create = f.tes3.getObject, f.tes3.createReference
    local flour = { id = config.flour, mesh = "flour.nif", boundingBox = { max = { z = 4 } } }
    f.tes3.getObject = function(id)
        if id == config.flour then return flour end
        return id == config.bread and bread or getObject(id)
    end
    f.tes3.getOwner = function() return f.owner, f.rank end
    f.tes3.setOwner = function(e) f.ownership = e end
    f.loaves = 0
    local doughManager = f.manager
    f.tes3.createReference = function(e)
        if f.failCreation then return end
        if e.object == config.flour then
            assert(e.cell == f.quern.cell and e.position == f.outlet)
            assert(e.orientation == f.quern.orientation and e.scale == 1)
            local pile = create(e)
            pile.cell, pile.scale, pile.position = e.cell, e.scale, table.deepcopy(e.position)
            pile.stackSize, pile.sourceFormId = 1, 0
            table.insert(f.outputs, pile)
            return pile
        end
        if e.object == config.dough then
            f.mixed = e
            local fresh = create(e)
            fresh.data, fresh.tempData, fresh.sceneNode = nil, nil, f.dough.sceneNode
            setmetatable(fresh, getmetatable(f.dough))
            doughManager:addReference(fresh)
            doughManager:onActivated(fresh)
            return fresh
        end
        assert(e.object == bread)
        f.loaves, f.placement = f.loaves + 1, e
        return create(e)
    end
    f.source = {
        vertexCount = 1, vertices = { { x = 9, y = 5, z = 2 } },
        normals = { { x = 0, y = 0, z = 1, normalize = noop } },
        copy = table.deepcopy, updateModelBound = noop, markAsChanged = noop,
    }
    local loadShapingMesh = f.tes3.loadMesh
    f.tes3.loadMesh = function(path, cached)
        if path == config.mixAnimationMesh then return loadShapingMesh(path, cached) end
        if path == flour.mesh then
            return { getObjectByName = function(_, name)
                assert(name == "Flour")
                return { clone = function() return { update = noop } end }
            end }
        end
        assert(path == bread.mesh)
        return { children = { { data = f.source, translation = { x = 1, y = -1, z = -3 } } } }
    end
    f.rise, f.crust = { highKeyFrame = 5 }, { highKeyFrame = 5 }
    f.growth = {
        controller = f.rise, data = { vertices = { { x = 0.5, y = 1, z = 0.5 } } },
        update = function(self, args)
            assert(args.controllers and args.time == f.rise.phase)
            self.queued = { x = 0.5 + args.time / 10, y = 1, z = 0.5 + args.time / 10 }
        end,
    }
    function f.draw()
        f.growth.data.vertices[1] = f.growth.queued
        f.simulate()
    end
    f.loaf = {
        materialProperty = { controller = f.crust },
        update = function(_, args)
            if not args then return end
            assert(args.controllers and args.time == f.rise.phase and args.time == f.crust.phase)
            f.pose = args.time
        end,
    }
    f.dough.sceneNode = { getObjectByName = function(_, name)
        if name == "Bread Growth" then return f.growth end
        assert(name == "Loaf Dough")
        return f.loaf
    end }
    f.dough.sceneNode.worldTransform = setmetatable({}, { __mul = function(_, pivot)
        assert(pivot.x == 0 and pivot.y == 0 and pivot.z == 3)
        return { x = 20, y = 30, z = 40 + pivot.z * f.dough.scale }
    end })
    f.tes3.getPlayerTarget = function() return f.dough end
    f.refreshes = 0
    local inverse = setmetatable({}, { __mul = function(_, hit)
        return { x = hit.x, y = hit.y, z = hit.z - f.oven.position.z }
    end })
    f.oven.sceneNode = { worldTransform = { invert = function() return inverse, true end } }
    f.common.helper.getGroundBelowRef = function(e)
        assert(e.ref == f.dough and e.accurateSkinned == false)
        if f.inside then
            return {
                reference = f.oven, object = { name = f.surface or "Hearth slab" },
                intersection = { x = e.ref.position.x, y = e.ref.position.y, z = f.oven.position.z + (f.hitZ or 40) },
            }
        end
    end
    get("camping.campfire.Campfire").getCampfire = function(id)
        if id == config.oven.id then return config.oven end
    end
    f.items = { [config.grain] = 5, [config.flour] = 0, [config.dough] = 0, [config.bread] = 0 }
    f.setMaterialSource(function() return f.items end, function(id, requested)
        local count = math.min(f.items[id], requested, f.maxRemoved or requested)
        f.items[id] = f.items[id] - count
        return count
    end)
    f.cf.CarryableContainer.refreshInventoryStats = noop
    f.tes3.addItem = function(e)
        local id = type(e.item) == "string" and e.item or e.item.id
        if id == f.refused then return 0 end
        f.items[id] = f.items[id] + e.count
        return e.count
    end
    f.waterSounds = 0
    f.water = { waterAmount = 50, kind = "clean", doPlaySound = true }
    function f.water:getLiquidType() return self.kind end
    function f.water:setPlaySound(enabled) self.doPlaySound = enabled end
    function f.water:playSound()
        if self.doPlaySound then f.waterSounds = f.waterSounds + 1 end
    end
    function f.water:reduce(amount)
        self.waterAmount = self.waterAmount - amount
        self:playSound()
        return amount
    end
    function f.water:increase(amount)
        self.waterAmount = self.waterAmount + amount
        self:playSound()
    end
    f.tes3.player.object = { inventory = { { object = { name = "Flask" }, variables = { f.water } } } }
    get("liquid.LiquidContainer").createFromInventory = function(_, data) return data end
    f.pile = create{ object = config.flour }
    f.pile.scale, f.pile.cell = 1.25, { iterateReferences = function() return noop end }
    f.pile.position.z, f.pile.orientation.y = 42, 0.3
    f.bottle = create{ object = "test_flask" }
    f.bottle.object.boundingBox = { min = { z = -2 } }
    f.bottle.sceneNode, f.bottle.scale = {}, 1
    f.common.staticConfigs = { bottleList = { test_flask = {} } }
    f.droppedWater = table.deepcopy(f.water)
    f.droppedWater.reference = f.bottle
    get("liquid.LiquidContainer").createFromReference = function(ref)
        if ref == f.bottle then return f.droppedWater end
    end
    local ground = f.common.helper.getGroundBelowRef
    f.common.helper.getGroundBelowRef = function(e)
        if e.ref ~= f.bottle then return ground(e) end
        assert(e.rootHeight == -1 and e.maxDistance == 2)
        return { reference = f.support }
    end
    f.common.helper.fadeTimeOut = function() error("Dough mixing must show its morph") end
    f.common.helper.isModifierKeyPressed = function() return false end
    f.common.helper.pickUp = function(ref) f.pickedUp = ref end
    f.common.helper.pickUpToInventory = f.common.helper.pickUp
    f.tes3ui = { menuMode = noop, getCursorTile = noop, showMessageMenu = function(e) f.menu = e end,
        refreshTooltip = function() f.refreshes = f.refreshes + 1 end }
    f.event.register("itemDropped", f.baking.onDropped)
    function f.button(ref, name)
        f.menu = nil
        assert(f.baking.onActivate{ target = ref, activator = f.tes3.player } == false)
        for _, button in ipairs(f.menu.buttons) do
            if button.text == name then return button end
        end
        error("Missing baking action: " .. name)
    end
    function f.start()
        f.inside = true
        f.baking.onDropped{ reference = f.dough }
    end
    return f, config
end

local function loadBushcraftingConfig(f)
    -- Load the real Bushcrafting recipe without unrelated station menus.
    for _, name in ipairs({ "bedroll", "waterFilter", "crabpot", "woodStack", "brickShed",
        "workbench", "planter.Planter", "tents.tentConfig" }) do
        f.modules["mer.ashfall.items." .. name] = { buttons = {}, coverToMeshMap = {} }
    end
    f.stub{ "config.itemDescriptions", "clay.PotteryWheel", "config" }
    f.require("mer.ashfall.bushcrafting.featureFlags").createRequirement = noop
    f.modules["mer.ashfall.bushcrafting.config"] = nil
    return f.require("mer.ashfall.bushcrafting.config")
end

suite:test("Equipping Raw Clay uses the shared Bushcrafting material action", function()
    local f = potteryFixture()
    local config = loadBushcraftingConfig(f)
    local rawClay = f.require("mer.ashfall.clay.RawClay")
    local registered
    for _, material in ipairs(config.materials) do
        if material.id == rawClay.rawClayId then registered = material end
    end
    assert(registered and registered.ids[1] == rawClay.rawClayId)
    f.modules["mer.ashfall.config"].config = { bushcraftingEnabled = true }
    f.cf.Tool = { getTool = noop }
    f.cf.Material = { getMaterial = function(id)
        if id == registered.id then
            return { itemIsMaterial = function(_, itemId) return itemId == registered.ids[1] end }
        end
    end }
    local menuOpen = false
    local opens = 0
    f.tes3.menuMode = function() return menuOpen end
    f.event.register(config.menuEvent, function() opens = opens + 1 end)
    f.require("mer.ashfall.bushcrafting.eventHandler")

    local item = { id = rawClay.rawClayId }
    f.event.trigger("equip", { reference = f.tes3.player, item = item })
    suite:expect(opens).toBe(0)
    menuOpen = true
    f.event.trigger("equip", { reference = f.tes3.player, item = { id = "unrelated" } })
    suite:expect(opens).toBe(0)
    f.event.trigger("equip", { reference = f.tes3.player, item = item })
    suite:expect(opens).toBe(1)
end)

suite:test("Activate reaches a crafted quern through the framework even when native activation is blocked", function()
    local f, c = bakery()
    local bushcrafting = loadBushcraftingConfig(f)
    local prefix = "CraftingFramework."
    for _, name in ipairs({ "util.PassTime", "components.Positioner", "components.SoundType",
        "components.PositioningConfig", "components.MaterialPlan", "components.MaterialStorage",
        "components.SkillRequirement", "components.CustomRequirement", "components.ToolRequirement",
        "carryableContainers.components.CarryableContainer" }) do
        f.modules[prefix .. name] = {}
    end
    f.modules[prefix .. "util.Util"] = {
        createLogger = f.common.createLogger, validate = noop, convertListTypes = noop, isQuickModifierDown = noop,
    }
    f.modules[prefix .. "config"] = { initialized = true }
    f.modules[prefix .. "components.RefDropper"] = { register = noop }
    f.modules[prefix .. "components.Indicator"] = { register = noop, new = noop, disable = noop }
    f.modules[prefix .. "components.Positioner.state"] = { blocksActivation = noop }
    f.tes3.objectType = { light = 1, container = 2, static = 3, door = 4, activator = 5, npc = 6, creature = 7 }
    local getObject = f.tes3.getObject
    f.tes3.getObject = function(id)
        if id == c.quern then return { objectType = 5, name = "Quern" } end
        return getObject(id)
    end
    f.tes3.keybind = { activate = 1 }
    local binding = { device = 0, code = 57 }
    f.tes3.getInputBinding = function() return binding end
    f.tes3.getPlayerEyePosition, f.tes3.getPlayerActivationDistance = noop, noop
    f.tes3.getPlayerEyeVector = function() return {} end
    local aim = { reference = f.quern, object = { name = "Runner", parent = { name = "Runner and handle" } } }
    f.tes3.rayTest = function() return aim end
    local recipe = f.require(prefix .. "components.Recipe")
    for _, list in ipairs(bushcrafting.menuActivators.bushcrafting.recipeLists) do
        for _, entry in ipairs(list.novice) do
            if entry.craftableId == c.quern then recipe:new(entry) end
        end
    end
    f.require(prefix .. "components.CraftingEvents")
    f.cf.StaticActivator = f.require(prefix .. "components.StaticActivator")
    f.quern.data.crafted = true
    suite:expect(f.event.trigger("activate", { activator = f.tes3.player, target = f.quern })).toBe(false)
    f.event.trigger("keyDown", { keyCode = 57 })
    suite:expect(f.menu and f.menu.buttons[1].text).toBe("Mill Flour (5/5 Wickwheat)")
    suite:expect(#f.menu.buttons).toBe(1)
    f.timer.drain()
    f.menu = nil
    binding.device, binding.code = 1, 2
    f.event.trigger("mouseButtonUp", { button = 2 })
    suite:expect(f.menu and f.menu.buttons[1].text).toBe("Mill Flour (5/5 Wickwheat)")
    f.timer.drain()
    f.menu = nil
    local messages, labels = {}, {}
    f.tes3.messageBox = function(message, ...) messages[#messages + 1] = message:format(...) end
    f.common.helper.addLabelToTooltip = function(_, label) labels[#labels + 1] = label end
    f.baking.onTooltip{ object = f.quern.object, reference = f.quern, tooltip = {} }
    suite:expect(#labels).toBe(0)
    aim.object = { name = "Peg surface", parent = { name = "Wooden peg" } }
    f.baking.onTooltip{ object = f.quern.object, reference = f.quern, tooltip = {} }
    suite:expect(labels[1]).toBe("Mill Flour (5/5 Wickwheat)")
    f.event.trigger("mouseButtonUp", { button = 2 })
    suite:expect(f.menu).toBe(nil)
    f.baking.onTooltip{ object = f.quern.object, reference = f.quern, tooltip = {} }
    suite:expect(labels[2]).toBe("Milling flour...")
    f.timer.drain()
    suite:expect(f.spins).toBe(1)
    suite:expect(#f.outputs).toBe(1)
    suite:expect(f.items[c.grain]).toBe(0)
    f.event.trigger("mouseButtonUp", { button = 2 })
    suite:expect(messages[1]).toBe("You need 5 Wickwheat to mill flour.")
    f.timer.drain()
    suite:expect(f.spins).toBe(1)
    f.baking.onTooltip{ object = f.quern.object, reference = f.quern, tooltip = {} }
    suite:expect(labels[3]).toBe("Mill Flour (5/0 Wickwheat)")
    local originalRayTest = f.tes3.rayTest
    f.tes3.rayTest = noop
    f.baking.onTooltip{ object = f.quern.object, reference = f.quern, tooltip = {} }
    suite:expect(#labels).toBe(3)
    f.tes3.rayTest = function() return { reference = {}, object = aim.object } end
    f.baking.onTooltip{ object = f.quern.object, reference = f.quern, tooltip = {} }
    suite:expect(#labels).toBe(3)
    f.tes3.rayTest = originalRayTest
    f.baking.onQuernIndicator{ reference = f.quern, rayResult = aim }
    aim.object = { name = "Runner", parent = { name = "Runner and handle" } }
    f.baking.onQuernIndicator{ reference = f.quern, rayResult = aim }
    suite:expect(f.refreshes).toBe(1)
    f.baking.onQuernIndicator{ reference = { baseObject = { id = "another_activator" } } }
    f.baking.onLoaded()
    f.event.trigger("mouseButtonUp", { button = 2 })
    suite:expect(f.menu.buttons[1].text).toBe("Mill Flour (5/0 Wickwheat)")
    f.timer.drain()

    local storage = f.cf.MaterialStorage
    local stock, chest, grain = 5, {}, { id = c.grain }
    storage.getNearbyMaterials = function()
        return { { storedIn = chest, item = grain, count = stock, storageInstance = storage } }
    end
    aim.object = { name = "Wooden peg" }
    f.menu = nil
    f.event.trigger("mouseButtonUp", { button = 2 })
    f.timer.tick()
    f.timer.tick()
    stock = 0
    f.timer.drain()
    suite:expect(f.menu).toBe(nil)
    suite:expect(f.spins).toBe(2)
    suite:expect(#f.outputs).toBe(1)
    suite:expect(messages[#messages]).toBe("You need 5 available Wickwheat to finish milling.")
end)

suite:test("The quern shows the current wickwheat count and disables milling below five", function()
    local f, c = bakery()
    for _, count in ipairs{ 0, 4, 5, 9 } do
        f.items[c.grain] = count
        local mill = f.button(f.quern, ("Mill Flour (5/%d Wickwheat)"):format(count))
        suite:expect(f.menu.header).toBe("Quern")
        suite:expect(f.menu.message).toBe(nil)
        suite:expect(mill.enableRequirements()).toBe(count >= 5)
    end
end)

suite:test("Quern needs five wickwheat per flour and refunds failed or partial transactions", function()
    local f, c = bakery()
    local mill = f.button(f.quern, "Mill Flour (5/5 Wickwheat)")
    suite:expect(mill.enableRequirements()).toBe(true)
    f.items[c.grain] = 4
    suite:expect(mill.enableRequirements()).toBe(false)
    mill.callback()
    suite:expect(f.items[c.grain]).toBe(4)
    f.items[c.grain], f.maxRemoved = 5, 3
    mill.callback()
    f.timer.drain()
    suite:expect(f.items[c.grain]).toBe(5)
    f.maxRemoved, f.failCreation = nil, true
    mill.callback()
    f.timer.drain()
    suite:expect(f.items[c.grain]).toBe(5)
    suite:expect(f.items[c.flour]).toBe(0)
    suite:expect(f.spins).toBe(2)
    f.failCreation = nil
    mill.callback()
    f.timer.drain()
    suite:expect(f.spins).toBe(3)
    suite:expect(f.items[c.grain]).toBe(0)
    suite:expect(f.items[c.flour]).toBe(0)
    suite:expect(#f.outputs).toBe(1)
end)

suite:test("A quern adds to its own reservoir stack across reload, pickup and displacement", function()
    local f, c = bakery()
    local first = f.quern
    local function mill()
        f.items[c.grain] = 5
        f.button(f.quern, "Mill Flour (5/5 Wickwheat)").callback()
        f.timer.drain()
    end
    f.noOutlet = true
    mill()
    suite:expect(f.items[c.grain]).toBe(5)
    suite:expect(f.spins).toBe(0)
    f.noOutlet = false
    mill()
    mill()
    local pile = f.outputs[1]
    suite:expect(pile.stackSize).toBe(2)
    suite:expect(next(pile.data) == nil).toBe(true)
    pile.scale = f.outletScale
    first.data.flourOutput.scale = pile.scale
    first.data, first.tempData = table.deepcopy(first.data), {}
    mill()
    suite:expect(pile.stackSize).toBe(3)
    suite:expect(pile.scale).toBe(1)
    f.quern = { object = first.object, baseObject = first.baseObject, data = {}, tempData = {},
        orientation = first.orientation, scale = first.scale, cell = first.cell, sceneNode = first.sceneNode }
    mill()
    suite:expect(#f.outputs).toBe(1)
    suite:expect(f.items[c.grain]).toBe(5)
    f.quern = first
    pile:delete()
    mill()
    suite:expect(#f.outputs).toBe(2)
    suite:expect(f.outputs[2].stackSize).toBe(1)
    f.outputs[2].position.x = 50
    mill()
    suite:expect(#f.outputs).toBe(3)
    suite:expect(f.outputs[2].stackSize).toBe(1)
    f.outletScale = 0.6
    mill()
    suite:expect(#f.outputs).toBe(3)
    suite:expect(f.outputs[3].scale).toBe(1)
    suite:expect(f.outputs[3].stackSize).toBe(2)
    first.tempData = {}
    local duplicate = table.deepcopy(f.outputs[3])
    table.insert(f.outputs, duplicate)
    mill()
    suite:expect(#f.outputs).toBe(4)
    suite:expect(f.items[c.grain]).toBe(5)
    duplicate:delete()
    f.outlet.x = 25
    mill()
    suite:expect(#f.outputs).toBe(5)
    suite:expect(f.outputs[3].position.x).toBe(20)
    f.outputs[5].stackSize = 2147483647
    mill()
    suite:expect(f.items[c.grain]).toBe(5)
    suite:expect(f.items[c.flour]).toBe(0)
end)

suite:test("A quern outlet pile schedules only one native pickup, even while the handle stays valid", function()
    local f, c = bakery()
    f.button(f.quern, "Mill Flour (5/5 Wickwheat)").callback()
    f.timer.drain()
    local pile = f.outputs[1]
    f.stub{ "config", "config.staticConfigs", "items.tents.tentConfig", "common.tooltip" }
    f.tes3matrix33 = { new = noop }
    f.tes3ui.registerID = noop
    f.common.helper.pickUpToInventory = f.require("mer.ashfall.common.helperFunctions").pickUpToInventory
    function f.tes3.player:activate(target)
        assert(target == pile)
        f.event.trigger("activate", { target = target, activator = f.tes3.player })
        -- Native removal can mark a reference disabled before it becomes invalid.
        target.disabled = true
        f.items[c.flour] = f.items[c.flour] + target.stackSize
    end
    local pickup = f.button(pile, "Pick Up").callback
    pickup()
    pickup()
    f.timer.drain()
    suite:expect(f.items[c.flour]).toBe(1)
    suite:expect(pile.disabled).toBe(true)
    f.items[c.grain] = 5
    f.button(f.quern, "Mill Flour (5/5 Wickwheat)").callback()
    f.timer.drain()
    suite:expect(#f.outputs).toBe(2)
    suite:expect(f.outputs[2].stackSize).toBe(1)
end)

suite:test("Flour Pick Up waits for simulation after the message menu has closed", function()
    local f, c = bakery()
    f.stub{ "config", "config.staticConfigs", "items.tents.tentConfig", "common.tooltip" }
    f.tes3matrix33 = { new = noop }
    f.tes3ui.registerID = noop
    f.common.helper.pickUpToInventory = f.require("mer.ashfall.common.helperFunctions").pickUpToInventory
    local realFrames, simulationFrames = {}, {}
    f.timer.frame.delayOneFrame = function(callback) realFrames[#realFrames + 1] = callback end
    f.timer.delayOneFrame = function(callback, clock)
        assert(clock == nil or clock == f.timer.simulate)
        simulationFrames[#simulationFrames + 1] = callback
    end
    local function realFrame()
        local callbacks = realFrames
        realFrames = {}
        for _, callback in ipairs(callbacks) do callback() end
    end
    local menuMode = false
    f.tes3ui.menuMode = function() return menuMode end
    function f.tes3.player:activate(target)
        assert(not menuMode and target == f.pile)
        local e = { activator = self, target = target }
        f.event.trigger("activate", e)
        suite:expect(e.claim).toBe(true)
        target:delete()
        f.items[c.flour] = f.items[c.flour] + 1
    end

    local pickup = f.button(f.pile, "Pick Up").callback
    -- MWSE destroys the message menu and requests menu mode off before the
    -- button callback. The engine's menu flag can stay set for a real frame.
    menuMode = true
    pickup()
    realFrame()
    suite:expect(f.items[c.flour]).toBe(0)
    menuMode = false
    for _, callback in ipairs(simulationFrames) do callback() end
    realFrame()
    realFrame()
    suite:expect(f.items[c.flour]).toBe(1)
    suite:expect(f.pile.deleted).toBe(true)
end)

suite:test("Ordinary flour and clay pickup uses the world, never the cursor or a grabbed reference", function()
    local f, c = bakery()
    f.stub{ "config", "config.staticConfigs", "items.tents.tentConfig", "common.tooltip" }
    f.tes3matrix33 = { new = noop }
    f.tes3ui.registerID = noop
    f.common.helper.pickUpToInventory = f.require("mer.ashfall.common.helperFunctions").pickUpToInventory
    local inMenu, cursor, target, picked = false, nil, nil, 0
    f.tes3ui.menuMode = function() return inMenu end
    f.tes3ui.getCursorTile = function() return cursor end
    f.tes3.getPlayerTarget = function() return target end
    local binding = { keyCode = 46 }
    f.modules["CraftingFramework.config"] = { mcm = { placementHotkeyEnabled = true, placementHotkey = binding } }
    f.modules["CraftingFramework.util.Util"] = { createLogger = function() return { info = noop } end,
        isKeyPressed = function(e, key) return e.keyCode == key.keyCode end }
    for key, kind in ipairs({ "alchemy", "ammunition", "apparatus", "armor", "book", "clothing", "ingredient",
        "lockpick", "miscItem", "probe", "repairItem", "weapon", "light", "static" }) do
        f.tes3.objectType[kind] = key
    end
    f.cf.Positioner.startPositioning = function(e) f.cf.Positioner.active = e.target end
    f.cf.Positioner.endPlacement = function() f.cf.Positioner.active = nil end
    f.require("CraftingFramework.components.Positioner.keyPressEventHandler")
    function f.tes3.player:activate(ref)
        assert(ref == target and not inMenu and not cursor and not f.cf.Positioner.active)
        f.event.trigger("activate", { target = ref, activator = f.tes3.player })
        f.event.trigger("addSound", {})
        picked = picked + 1
        ref.disabled = true
    end
    target = f.pile
    target.object.objectType = f.tes3.objectType.miscItem
    f.button(target, "Pick Up").callback()
    f.event.trigger("keyDown", binding)
    suite:expect(f.cf.Positioner.active == target).toBe(true)
    f.timer.drain()
    suite:expect(target.disabled).toBe(nil)
    suite:expect(picked).toBe(0)
    f.event.trigger("keyDown", binding)
    f.button(target, "Pick Up").callback()
    inMenu = true
    f.timer.drain()
    inMenu = false
    f.timer.drain()
    suite:expect(picked).toBe(0)
    f.button(target, "Pick Up").callback()
    cursor = { item = f.tes3.getObject(c.flour) }
    f.timer.drain()
    cursor = nil
    suite:expect(picked).toBe(0)
    f.button(target, "Pick Up").callback()
    f.timer.drain()
    suite:expect(picked).toBe(1)

    local clay = f.tes3.getObject(f.require("mer.ashfall.clay.RawClay").rawClayId)
    clay.objectType = f.tes3.objectType.miscItem
    target = { object = clay, baseObject = clay, supportsLuaData = true }
    suite:expect(f.working.onActivate{ target = target }).toBe(false)
    f.menu.buttons[2].callback()
    f.event.trigger("keyDown", binding)
    f.timer.drain()
    suite:expect(picked).toBe(1)
    suite:expect(target.disabled).toBe(nil)
    f.event.trigger("keyDown", binding)
    f.menu.buttons[2].callback()
    f.timer.drain()
    suite:expect(picked).toBe(2)
end)

suite:test("The quern takes nearby wickwheat once at completion and rolls back failed output", function()
    local f, c = bakery()
    local storage = f.cf.MaterialStorage
    local chest, grain, stock = {}, { id = c.grain }, 5
    storage.getNearbyMaterials = function()
        return { { storedIn = chest, item = grain, count = stock, storageInstance = storage } }
    end
    storage.removeItem = function(_, e)
        assert(e.reference == chest and e.item == grain and e.count == 5)
        stock = stock - e.count
        return e.count
    end
    f.tes3.addItem = function(e)
        assert(e.reference == chest and e.item == grain)
        stock = stock + e.count
        return e.count
    end
    f.items[c.grain] = 0
    local function start()
        f.button(f.quern, "Mill Flour (5/5 Wickwheat)").callback()
        f.timer.tick()
        suite:expect(stock).toBe(5)
    end
    f.failCreation = true
    start()
    f.timer.drain()
    suite:expect(stock).toBe(5)
    suite:expect(#f.outputs).toBe(0)
    f.failCreation = false
    start()
    f.timer.drain()
    suite:expect(stock).toBe(0)
    suite:expect(#f.outputs).toBe(1)
    suite:expect(f.items[c.grain]).toBe(0)
end)

suite:test("The quern awards flour at the end of a spin only if the station still exists", function()
    for _, removed in ipairs({ false, true }) do
        local f, c = bakery()
        local mill = f.button(f.quern, "Mill Flour (5/5 Wickwheat)")
        f.tes3ui.menuMode = function() return true end
        mill.callback()
        suite:expect(f.items[c.grain]).toBe(5)
        suite:expect(f.items[c.flour]).toBe(0)
        suite:expect(f.spins).toBe(0)
        if removed then f.quern:delete() end
        f.tes3ui.menuMode = function() return false end
        f.timer.tick()
        suite:expect(f.items[c.grain]).toBe(5)
        suite:expect(f.items[c.flour]).toBe(0)
        f.timer.drain()
        suite:expect(f.spins).toBe(removed and 0 or 1)
        suite:expect(f.items[c.grain]).toBe(removed and 5 or 0)
        suite:expect(f.items[c.flour]).toBe(0)
        suite:expect(#f.outputs).toBe(removed and 0 or 1)
    end
end)

suite:test("The quern previews growth without creating or incrementing flour until completion", function()
    local f, c = bakery()
    local register, grow = f.event.register
    f.event.register = function(name, callback)
        if name == "simulate" then grow = callback end
        return register(name, callback)
    end
    local start, spin = f.timer.start
    f.timer.start = function(spec)
        if spec.duration then spin = spec end
        return start(spec)
    end
    local listeners = f.event.count("simulate")
    for i = 1, 2 do
        f.items[c.grain] = 5
        f.button(f.quern, "Mill Flour (5/5 Wickwheat)").callback()
        f.timer.tick()
        suite:expect(f.preview.scale * f.outletScale).toBe(0.01)
        spin.timeLeft = c.quernSpinDuration / 2
        grow()
        local worldScale = f.preview.scale * f.outletScale
        suite:expect(worldScale > 0.45 and worldScale <= 0.5).toBe(true)
        suite:expect(#f.outputs).toBe(i - 1)
        suite:expect(f.items[c.grain]).toBe(5)
        spin.timeLeft = 0
        grow()
        if i == 1 then
            suite:expect(f.preview.scale * f.outletScale).toBe(1)
        else
            suite:expect(f.preview.translation.z > 0 and f.preview.scale < 0.02).toBe(true)
            suite:expect(f.outputs[1].stackSize).toBe(1)
            suite:expect(f.outputs[1].scale).toBe(1)
        end
        f.timer.drain()
        suite:expect(f.preview == nil).toBe(true)
        suite:expect(f.event.count("simulate")).toBe(listeners)
        suite:expect(#f.outputs).toBe(1)
        suite:expect(f.outputs[1].stackSize).toBe(i)
        suite:expect(f.items[c.grain]).toBe(0)
    end
end)

suite:test("Milling plays the stone sound and owns the wheel-style control lock only during the spin", function()
    for _, outcome in ipairs{ "finished", "invalidated", "load", "animation error" } do
        local f, c = bakery()
        local player = f.tes3.mobilePlayer
        local listeners = f.event.count("simulate")
        player.controlsDisabled, player.mouseLookDisabled = false, false
        player.jumpingDisabled, player.attackDisabled, player.magicDisabled = false, true, false
        f.timer.simulate = "simulate"
        f.common.helper.disableControls = function()
            player.controlsDisabled, player.mouseLookDisabled = true, true
            player.jumpingDisabled, player.attackDisabled, player.magicDisabled = true, true, true
        end
        local start = f.timer.start
        f.timer.start = function(spec)
            if spec.duration then
                suite:expect(spec.type).toBe("simulate")
                suite:expect(spec.duration).toBe(c.quernSpinDuration)
            end
            return start(spec)
        end
        local soundCount = 0
        f.tes3.playSound = function(e)
            soundCount = soundCount + 1
            suite:expect(e.sound).toBe("Stone Door Open 1")
            suite:expect(e.reference).toBe(f.quern)
        end
        if outcome == "animation error" then
            f.tes3.playAnimation = function() error("Unloaded animation") end
        end

        f.items[c.grain] = 10
        local mill = f.button(f.quern, "Mill Flour (5/10 Wickwheat)")
        mill.callback()
        mill.callback()
        suite:expect(f.items[c.grain]).toBe(10)
        suite:expect(f.items[c.flour]).toBe(0)
        suite:expect(soundCount).toBe(0)
        suite:expect(player.controlsDisabled).toBe(false)
        f.timer.tick()
        if outcome ~= "animation error" then
            suite:expect(f.spins).toBe(1)
            suite:expect(soundCount).toBe(1)
            suite:expect(player.controlsDisabled and player.jumpingDisabled and player.magicDisabled).toBe(true)
            suite:expect(player.mouseLookDisabled).toBe(false)
            suite:expect(f.event.trigger("save", {})).toBe(false)
            f.menu = nil
            f.baking.openQuern(f.quern)
            suite:expect(f.menu).toBe(nil)
            mill.callback()
            suite:expect(f.items[c.flour]).toBe(0)
        end
        if outcome == "invalidated" then
            f.event.trigger("objectInvalidated", { object = f.quern })
        elseif outcome == "load" then
            f.event.trigger("load", {})
        end
        f.timer.drain()
        suite:expect(f.preview == nil).toBe(true)
        suite:expect(f.event.count("simulate")).toBe(listeners)
        suite:expect(player.controlsDisabled).toBe(false)
        suite:expect(player.jumpingDisabled).toBe(false)
        suite:expect(player.attackDisabled).toBe(true)
        suite:expect(player.magicDisabled).toBe(false)
        suite:expect(player.mouseLookDisabled).toBe(false)
        suite:expect(f.event.trigger("save", {})).toBe(true)
        suite:expect(soundCount).toBe(outcome == "animation error" and 0 or 1)
        suite:expect(f.items[c.grain]).toBe(outcome == "finished" and 5 or 10)
        suite:expect(f.items[c.flour]).toBe(0)
        suite:expect(#f.outputs).toBe(outcome == "finished" and 1 or 0)
    end
end)

suite:test("Placed flour offers pickup or one world dough from the named carried vessel", function()
    local f, c = bakery()
    local messages = {}
    f.tes3.messageBox = function(message) messages[#messages + 1] = message end
    f.owner = {}
    local action = f.button(f.pile, "Make Dough")
    suite:expect(f.menu.cancels and f.menu.message:find("Flask") ~= nil).toBe(true)
    suite:expect(action.enableRequirements()).toBe(true)
    suite:expect(f.water.waterAmount).toBe(50)
    suite:expect(f.shapingPlays == nil).toBe(true)
    f.button(f.pile, "Pick Up").callback()
    f.timer.drain()
    suite:expect(f.pickedUp == f.pile).toBe(true)
    action = f.button(f.pile, "Make Dough")
    action.callback()
    action.callback()
    suite:expect(f.waterSounds).toBe(0)
    f.timer.tick()
    suite:expect(f.shapingPlays).toBe(1)
    suite:expect(f.waterSounds).toBe(1)
    suite:expect(f.pile.sceneNode.original.appCulled).toBe(true)
    suite:expect(f.shapingPath).toBe(c.mixAnimationMesh)
    suite:expect(f.mixed == nil).toBe(true)
    f.shapingFrame(c.mixSeconds / 2)
    suite:expect(f.shapingPhase).toBe(1.5)
    suite:expect(f.water.waterAmount).toBe(50)
    f.shapingFrame(c.mixSeconds / 2)
    suite:expect(f.shapingPhase).toBe(3)
    suite:expect(f.mixed).toBe(nil)
    f.timer.drain()
    suite:expect(f.pile.deleted).toBe(true)
    suite:expect(f.mixed.cell == f.pile.cell and f.ownership.owner == f.owner).toBe(true)
    suite:expect(f.mixed.position.z == 42 and f.mixed.orientation.y == 0.3 and f.mixed.scale == 1).toBe(true)
    suite:expect(f.water.waterAmount).toBe(25)
    suite:expect(f.waterSounds).toBe(1)
    suite:expect(f.items[c.dough]).toBe(0)
    suite:expect(#messages).toBe(1)
    suite:expect(messages[1]).toBe("You successfully create Bread Dough")
end)

suite:test("Fresh flour at the outlet and redropped flour both make one standard dough portion", function()
    local f, c = bakery()
    local function mill()
        f.items[c.grain] = 5
        f.button(f.quern, "Mill Flour (5/5 Wickwheat)").callback()
        f.timer.drain()
        local pile = f.outputs[#f.outputs]
        pile.position.copy = table.deepcopy
        return pile
    end
    local pile = mill()
    suite:expect(pile.scale).toBe(1)
    -- Simulate loading an unchanged outlet pile without a live handle.
    f.quern.tempData = {}
    f.button(pile, "Make Dough").callback()
    f.timer.drain()
    suite:expect(f.mixed.scale).toBe(1)
    suite:expect(f.mixed.position.x).toBe(f.outlet.x)
    pile = mill()
    suite:expect(pile.scale).toBe(1)
    f.common.helper.pickUpToInventory = function(target)
        -- The engine adds the item to an inventory stack and removes its world reference.
        f.items[c.flour] = f.items[c.flour] + target.stackSize
        target:delete()
    end
    f.button(pile, "Pick Up").callback()
    f.timer.drain()
    suite:expect(f.items[c.flour]).toBe(1)
    local dropped = f.pile
    dropped.scale = 1
    f.modules["mer.justDropIt.config"] = { mcmConfig = { noOrientNonStatic = true } }
    f.tes3matrix33 = { new = noop }
    f.tes3.objectType.static = 9
    dropped.object.boundingBox = { min = { z = -0.4 } }
    local orient = f.require("mer.justDropIt.orient")
    orient.applyGroundResult(dropped, { intersection = { z = 40 }, reference = { object = { objectType = 9 } } })
    dropped.position = { x = dropped.position[1], y = dropped.position[2], z = dropped.position[3], copy = table.deepcopy }
    suite:expect(dropped.position.z).toBe(40.4)
    suite:expect(dropped.scale).toBe(1)
    f.button(dropped, "Make Dough").callback()
    f.timer.drain()
    suite:expect(f.mixed.scale).toBe(1)
end)

suite:test("Make Dough uses one exact clean vessel in nearby storage and rechecks it at the swap", function()
    local f = bakery()
    local chest, flask = {}, { name = "Chest Flask" }
    local other, chosen = table.deepcopy(f.water), f.water
    local stock = { chosen, other }
    f.tes3.player.object.inventory = {}
    f.cf.MaterialStorage.getNearbyMaterials = function()
        return { { storedIn = chest, item = flask, count = #stock, itemDatas = stock,
            storageInstance = f.cf.MaterialStorage } }
    end
    local first = f.button(f.pile, "Make Dough")
    suite:expect(f.menu.message:find("Chest Flask") ~= nil).toBe(true)
    suite:expect(first.enableRequirements()).toBe(true)
    first.callback()
    f.timer.tick()
    table.remove(stock, 1)
    f.timer.drain()
    suite:expect(chosen.waterAmount).toBe(50)
    suite:expect(other.waterAmount).toBe(50)
    suite:expect(f.mixed).toBe(nil)
    suite:expect(f.pile.deleted).toBe(nil)
    local second = f.button(f.pile, "Make Dough")
    second.callback()
    f.timer.drain()
    suite:expect(chosen.waterAmount).toBe(50)
    suite:expect(other.waterAmount).toBe(25)
    suite:expect(f.pile.deleted).toBe(true)
end)

local function flourDropFixture()
    local f, c = bakery()
    f.stub{ "config", "activators.config.activatorConfig", "activators.config.ActivatorMenuConfig", "ui.uiCommon" }
    f.require("mer.ashfall.ui.uiCommon").disableTooltipMenu = noop
    f.require("mer.ashfall.activators.Activator").getCurrent = noop
    f.tes3ui.findHelpLayerMenu, f.tes3ui.registerID = noop, noop
    f.tes3.player.mobile = f.tes3.mobilePlayer
    f.tes3.getPlayerEyePosition, f.tes3.getPlayerEyeVector, f.tes3.getPlayerActivationDistance = noop, noop, noop
    f.bottle.itemData = f.droppedWater
    f.require("mer.ashfall.activators.DropController")
    local receiver = { name = "ASHFALL_FLOUR_PILE", parent = { name = "Wickwheat Flour" } }
    local function aim(node)
        f.event.trigger("CraftingFramework:StaticActivatorIndicator", {
            rayResult = { reference = f.pile, object = { name = "Flour", parent = node } },
        })
    end
    local function drop()
        f.event.trigger("itemDropped", { reference = f.bottle })
    end
    return f, c, receiver, aim, drop
end

local function cursorFlourFixture()
    local f, _, receiver, aim, drop = flourDropFixture()
    f.stub{ "config.staticConfigs", "items.tents.tentConfig", "common.tooltip" }
    f.tes3matrix33 = { new = noop }
    f.timer.frame = { delayOneFrame = function(callback)
        f.timer.start{ type = f.timer.real, callback = callback }
    end }
    f.common.helper.pickUp = f.require("mer.ashfall.common.helperFunctions").pickUp
    f.require("mer.ashfall.liquid.LiquidContainer").isPickupBlockedByWater = function() return false end
    f.tes3ui.getCursorTile = function() return f.cursor end
    f.jugs = { object = f.bottle.object, variables = {}, count = 0 }
    table.insert(f.tes3.player.object.inventory, f.jugs)
    f.tes3.player.activate = function(_, ref)
        assert(ref == f.bottle and not f.cursor)
        f.event.trigger("activate", { target = ref, activator = f.tes3.player })
        f.event.trigger("addSound", {})
        table.insert(f.jugs.variables, ref.itemData)
        f.jugs.count = f.jugs.count + 1
        f.cursor = { item = ref.object, itemData = ref.itemData }
        ref:delete()
    end
    f.bottle.object.id = "ashfall_clay_jug_01"
    f.droppedWater.waterAmount = 120
    f.tes3ui.menuMode = function() return true end
    f.tes3ui.findMenu = function(id)
        assert(id == "MenuInventory")
        return { visible = not f.closed }
    end
    f.tes3.getCursorPosition = function() return { x = 123, y = 456 } end
    f.tes3.worldController = { worldCamera = { camera = {
        windowPointToRay = function(_, point)
            assert(point[1] == 123 and point[2] == 456)
            return "origin", "direction"
        end,
    } } }
    f.tes3.rayTest = function(args)
        assert(args.position == "origin" and args.direction == "direction")
        assert(args.ignore[1] == f.tes3.player and args.ignore[2] == f.bottle)
        return f.cursorHit
    end
    f.timer.delayOneFrame = function(callback, timerType)
        assert(timerType == f.timer.real)
        f.timer.start{ callback = callback, type = timerType }
    end
    return f, receiver, aim, drop
end

suite:test("Inventory release mixes while paused and returns the exact partly filled jug to the cursor", function()
    local f, receiver, aim, drop = cursorFlourFixture()
    -- The old indicator still points to flour, but the player released beside it.
    aim(receiver)
    f.support = f.pile
    f.cursorHit = { reference = f.oven, object = { parent = { name = "Mat" } } }
    drop()
    f.timer.drain()
    suite:expect(f.shapingPlays == nil).toBe(true)
    suite:expect(f.waterSounds).toBe(0)
    -- The cursor moved onto flour between indicator ticks. The jug lands off it.
    aim(receiver.parent)
    f.support = nil
    f.cursorHit = { reference = f.pile, object = { parent = receiver } }
    drop()
    suite:expect(f.waterSounds).toBe(1)
    f.cursorHit = nil
    f.timer.tick()
    suite:expect(f.cursor.itemData == f.droppedWater and f.bottle.deleted).toBe(true)
    suite:expect(f.droppedWater.waterAmount).toBe(120)
    suite:expect(not f.pile.deleted and not f.mixed).toBe(true)
    f.timer.drain()
    suite:expect(f.shapingPlays).toBe(1)
    suite:expect(f.pile.deleted and f.bottle.deleted).toBe(true)
    suite:expect(f.cursor.item == f.bottle.object and f.cursor.itemData == f.droppedWater).toBe(true)
    suite:expect(f.droppedWater.waterAmount).toBe(95)
    suite:expect(f.water.waterAmount).toBe(50)
    suite:expect(f.waterSounds).toBe(1)
end)

suite:test("A reserved jug redropped during the morph stays with the first dough batch", function()
    for _, outcome in ipairs({ "ground", "secondFlour", "cursorOccupied", "inputRemoved" }) do
        local f, receiver, _, drop = cursorFlourFixture()
        local now, timers = 0, {}
        f.timer.start = function(spec)
            assert(spec.type == f.timer.real)
            table.insert(timers, { at = now + (spec.duration or 0.01), callback = spec.callback })
        end
        local function advance(untilTime)
            while #timers > 0 do
                table.sort(timers, function(a, b) return a.at < b.at end)
                if timers[1].at > untilTime then break end
                local nextTimer = table.remove(timers, 1)
                now = nextTimer.at
                nextTimer.callback()
            end
            f.shapingFrame(untilTime - now)
            now = untilTime
        end
        local first, originalBottle = f.pile, f.bottle
        local second = table.deepcopy(first)
        f.cursorHit = { reference = first, object = { parent = receiver } }
        drop()
        advance(0.1)
        suite:expect(f.cursor.itemData == f.droppedWater).toBe(true)
        suite:expect(originalBottle.deleted).toBe(true)
        local unrelated = { baseObject = originalBottle.baseObject, itemData = f.water }
        local unrelatedDrop = { reference = unrelated, handled = false }
        f.event.trigger("Ashfall:BeforeDropDispatch", unrelatedDrop)
        suite:expect(unrelatedDrop.handled).toBe(false)

        -- Preserve the same native itemData, as a second physical release does.
        local carried = table.remove(f.jugs.variables)
        f.jugs.count = f.jugs.count - 1
        f.cursor = nil
        local redropped = setmetatable({ itemData = carried, deleted = false }, { __index = originalBottle })
        f.bottle = redropped
        f.cursorHit = outcome == "secondFlour" and { reference = second, object = { parent = receiver } } or nil
        drop()
        if outcome == "cursorOccupied" then f.cursor = { itemData = f.water } end
        if outcome == "inputRemoved" then first:delete() end
        advance(0.8)
        f.shapingFrame(0.01)
        suite:expect(second.deleted).toBe(nil)
        suite:expect(f.shapingPlays).toBe(1)
        if outcome == "inputRemoved" then
            suite:expect(f.mixed).toBe(nil)
            suite:expect(carried.waterAmount).toBe(120)
        else
            suite:expect(first.deleted).toBe(true)
            suite:expect(carried.waterAmount).toBe(95)
        end
        if outcome == "cursorOccupied" then
            suite:expect(redropped.deleted).toBe(false)
            suite:expect(f.cursor.itemData == f.water).toBe(true)
            suite:expect(f.jugs.count).toBe(0)
        else
            suite:expect(redropped.deleted).toBe(true)
            suite:expect(f.cursor.itemData == carried).toBe(true)
            suite:expect(f.jugs.count).toBe(1)
        end
        local lateDrop = { reference = redropped, handled = false }
        f.event.trigger("Ashfall:BeforeDropDispatch", lateDrop)
        suite:expect(lateDrop.handled).toBe(false)
    end
end)

suite:test("Two flour drops keep the inventory open and reuse one jug without changing its neighbour", function()
    local f, receiver, _, drop = cursorFlourFixture()
    f.tes3.player.data = { Ashfall = {} }
    f.tes3.mobilePlayer.mouseLookDisabled = true
    f.tes3.fadeOut, f.tes3.fadeIn = noop, noop
    f.tes3.findGlobal = function() return { value = 10 } end
    f.tes3.runLegacyScript = function(e)
        if e.command == "EnableInventoryMenu" then f.closed = true end
    end
    -- Run the real pickup and visible morph in a paused menu.
    local now, timers = 0, {}
    f.timer.start = function(spec)
        assert(spec.type == f.timer.real)
        table.insert(timers, { at = now + (spec.duration or 0.01), callback = spec.callback })
    end
    local stack = f.jugs
    stack.variables[1], stack.count = { waterAmount = 40 }, 1
    local nextPile = table.deepcopy(f.pile)
    for i = 1, 2 do
        if i == 2 then
            f.pile = nextPile
            f.bottle.deleted = nil
            f.bottle.itemData = table.remove(stack.variables)
            stack.count = stack.count - 1
            f.cursor = nil
        end
        f.cursorHit = { reference = f.pile, object = { parent = receiver } }
        drop()
        while #timers > 0 do
            table.sort(timers, function(a, b) return a.at < b.at end)
            local task = table.remove(timers, 1)
            now = task.at
            task.callback()
        end
        f.shapingFrame(f.config.mixSeconds)
        f.shapingFrame(0.01)
        suite:expect(f.tes3ui.findMenu("MenuInventory").visible).toBe(true)
        suite:expect(f.tes3.mobilePlayer.mouseLookDisabled).toBe(true)
        suite:expect(f.cursor.itemData == f.droppedWater and stack.variables[2] == f.cursor.itemData).toBe(true)
        suite:expect(stack.count + (f.bottle.deleted and 0 or 1)).toBe(2)
        suite:expect(f.last.object.id == f.config.dough and f.last.itemData == nil).toBe(true)
        suite:expect(f.pile.deleted).toBe(true)
        suite:expect(f.droppedWater.waterAmount).toBe(120 - 25 * i)
        suite:expect(stack.variables[1].waterAmount).toBe(40)
    end
end)

suite:test("Flour pickup leaves a changed cursor alone and cancels a lost source or failed swap", function()
    for _, change in ipairs({ "occupied", "closed", "failed", "removed" }) do
        local f, receiver, _, drop = cursorFlourFixture()
        f.cursorHit = { reference = f.pile, object = { parent = receiver } }
        f.failCreation = change == "failed"
        drop()
        local other = change == "occupied" and {} or nil
        f.cursor, f.closed = other, change == "closed"
        f.timer.tick()
        if change == "removed" then
            f.cursor, f.jugs.variables, f.jugs.count = nil, {}, 0
        end
        f.timer.drain()
        if change == "occupied" or change == "closed" then
            suite:expect(f.cursor == other and not f.bottle.deleted).toBe(true)
        end
        suite:expect(not f.pile.deleted and not f.mixed).toBe(true)
        suite:expect(f.droppedWater.waterAmount).toBe(120)
        suite:expect(f.water.waterAmount).toBe(50)
        suite:expect(f.event.count("activate") + f.event.count("addSound")).toBe(0)
    end
end)

suite:test("Dropped vessel mixes only on its actual flour support and stays in the world", function()
    local f, c, receiver, aim, drop = flourDropFixture()
    aim(receiver.parent)
    f.support = f.pile
    drop()
    f.timer.drain()
    suite:expect(f.shapingPlays == nil).toBe(true)
    aim(receiver)
    local controller = f.require("mer.ashfall.activators.activatorController")
    suite:expect(controller.getDropText(receiver, f.pile, f.bottle.object, f.bottle.itemData)).toBe("Make Dough")
    f.support = f.oven
    drop()
    f.support = f.pile
    f.pile.count = 2
    drop()
    f.pile.count = 1
    f.bottle.count = 2
    drop()
    f.timer.drain()
    f.bottle.count = 1
    for _, kind in ipairs({ "dirty", "tea", "stew" }) do
        f.droppedWater.kind = kind
        drop()
        f.timer.drain()
    end
    f.droppedWater.kind, f.droppedWater.waterAmount = "clean", 24
    drop()
    f.timer.drain()
    suite:expect(f.shapingPlays == nil).toBe(true)
    f.droppedWater.waterAmount = 25
    drop()
    f.timer.tick()
    f.support = nil
    f.timer.drain()
    suite:expect(f.mixed == nil and f.droppedWater.waterAmount == 25).toBe(true)
    f.support = f.pile
    f.pile.scale = 0.54
    drop()
    drop()
    f.timer.drain()
    suite:expect(f.shapingPlays).toBe(2)
    suite:expect(f.mixed.scale).toBe(1)
    suite:expect(f.pile.deleted and not f.bottle.deleted).toBe(true)
    suite:expect(f.droppedWater.waterAmount).toBe(0)
    suite:expect(f.water.waterAmount).toBe(50)
    suite:expect(f.items[c.dough]).toBe(0)
end)

suite:test("Mixing rechecks the same water and flour and rolls back failed swaps", function()
    for _, failure in ipairs({ "replaceWater", "unload", "create", "shortDebit" }) do
        local f = bakery()
        local messages = 0
        f.tes3.messageBox = function() messages = messages + 1 end
        f.button(f.pile, "Make Dough").callback()
        f.timer.tick()
        if failure == "replaceWater" then
            f.tes3.player.object.inventory[1].variables = { table.deepcopy(f.water) }
        elseif failure == "unload" then
            f.pile.sceneNode = nil
        elseif failure == "create" then
            f.failCreation = true
        else
            f.water.reduce = function(self) self.waterAmount = self.waterAmount - 1 return 1 end
        end
        f.timer.drain()
        suite:expect(not f.pile.deleted and (not f.mixed or f.last.deleted)).toBe(true)
        suite:expect(f.water.waterAmount).toBe(50)
        suite:expect(f.waterSounds).toBe(1)
        suite:expect(messages).toBe(0)
    end
end)

suite:test("A refused dough animation stays silent and preserves the ingredients", function()
    local f = bakery()
    f.tes3.loadMesh = function() return nil end
    f.button(f.pile, "Make Dough").callback()
    f.timer.drain()
    suite:expect(f.waterSounds).toBe(0)
    suite:expect(f.water.waterAmount).toBe(50)
    suite:expect(not f.pile.deleted and not f.mixed).toBe(true)
end)

suite:test("Fresh dough stays stackable through rendering, tooltips, cold contact and pickup", function()
    local f = bakery()
    f.common.helper.addLabelToTooltip = noop
    f.manager:onActivated(f.dough)
    f.draw()
    f.baking.onTooltip{ object = f.dough.object, reference = f.dough, tooltip = {} }
    f.baking.updateAll()
    suite:expect(f.dough.itemData == nil).toBe(true)
    f.oven.data.isLit = false
    f.start()
    f.now = f.now + 1
    f.baking.updateAll()
    f.baking.onActivate{ target = f.dough, activator = f.tes3.player }
    suite:expect(f.dough.itemData == nil).toBe(true)
    f.dough.count, f.oven.data.isLit, f.inside = 2, true, false
    f.baking.onDropped{ reference = f.dough }
    f.now = f.now + 1
    f.baking.updateAll()
    suite:expect(f.dough.itemData == nil).toBe(true)
    f.dough.count, f.inside = 1, true
    f.baking.onDropped{ reference = f.dough }
    suite:expect(f.dough.itemData == nil).toBe(true)
    f.now = f.now + 0.00001
    f.baking.updateAll()
    local batch = f.dough.itemData.data.Ashfall_Baking
    suite:expect(batch.progress > 0 and batch.progress < 0.00002).toBe(true)
    f.baking.onActivate{ target = f.dough, activator = f.tes3.player }
    suite:expect(batch.progress > 0 and batch.snapshot == nil).toBe(true)
end)

suite:test("Item Browser selects the static preview for the configured baking dough", function()
    local f = potteryFixture()
    local baking = f.require("mer.ashfall.clay.config").baking
    local dough = { craftable = { id = baking.dough } }
    local bread = { craftable = { id = baking.bread } }
    local custom = { craftable = { id = baking.dough }, previewImage = "custom.dds" }
    local menu = { recipes = { dough, bread, custom } }
    local menuId = "ItemBrowserActivate:Misc"
    local preview = "ashfall\\clay\\dough_preview.nif"
    f.cf.MenuActivator = { get = function(id) assert(id == menuId) end }
    f.tes3.getFileExists = function(path) return path == "Meshes\\" .. preview end

    f.require("mer.ashfall.integrations.itemBrowser")
    f.event.trigger(menuId .. ":Registered", { menuActivator = menu })

    assert(dough.previewMesh == preview)
    assert(bread.previewMesh == nil and custom.previewMesh == nil)
end)

suite:test("Old unbaked dough sheds only the baking marker and its temporary visual cache", function()
    local f = bakery()
    f.dough.data.Ashfall_Baking = { progress = 0, snapshot = {} }
    f.dough.tempData.breadGeometry = {}
    f.dough.tempData.pendingRise = 0.5
    f.dough.itemData.owner = "owner"
    f.dough.data.other, f.dough.tempData.other = 7, 8
    f.manager:onActivated(f.dough)
    suite:expect(f.dough.data.Ashfall_Baking == nil).toBe(true)
    suite:expect(f.dough.tempData.breadGeometry == nil and f.dough.tempData.pendingRise == nil).toBe(true)
    suite:expect(f.dough.itemData.owner).toBe("owner")
    suite:expect(f.dough.data.other + f.dough.tempData.other).toBe(15)
    f.dough.data.Ashfall_Baking = { progress = 0, other = 9 }
    f.manager:onActivated(f.dough)
    suite:expect(f.dough.data.Ashfall_Baking.other).toBe(9)
end)

suite:test("Baking accepts any oven slab hit and excludes the roof and firebox", function()
    local f = bakery()
    f.inside = true
    f.oven.position.z = 488.38
    for name, height in pairs({ Daub = 76, ASHFALL_ASHES = 3, ["Collision Core"] = 34 }) do
        f.surface, f.hitZ = name, height
        f.baking.updateAll()
        suite:expect(f.dough.itemData == nil).toBe(true)
    end
    f.surface, f.hitZ = "Collision Core", 40
    for _, pos in ipairs({ { x = 19, y = 0, z = 40 }, { x = 0, y = 35, z = 40 } }) do
        f.manager:addReference(f.dough)
        f.dough.position = pos
        f.baking.updateAll()
        suite:expect(f.manager.references[f.dough].snapshot ~= nil).toBe(true)
        suite:expect(f.dough.itemData == nil).toBe(true)
    end
end)

suite:test("Dough on the front of the slab shows baking progress, interruptions and readiness", function()
    local f = bakery()
    f.dough.position = { x = -1.781932, y = 14.014749, z = 40.000024 }
    f.start()
    suite:expect(f.dough.itemData == nil).toBe(true)
    local function status()
        local tooltip = {}
        f.common.helper.addLabelToTooltip = function(_, label) tooltip.label = label end
        f.baking.onTooltip{ object = f.dough.object, reference = f.dough, tooltip = tooltip }
        return tooltip.label
    end
    suite:expect(status()).toBe("Baking: 0%")
    f.now = f.now + 0.5
    f.baking.updateAll()
    suite:expect(status()).toBe("Baking: 50%")
    suite:expect(f.refreshes > 0).toBe(true)
    f.oven.data.fuelLevel = 0.5
    f.baking.updateAll()
    suite:expect(status():find("too cool") ~= nil).toBe(true)
    f.oven.data.isLit = false
    f.baking.updateAll()
    suite:expect(status():find("unlit") ~= nil).toBe(true)
    f.inside = false
    f.baking.updateAll()
    suite:expect(status():find("Return to the oven slab") ~= nil).toBe(true)
    f.inside = true
    f.oven.data.isLit, f.oven.data.fuelLevel = true, 4
    f.baking.updateAll()
    f.now = f.now + 0.5
    f.baking.updateAll()
    suite:expect(f.loaves).toBe(1)
    suite:expect(f.dough.deleted).toBe(true)
end)

suite:test("The rise and crust follow partial baking, hold off heat and restore on activation", function()
    local f = bakery()
    f.start()
    f.manager:onActivated(f.dough)
    suite:expect(f.pose).toBe(0)
    local data = f.loaf.data
    suite:expect(data.vertices[1].x).toBe(5)
    for i = 1, 2 do
        f.now = f.now + 0.125
        f.baking.updateAll()
        suite:expect(f.pose).toBe(i * 0.625)
        f.simulate()
        suite:expect(data.vertices[1].x).toBe(5 + (i - 1) * 0.625)
        f.draw()
        suite:expect(f.loaf.data == data).toBe(true)
        suite:expect(data.vertices[1].x).toBe(5 + i * 0.625)
        suite:expect(f.source.vertices[1].x).toBe(9)
    end
    f.inside, f.now = false, f.now + 2
    f.baking.updateAll()
    suite:expect(f.pose).toBe(1.25)
    f.pose = nil
    f.baking.onDropped{ reference = f.dough }
    suite:expect(f.pose).toBe(1.25)
    f.pose = nil
    f.manager:onActivated(f.dough)
    suite:expect(f.pose).toBe(1.25)
end)

suite:test("Only a slab drop returns extra dough and a cold oven stays silent", function()
    local f, c = bakery()
    local sounds, registrations, refreshes = 0, 0, 0
    f.tes3.playSound = function() sounds = sounds + 1 end
    f.tes3ui.forcePlayerInventoryUpdate = function() refreshes = refreshes + 1 end
    f.event.register("Ashfall:registerReference", function(e)
        assert(e.reference == f.dough)
        registrations = registrations + 1
    end)
    local function drop() f.event.trigger("itemDropped", { reference = f.dough }) end
    f.dough.count, f.oven.data.isLit = 4, false
    drop()
    f.inside, f.hitZ = true, 10
    drop()
    f.hitZ = 89
    drop()
    f.hitZ, f.refused = 40, c.dough
    drop()
    suite:expect(f.dough.count).toBe(4)
    suite:expect(f.items[c.dough]).toBe(0)
    f.refused = nil
    drop()
    drop()
    f.now = f.now + 1
    f.baking.updateAll()
    suite:expect(f.dough.count).toBe(1)
    suite:expect(f.items[c.dough]).toBe(3)
    suite:expect(registrations).toBe(1)
    suite:expect(refreshes).toBe(1)
    suite:expect(f.dough.itemData == nil).toBe(true)
    suite:expect(sounds).toBe(0)
    f.oven.data.isLit = true
    f.baking.updateAll()
    f.now = f.now + 0.1
    f.baking.updateAll()
    suite:expect(sounds).toBe(1)
end)

suite:test("Baking resumes after pickup and yields one loaf per portion", function()
    local f, c = bakery()
    local sounds, messages = {}, {}
    f.tes3.playSound = function(e) sounds[#sounds + 1] = e end
    f.tes3.messageBox = function(format, ...) messages[#messages + 1] = format:format(...) end
    f.start()
    f.now = f.now + 0.4
    f.baking.updateAll()
    suite:expect(#sounds).toBe(1)
    suite:expect(sounds[1].sound).toBe("potion fail")
    suite:expect(sounds[1].pitch).toBe(0.8)
    suite:expect(sounds[1].reference).toBe(f.dough)
    suite:expect(messages[1]).toBe("Bread Dough begins to bake.")
    suite:expect(math.abs(f.pose - 2) < 0.00001).toBe(true)
    local function activate() return f.baking.onActivate{ target = f.dough, activator = f.tes3.player } end
    suite:expect(activate() == nil).toBe(true)
    f.dough.data = table.deepcopy(f.dough.data)
    f.inside, f.now = false, f.now + 5
    f.baking.onDropped{ reference = f.dough }
    f.pose = nil
    f.manager:onActivated(f.dough)
    suite:expect(math.abs(f.pose - 2) < 0.00001).toBe(true)
    f.inside, f.now = true, f.now + 5
    f.baking.updateAll()
    f.now = f.now + 0.35
    f.baking.updateAll()
    suite:expect(math.abs(f.pose - 3.75) < 0.00001).toBe(true)
    f.draw()
    suite:expect(math.abs(f.loaf.data.vertices[1].x - 8.75) < 0.00001).toBe(true)
    f.now = f.now + 0.5
    f.baking.updateAll()
    suite:expect(f.pose).toBe(5)
    suite:expect(f.dough.deleted).toBe(true)
    suite:expect(f.placement.cell == f.dough.cell).toBe(true)
    suite:expect(f.placement.orientation.y).toBe(-0.2)
    suite:expect(f.placement.scale).toBe(2)
    suite:expect(f.placement.position.z).toBe(46)
    activate()
    f.baking.updateAll()
    suite:expect(f.loaves).toBe(1)
    suite:expect(f.items[c.bread]).toBe(0)
    suite:expect(#sounds).toBe(2)
    suite:expect(sounds[2].sound).toBe("potion fail")
    suite:expect(sounds[2].pitch).toBe(0.7)
    suite:expect(sounds[2].reference).toBe(f.last)
    suite:expect(#messages).toBe(2)
    suite:expect(messages[2]).toBe("Bread is fully baked")
end)

suite:test("Ready dough from a save retries a failed world swap without duplicating the loaf", function()
    local f, c = bakery()
    local sounds, messages = 0, 0
    f.tes3.playSound = function() sounds = sounds + 1 end
    f.tes3.messageBox = function() messages = messages + 1 end
    f.dough.data.Ashfall_Baking = { progress = 1 }
    f.owner, f.rank = {}, 4
    local scene = f.dough.sceneNode
    f.dough.sceneNode = nil
    f.baking.updateAll()
    f.dough.sceneNode, f.dough.count = scene, 2
    f.baking.updateAll()
    suite:expect(f.loaves).toBe(0)
    f.dough.count, f.failCreation = 1, true
    f.baking.updateAll()
    suite:expect(f.dough.deleted == nil).toBe(true)
    suite:expect(sounds).toBe(0)
    suite:expect(messages).toBe(0)
    f.failCreation = false
    suite:expect(f.baking.onActivate{ target = f.dough, activator = f.tes3.player }).toBe(false)
    f.baking.updateAll()
    suite:expect(f.ownership.owner == f.owner and f.ownership.reference == f.last).toBe(true)
    suite:expect(f.ownership.requiredRank).toBe(4)
    suite:expect(f.loaves).toBe(1)
    suite:expect(f.items[c.bread]).toBe(0)
    suite:expect(sounds).toBe(1)
    suite:expect(messages).toBe(1)
end)

suite:test("Baking after a wait uses the same fuel cutoff whichever timer runs first", function()
    for _, drainFirst in ipairs({ true, false }) do
        local f = bakery()
        local data = f.oven.data
        data.fuelLevel, data.lastFuelUpdated = 1.999, f.now
        f.start()
        f.now = f.now + 1
        if drainFirst then data.fuelLevel, data.lastFuelUpdated = 0.999, f.now end
        f.baking.updateAll()
        suite:expect(data.fuelLevel).toBe(drainFirst and 0.999 or 1.999)
        suite:expect(data.lastFuelUpdated).toBe(drainFirst and f.now or f.now - 1)
        if not drainFirst then data.fuelLevel, data.lastFuelUpdated = 0.999, f.now end
        -- The first quarter-second tick at timescale 30 would finish the loaf
        -- if it still saw the fuel from before the wait.
        f.now = f.now + 0.25 * 30 / 3600
        f.baking.updateAll()
        suite:expect(math.abs(f.pose - 4.995) < 0.00001).toBe(true)
        suite:expect(math.abs(f.dough.data.Ashfall_Baking.progress - 0.999) < 0.00001).toBe(true)
        data.fuelLevel, data.lastFuelUpdated = 2, f.now
        f.baking.updateAll()
        f.now = f.now + 0.01
        f.baking.updateAll()
        suite:expect(f.pose).toBe(5)
        suite:expect(f.loaves).toBe(1)
    end
end)

suite:test("Baking during a wait stops at the cooking threshold or earlier dousing", function()
    for _, doused in ipairs({ false, true }) do
        local f = bakery()
        f.oven.data.fuelLevel = 1.5
        f.start()
        f.dough.data = table.deepcopy(f.dough.data)
        f.oven.data.ashfallExtinguishedAt = f.now + (doused and 0.25 or 1.5)
        f.oven.data.isLit, f.oven.data.fuelLevel = false, 0
        f.now = f.now + 10
        f.baking.updateAll()
        f.baking.updateAll()
        local expected = doused and 0.25 or 0.5
        suite:expect(math.abs(f.dough.data.Ashfall_Baking.progress - expected) < 0.00001).toBe(true)
    end
end)

suite:test("Opted-in finishes use the foot accent layout only on supported pottery geometry", function()
    local f = potteryFixture()
    f.modules["mer.ashfall.clay.Visuals.PotteryDecals"] = nil
    f.modules["mer.ashfall.clay.Decoration.Decoration"] = nil
    f.niSourceTexture = { createFromPath = function(path) return { fileName = path } end }
    f.table.traverse = function(roots)
        local nodes = {}
        local function visit(node)
            nodes[#nodes + 1] = node
            for _, child in ipairs(node.children or {}) do visit(child) end
        end
        for _, root in ipairs(roots) do visit(root) end
        local index = 0
        return function()
            index = index + 1
            return nodes[index]
        end
    end
    local registry = f.require("mer.ashfall.clay.Decoration.Decoration")
    local config = f.require("mer.ashfall.clay.config")
    local decals = f.require("mer.ashfall.clay.Visuals.PotteryDecals")
    for _, finish in ipairs(config.decorations) do
        registry.registerDecoration(finish)
    end

    local function check(finish, fired, marker, expected, standard)
        local function shape(textureSets)
            local properties = { maps = {} }
            function properties:clone() return self end
            function properties:addDecalMap(texture)
                local map = { texture = texture }
                self.maps[#self.maps + 1] = map
                return map
            end
            return { texturingProperty = properties, data = { textureSets = textureSets } }
        end
        local supported, legacy = shape(4), shape(3)
        local body = { name = "POTTERY_BODY", children = { supported, legacy }, updateProperties = noop }
        local model = {
            children = { body, { children = { { name = marker } } } },
            getObjectByName = function(self, name)
                for node in f.table.traverse{ self } do
                    if node.name == name then return node end
                end
            end,
        }
        if fired == nil then
            finish:applyDecal(model)
        elseif fired then
            finish:applyFired(model)
        else
            finish:applyRaw(model)
        end
        suite:expect(#supported.texturingProperty.maps).toBe(1)
        suite:expect(supported.texturingProperty.maps[1].texCoordSet).toBe(expected)
        suite:expect(#legacy.texturingProperty.maps).toBe(1)
        suite:expect(legacy.texturingProperty.maps[1].texCoordSet).toBe(standard)
    end

    local marker = "POTTERY_UV_FOOT_ACCENT"
    local optedIn = { slip_2 = true, slip_3 = true, bonemealslip = true,
        bonemealslip2 = true, scaleimprint = true, heatherimprint = true,
        goldkanetimprint = true, stoneflowerimprint = true }
    for _, data in ipairs(config.decorations) do
        local finish = assert(registry.getDecoration(data.id))
        for _, fired in ipairs({ false, true }) do
            check(finish, fired, marker, optedIn[data.id] and 3 or 2, 2)
            check(finish, fired, nil, 2, 2)
        end
    end
    for _, data in ipairs(config.potteryDecals) do
        decals.register(data)
        local decal = assert(decals.get(data.id))
        local standard = data.id == "temper" and 0 or 1
        check(decal, nil, marker, standard, standard)
    end
end)

suite:test("Pottery prices count craftsmanship, finish, damage and liquids separately", function()
    local f = potteryFixture()
    f.common.staticConfigs = { teaConfig = { teaTypes = { tea = { priceMultiplier = 4 } } } }
    f.tes3.getObject = function(id)
        if id == "ingred_frost_salts_01" then return { value = 75 } end
    end
    f.tes3.calculatePrice = function(e)
        return math.max(1, math.floor(e.basePrice * (e.buying and 1.5 or 0.75)))
    end
    local decals = f.require("mer.ashfall.clay.Visuals.PotteryDecals")
    decals.register = noop
    for _, finish in ipairs(f.require("mer.ashfall.clay.config").decorations) do
        f.decoration.registerDecoration(finish)
    end
    f.require("mer.ashfall.merchants.priceController")
    local cup = { id = "ashfall_clay_cup_01", value = 2 }
    local function price(data, count, buying)
        local e = {
            item = cup, itemData = data and { data = data }, count = count,
            basePrice = 2 * count, mobile = {}, buying = buying,
        }
        e.price = f.tes3.calculatePrice(e)
        f.event.trigger("calcBarterPrice", e)
        return e.price
    end
    suite:expect(price(nil, 1, true)).toBe(3)
    suite:expect(price({ Ashfall_FiredPottery = { quality = 0.9 } }, 1, true)).toBe(9)
    local piece = { quality = 0.9, decorationId = "frostsaltglaze" }
    local data = { Ashfall_FiredPottery = piece }
    suite:expect(price(data, 1, false)).toBe(72)
    piece.cracked = true
    suite:expect(price(data, 1, false)).toBe(18)
    data.waterType, data.waterAmount = "tea", 25
    suite:expect(price(data, 1, false)).toBe(22)
    data.waterAmount = 0
    suite:expect(price(data, 1, false)).toBe(18)
    data.waterAmount, data.waterType = 25, nil
    suite:expect(price(data, 2, false)).toBe(38)
end)

suite:test("High craftsmanship reduces thermal shock while older pottery retains its baseline", function()
    local f = potteryFixture()
    local damage = f.require("mer.ashfall.clay.PotteryDamage")
    local params = { currentTemperature = 25, targetTemperature = 0, firingMinTemp = 15 }
    local legacy = damage.calculateRemovalShockChance(params)
    params.quality = 0.9
    local masterwork = damage.calculateRemovalShockChance(params)
    params.quality = 0.1
    local rough = damage.calculateRemovalShockChance(params)
    suite:expect(legacy).toBe(0.8)
    suite:expect(rough > legacy and legacy > masterwork).toBe(true)
end)

suite:test("Pottery checks shelter again after moving or dropping it", function()
    local f = potteryFixture()
    local cup = f.raw.createPotteryRef{ objectId = "ashfall_raw_cup_01" }
    local calls = 0
    f.common.helper.checkRefSheltered = function(ref)
        calls = calls + 1
        return ref.position.x == 5
    end
    cup.reference.position = { x = 5, y = 0, z = 0 }
    suite:expect(cup:isSheltered()).toBe(true)
    suite:expect(cup:isSheltered()).toBe(true)
    suite:expect(calls).toBe(1)
    cup.reference.position.x = 8
    suite:expect(cup:isSheltered()).toBe(false)
    suite:expect(calls).toBe(2)

    local dropped = f.raw.createPotteryRef{ objectId = "ashfall_raw_cup_01" }
    dropped.reference.position = { x = 5, y = 0, z = 0 }
    dropped.data.cachedShelterStatus = false
    dropped.data.lastShelterCheck = f.now
    suite:expect(dropped:isSheltered()).toBe(true)
    suite:expect(calls).toBe(3)
end)

suite:test("Pottery gates shapes and sets difficulty-adjusted quality independently of temper and Survival", function()
    local f = potteryFixture()
    local goblet = f.recipes.getRecipeByRawItemId("ashfall_raw_gob_01")
    suite:expect(goblet:canCraft()).toBe(false)
    local function quality(id, temper)
        return f.raw.createPotteryRef{ objectId = id, tempered = temper }.data.quality
    end
    suite:expect(quality("ashfall_raw_cup_hand")).toBe(0.1)
    f.skill.current = 25
    suite:expect(quality("ashfall_raw_cup_01")).toBe(0.1)
    f.skill.current, f.common.skills.bushcrafting.current = 90, 1
    suite:expect(goblet:canCraft()).toBe(true)
    suite:expect(quality("ashfall_raw_cup_01")).toBe(0.75)
    f.common.skills.survival.current = 0
    suite:expect(quality("ashfall_raw_cup_01", true)).toBe(0.75)
    suite:expect(quality(goblet.id)).toBe(0.7)
    f.skill.current = 29
    suite:expect(goblet:canCraft()).toBe(false)
    f.skill.current = 30
    suite:expect(goblet:canCraft()).toBe(true)
    f.skill.current = 150
    suite:expect(quality(goblet.id)).toBe(1)
end)

suite:test("A raw vessel from an older plugin cannot be shaped without a fired record", function()
    local f = potteryFixture()
    local getObject = f.tes3.getObject
    f.tes3.getObject = function(id)
        if id ~= "missing_fired" then return getObject(id) end
    end
    f.recipes.registerRecipe{ id = "legacy_raw", firedItemId = "missing_fired", brokenId = "legacy_break" }
    assert(not f.recipes.getRecipeByRawItemId("legacy_raw"))
    assert(not f.recipes.registeredBrokenActivators.legacy_break)
end)

suite:test("A novice can hand-shape and fire one tempered bowl without a wheel", function()
    local f = potteryFixture()
    local clay = f.tes3.createReference{ object = "ashfall_raw_clay_01" }
    clay.count = 2
    f.temper:new{ reference = clay }:addTemper()
    f.working.openCraftMenu(clay)
    local bowl
    for _, recipe in ipairs(f.menu.recipes) do
        if recipe.id == "ashfall_raw_bowl_01" then bowl = recipe end
    end
    assert(bowl and bowl:canCraft() and bowl.canDecorate)
    f.menu.okayCallback{ selectedShapeId = bowl.id }
    f.timer.drain()
    suite:expect(clay.count).toBe(1)
    suite:expect(f.last.object.id).toBe(bowl.id)
    local raw = f.raw:new{ reference = f.last }
    assert(raw:completeFiring())
    suite:expect(f.last.object.id).toBe("ashfall_clay_bowl_01")
    suite:expect(f.xp[1]).toBe(10)
    suite:expect(f.xp[2]).toBe(10)
    assert(f.last.data.Ashfall_FiredPottery.tempered)
    suite:expect(f.last.data.Ashfall_FiredPottery.quality).toBe(0.1)
    assert(f.recipes.registeredBrokenActivators.ashfall_bowl_break_01)
end)

suite:test("Flask and jug use matching wheel shapes and unlock independently of experimental recipes", function()
    local f = potteryFixture()
    local wheel = {}
    for _, recipe in ipairs(f.recipes.getAllRecipesByMethod("wheel")) do
        wheel[recipe.id] = recipe
    end
    local function verify(shape, level, amount)
        local recipe = assert(wheel["ashfall_raw_" .. shape .. "_01"])
        suite:expect(recipe.clayAmount).toBe(amount)
        suite:expect(recipe.animationMesh:lower()).toBe("ashfall\\pot\\" .. shape .. "_anim.nif")
        assert(recipe.canDecorate)
        f.skill.current = level - 1
        suite:expect(recipe:canCraft()).toBe(false)
        f.skill.current = level
        assert(recipe:canCraft())
        local raw = f.raw.createPotteryRef{ objectId = recipe.id }
        raw.data.decorationId = "slip"
        assert(raw:completeFiring())
        suite:expect(f.last.object.id).toBe("ashfall_clay_" .. shape .. "_01")
        suite:expect(f.last.data.Ashfall_FiredPottery.decorationId).toBe("slip")
        assert(f.recipes.registeredBrokenActivators["ashfall_" .. shape .. "_break_01"])
    end
    verify("flask", 30, 1)
    verify("jug", 35, 2)
end)

suite:test("A one-lump wheel plate unlocks at Pottery 30 and keeps its finish when fired", function()
    local f = potteryFixture()
    local plate = assert(f.recipes.getRecipeByRawItemId("ashfall_raw_plate_01"))
    suite:expect(plate.craftingMethod).toBe("wheel")
    suite:expect(plate.clayAmount).toBe(1)
    suite:expect(plate.animationMesh:lower()).toBe("ashfall\\clay\\plate_anim_01.nif")
    f.skill.current = 29
    assert(not plate:canCraft())
    f.skill.current = 30
    assert(plate:canCraft() and plate.canDecorate)
    local raw = f.raw.createPotteryRef{ objectId = plate.id, tempered = true }
    raw.data.decorationId = "slip"
    assert(raw:completeFiring())
    suite:expect(f.last.object.id).toBe("ashfall_clay_plate_01")
    local fired = f.last.data.Ashfall_FiredPottery
    assert(fired.tempered and fired.decorationId == "slip")
    assert(f.recipes.getRecipeByFiredItemId(f.last.object.id) == plate)
    assert(f.recipes.registeredBrokenActivators.ashfall_plate_break_01)
end)

suite:test("The two-lump teapot unlocks at Pottery 45 and retains its slip when fired", function()
    local f = potteryFixture()
    local recipe = assert(f.recipes.getRecipeByRawItemId("ashfall_teapot_raw_01"))
    assert(recipe:isFeatureEnabled() and recipe.canDecorate)
    suite:expect(recipe.craftingMethod).toBe("wheel")
    suite:expect(recipe.clayAmount).toBe(2)
    suite:expect(recipe.brokenId).toBe("ashfall_teapot_break_01")
    f.skill.current = 44
    assert(not recipe:canCraft())
    f.skill.current = 45
    assert(recipe:canCraft())
    local pot = f.raw.createPotteryRef{ objectId = recipe.id, tempered = true }
    pot.data.decorationId = "slip"
    assert(pot:completeFiring())
    suite:expect(f.last.object.id).toBe("ashfall_teapot_clay_01")
    suite:expect(f.last.data.Ashfall_FiredPottery.decorationId).toBe("slip")
end)

suite:test("Raw and fired teapots use separate shatter records and both piles yield shards", function()
    local f = potteryFixture(true)
    local breaking = f.require("mer.ashfall.clay.PotteryBreaking")
    local recipe = f.recipes.getRecipeByRawItemId("ashfall_teapot_raw_01")
    f.tes3.animationGroup, f.tes3.animationStartFlag, f.tes3.playAnimation = {}, {}, noop
    for id, brokenId in pairs({
        [recipe.id] = "ashfall_teapot_rawbreak_01",
        [recipe.firedItemId] = "ashfall_teapot_break_01",
    }) do
        local ref = f.tes3.createReference{ object = id }
        breaking.breakPottery{ reference = ref, recipe = recipe }
        suite:expect(f.last.object.id).toBe(brokenId)
        assert(ref.deleted and breaking.isBrokenActivator(f.last))
        local count = 0
        f.tes3.addItem = function(e) count = count + e.count end
        f.timer.delayOneFrame = function(callback) f.timer.start{ callback = callback } end
        breaking.onActivateBroken{ target = f.last }
        breaking.onActivateBroken{ target = f.last }
        f.timer.drain()
        suite:expect(count).toBe(4)
    end
end)

suite:test("Unfired shatter keeps raw finish on dedicated shards and fired finish on shared shards", function()
    local f = potteryFixture(true)
    local breaking = f.require("mer.ashfall.clay.PotteryBreaking")
    local layers = {}
    f.require("mer.ashfall.clay.Visuals.PotteryDecals").get = function(id)
        return { id = id, applyDecal = function() table.insert(layers, id) end }
    end
    f.tes3.animationGroup, f.tes3.animationStartFlag, f.tes3.playAnimation = {}, {}, noop

    local cases = {
        { raw = "ashfall_teapot_raw_01", broken = "ashfall_teapot_rawbreak_01", finish = "raw_slip" },
        { raw = "ashfall_raw_cup_01", broken = "ashfall_cup_break_01", finish = "fired_slip" },
    }
    for _, case in ipairs(cases) do
        for _, dampness in ipairs({ 0, 1 }) do
            local piece = f.raw.createPotteryRef{ objectId = case.raw }
            piece:getDampComponent().data.dampness = dampness
            piece.data.decorationId, piece.data.cracked, piece.data.crackVariant = "slip", true, "crack-rim"
            local expected = case.finish .. ",crack-rim"
            layers = {}
            assert(piece:breakPottery())
            suite:expect(f.last.object.id).toBe(case.broken)
            suite:expect(table.concat(layers, ",")).toBe(expected)
            suite:expect(table.concat(f.last.data.ashfallBrokenPotteryDecals, ",")).toBe(expected)
            f.last.itemData = { data = table.deepcopy(f.last.data) }
            layers = {}
            breaking.onBrokenReferenceActivated{ reference = f.last }
            suite:expect(table.concat(layers, ",")).toBe(expected)
        end
    end
end)

suite:test("Shatter only commits after a valid replacement and preserves placement scale", function()
    local f = potteryFixture(true)
    local breaking = f.require("mer.ashfall.clay.PotteryBreaking")
    local recipe = f.recipes.getRecipeByRawItemId("ashfall_teapot_raw_01")
    f.tes3.animationGroup, f.tes3.animationStartFlag = {}, {}
    local create = f.tes3.createReference
    local raw = f.raw.createPotteryRef{ objectId = recipe.id }
    local ref = raw.reference
    ref.scale = 1.4
    f.tes3.createReference = function() return nil end
    suite:expect(raw:breakPottery()).toBe(false)
    suite:expect(ref.deleted).toBe(nil)
    suite:expect(raw.data.broken).toBe(nil)
    f.tes3.createReference = function(e)
        assert(e.scale == ref.scale)
        return create(e)
    end
    f.tes3.playAnimation = function() error("animation failed") end
    suite:expect(raw:breakPottery()).toBe(false)
    suite:expect(ref.deleted).toBe(nil)
    suite:expect(f.last.deleted).toBe(true)
    f.tes3.playAnimation = noop
    suite:expect(raw:breakPottery()).toBe(true)
    suite:expect(ref.deleted).toBe(true)
    suite:expect(breaking.isBrokenActivator(f.last)).toBe(true)

    local getObject = f.tes3.getObject
    f.tes3.getObject = function(id) if id ~= "missing_shatter" then return getObject(id) end end
    f.recipes.registerRecipe{ id = "invalid_build", firedItemId = "invalid_fired", rawBrokenId = "missing_shatter" }
    suite:expect(f.recipes.getRecipeByRawItemId("invalid_build")).toBe(nil)
end)

suite:test("Ordinary pickup hooks are target-scoped and end when native activation ends", function()
    local f = bakery()
    f.stub{ "config", "config.staticConfigs", "items.tents.tentConfig", "common.tooltip" }
    f.tes3matrix33 = { new = noop }
    f.tes3ui.registerID = noop
    local helper = f.require("mer.ashfall.common.helperFunctions")
    local other = {}
    local target = f.pile
    f.tes3.itemSoundState = { up = 1, down = 2 }
    local played = { item = target.baseObject, state = f.tes3.itemSoundState.up }
    local silent = true
    function f.tes3.player:activate(ref)
        local unrelated = { target = other, activator = self }
        f.event.trigger("activate", unrelated)
        suite:expect(unrelated.claim).toBe(nil)
        local mine = { target = ref, activator = self }
        f.event.trigger("activate", mine)
        suite:expect(mine.claim).toBe(true)
        if not silent then
            suite:expect(f.event.trigger("playItemSound", { item = other, state = 1 })).toBe(true)
            suite:expect(f.event.trigger("playItemSound", { item = played.item, state = 2 })).toBe(true)
            suite:expect(f.event.trigger("playItemSound", { item = played.item, state = 1, reference = other })).toBe(true)
            suite:expect(f.event.trigger("playItemSound", played)).toBe(false)
        end
    end
    helper.pickUpToInventory(target, false)
    f.timer.drain()
    local lateActivation = { target = target, activator = f.tes3.player }
    f.event.trigger("activate", lateActivation)
    suite:expect(lateActivation.claim).toBe(nil)
    suite:expect(f.event.trigger("addSound", { reference = other })).toBe(true)
    suite:expect(f.event.count("playItemSound")).toBe(0)
    silent = false
    helper.pickUpToInventory(target, false)
    f.timer.drain()
    suite:expect(f.event.trigger("playItemSound", played)).toBe(true)
    suite:expect(f.event.count("playItemSound")).toBe(0)
end)

suite:test("Generated raw and fired icons look down on pottery and cache the resolved view", function()
    local f = potteryFixture()
    f.stub{ "clay.Visuals.PotteryIconCapture", "ui.needsTooltips" }
    f.require("mer.ashfall.clay.Visuals.PotteryIconCapture").capture = function(_, _, angles)
        return angles
    end
    local icons = f.require("mer.ashfall.clay.Visuals.PotteryIcons")
    for _, recipe in pairs(f.recipes.registeredRecipes) do
        if not recipe.isBasic then
            for _, id in ipairs{ recipe.id, recipe.firedItemId } do
                local item = { id = id, mesh = id .. ".nif", supportsLuaData = true }
                local view = assert(icons.getTexture(item), id)
                if recipe.id == "ashfall_raw_plate_01" or recipe.id == "ashfall_raw_plate_hand" then
                    assert(view.x == -90 and view.y == 0 and view.z == 0, id .. " must face straight up")
                else
                    assert(view.x < 0 and view.x > -90, id .. " must show the top")
                end
                suite:expect(icons.getTexture(item)).toBe(view)
            end
        end
    end
    local cup = f.recipes.getRecipeByRawItemId("ashfall_raw_cup_01")
    local item = { id = cup.id, mesh = cup.id .. ".nif", supportsLuaData = true }
    local original = icons.getTexture(item)
    cup.iconOrientation = { raw = { x = -45 } }
    local changed = icons.getTexture(item)
    suite:expect(changed.x).toBe(-45)
    suite:expect(changed.z).toBe(original.z)
end)

suite:test("Pottery icon and valuation tooltips read only existing item data on references", function()
    local f = potteryFixture()
    local item = { id = "ashfall_clay_cup_01", mesh = "cup.nif", supportsLuaData = true, value = 2 }
    local ref = setmetatable({
        baseObject = item, supportsLuaData = true,
        itemData = { data = { Ashfall_FiredPottery = { quality = 1 } } },
    }, { __index = function(_, key) assert(key ~= "data", "Tooltip created reference data") end })
    f.stub{ "clay.Visuals.PotteryIconCapture", "ui.needsTooltips" }
    f.require("mer.ashfall.clay.Visuals.PotteryIconCapture").capture = function() return "icon" end
    local icons = f.require("mer.ashfall.clay.Visuals.PotteryIcons")
    f.tes3ui = { registerID = function(id) return id end }
    f.common.staticConfigs = { teaConfig = { teaTypes = {} } }
    f.require("mer.ashfall.merchants.priceController")
    local value = { text = "Value: 2" }
    local tooltip = { findChild = function(_, id) if id == "HelpMenu_value" then return value end end }
    suite:expect(icons.getTexture(nil, nil, ref)).toBe("icon")
    f.event.trigger("uiObjectTooltip", { object = item, reference = ref, tooltip = tooltip })
    suite:expect(value.text).toBe("Value: 6")
    ref.itemData = nil
    suite:expect(icons.getTexture(nil, nil, ref)).toBe("icon")
end)

suite:test("Inventory pottery icons cache separate persisted fracture decals", function()
    local f = potteryFixture()
    f.stub{ "clay.Visuals.PotteryIconCapture", "ui.needsTooltips" }
    f.require("mer.ashfall.clay.Visuals.PotteryDecals").get = function(id) return { id = id } end
    local renders = 0
    f.require("mer.ashfall.clay.Visuals.PotteryIconCapture").capture = function(_, decals)
        renders = renders + 1
        return { crack = decals[1].id }
    end
    local icons = f.require("mer.ashfall.clay.Visuals.PotteryIcons")
    local item = { id = "ashfall_clay_cup_01", mesh = "cup.nif", supportsLuaData = true }
    local piece = { cracked = true, crackVariant = "crack-branch" }
    local data = { data = { Ashfall_FiredPottery = piece } }
    local branch = icons.getTexture(item, data)
    piece.crackVariant = "crack-rim"
    local rim = icons.getTexture(item, data)
    piece.crackVariant = nil
    local legacy = icons.getTexture(item, data)
    piece.crackVariant = "crack-branch"
    assert(icons.getTexture(item, data) == branch and renders == 3)
    assert(branch.crack == "crack-branch" and rim.crack == "crack-rim" and legacy.crack == "cracks")
end)

suite:test("Amphora requires three clay at Pottery 50 and still fires in ten hours", function()
    local f = potteryFixture()
    local recipe = assert(f.recipes.getRecipeByRawItemId("ashfall_amphora_raw_01"))
    suite:expect(recipe.clayAmount).toBe(3)
    suite:expect(recipe.craftingMethod).toBe("wheel")
    f.skill.current = 49
    suite:expect(recipe:canCraft()).toBe(false)
    f.skill.current = 50
    suite:expect(recipe:canCraft()).toBe(true)
    local amphora = f.raw.createPotteryRef{ objectId = recipe.id }
    suite:expect(amphora:getFiringTimeHours()).toBe(10)
end)

suite:test("The two-lump cooking pot unlocks at Pottery 35 without experimental recipes", function()
    local f = potteryFixture()
    local recipe = assert(f.recipes.getRecipeByRawItemId("ashfall_pot1_raw"))
    assert(recipe:isFeatureEnabled() and recipe.canDecorate)
    suite:expect(recipe.craftingMethod).toBe("wheel")
    suite:expect(recipe.clayAmount).toBe(2)
    f.skill.current = 34
    assert(not recipe:canCraft())
    f.skill.current = 35
    assert(recipe:canCraft())
    local pot = f.raw.createPotteryRef{ objectId = recipe.id, tempered = true }
    pot.data.decorationId = "slip"
    pot.data.cracked = true
    assert(pot:completeFiring())
    suite:expect(f.last.object.id).toBe("ashfall_pot1")
    local layers = {}
    f.require("mer.ashfall.clay.Visuals.PotteryDecals").get = function(id)
        return { applyDecal = function(_, mesh) layers[#layers+1] = id end }
    end
    f.fired.applyDecals({}, f.last.data.Ashfall_FiredPottery)
    suite:expect(table.concat(layers, ",")).toBe("fired_slip,cracks")
end)

suite:test("The oil lamp requires Pottery 25 at hand-shaping confirmation", function()
    local f = potteryFixture()
    local recipe = assert(f.recipes.getRecipeByRawItemId("ashfall_oillamp_raw_01"))
    local clay = f.tes3.createReference{ object = "ashfall_raw_clay_01" }
    clay.count = 2
    f.working.openCraftMenu(clay)
    local function confirm()
        f.menu.okayCallback{ selectedShapeId = recipe.id }
        f.timer.drain()
    end
    f.skill.current = 24
    suite:expect(recipe:canCraft()).toBe(false)
    confirm()
    suite:expect(clay.count).toBe(2)
    suite:expect(#f.xp).toBe(0)
    f.skill.current = 25
    suite:expect(recipe:canCraft()).toBe(true)
    confirm()
    suite:expect(clay.count).toBe(1)
    suite:expect(f.last.object.id).toBe(recipe.id)
    suite:expect(f.last.data.Ashfall_UnfiredPottery.quality).toBe(0.1)
    suite:expect(f.xp[1]).toBe(25)
end)

suite:test("Hand shaping spends one lump and awards practice only on success", function()
    local f = potteryFixture()
    local clay = f.tes3.createReference{ object = "ashfall_raw_clay_01" }
    clay.count = 3
    f.working.openCraftMenu(clay)
    suite:expect(#f.xp).toBe(0)
    local function confirm()
        f.menu.okayCallback{ selectedShapeId = "ashfall_brick_mold_raw" }
        f.timer.drain()
    end
    confirm()
    suite:expect(f.last.data.Ashfall_UnfiredPottery.quality).toBe(0.1)
    suite:expect(clay.count).toBe(2)
    suite:expect(f.xp[1]).toBe(10)
    f.tes3.createReference = noop
    confirm()
    suite:expect(clay.count).toBe(2)
    suite:expect(#f.xp).toBe(1)
end)

suite:test("Work Clay shapes the rough cooking pot from two placed lumps after the morph", function()
    local f = potteryFixture()
    local clay = f.tes3.createReference{ object = "ashfall_raw_clay_01" }
    local recipe = f.recipes.getRecipeByRawItemId("ashfall_pot_hand_raw")
    local original = clay.sceneNode.original
    f.skill.current = 19
    suite:expect(recipe:canCraft()).toBe(false)
    f.skill.current = 20
    clay.count = 1
    f.working.openCraftMenu(clay)
    f.menu.okayCallback{ selectedShapeId = recipe.id }
    suite:expect(clay.sceneNode.overlay).toBe(nil)

    clay.count = 3
    f.working.openCraftMenu(clay)
    f.menu.okayCallback{ selectedShapeId = recipe.id }
    suite:expect(f.menu.clayAmount).toBe(3)
    suite:expect(original.appCulled).toBe(true)
    suite:expect(f.event.trigger("save")).toBe(false)
    f.shapingFrame(1.5)
    suite:expect(f.shapingPhase).toBe(1.5)
    suite:expect(clay.count).toBe(3)
    suite:expect(f.tes3.mobilePlayer.controlsDisabled).toBe(true)
    f.event.trigger("cellChanged")
    suite:expect(clay.sceneNode.overlay).toBe(nil)
    suite:expect(original.appCulled).toBe(false)
    suite:expect(f.tes3.mobilePlayer.controlsDisabled).toBe(false)
    suite:expect(clay.count).toBe(3)
    suite:expect(#f.xp).toBe(0)

    f.menu.okayCallback{ selectedShapeId = recipe.id }
    f.shapingFrame(3)
    suite:expect(f.shapingPhase).toBe(3)
    suite:expect(clay.count).toBe(3)
    f.shapingFrame(0.01)
    suite:expect(f.last.object.id).toBe(recipe.id)
    suite:expect(clay.count).toBe(1)
    suite:expect(f.xp[1]).toBe(20)
    suite:expect(f.gameHour.value).toBe(10.1)
    suite:expect(f.event.trigger("save")).toBe(true)
    assert(f.raw:new{ reference = f.last }:completeFiring())
    suite:expect(f.last.object.id).toBe("ashfall_pot_hand")
    assert(f.recipes.registeredBrokenActivators.ashfall_pot_hand_break)
end)

suite:test("Work Clay replaces, resumes and clears the exact visible frozen mesh", function()
    local f = potteryFixture()
    local clay = f.tes3.createReference{ object = "ashfall_raw_clay_01" }
    local scene = clay.sceneNode
    local original = scene.original
    local hiddenSource = { kind = original.kind, appCulled = true, isInstanceOfType = original.isInstanceOfType }
    table.insert(scene.children, hiddenSource)
    clay.count = 3
    f.skill.current = 20
    f.working.openCraftMenu(clay)
    local recipe = f.recipes.getRecipeByRawItemId("ashfall_raw_bowl_01")
    local pot = f.recipes.getRecipeByRawItemId("ashfall_pot_hand_raw")
    local function select(selected)
        assert(f.menu.setGroundPreview(selected, false))
        assert(original.appCulled and hiddenSource.appCulled)
        local node = scene.overlay
        assert(node.name == "Ashfall_ClayMesh" and not node.children[1].appCulled)
        local controller = node.children[1].controller
        assert(not controller.active and controller.frequency == 0)
        return node
    end
    local first = select(recipe)
    local chosen = select(pot)
    assert(first.parent == nil and chosen ~= first and #scene.children == 3)
    f.event.trigger("load")
    assert(not scene.overlay and not original.appCulled and hiddenSource.appCulled)
    local again = select(pot)
    f.menu.setGroundPreview()
    assert(not again.parent and not original.appCulled and hiddenSource.appCulled)

    local frozen = select(pot)
    f.menu.okayCallback{ selectedShapeId = pot.id, tempered = false }
    assert(scene.overlay == frozen and frozen.name == "Ashfall_ShapingAnimation")
    f.shapingFrame(1.5)
    assert(not frozen.children[1].appCulled and original.appCulled and clay.count == 3)
    f.event.trigger("cellChanged")
    assert(not scene.overlay and not original.appCulled and hiddenSource.appCulled and clay.count == 3)

    frozen = select(pot)
    f.tes3.mobilePlayer.controlsDisabled = true
    f.menu.okayCallback{ selectedShapeId = pot.id, tempered = false }
    assert(not frozen.parent and not original.appCulled and clay.count == 3)
end)

suite:test("Staged hand temper spends one shard for one lump and refunds a failed shape", function()
    local f = potteryFixture()
    local clay = f.tes3.createReference{ object = "ashfall_raw_clay_01" }
    local shards = 4
    f.setMaterialSource(function() return { [f.temper.temperId] = shards } end, function(_, count)
        shards = shards - count
        return count
    end)
    f.cf.CarryableContainer.refreshInventoryStats = noop
    f.tes3.addItem = function(e)
        assert(e.item.id == f.temper.temperId)
        shards = shards + e.count
        return e.count
    end
    clay.count = 2
    f.working.openCraftMenu(clay)
    local function confirm()
        f.menu.okayCallback{ selectedShapeId = "ashfall_raw_bowl_01", applyTemper = true }
    end
    confirm()
    suite:expect(shards).toBe(4)
    clay.deleted = true
    f.timer.drain()
    suite:expect(shards).toBe(4)
    suite:expect(clay.count).toBe(2)
    suite:expect(#f.xp).toBe(0)
    clay.deleted = false
    confirm()
    f.timer.drain()
    suite:expect(shards).toBe(3)
    suite:expect(clay.count).toBe(1)
    suite:expect(f.temper.isTempered{ reference = clay }).toBe(false)
    suite:expect(f.temper.isTempered{ reference = f.last }).toBe(true)
    suite:expect(f.xp[1]).toBe(2)
    suite:expect(f.xp[2]).toBe(10)
    f.tes3.createReference = noop
    confirm()
    f.timer.drain()
    suite:expect(shards).toBe(3)
    suite:expect(clay.count).toBe(1)
    suite:expect(#f.xp).toBe(2)
end)

suite:test("Pottery artwork restores cached finishes without loading the painter", function()
    local f = potteryFixture()
    local art = f.require("mer.ashfall.clay.Decoration.Artwork")
    suite:expect(#art.colors).toBe(3)
    local materials = { black = "ashfall_ingred_coal_01", white = "ingred_bonemeal_01" }
    for _, color in ipairs(art.colors) do
        assert(color.ingredient == materials[color.id])
        assert((color.pigment ~= nil) == (color.ingredient ~= nil))
    end
    local finish = assert(f.decoration.getDecoration("art_v3_white_chevrons_dish_a123"))
    suite:expect(finish.name).toBe("Painted White (Chevrons)")
    assert(not art.parse("art_v2_red_vessel_a123"))
    assert(not art.parse("art_v1_wash_flowers_dish_a123"))
    assert(not art.parse("etch_v1_f00"))
end)

suite:test("Each painted pattern retains its two colors, name and shape", function()
    local f = potteryFixture()
    local art = f.require("mer.ashfall.clay.Decoration.Artwork")
    suite:expect(#art.patterns).toBe(16)
    local rows = {}
    for _, pattern in ipairs(art.patterns) do
        assert(pattern.row >= 0 and pattern.row < #art.patterns and not rows[pattern.row])
        rows[pattern.row] = true
        for _, layout in ipairs{ "dish", "vessel", "jug" } do
            local paths = {}
            for _, front in ipairs(art.colors) do
                for _, back in ipairs(art.colors) do
                    if front ~= back then
                        local paint = { front = front, back = back }
                        local id = art.makeId(paint, pattern, layout, "a123")
                        local key, name, wrap = art.parse(id)
                        suite:expect(key).toBe("a123")
                        suite:expect(f.decoration.getDecoration(id).name).toBe(name)
                        assert(name:find(pattern.name, 1, true))
                        local generated, mask = art.wrap(layout, pattern, front, back)
                        assert(wrap == generated and not paths[wrap])
                        assert(generated:find("textures\\ashfallPaintings\\", 1, true) == 1)
                        assert(mask == "textures\\Ashfall\\clay\\art-" .. layout .. "-black-" .. pattern.id)
                        paths[wrap] = true
                    end
                end
            end
        end
    end
    assert(not art.parse("art_v3_red_strokes_vessel_a123"))
    assert(not art.parse("art_v3_flowers_maze_dish_a123"))
    assert(not art.parse("art_v3_white_unknown_dish_a123"))
    assert(not art.parse("art_v3_white_waves_unknown_a123"))
    assert(not art.parse("art_v4_white_white_waves_dish_a123"))
    assert(not art.parse("art_v4_clear_clear_maze_vessel_a123"))
    assert(not art.parse("art_v4_black_red_maze_vessel_a123"))
    assert(not art.parse("art_v7_white_black_maze_teapot_a123"))
    assert(not art.parse("art_v6_white_black_maze_teapot_a123"))
    assert(not art.parse("art_v2_black_jug_a123"))
    local _, _, bands = art.parse("art_v4_white_black_chevrons_vessel_a123")
    local _, _, coat = art.parse("art_v5_white_black_chevrons_vessel_a123")
    local _, _, grain = art.parse("art_v6_white_black_chevrons_vessel_a123")
    assert(grain:find("slip3-", 1, true))
    assert(bands:find("slip1-", 1, true) and coat:find("slip2-", 1, true))
    local _, _, clear = art.parse("art_v3_white_chevrons_dish_a123")
    local _, _, vessel = art.parse("art_v7_black_white_weave_jug_a123")
    local _, _, compact = art.parse("art_v8_white_clear_chevrons_dish_a123")
    assert(clear:find("slip-mask-", 1, true) and vessel:find("slip4-", 1, true))
    assert(compact:find("slip5-", 1, true) and compact ~= clear)
    assert(not art.parse("art_v8_clear_clear_chevrons_dish_a123"))
end)

suite:test("Artwork defers payment, rejects a stale target and finishes only once", function()
    local f = potteryFixture()
    local plate = f.raw.createPotteryRef{ objectId = "ashfall_raw_plate_01" }
    local id = "art_v3_white_chevrons_dish_a123"
    local complete, paid, discarded, practiced = nil, 0, 0, 0
    plate.reference.sceneNode = f.makeShapingScene()
    f.require("mer.ashfall.clay.Visuals.PotteryDecals").paintUV = function() return 3 end
    local work = {
        animate = function(_, uv, _, callback) assert(uv == 3) complete = callback end,
        discard = function() discarded = discarded + 1 end,
        valid = function() return true end,
        pay = function() paid = paid + 1 return true end,
        practice = function() practiced = practiced + 1 end,
    }
    plate:decorate(id)
    assert(not plate:hasDecoration())
    plate:decorate(id, work)
    assert(not plate:hasDecoration() and paid == 0)
    plate.reference.deleted = true
    complete()
    assert(paid == 0 and discarded == 1 and practiced == 0)
    plate.reference.deleted = false
    plate:decorate(id, work)
    complete()
    complete()
    suite:expect(plate.data.decorationId).toBe(id)
    suite:expect(paid).toBe(1)
    suite:expect(discarded).toBe(1)
    suite:expect(practiced).toBe(1)
    suite:expect(#f.xp).toBe(1)
end)

suite:test("Wheel plate artwork uses clay UVs for full-resolution underside slip", function()
    local f = potteryFixture()
    f.modules["mer.ashfall.clay.Visuals.PotteryDecals"] = nil
    f.niSourceTexture = { createFromPath = function(path) return { fileName = path } end }
    f.ni = { texturingPropertyClampMode = { clampSclampT = 0 } }
    f.lfs = { attributes = function(path)
        return path:find("slip5-dish-", 1, true) and 43856 or 512
    end }
    local decals = f.require("mer.ashfall.clay.Visuals.PotteryDecals")

    local function shape(name)
        local prop = { maps = {} }
        function prop:clone() return self end
        function prop:addDecalMap(texture)
            local map = { texture = texture }
            table.insert(self.maps, map)
            return map
        end
        function prop:removeDecalMap(index) table.remove(self.maps, index) end
        return { name = name, texturingProperty = prop, data = { textureSets = 4 } }
    end

    for _, case in ipairs{
        { stage = "raw", color = "black", marker = "POTTERY_UNDERSIDE", slip = "slip_bl_r.dds" },
        { stage = "fired", color = "white", marker = "POTTERY_UNDERSIDE_4", slip = "slip_w.dds" },
        { stage = "fired", color = "clear", marker = "POTTERY_UNDERSIDE" },
    } do
        local top, underside = shape("PlateBody"), shape(case.marker)
        local model = {
            children = { top, underside },
            getObjectByName = function(_, name) return name == "POTTERY_UV_PAINT_3" and true or nil end,
            updateProperties = noop,
        }
        local foreground = case.color == "black" and "white" or "black"
        local finish = case.stage .. "_art_v8_" .. foreground .. "_" .. case.color .. "_weave_dish_a123"
        local decal = assert(decals.get(finish))
        assert(decal:matchesSurface(top) and not decal:matchesSurface(underside))
        decal:applyDecal(model)
        local topMaps, bottomMaps = top.texturingProperty.maps, underside.texturingProperty.maps
        suite:expect(#topMaps).toBe(2)
        suite:expect(topMaps[1].texCoordSet).toBe(2)
        suite:expect(topMaps[2].texCoordSet).toBe(3)
        suite:expect(#bottomMaps).toBe(case.slip and 1 or 0)
        if case.slip then
            suite:expect(bottomMaps[1].texCoordSet).toBe(0)
            assert(bottomMaps[1].texture.fileName:find(case.slip, 1, true))
        end
        decal:removeDecal(model)
        suite:expect(#topMaps).toBe(0)
        suite:expect(#bottomMaps).toBe(0)
    end
end)

suite:test("Raw and fired artwork uses the plain plate underside for transparent foregrounds", function()
    local f = potteryFixture()
    f.modules["mer.ashfall.clay.Visuals.PotteryDecals"] = nil
    f.niSourceTexture = { createFromPath = function(path) return { fileName = path } end }
    f.ni = { texturingPropertyClampMode = { clampSclampT = 0 } }
    local damagedWrap
    f.lfs = { attributes = function(path)
        if path == damagedWrap then return 0 end
        if path:find("slip5-dish-", 1, true) then return 43856 end
        if path:find("slip5-", 1, true) then return 699216 end
        return 512
    end }
    local decals = f.require("mer.ashfall.clay.Visuals.PotteryDecals")
    for caseIndex, case in ipairs{
        { "jug", "white", 4, 2 }, { "vessel", "white", 4, 2 },
        { "dish", "clear", 5, 2 }, { "dish", "clear", 4, 2 }, { "dish", "white", 5, 2 },
    } do
        local layout, foreground, sets, wrapUV = unpack(case)
        local version = "8"
        local cache = "slip5-"
        for _, stage in ipairs{ "raw", "fired" } do
            local id = stage .. "_art_v" .. version .. "_" .. foreground .. "_black_maze_" .. layout .. ("_a12%x"):format(caseIndex)
            damagedWrap = "Data Files\\textures\\ashfallPaintings\\" .. cache .. layout .. "-maze-" .. foreground
                .. "-black" .. (stage == "raw" and "_r.dds" or "_f.dds")
            local fallback = assert(decals.get(id))
            assert(not fallback.border)
            local props = { maps = {} }
            function props:clone() return self end
            function props:addDecalMap(texture)
                local map = { texture = texture }
                table.insert(self.maps, map)
                return map
            end
            function props:removeDecalMap(index) table.remove(self.maps, index) end
            local original = { textureSets = sets, vertexCount = 2, texCoords = {}, markAsChanged = noop }
            for i = 1, sets * 2 do original.texCoords[i] = { x = i, y = -i } end
            function original:copy()
                local copy = { textureSets = sets, vertexCount = 2, markAsChanged = noop, copy = self.copy }
                copy.texCoords = {}
                for i, uv in ipairs(self.texCoords) do copy.texCoords[i] = { x = uv.x, y = uv.y } end
                return copy
            end
            local shape = { data = original, texturingProperty = props }
            local model = {
                children = { shape },
                getObjectByName = function(_, name) if name == "POTTERY_UV_PAINT_3" then return true end end,
                updateProperties = noop,
            }
            fallback:applyDecal(model)
            suite:expect(#props.maps).toBe(1)
            suite:expect(props.maps[1].texCoordSet).toBe(3)
            damagedWrap = nil
            local decal = assert(decals.get(id))
            decal:applyDecal(model)
            suite:expect(#props.maps).toBe(2)
            suite:expect(props.maps[1].texCoordSet).toBe(wrapUV)
            suite:expect(props.maps[2].texCoordSet).toBe(3)
            suite:expect(props.maps[2].clampMode).toBe(0)
            assert(props.maps[1].texture.fileName:find(cache .. layout .. "-maze-" .. foreground .. "-black", 1, true))
            local swapped = layout == "dish" and foreground == "clear" and sets == 5
            assert(shape.data.texCoords[5].x == (swapped and 9 or 5))
            assert(shape.data.texCoords[6].y == (swapped and -10 or -6))
            assert(original.texCoords[5].x == 5 and shape.data.texCoords[7].x == 7)
            decal:removeDecal(model)
            assert(shape.data.texCoords[5].x == 5 and shape.data.texCoords[6].y == -6)
        end
    end
end)

suite:test("Water jug opens its layout only with a compatible painter and mesh", function()
    local f = potteryFixture()
    f.modules["mer.ashfall.clay.Visuals.PotteryDecals"] = nil
    f.timer.delayOneFrame = function(callback) callback() end
    local painting = f.require("mer.ashfall.clay.Decoration.Painting")
    assert(not f.recipes.getRecipeByRawItemId("ashfall_teapot_raw_01").artworkLayout)
    local pot = f.raw.createPotteryRef{ objectId = "ashfall_raw_jug_01" }
    local root = f.makeShapingScene()
    pot.reference.sceneNode = root
    local session
    local painter = { requirement = noop, open = function(options) session = options end }
    local action = painting.register(painter)
    local markers = {}
    root.getObjectByName = function(_, name) return markers[name] end
    assert(not action(pot))
    markers.POTTERY_UV_PAINT_3 = true
    assert(not action(pot))
    painter.supportedLayouts = { jug = true }
    local button = assert(action(pot))
    button.callback()
    suite:expect(session.layout).toBe("jug")
end)

local function inventoryArtwork(id)
    local f = potteryFixture(true)
    local function get(name) return f.require("mer.ashfall.clay." .. name) end
    local item = { id = id, name = "Raw pottery", mesh = "raw.nif", supportsLuaData = true }
    local other = { data = { Ashfall_UnfiredPottery = { quality = 20 } } }
    local stack = { count = 2, variables = { other } }
    f.stack, f.other, f.cost, f.practice = stack, other, 0, 0
    f.tes3.player.object = { inventory = { findItemStack = function(_, target)
        if target == item then return stack end
    end } }
    f.tes3.messageBox = noop
    f.tes3.addItemData = function(args)
        assert(args.item == item and args.to == f.tes3.player and #stack.variables < stack.count)
        local data = { data = {} }
        table.insert(stack.variables, data)
        return data
    end
    f.tes3ui = { menuMode = function() return true end }
    f.tes3ui.showMessageMenu = function(menu) f.menu = menu end
    f.tes3.updateInventoryGUI = function(args) f.updated = args.reference == f.tes3.player end
    f.timer.delayOneFrame = function(callback) callback() end
    get("Visuals.PotteryDecals").paintUV = function(root) if root then return 3 end end
    local ingredients = get("Ingredients")
    ingredients.getCount = function() return 1 end
    ingredients.withdraw = function()
        f.cost = f.cost + 1
        return { { count = 1 } }
    end
    ingredients.refund = function(receipt) f.cost = f.cost - #receipt end
    f.raw.artworkButton = get("Decoration.Painting").register{
        supportsInventory = true, supportedLayouts = { jug = true }, requirement = noop,
        open = function(session) f.session = session end,
    }
    function f.equip(data, owner)
        f.menu = nil
        return f.raw.onEquip{ reference = owner or f.tes3.player, item = item, itemData = data }
    end
    function f.paint()
        local button = f.menu.buttons[1]
        assert(button.text == "Create Artwork" and button.enableRequirements())
        button.callback()
        local session = assert(f.session)
        session.apply{
            key = "abc", pattern = session.patterns[1],
            style = { front = session.colors[1], back = session.colors[3] },
            hasSupplies = function() return true end,
            animateInventory = function(complete) f.complete = complete end,
            practice = function() f.practice = f.practice + 1 end,
            discard = function() f.discarded = true end,
        }
    end
    return f
end

suite:test("Inventory artwork splits a single plain piece only after the painting finishes", function()
    for id, layout in pairs{
        ashfall_amphora_raw_01 = "vessel",
        ashfall_planter_raw_01 = "vessel",
        ashfall_raw_plate_01 = "dish",
        ashfall_raw_jug_01 = "jug",
    } do
        local f = inventoryArtwork(id)
        assert(f.equip() == false and f.menu.cancels)
        f.paint()
        assert(f.session.layout == layout)
        assert(#f.stack.variables == 1 and f.cost == 0 and not f.updated)
        f.complete()
        f.complete()
        local data = f.stack.variables[2].data.Ashfall_UnfiredPottery
        suite:expect(data.decorationId).toBe("art_v8_black_clear_chevrons_" .. layout .. "_abc")
        assert(not f.other.data.Ashfall_UnfiredPottery.decorationId and f.updated)
        assert(f.cost == 1 and #f.xp == 1 and f.practice == 1 and f.gameHour.value > 10)
    end
end)

suite:test("Inventory artwork respects dampness, target identity and existing pottery data", function()
    local f = inventoryArtwork("ashfall_raw_jug_01")
    assert(f.equip(nil, {}) == nil and not f.menu)
    f.other.data.Ashfall_DampComponent = { dampness = 1 }
    assert(f.equip(f.other) == false and not f.menu.buttons[1].enableRequirements())
    f.other.data.Ashfall_DampComponent.dampness = 0
    f.paint()
    f.stack.variables = {}
    f.complete()
    assert(f.discarded and f.cost == 0 and #f.xp == 0 and f.practice == 0)
    f.stack.variables = { f.other }
    assert(f.equip(f.other) == false)
    f.paint()
    f.complete()
    local data = f.other.data.Ashfall_UnfiredPottery
    assert(data.decorationId and data.quality == 20 and #f.stack.variables == 1)
    assert(f.equip(f.other) == nil and not f.menu)
    assert(inventoryArtwork("ashfall_teapot_raw_01").equip() == nil)
    assert(inventoryArtwork("ashfall_amphora_clay_01").equip() == nil)
    assert(inventoryArtwork("ashfall_planter_raw_hand").equip() == nil)
    assert(inventoryArtwork("ashfall_planter_clay_01").equip() == nil)
end)

suite:test("Inventory artwork refunds pigment if the stack cannot be split", function()
    local f = inventoryArtwork("ashfall_raw_plate_01")
    f.tes3.addItemData = noop
    assert(f.equip() == false)
    f.paint()
    f.complete()
    assert(f.discarded and f.cost == 0 and #f.xp == 0 and f.gameHour.value == 10)
end)

suite:test("Painted pottery requires a brush and refunds a partial slip payment", function()
    local f = potteryFixture()
    local function get(name) return f.require("mer.ashfall." .. name) end
    f.tes3.messageBox = noop
    f.timer.delayOneFrame = function(callback) callback() end
    get("clay.Visuals.PotteryDecals").paintUV = function() return 3 end
    local ingredients, pigment = get("clay.Ingredients"), 1
    ingredients.getCount = function() return pigment end
    ingredients.withdraw = function(id, count)
        assert(id == "ingred_bonemeal_01" and count == 1)
        pigment = pigment - count
        return {}
    end
    local plate = f.raw.createPotteryRef{ objectId = "ashfall_raw_plate_01" }
    plate.reference.sceneNode = f.makeShapingScene()
    local session, discarded
    local button = get("clay.Decoration.Painting").register{
        requirement = noop, open = function(options) session = options end,
    }(plate)
    button.callback()
    local white = { front = session.colors[2], back = session.colors[3] }
    assert(not session.requirements{ front = white.front, back = white.front }[1].met)
    local brush = true
    local work = {
        style = assert(white), pattern = session.patterns[1], key = "b123",
        hasSupplies = function() return brush end,
        animate = function(_, _, _, complete) brush = false complete() end,
        discard = function() discarded = true end,
        practice = noop,
    }
    session.apply(work)
    assert(discarded and not plate:hasDecoration())
    suite:expect(pigment).toBe(1)
    suite:expect(#f.xp).toBe(0)
    suite:expect(f.gameHour.value).toBe(10)
    brush, discarded = true, false
    work.animate = function(_, _, _, complete) complete() end
    local withdraw = ingredients.withdraw
    local refunded = false
    ingredients.withdraw = function(id)
        if id == "ingred_bonemeal_01" then return { { count = 1 } } end
    end
    ingredients.refund = function(receipt) refunded = receipt[1].count == 1 end
    white.back = session.colors[1]
    session.apply(work)
    assert(discarded and refunded and not plate:hasDecoration())
    white.back = session.colors[3]
    discarded, ingredients.withdraw = false, withdraw
    session.apply(work)
    assert(not discarded and plate:hasDecoration())
    suite:expect(pigment).toBe(0)
    suite:expect(plate.data.decorationId).toBe("art_v8_white_clear_chevrons_dish_b123")
end)

suite:test("Two-color and negative paintings spend only their selected pigments", function()
    for _, fg in ipairs{ 1, 3 } do
        local f = potteryFixture()
        local function get(name) return f.require("mer.ashfall." .. name) end
        f.timer.delayOneFrame = function(callback) callback() end
        get("clay.Visuals.PotteryDecals").paintUV = function() return 3 end
        local paid, ingredients = {}, get("clay.Ingredients")
        ingredients.getCount = function() return 1 end
        ingredients.withdraw = function(id, count)
            assert(count == 1 and not paid[id])
            paid[id] = true
            return {}
        end
        local plate = f.raw.createPotteryRef{ objectId = "ashfall_raw_plate_01" }
        plate.reference.sceneNode = f.makeShapingScene()
        local session
        get("clay.Decoration.Painting").register{
            requirement = noop, open = function(options) session = options end,
        }(plate).callback()
        local front, back = session.colors[fg], session.colors[2]
        session.apply{
            style = { front = front, back = back }, pattern = session.patterns[1], key = "b123",
            hasSupplies = function() return true end,
            animate = function(_, _, _, complete)
                assert(not next(paid))
                complete()
                complete()
            end,
            discard = function() error("Rejected valid artwork") end,
            practice = noop,
        }
        assert(paid[back.ingredient] and (not not paid[session.colors[1].ingredient]) == (fg == 1))
        suite:expect(plate.data.decorationId).toBe("art_v8_" .. front.id .. "_white_chevrons_dish_b123")
        suite:expect(#f.xp).toBe(1)
    end
end)

suite:test("Decoration checks the target and payment at completion and rewards a finish once", function()
    local f = potteryFixture()
    local cup = f.raw.createPotteryRef{ objectId = "ashfall_raw_cup_01" }
    local coal = 2
    f.setMaterialSource(function() return { coal = coal } end, function(_, count)
        coal = coal - count
        return count
    end)
    cup:decorate("slip")
    cup.reference.deleted = true
    f.timer.drain()
    suite:expect(coal).toBe(2)
    suite:expect(#f.xp).toBe(0)
    cup.reference.deleted = false
    cup:decorate("slip")
    cup:decorate("slip")
    f.timer.drain()
    suite:expect(cup.data.decorationId).toBe("slip")
    suite:expect(coal).toBe(1)
    suite:expect(f.xp[1]).toBe(5)
    suite:expect(#f.xp).toBe(1)
end)

suite:test("Bonemeal, Scale and Ash Salts finishes register UV2, debit one ingredient and survive firing", function()
    local finishes = {
        { id = "bonemealslip", skill = 15, heat = 15, ingredient = "ingred_bonemeal_01", texture = "bonemeal-slip" },
        { id = "scaleimprint", skill = 15, heat = 15, ingredient = "ingred_scales_01", texture = "scale-imprint" },
        { id = "ashsaltglaze", skill = 25, heat = 25, ingredient = "ingred_ash_salts_01", texture = "ash-salts-glaze" },
    }
    for _, spec in ipairs(finishes) do
        local f = potteryFixture()
        local decals = {}
        f.require("mer.ashfall.clay.Visuals.PotteryDecals").register = function(decal)
            decals[decal.id] = decal
        end
        for _, finish in ipairs(f.require("mer.ashfall.clay.config").decorations) do
            f.decoration.registerDecoration(finish)
        end
        local finish = assert(f.decoration.getDecoration(spec.id))
        suite:expect(finish.skillRequirement).toBe(spec.skill)
        local ingredient, quantity = next(finish.ingredients)
        suite:expect(ingredient).toBe(spec.ingredient)
        suite:expect(quantity).toBe(1)
        suite:expect(next(finish.ingredients, ingredient)).toBe(nil)
        for state, suffix in pairs{ raw = "r", fired = "f" } do
            local decal = assert(decals[state .. "_" .. spec.id])
            suite:expect(decal.uvIndex).toBe(2)
            suite:expect(decal.texturePath).toBe("textures\\Ashfall\\clay\\" .. spec.texture .. "_" .. suffix .. ".dds")
        end
        local count = 0
        f.setMaterialSource(function() return { [spec.ingredient] = count } end, function(id, used)
            assert(id == spec.ingredient and used == 1 and count > 0)
            count = count - 1
            return 1
        end)
        local cup = f.raw.createPotteryRef{ objectId = "ashfall_raw_cup_01", tempered = true }
        f.skill.current = spec.skill
        cup:decorate(spec.id)
        f.timer.drain()
        assert(not cup:hasDecoration())
        count = 1
        f.skill.current = spec.skill - 1
        cup:decorate(spec.id)
        f.timer.drain()
        suite:expect(count).toBe(1)
        assert(not cup:hasDecoration())
        f.skill.current = spec.skill
        cup:decorate(spec.id)
        cup:decorate(spec.id)
        f.timer.drain()
        suite:expect(count).toBe(0)
        suite:expect(cup.data.decorationId).toBe(spec.id)
        suite:expect(cup:getRequiredHeat()).toBe(spec.heat)
        assert(cup:completeFiring())
        suite:expect(f.last.data.Ashfall_FiredPottery.decorationId).toBe(spec.id)
    end
end)

suite:test("Firing preserves quality, temper, finish and cracks without rolling for cooling damage", function()
    local f = potteryFixture()
    f.skill.current = 90
    local cup = f.raw.createPotteryRef{ objectId = "ashfall_raw_cup_01", tempered = true }
    cup.data.cracked, cup.data.decorationId, cup.data.crackVariant = true, "slip", "crack-rim"
    cup:getHeatedItem():setHeatData{ currentTemperature = 15, lastTemperatureUpdate = 0.75 }
    f.math.random = function() error("Firing completion must not roll for removal") end
    cup:completeFiring()
    suite:expect(f.last.data.Ashfall_FiredPottery.quality).toBe(0.75)
    suite:expect(f.last.data.Ashfall_FiredPottery.crackVariant).toBe("crack-rim")
    suite:expect(f.last.data.Ashfall_FiredPottery.tempered).toBe(true)
    suite:expect(f.xp[1]).toBe(12.5)
    cup:completeFiring()
    suite:expect(#f.xp).toBe(1)
    local inventory = { data = table.deepcopy(f.last.data) }
    local labels = {}
    f.common.helper.addLabelToTooltip = function(_, text) labels[text] = true end
    f.fired.onUiObjectTooltip{ object = f.last.object, itemData = inventory }
    for _, label in ipairs({ "Craftsmanship: Fine (75)", "Cracked" }) do
        suite:expect(labels[label]).toBe(true)
    end
    assert(not labels.Tempered and not labels.Slip)
end)

suite:test("Ashfall's world indicator shows a newly fired cup's heat and craftsmanship before pickup", function()
    local f = potteryFixture()
    f.skill.current = 25
    local camp = f.require("mer.ashfall.camping.campfire.Campfire")
    camp.getStageForHeat = function(heat) return heat >= 15 and camp.STAGES.firing or nil end
    local cup = f.raw.createPotteryRef{ objectId = "ashfall_raw_cup_01", tempered = true }
    cup.data.decorationId = "slip"
    cup:getHeatedItem():setTemperature(20)
    cup:completeFiring()
    local labels = {}
    local tooltip = { createLabel = function(_, e) labels[e.text] = true return {} end }
    f.fired.onActivatorTooltip{ reference = f.last, tooltip = tooltip }
    for _, name in ipairs({ "Very Hot", "Craftsmanship: Rough (10)" }) do
        suite:expect(labels[name]).toBe(true)
    end
    assert(not labels.Slip)
    labels = {}
    f.last.data.Ashfall_HeatedItem = nil
    f.fired.onActivatorTooltip{ reference = f.last, tooltip = tooltip }
    assert(not labels.Tempered and not labels["Very Hot"] and not f.last.data.Ashfall_HeatedItem)
end)

suite:test("The world indicator finishes layout after all drop labels and yields to the native tooltip", function()
    local f = fixture()
    f.stub{ "activators.Activator", "activators.config.activatorConfig", "config", "ui.uiCommon",
        "activators.config.ActivatorMenuConfig", "activators.config.DropConfig" }
    local ref = { object = { name = "Clay Cup" }, baseObject = { id = "ashfall_clay_cup_01" } }
    local activator = f.require("mer.ashfall.activators.Activator")
    local water = { isActivator = function() return true end }
    activator.registeredActivators = { waterContainer = water }
    activator.getCurrent = function() return water end
    f.require("mer.ashfall.config").config = {}
    local native = { visible = false }
    f.tes3ui = { registerID = noop, findHelpLayerMenu = function() return native end }
    f.tes3.player.mobile = {}
    f.tes3.getPlayerEyePosition, f.tes3.getPlayerEyeVector, f.tes3.getPlayerActivationDistance = noop, noop, noop
    local ui = f.require("mer.ashfall.ui.uiCommon")
    local calls, contents = {}, {}
    function contents:getTopLevelMenu()
        return { updateLayout = function() table.insert(calls, "layout") end }
    end
    ui.createOrUpdateTooltipMenu = function(title) table.insert(calls, title) return contents end
    ui.disableTooltipMenu = function() table.insert(calls, "hide") end
    f.event.register("Ashfall:Activator_tooltip", function(e)
        assert(e.tooltip == contents and e.reference == ref)
        table.insert(calls, "drop")
    end)
    f.require("mer.ashfall.activators.activatorController")
    local function hover()
        f.event.trigger("CraftingFramework:StaticActivatorIndicator", { rayResult = { reference = ref, object = {} } })
    end
    hover()
    hover()
    native.visible = true
    hover()
    suite:expect(table.concat(calls, ",")).toBe("Clay Cup,drop,layout,Clay Cup,drop,layout,hide")
end)

suite:test("Failed replacement keeps the raw piece and legacy pottery needs no craftsmanship fields", function()
    local f = potteryFixture()
    local ref = f.tes3.createReference{ object = "ashfall_raw_cup_01" }
    local cup = f.raw:new{ reference = ref }
    local create = f.tes3.createReference
    f.tes3.createReference = noop
    cup:completeFiring()
    suite:expect(ref.deleted == true).toBe(false)
    suite:expect(#f.xp).toBe(0)
    f.tes3.createReference = create
    cup:completeFiring()
    suite:expect(#f.fired:new{ reference = f.last }:getTooltips()).toBe(0)
    suite:expect(f.xp[1]).toBe(25)
end)

suite:test("Basic brick firing limits practice and clears heat data only on safe pickup", function()
    local f = potteryFixture()
    local brick = f.raw:new{ reference = f.tes3.createReference{ object = "ashfall_brick_raw_01" } }
    brick:getHeatedItem():setTemperature(15)
    brick:completeFiring()
    suite:expect(f.xp[1] * 40).toBe(10)
    suite:expect(f.last.data.Ashfall_FiredPottery == nil).toBe(true)
    suite:expect(f.heated.onActivate{ target = f.last }).toBe(false)
    f.last.data.Ashfall_HeatedItem.currentTemperature = 0
    f.heated.onActivate{ target = f.last }
    suite:expect(next(f.last.data) == nil).toBe(true)
end)

local function makeCup(f, finish, temperature, dampness, tempered)
    local cup = f.raw.createPotteryRef{ objectId = "ashfall_raw_cup_01", tempered = tempered }
    cup.data.decorationId = finish
    cup:getDampComponent().data.dampness = dampness or 0
    cup:getHeatedItem():setTemperature(temperature)
    return cup
end

local function potteryTooltip(piece)
    local lines = {}
    for _, label in ipairs(piece:getTooltips()) do
        lines[#lines + 1] = type(label) == "table" and label.text or label
    end
    return table.concat(lines, "\n")
end

suite:test("Air drying shows only the next milestone at each moisture threshold", function()
    local f = potteryFixture(true)
    local cup = makeCup(f, nil, 0, 1)
    local text = potteryTooltip(cup)
    assert(text:find("Decorate in ~5 h") and not text:find("Dry in"), text)
    cup:getDampComponent().data.dampness = 0.5
    text = potteryTooltip(cup)
    assert(text:find("Ready to decorate") and text:find("Dry in ~4 h") and not text:find("Decorate in"), text)
    cup:getDampComponent().data.dampness = 0.1
    text = potteryTooltip(cup)
    assert(text:find("Dry") and not text:find("Dry in"), text)
end)

suite:test("Nearby heat forecasts track fuel burnout without advancing pottery on hover", function()
    for _, fuel in ipairs({ 10, 2 }) do
        local f = potteryFixture(true)
        local cup = makeCup(f, "slip", 0, 1)
        local cell = { id = "Wilderness" }
        local fire = { object = { id = "ashfall_campfire" }, data = { isLit = true, fuelLevel = fuel },
            cell = cell, position = { x = 60, y = 0, z = 0 } }
        cup.reference.position = { distance = function() return 60 end }
        cup.reference.cell = cell
        f.common.helper.getHeatFromBelow = function() return fire, "weak" end
        assert(potteryTooltip(cup):find("Dry in ~9 h", 1, true))
        f.nearbyFires = { fire }
        local text = potteryTooltip(cup)
        assert(text:find("gentle heat"), text)
        local hours, minutes = text:match("Dry in ~(%d+) h (%d+) min")
        assert(hours and minutes, text)
        local eta = tonumber(hours) + tonumber(minutes) / 60
        assert(eta < 9 and (fuel ~= 2 or eta > fuel), text)
        suite:expect(potteryTooltip(cup)).toBe(text)
        suite:expect(cup:getDampness()).toBe(1)
        suite:expect(fire.data.fuelLevel).toBe(fuel)
        cup:updateFiring{ heatSource = fire, heatType = "weak" }
        f.now = f.now + eta
        fire.data.isLit, fire.data.fuelLevel = false, 0
        cup:updateFiring{ heatSource = fire, heatType = "weak" }
        assert(math.abs(cup:getDampness() - 0.1) < 0.003, text)
        suite:expect(cup:getHeatedItem():getCurrentTemperature()).toBe(0)
    end
end)

suite:test("Nearby warmth accelerates drying under cover while an exposed piece absorbs rain", function()
    local f = potteryFixture(true)
    local cell = { id = "Wilderness" }
    local fire = { object = { id = "campfire" }, data = { isLit = true, fuelLevel = 12 },
        cell = cell, position = { x = 40, y = 0, z = 0 } }
    f.nearbyFires = { fire }
    f.tes3.weather = { rain = 4 }
    f.tes3.getCurrentWeather = function() return { index = 4 } end
    local function place(x, distance)
        local cup = makeCup(f, nil, 0, 0.5)
        cup.reference.cell = cell
        cup.reference.position = { x = x, y = 0, z = 0, distance = function() return distance end }
        cup:updateFiring{}
        return cup
    end
    f.common.helper.checkRefSheltered = function(ref) return ref.position.x ~= 0 end
    local covered, exposed, far = place(1, 40), place(0, 40), place(2, 200)
    f.now = f.now + 2
    for _, cup in ipairs{ covered, exposed, far } do cup:updateFiring{} end
    assert(covered:getDampness() < far:getDampness())
    suite:expect(exposed:getDampness()).toBe(1)
    suite:expect(covered:getHeatedItem():getCurrentTemperature()).toBe(0)
end)

suite:test("An extinguished kiln cools safely before the same fuel load would burn out", function()
    local function simulate(extinguish, cadence)
        local f = potteryFixture(true)
        local config = { heatMultiplier = 1.75, fuelBurnMultiplier = 0.65, finiteFuel = true }
        local campfire = f.require("mer.ashfall.camping.campfire.Campfire")
        campfire.getCampfire = function() return config end
        local kiln = { object = { id = "kiln" }, data = { isLit = true, fuelLevel = 17 } }
        local raw = makeCup(f, nil, 0)
        raw:completeFiring()
        local pot = f.fired:new{ reference = f.last }
        local heat = pot:getHeatedItem()
        heat:setTemperature(29.75)
        pot:updateHeat(kiln)
        if extinguish then
            kiln.data.ashfallExtinguishedAt = f.now
            kiln.data.isLit = false
            assert(f.curve.heatAt(f.curve.snapshotThermalSource(kiln), 0) == 0)
        end
        local function unexpectedRoll() error("Gradual cooling must not roll for shock") end
        f.math.random = unexpectedRoll
        local elapsed = 0
        while elapsed < 4 do
            elapsed = math.min(4, elapsed + cadence)
            f.now = 1 + elapsed
            if not extinguish then kiln.data.fuelLevel = 17 - 0.65 * elapsed end
            pot:updateHeat(kiln)
        end
        assert(not pot.data.cracked)
        return heat:getCurrentTemperature()
    end
    assert(simulate(false, 4) > 1)
    assert(simulate(true, 4) < 1)
    assert(simulate(true, 0.05) < 1)
end)

suite:test("A hot pot gets only one shock roll per move into cold air, including after reload", function()
    local f = potteryFixture(true)
    makeCup(f, nil, 0):completeFiring()
    local ref = f.last
    local pot = f.fired:new{ reference = ref }
    local heat = pot:getHeatedItem()
    heat:setTemperature(25)
    local kiln = { object = { id = "kiln" }, data = { isLit = true, fuelLevel = 25 } }
    pot:updateHeat(kiln)
    local rolls = 0
    f.math.random = function() rolls = rolls + 1 return 1 end
    ref.position.x = 30
    f.now = 1.1
    pot:updateHeat()
    assert(not pot.data.cracked and not pot.data.lastHotPlacement)
    ref.data = table.deepcopy(ref.data)
    pot = f.fired:new{ reference = ref }
    f.now = 1.6
    pot:updateHeat()
    suite:expect(rolls).toBe(1)
    assert(not ref.deleted)
end)

suite:test("Stationary pottery survives losing its heat lookup while hot removal can shatter it", function()
    local f = potteryFixture(true)
    f.tes3.animationGroup, f.tes3.animationStartFlag, f.tes3.playAnimation = {}, {}, noop
    makeCup(f, nil, 0):completeFiring()
    local ref = f.last
    local pot = f.fired:new{ reference = ref }
    local kiln = { object = { id = "kiln" }, data = { isLit = true, fuelLevel = 25 } }
    local campfire = f.require("mer.ashfall.camping.campfire.Campfire")
    campfire.getCampfire = function() return { potteryChamber = {} } end
    f.testKiln = kiln
    local heat = pot:getHeatedItem()
    heat:setTemperature(25)
    pot:updateHeat(kiln)
    local rolls = 0
    f.math.random = function() rolls = rolls + 1 return 0 end

    kiln.data.ashfallExtinguishedAt = f.now
    kiln.data.isLit = false
    f.now = 1.02
    pot:updateHeat()
    suite:expect(rolls).toBe(0)
    assert(not ref.deleted)

    kiln.data.isLit = true
    heat:setTemperature(25)
    pot:updateHeat(kiln)
    ref.position.x = 30
    f.now = 1.04
    pot:updateHeat()
    suite:expect(rolls).toBe(0)
    assert(not ref.deleted)
    kiln.sceneNode = { worldTransform = { invert = function() return {}, true end } }
    f.now = 1.06
    pot:updateHeat()
    suite:expect(rolls).toBe(1)
    assert(ref.deleted and f.require("mer.ashfall.clay.PotteryBreaking").isBrokenActivator(f.last))
end)

local function nativePotteryLabels(f, cup)
    local tooltip = {}
    f.common.helper.addLabelToTooltip = function(menu, label)
        table.insert(menu, 1, label)
    end
    local e = { object = cup.item, reference = cup.reference, tooltip = tooltip }
    f.heated.onUiObjectTooltip(e)
    f.raw.onUiObjectTooltip(e)
    return tooltip
end

suite:test("The native tooltip puts dampness and the next milestone first", function()
    local f = potteryFixture(true)
    local tooltip = nativePotteryLabels(f, makeCup(f, nil, 0, 1))
    suite:expect(tooltip[1]).toBe("Damp")
    suite:expect(tooltip[2]).toBe("Decorate in ~5 h")
end)

suite:test("Leather-dry clay only offers decoration when it can be handled", function()
    local f = potteryFixture(true)
    local cup = makeCup(f, nil, 1, 0.35)
    local text = potteryTooltip(cup)
    assert(text:find("Hot") and text:find("Dry in") and not text:find("Ready to decorate"), text)
    cup:getHeatedItem():setTemperature(0.9)
    assert(potteryTooltip(cup):find("Ready to decorate"))
end)

suite:test("Rain and inventory hide drying estimates until the piece can dry", function()
    local f = potteryFixture(true)
    f.skill.current = 25
    local cup = makeCup(f, nil, 0, 1)
    f.tes3.weather = { rain = 4, thunder = 5 }
    f.tes3.getCurrentWeather = function() return { index = f.tes3.weather.rain } end
    f.common.helper.checkRefSheltered = function() return false end
    local wet = potteryTooltip(cup)
    assert(wet:find("Uncovered · Exposed to rain", 1, true) and not wet:find("Dry in") and not wet:find("Decorate in"), wet)
    local carried = f.raw:new{ item = cup.item, itemData = { data = table.deepcopy(cup.reference.data) } }
    local packed = potteryTooltip(carried)
    suite:expect(packed).toBe("Damp\nCraftsmanship: Rough (10)")
    cup.reference.cell = { isInterior = true }
    local covered = potteryTooltip(cup)
    assert(covered:find("Decorate in ~5 h") and covered:find("Covered"), covered)
    cup:getDampComponent().data.dampness = 0.1
    assert(not potteryTooltip(cup):find("Covered"))
end)

suite:test("Decorated pieces and basic bricks never prompt decoration while drying", function()
    local f = potteryFixture(true)
    local cup = makeCup(f, "slip", 0, 1)
    local brick = f.raw.createPotteryRef{ objectId = "ashfall_brick_raw_01" }
    for _, piece in ipairs({ cup, brick }) do
        for _, dampness in ipairs({ 1, 0.4 }) do
            piece:getDampComponent().data.dampness = dampness
            local text = potteryTooltip(piece)
            assert(not text:lower():find("decorate"), text)
        end
    end
end)

suite:test("Native pottery tooltips show the piece's firing stage once and preserve paused progress", function()
    local f = potteryFixture(true)
    local camp = f.require("mer.ashfall.camping.campfire.Campfire")
    camp.getStageForHeat = function(heat)
        if heat >= 25 then return camp.STAGES.glazing end
        if heat >= 15 then return camp.STAGES.firing end
    end
    local kiln = { object = { id = "kiln" }, data = { isLit = true, fuelLevel = 26 } }
    f.common.helper.getHeatFromBelow = function() return kiln end
    f.require("mer.ashfall.heat.HeatUtil").getHeat = function(source) return source.data.fuelLevel end
    local cup = makeCup(f, nil, 26)
    cup.data.firingHoursRemaining = 4
    cup.data.thermalStressAccumulated = 0.5
    local text = table.concat(nativePotteryLabels(f, cup), "\n")
    assert(text:find("Firing (4 h left)", 1, true), text)
    local _, count = text:gsub("Firing", "")
    suite:expect(count).toBe(1)
    assert(not text:find("Glaze Firing") and not text:find("heat ~") and not text:find("Stress"), text)

    f.common.helper.getHeatFromBelow = noop
    cup:getHeatedItem():setTemperature(0)
    local paused = table.concat(nativePotteryLabels(f, cup), "\n")
    assert(paused:find("Firing paused (4 h left)", 1, true), paused)
end)

suite:test("A glazed piece at ordinary firing heat identifies the missing glazing heat", function()
    local f = potteryFixture(true)
    local kiln = { object = { id = "kiln" }, data = { isLit = true, fuelLevel = 15 } }
    f.common.helper.getHeatFromBelow = function() return kiln end
    f.require("mer.ashfall.heat.HeatUtil").getHeat = function(source) return source.data.fuelLevel end
    local text = potteryTooltip(makeCup(f, "glaze", 15))
    assert(text:find("Needs glazing heat"), text)
end)

suite:test("Only Fire Glaze requires heat 25, including during a wait", function()
    for _, heat in ipairs({ 15, 25 }) do
        for _, finish in ipairs({ false, "slip", "glaze" }) do
            local f = potteryFixture(true)
            local cup = makeCup(f, finish or nil, heat)
            local fires = heat >= 25 or finish ~= "glaze"
            suite:expect(cup:canFire()).toBe(fires)
            local source = { object = { id = "fire" }, data = { isLit = true, fuelLevel = heat } }
            cup:getHeatedItem().data.lastHeatSourceSnapshot = { id = "fire", isLit = true, fuelLevel = heat, burnPerHour = 0 }
            f.now = f.now + 1
            cup:updateFiring{ heatSource = source }
            suite:expect(math.abs(cup:calculateRemainingFiringTime() - (fires and 5 or 6)) < 1e-6).toBe(true)
            suite:expect(cup:calculateDamageChance(source) > 0).toBe(fires)
        end
    end
end)

suite:test("Wet clay is safe in air and at gentle heat, with temper reducing early cracking risk", function()
    local f = potteryFixture(true)
    local wet = makeCup(f, nil, 10, 1)
    local risk = wet:calculateDamageChance()
    assert(risk > 0)
    suite:expect(makeCup(f, nil, 10, 1, true):calculateDamageChance()).toBe(risk / 2)
    suite:expect(makeCup(f, nil, 5, 1):calculateDamageChance()).toBe(0)
    suite:expect(makeCup(f, nil, 10, 0.1):calculateDamageChance()).toBe(0)
    local air = makeCup(f, nil, 0, 1)
    f.math.random = function() return 0 end
    f.now = f.now + 11
    air:updateFiring{}
    suite:expect(air:getDampness()).toBe(0)
    suite:expect(air.data.cracked == true).toBe(false)
end)

suite:test("Forced damage rolls can crack and shatter wet clay before firing starts", function()
    local f = potteryFixture(true)
    local cup = makeCup(f, "glaze", 10, 1)
    local source = { object = { id = "fire" }, data = { isLit = true, fuelLevel = 10 } }
    f.math.random = function() return 0 end
    f.tes3.animationGroup, f.tes3.animationStartFlag, f.tes3.playAnimation = {}, {}, noop
    f.now = f.now + 0.09
    cup:updateFiring{ heatSource = source }
    suite:expect(cup.data.cracked).toBe(true)
    suite:expect(cup:getFiringProgress()).toBe(0)
    local intact = cup.reference
    f.now = f.now + 0.09
    cup:updateFiring{ heatSource = source }
    suite:expect(intact.deleted).toBe(true)
    suite:expect(cup.reference).toBe(nil)
    suite:expect(f.require("mer.ashfall.clay.PotteryBreaking").isBrokenActivator(f.last)).toBe(true)
    suite:expect(#f.xp).toBe(0)
end)

suite:test("Frequent updates, short waits and one wait agree through drying, firing and burnout", function()
    local function simulate(step)
        local f = potteryFixture(true)
        local cup = makeCup(f, "glaze", 0, 1)
        local source = { object = { id = "kiln" }, data = { isLit = true, fuelLevel = 36 } }
        local t = 0
        cup:updateFiring{ heatSource = source }
        local function advanceTo(target)
            while t < target do
                t = math.min(target, t + step)
                f.now = 1 + t
                source.data.isLit, source.data.fuelLevel = t < 36, math.max(36 - t, 0)
                if cup.reference then
                    cup:updateFiring{ heatSource = source }
                else
                    f.fired:new{ reference = f.last }:updateHeat(source)
                end
            end
        end
        if step < 40 then
            advanceTo(1)
            assert(math.abs(cup:getDampness() - 0.2) < 1e-6)
            assert(cup.data.thermalStressAccumulated > 0)
            advanceTo(4)
            assert(math.abs(cup:calculateRemainingFiringTime() - 2.6) < 0.1)
        end
        advanceTo(40)
        suite:expect(#f.xp).toBe(1)
        suite:expect(f.last.data.Ashfall_FiredPottery.decorationId).toBe("glaze")
        suite:expect(f.last.data.Ashfall_HeatedItem.currentTemperature).toBe(0)
    end
    simulate(0.01)
    simulate(1)
    simulate(40)
end)

suite:test("The first crack chooses once from the vessel size pool while legacy cracks retain their old decal", function()
    local f = potteryFixture()
    local registry = f.require("mer.ashfall.clay.PotteryRecipe")
    local breaking = f.require("mer.ashfall.clay.PotteryBreaking")
    local applied = {}
    f.require("mer.ashfall.clay.Visuals.PotteryDecals").get = function(id)
        return { id = id, applyDecal = function() applied[#applied + 1] = id end }
    end
    local index = 2
    local rolls = 0
    local poolSize = 5
    f.math.random = function(count)
        rolls = rolls + 1
        assert(count == poolSize)
        return index
    end
    local cup = { baseObject = { id = "ashfall_raw_cup_01" }, sceneNode = {} }
    local cupData = {}
    breaking.crackPottery(cup, cupData)
    assert(cupData.cracked and cupData.crackVariant == "crack-branch")
    breaking.crackPottery(cup, cupData)
    breaking.setDecals(cup, table.deepcopy(cupData))
    assert(rolls == 1 and table.concat(applied, ",") == "crack-branch,crack-branch")
    local legacy = { cracked = true }
    breaking.setDecals(cup, legacy)
    assert(applied[#applied] == "cracks" and not legacy.crackVariant and rolls == 1)
    local amphora = { baseObject = { id = "ashfall_amphora_clay_01" }, sceneNode = {} }
    local largeRecipe = registry.getRecipeByFiredItemId(amphora.baseObject.id)
    assert(largeRecipe.largeCracks)
    local amphoraData = {}
    poolSize = 4
    breaking.crackPottery(amphora, amphoraData)
    assert(rolls == 2 and amphoraData.crackVariant == "crack-wide-split")

    local crackMaps = {}
    for _, decal in ipairs(f.require("mer.ashfall.clay.config").potteryDecals) do
        crackMaps[decal.id] = decal
    end
    local function checkVariants(reference, size, firstIndex, ids)
        poolSize = size
        for i, id in ipairs(ids) do
            index = firstIndex + i - 1
            local decal = assert(crackMaps[id])
            assert(decal.uvIndex == 1 and decal.texturePath:sub(-#id-4) == id .. ".dds")
            local before = rolls
            local piece = {}
            breaking.crackPottery(reference, piece)
            assert(piece.cracked and piece.crackVariant == id)
            index = 1
            breaking.crackPottery(reference, piece)
            breaking.setDecals(reference, table.deepcopy(piece))
            assert(rolls == before + 1 and piece.crackVariant == id and applied[#applied] == id)
        end
    end
    checkVariants(cup, 5, 4, { "crack-crossgrain", "crack-fork" })
    checkVariants(amphora, 4, 3, { "crack-wide-rimfall", "crack-wide-shear" })
end)

suite:test("Crack decals use the recipe density without changing the saved variant", function()
    local f = potteryFixture()
    f.modules["mer.ashfall.clay.Visuals.PotteryDecals"] = nil
    f.niSourceTexture = { createFromPath = function(path) return { fileName = path } end }
    local decals = f.require("mer.ashfall.clay.Visuals.PotteryDecals")
    local config = f.require("mer.ashfall.clay.config")
    local recipes = {}
    for _, recipe in ipairs(config.potteryRecipes) do
        recipes[recipe.id] = recipe
    end
    for _, data in ipairs(config.potteryDecals) do
        decals.register(data)
    end

    local expected = {
        { "ashfall_raw_cup_01", "crack-branch", "crack-coarse-2" },
        { "ashfall_raw_cup_hand", nil, "crack-coarse-1" },
        { "ashfall_raw_gob_01", "crack-rim", "crack-coarse-1" },
        { "ashfall_oillamp_raw_01", "crack-branch", "crack-coarse-2" },
        { "ashfall_raw_jug_01", "crack-wide-branch", "crack-fine-2" },
        { "ashfall_amphora_raw_01", "crack-wide-split", "crack-dense-1" },
        { "ashfall_planter_raw_01", "crack-branch", "crack-fine-2" },
        { "ashfall_raw_plate_01", "crack-branch", "crack-branch" },
        { "ashfall_teapot_raw_01", "crack-wide-branch", "crack-wide-branch" },
    }
    for _, row in ipairs(expected) do
        local recipe = assert(recipes[row[1]])
        local decal = assert(decals.getCrackDecal(row[2], recipe))
        suite:expect(decal.id).toBe(row[3])
        suite:expect(decal.uvIndex).toBe(1)
    end
end)

suite:test("Saved temper is restored under the finish on pottery and on loose clay", function()
    local f = potteryFixture(true)
    local manager, layers = nil, {}
    f.cf.ReferenceManager.new = function(_, params) manager = params end
    f.temper.initialise()
    f.require("mer.ashfall.clay.Visuals.PotteryDecals").get = function(id)
        return { applyDecal = function() table.insert(layers, id) end }
    end
    local cup = makeCup(f, "slip", 0)
    cup.reference.sceneNode = {}
    cup.reference.data.Ashfall_Temper = { ashfallTemper = true }
    assert(not manager:requirements(cup.reference))
    cup:updateVisuals()
    suite:expect(table.concat(layers, ",")).toBe("temper,raw_slip")
    local clay = f.tes3.createReference{ object = "ashfall_raw_clay_01" }
    assert(manager:requirements(clay))
    layers = {}
    manager:onActivated(clay)
    assert(#layers == 0)
    clay.data.Ashfall_Temper = { ashfallTemper = true }
    manager:onActivated(clay)
    suite:expect(table.concat(layers, ",")).toBe("temper")
end)

suite:test("A placed cracked cup layers its saved fracture over the finish and preserves it on shards", function()
    local f = potteryFixture(true)
    local breaking = f.require("mer.ashfall.clay.PotteryBreaking")
    local layers = {}
    f.require("mer.ashfall.clay.Visuals.PotteryDecals").get = function(id)
        return { id = id, applyDecal = function() table.insert(layers, id) end }
    end
    local cup = makeCup(f, "slip", 0)
    cup.data.cracked, cup.data.crackVariant, cup.reference.sceneNode = true, "crack-rim", {}
    cup:updateVisuals()
    suite:expect(table.concat(layers, ",")).toBe("raw_slip,crack-rim")
    cup:completeFiring()
    local ref = f.last
    ref.sceneNode = {}
    layers = {}
    f.fired:new{ reference = ref }:setDecals()
    suite:expect(table.concat(layers, ",")).toBe("fired_slip,crack-rim")
    f.tes3.animationGroup, f.tes3.animationStartFlag, f.tes3.playAnimation = {}, {}, noop
    breaking.onHit(ref)
    assert(ref.deleted and breaking.isBrokenActivator(f.last))
    layers = {}
    breaking.onBrokenReferenceActivated{ reference = f.last }
    assert(#layers == 0)
    f.last.itemData = { data = table.deepcopy(f.last.data) }
    breaking.onBrokenReferenceActivated{ reference = f.last }
    suite:expect(table.concat(layers, ",")).toBe("fired_slip,crack-rim")
    local count = 0
    f.tes3.addItem = function(e) count = count + e.count end
    f.timer.delayOneFrame = function(callback) f.timer.start{ callback = callback } end
    breaking.onActivateBroken{ target = f.last }
    breaking.onActivateBroken{ target = f.last }
    f.timer.drain()
    suite:expect(count).toBe(4)
    suite:expect(f.last.deleted).toBe(true)
end)

suite:test("Heat forecasts show a single rounded-down duration without rest advice", function()
    local window = potteryFixture().require("mer.ashfall.clay.PotteryTooltips").heatWindow
    suite:expect(window("Glazing", 8.2)).toBe("Glazing heat ~8 h 12 min")
    suite:expect(window("Firing", 8.01)).toBe("Firing heat ~8 h")
    suite:expect(window("Glazing", 0.8)).toBe("Glazing heat ~48 min")
    suite:expect(window("Glazing", 0.01)).toBe("Glazing heat <1 min")
    suite:expect(window("Firing", math.huge)).toBe("Steady firing heat")
end)

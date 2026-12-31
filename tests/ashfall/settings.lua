-- Exercise the registered MWSE callbacks through the shared isolated module loader.
return function(suite, ashfallLoader, makeLogger)
    local function noop() end
    local function events()
        local handlers = {}
        return {
            register = function(id, fn)
                handlers[id] = handlers[id] or {}
                table.insert(handlers[id], fn)
            end,
            trigger = function(id, args)
                for _, fn in ipairs(handlers[id] or {}) do fn(args) end
            end,
        }
    end

    suite:test("See-Through Tents affects both canvases without changing shelter", function()
        local function canvas()
            return { children = { { name = "ON" }, { name = "OFF" } } }
        end
        local base, cover = canvas(), canvas()
        local root = {}
        function root:getObjectByName(name)
            local node = ({ TENT = base, ATTACH_COVER = cover })[name]
            return { getObjectByName = function(_, key) return key == "SWITCH_CANVAS" and node end }
        end
        local tent = {
            sceneNode = root, object = { id = "tent" }, supportsLuaData = true,
            valid = function() return true end, data = { ashfall_playerInTent = true },
        }
        local event, tick, inside = events(), nil, true
        local config = { seeThroughTents = false }
        local common = { createLogger = makeLogger, data = {}, helper = {
            checkRefSheltered = function() return inside, inside and tent or nil end,
        } }
        local load = ashfallLoader({
            event = event, tes3 = { event = { loaded = "loaded" } },
            timer = { start = function(e) tick = e.callback end },
        }, {
            config = { config = config }, ["common.common"] = common,
            ["items.tents.tentConfig"] = { tentActivetoMiscMap = { tent = "packed" }, tempMultis = { canvas = 0.75 } },
            ["items.tents.trinkets.trinketController"] = {}, ["items.tents.lanternController"] = {},
            temperatureController = { registerBaseTempMultiplier = noop }, CraftingFramework = {},
        })
        load("items.tents.tentController")
        local function check(index)
            suite:expect(base.switchIndex).toBe(index)
            suite:expect(cover.switchIndex).toBe(index)
        end
        event.trigger("referenceActivated", { reference = tent })
        check(0)
        tent.data.tentCover = "canvas"
        event.trigger("loaded")
        tick()
        check(0)
        suite:expect(common.data.insideTent).toBe(true)
        suite:expect(common.data.tentTempMulti).toBe(0.75)
        config.seeThroughTents = true
        tick()
        check(1)
        inside = false
        tick()
        check(0)
    end)

    suite:test("Tent sleep checks current shelter and blocks spawns without claiming the rest event", function()
        local event = events()
        local currentTent, shelterChecks
        shelterChecks = 0
        local player = { cell = {} }
        local tes = { player = player, event = { loaded = "loaded" } }
        local data = { insideTent = false }
        local common = { createLogger = makeLogger, data = data, helper = {
            getInTent = function() return data.insideTent or data.insideCoveredBedroll end,
            checkRefSheltered = function(ref)
                assert(ref == player)
                shelterChecks = shelterChecks + 1
                return true, currentTent
            end,
        } }
        local load = ashfallLoader({ event = event, tes3 = tes }, {
            config = { config = {} }, ["common.common"] = common,
            ["items.tents.tentConfig"] = {},
            ["items.tents.trinkets.trinketController"] = {}, ["items.tents.lanternController"] = {},
            temperatureController = { registerBaseTempMultiplier = noop }, CraftingFramework = {},
        })
        load("items.tents.tentController")
        local function rest(resting, count)
            local payload = { resting = resting, waiting = not resting, count = count }
            event.trigger("calcRestInterrupt", payload)
            return payload
        end

        currentTent = { valid = function() return true end }
        local restInTent = rest(true, 2)
        assert(restInTent.block and restInTent.count == 0 and not restInTent.claim)
        assert(rest(false, 2).count == 2 and shelterChecks == 1)
        currentTent = { valid = function() return false end }
        assert(not rest(true, 2).block)
        currentTent, data.insideTent = nil, true
        assert(rest(true, 2).count == 2, "An old tent flag cannot protect sleep outside its tent")
        data.insideCoveredBedroll = true
        assert(rest(true, 2).block)
        data.insideCoveredBedroll = false

        local extensionCalls = 0
        event.register("calcRestInterrupt", function(e)
            extensionCalls = extensionCalls + 1
            e.count, e.hour = 1, 3
        end)
        currentTent = { valid = function() return true end }
        local addedByExtension = rest(true, 0)
        assert(addedByExtension.block and extensionCalls == 1 and addedByExtension.hour == 3)
        tes.player = nil
        assert(not rest(true, 0).block and shelterChecks == 5)
    end)

    suite:test("Placed bedroll sleep checks the selected bedroll and clears the rest source", function()
        local event = events()
        local exterior = {}
        local player = { cell = exterior, position = 20 }
        local bedroll = { object = { id = "bedroll", name = "Bedroll" }, cell = exterior, position = 10 }
        local tent = { valid = function() return true end }
        local menu, hasRestMenu, allowOpen, blockMenu
        allowOpen = true
        local common = { createLogger = makeLogger, data = {}, helper = {
            getRefUnderwater = noop,
            checkRefSheltered = function(ref) return ref.position == 10, ref.position == 10 and tent or nil end,
        } }
        local load = ashfallLoader({
            event = event,
            json = { encode = noop },
            timer = { delayOneFrame = noop, start = noop },
            tes3ui = {
                menuMode = noop,
                showMessageMenu = function(spec) menu = spec end,
                findMenu = function() return hasRestMenu end,
            },
            tes3 = {
                player = player, event = { loaded = "loaded" },
                canRest = function() return true end,
                makeSafeObjectHandle = function(ref)
                    assert(ref == bedroll, "Only the bedroll reference may become a rest handle")
                    return {
                        valid = function() return not ref.deleted end,
                        getObject = function() return ref end,
                    }
                end,
                showRestMenu = function()
                    if not allowOpen then return false end
                    event.trigger("uiShowRestMenu", { scripted = true })
                    if not blockMenu then hasRestMenu = {} end
                    return true
                end,
            },
        }, {
            ["common.common"] = common, config = { config = {} },
            ["items.bedroll.config"] = { beds = { bedroll = {} } },
            ["animation.animationController"] = {},
            ["items.tents.tentConfig"] = { tentMiscToActiveMap = {}, tentActivetoMiscMap = {} },
            ["items.tents.trinkets.trinketController"] = {}, ["items.tents.lanternController"] = {},
            temperatureController = { registerBaseTempMultiplier = noop }, CraftingFramework = {},
        })
        load("items.bedroll.init")
        load("items.tents.tentController")
        local function activateBedroll()
            event.trigger("activate", { activator = player, target = bedroll })
            menu.buttons[1].callback(menu.callbackParams)
        end
        local function rest(wait)
            local payload = { resting = not wait, waiting = wait, count = 2 }
            event.trigger("calcRestInterrupt", payload)
            return payload.block == true
        end

        activateBedroll()
        assert(rest(), "The selected bedroll is inside even when the player is outside")
        assert(not rest(), "A later ground rest cannot reuse the occupied bedroll")
        player.position, bedroll.position = 10, 20
        activateBedroll()
        assert(not rest(), "The selected bedroll is outside even when the player is inside")
        assert(rest())

        player.position, bedroll.position = 20, 10
        activateBedroll()
        event.trigger("menuExit")
        assert(not rest(), "Closing the menu clears the selected bedroll")
        activateBedroll()
        event.trigger("uiShowRestMenu", { scripted = true })
        assert(not rest(), "Opening an unrelated bed's rest menu clears the selected bedroll")
        activateBedroll()
        event.trigger("loaded")
        assert(not rest(), "Loading cannot retain the selected bedroll")
        activateBedroll()
        assert(not rest(true) and not rest(), "Waiting consumes the selected bedroll context without protection")
        allowOpen = false
        activateBedroll()
        assert(not rest(), "A failed menu open cannot keep the selected bedroll")
        allowOpen = true
        blockMenu = true
        activateBedroll()
        assert(not rest(), "A blocked native menu must not reuse the preceding menu")
        blockMenu = false
        event.trigger("Ashfall:RestMenu", { reference = bedroll })
        assert(rest(), "The public rest event passes its selected bedroll")
        event.trigger("Ashfall:RestMenu", {})
        assert(not rest(), "A public rest event without a reference uses the player")
        player.position = 10
        activateBedroll()
        bedroll.deleted = true
        assert(not rest(), "An invalid selected bedroll does not fall back to the player for that attempt")
    end)

    for i, name in ipairs({ "Default", "Vanilla", "Disable Ashfall" }) do
        suite:test(name .. " startup preset sets blight and environmental sickness", function()
            local event, menu, saved = events(), nil, false
            local enabled = i ~= 3
            local config = {
                doIntro = true, enableBlight = not enabled, enableEnvironmentSickness = not enabled,
                save = function() saved = true end,
            }
            local load = ashfallLoader({
                event = event,
                tes3ui = { showMessageMenu = function(e) menu = e end },
                tes3 = {
                    findGlobal = function() return { value = -1 } end,
                    player = { object = { inventory = {} } }, iterate = function() return noop end,
                    messageBox = noop, setGlobal = noop,
                },
            }, {
                config = { config = config }, ["config.overrides"] = {},
                ["common.common"] = { createLogger = makeLogger, defaultValues = { manualTimeScale = 20 } },
            })
            load("intro")
            event.trigger("Ashfall:dataLoaded")
            menu.buttons[i].callback()
            if enabled then menu.buttons[1].callback() end
            suite:expect(saved).toBe(true)
            suite:expect(config.enableHunger).toBe(enabled)
            suite:expect(config.enableSickness).toBe(enabled)
            suite:expect(config.enableBlight).toBe(enabled)
            suite:expect(config.enableEnvironmentSickness).toBe(enabled)
            suite:expect(config.enableBlightness == nil).toBe(true)
        end)
    end

    local function fadeFixture()
        local event, timers, data = events(), {}, {}
        local mobile = { health = { current = 40 } }
        function mobile:applyHealthDamage(amount) self.health.current = self.health.current - amount end
        local config = { enableThirst = true, needsCanKill = true }
        local common = { data = data, createLogger = makeLogger, staticConfigs = { conditionConfig = {
            thirst = { max = 100, getValue = function() return 100 end },
        } } }
        local load = ashfallLoader({
            event = event, include = noop, tes3ui = { registerID = noop }, tes3matrix33 = { new = noop },
            timer = { real = "real", start = function(spec) table.insert(timers, spec.callback) end },
            tes3 = {
                player = { data = { Ashfall = data } }, mobilePlayer = mobile,
                menuMode = function() return false end, messageBox = noop, fadeOut = noop,
                fadeIn = noop, runLegacyScript = noop,
            },
        }, {
            ["common.common"] = common, config = { config = config }, ["config.staticConfigs"] = common.staticConfigs,
            ["referenceController"] = {}, ["items.tents.tentConfig"] = {}, ["common.tooltip"] = {},
            CraftingFramework = { ReferenceManager = { new = noop }, CarryableContainer = {} },
            ["logging.logger"] = { new = makeLogger },
        })
        common.helper = load("common.helperFunctions")
        load("needs.extremeEffects")
        event.trigger("loaded")
        common.helper.fadeTimeOut(0.2, 3, noop)
        return event, timers, mobile
    end

    suite:test("Lethal thirst pauses during a forced fade and resumes afterwards", function()
        local _, timers, mobile = fadeFixture()
        suite:expect(mobile.controlsDisabled).toBe(true)
        timers[1]() -- Thirst timer fires during the fade.
        suite:expect(mobile.health.current).toBe(40)
        timers[3]() -- Start fade in.
        timers[4]() -- Restore control.
        suite:expect(mobile.controlsDisabled).toBe(false)
        timers[1]()
        suite:expect(mobile.health.current).toBe(36)
    end)

    suite:test("Loading a save captured mid-fade clears stale protection", function()
        local event, timers, mobile = fadeFixture()
        for i = #timers, 1, -1 do timers[i] = nil end
        event.trigger("loaded")
        suite:expect(mobile.controlsDisabled).toBe(false)
        timers[1]()
        suite:expect(mobile.health.current).toBe(36)
    end)
end

local common = require("mer.ashfall.common.common")
local logger = common.createLogger("sleepController")
local config = require("mer.ashfall.config").config
local needsUI = require("mer.ashfall.needs.needsUI")
local animationController = require("mer.ashfall.animation.animationController")
local this = {}
local statsEffect = require("mer.ashfall.needs.statsEffect")

local interruptText = ""
local isUsingBed
local mustWait
local werewolfSleepMulti = 0.6

local temperatureController = require("mer.ashfall.temperatureController")
--temperatureController.registerInternalHeatSource({ id = "bedTemp", coldOnly = true })
temperatureController.registerBaseTempMultiplier{ id = "bedTempMulti"}
temperatureController.registerExternalHeatSource{ id = "bedWarmth" }


local conditionConfig = common.staticConfigs.conditionConfig
local coldRestLimit = conditionConfig.temp.states.veryCold.min
local hotRestLimit = conditionConfig.temp.states.veryHot.max
local hunger = conditionConfig.hunger
local thirst = conditionConfig.thirst
local tiredness = conditionConfig.tiredness


local function setBedTemp(e)
    common.data.usingBed = e.isUsingBed
    logger:debug("===========================Checking Bed Temp: %s", common.data.usingBed)
    local bedData = common.data.currentBedData
    if e.isUsingBed and bedData then
        logger:debug("Setting bedTempMulti: %s", bedData.tempMulti)
        common.data.bedTempMulti = bedData.tempMulti
        logger:debug("Setting bedWarmth: %s", bedData.warmth)
        common.data.bedWarmth = bedData.warmth
    else
        logger:debug("Not using a bed, setting default")
        common.data.bedTempMulti = 1.0
        common.data.bedWarmth = 0
    end
end
event.register("Ashfall:SetBedTemp", setBedTemp)


local function hideSleepItems(restMenu)
    local hiddenList = {}
    hiddenList.scrollbar = restMenu:findChild( tes3ui.registerID("MenuRestWait_scrollbar") )
    hiddenList.hourText = restMenu:findChild( tes3ui.registerID("MenuRestWait_hour_text") )
    hiddenList.hourActualText = hiddenList.hourText.parent.children[2]
    hiddenList.untilHealed = restMenu:findChild( tes3ui.registerID("MenuRestWait_untilhealed_button") )
    hiddenList.wait = restMenu:findChild( tes3ui.registerID("MenuRestWait_wait_button") )
    hiddenList.rest = restMenu:findChild( tes3ui.registerID("MenuRestWait_rest_button") )

    for _, element in pairs(hiddenList) do
        element.visible = false
    end
end

--Prevent Resting, enable Wait button
local function forceWait(restMenu)
    restMenu:findChild( tes3ui.registerID("MenuRestWait_wait_button") ).visible = true
    restMenu:findChild( tes3ui.registerID("MenuRestWait_untilhealed_button") ).visible = false
    restMenu:findChild( tes3ui.registerID("MenuRestWait_rest_button") ).visible = false
end
local function checkStatsMax()
    local maxHealth = statsEffect.getMaxStat("health")
    local maxMagicka = statsEffect.getMaxStat("magicka")
    local maxFatigue = statsEffect.getMaxStat("fatigue")
    local statsMaxed = tes3.mobilePlayer.health.current >= maxHealth
                   and tes3.mobilePlayer.magicka.current >= maxMagicka
                   and tes3.mobilePlayer.fatigue.current >= maxFatigue

    return statsMaxed
end


---@param e uiShowRestMenuEventData
local function setRestValues(e)
    if not common.data then return end
    --scripted means the player has activated a bed or bedroll
    isUsingBed = e.scripted
    mustWait = not e.allowRest
    --Set interrupt text
    local tempLimit = common.data.tempLimit
    local tempText = ( tempLimit < 0 ) and "cold" or "hot"
    local restText = ( e.allowRest ) and "rest" or "wait"

    interruptText = string.format("It is too %s to %s, you must find shelter!", tempText, restText)
    event.trigger("Ashfall:CheckForShelter")
    event.trigger("Ashfall:UpdateHUD")
    event.trigger("Ashfall:UpdateNeedsUI")
end
event.register("uiShowRestMenu", setRestValues )

--Prevent tiredness if env is too cold/hot
--We do this by tapping into the Rest Menu,
--replacing the text and removing rest/wait buttons
local function activateRestMenu (e)
    logger:debug("activateRestMenu")
    if not common.data then return end

    if isUsingBed then
        --manually update tempLimit so you can see what it will be with the bedTemp added
        --common.data.tempLimit = common.data.tempLimit + bedWarmth
        event.trigger("Ashfall:updateTemperature", { source = "activateRestMenu"})
        logger:debug("Is Scripted: adding warmth")
    end

    local tempLimit = common.data.tempLimit
    local restMenu = e.element
    local labelText = restMenu:findChild( tes3ui.registerID("MenuRestWait_label_text") )

    --Prevent rest if not using a bed
    local doForceWait = isUsingBed ~= true
        and common.helper.getInside(tes3.player) ~= true
        and config.canRestOnGround ~= true
    if doForceWait then
        forceWait(restMenu)
        labelText.text = "You must find a bed or go indoors to rest."
    end

    local waiting = mustWait or doForceWait
    local action = waiting and "wait" or "rest"
    if ( tempLimit < coldRestLimit ) or ( tempLimit > hotRestLimit ) then
        labelText.text = string.format("It is too %s to %s, you must find shelter!",
            ( tempLimit < 0 and "cold" or "hot"), action
        )
        hideSleepItems(restMenu)
    elseif hunger:getValue() > hunger.states.starving.min then
        labelText.text = string.format("You are too hungry to %s.", action)
        hideSleepItems(restMenu)
    elseif thirst:getValue() > thirst.states.dehydrated.min then
        labelText.text = string.format("You are too thirsty to %s.", action)
        hideSleepItems(restMenu)
    elseif waiting and tiredness:getValue() >= tiredness.states.exhausted.min then
        labelText.text = "You are too tired to wait, you must find a bed."
        hideSleepItems(restMenu)
    end

    local restUntilHealedButton = e.element:findChild( tes3ui.registerID("MenuRestWait_untilhealed_button") )
    --Hide "Rest until healed" button if health is not lower than max
    if checkStatsMax() then
        restUntilHealedButton.visible = false
    end

    restUntilHealedButton:registerBefore("mouseClick", function()
        logger:debug("Resting until healed = true")
        common.data.restingUntilHealed = true
    end)

    needsUI.addNeedsBlockToMenu(e, "tiredness")
    restMenu:updateLayout()

end
event.register("uiActivated", activateRestMenu, { filter = "MenuRestWait" })


--[[
    Per-rest tiredness model for the VANILLA wait/rest mechanic (kept separate from
    the Ashfall cushion mechanic, which is handled in calculate()).
    calcRestInterrupt fires once when a rest/wait starts -> capture absolute game-hours.
    menuExit is the discrete end-of-rest signal -> the elapsed-hours delta is the real
    time slept (partial if the rest was interrupted). Recovery is applied once from
    that delta instead of accumulating every frame.
]]
local function getHoursPassedAbs()
    local wc = tes3.worldController
    return (wc.daysPassed.value * 24) + wc.hour.value
end
local restPending = false
local restStartHours, restWasResting

function this.hasPendingVanillaRest()
    return restPending
end

local function tirednessGain(hours, rate)
    local raceMulti = tes3.mobilePlayer.werewolf and werewolfSleepMulti or 1
    return hours * (rate / 10) * (common.data.hackloTeaEffect or 1) * raceMulti
end

-- Simulation is paused in the wait menu. Predict the threshold using elapsed
-- game time, leaving all actual need changes to the single menuExit update.
local function checkWaitExhaustion()
    if not tes3.mobilePlayer or not tes3.mobilePlayer.waiting or not tiredness:isActive() then return end
    if common.data.blockNeeds or common.data.blockSleepLoss then return end
    local elapsed = getHoursPassedAbs() - restStartHours
    if elapsed <= 0 then return end
    local gain = tirednessGain(elapsed, config.loseSleepWaiting)
    if tiredness:getValue() + gain >= tiredness.states.exhausted.min then
        tes3.wakeUp()
    end
end

local function clearPendingRest()
    if restPending and not restWasResting then
        event.unregister("enterFrame", checkWaitExhaustion)
    end
    restPending = false
end
event.register("loaded", clearPendingRest)

local function onRestStart(e)
    clearPendingRest()
    restPending = true
    restStartHours = getHoursPassedAbs()
    restWasResting = e.resting
    if not restWasResting then
        event.register("enterFrame", checkWaitExhaustion)
    end
end
event.register("calcRestInterrupt", onRestStart)

-- Apply the vanilla rest/wait tiredness change ONCE, from the actual hours elapsed.
-- rate*hours is equivalent to the old per-frame rate*scriptInterval accumulation.
local function applyRestTiredness(hours, isResting)
    if hours <= 0 then return end
    if not tiredness:isActive() then return end
    if common.data.blockNeeds or common.data.blockSleepLoss then return end

    local currentTiredness   = tiredness:getValue()
    local tramaRootTeaEffect = common.data.tramaRootTeaEffect or 1   --speeds recovery

    if isResting then
        if isUsingBed then  --bed/bedroll: faster recovery
            currentTiredness = currentTiredness - ( hours * (config.gainSleepBed / 10) * tramaRootTeaEffect )
        elseif currentTiredness > tiredness.states.rested.min then
            -- Ground/indoors recovery stops at "Rested".
            local newTiredness = currentTiredness - ( hours * (config.gainSleepRate / 10) * tramaRootTeaEffect )
            currentTiredness = math.max(newTiredness, tiredness.states.rested.min)
        end
    elseif currentTiredness < tiredness.states.exhausted.min then
        -- A single game-hour step can overshoot the exhaustion threshold.
        currentTiredness = currentTiredness + tirednessGain(hours, config.loseSleepWaiting)
        if currentTiredness >= tiredness.states.exhausted.min then
            currentTiredness = tiredness.states.exhausted.min
            tes3.messageBox({ message = "You are exhausted.", buttons = { "Okay" } })
        end
    end
    tiredness:setValue(math.clamp(currentTiredness, 0, 100))
end

--Apply tiredness for the completed vanilla rest/wait, using the measured delta, then
--let the other needs (hunger/thirst/sickness) apply their own share of the elapsed
--hours. The survival stack no longer ticks during the menu-mode rest, so this event
--is the single point where the rest's hours are accounted for.
local function onRestFinished()
    if not restPending then return end
    clearPendingRest()
    local delta = getHoursPassedAbs() - restStartHours
    applyRestTiredness(delta, restWasResting)
    event.trigger("Ashfall:RestFinished", { hours = delta, isResting = restWasResting })
end
event.register("menuExit", onRestFinished)


--Wake up if sleeping and ENVIRONMENT is too cold/hot
local clock = os.clock
local function wait(n)  -- seconds
    local t0 = clock()
    while clock() - t0 <= n do end
end

local function wakeUp()
    tes3.wakeUp()
    animationController.cancel()
    event.trigger("Ashfall:WakeUp")
end




local function checkInterruptSleep()
    if common.helper.getIsSleeping() or common.helper.getIsWaiting() then
        --wait(interval * 0.10)

        local tempLimit = common.data.tempLimit
        --Temperature
        if tempLimit < coldRestLimit or tempLimit > hotRestLimit then
            wakeUp()
            tes3.messageBox({ message = interruptText, buttons = { "Okay" } })
        end
        --Needs
        if hunger:getValue() >= hunger.states.starving.min - 1 then
            --Cap the hunger loss
            hunger:setValue(hunger.states.starving.min)
            --Wake PC
            wakeUp()
            --Message PC
            tes3.messageBox({ message = "You are starving.", buttons = { "Okay" } })
        elseif thirst:getValue() > thirst.states.dehydrated.min - 1  then
            --Cap the thirst loss
            wakeUp()
            --Wake PC
            thirst:setValue(thirst.states.dehydrated.min)
            --Message PC
            tes3.messageBox({ message = "You are dehydrated.", buttons = { "Okay" } })
        elseif (tiredness:getValue() > tiredness.states.exhausted.min - 1) and common.helper.getIsWaiting() then
            --Cap the tiredness loss
            tiredness:setValue(tiredness.states.exhausted.min)
            --Rouse PC
            wakeUp()
            --Message PC
            tes3.messageBox({ message = "You are exhausted.", buttons = { "Okay" } })
        end

        if tes3.mobilePlayer.sleeping and isUsingBed then
            if not common.data.usingBed then
                logger:debug("setting inBed to true")
                event.trigger("Ashfall:SetBedTemp", { isUsingBed = true})
            end
        end

        --resting until healed, wake up if health/magicka/fatigue are at their needs max
        if common.data.restingUntilHealed then
            if checkStatsMax() then
                wakeUp()
            end
        end

    else
        common.data.restingUntilHealed = nil
        --Reset the bedTemp when player wakes up
        if common.data.usingBed then
            logger:debug("setting inBed to false")
            event.trigger("Ashfall:SetBedTemp", { isUsingBed = false})
        end
     end
end


function this.calculate(scriptInterval, forceUpdate)

    checkInterruptSleep()

    if scriptInterval == 0 and not forceUpdate then return end
    if not tiredness:isActive() then
        logger:trace("tiredness is not active")
        tiredness:setValue(0)
        return
    end
    if common.data.blockNeeds == true then
        logger:trace("blockNeeds is true")
        return
    end
    if common.data.blockSleepLoss == true then
        logger:trace("blockSleepLoss is true")
        return
    end


    local currentTiredness = tiredness:getValue()
    local gainSleepRate = config.gainSleepRate / 10
    local gainSleepBed = config.gainSleepBed / 10

    --speeds up tiredness recovery while sleeping
    local tramaRootTeaEffect = common.data.tramaRootTeaEffect or 1

    --If player is traveling, return if tiredness is below rested
    if common.helper.getIsTraveling() then
        if currentTiredness < tiredness.states.rested.min then
            logger:trace("Player is traveling, returning")
            return
        end
    end

    --Vanilla rest/wait is now applied per-rest (calcRestInterrupt + menuExit).
    --calculate() handles ONLY the Ashfall cushion mechanic, traveling, and normal time.
    if common.data.isSleeping then
        logger:trace("Cushion lay-down")
        local usingBed = common.data.usingBed or common.data.isSleeping or false
        if usingBed then
            currentTiredness = currentTiredness - ( scriptInterval * gainSleepBed * tramaRootTeaEffect )
        else
            --Not using bed, gain tiredness slower and can't get below "Rested"
            local newTiredness = currentTiredness - ( scriptInterval * gainSleepRate * tramaRootTeaEffect )
            if newTiredness > tiredness.states.rested.min then
                currentTiredness = newTiredness
            end
        end
    --TODO: traveling isn't working for some reason
    elseif common.data.playerIsTraveling  then
        logger:trace("Player is traveling, getting some rest but can't get below 'Rested'")
        --Traveling: getting some rest but can't get below "Rested"
        if currentTiredness > tiredness.states.rested.min then
            currentTiredness = currentTiredness - ( scriptInterval * gainSleepRate )
        end
    --Normal time
    else
        currentTiredness = currentTiredness + tirednessGain(scriptInterval, config.loseSleepRate)
    end
    currentTiredness = math.clamp(currentTiredness, 0, 100)
    tiredness:setValue(currentTiredness)
end

--[[
    Detect when the player is traveling and set a custom flag
]]
local function travelingLength(e)
    timer.delayOneFrame(function()
        logger:debug("Travel is ending, setting playerIsTraveling to false")
        common.data.playerIsTraveling = false
    end)
    logger:debug("Calculating travel price, setting playerIsTraveling to true")
    common.data.playerIsTraveling = true
end

event.register("calcTravelPrice", travelingLength)



return this

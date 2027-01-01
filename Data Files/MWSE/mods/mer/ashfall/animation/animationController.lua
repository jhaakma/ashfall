local helper = require("mer.ashfall.common.helperFunctions")
local common = require("mer.ashfall.common.common")
local sitting = require("mer.ashfall.animation.sitting")
local logger = common.createLogger("animationController")
local this = {}

local data
local animConfig = {
    sitSlave = {
        mesh = "ashfall\\anim\\SlaveSitting.nif",
        group = tes3.animationGroup.idle9
    },
    sitForward = {
        mesh = "ashfall\\anim\\VA_sitting.nif",
        group = tes3.animationGroup.idle5
    },
    sitCrossed = {
        mesh = "ashfall\\anim\\VA_sitting.nif",
        group = tes3.animationGroup.idle4
    },
    laySide = {
        mesh = "ashfall\\anim\\VA_sitting.nif",
        group = tes3.animationGroup.idle8,
    },
    layBack = {
        mesh = "ashfall\\anim\\VA_sitting.nif",
        group = tes3.animationGroup.idle9,
    },
    layHammock = {
        mesh = "ashfall\\anim\\hammock.nif",
        group = tes3.animationGroup.idle9
    }
}

function this.getLocation(ref)
    local sleepingPositionNode = ref.sceneNode:getObjectByName("SleepingPosition")
    if not sleepingPositionNode then
        return {
            position = ref.position:copy(),
            orientation = ref.orientation:copy(),
            cell = ref.cell
        }
    end
    return {
        position = sleepingPositionNode.worldTransform.translation:copy(),
        orientation = sleepingPositionNode.worldTransform.rotation:copy(),
        cell = ref.cell
    }
end


function this.layDown(e)
    event.trigger("Ashfall:LayDown")
    table.copy(animConfig.layBack, e)
    this.doAnimation(e)
end

function this.hammockLayDown(e)
    event.trigger("Ashfall:LayDown")
    table.copy(animConfig.layHammock, e)
    this.doAnimation(e)
end

function this.hasAnimFile(animFile)
    local fileToCheck = animFile
    local path = lfs.currentdir() .. "\\Data Files\\meshes\\" .. fileToCheck
    local fileExists = lfs.attributes(path, "mode") == "file"
    return fileExists
end


local function releaseSeatedPov(animation)
    if not animation.seatedPovInUse then return end
    animation.seatedPovInUse = nil
    if not tes3.hasCodePatchFeature(tes3.codePatchFeature.vanityCameraLock) then return end

    -- MCP can latch the long POV press while Ashfall owns the orbit camera.
    -- Clear the vanilla hold flag and elapsed hold time before returning camera control.
    mwse.memory.writeByte{ address = 0x7D00C4, byte = 0 }
    mwse.memory.writeBytes{ address = 0x7D00CC, bytes = { 0, 0, 0, 0 } }
end

local function onPovKeyUp()
    local animation = data
    if not animation then return end
    logger:debug("POV key released, returning to vanity mode")
    timer.delayOneFrame(function()
        if data == animation then
            releaseSeatedPov(animation)
            tes3.setVanityMode({ enabled = true })
        end
    end)
end

local function onPovKeyDown()
    local animation = data
    animation.seatedPovInUse = animation.wasInThirdPerson ~= nil
    logger:debug("POV key pressed, allowing mouse look")
    timer.delayOneFrame(function()
        if data == animation then
            tes3.setVanityMode({ enabled = false })
        end
    end)
end


--handle keypress to cancel animation
local function checkKeyPress(e)
    if tes3ui.menuMode() then return end
    if e.keyCode == 183 then return end --allow screenshots
    local togglePovKey = tes3.getInputBinding(tes3.keybind.togglePOV).code

    if e.keyCode == togglePovKey then
        onPovKeyDown()
        return
    end
    logger:debug("Detected Key Press, cancelling")
    this.cancel()
end

local function blockSave()
    return false
end

local function startAnimation(e)
    if not this.hasAnimFile(e.mesh) then
        logger:error("missing animation files")
        return
    end
    data.previousAnimationMesh = tes3.player.object.mesh
    tes3.playAnimation({
        reference = tes3.player,
        mesh = e.mesh,
        group = e.group,
        startFlag = 1
    })
    event.trigger("Ashfall:triggerPackUpdate")
end



local function stopAnimation()
    logger:debug("Cancelling animation")
    tes3.playAnimation({
        reference = tes3.player,
        mesh = data.previousAnimationMesh,
        group = tes3.animationGroup.idle,
        startFlag = 1
    })

    event.trigger("Ashfall:CancelAnimation")
    event.trigger("Ashfall:triggerPackUpdate")
    data.previousAnimationMesh = nil
end

local function startFastTime(e)
    local timeScaleMulti = e.timeScaleMulti or 1.0
    e.speed = math.clamp(timeScaleMulti, 1, 4)
    local timeScale = tes3.findGlobal("TimeScale")
    e.originalTimeScale = timeScale.value
    timeScale.value = timeScale.value * timeScaleMulti
    local function scaleTime(frame)
        -- A callback queued before unregistration can still run this frame.
        if e.scaleTime == scaleTime then
            tes3.worldController.deltaTime = frame.delta * e.speed
        end
    end
    e.scaleTime = scaleTime
    event.register("enterFrame", scaleTime)

    logger:debug("Starting Fast Time with timescale at %sx speed, new timescale = %s",
        timeScaleMulti,
        timeScale.value
    )
end

local function stopFastTime(e)
    logger:debug("Stopping fast time, setting timescale back to %s", e.originalTimeScale)
    local timeScale = tes3.findGlobal("TimeScale")
    timeScale.value = e.originalTimeScale
    local scaleTime = e.scaleTime
    e.scaleTime = nil
    event.unregister("enterFrame", scaleTime)
    e.speed = nil
end


local function getHoursPassed()
    return ( tes3.worldController.daysPassed.value * 24 ) + tes3.worldController.hour.value
end

local function startRecovery(e)
    if not e.recovering then return end
    e.lastRecovered = getHoursPassed()
    e.statRecoveryTimer = timer.start{
        duration = 0.1,
        type = timer.real,
        iterations = -1,
        callback = function()
            local hoursPassed = getHoursPassed()
            common.helper.recoverStats{ resting = e.sleeping, interval = hoursPassed - e.lastRecovered }
            e.lastRecovered = hoursPassed
        end,
    }
end

local function stopRecovery(e)
    if not e.statRecoveryTimer then return end
    e.statRecoveryTimer:cancel()
    e.statRecoveryTimer = nil
end

function this.sitDown(e)
    if not e.seatRef then
        if tes3.getVanityMode() then
            e.wasInThirdPerson = tes3.mobilePlayer.animationController.useThirdPersonAfterVanityCameraDone
        else
            e.wasInThirdPerson = tes3.is3rdPerson()
        end
        event.trigger("Ashfall:SitDown")
        table.copy(animConfig.sitCrossed, e)
        this.doAnimation(e)
        return
    end
    if data then return end
    local waitingBefore
    local waiting = false
    e.releasePov = releaseSeatedPov
    e.startWaiting = function()
        waitingBefore = common.data.isWaiting
        waiting = true
        common.data.isWaiting = true
        startRecovery(e)
        if e.timeScaleMulti or e.deltaMulti then
            startFastTime(e)
        end
    end
    e.stopWaiting = function()
        if not waiting then return end
        waiting = false
        if e.speed then stopFastTime(e) end
        stopRecovery(e)
        common.data.isWaiting = waitingBefore
    end
    e.getPlaybackSpeed = function()
        return e.speed or 1
    end
    sitting.start(e, this.hasAnimFile)
end

function this.doAnimation(e)
    sitting.cancel(true)
    logger:debug("do animation")
    data = e
    if data.collisionRef then
        logger:debug("Has Collision REF %s, setting NO Collision to TRUE", data.collisionRef )
        data.collisionRef = tes3.makeSafeObjectHandle(data.collisionRef)
        logger:debug("hasNoCollision before: %s", data.collisionRef:getObject().hasNoCollision)
        data.collisionRef:getObject().hasNoCollision = true
        logger:debug("hasNoCollision after: %s", data.collisionRef:getObject().hasNoCollision)
    end
    if data.usingBed then
        event.trigger("Ashfall:SetBedTemp", { isUsingBed = true})
    end
    if data.covered then
        logger:debug("Setting InsideCoveredBedroll to true")
        common.data.insideCoveredBedroll = true
    end
    if data.mesh then
        logger:debug("mesh: %s, group: %s", data.mesh, data.group)
        startAnimation{ mesh = data.mesh, group = data.group}
    end
    if data.timeScaleMulti or data.deltaMulti  then
        logger:debug("do fast time")
        startFastTime(data)
    end
    if data.location then
        data.previousLocation = {
            position = tes3.player.position:copy(),
            orientation = tes3.player.orientation:copy(),
            cell = tes3.player.cell
        }
        timer.delayOneFrame(function()
            if not data then
                --may have cancelled immediately
                return
            end
            logger:debug("found location, moving to %s", data.location.position)
            common.helper.togglePlayerCollision(false)
            common.helper.movePlayer(data.location)
        end)
    end
    startRecovery(data)

    tes3.setVanityMode({ enabled = true })
    helper.disableControls()
    --allow menu access
    tes3.mobilePlayer.controlsDisabled = false

    event.register("save", blockSave)
    event.register("keyUp", onPovKeyUp, { filter = tes3.getInputBinding(tes3.keybind.togglePOV).code })
    event.register("keyDown", checkKeyPress)
    event.register("Ashfall:WakeUp", this.cancel)


    if data.sleeping then
        logger:debug("Enabling isSleeping")
        common.data.isSleeping = true
    else
        common.data.isWaiting = true
    end
end

function this.cancel()
    if sitting.cancel(true) then return end
    if not data then return end
    logger:debug("Cancelling")
    tes3.runLegacyScript({command = 'DisablePlayerLooking'}); ---@diagnostic disable-line
    if data.usingBed then
        event.trigger("Ashfall:SetBedTemp", { isUsingBed = false })
    end
    if data.covered then
        logger:debug("Setting InsideCoveredBedroll to false")
        common.data.insideCoveredBedroll = false
    end
    if data.mesh then
        logger:debug("Stopping animation")
        stopAnimation()
    end
    if data.speed then
        logger:debug("Stopping fast time")
        stopFastTime(data)
    end
    if data.previousLocation then
        logger:debug("Returning to previous location")
        common.helper.movePlayer(data.previousLocation)
        common.helper.togglePlayerCollision(true)
    end
    if data.statRecoveryTimer then
        stopRecovery(data)
        common.data.recoveringFatigue = false
    end
    if data.sleeping then
        logger:debug("disabling isSleeping")
        common.data.isSleeping = false
    else
        common.data.isWaiting = false
    end
    if data.collisionRef then
        if data.collisionRef and data.collisionRef:valid() then
            logger:debug("Has Collision Ref, setting hasNoCollision to false")
            data.collisionRef:getObject().hasNoCollision = false
        end
    end
    logger:debug("Enabling controls and setting vanity to false, unregistering events")
    local wasInThirdPerson = data.wasInThirdPerson
    releaseSeatedPov(data)
    helper.enableControls()
    if wasInThirdPerson ~= nil then
        -- Vanity remembers the view from the last time it started, including after mouse look.
        tes3.mobilePlayer.animationController.useThirdPersonAfterVanityCameraDone = wasInThirdPerson
    end
    if tes3.getVanityMode() then
        tes3.setVanityMode({ enabled = false })
    end
    event.unregister("save", blockSave)
    event.unregister("keyDown", checkKeyPress)
    event.unregister("keyUp", onPovKeyUp, { filter = tes3.getInputBinding(tes3.keybind.togglePOV).code })
    event.unregister("Ashfall:WakeUp", this.cancel)

    if data.callback then
        logger:debug("Callback")
        data.callback()
    end
    data = nil
    tes3.runLegacyScript({command = 'EnablePlayerLooking'}); ---@diagnostic disable-line

    if wasInThirdPerson ~= nil then
        -- A frame timer can run in the same input frame. Let the native camera update first.
        timer.delayOneFrame(function()
            timer.delayOneFrame(function()
                if data or tes3.is3rdPerson() == wasInThirdPerson then return end
                if wasInThirdPerson then
                    tes3.force3rdPerson()
                else
                    tes3.force1stPerson()
                end
            end)
        end)
    end
end


local animFunctions = {
    sitting = this.sitDown,
    layingDown = this.layDown,
    hammock = this.hammockLayDown
}
local function buttonPressed(e)
    local animFunction = animFunctions[e.anim]
    if animFunction then
        animFunction(e)
    else
        this.doAnimation(e)
    end
end

function this.showFastTimeMenu(e)
    if tes3.mobilePlayer.inCombat then
        tes3.messageBox("You are in combat.")
        return
    end
    if not e.speeds then
        this.doAnimation(e)
        return
    end

    local buttons = {
        {
            text = "Real Time",
            callback = function()
                local data = table.copy(e)
                data.timeScaleMulti = 1
                buttonPressed(data)
            end
        }
    }

    for _, speed in ipairs(e.speeds)do
        table.insert(buttons, {
            text = string.format("%dx Speed", speed),
            callback = function()
                local data = table.copy(e)
                data.timeScaleMulti = speed
                buttonPressed(data)
            end
        })
    end
    local message = e.message or (e.sleeping and "Resting" or "Waiting" )
    tes3ui.showMessageMenu{
        message = message,
        buttons = buttons,
        cancels = true,
    }
end

return this

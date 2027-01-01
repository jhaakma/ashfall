local common = require("mer.ashfall.common.common")
local camera = require("mer.ashfall.animation.sittingCamera")
local logger = common.createLogger("sitting")
local sitting = {}
local session
local clearPovReleaseGuard
local poseBlendFraction = 0.2
local eyeEntryTime = 0.20
local eyeReleaseTime = 0.27

local phases = {
    lowering = "idle3",
    seated = "idle4",
    rising = "idle5",
}

-- Samples of the authored third-person eye height, relative to the standing
-- eye, in model units and at 0.1-second intervals. The native eye-height
-- controller follows this path without moving either camera rig.
local humanoidEyes = {
    lowering = {
        0, -0.02, -0.91, -3.33, -7.15, -12.14, -18.02, -24.46, -31.09,
        -37.58, -43.69, -49.24, -54.17, -58.4, -61.89, -64.49, -65.99, -66.23, -66.21,
    },
    seated = -66.21,
    rising = {
        -66.21, -66.24, -65.76, -63.73, -60.48, -56.25, -51.14, -45.17,
        -38.39, -31.02, -23.43, -16.15, -9.74, -4.71, -1.41, -0.05, 0,
    },
}
local femaleHumanoidEyes = {
    lowering = {
        0, -0.02, -0.95, -3.49, -7.47, -12.69, -18.84, -25.58, -32.53,
        -39.34, -45.77, -51.63, -56.84, -61.34, -65.03, -67.78, -69.37, -69.63, -69.61,
    },
    seated = -69.61,
    rising = {
        -69.61, -69.64, -69.12, -66.97, -63.52, -59.03, -53.61, -47.29,
        -40.15, -32.41, -24.47, -16.86, -10.18, -4.92, -1.47, -0.05, 0,
    },
}
local beastEyes = {
    lowering = {
        0, 0.03, -0.73, -2.92, -6.39, -10.95, -16.41, -22.55, -29.14,
        -35.90, -42.51, -48.69, -54.21, -58.90, -62.68, -65.43, -66.99, -67.24, -67.22,
    },
    seated = -67.22,
    rising = {
        -67.22, -67.25, -66.75, -64.61, -61.1, -56.36, -50.5, -43.68,
        -36.2, -28.52, -21.1, -14.34, -8.58, -4.1, -1.15, 0.02, 0,
    },
}

local function getRig(actor)
    local race = actor.race
    if race.id:lower() == "argonian" then
        return "sit_a", beastEyes
    end
    if race.isBeast then
        return "sit_k", beastEyes
    end
    if actor.female then
        return "sit_f", femaleHumanoidEyes
    end
    return "sit_h", humanoidEyes
end

local function loadPose(state, rig, hasAnimFile)
    local path = "ashfall\\anim\\" .. rig .. ".nif"
    assert(hasAnimFile(path), "Missing sitting animation asset")
    local source = assert(tes3.loadMesh(path, false))
    local root = assert(source:getObjectByName("Bip01"))
    local timings, bones = {}, {}
    for node in table.traverse{ source } do
        local extra = node.extraData
        while extra do
            if extra:isOfType(ni.type.NiTextKeyExtraData) then
                for _, key in ipairs(extra.keys) do
                    local label = key.text:lower()
                    for phase, group in pairs(phases) do
                        if label:find(group .. ": start", 1, true) then
                            timings[phase] = timings[phase] or {}
                            timings[phase].first = key.time
                        end
                        if label:find(group .. ": stop", 1, true) then
                            timings[phase] = timings[phase] or {}
                            timings[phase].last = key.time
                        end
                    end
                end
            end
            extra = extra.next
        end
        local controller = node.controller
        if controller and controller:isOfType(ni.type.NiKeyframeController) then
            controller.active = true
            controller.frequency = 0
            bones[#bones + 1] = { source = node, controller = controller }
        end
    end
    for phase in pairs(phases) do
        local timing = assert(timings[phase], "Missing sitting animation group")
        assert(timing.first and timing.last and timing.last > timing.first, "Invalid sitting animation timing")
        timing.duration = timing.last - timing.first
    end
    assert(#bones > 0, "Missing sitting animation controllers")
    state.pose = { source = source, root = root, bones = bones, timings = timings,
        neck = root:getObjectByName("Bip01 Neck") }
end

local function startPhase(state, phase)
    state.phase = phase
    state.elapsed = 0
    state.duration = state.pose.timings[phase].duration
end

local function smoothstep(t)
    t = math.clamp(t, 0, 1)
    return t * t * (3 - 2 * t)
end

local function getSeatLift(state, sample)
    sample = sample or state
    local weight = 1
    if sample.phase == "lowering" then
        weight = smoothstep(sample.elapsed / sample.duration)
    elseif sample.phase == "rising" then
        weight = smoothstep(1 - sample.elapsed / sample.duration)
    end
    return (state.location.position.z - state.mobile.position.z) * weight
end

local function getActivationLocation(state)
    local location = state.location
    local hit = tes3.rayTest{
        position = location.position + tes3vector3.new(0, 0, 1),
        direction = tes3vector3.new(0, 0, -1),
        maxDistance = 48,
        ignore = { tes3.player, state.seat:getObject() },
    }
    local position = location.position:copy()
    if hit then position.z = math.min(position.z, hit.intersection.z) end
    return { cell = location.cell, position = position, orientation = location.orientation }
end

local function restorePose(state)
    local pose = state.pose
    if not pose.applied then return end
    pose.applied = false
    for _, bone in ipairs(pose.bones) do
        if bone.target then
            bone.target.translation = bone.previousTranslation
            bone.target.rotation = bone.previousRotation
        end
    end
    pose.body:update{ controllers = false }
end

local function samplePose(pose, phase, elapsed)
    local sample = pose.timings[phase].first + elapsed
    if sample == pose.sample then return end
    for _, bone in ipairs(pose.bones) do
        bone.controller.phase = sample
    end
    pose.source:update{ controllers = true, time = sample }
    pose.sample = sample
end

local function getAnchoredRotation(state, parent)
    local turn = tes3matrix33.new()
    turn:toRotationZ(state.seatYaw - parent.rotation:toEulerXYZ().z)
    return turn * parent.rotation
end

local function restoreNativeEye(state)
    local owned = state.nativeEye
    if not owned then return end
    state.nativeEye = nil
    if tes3.mobilePlayer ~= state.mobile then return end
    local eye = state.mobile.animationController.firstPersonHeadCameraNode
    if eye == owned.node and eye.translation:distance(owned.applied) < 0.001 then
        eye.translation = owned.original
    end
end

local function updateNativeEye(state)
    if state.thirdPerson or tes3.is3rdPerson() or state.phase == "seated" then
        restoreNativeEye(state)
        return
    end

    local envelope = smoothstep(state.elapsed / eyeEntryTime) * smoothstep((state.duration - state.elapsed) / eyeReleaseTime)
    if envelope == 0 then
        restoreNativeEye(state)
        return
    end

    local eye = state.mobile.animationController.firstPersonHeadCameraNode
    local neck = state.pose.neck
    local worldBody = tes3.player.sceneNode
    local root = worldBody and worldBody:getObjectByName("Bip01")
    if not eye or not eye.parent or not neck or not root or not root.parent then
        restoreNativeEye(state)
        return
    end
    local parent = eye.parent.worldTransform
    local inverse, invertible = parent:invert()
    if not invertible then
        restoreNativeEye(state)
        return
    end

    local owned = state.nativeEye
    if not owned or eye ~= owned.node or eye.translation:distance(owned.applied) >= 0.001 then
        owned = { node = eye, original = eye.translation:copy() }
        state.nativeEye = owned
    end
    samplePose(state.pose, state.phase, state.elapsed)

    local bodyParent = root.parent.worldTransform
    local anchor = tes3transform.new(getAnchoredRotation(state, bodyParent),
        bodyParent.translation + tes3vector3.new(0, 0, getSeatLift(state)), bodyParent.scale)
    local unshifted = parent * owned.original
    local neckWorld = anchor * neck.worldTransform.translation
    local heading = tes3matrix33.new()
    heading:toRotationZ(state.seatYaw)
    local forward = heading:getForwardVector()
    local relative = neckWorld - unshifted
    local ahead = math.clamp(relative:dot(forward) + 14 * state.eyeScale, 0, 22 * state.eyeScale)
    local up = math.clamp(relative.z + 8 * state.eyeScale, 0, 14 * state.eyeScale)
    local clearance = forward * ahead + tes3vector3.new(0, 0, up)

    -- Feed the engine's own eye node before it updates all cameras and picking.
    owned.applied = inverse * (unshifted + clearance * envelope)
    eye.translation = owned.applied
end

local function applyPose(state)
    local pose = state.pose
    if pose.applied then return end
    local body = tes3.player.sceneNode
    local root = body and body:getObjectByName("Bip01")
    if not root or not root.parent then return end

    if pose.targetRoot ~= root or pose.body ~= body then
        -- Update the equipped body alone, including skinned mesh siblings
        -- of Bip01. Never traverse one of the native camera branches.
        local world = tes3.worldController
        local cameras = {
            state.mobile.animationController.firstPersonHeadCameraNode,
            world.armCamera and world.armCamera.cameraRoot,
            world.worldCamera and world.worldCamera.cameraRoot,
            world.shadowCamera and world.shadowCamera.cameraRoot,
        }
        for _, node in pairs(cameras) do
            while node do
                if node == body then return end
                node = node.parent
            end
        end
        pose.targetRoot = root
        pose.body = body
        for _, bone in ipairs(pose.bones) do
            bone.target = bone.source == pose.root and root or root:getObjectByName(bone.source.name)
        end
    end
    local playback = state.menuPose or state
    samplePose(pose, playback.phase, playback.elapsed)

    local parent = root.parent.worldTransform
    local inverse, invertible = parent:invert()
    if not invertible then return end
    local seatOffset = tes3vector3.new(0, 0, getSeatLift(state, playback))
    if state.beast and tes3.is3rdPerson() then
        -- Keep the visible beast centered on the cushion while the native
        -- collision body can still resolve small horizontal contacts.
        local seat = state.location.position
        local actor = state.mobile.position
        seatOffset.x = seat.x - actor.x
        seatOffset.y = seat.y - actor.y
    end
    local anchor = tes3transform.new(getAnchoredRotation(state, parent), parent.translation + seatOffset, parent.scale)
    local rootTarget = inverse * anchor * tes3transform.new(pose.root.rotation, pose.root.translation, 1)
    local weight = 1
    if playback.phase == "lowering" then
        weight = smoothstep(playback.elapsed / (playback.duration * poseBlendFraction))
    elseif playback.phase == "rising" then
        weight = smoothstep((playback.duration - playback.elapsed) / (playback.duration * poseBlendFraction))
    end

    for _, bone in ipairs(pose.bones) do
        local target = bone.target
        if target then
            local source = bone.source == pose.root and rootTarget or bone.source
            bone.previousTranslation = target.translation:copy()
            bone.previousRotation = target.rotation:copy()
            target.translation = bone.previousTranslation + (source.translation - bone.previousTranslation) * weight
            target.rotation = bone.previousRotation:toQuaternion():slerp(source.rotation:toQuaternion(), weight):toRotation()
        end
    end
    pose.applied = true
    root:update{ controllers = false }
end

local function updateEyeHeight(state)
    local eye = state.eyes[state.phase]
    if type(eye) == "table" then
        local sample = 1 + math.min(state.elapsed * 10, #eye - 1)
        local index = math.floor(sample)
        local nextHeight = eye[math.min(index + 1, #eye)]
        eye = eye[index] + (nextHeight - eye[index]) * (sample - index)
    end
    tes3.mobilePlayer.cameraHeight = state.cameraHeight + eye * state.eyeScale + getSeatLift(state)
end

local function setView(thirdPerson)
    local controller = tes3.mobilePlayer.animationController
    if tes3.getVanityMode() then
        controller.useThirdPersonAfterVanityCameraDone = thirdPerson
        tes3.setVanityMode{ enabled = false, checkVanityDisabled = false }
    end
    if tes3.is3rdPerson() ~= thirdPerson and controller.switchPOVMode == 0 then
        tes3.togglePOV()
    end
end

local pov = tes3.keybind.togglePOV
local holdTime = 0.5
local function testPov(state, transition)
    local input = tes3.worldController.inputController
    local binding = tes3.getInputBinding(pov)
    if binding.device == 0 then
        if transition == tes3.keyTransition.isDown and input:isKeyDown(binding.code) then return true end
        if transition == tes3.keyTransition.upThisFrame and input:isKeyReleasedThisFrame(binding.code) then return true end
    end
    state.readingPov = true
    local active = input:keybindTest(pov, transition)
    state.readingPov = false
    return active
end

local function guardPovUntilRelease(state)
    local guard = { seatedPovInUse = true }
    if not testPov(guard, tes3.keyTransition.isDown) then
        if not testPov(guard, tes3.keyTransition.upThisFrame) then return end
        guard.releaseSeen = true
        state.releasePov(guard)
    end
    local mobile = tes3.mobilePlayer
    local previousViewSwitchDisabled = mobile.viewSwitchDisabled
    -- MCP also polls POV through its own input path, before MWSE can block it.
    mobile.viewSwitchDisabled = true
    local function blockPov(e)
        if e.keybind == pov and not guard.readingPov then return false end
    end
    local function restoreSelectedView()
        if tes3.mobilePlayer ~= mobile then return end
        if tes3.is3rdPerson() == state.thirdPerson and not tes3.getVanityMode() then
            mobile.animationController.switchPOVMode = 0
        end
        setView(state.thirdPerson)
    end
    local clearGuard
    local function checkRelease()
        if clearPovReleaseGuard ~= clearGuard then return end
        if guard.releaseSeen then
            if not testPov(guard, tes3.keyTransition.upThisFrame) then
                restoreSelectedView()
                clearGuard()
            end
        elseif not testPov(guard, tes3.keyTransition.isDown) then
            -- enterFrame sees the released key before MCP processes its up edge.
            guard.releaseSeen = true
            state.releasePov(guard)
            restoreSelectedView()
        end
    end
    clearGuard = function()
        if tes3.mobilePlayer == mobile then
            mobile.viewSwitchDisabled = previousViewSwitchDisabled
        end
        event.unregister("keybindTested", blockPov)
        event.unregister("enterFrame", checkRelease)
        event.unregister("load", clearGuard)
        event.unregister("cellChanged", clearGuard)
        clearPovReleaseGuard = nil
    end
    clearPovReleaseGuard = clearGuard
    event.register("keybindTested", blockPov)
    event.register("enterFrame", checkRelease)
    event.register("load", clearGuard)
    event.register("cellChanged", clearGuard)
end

local function discardPov(state, waitingForRelease)
    state.povTime = nil
    state.povKey = nil
    state.povSawRaw = nil
    state.waitForPovRelease = waitingForRelease
    state.releasePov(state)
end

local function releasePov(state)
    if not state.waitForPovRelease and state.povTime and state.povTime < holdTime then
        state.thirdPerson = not state.thirdPerson
    end
    discardPov(state, false)
end

local function updatePov(state, e, menuMode)
    local down = testPov(state, tes3.keyTransition.isDown)

    if menuMode or state.phase ~= "seated" then
        discardPov(state, down)
    elseif state.waitForPovRelease then
        state.waitForPovRelease = down
    else
        local binding = tes3.getInputBinding(pov)
        local keyboard = binding.device == 0
        local rawDown = keyboard and tes3.worldController.inputController:isKeyDown(binding.code)
        if state.povKey and (not keyboard or state.povKey ~= binding.code) then
            discardPov(state, down)
        elseif down then
            state.seatedPovInUse = true
            state.povSawRaw = state.povSawRaw or rawDown
            state.povTime = (state.povTime or 0) + e.delta
        elseif state.povTime then
            local rawReleased = state.povSawRaw and testPov(state, tes3.keyTransition.upThisFrame)
            if rawReleased or (not state.povKey and not state.povSawRaw) then
                releasePov(state)
            elseif state.povKey then
                -- A reset DirectInput buffer is not a key-up event.
                state.povTime = state.povTime + e.delta
            else
                discardPov(state, false)
            end
        end
    end
    camera.prepareView(state)
    setView(state.thirdPerson)
end

local movementActions = {}
for _, name in ipairs{ "forward", "back", "left", "right", "autoRun", "jump" } do
    movementActions[tes3.keybind[name]] = true
end

local blockedActions = {}
for _, name in ipairs{
    "sneak", "readyWeapon", "readyMagic", "readyMagicMCP", "use", "rest",
} do
    local binding = tes3.keybind[name]
    if binding then
        blockedActions[binding] = true
    end
end

local function onKeybindTested(e)
    local state = session
    if not state or tes3ui.menuMode() then return end
    if e.keybind == pov then
        if not state.readingPov then
            return false
        end
    elseif movementActions[e.keybind] then
        if e.result and (e.transition == tes3.keyTransition.isDown or e.transition == tes3.keyTransition.downThisFrame) then
            state.standRequested = true
        end
        return false
    elseif blockedActions[e.keybind] then
        return false
    end
end

local function onKeyDown(e)
    local state = session
    if not state or tes3ui.menuMode() or e.keyCode == tes3.scanCode.printScreen then
        return
    end
    local binding = tes3.getInputBinding(pov)
    if binding.device == 0 and binding.code == e.keyCode then
        if state.phase ~= "seated" then
            state.waitForPovRelease = true
        elseif not state.waitForPovRelease then
            state.seatedPovInUse = true
            state.povTime = not state.povKey and state.povTime or 0
            state.povKey = e.keyCode
            state.povSawRaw = tes3.worldController.inputController:isKeyDown(e.keyCode)
        end
        return
    end
    -- Catch a keyboard press even if native movement is not polled that frame.
    for action in pairs(movementActions) do
        binding = tes3.getInputBinding(action)
        if binding.device == 0 and binding.code == e.keyCode then
            state.standRequested = true
            return
        end
    end
end

local function onKeyUp(e)
    local state = session
    if not state then return end
    local binding = tes3.getInputBinding(pov)
    if binding.device ~= 0 or binding.code ~= e.keyCode then return end
    if state.povKey and state.povKey ~= e.keyCode then return end
    if state.phase ~= "seated" or tes3ui.menuMode() then
        discardPov(state, false)
        return
    end
    releasePov(state)
end

local function latchMenuPose(state)
    local previous = state.presentedPose
    if tes3.is3rdPerson() or not previous or state.menuPose then return end

    -- The native eye freezes at the last drawn world frame. EnterFrame
    -- can already have advanced the playhead before the menu intercepts.
    state.menuPose = previous
    local eyeInput = previous.eyeInput
    if eyeInput then
        local eye = state.mobile.animationController.firstPersonHeadCameraNode
        local owned = state.nativeEye
        local expected = owned and owned.applied or eyeInput.original
        if eye == eyeInput.node and eye.translation:distance(expected) < 0.001 then
            state.nativeEye = { node = eye, original = eyeInput.original, applied = eyeInput.applied }
            eye.translation = eyeInput.applied
        end
    else
        restoreNativeEye(state)
    end
    if previous.phase == state.phase then
        state.elapsed = previous.elapsed
        state.mobile.cameraHeight = previous.cameraHeight
    end
end

local function onFrame(e)
    local state = session
    if not state then return end
    if tes3.mobilePlayer ~= state.mobile or tes3.player.cell ~= state.location.cell then
        sitting.cancel(false)
        return
    end
    restorePose(state)
    local menuMode = e.menuMode or tes3ui.menuMode()
    if menuMode then
        latchMenuPose(state)
    else
        state.menuPose = nil
    end
    camera.beginFrame(state, menuMode)
    local seat = state.seat:getObject()
    if state.seatDeactivated or not seat or seat.disabled or not state.mobile.canMove or state.mobile.inCombat then
        sitting.cancel(true)
        return
    end
    if not menuMode then
        if state.standRequested and state.phase == "lowering" then
            sitting.cancel(true)
            return
        end
        if state.standRequested and state.phase == "seated" then
            state.stopWaiting()
            startPhase(state, "rising")
        else
            state.elapsed = state.elapsed + e.delta * state.getPlaybackSpeed()
        end
        if state.elapsed >= state.duration then
            if state.phase == "lowering" then
                startPhase(state, "seated")
                state.startWaiting()
            elseif state.phase == "rising" then
                if state.riseRendered then
                    sitting.cancel(true, true)
                    return
                end
                state.elapsed = state.duration
            else
                state.elapsed = state.elapsed % state.duration
            end
        end
        updateEyeHeight(state)
    end
    updatePov(state, e, menuMode)
    if not menuMode then updateNativeEye(state) end
end

local function onCameraControl(e)
    local state = session
    if not state or not tes3.is3rdPerson() then return end
    if not tes3ui.menuMode() then applyPose(state) end
    camera.update(state, e)
end

local function onRender()
    local state = session
    if not state then return end
    local menuMode = tes3ui.menuMode()
    if menuMode and not state.menuPose then
        -- Native inventory can draw before its menuEnter event reaches Lua.
        latchMenuPose(state)
        if state.menuPose then restorePose(state) end
    end
    local thirdPerson = tes3.is3rdPerson()
    local playback = state.menuPose or state
    local blendTime = playback.duration * poseBlendFraction
    local beforePose = playback.phase == "lowering" and playback.elapsed < math.max(blendTime, eyeEntryTime)
    local afterPose = playback.phase == "rising"
        and playback.elapsed >= playback.duration - math.max(blendTime, eyeReleaseTime)
    state.hideFirstPersonBody = not thirdPerson and (beforePose or afterPose)
    if state.hideFirstPersonBody then
        -- Keep native first-person rendering during the standing blends.
        -- The independent eye movement continues to its native endpoints.
        restorePose(state)
        camera.restoreVisibility(state)
    else
        applyPose(state)
        camera.render(state)
        if state.pose.applied then state.pose.body:update{ controllers = false } end
    end
    if thirdPerson then state.presentedPose = nil end
    if not menuMode and not state.menuPose then
        if not thirdPerson and (state.pose.applied or state.hideFirstPersonBody) then
            local eye = state.nativeEye
            state.presentedPose = {
                phase = state.phase,
                elapsed = state.elapsed,
                duration = state.duration,
                cameraHeight = state.mobile.cameraHeight,
                eyeInput = eye and { node = eye.node, original = eye.original, applied = eye.applied },
            }
        end
        if state.phase == "rising" and state.elapsed == state.duration then
            state.riseRendered = true
        end
    end
end

local function onMouseAxis()
    if session then camera.clampNativeYaw(session) end
end

local function onMouseWheel(e)
    if session then return camera.onMouseWheel(session, e) end
end

local function onMenuEnter()
    if session then
        discardPov(session, testPov(session, tes3.keyTransition.isDown))
        restorePose(session)
        latchMenuPose(session)
        camera.beginFrame(session, true)
    end
end

local function onEquipmentPartsRemoving(e)
    if session and e.reference == tes3.player then
        restorePose(session)
        camera.restoreVisibility(session)
        session.pose.targetRoot = nil
    end
end

local function onEnvironmentChange()
    sitting.cancel(false)
end

local function onWakeUp()
    sitting.cancel(true)
end

local function onReferenceDeactivated(e)
    if session and e.reference == session.seat:getObject() then
        -- The engine can deactivate the seat during a cell transition.
        -- Let the frame handler distinguish that from a seat removed in place.
        session.seatDeactivated = true
    end
end

local function blockSave()
    return false
end

local handlers = {
    enterFrame = onFrame,
    cameraControl = onCameraControl,
    render = onRender,
    mouseWheel = onMouseWheel,
    mouseAxis = onMouseAxis,
    menuEnter = onMenuEnter,
    removedEquipmentBodyParts = onEquipmentPartsRemoving,
    keybindTested = onKeybindTested,
    keyDown = onKeyDown,
    keyUp = onKeyUp,
    load = onEnvironmentChange,
    cellChanged = onEnvironmentChange,
    referenceDeactivated = onReferenceDeactivated,
    save = blockSave,
    ["Ashfall:WakeUp"] = onWakeUp,
}

function sitting.cancel(guardPovRelease, completedRise)
    local state = session
    if not state then return false end
    session = nil
    for name, callback in pairs(handlers) do
        event.unregister(name, callback)
    end
    local sameCell = tes3.player and tes3.player.cell == state.location.cell
    restorePose(state)
    restoreNativeEye(state)
    camera.restore(state, sameCell)
    state.stopWaiting()
    state.releasePov(state)
    local mobile = tes3.mobilePlayer
    if mobile == state.mobile then
        mobile.cameraHeight = state.cameraHeight
        if not (completedRise and sameCell and not state.thirdPerson and not tes3.is3rdPerson()) then
            mobile.animationController.verticalRotation = state.previousVerticalRotation
        end
        for property, value in pairs(state.controls) do
            mobile[property] = value
        end
        setView(state.thirdPerson)
        if guardPovRelease then
            -- Do not give MCP the tail of the same hold after returning control.
            guardPovUntilRelease(state)
        end
    end
    event.trigger("Ashfall:CancelAnimation")
    event.trigger("Ashfall:triggerPackUpdate")
    if state.callback then state.callback() end
    return true
end

local heldControls = {
    "attackDisabled", "jumpingDisabled", "magicDisabled",
    "vanityDisabled", "viewSwitchDisabled", "autoRun",
}

function sitting.start(state, hasAnimFile)
    if session or state.location.cell ~= tes3.player.cell then return false end
    local mobile = tes3.mobilePlayer
    if mobile.controlsDisabled then return false end
    state.mobile = mobile
    local playerObject = tes3.player.object
    local rig, eyes = getRig(playerObject)
    state.beast = rig == "sit_a" or rig == "sit_k"
    state.seatYaw = state.location.orientation.z or state.location.orientation[3]
    state.eyes = eyes
    state.eyeScale = playerObject.height * tes3.player.scale
    state.cameraHeight = mobile.cameraHeight
    state.previousVerticalRotation = mobile.animationController.verticalRotation:copy()
    state.thirdPerson = tes3.is3rdPerson()
    if tes3.getVanityMode() then
        state.thirdPerson = mobile.animationController.useThirdPersonAfterVanityCameraDone
    end
    state.seat = tes3.makeSafeObjectHandle(state.seatRef)
    if not state.seat:valid() then return false end
    local loaded, errorMessage = pcall(loadPose, state, rig, hasAnimFile)
    if not loaded then
        logger:error("Cannot load sitting animation: %s", errorMessage)
        return false
    end
    if clearPovReleaseGuard then clearPovReleaseGuard() end

    state.controls = {}
    for _, property in ipairs(heldControls) do
        state.controls[property] = mobile[property]
    end
    mobile.attackDisabled = true
    mobile.jumpingDisabled = true
    mobile.magicDisabled = true
    mobile.vanityDisabled = true
    mobile.viewSwitchDisabled = true
    mobile.autoRun = false
    common.helper.movePlayer(getActivationLocation(state))

    session = state
    camera.startLook(state)
    startPhase(state, "lowering")
    setView(state.thirdPerson)
    for name, callback in pairs(handlers) do
        local lateHandler = name == "cameraControl" or name == "mouseWheel" or name == "mouseAxis"
        event.register(name, callback, lateHandler and { priority = -100 } or nil)
    end
    event.trigger("Ashfall:SitDown")
    event.trigger("Ashfall:triggerPackUpdate")
    return true
end

return sitting

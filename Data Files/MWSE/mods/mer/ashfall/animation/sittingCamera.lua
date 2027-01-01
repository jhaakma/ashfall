local Positioner = require("CraftingFramework").Positioner

local camera = {}
local pitch = math.rad(40)
local firstYawLimit = math.rad(90)
local orbitClearance = 8
local defaultOrbitDistance = 192
local minimumOrbitDistance = 40
local maximumOrbitDistance = 500
local wheelUnitsPerDistance = 15

local function getNodes()
    local player = tes3.player
    local mobile = tes3.mobilePlayer
    if not player or not mobile or not player.sceneNode then return end
    local body = player.sceneNode
    local armReference = mobile.firstPersonReference
    local arms = armReference and armReference.sceneNode
    local head = body:getObjectByName("Bip01 Head")
    local hidden = {}
    if head then hidden[#hidden + 1] = head end

    local parts = player.bodyPartManager
    if parts then
        for _, layer in ipairs{ tes3.activeBodyPartLayer.base, tes3.activeBodyPartLayer.clothing, tes3.activeBodyPartLayer.armor } do
            for _, slot in ipairs{ tes3.activeBodyPart.head, tes3.activeBodyPart.hair, tes3.activeBodyPart.neck } do
                local part = parts:getActiveBodyPart(layer, slot)
                if part and part.node and part.node ~= body and part.node ~= arms then
                    hidden[#hidden + 1] = part.node
                end
            end
        end
    end
    return body, arms, head, hidden
end

function camera.restoreVisibility(state)
    local original = state.sittingCull
    if not original or not next(original) then return end
    local body, arms, _, nodes = getNodes()
    if body then
        nodes[#nodes + 1] = body
        if arms then nodes[#nodes + 1] = arms end
        for _, node in ipairs(nodes) do
            local key = mwse.memory.convertFrom.niObject(node)
            local previous = original[key]
            if previous ~= nil then node.appCulled = previous end
        end
    end
    table.clear(original)
end

local function setCull(state, node, value)
    if not node or node.appCulled == value then return end
    local original = state.sittingCull
    local key = mwse.memory.convertFrom.niObject(node)
    if original[key] == nil then original[key] = node.appCulled end
    node.appCulled = value
end

local function showSeatedBody(state, body, arms, hidden)
    -- Use the equipped world body in first person and hide the duplicate arms.
    state.sittingCull = state.sittingCull or {}
    setCull(state, body, false)
    setCull(state, arms, true)
    for _, node in ipairs(hidden) do setCull(state, node, true) end
end

local function setHorizontalLock(state, locked)
    local world = tes3.worldController
    if not world then return end
    if locked and state.previousSensitivityX == nil then
        state.previousSensitivityX = world.mouseSensitivityX
        world.mouseSensitivityX = 0
    elseif not locked and state.previousSensitivityX ~= nil then
        world.mouseSensitivityX = state.previousSensitivityX
        state.previousSensitivityX = nil
    end
end

local function pitchRotation(value)
    local rotation = tes3matrix33.new()
    rotation:toRotationX(value)
    return rotation
end

local function setPitch(controller, value)
    controller.verticalRotation = pitchRotation(value)
end

local function getNativePitch(vertical, horizontal)
    -- Native first-person rotation scales the horizontal plane by inverse
    -- race weight and the vertical axis by inverse race height.
    local actor = tes3.player.object
    return math.atan2(vertical * actor.height / actor.weight, horizontal)
end

local function getPickNodes(state)
    if tes3.mobilePlayer ~= state.mobile then return end
    return tes3.worldController.armCamera.cameraRoot,
        state.mobile.animationController.firstPersonHeadCameraNode
end

local function restorePickOrigin(node, pick)
    if pick and node == pick.node and node.worldTransform.translation:distance(pick.applied) < 0.001 then
        node.worldTransform.translation = pick.original
    end
end

local function restorePickOrigins(state)
    local look = state.look
    if not look.eyePick then return end
    local _, head = getPickNodes(state)
    restorePickOrigin(head, look.eyePick)
    look.eyePick = nil
end

local function restoreArmLocal(state)
    local localPick = state.look.armLocal
    if not localPick then return end
    local arm = getPickNodes(state)
    if arm == localPick.node and arm.translation:distance(localPick.applied) < 0.001 then
        -- MWSE seeds the rebuilt first-person head from this local position.
        arm.translation = localPick.original
        arm:update()
    end
end

local function trackPickOrigin(node, pick)
    if not node then return end
    local original = node.worldTransform.translation
    if not pick or pick.node ~= node then
        return { node = node, original = original:copy() }
    end
    if original:distance(pick.applied) >= 0.001 then
        pick.original = original:copy()
    end
    return pick
end

local function applyPickOrigin(pick, position)
    if not pick then return end
    pick.applied = position:copy()
    pick.node.worldTransform.translation = position
end

local function getThirdPersonPickOrigin(rendered, eye)
    local origin = rendered.translation
    local direction = rendered.rotation:getForwardVector()
    local eyeOffset = eye - origin
    local eyeDepth = eyeOffset:dot(direction)
    local lateralOffset = eyeOffset - direction * eyeDepth
    local reach = tes3.getPlayerActivationDistance()
    local forwardReach = math.sqrt(math.max(0, reach ^ 2 - lateralOffset:dot(lateralOffset)))
    -- Preserve the far limit of the actor's native reach along the visible ray.
    local depth = math.max(0, eyeDepth + forwardReach - reach)
    return origin + direction * depth
end

local function alignOrbitPick(state)
    local look = state.look
    local _, eye = getPickNodes(state)
    look.eyePick = trackPickOrigin(eye, look.eyePick)
    if look.eyePick then
        applyPickOrigin(look.eyePick, getThirdPersonPickOrigin(look.lastCameraTransform, look.eyePick.original))
    end
end

local function applyOrbitCamera(state, e)
    local look = state.look
    local arm = getPickNodes(state)
    local original = e.armCameraTransform.translation:copy()
    e.armCameraTransform = e.cameraTransform:copy()
    look.armLocal = { node = arm, original = original, applied = e.armCameraTransform.translation:copy() }
    look.lastCameraTransform = e.cameraTransform:copy()
    alignOrbitPick(state)
end

function camera.render(state)
    if tes3.mobilePlayer ~= state.mobile then return end
    if tes3.is3rdPerson() then
        if not tes3ui.menuMode() and state.look.lastCameraTransform then
            alignOrbitPick(state)
        end
        return
    end
    local body, arms, head, hidden = getNodes()
    if body and arms and head then
        showSeatedBody(state, body, arms, hidden)
    end
end

function camera.startLook(state)
    local firstPitch = getNativePitch(math.sin(pitch), math.cos(pitch))
    state.look = {
        first = { yaw = 0, pitch = firstPitch },
        orbit = { yaw = 0, pitch = pitch, ignore = { tes3.player } },
        thirdPerson = state.thirdPerson,
        mouseLookLocked = state.mobile.mouseLookDisabled,
    }
    setPitch(state.mobile.animationController, state.thirdPerson and pitch or firstPitch)
    setHorizontalLock(state, state.thirdPerson)
end

function camera.prepareView(state)
    local look = state.look
    if look.thirdPerson == state.thirdPerson then return end
    restorePickOrigins(state)
    restoreArmLocal(state)
    look.armLocal, look.lastCameraTransform = nil, nil
    local controller = state.mobile.animationController
    if look.thirdPerson == tes3.is3rdPerson() and not
        (state.mobile.mouseLookDisabled or look.mouseLookLocked or look.ignoreMouseMovement) then
        local outgoing = look.thirdPerson and look.orbit or look.first
        outgoing.pitch = controller.verticalRotation:toEulerXYZ().x
    end
    local incoming = state.thirdPerson and look.orbit or look.first
    setPitch(controller, incoming.pitch)
    look.thirdPerson = state.thirdPerson
end

function camera.beginFrame(state, menuMode)
    -- Restore before the engine swaps POV or rebuilds equipped body parts.
    camera.restoreVisibility(state)
    local look = state.look
    if not look.inMenu and not look.thirdPerson and not tes3.is3rdPerson() then
        look.first.pitch = state.mobile.animationController.verticalRotation:toEulerXYZ().x
    end
    local resumed = look.inMenu and not menuMode
    look.inMenu = menuMode
    setHorizontalLock(state, not menuMode and tes3.is3rdPerson())
    look.sampledYaw = resumed
    look.ignoreMouseMovement = resumed or look.mouseLookLocked or state.mobile.mouseLookDisabled
    if menuMode then
        restorePickOrigins(state)
    elseif resumed then
        local view = look.thirdPerson and look.orbit or look.first
        setPitch(state.mobile.animationController, view.pitch)
    end
end

function camera.clampNativeYaw(state)
    if tes3.is3rdPerson() or tes3ui.menuMode() or state.mobile.mouseLookDisabled then return end
    local world = tes3.worldController
    local sensitivity = world.mouseSensitivityX
    if sensitivity <= 0 then return end
    local controller = state.mobile.animationController
    local relative = controller.groundPlaneRotation:toEulerXYZ().z - state.seatYaw
    relative = math.atan2(math.sin(relative), math.cos(relative))
    local mouse = world.inputController.mouseState
    local movement = math.clamp(mouse.x * sensitivity, math.min(0, -firstYawLimit - relative),
        math.max(0, firstYawLimit - relative)) / sensitivity
    mouse.x = movement >= 0 and math.floor(movement) or math.ceil(movement)
end

function camera.restore(state, restoreNativeArm)
    camera.restoreVisibility(state)
    restorePickOrigins(state)
    if restoreNativeArm then restoreArmLocal(state) end
    setHorizontalLock(state, false)
end

local function lookAt(e, direction, up)
    if math.abs(direction.x) + math.abs(direction.y) < 0.001 then return end
    local rotation = tes3matrix33.new()
    rotation:lookAt(direction:normalized(), up)
    e.cameraTransform.rotation = rotation
end

local function rotateYaw(direction, radians)
    local cosine, sine = math.cos(radians), math.sin(radians)
    return tes3vector3.new(
        direction.x * cosine + direction.y * sine,
        direction.y * cosine - direction.x * sine,
        direction.z
    )
end

local function findObstruction(orbit, pivot, direction, distance)
    local hits = tes3.rayTest{
        position = pivot,
        direction = direction,
        maxDistance = distance,
        ignore = orbit.ignore,
        findAll = true,
    }
    return hits and hits[1]
end

local function getOrbitDistance(controller)
    local distance = controller.vanityCameraDistance
    return distance > 0 and distance or defaultOrbitDistance
end

function camera.onMouseWheel(state, e)
    local look = state.look
    if not state.thirdPerson or not tes3.is3rdPerson() or look.inMenu or tes3ui.menuMode() then return end
    if Positioner.active or state.mobile.mouseLookDisabled or look.mouseLookLocked or look.ignoreMouseMovement then return end

    -- Match the native held-POV orbit: one distance unit per 15 wheel units.
    local steps = math.floor(math.abs(e.delta) / wheelUnitsPerDistance)
    if steps == 0 then return end
    local change = e.delta > 0 and -steps or steps
    local orbit = look.orbit
    local distance = orbit.zoomDistance or orbit.clearDistance or getOrbitDistance(state.mobile.animationController)
    local zoomDistance = math.clamp(distance + change, minimumOrbitDistance, maximumOrbitDistance)
    if zoomDistance == distance then return end
    orbit.zoomDistance = zoomDistance
    return false
end

local function aimOrbit(e, orbit, pivot, up, anchored)
    local offset = e.cameraTransform.translation - pivot
    local horizontal = math.sqrt(offset.x ^ 2 + offset.y ^ 2)
    local distance = offset:length()
    if horizontal < 0.001 or distance < 1 then return end

    local nominal = orbit.zoomDistance
    if not nominal then
        nominal = math.max(distance, orbit.clearDistance or getOrbitDistance(e.animationController))
        -- The native camera can already be against a wall on its original side.
        -- Keep the clear orbit radius available when the player turns away.
        local originalHit = nominal > distance + orbitClearance and
            findObstruction(orbit, pivot, offset * (1 / distance), nominal)
        if not originalHit or originalHit.distance > distance + 2 * orbitClearance then
            orbit.clearDistance = distance
            nominal = distance
        end
    end

    if not orbit.heading then
        orbit.heading = tes3vector3.new(offset.x, offset.y, 0) * (1 / horizontal)
    end
    if anchored or orbit.zoomDistance or math.abs(orbit.yaw) >= 0.001 then
        local heading = rotateYaw(orbit.heading, orbit.yaw)
        local ray = heading * (horizontal / distance) + up * (offset.z / distance)
        local hit = findObstruction(orbit, pivot, ray, nominal + orbitClearance)
        local radius = hit and math.min(nominal, math.max(1, hit.distance - orbitClearance)) or nominal
        e.cameraTransform.translation = pivot + ray * radius
    end
    lookAt(e, pivot - e.cameraTransform.translation, up)
end

local function getOrbitPivot(state, orbit, e, chest)
    if not state.beast then return chest end

    -- Keep the beast orbit over the seat through the hip movement in the
    -- transition and small native collision corrections during idle.
    local seat = state.location.position
    local actor = state.mobile.position
    local cameraPosition = e.cameraTransform.translation
    e.cameraTransform.translation = tes3vector3.new(
        cameraPosition.x + seat.x - actor.x,
        cameraPosition.y + seat.y - actor.y,
        cameraPosition.z
    )

    local height = chest.z
    if state.phase == "seated" then
        orbit.seatedHeight = orbit.seatedHeight or height
        height = orbit.seatedHeight
    end
    return tes3vector3.new(seat.x, seat.y, height)
end

function camera.update(state, e)
    -- First person uses the native world camera, arm camera and picking paths.
    if not tes3.is3rdPerson() then return end
    local look = state.look
    if look.inMenu or tes3ui.menuMode() then
        restorePickOrigins(state)
        if look.lastCameraTransform then
            e.cameraTransform = look.lastCameraTransform:copy()
            applyOrbitCamera(state, e)
            restorePickOrigins(state)
        end
        return
    end
    local body, _, head = getNodes()
    if not body or not head then
        restorePickOrigins(state)
        return
    end
    local view = look.orbit
    local mouseLookLocked = state.mobile.mouseLookDisabled
    look.ignoreMouseMovement = look.ignoreMouseMovement or look.mouseLookLocked or mouseLookLocked
    look.mouseLookLocked = mouseLookLocked
    if look.thirdPerson then
        local nativePitch = e.animationController.verticalRotation:toEulerXYZ().x
        if look.ignoreMouseMovement then
            if math.abs(nativePitch - view.pitch) > 0.00001 then
                setPitch(e.animationController, view.pitch)
            end
        else
            view.pitch = nativePitch
        end
        if not look.ignoreMouseMovement and not look.sampledYaw then
            local mouse = tes3.worldController.inputController.mouseState
            view.yaw = view.yaw + mouse.x * (state.previousSensitivityX or 0)
            view.yaw = math.atan2(math.sin(view.yaw), math.cos(view.yaw))
            look.sampledYaw = true
        end
    end

    local frozen = look.ignoreMouseMovement and look.lastCameraTransform
    if frozen then
        e.cameraTransform = frozen:copy()
    else
        local chest = body:getObjectByName("Bip01 Spine2") or head
        local pivot = getOrbitPivot(state, view, e, chest.worldTransform.translation)
        aimOrbit(e, view, pivot, tes3vector3.new(0, 0, 1), state.beast)
    end
    applyOrbitCamera(state, e)
end

return camera

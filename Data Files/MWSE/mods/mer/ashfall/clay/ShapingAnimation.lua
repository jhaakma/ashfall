local common = require("mer.ashfall.common.common")
local NormalsHack = require("mer.ashfall.clay.Util.NormalsHack")
local logger = common.createLogger("ShapingAnimation")

local ShapingAnimation = {}
local active

-- The wheel can have several forming stages. Only update visible morphs and
-- keep the sculpted normals at the open ends of its joined body sections.
function ShapingAnimation.prepareNormals(mesh)
    local stages = {}
    for shape in table.traverse{ mesh } do
        if shape:isInstanceOfType(tes3.niType.NiTriShape) then
            local controller = shape.controller
            while controller do
                if controller.active and controller:isInstanceOfType(tes3.niType.NiGeomMorpherController) then
                    local update = NormalsHack.prepare(shape.data, shape.name == "Forming Clay")
                    stages[#stages + 1] = { shape = shape, update = update }
                    break
                end
                controller = controller.nextController
            end
        end
    end
    assert(#stages > 0, "Missing shaping animation geometry")
    return function()
        for _, stage in ipairs(stages) do
            if not stage.shape.appCulled then
                stage.update()
                stage.shape.data:markAsChanged()
            end
        end
    end
end

function ShapingAnimation.createPreview(path, animated, worldScale)
    local mesh = assert(tes3.loadMesh(path, false), "Missing shaping animation mesh")
    if worldScale then mesh.scale = mesh.scale / worldScale end
    local controllers = {}
    local fixNormals = animated and ShapingAnimation.prepareNormals(mesh)
    if fixNormals then fixNormals() end
    for node in table.traverse{ mesh } do
        local controller = node.controller
        while controller do
            if controller.active then
                controllers[#controllers + 1] = controller
                if worldScale and animated then controller.frequency = 0 end
                controller.active = false
            end
            controller = controller.nextController
        end
    end
    mesh.name = "Ashfall_ClayMesh"
    return { mesh = mesh, controllers = controllers, fixNormals = fixNormals }
end

function ShapingAnimation.attachPreview(preview, parent, source)
    preview.parent = parent
    if source then
        preview.hidden = {}
        -- Snapshot original shapes before the overlay becomes a descendant.
        for shape in table.traverse{ source } do
            if shape:isInstanceOfType(tes3.niType.NiTriShape) then
                preview.hidden[shape] = shape.appCulled
                shape.appCulled = true
            end
        end
    end
    parent:attachChild(preview.mesh)
    parent:update()
    parent:updateEffects()
end

function ShapingAnimation.removePreview(preview, skipUpdate)
    local parent = preview and preview.parent
    if not parent then return end
    preview.parent = nil
    if preview.mesh.parent == parent then parent:detachChild(preview.mesh) end
    if preview.hidden then
        for shape, culled in pairs(preview.hidden) do shape.appCulled = culled end
        preview.hidden = nil
    end
    if not skipUpdate then
        parent:update()
        parent:updateEffects()
    end
end

local function blockSave()
    return false
end

local controlledFields = { "controlsDisabled", "jumpingDisabled", "attackDisabled", "magicDisabled" }

-- Play a non-spinning shape beside its original reference. The overlay is
-- visual only. Commit materials and create the result through the caller.
function ShapingAnimation.play(options)
    local reference = options.reference
    local scene = reference.sceneNode
    local mobile = tes3.mobilePlayer
    if active or not mobile or mobile.controlsDisabled or not scene or reference.deleted or reference.disabled then
        return false
    end

    local handle = tes3.makeSafeObjectHandle(reference)
    local parent = options.parent or scene
    local preview = options.preview
    local previousControls = {}
    local elapsed = 0
    local events = {}

    local function finish(success, changedSave)
        if active ~= events then return end
        active = nil
        for name, callback in pairs(events) do event.unregister(name, callback) end
        ShapingAnimation.removePreview(preview, not handle:valid() or reference.sceneNode ~= scene)
        if tes3.mobilePlayer == mobile then
            for field, value in pairs(previousControls) do mobile[field] = value end
        end
        options.onFinish(success, changedSave)
    end

    local function sample(progress)
        -- Drive the private overlay by real frame time, including in inventory.
        -- A fixed phase lets the renderer evaluate the same pose on its own clock.
        for _, controller in ipairs(preview.controllers) do
            controller.phase = controller.lowKeyFrame + progress * (controller.highKeyFrame - controller.lowKeyFrame)
        end
        preview.mesh:update{ controllers = true, time = elapsed }
        preview.fixNormals()
    end

    events.enterFrame = function(e)
        if active ~= events then return end
        if not handle:valid() or reference.deleted or reference.disabled or reference.sceneNode ~= scene then
            finish(false)
            return
        end
        if elapsed >= options.duration then
            finish(true)
            return
        end
        elapsed = math.min(elapsed + e.delta, options.duration)
        local ok, err = pcall(sample, elapsed / options.duration)
        if not ok then
            logger:error("Cannot update shaping animation %s: %s", options.path, err)
            finish(false)
        end
    end
    events.objectInvalidated = function(e)
        if e.object == reference then finish(false) end
    end
    events.cellChanged = function() finish(false) end
    events.load = function() finish(false, true) end
    events.save = blockSave

    active = events
    local ok, err = pcall(function()
        if preview then
            assert(preview.mesh.parent == parent, "Missing attached shaping preview")
        else
            preview = ShapingAnimation.createPreview(options.path, true, parent.worldTransform.scale)
            if options.prepareMesh then options.prepareMesh(preview.mesh) end
            ShapingAnimation.attachPreview(preview, parent, options.source)
        end
        preview.mesh.name = "Ashfall_ShapingAnimation"
        for _, controller in ipairs(preview.controllers) do
            controller.frequency = 0
            controller.active = true
        end
        sample(0)
        parent:update()
        parent:updateEffects()
        if not options.preserveControls then
            for _, field in ipairs(controlledFields) do
                previousControls[field] = mobile[field]
                mobile[field] = true
            end
        end
        for name, callback in pairs(events) do event.register(name, callback) end
    end)
    if not ok then
        logger:error("Cannot start shaping animation %s: %s", options.path, err)
        finish(false)
    end
    return ok
end

return ShapingAnimation

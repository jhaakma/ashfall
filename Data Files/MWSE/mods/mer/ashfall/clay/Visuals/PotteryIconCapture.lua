local defaultAngles = require("mer.ashfall.clay.tuning").iconOrientation
local Capture = {}
-- Leave room for the full world field of view around the subject.
local size = 256
local target
local pixelView
local rendering = false

local function makeStage(camera, mesh, decals, orientation)
    local subject = assert(tes3.loadMesh(mesh, false)):clone()
    -- The inactive effects can have much larger bounds than the vessel itself.
    -- The inventory's separate fill gauge represents contents.
    for _, name in ipairs({ "SWITCH_TEA", "SWITCH_STEW", "SWITCH_POT_STEAM", "SWITCH_KETTLE_STEAM", "SWITCH_FIRE" }) do
        local effect = subject:getObjectByName(name)
        if effect and effect.parent then
            effect.parent:detachChild(effect)
        end
    end
    for _, decal in ipairs(decals) do
        decal:applyDecal(subject)
    end
    subject:update()
    assert(subject.worldBoundRadius > 0, "Empty pottery mesh")

    -- In stage space X points right, Y away and Z up. Move the stage with the
    -- camera, leaving its parent, local transform and world transform untouched.
    local stage = niNode.new()
    local transform = camera.worldTransform
    stage.rotation = transform.rotation * tes3matrix33.new(0,1,0, 0,0,1, 1,0,0)
    stage.translation = transform.translation + camera.worldDirection * 180
    local pivot = niNode.new()
    local tilt = tes3matrix33.new()
    tilt:fromEulerXYZ(math.rad(orientation.x), math.rad(orientation.y), math.rad(orientation.z))
    pivot.rotation = tilt
    pivot.scale = 38 / subject.worldBoundRadius
    pivot.translation = tilt * subject.worldBoundOrigin * -pivot.scale
    pivot:attachChild(subject)
    stage:attachChild(pivot)

    local light = niPointLight.new()
    light.translation = tes3vector3.new(-70, -100, 100)
    light.ambient = tes3vector3.new(0.62, 0.62, 0.62)
    light.diffuse = tes3vector3.new(1, 1, 1)
    light:setAttenuationForRadius(600)
    stage:attachChild(light)
    light:attachAffectedNode(stage)
    stage:update()
    stage:updateEffects()
    stage:updateProperties()
    return stage
end

local function render(camera, stage)
    local scene = camera.scene
    local renderer = camera.renderer
    rendering = true
    local ok, err = pcall(function()
        assert(renderer:setRenderTarget(target), "Render target unavailable")
        camera.scene = stage
        camera:clear()
        -- Draw into the texture only. Swapping buffers here presents an extra
        -- frame to the player. Readback copies directly from the unbound target.
        camera:click()
    end)
    -- Restore the world before returning the renderer to the display target.
    -- Both cleanup steps run even when the offscreen draw fails.
    local sceneOK, sceneError = pcall(function() camera.scene = scene end)
    local reset, restored = pcall(renderer.setRenderTarget, renderer, nil)
    rendering = false
    assert(sceneOK, sceneError)
    assert(reset and restored, "Could not restore render target")
    assert(ok, err)
end

-- MWSE exposes no Lua pixel getter. Read the same 32-bit NiPixelData layout
-- used by Joy of Painting, keeping the owning userdata alive through sampling.
local function makeIcon(data, aspect)
    local ffi = require("ffi")
    local ptr = mwse.memory.convertFrom.niObject(data)
    pixelView = pixelView or ffi.typeof([[const struct {
        void *vtable;
        int refCount, format;
        unsigned int masks[4], bits, compare[2];
        void *palette;
        const unsigned char *pixels;
        const unsigned int *widths, *heights;
    } *]])
    local view = ffi.cast(pixelView, ptr)
    assert(data.bytesPerPixel == 4 and view.bits == 32 and view.pixels ~= nil)
    assert(view.widths[0] == size and view.heights[0] == size)
    local pixels = view.pixels
    local red = view.masks[0] == 255 and 0 or 2
    local blue = 2 - red
    local function visible(i)
        return pixels[i] ~= pixels[0] or pixels[i+1] ~= pixels[1] or pixels[i+2] ~= pixels[2]
    end

    -- Fit the visible silhouette, ignoring collision geometry and hidden parts.
    local left, top, right, bottom = size, size, -1, -1
    for y = 0, size-1 do
        for x = 0, size-1 do
            if visible((y*size+x)*4) then
                left, right = math.min(left, x), math.max(right, x)
                top, bottom = math.min(top, y), math.max(bottom, y)
            end
        end
    end
    if right < left or left == 0 or top == 0 or right == size-1 or bottom == size-1 then return end
    -- The square texture contains the full rectangular view. Correct its pixel
    -- aspect here instead of changing the camera's viewport or projection.
    local scaleY = math.max((right-left+1)*aspect, bottom-top+1) / 30
    local scaleX = scaleY / aspect
    local cx, cy = (left+right+1)/2, (top+bottom+1)/2
    local rgba = {}
    for y = 0, 31 do
        for x = 0, 31 do
            local r, g, b, n = 0, 0, 0, 0
            for sy = 0, 3 do
                local py = math.floor(cy + (y-16+(sy+0.5)/4)*scaleY)
                for sx = 0, 3 do
                    local px = math.floor(cx + (x-16+(sx+0.5)/4)*scaleX)
                    local i = (py*size+px)*4
                    if px >= left and px <= right and py >= top and py <= bottom and visible(i) then
                        r, g, b, n = r+pixels[i+red], g+pixels[i+1], b+pixels[i+blue], n+1
                    end
                end
            end
            local j = #rgba
            local divisor = math.max(1, n)
            rgba[j+1], rgba[j+2], rgba[j+3], rgba[j+4] = r/divisor, g/divisor, b/divisor, n*255/16
        end
    end
    local icon = niPixelData.new(32, 32)
    icon:setPixelsByte(rgba)
    return icon:createSourceTexture()
end

function Capture.capture(mesh, decals, orientation)
    if rendering then return end
    local camera = tes3.worldController.worldCamera.cameraData.camera
    if not camera or not camera.renderer or not camera.scene then return end
    local width, height = tes3ui.getViewportSize()
    if width <= 0 or height <= 0 then return end
    target = target or niRenderedTexture.create(size, size)
    if not target then return end
    local stage = makeStage(camera, mesh, decals, orientation or defaultAngles)
    render(camera, stage)
    local pixels = niPixelData.new(size, size)
    if target:readback(pixels) then
        return makeIcon(pixels, width / height)
    end
end

return Capture

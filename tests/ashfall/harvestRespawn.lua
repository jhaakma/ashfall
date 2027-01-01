-- Standalone LuaJIT regression for Ashfall's harvested-reference lifecycle.
-- Run from Data Files. The optional argument selects another Data Files root.
local dataFiles = arg[1] or "."
local function noop() end
local treeCell = { isInterior = false }
local nextExterior = { isInterior = false }
local interior = { isInterior = true }
local player = { cell = treeCell, position = 0 }
local handlers = {}
local modules = {
    ["mer.ashfall.config.staticConfigs"] = {},
    ["mer.ashfall.common.common"] = { createLogger = function() return { debug = noop } end },
    ["mer.ashfall.activators.Activator"] = { getForReference = function(ref) return { type = ref.kind } end },
}
local environment = setmetatable({
    tes3matrix33 = { new = function() return {} end },
    tes3 = { player = player, event = { referenceActivated = "referenceActivated", loaded = "loaded" } },
    event = { register = function(name, handler) handlers[name] = handler end },
}, { __index = _G })

function environment.require(name)
    if not modules[name] then
        local path = dataFiles .. "/MWSE/mods/" .. name:gsub("%.", "/") .. ".lua"
        modules[name] = setfenv(assert(loadfile(path)), environment)()
    end
    return modules[name]
end

local manager = environment.require("mer.ashfall.harvest.destructionManager")
local function addHarvestable(kind, position, hasScene)
    local reference = {
        kind = kind,
        cell = treeCell,
        position = { distance = function(_, target) return math.abs(position - target) end },
        data = { ashfallDestroyedHarvestable = true },
        disabled = true,
        sceneNode = hasScene and { getObjectByName = noop } or nil,
        enable = function(self)
            assert(self.disabled and not self.deleted)
            self.disabled = false
            return true
        end,
    }
    manager.destroyedHarvestables:addReference(reference)
    return reference
end

local tree = addHarvestable("woodSource", 0, false)
local rock = addHarvestable("stoneSource", 0, true)
local fallingTree = addHarvestable("resinSource", 0, true)
fallingTree.disabled = false
local invalidated = addHarvestable("woodSource", 0, false)
handlers.objectInvalidated{ object = invalidated }

player.cell = nextExterior
player.position = 4096
manager.updateDisabledHarvestables(true)
assert(tree.disabled, "A tree near the exterior boundary must stay down")
player.position = 4097
manager.updateDisabledHarvestables(true)
assert(not tree.disabled, "A tree beyond the threshold must return across exterior cells without a scene node")
assert(not tree.data.ashfallDestroyedHarvestable and not manager.destroyedHarvestables.references[tree])
assert(rock.disabled and fallingTree.data.ashfallDestroyedHarvestable and invalidated.disabled)

local otherSpaceTree = addHarvestable("resinSource", 0, false)
local disposedTree = addHarvestable("woodSource", 0, false)
disposedTree.deleted = true
player.cell = interior
player.position = 0
manager.updateDisabledHarvestables(true)
assert(not otherSpaceTree.disabled, "Different coordinate spaces must ignore the distance comparison")
assert(not manager.destroyedHarvestables.references[disposedTree])
assert(rock.disabled and fallingTree.data.ashfallDestroyedHarvestable)

fallingTree.disabled = true
player.cell = treeCell
player.position = 4097
manager.updateDisabledHarvestables()
assert(not fallingTree.disabled, "A completed fall must restore at the threshold")
assert(not rock.disabled, "The earlier same-cell timed rock restoration must still work")

print("Ashfall harvested-reference respawn regressions passed")

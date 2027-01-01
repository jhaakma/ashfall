local CraftingFramework = require("CraftingFramework")
local baking = require("mer.ashfall.clay.config").baking

local menuId = "ItemBrowserActivate:Misc"
local previewMesh = "ashfall\\clay\\dough_preview.nif"

local function useRawDoughPreview(menu)
    if not menu or not tes3.getFileExists("Meshes\\" .. previewMesh) then return end

    for _, recipe in ipairs(menu.recipes) do
        if recipe.craftable.id == baking.dough and not recipe.previewMesh and not recipe.previewImage then
            recipe.previewMesh = previewMesh
        end
    end
end

-- The world model uses its material alpha to reveal the crust as it bakes.
-- Show an opaque raw-dough model in Item Browser's composite preview.
event.register(menuId .. ":Registered", function(e)
    useRawDoughPreview(e.menuActivator)
end)
useRawDoughPreview(CraftingFramework.MenuActivator.get(menuId))

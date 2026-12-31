
-- Ashfall loads its integrations during initialized, so register here.
local RightClickMenuExit = include("mer.RightClickMenuExit")
if RightClickMenuExit and RightClickMenuExit.registerMenu then
    RightClickMenuExit.registerMenu{
        menuId = "Ashfall:DecorationMenu",
        buttonId = "Ashfall:DecorationMenuCancelButton",
    }
    RightClickMenuExit.registerMenu{
        menuId = "Ashfall:ShapingMenu",
        buttonId = "Ashfall:ShapingMenuCancelButton",
    }
end

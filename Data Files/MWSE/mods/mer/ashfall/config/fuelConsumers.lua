local OilLampRecords = require("mer.ashfall.clay.OilLampRecords")

return {
    byId = { [OilLampRecords.id] = OilLampRecords.fuel },
    rainBurnMultiplier = 1.4,
    thunderBurnMultiplier = 1.6,
}

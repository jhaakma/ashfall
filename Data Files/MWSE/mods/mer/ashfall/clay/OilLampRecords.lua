local OilLampRecords = {
    id = "ashfall_oillamp_clay_01",
    fuel = {
        capacity = 4,
        materials = { "lamp_oil", "resin" },
        burnMultiplier = 0.5,
        ignoresWeather = true,
        silent = true,
    },
}

function OilLampRecords.isOilLamp(item)
    return item ~= nil and item.id:lower() == OilLampRecords.id
end

return OilLampRecords

-- Vicemon: hands the creatures of .data/vicemon_custom.json to the mod.
-- VISE lets a script read one JSON file, the one with the script's own name.
-- This script never writes to it. Changes are read when the game starts.
vise.exports.provide("vicemon.custom.count", function(list: string)
    local t = vise.storage.get(list)
    return if type(t) == "table" then #t else -1
end)
vise.exports.provide("vicemon.custom.item", function(list: string, i: number)
    local t = vise.storage.get(list)
    return if type(t) == "table" then t[i] else nil
end)

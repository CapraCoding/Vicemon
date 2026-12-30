--!nonstrict
-- Vicemon: reads and checks the creatures, moves, regions and settings of the JSON files.
-- A mistake drops that one entry, with the reason in vise.log; the rest still loads.
local ANIMALS = require("vicemon_animals") :: { string }
local World = require("vicemon_world")
local Data = { creatures = {} :: { any }, by_id = {} :: any, moves = {} :: any, regions = {} :: any, problems = {} :: { string }, settings = {} :: any }
local FILES = { "base", "custom" } -- the later one wins where ids are the same
local BEATS = { neon = "mangrove", mangrove = "storm", storm = "neon" }
Data.TYPES = { neon = { 255, 92, 178, 1 }, storm = { 110, 170, 255, 1 }, mangrove = { 70, 205, 130, 1 }, wild = { 226, 206, 168, 1 } }

local function problem(s: string)
    table.insert(Data.problems, s)
    World.log("JSON: " .. s)
end
local function number(v: any, usual: number, lo: number, hi: number): number
    return if type(v) == "number" and v == v then math.clamp(v, lo, hi) else usual
end
local function hash(name: any): string?
    if type(name) ~= "string" or name == "" then return nil end
    if string.match(name, "^0[xX]%x+$") then return string.lower("0x" .. string.rep("0", 18 - #name) .. string.sub(name, 3)) end
    local ok, h = pcall(vise.mm3_64, string.lower(name))
    return if ok and type(h) == "string" then string.lower(h) else nil
end
Data.hash = hash

function Data.text(v: any, lang: string): string
    if type(v) == "table" then return tostring(v[lang] or v.en or v.pt or "?") end
    return tostring(v or "?")
end

local READ: any = {}
function READ.moves(m)
    m.power = number(m.power, 40, 0, 200)
    m.accuracy = number(m.accuracy, 100, 1, 100)
    m.type = if Data.TYPES[m.type] then m.type else "wild"
    if m.effect ~= nil and not ({ heal = 1, attack_up = 1, defense_up = 1, attack_down = 1, defense_down = 1 })[m.effect] then
        problem("move " .. m.id .. ": unknown effect " .. tostring(m.effect))
        m.effect = nil
    end
    m.amount = number(m.amount, 30, 1, 100)
    Data.moves[m.id] = m
end
function READ.settings(s) for k, v in s do Data.settings[k] = v end end
function READ.regions(r)
    if type(r.x) ~= "number" or type(r.y) ~= "number" then return problem("region " .. r.id .. " needs x and y") end
    r.radius = number(r.radius, 500, 20, 20000)
    Data.regions[r.id] = r
end
function READ.creatures(c)
    c.models = {}
    for _, name in (if type(c.model) == "table" then c.model else { c.model }) do
        local h = hash(name)
        if h then table.insert(c.models, h) end
    end
    if #c.models == 0 then return problem("creature " .. c.id .. " needs a model") end
    c.type = if Data.TYPES[c.type] then c.type else "wild"
    c.hp, c.attack = number(c.hp, 60, 5, 999), number(c.attack, 50, 5, 500)
    c.defense, c.speed = number(c.defense, 50, 5, 500), number(c.speed, 50, 1, 500)
    c.capture_difficulty = number(c.capture_difficulty, 4, 1, 10)
    local col = c.color
    c.color = if type(col) == "table" and #col >= 3 then { number(col[1], 255, 0, 255), number(col[2], 255, 0, 255), number(col[3], 255, 0, 255), 1 } else Data.TYPES[c.type]
    if type(c.moves) ~= "table" then c.moves = {} end
    local s = if type(c.spawn) == "table" then c.spawn else {}
    c.spawn = s
    s.chance = number(s.chance, 10, 0, 1000)
    s.level_min = math.floor(number(s.level_min, 2, 1, 100))
    s.level_max = math.floor(math.max(s.level_min, number(s.level_max, s.level_min + 3, 1, 100)))
    if type(s.regions) ~= "table" then s.regions = { s.regions or "any" } end
    if type(c.matches) ~= "table" then c.matches = {} end
    if c.when_hurt ~= nil and c.when_hurt ~= "fight" and c.when_hurt ~= "flee" then
        problem("creature " .. c.id .. ": when_hurt is \"fight\" or \"flee\"")
        c.when_hurt = nil
    end
    if not Data.by_id[c.id] then
        table.insert(Data.creatures, c)
    else
        for i, old in Data.creatures do if old.id == c.id then Data.creatures[i] = c end end
    end
    Data.by_id[c.id] = c
end

local function ask(name: string, ...): any
    local ok, v = pcall((vise :: any).exports.call, name, ...)
    return if ok then v else nil
end

-- False while the loader scripts aren't up yet.
function Data.load(): boolean
    for _, f in FILES do
        local ok, has = pcall((vise :: any).exports.has, "vicemon." .. f .. ".count")
        if not ok or has ~= true then return false end
    end
    for _, f in FILES do
        local file, any = "vicemon_" .. f .. ".json", false
        for _, list in { "settings", "moves", "regions", "creatures" } do
            local n = ask("vicemon." .. f .. ".count", list)
            if type(n) == "number" and n >= 0 then
                any = true
                for i = 1, n do
                    local e = ask("vicemon." .. f .. ".item", list, i)
                    if type(e) ~= "table" or type(e.id) ~= "string" then
                        problem(file .. ", " .. list .. " #" .. i .. ": no id")
                    else
                        READ[list](e)
                    end
                end
            end
        end
        if not any then problem(file .. " is missing or isn't valid JSON (a comma or a quote out of place?)") end
    end
    -- what the entries say about each other
    for _, c in Data.creatures do
        for i = #c.moves, 1, -1 do
            local m = c.moves[i]
            if type(m) ~= "table" or not Data.moves[m.move] then
                problem("creature " .. c.id .. ": unknown move " .. tostring(if type(m) == "table" then m.move else m))
                table.remove(c.moves, i)
            else
                m.level = number(m.level, 1, 1, 100)
            end
        end
        table.sort(c.moves, function(a, b) return a.level < b.level end)
        for _, r in c.spawn.regions do
            if r ~= "any" and not Data.regions[r] then problem("creature " .. c.id .. ": unknown region " .. tostring(r)) end
        end
        if c.evolves_to and not Data.by_id[c.evolves_to] then
            problem("creature " .. c.id .. ": evolves_to unknown " .. tostring(c.evolves_to))
            c.evolves_to = nil
        end
    end
    World.log(string.format("%d creatures, %d problems in the JSON files", #Data.creatures, #Data.problems))
    return true
end

-- The game model the creature shows up as: the first one this game has.
function Data.model(c): string?
    if c.good == nil then
        c.good = false
        for _, h in c.models do if World.has_model(h) then c.good = h break end end
        if not c.good then problem("creature " .. c.id .. ": the game has no model " .. tostring(if type(c.model) == "table" then c.model[1] else c.model)) end
    end
    return c.good or nil
end

local names: { [string]: string }? = nil
local function animal_name(h: string): string?
    if not names then
        names = {}
        for _, n in ANIMALS do
            local k = hash(n)
            if k then (names :: any)[k] = n end
        end
    end
    return (names :: any)[h]
end
-- Animals so small that a battle needs the camera close.
local SMALL = { "cra_", "crc_", "crr_iguana", "crr_snake", "crr_tur", "crr_tort", "crm_rat", "crm_mouse", "crm_squirrel", "crm_rabbit", "crm_bat", "crm_cat_",
    "crm_opossum", "crm_skunk", "crm_armadillo", "crm_muskrat", "crm_nutria", "crm_raccoon", "crm_otter", "crb_" }
local BIG_BIRDS = { "crb_dodo", "crb_flamingo", "crb_crane", "crb_heron", "crb_stork", "crb_pelican", "crb_swan", "crb_turkey", "crb_peafowl" }
function Data.small(h: string): boolean
    local n = animal_name(string.lower(h)) or ""
    for _, p in BIG_BIRDS do if string.sub(n, 1, #p) == p then return false end end
    for _, p in SMALL do if string.sub(n, 1, #p) == p then return true end end
    return false
end

-- Animals so long that they do not fit in the usual picture.
local BIG = { "crr_alligator", "crr_crocodile", "crr_caiman", "crm_bear", "crm_cattle", "crm_horse", "crm_manatee", "crm_dolphin", "crm_whale", "crm_tiger", "crm_deer" }
-- About half the length of an animal, in metres.
function Data.half(h: string): number
    local n = animal_name(string.lower(h)) or ""
    for _, p in BIG do if string.sub(n, 1, #p) == p then return if p == "crr_alligator" or p == "crr_crocodile" then 2.2 else 1.6 end end
    return if Data.small(h) then 0.4 else 0.6
end

-- Does it turn on you when you hurt it, or run? The JSON decides; else the kind of animal.
local FIERCE = { "crr_alligator", "crr_crocodile", "crr_caiman", "crr_snake", "crr_monitor", "crm_bear", "crm_boar", "crm_bobcat", "crm_panther", "crm_tiger", "crm_coyote", "crm_dog" }
function Data.fights(c, h: string): boolean
    if c.when_hurt then return c.when_hurt == "fight" end
    local n = animal_name(string.lower(h)) or ""
    for _, p in FIERCE do if string.sub(n, 1, #p) == p then return true end end
    return false
end

-- Which creature an animal of the game is: its own model, else the longest name start in "matches".
function Data.of_model(h: string): any
    for _, c in Data.creatures do if table.find(c.models, h) then return c end end
    local name, best, long = animal_name(h), nil, 0
    if not name then return nil end
    for _, c in Data.creatures do
        for _, m in c.matches do
            if type(m) == "string" and #m > long and string.sub(name, 1, #m) == m then best, long = c, #m end
        end
    end
    return best
end

function Data.here(c, x: number, y: number, hour: number): boolean
    local t = c.spawn.time
    local night = hour >= 20 or hour < 6
    if t == "night" and not night or t == "day" and night then return false end
    for _, r in c.spawn.regions do
        local g = Data.regions[r]
        if r == "any" or g and World.dist2d(x, y, g.x, g.y) <= g.radius then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Numbers of one creature: { id, model, level, xp, hp }
---------------------------------------------------------------------------
local function grown(base: number, level: number): number return base * (1 + 0.07 * (level - 1)) end
function Data.max_hp(m): number return math.floor(grown(Data.by_id[m.id].hp, m.level)) end
function Data.known(m): { any }
    local out = {}
    for _, k in Data.by_id[m.id].moves do if k.level <= m.level then table.insert(out, Data.moves[k.move]) end end
    while #out > 4 do table.remove(out, 1) end
    if #out == 0 then out[1] = { id = "bump", name = { en = "Bump", pt = "Trombada" }, power = 35, accuracy = 100, type = "wild" } end
    return out
end
function Data.new(c, model: string, level: number): any
    local m = { id = c.id, model = model, level = level, xp = 0, hp = 0 }
    m.hp = Data.max_hp(m)
    return m
end
Data.BEATS = BEATS
function Data.edge(attack: string, defend: string): number
    return if BEATS[attack] == defend then 1.5 elseif BEATS[defend] == attack then 0.67 else 1
end
-- a, d: { m, atk, def } where atk and def are battle boosts, 1 at the start
function Data.damage(move, a, d, luck: number): number
    local ca, cd = Data.by_id[a.m.id], Data.by_id[d.m.id]
    local own = if move.type == ca.type then 1.15 else 1
    local n = move.power * 0.34 * (ca.attack * a.atk) / (cd.defense * d.def) * (1 + 0.07 * (a.m.level - 1))
    return math.max(1, math.floor(n * own * Data.edge(move.type, cd.type) * luck))
end
function Data.catch(m): number
    local c = Data.by_id[m.id]
    local left = m.hp / Data.max_hp(m)
    return math.clamp((1 - 0.8 * left) * (1.08 - 0.09 * c.capture_difficulty), 0.02, 0.97)
end
function Data.next_xp(level: number): number return 20 + level * 14 end
-- Adds xp; returns levels gained and the creature it turned into, if it did.
function Data.gain(m, xp: number): (number, any)
    local ups, into = 0, nil
    m.xp += math.floor(xp)
    while m.level < 50 and m.xp >= Data.next_xp(m.level) do
        m.xp -= Data.next_xp(m.level)
        local before = Data.max_hp(m)
        m.level += 1
        ups += 1
        m.hp = math.min(Data.max_hp(m), m.hp + Data.max_hp(m) - before)
        local c = Data.by_id[m.id]
        local to = c.evolves_to and Data.by_id[c.evolves_to]
        if to and m.level >= number(c.evolves_at, 16, 2, 50) and Data.model(to) then
            local share = m.hp / Data.max_hp(m)
            m.id, m.model, into = to.id, Data.model(to) :: string, to
            m.hp = math.ceil(Data.max_hp(m) * share)
        end
    end
    return ups, into
end
return Data

--!nonstrict
-- Vicemon v0.2.2 - light creatures of Leonida: find, throw, battle, keep
-- Requires: VISE with vise-luau.asi, game build 1.0.2.1
-- Creatures, moves, regions and settings come from the JSON files in scripts\.data
-- (vicemon_base.json and vicemon_custom.json), read when the game starts.
-- An original game with original creatures. Nothing here touches story progress.
local VERSION = "0.2.2"
local NpcDirector = require("npc_director")
local WorldNav = require("world_nav")
local World = require("vicemon_world")
local Data = require("vicemon_data")
local Hud = require("vicemon_hud")
local Camera = require("vicemon_camera")
local Input = require("vicemon_input")
local App = require("vicemon_app")
local TEXT = require("vicemon_text") :: any
local call = vise.native.call
local log, step = World.log, World.step

-- what the jar looks like in the world: the first one this game has
local JARS = { "prop_am_drugs_jar_01a", "prop_am_disinfectant_jar_01a", "prop_am_cs_perfume_bottle_01a", "prop_am_flask_liquor_small_01a" }
local SPEED, LIFT, GRAVITY = 17, 3.2, 9.8 -- m/s
local TOUCH = 1.3            -- metres from an animal or person that count as a hit
local FAR, LEASH = 150, 70   -- a wild one is taken away; yours comes back by itself
local MOST = 40              -- creatures you can keep

local clock = 0.0
local LANG = "en"
local loaded, load_wait = false, 0.0
local cast = NpcDirector.Director.new({ default_cleanup_mode = "delete" })
local blips = WorldNav.BlipTracker.new()
local team: { any } = {}
local active = 1
local jar_model: string? = nil
local held = false            -- the jar is the selected item
local jar: any = nil          -- in the hand: { req, h, pinned }
local flying: any = nil       -- in the air
local out: any = nil          -- your creature in the world: { ped, m }
local beam: any = nil         -- the light that carries it home
local wild: { any } = {}      -- made by us: { ped, c, model, level, blip }
local battle: any = nil
local next_wild, making, spawning = 5.0, false, 0
local quiet_until = 0.0
local jar_out = false
local info = { tags_mine = true, tags_wild = true } -- name, level and health over the creatures, from the app
local aiming = false          -- the throw button is held: the arc shows
local met: { [string]: boolean } = {} -- creatures seen in a battle, for the diary

local function tr(key: string, ...): string
    local s = TEXT[LANG][key] or TEXT.en[key] or key
    return if select("#", ...) > 0 then string.format(s, ...) else s
end
local function say(msg: string, ms: number?)
    log(msg)
    pcall(function() vise.subtitle.show(msg, ms or 3500) end)
end
local function cname(id: string): string return Data.text(Data.by_id[id].name, LANG) end
local function type_name(t: string): string return tr(if t == "wild" then "wildtype" else t) end

local function save()
    pcall(vise.storage.set, "team", team)
    pcall(vise.storage.set, "active", active)
    pcall(vise.storage.set, "met", met)
end
local function read_save()
    local ok, t = pcall(vise.storage.get, "team")
    if ok and type(t) == "table" then
        for _, m in t do
            -- a creature taken out of the JSON waits in the save, unseen
            if type(m) == "table" and type(m.id) == "string" then table.insert(team, m) end
        end
    end
    local oka, a = pcall(vise.storage.get, "active")
    if oka and type(a) == "number" then active = a end
    for k in info do
        local oki, v = pcall(vise.storage.get, k)
        if oki and v == false then info[k] = false end
    end
    local okm, s = pcall(vise.storage.get, "met")
    if okm and type(s) == "table" then for k, v in s do if type(k) == "string" and v == true then met[k] = true end end end
    for _, m in team do met[m.id] = true end
end
local function usable(i: number): boolean
    local m = team[i]
    return m ~= nil and Data.by_id[m.id] ~= nil
end
local function turn(dir: number)
    for _ = 1, #team do
        active = (active - 1 + dir) % #team + 1
        if usable(active) then break end
    end
end

local PT: { [number]: boolean } = {}
for _, n in { "pt", "pt-br", "pt_br", "pt-pt", "portuguese", "brazilian" } do PT[vise.joaat(n)] = true end
local function detect_lang()
    local l = Data.settings.language
    if TEXT[l] then LANG = l return end
    local ok, h = pcall(call, "LOCALIZATION::GET_CURRENT_LANGUAGE", "->u32")
    LANG = if ok and type(h) == "number" and PT[h % 4294967296] then "pt" else "en"
end
local function in_mission(): boolean
    local api = (vise :: any).story
    if type(api) == "table" and type(api.is_mission_active) == "function" then
        local ok, on = pcall(api.is_mission_active)
        return ok and on == true
    end
    return false
end
local function phone_open(): boolean
    local ok, v = pcall(function() return (vise :: any).gameui.phone.is_open() end)
    return ok and v == true
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------
local was: { [string]: boolean } = {}
local function fresh(id: string, down: boolean): boolean
    local before = was[id]
    was[id] = down
    return down and not before
end
local function key(k: string): boolean
    local ok, v = pcall(vise.input.is_down, k)
    return ok and v == true
end
local function pad(b: string): boolean
    local ok, v = pcall(vise.input.pad_is_down, b)
    return ok and v == true
end
local function read_buttons(): any
    local s = Data.settings
    local combo = type(s.pad) == "table" and #s.pad > 0
    if combo then for _, b in s.pad do combo = combo and pad(b) end end
    local shift = pad("LB") -- the weapon wheel is open: the arrows are not ours
    return {
        select = fresh("select", key(s.key or "K") or combo == true),
        throw = fresh("throw", key("X") or pad("X")), holding = was.throw,
        sight = key("RMB") or pad("LT"),
        attack = fresh("attack", key("LMB") or pad("RT")),
        left = fresh("left", key("LEFT") or pad("DPAD_LEFT") and not shift),
        right = fresh("right", key("RIGHT") or pad("DPAD_RIGHT") and not shift),
        where = fresh("where", key("F7")),
    }
end

---------------------------------------------------------------------------
-- The jar
---------------------------------------------------------------------------
local function drop_jar()
    local j = jar
    jar = nil
    if not j then return end
    if j.req then World.unwant(j.req) elseif j.h then World.delete_object(j.h) end
end
local function put_away()
    held, aiming = false, false
    drop_jar()
end
local function tick_jar(me, x: number, y: number, z: number)
    if not jar then
        if not jar_model or clock < (quiet_until or 0) then return end
        local req = World.object(jar_model, x, y, z + 1.2)
        jar = { req = req, at = clock, none = req == nil }
        if req and not jar_out then
            jar_out = true -- if the script stops before the jar is gone, the next run looks for it
            pcall(vise.storage.set, "jar_out", true)
        end
    end
    if jar.req then
        local state, h = World.object_ready(jar.req)
        if state == "wait" then
            if clock - jar.at < 4 then return end
            World.unwant(jar.req)
        end
        jar.req = nil
        if state == "ready" then
            jar.h = h
            jar.pinned = World.hold(h, me)
            log(if jar.pinned then "the jar is in the hand" else "no hand bone: the jar floats beside you")
        else
            log("no jar object: only its light")
            jar.none = true
        end
    end
    if jar.h and not World.exists(jar.h) then jar = nil return end
    local fx, fy = World.aim()
    local c = if usable(active) then Data.by_id[team[active].id].color else { 255, 190, 92 }
    local jx, jy, jz = x + fy * 0.35 + fx * 0.25, y - fx * 0.35 + fy * 0.25, z + 0.1
    if jar.h then
        if jar.pinned then
            local ax, ay, az = World.coords(jar.h)
            if ax then jx, jy, jz = ax, ay, az :: number end
        else
            World.move(jar.h, jx, jy, jz)
        end
    end
    World.light(jx, jy, jz, c, 2.5, 2 + math.sin(clock * 3) * 0.5)
end

-- Where a jar thrown now starts (by the right hand) and its speed.
local function launch(x: number, y: number, z: number): any
    local fx, fy, fz = World.aim()
    local l = math.max(0.1, math.sqrt(fx * fx + fy * fy))
    return { x = x + fx / l * 0.45 + fy / l * 0.32, y = y + fy / l * 0.45 - fx / l * 0.32, z = z + 0.35, vx = fx * SPEED, vy = fy * SPEED, vz = fz * SPEED + LIFT }
end

-- The living thing closest to the path o -> f, when the jar touches it.
local function touched(list: { any }, ox: number, oy: number, oz: number, x: number, y: number, z: number, me): any
    for _, p in list do
        if p.h ~= me and not (out and p.h == out.ped) then
            local dx, dy, dz = x - ox, y - oy, z - oz
            local l = dx * dx + dy * dy + dz * dz
            local k = if l > 0 then math.clamp(((p.x - ox) * dx + (p.y - oy) * dy + (p.z - oz) * dz) / l, 0, 1) else 0
            if World.dist3d(ox + dx * k, oy + dy * k, oz + dz * k, p.x, p.y, p.z) < TOUCH then return p end
        end
    end
    return nil
end

-- Puts f where its path o -> f crosses the ground g.
local function cross(f, ox: number, oy: number, oz: number, g: number)
    local q = if oz > f.z then math.clamp((oz - g) / (oz - f.z), 0, 1) else 1
    f.x, f.y, f.z = ox + (f.x - ox) * q, oy + (f.y - oy) * q, g
end

local foe_of: any
local near: { any } = {}
local near_at = -1.0
local STEP = 0.06 -- seconds between two dots
-- The same path as tick_flight, ahead of time: { dots, ring, color, name, at, x, y, z }.
-- It knows the ground, low walls, people and animals, not tall walls.
local function foresee(me, x: number, y: number, z: number): any
    if clock - near_at > 0.15 then near, near_at = World.around(x, y, z, 45), clock end
    local f = launch(x, y, z)
    local a: any = { dots = {}, ring = {}, color = { 244, 240, 226, 1 } }
    for i = 1, 60 do
        local ox, oy, oz = f.x, f.y, f.z
        f.x += f.vx * STEP
        f.y += f.vy * STEP
        f.z += f.vz * STEP - GRAVITY * STEP * STEP / 2
        f.vz -= GRAVITY * STEP
        local p = touched(near, ox, oy, oz, f.x, f.y, f.z, me)
        local g = if p then nil else World.below(f.x, f.y, math.max(oz, f.z))
        if g and f.z <= g + 0.12 then
            -- back to where it crosses the ground, not the end of this step
            cross(f, ox, oy, oz, g)
        else
            g = nil
        end
        for k = 1, if i > 1 and #a.dots < 56 then 2 else 0 do
            local q = k / 2
            local u, v = World.on_screen(ox + (f.x - ox) * q, oy + (f.y - oy) * q, oz + (f.z - oz) * q)
            if u then table.insert(a.dots, { u, v }) end
        end
        if p or g then
            a.x, a.y, a.z = f.x, f.y, f.z
            if p then
                a.x, a.y, a.z = p.x, p.y, p.z
                local foe = foe_of(p.h)
                if foe then
                    a.color, a.name = { 98, 226, 142, 1 }, cname(foe.c.id)
                    local u, v = World.on_screen(p.x, p.y, p.z)
                    for k = 1, 4 do -- on to the animal itself
                        local q = k / 4
                        local du, dv = World.on_screen(f.x + (p.x - f.x) * q, f.y + (p.y - f.y) * q, f.z + (p.z - f.z) * q)
                        if du then table.insert(a.dots, { du, dv }) end
                    end
                    a.at = if u then { u, v } else nil
                else
                    a.color = { 255, 120, 96, 1 }
                end
            end
            for n = 1, 18 do
                local t = n / 18 * math.pi * 2
                local u, v = World.on_screen(a.x + math.cos(t) * 0.7, a.y + math.sin(t) * 0.7, a.z + 0.05)
                if u then table.insert(a.ring, { u, v }) end
            end
            World.light(a.x, a.y, a.z + 0.4, a.color, 2.5, 5)
            break
        end
    end
    return a
end

-- While aiming on foot and standing, you turn to where the camera looks.
local function turn_to_aim(me, x: number, y: number, dt: number)
    if World.speed(me) > 0.6 then return end
    local fx, fy = World.aim()
    local ok, now = pcall(call, "ENTITY::GET_ENTITY_HEADING", "h->f32", me)
    if not ok or type(now) ~= "number" or now ~= now then return end
    local off = (WorldNav.heading_between(x, y, x + fx, y + fy) - now + math.pi) % (math.pi * 2) - math.pi
    if math.abs(off) > 0.06 then World.face(me, now + math.clamp(off, -dt * 9, dt * 9)) end
end

local function throw(me, x: number, y: number, z: number)
    local fx, fy = World.aim()
    local s = launch(x, y, z)
    local seen = foresee(me, x, y, z)
    aiming = false
    local f = {
        m = team[active], t = 0, h = jar and jar.h, me = me,
        x = s.x, y = s.y, z = s.z, vx = s.vx, vy = s.vy, vz = s.vz, seen = if seen.x then seen else nil,
    }
    if jar and jar.req then World.unwant(jar.req) end
    jar = nil
    quiet_until = clock + 0.8
    step("throw")
    if f.h then
        World.let_go(f.h)
        World.move(f.h, f.x, f.y, f.z)
        World.velocity(f.h, f.vx, f.vy, f.vz)
    end
    pcall(World.face, me, WorldNav.heading_between(x, y, x + fx, y + fy))
    World.rumble(90, 110)
    flying = f
end

local start_battle: any

-- The jar opens: your creature stands where it landed, or faces the animal that was hit.
local function open_jar(f, x: number, y: number, z: number, foe: any)
    if f.h then World.delete_object(f.h) end
    flying = nil
    if spawning > 0 then return end
    spawning = 1
    local px, py = World.coords(f.me)
    local gz = World.ground(x, y, z + 1) or z
    if foe then
        -- a few steps back from it, on your side
        local fx, fy, fz = World.coords(foe.ped)
        if fx and px then
            local d = math.max(0.1, World.dist2d(fx, fy, px, py))
            local gap = math.min(3.4, math.max(2.2, d - 0.8))
            x, y = fx + (px - fx) / d * gap, fy + (py - fy) / d * gap
            local g = World.ground(x, y, fz + 1.5)
            gz = if g and math.abs(g - fz) < 2 then g else fz
        end
        World.stay(foe.ped)
    end
    local m = f.m
    step("create your creature")
    cast:spawn_async({
        model = m.model, x = x, y = y, z = gz + 0.3, snap_ground = false, block_non_temp_events = true, invincible = true,
        heading = if px then WorldNav.heading_between(x, y, px, py) else 0, async_candidates = World.peds_near, timeout_ms = 6000,
    }, function(ped, err)
        spawning = 0
        if not ped then log("your creature was not made: " .. tostring(err)) return end
        World.calm(ped)
        World.stay(ped)
        out = { ped = ped, m = m, at = clock }
        if foe and World.exists(foe.ped) and not World.dead(foe.ped) and World.player() then
            start_battle(foe)
        else
            say(tr("out", cname(m.id)), 2500)
        end
    end)
end

local function wild_of(ped): any
    for _, w in wild do if w.ped == ped then return w end end
    return nil
end
-- What a hit animal is in a battle; nil for people, and for animals of missions and other mods.
function foe_of(ped): any
    local w = wild_of(ped)
    if w then return w end
    if not World.is_animal(ped) or World.taken(ped) then return nil end
    local model = World.model(ped)
    local c = model and Data.of_model(model)
    if not c then return nil end
    return { ped = ped, c = c, model = model, level = math.random(c.spawn.level_min, c.spawn.level_max), ambient = true }
end

local function tick_flight(dt: number)
    local f = flying
    f.t += dt
    local ox, oy, oz = f.x, f.y, f.z
    f.x += f.vx * dt
    f.y += f.vy * dt
    f.z += f.vz * dt - GRAVITY * dt * dt / 2 -- exact for any dt, so the arc and the jar agree
    f.vz -= GRAVITY * dt
    local hit = false
    if f.h then
        local x, y, z = World.coords(f.h)
        if x then
            -- off its path, or stopped by something: it touched the map
            if f.t > 0.12 and (World.collided(f.h) or World.dist3d(x, y, z, f.x, f.y, f.z) > 1.6) then hit = true end
            f.x, f.y, f.z = x, y, z :: number
        else
            f.h = nil
        end
    end
    World.light(f.x, f.y, f.z, Data.by_id[f.m.id].color, 5, 7)
    -- the closest living thing to the path of this tick
    local p = touched(World.around(f.x, f.y, f.z, TOUCH + 2), ox, oy, oz, f.x, f.y, f.z, f.me)
    if p then
        local foe = foe_of(p.h)
        log(if foe then "the jar hit an animal: " .. foe.c.id else "the jar hit someone")
        open_jar(f, f.x, f.y, f.z, foe)
        return
    end
    local g = World.below(f.x, f.y, math.max(oz, f.z))
    if g and f.z <= g + 0.12 then
        hit = true
        cross(f, ox, oy, oz, g)
    end
    if hit then
        log(string.format("the jar landed after %.1f s, %s from the arc's end", f.t, if f.seen then string.format("%.1f m", World.dist2d(f.x, f.y, f.seen.x, f.seen.y)) else "far"))
        open_jar(f, f.x, f.y, f.z, nil)
    elseif f.t > 4 then
        if f.h then World.delete_object(f.h) end
        flying = nil
    end
end

local function call_back(quiet: boolean?)
    local o = out
    out = nil
    if not o then return end
    local x, y, z = nil, nil, nil
    if World.exists(o.ped) then x, y, z = World.coords(o.ped) end
    step("your creature comes back")
    cast:delete(o.ped)
    if x then beam = { x = x, y = y, z = z, t = 0, c = Data.by_id[o.m.id].color } end
    if not quiet then say(tr("returned", cname(o.m.id)), 2000) end
end
local function tick_beam(dt: number, x: number, y: number, z: number)
    local b = beam
    b.t += dt
    local k = math.min(1, b.t / 0.45)
    for i = 0, 3 do
        local q = math.clamp(k - i * 0.09, 0, 1)
        World.light(b.x + (x - b.x) * q, b.y + (y - b.y) * q, b.z + (z + 0.3 - b.z) * q, b.c, 3, 7 - i)
    end
    if k >= 1 then beam = nil end
end

---------------------------------------------------------------------------
-- Wild ones
---------------------------------------------------------------------------
local function forget(w, delete: boolean)
    local i = table.find(wild, w)
    if i then table.remove(wild, i) end
    if w.blip then blips:remove_blip(w.blip) end
    if delete and not w.ambient then cast:delete(w.ped) end
end
local function pick_wild(x: number, y: number): (any, string?)
    local hour, list, all = World.hour(), {}, 0
    for _, c in Data.creatures do
        if c.spawn.chance > 0 and Data.here(c, x, y, hour) and Data.model(c) then
            table.insert(list, c)
            all += c.spawn.chance
        end
    end
    local r = math.random() * all
    for _, c in list do
        r -= c.spawn.chance
        if r <= 0 then return c, Data.model(c) end
    end
    return nil, nil
end
local function tick_wild(x: number, y: number, z: number)
    for i = #wild, 1, -1 do
        local w = wild[i]
        local wx, wy, wz = nil, nil, nil
        if World.exists(w.ped) and not World.dead(w.ped) then wx, wy, wz = World.coords(w.ped) end
        if not wx then
            forget(w, World.exists(w.ped))
        elseif World.dist2d(x, y, wx, wy) > FAR then
            forget(w, true)
        elseif World.dist2d(x, y, wx, wy) < 60 then
            World.light(wx, wy, wz + 0.5, w.c.color, 4, 3 + math.sin(clock * 2.5 + i))
        end
    end
    if clock < next_wild or making or in_mission() then return end
    local s = Data.settings
    next_wild = clock + (if type(s.spawn_seconds) == "number" then math.clamp(s.spawn_seconds, 3, 3600) else 20)
    if #wild >= (if type(s.wild_near) == "number" then math.clamp(s.wild_near, 0, 8) else 3) then return end
    local c, model = pick_wild(x, y)
    if not c then return end
    local spot = World.wild_spot(x, y, z, 28, 60)
    if not spot then return end
    making = true
    step("create a wild creature")
    local level = math.random(c.spawn.level_min, c.spawn.level_max)
    cast:spawn_async({
        model = model, x = spot.x, y = spot.y, z = spot.z + 0.3, snap_ground = false, heading = math.random() * 6.2,
        block_non_temp_events = true, async_candidates = World.peds_near, timeout_ms = 6000,
    }, function(ped, err)
        making = false
        if not ped then log("wild " .. c.id .. " not made: " .. tostring(err)) return end
        pcall(call, "TASK::TASK_WANDER_IN_AREA", "h,v3,f32,f32,f32,b->", ped, spot.x, spot.y, spot.z, 14.0, 3.0, 6.0, false)
        local w = { ped = ped, c = c, model = model, level = level, m = Data.new(c, model :: string, level) }
        w.blip = blips:add_entity_blip(ped, { color = WorldNav.COLORS.YELLOW, scale = 0.7 })
        table.insert(wild, w)
        log(string.format("wild %s, level %d", c.id, level))
    end)
end

---------------------------------------------------------------------------
-- Battle. The world's time nearly stops; the two animals are moved by us, in real time.
---------------------------------------------------------------------------
local function side(ped, m): any
    local x, y, z = World.coords(ped)
    return { ped = ped, m = m, atk = 1, def = 1, x = x or 0, y = y or 0, z = z or 0 }
end
local function show(b, text: string, time: number?, after: (() -> ())?)
    table.insert(b.queue, { text = text, time = time or 1.5, after = after })
end
local function pose(b, s, other)
    -- a step of life while waiting, a lunge when attacking, a shake when hit
    local dx, dy = other.x - s.x, other.y - s.y
    local d = math.max(0.1, math.sqrt(dx * dx + dy * dy))
    dx, dy = dx / d, dy / d
    local ahead, up, aside, spin = 0, math.abs(math.sin(b.t * 3 + (if s == b.foe then 1.4 else 0))) * 0.05, math.sin(b.t * 1.7) * 0.04, 0
    if s.lunge then
        local k = s.lunge
        ahead = if k < 0.25 then -k * 1.2 else math.sin((k - 0.25) / 0.75 * math.pi) * (d - 0.9)
        up += if k < 0.25 then 0 else math.sin((k - 0.25) / 0.75 * math.pi) * 0.55
    end
    if s.show_off then up += math.abs(math.sin(s.show_off * math.pi * 3)) * 0.35 spin = s.show_off * math.pi * 2 end
    if s.hurt then aside += math.sin(s.hurt * 60) * 0.14 * (1 - s.hurt) ahead -= 0.35 * math.sin(s.hurt * math.pi) end
    if s.down then up = -0.25 * math.min(1, s.down) end
    World.move(s.ped, s.x + dx * ahead - dy * aside, s.y + dy * ahead + dx * aside, s.z + up)
    World.face(s.ped, WorldNav.heading_between(s.x, s.y, other.x, other.y) + spin)
end

local function end_battle()
    local b = battle
    battle = nil
    step("battle over")
    World.time(1)
    Camera.stop()
    if not b then return end
    for _, s in { b.mine, b.foe } do
        if World.exists(s.ped) then
            World.move(s.ped, s.x, s.y, s.z)
            World.freeze(s.ped, false)
        end
    end
    local me = World.player()
    if me then
        World.freeze(me, false)
        World.invincible(me, false)
    end
    if b.w.ambient and World.exists(b.foe.ped) then World.invincible(b.foe.ped, false) end
    Input.settle()
    for _, k in { "throw", "attack", "left", "right" } do was[k] = true end
    save()
end

-- Where the camera looks and from how far: close, and nearer the small one, when one of the two is small.
local function framing(b): (number, number, number, number, number)
    local m, f = Data.small(b.mine.m.model), Data.small(b.foe.m.model)
    local k = if m == f then 0.5 elseif m then 0.42 else 0.58
    local near = m or f
    return b.mine.x + (b.foe.x - b.mine.x) * k, b.mine.y + (b.foe.y - b.mine.y) * k, b.mine.z + (b.foe.z - b.mine.z) * k,
        if near then 3.4 else 4.8, if near then 1.35 else 1.7
end

function start_battle(w)
    local me = World.player()
    if not me or not out then return end
    w.m = w.m or Data.new(w.c, w.model, w.level)
    local b = { w = w, mine = side(out.ped, out.m), foe = side(w.ped, w.m), t = 0, queue = {}, pick = 1, menu = "main", turn = nil, last = {}, used = { [out.m] = true } }
    battle = b
    drop_jar() -- a new one may have been on its way to the hand
    met[w.c.id] = true
    App.close()
    Hud.reset()
    log(string.format("battle: %s level %d against %s level %d", out.m.id, out.m.level, w.c.id, w.m.level))
    for _, s in { b.mine, b.foe } do
        World.invincible(s.ped, true)
        World.freeze(s.ped, true)
    end
    World.freeze(me, true)
    World.invincible(me, true)
    World.time(0.05)
    local mx, my, mz, r, h = framing(b)
    -- your creature on the left of the picture
    local line = math.atan2(b.foe.y - b.mine.y, b.foe.x - b.mine.x)
    Camera.start(mx, my, mz, line - math.pi / 2, r, h)
    Input.settle()
    show(b, tr("met", cname(w.c.id), w.m.level), 1.8)
end

local function reward(b, share: number)
    local xp = math.floor((14 + b.foe.m.level * 9) * share)
    local m = b.mine.m
    show(b, tr("xp", xp), 1.3)
    local before = cname(m.id)
    local ups, into = Data.gain(m, xp)
    if ups > 0 then show(b, tr("level", before, m.level), 1.8) end
    if into then show(b, tr("evolved", before, cname(m.id)), 2.4) end
end
local function finish(b, how: string)
    show(b, "", 0.05, function()
        end_battle()
        if how == "won" or how == "caught" then
            local w = b.w
            forget(w, true)
            if w.ambient then
                -- not made by us: a caught one leaves; a beaten one runs along
                if how == "caught" then
                    pcall(call, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", w.ped, true, true)
                    local h = buffer.create(16)
                    buffer.writestring(h, 0, w.ped, 16)
                    pcall(call, "PED::DELETE_PED", "buf->", h)
                end
            end
            call_back(true)
        elseif how == "lost" then
            forget(b.w, true)
            call_back(true)
        else
            call_back(true)
        end
        next_wild = math.max(next_wild, clock + 8)
    end)
end

local function strike(b, from, to, move)
    local who = cname(from.m.id)
    show(b, tr("uses", who, Data.text(move.name, LANG)), 1.15, function()
        if math.random(100) > move.accuracy then
            table.insert(b.queue, 1, { text = tr("miss"), time = 1.2 })
            return
        end
        local note = nil
        if move.power > 0 then
            local n = Data.damage(move, from, to, 0.88 + math.random() * 0.12)
            to.m.hp = math.max(0, to.m.hp - n)
            to.hurt = 0
            to.glow = Data.TYPES[move.type]
            World.rumble(160, 160)
            local edge = Data.edge(move.type, Data.by_id[to.m.id].type)
            note = if edge > 1 then tr("strong") elseif edge < 1 then tr("soft") else nil
        end
        local k = move.amount / 100
        if move.effect == "heal" then
            from.m.hp = math.min(Data.max_hp(from.m), from.m.hp + math.floor(Data.max_hp(from.m) * k))
            note = tr("healed", who)
        elseif move.effect == "attack_up" or move.effect == "defense_up" then
            local f = if move.effect == "attack_up" then "atk" else "def"
            from[f] = math.min(2, from[f] * (1 + k))
            note = tr("up", who)
        elseif move.effect == "attack_down" or move.effect == "defense_down" then
            local f = if move.effect == "attack_down" then "atk" else "def"
            to[f] = math.max(0.5, to[f] * (1 - k))
            note = tr("down", cname(to.m.id))
        end
        table.insert(b.queue, 1, { text = note or "", time = if note then 1.3 else 0.8 })
    end)
    local item = b.queue[#b.queue]
    item.who, item.kind = from, if move.power > 0 then "lunge" else "show_off"
end

local function check_down(b): boolean
    if b.foe.m.hp <= 0 then
        b.foe.down = 0
        show(b, tr("won", cname(b.foe.m.id)), 1.8)
        reward(b, 1)
        finish(b, "won")
        return true
    elseif b.mine.m.hp <= 0 then
        b.mine.down = 0
        show(b, tr("lost", cname(b.mine.m.id)), 1.6)
        for i, m in team do
            if usable(i) and m.hp > 0 then
                b.after = "swap"
                b.forced = true
                return true
            end
        end
        show(b, tr("all_lost"), 2)
        finish(b, "lost")
        return true
    end
    return false
end

local function foe_acts(b)
    local moves = Data.known(b.foe.m)
    strike(b, b.foe, b.mine, moves[math.random(#moves)])
    b.after = "check"
end
local function fight(b, move)
    local mine, foe = Data.by_id[b.mine.m.id].speed * b.mine.m.level ^ 0.3, Data.by_id[b.foe.m.id].speed * b.foe.m.level ^ 0.3
    if mine >= foe then
        strike(b, b.mine, b.foe, move)
        b.after = "foe"
    else
        strike(b, b.foe, b.mine, Data.known(b.foe.m)[math.random(#Data.known(b.foe.m))])
        b.after, b.reply = "mine", move
    end
end
local function capture(b)
    if #team >= MOST then show(b, tr("full"), 1.5) return end
    local odds = Data.catch(b.foe.m)
    local got = math.random() < odds
    log(string.format("jar thrown at %s: %.0f%%, %s", b.foe.m.id, odds * 100, if got then "caught" else "not caught"))
    show(b, tr("tries"), if got then 2.4 else 0.9 + math.random() * 1.4, function()
        if got then
            local m = b.foe.m
            m.hp = math.max(m.hp, math.floor(Data.max_hp(m) * 0.5))
            table.insert(team, m)
            show(b, tr("caught", cname(m.id)), 2.2)
            reward(b, 0.7)
            finish(b, "caught")
        else
            show(b, tr("broke", cname(b.foe.m.id)), 1.4)
            foe_acts(b)
        end
    end)
    b.queue[#b.queue].jar = true
end
-- The menu opens on the move this creature used last in this battle; it still has to be confirmed.
local function first_pick(b): number
    for i, m in Data.known(b.mine.m) do if m.id == b.last[b.mine.m] then return i end end
    return 1
end
-- Another one takes the place: same spot, new animal.
local function swap(b, i: number)
    local m, old = team[i], b.mine
    active = i
    b.waiting = true
    b.old = old.ped
    World.freeze(old.ped, false)
    cast:delete(old.ped)
    show(b, tr("go", cname(m.id)), 1.4)
    local function put(ped)
        b.waiting = false
        if battle ~= b then if ped then cast:delete(ped) end return end
        if not ped then
            log("the next creature was not made")
            out = nil
            b.queue = {}
            finish(b, "ran")
            return
        end
        out = { ped = ped, m = m, at = clock }
        World.calm(ped)
        World.invincible(ped, true)
        World.freeze(ped, true)
        b.mine = { ped = ped, m = m, atk = 1, def = 1, x = old.x, y = old.y, z = old.z }
        b.pick = first_pick(b)
        if not b.forced then foe_acts(b) end
        b.forced = false
    end
    step("change creature")
    cast:spawn_async({
        model = m.model, x = old.x, y = old.y, z = old.z, snap_ground = false, block_non_temp_events = true, invincible = true,
        heading = 0, async_candidates = World.peds_near, timeout_ms = 6000,
    }, put)
end

local function menu_rows(b): { any }
    local rows = {}
    if b.menu == "swap" then
        for i, m in team do
            if usable(i) and m ~= b.mine.m and m.hp > 0 then
                table.insert(rows, { cname(m.id), tr("level_short", m.level), Data.by_id[m.id].color, act = "to", i = i })
            end
        end
        -- six around the pick
        return rows
    end
    for _, m in Data.known(b.mine.m) do table.insert(rows, { Data.text(m.name, LANG), type_name(m.type), Data.TYPES[m.type], act = "move", move = m }) end
    table.insert(rows, { tr("m_capture"), tr("chance", math.floor(Data.catch(b.foe.m) * 100 + 0.5)), act = "capture" })
    table.insert(rows, { tr("m_swap"), act = "swap" })
    table.insert(rows, { tr("m_run"), act = "run" })
    return rows
end
local function choose(b, r)
    if r.act == "move" then
        b.last[b.mine.m] = r.move.id
        fight(b, r.move)
    elseif r.act == "capture" then
        capture(b)
    elseif r.act == "swap" then
        b.menu, b.pick = "swap", 1
        if #menu_rows(b) == 0 then b.menu = "main" end
        return
    elseif r.act == "to" then
        swap(b, r.i)
    elseif r.act == "run" then
        if math.random() < 0.8 then
            show(b, tr("ran"), 1)
            finish(b, "ran")
        else
            show(b, tr("no_run"), 1.2)
            foe_acts(b)
        end
    end
    b.menu, b.pick = "main", first_pick(b)
end

local function face_of(s, owner: string): any
    local c, m = Data.by_id[s.m.id], s.m
    return { name = cname(m.id), owner = tr(owner), line = tr("level_short", m.level) .. "  " .. type_name(c.type), image = c.image, color = c.color,
        share = m.hp / Data.max_hp(m), life = math.ceil(m.hp) .. " / " .. Data.max_hp(m) }
end

local function tick_battle(dt: number)
    local b = battle
    b.t += dt
    local me = World.player()
    if not me or World.dead(me) or not World.exists(b.foe.ped) or not b.waiting and not World.exists(b.mine.ped) then
        log("battle stopped: someone is gone")
        end_battle()
        call_back(true)
        say(tr("gone"))
        return
    end
    if b.t > (b.again or 0) then
        b.again = b.t + 1
        World.time(0.05) -- the weapon wheel and the phone set it too
    end
    World.block(true)
    Camera.frame(dt, framing(b))
    Camera.tick(dt)
    local hour = World.hour()
    if hour >= 18 or hour < 7 then
        local x, y, z = Camera.spot()
        if x then World.light((x + b.mine.x + b.foe.x) / 3, (y :: number + b.mine.y + b.foe.y) / 3, z :: number + 1, { 255, 240, 220 }, 9, 7) end
    end
    for _, s in { b.mine, b.foe } do
        for _, k in { "lunge", "show_off", "hurt" } do
            if s[k] then
                s[k] += dt / (if k == "hurt" then 0.5 else 1.1)
                if s[k] >= 1 then s[k] = nil end
            end
        end
        if s.down then s.down += dt * 2 end
        if not s.hurt then s.glow = nil end
    end
    if not b.waiting then pose(b, b.mine, b.foe) end
    pose(b, b.foe, b.mine)
    for _, s in { b.mine, b.foe } do
        local c = s.glow or Data.by_id[s.m.id].color
        World.light(s.x, s.y, s.z + 0.8, c, 4, if s.glow then 14 else 5)
    end
    local tags = {}
    for _, s in { b.mine, b.foe } do
        local u, v = World.on_screen(s.x, s.y, s.z + (if Data.small(s.m.model) then 0.3 else 0.9))
        if u and not (b.waiting and s == b.mine) then table.insert(tags, { at = { u, v }, name = cname(s.m.id), color = Data.by_id[s.m.id].color }) end
    end

    local item, rows = b.queue[1], nil
    if item then
        if not item.at then
            item.at = 0
            if item.who then item.who[item.kind] = 0 end
        end
        item.at += dt
        if item.at >= item.time then
            table.remove(b.queue, 1)
            if item.after then item.after() end
            if battle ~= b then return end
        end
    elseif not b.waiting then
        local after = b.after
        b.after = nil
        if after == "swap" then
            b.menu, b.pick = "swap", 1
        elseif after == "check" then
            check_down(b)
        elseif after == "foe" then
            if not check_down(b) then foe_acts(b) end
        elseif after == "mine" then
            if not check_down(b) then
                strike(b, b.mine, b.foe, b.reply)
                b.after = "check"
            end
        else
            rows = menu_rows(b)
            Input.poll(dt)
            if Input.pressed("down") then b.pick = b.pick % #rows + 1 end
            if Input.pressed("up") then b.pick = (b.pick - 2) % #rows + 1 end
            if Input.pressed("back") and b.menu == "swap" and not b.forced then b.menu, b.pick = "main", first_pick(b) rows = menu_rows(b) end
            if Input.pressed("accept") and rows[b.pick] then
                choose(b, rows[b.pick])
                rows = nil
            end
        end
    end
    if rows and #rows > 7 then
        local first = math.clamp(b.pick - 3, 1, #rows - 6)
        rows = table.move(rows, first, first + 6, 1, {})
        b.first = first
    else
        b.first = 1
    end
    item = b.queue[1]
    Hud.battle(dt, {
        mine = face_of(b.mine, "you"), foe = face_of(b.foe, "wild"),
        message = if item then item.text else "", title = string.upper(if b.menu == "swap" then tr("m_swap") else cname(b.mine.m.id)),
        tags = tags, rows = rows, pick = b.pick - b.first + 1, jar = if item and item.jar then item.at or 0 else nil,
    })
end

---------------------------------------------------------------------------
-- The phone app
---------------------------------------------------------------------------
local function pretty(id: string): string
    return (string.gsub(string.gsub(id, "_", " "), "(%a)(%w*)", function(a, b) return string.upper(a) .. b end))
end
local function region_name(r: string): string
    local g = Data.regions[r]
    return if r == "any" then tr("a_any") elseif g and g.name then Data.text(g.name, LANG) else pretty(r)
end

-- The region marked on the map: a circle, and your own waypoint inside it.
local zone = WorldNav.BlipTracker.new()
local mark: any = nil -- { id, g, r, x, y }
local function unmark()
    local k = mark
    mark = nil
    zone:cleanup()
    if not k then return end
    local ok, on = pcall(call, "MAP::IS_WAYPOINT_ACTIVE", "->b")
    if not ok or on ~= true then return end
    -- a waypoint you moved elsewhere is yours
    local okc, x, y = pcall(call, "MAP::_GET_WAYPOINT_COORDS", "->v3")
    if okc and type(x) == "number" and World.dist2d(x, y, k.x, k.y) < 8 then pcall(call, "MAP::SET_WAYPOINT_OFF", "->") end
end
local function far(m: number): string
    if m < 1000 then return math.floor(m / 10 + 0.5) * 10 .. " m" end
    local s = string.format("%.1f km", m / 1000)
    return if LANG == "pt" then (string.gsub(s, "%.", ",")) else s
end
local function mark_region(id: string)
    local c, me = Data.by_id[id], World.player()
    local x, y, z = nil, nil, nil
    if me then x, y, z = World.coords(me) end
    if not c or not x or table.find(c.spawn.regions, "any") then return end
    if mark and mark.id == id then
        unmark()
        say(tr("mark_off"), 2500)
        return
    end
    local best, r, gap = nil, nil, math.huge
    for _, name in c.spawn.regions do
        local g = Data.regions[name]
        if g then
            local d = World.dist2d(x, y, g.x, g.y) - g.radius
            if d < gap then best, r, gap = g, name, d end
        end
    end
    if not best then return end
    local note = if c.spawn.time == "night" then " " .. tr("marked_night") elseif c.spawn.time == "day" then " " .. tr("marked_day") else ""
    if gap <= 0 then
        say(tr("mark_here", cname(id), region_name(r)) .. note, 5000)
        return
    end
    unmark()
    -- halfway between the middle of the region and its near edge
    local d = World.dist2d(x, y, best.x, best.y)
    local px, py = best.x + (x - best.x) / d * best.radius * 0.5, best.y + (y - best.y) / d * best.radius * 0.5
    step("mark a region")
    zone:add_radius_blip(best.x, best.y, z, best.radius, { color = WorldNav.COLORS.YELLOW })
    pcall(call, "HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32,f32,i32->", px, py, 0.0, 0)
    mark = { id = id, g = best, r = r, x = px, y = py }
    say(tr("marked", cname(id), region_name(r), far(gap)) .. note, 6000)
end
local function tick_mark(x: number, y: number)
    zone:tick()
    if mark and World.dist2d(x, y, mark.g.x, mark.g.y) < mark.g.radius * 0.95 then
        local k = mark
        unmark()
        say(tr("mark_there", region_name(k.r), cname(k.id)), 5000)
    end
end

-- One entry per type, with every move of it, yours from the JSON too.
local function types_model(): { any }
    local list = {}
    for _, t in { "neon", "mangrove", "storm", "wild" } do
        local moves, beats, loses = {}, Data.BEATS[t], nil
        for a, b in Data.BEATS do if b == t then loses = a end end
        for _, m in Data.moves do
            if m.type == t then
                table.insert(moves, { name = Data.text(m.name, LANG), power = m.power, accuracy = m.accuracy,
                    effect = if m.effect then tr("a_fx_" .. m.effect, math.floor(m.amount)) else nil })
            end
        end
        table.sort(moves, function(a, b) return if a.power ~= b.power then a.power > b.power else a.name < b.name end)
        local strong, weak = if beats then type_name(beats) else tr("a_nothing"), if loses then type_name(loses) else tr("a_nothing")
        table.insert(list, {
            known = true, name = type_name(t), line = tr("a_strong") .. ": " .. strong, color = Data.TYPES[t], powers = moves, note = tr("a_same"),
            facts = { { tr("a_strong"), if beats then tr("a_deal", strong) else strong }, { tr("a_weak"), if loses then tr("a_take", weak) else weak } },
        })
    end
    return list
end
local function app_model(): any
    local list, diary, have = {}, {}, {}
    for i, m in team do
        if usable(i) then
            local c = Data.by_id[m.id]
            have[m.id] = (have[m.id] or 0) + 1
            local moves = {}
            for _, k in Data.known(m) do table.insert(moves, { Data.text(k.name, LANG), k.power, Data.TYPES[k.type] or Data.TYPES.wild }) end
            table.insert(list, {
                known = true, i = i, name = cname(m.id), line = tr("level_short", m.level) .. "  " .. type_name(c.type), image = c.image, color = c.color,
                share = m.hp / Data.max_hp(m), life = math.ceil(m.hp) .. " / " .. Data.max_hp(m), xp = m.xp / Data.next_xp(m.level), active = i == active,
                note = if c.description then Data.text(c.description, LANG) else "", moves = moves,
                stats = { { tr("a_attack"), math.floor(c.attack) }, { tr("a_defense"), math.floor(c.defense) }, { tr("a_speed"), math.floor(c.speed) } },
            })
        end
    end
    for _, c in Data.creatures do
        local places = {}
        for _, r in c.spawn.regions do
            if r == "any" or Data.regions[r] then table.insert(places, region_name(r)) end
        end
        local where, d, n = table.concat(places, ", "), c.capture_difficulty, have[c.id] or 0
        local known = met[c.id] == true or n > 0
        table.insert(diary, {
            id = c.id, all_map = table.find(c.spawn.regions, "any") ~= nil or #places == 0, marked = mark ~= nil and mark.id == c.id,
            known = known, name = if known then cname(c.id) else "???", line = if known then where else tr("a_unseen"), image = c.image, color = c.color, kept = n > 0,
            note = if c.description then Data.text(c.description, LANG) else "",
            facts = {
                { tr("a_kept"), tostring(n) }, { tr("a_where"), places[1] or "?" }, { "", places[2] or "" }, { "", places[3] or "" },
                { tr("a_when"), tr(if c.spawn.time == "day" then "a_day" elseif c.spawn.time == "night" then "a_night" else "a_always") },
                { tr("a_hard"), tr(if d <= 3 then "a_easy" elseif d <= 5 then "a_medium" elseif d <= 7 then "a_hard3" else "a_hard4") },
                { tr("a_beats"), if Data.BEATS[c.type] then type_name(Data.BEATS[c.type]) else "-" },
            },
        })
    end
    local set = {}
    for _, k in { "mine", "wild" } do
        table.insert(set, { known = true, key = "tags_" .. k, on = info["tags_" .. k], name = tr("s_" .. k), line = tr("s_note") })
    end
    return { team = list, diary = diary, types = types_model(), set = set }
end
App.setup({
    ready = function() return loaded end,
    free = function() return battle == nil end,
    model = app_model, tr = tr, log = log,
    use = function(n: number)
        local e = app_model().team[n]
        if not e then return end
        if out then call_back(true) end
        active = e.i
        save()
    end,
    mark = mark_region,
    toggle = function(k: string)
        info[k] = not info[k]
        pcall(vise.storage.set, k, info[k])
    end,
    say = function(k: string) say(tr(k), 4000) end,
    get = function(k: string) local ok, v = pcall(vise.storage.get, k) return if ok then v else nil end,
    set = function(k: string, v: any) pcall(vise.storage.set, k, v) end,
})

---------------------------------------------------------------------------
-- Every tick
---------------------------------------------------------------------------
local rest_at = 0.0
-- Yours and the closest wild ones, when they are in sight and the settings say so.
local function tags_around(x: number, y: number, z: number): { any }
    local list, seen = {}, {}
    if info.tags_mine and out then table.insert(list, { ped = out.ped, m = out.m }) end
    if info.tags_wild then for _, w in wild do table.insert(list, { ped = w.ped, m = w.m }) end end
    for _, e in list do
        local ex, ey, ez = nil, nil, nil
        if World.exists(e.ped) then ex, ey, ez = World.coords(e.ped) end
        local d = if ex then World.dist3d(x, y, z, ex, ey, ez) else 99
        if d < 35 then
            local u, v = World.on_screen(ex, ey, ez + (if Data.small(e.m.model) then 0.4 else 1.1))
            if u then
                table.insert(seen, { d = d, at = { u, v }, name = cname(e.m.id), level = tr("level_short", e.m.level), share = e.m.hp / Data.max_hp(e.m), near = d < 14 })
            end
        end
    end
    table.sort(seen, function(a, b) return a.d < b.d end)
    while #seen > 4 do table.remove(seen) end
    return seen
end
local function tick(dt: number)
    if not loaded then
        load_wait += dt
        if not World.player() then return end
        if not Data.load() then
            if load_wait > 30 and load_wait < 1e6 then
                load_wait = 1e6
                log("vicemon_base.luau or vicemon_custom.luau isn't running: no creatures")
            end
            return
        end
        loaded = true
        detect_lang()
        read_save()
        for _, n in JARS do
            local h = Data.hash(n)
            if h and World.has_model(h) then jar_model = h log("jar model: " .. n) break end
        end
        for _, c in Data.creatures do Data.model(c) end
        local okj, left = pcall(vise.storage.get, "jar_out")
        if jar_model and not (okj and left == false) then
            local mx, my, mz = World.coords(World.player())
            local n = if mx then World.clear_strays(jar_model, mx, my :: number, mz :: number) else 0
            if n > 0 then log("jars left behind and taken away: " .. n) end
        end
        pcall(vise.storage.set, "jar_out", false)
        local any = false
        for i in team do any = any or usable(i) end
        local first = Data.by_id[Data.settings.starter] or Data.creatures[1]
        if not any and first and Data.model(first) then
            table.insert(team, Data.new(first, Data.model(first) :: string, math.clamp(math.floor(tonumber(Data.settings.starter_level) or 5), 1, 50)))
            save()
        end
        if not usable(active) and #team > 0 then turn(1) end
        if #Data.problems > 0 then say(tr("json", #Data.problems), 8000) end
    end
    cast:tick(dt)
    blips:tick()
    World.sweep()
    App.tick(dt)
    if battle then
        tick_battle(dt)
        return
    end
    local me = World.player()
    if not me then return end
    local x, y, z = World.coords(me)
    if not x then return end
    tick_wild(x, y, z :: number)
    tick_mark(x, y)
    if beam then tick_beam(dt, x, y, z :: number) end
    if flying then tick_flight(dt) if battle then return end end
    if clock > rest_at then
        rest_at = clock + 5
        for i, m in team do
            if usable(i) then m.hp = math.min(Data.max_hp(m), m.hp + Data.max_hp(m) * 0.03) end
        end
        if out then
            local ox, oy = nil, nil
            if World.exists(out.ped) then ox, oy = World.coords(out.ped) end
            if not ox or World.dist2d(x, y, ox, oy) > LEASH then call_back() end
        end
    end
    local go = read_buttons()
    local blocked = World.dead(me) or World.in_car(me) or phone_open() or in_mission()
    if blocked then
        if held then put_away() end
        if go.select and phone_open() then App.shortcut() end
        if out and (World.dead(me) or in_mission()) then call_back(true) end
        if not World.dead(me) and not phone_open() and not in_mission() then Hud.hand(dt, nil, tags_around(x, y, z :: number)) end
        return
    end
    if go.select and usable(active) then
        if held then
            put_away()
            say(tr("away"), 1500)
        else
            held = true
            World.hands_free(me)
        end
    end
    local tags = tags_around(x, y, z :: number)
    if not held then
        Hud.hand(dt, nil, tags)
        return
    end
    World.block(false)
    if clock > (was.hands_at :: any or 0) then
        (was :: any).hands_at = clock + 1
        World.hands_free(me)
    end
    if go.where then say(tr("pos", math.floor(x), math.floor(y)), 8000) end
    if out then
        aiming = false
        if go.attack or go.throw then call_back() end
    elseif not flying and spawning == 0 then
        if go.left then turn(-1) elseif go.right then turn(1) end
        -- hold and let go, or aim with LT / right click and attack; a quick press throws too
        if go.throw then aiming = true end
        if aiming and not go.holding or go.sight and go.attack then
            aiming = false
            if team[active].hp < 1 or team[active].hp < Data.max_hp(team[active]) * 0.15 then
                say(tr("weak", cname(team[active].id)), 2500)
            else
                throw(me, x, y, z :: number)
                Hud.hand(dt, nil, tags)
                return
            end
        end
    end
    local seeing = not out and not flying and spawning == 0 and (aiming or go.sight)
    if seeing then turn_to_aim(me, x, y, dt) end
    if not flying and not out and spawning == 0 then tick_jar(me, x, y, z :: number) end
    local m = team[active]
    local c = Data.by_id[m.id]
    local ispad = pad("X") or Input.device() == "pad"
    Input.poll(dt)
    Hud.hand(dt, {
        name = cname(m.id), line = tr("level_short", m.level) .. "  " .. type_name(c.type), image = c.image, color = c.color, share = m.hp / Data.max_hp(m),
        arc = if seeing then foresee(me, x, y, z :: number) else nil,
        hint1 = if out then (if ispad then "RT / R2: " else "LMB: ") .. tr("back") else (if ispad then "X / [] : " else "X: ") .. tr("throw"),
        hint2 = if out then "" else "< >  " .. tr("change") .. "  " .. active .. "/" .. #team,
    }, tags)
end

local function reset_all()
    if battle then end_battle() else pcall(World.time, 1) end
    put_away()
    if flying and flying.h then World.delete_object(flying.h) end
    flying, beam = nil, nil
    if out then call_back(true) end
end

log("v" .. VERSION .. " ready")
local broken = 0
vise.on_tick(function(dt)
    if not vise.native.available() or broken >= 3 then return end
    dt = if type(dt) == "number" and dt > 0 and dt < 0.5 then dt else 0.033
    clock += dt
    local ok, err = pcall(tick, dt)
    if not ok then
        -- never leave the world stopped
        broken += 1
        log("error: " .. tostring(err))
        making, spawning = false, 0
        pcall(App.close)
        pcall(reset_all)
        battle = nil
    end
end)
pcall(function()
    vise.on_unload(function(reason)
        save()
        if reason == "shutdown" then
            pcall(App.shutdown)
            pcall(vise.storage.set, "jar_out", false)
        else
            pcall(App.unload)
            pcall(unmark)
            pcall(reset_all)
            pcall(World.sweep)
            -- one still being made can't be taken away yet: the next run does it
            if not World.pending() then pcall(vise.storage.set, "jar_out", false) end
        end
    end)
end)

--!nonstrict
-- Vicemon: game calls. Everything here must run inside a tick. Calls that could take
-- the game down log a "step:" line first (once each).
local WorldNav = require("world_nav")
local NpcDirector = require("npc_director")
local World = {}
local call = vise.native.call

function World.log(msg: string) vise.log("Vicemon: " .. msg) end
local steps: { [string]: boolean } = {}
function World.step(msg: string)
    if steps[msg] then return end
    steps[msg] = true
    World.log("step: " .. msg)
end

function World.exists(h): boolean
    if type(h) ~= "string" or not vise.native.handle_valid(h) then return false end
    local ok, e = pcall(call, "ENTITY::DOES_ENTITY_EXIST", "h->b", h)
    return ok and e == true
end
function World.player(): any
    local ok, ped = pcall(call, "PLAYER::PLAYER_PED_ID", "->h")
    return if ok and World.exists(ped) then ped else nil
end
function World.coords(h): (number?, number?, number?)
    local ok, x, y, z = pcall(call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
    if ok and type(x) == "number" and x == x then return x, y, z end
    return nil, nil, nil
end
local function yes(name: string, h): boolean
    local ok, v = pcall(call, name, "h->b", h)
    return ok and v == true
end
function World.dead(h): boolean return yes("ENTITY::IS_ENTITY_DEAD", h) end
function World.is_animal(h): boolean return yes("ENTITY::GET_IS_ANIMAL", h) end
function World.collided(h): boolean return yes("ENTITY::HAS_ENTITY_COLLIDED_WITH_ANYTHING", h) end
-- kept by a mission or by another mod (a lost pet of Paws & Found, for one)
function World.taken(h): boolean return yes("ENTITY::IS_ENTITY_A_MISSION_ENTITY", h) end
function World.in_car(h): boolean
    local ok, v = pcall(call, "PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", h, false)
    return ok and v == true
end
function World.model(h): string?
    local ok, m = pcall(call, "ENTITY::GET_ENTITY_MODEL", "h->u64", h)
    return if ok and type(m) == "string" then string.lower(m) else nil
end
function World.has_model(hash: string): boolean
    local ok, v = pcall(call, "STREAMING::IS_MODEL_VALID", "u64->b", hash)
    return ok and v == true
end
function World.move(h, x: number, y: number, z: number)
    pcall(call, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, x, y, z, false, false, false, 0.0)
end
function World.face(h, heading: number)
    pcall(call, "ENTITY::SET_ENTITY_HEADING", "h,f32->", h, heading)
end
function World.speed(h): number
    local ok, v = pcall(call, "ENTITY::GET_ENTITY_SPEED", "h->f32", h)
    return if ok and type(v) == "number" and v == v then v else 0
end
function World.velocity(h, x: number, y: number, z: number)
    pcall(call, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, x, y, z)
end
function World.freeze(h, on: boolean)
    World.step("hold an animal still")
    pcall(call, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, on)
end
function World.invincible(h, on: boolean)
    pcall(call, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", h, on)
end
function World.calm(h)
    pcall(call, "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", h, true)
end
function World.stay(h, ms: number?)
    World.step("an animal waits")
    pcall(call, "TASK::TASK_STAND_STILL", "h,i32->", h, ms or -1)
end
-- back to what the game had it do
function World.free(h)
    pcall(call, "TASK::CLEAR_PED_TASKS", "h,b->", h, true)
end
function World.light(x: number, y: number, z: number, c: any, range: number, power: number)
    World.step("coloured light")
    pcall(call, "GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x, y, z, c[1], c[2], c[3], range, power)
end
function World.rumble(ms: number, strength: number)
    pcall(call, "PAD::SET_CONTROL_SHAKE", "i32,i32,i32->", 0, ms, strength)
end
function World.hands_free(me)
    pcall(call, "WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", me, 0x5595784F, true, 0, false, false, 4)
end
-- Never 0: that locks the game's clock (VISE cookbook).
function World.time(scale: number)
    World.step("world time")
    pcall(call, "MISC::SET_TIME_SCALE", "f32->", math.clamp(scale, 0.05, 1))
end

-- where the camera looks: a direction. The game's angles are radians.
function World.aim(): (number, number, number)
    local ok, rx, _, rz = pcall(call, "CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
    if not ok or type(rx) ~= "number" or rx ~= rx then return 0, 1, 0 end
    return -math.sin(rz) * math.cos(rx), math.cos(rz) * math.cos(rx), math.sin(rx)
end

-- People and animals within radius, nearest first: { h, x, y, z, d }.
function World.around(x: number, y: number, z: number, radius: number): { any }
    World.step("looking around")
    local out = {}
    local ok, n = pcall(call, "VISE::_POOL_SNAPSHOT", "i32->i32", 0)
    if not ok or type(n) ~= "number" then return out end
    for i = 0, math.min(n, 400) - 1 do
        local okh, h = pcall(call, "VISE::_POOL_SNAPSHOT_AT", "i32,i32->h", 0, i)
        if okh and type(h) == "string" and vise.native.handle_valid(h) then
            local ex, ey, ez = World.coords(h)
            if ex then
                local d = WorldNav.dist3d(x, y, z, ex, ey, ez)
                if d <= radius and World.exists(h) and not World.dead(h) then
                    table.insert(out, { h = h, x = ex, y = ey, z = ez, d = d })
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.d < b.d end)
    return out
end

-- For the spawner: GET_CLOSEST_PED answers with one ped, so ask around the point.
local PROBES = { { 0, 0 }, { 2.5, 0 }, { -2.5, 0 }, { 0, 2.5 }, { 0, -2.5 } }
function World.peds_near(x, y, z, _r)
    local out, seen = {}, {}
    for _, o in PROBES do
        local b = buffer.create(16)
        local ok, hit = pcall(call, "PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,b->b",
            x + o[1], y + o[2], z, 8.0, true, true, b, false, false, false, false)
        if ok and hit == true then
            local h = buffer.readstring(b, 0, 16)
            if vise.native.handle_valid(h) and not seen[h] then
                seen[h] = true
                table.insert(out, h)
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- The jar as an object
---------------------------------------------------------------------------
function World.object(model: string, x: number, y: number, z: number): number?
    World.step("create the jar")
    local ok, req = pcall(call, "VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", model, x, y, z, true)
    return if ok and type(req) == "number" and req ~= 0 then req else nil
end
function World.object_ready(req: number): (string, any)
    local ok, state, h = pcall(call, "VISE::_CREATE_RESULT", "u32->i32,h", req)
    if ok and state == 1 then return "wait", nil end
    pcall(call, "VISE::_CREATE_RELEASE", "u32->", req)
    if ok and state == 2 and World.exists(h) then return "ready", h end
    return "failed", nil
end
local unwanted: { number } = {}
function World.unwant(req: number) table.insert(unwanted, req) end
function World.sweep()
    for i = #unwanted, 1, -1 do
        local state, h = World.object_ready(unwanted[i])
        if state ~= "wait" then
            table.remove(unwanted, i)
            if h then World.delete_object(h) end
        end
    end
end
function World.delete_object(h)
    if not World.exists(h) then return end
    pcall(call, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
    local b = buffer.create(16)
    buffer.writestring(b, 0, h, 16)
    pcall(call, "OBJECT::DELETE_OBJECT", "buf->", b)
end
function World.pending(): boolean return #unwanted > 0 end
-- Jars of ours that an earlier run of the script left lying about.
function World.clear_strays(model: string, x: number, y: number, z: number): number
    World.step("look for jars left behind")
    local n = 0
    for _ = 1, 4 do
        local ok, h = pcall(call, "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", x, y, z, 60.0, model, "0x0", false)
        if not ok or not World.exists(h) or yes("ENTITY::IS_ENTITY_ATTACHED", h) then break end
        World.delete_object(h)
        n += 1
    end
    return n
end
function World.solid(h, on: boolean)
    pcall(call, "ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", h, on, on, false)
end
-- In the right hand. False when this build has no such bone: the jar then floats beside you.
function World.hold(h, me): boolean
    World.step("the jar in the hand")
    local ok, bone = pcall(call, "ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,u32->i32", me, vise.joaat("skel_r_hand"))
    if not ok or type(bone) ~= "number" or bone < 0 then return false end
    World.solid(h, false)
    local done = pcall(call, "ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->", h, me, bone,
        0.09, 0.03, -0.02, 0, 0, 0, false, false, false, false, 2)
    return done and yes("ENTITY::IS_ENTITY_ATTACHED", h)
end
function World.let_go(h)
    World.step("the jar leaves the hand")
    pcall(call, "ENTITY::DETACH_ENTITY", "h,b,b->", h, true, true)
    World.solid(h, true)
end

---------------------------------------------------------------------------
-- Ground
---------------------------------------------------------------------------
local NEAR = { probe_offsets = { 3, 1.2 }, fallback_heights = {}, use_approx_fallback = false, request_collision = false }
-- the ground at a point, looking down from a little above z
function World.ground(x: number, y: number, z: number): number?
    local gz, hit = WorldNav.resolve_ground_z(x, y, z, z, NEAR :: any)
    return if hit then gz else nil
end
-- the same from just above z only, so a roof or a branch overhead is not taken for the ground
local LOW = { probe_offsets = { 0.8 }, fallback_heights = {}, use_approx_fallback = false, request_collision = false }
function World.below(x: number, y: number, z: number): number?
    local gz, hit = WorldNav.resolve_ground_z(x, y, z, z, LOW :: any)
    return if hit then gz else nil
end
-- Where a point of the world is on screen, 0 to 1 across and down; nil when out of sight.
local sx, sy = buffer.create(16), buffer.create(16)
function World.on_screen(x: number, y: number, z: number): (number?, number?)
    local ok, on = pcall(call, "GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b", x, y, z, sx, sy)
    if not ok or on ~= true then return nil, nil end
    local a, b = buffer.readf32(sx, 0), buffer.readf32(sy, 0)
    if not (a >= 0 and a <= 1 and b >= 0 and b <= 1) then return nil, nil end
    return a, b
end
-- Dry, flat, off the road, at about the player's height, rmin to rmax metres away.
function World.wild_spot(px: number, py: number, pz: number, rmin: number, rmax: number): any
    for _ = 1, 10 do
        local a, r = math.random() * math.pi * 2, rmin + math.random() * (rmax - rmin)
        local x, y = px + math.cos(a) * r, py + math.sin(a) * r
        local z = World.ground(x, y, pz + 4)
        if z and z > 0.5 and math.abs(z - pz) < 7 then
            local flat = true
            for _, o in { { 1.2, 0 }, { -1.2, 0 }, { 0, 1.2 }, { 0, -1.2 } } do
                local side = World.ground(x + o[1], y + o[2], z)
                if not side or math.abs(side - z) > 0.6 then flat = false break end
            end
            local ok, road = pcall(call, "PATH::IS_POINT_ON_ROAD", "v3->b", x, y, z)
            if flat and not (ok and road == true) then return { x = x, y = y, z = z } end
        end
    end
    return nil
end

function World.hour(): number
    local ok, h = pcall(call, "CLOCK::GET_CLOCK_HOURS", "->i32")
    return if ok and type(h) == "number" then h else 12
end

-- Buttons the game must not act on. PLAY: with the jar in hand. ALL: during a battle.
local PLAY = { 0x07CE1E61, 0xB2F377E8, 0xE30CD707, 0xD9D0E1C0, 0x9469BE68, 0xF84FA74F }
local ALL = {
    0x911CB09E, 0x0DC15ADD, 0x6319DB71, 0x4403F97F, 0xB1DA5574, 0x05CA7C52, 0xAD7FCC5B, 0x1AF81D9E,
    0xA65EBAB4, 0x65F9EC5B, 0x82A9B758, 0xDEB34313, 0x43DBF61F, 0x37933367, 0xC7B5340A, 0x308588E6,
    0x22A3B800, 0x156F7119, 0xFBD7B3E6, 0xA4DB0458, 0x6DB8C62F, 0x4CF871D0, 0x972F8D1E, 0xAC4BD4F1,
    0x8FFC75D6, 0xCEFD9220, 0xDE794E3E, 0xDB096B85, 0x7DCA9C75, 0xB73BCA77, 0xF19BE385, 0xF6BB7378,
    0x424BD2D2, 0x4D8FB4C1, 0xFDA83190,
}
function World.block(battle: boolean)
    for _, h in PLAY do pcall(call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, h, true) end
    if battle then
        for _, h in ALL do pcall(call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, h, true) end
    end
end

---------------------------------------------------------------------------
-- Health, and wild ones that answer when they are hurt
---------------------------------------------------------------------------
function World.health(h): number?
    local ok, n = pcall(call, "ENTITY::GET_ENTITY_HEALTH", "h->i32", h)
    return if ok and type(n) == "number" then n else nil
end
function World.max_health(h): number
    local ok, n = pcall(call, "ENTITY::GET_ENTITY_MAX_HEALTH", "h,b->i32", h, false)
    return if ok and type(n) == "number" and n > 0 then n else 200
end
function World.set_health(h, n: number)
    local none = "0x0000000000000000"
    pcall(call, "ENTITY::SET_ENTITY_HEALTH", "h,i32,u64,u64,b,b->", h, math.max(0, math.floor(n)), none, none, false, false)
end
-- So much health that one bullet doesn't end it: what a hit takes is counted by us. Returns what it has now.
function World.cushion(h, usual: number): number
    World.step("health of a wild one")
    pcall(call, "PED::SET_PED_CONFIG_FLAG", "h,i32,b->", h, 209, true) -- no critical hits
    pcall(call, "ENTITY::SET_ENTITY_MAX_HEALTH", "h,i32->", h, math.floor(usual * 25))
    World.set_health(h, usual * 25)
    return math.max(1, World.health(h) or usual)
end
function World.wander(h, x: number, y: number, z: number)
    pcall(call, "TASK::TASK_WANDER_IN_AREA", "h,v3,f32,f32,f32,b->", h, x, y, z, 14.0, 3.0, 6.0, false)
end
function World.attack(h, target)
    World.step("a wild one attacks")
    -- GTA VI's numbers: always fights, faces armed people, doesn't run from a fight
    for _, id in { 7, 23, 43 } do pcall(call, "PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", h, id, true) end
    NpcDirector.set_combat_target(h, target)
end
function World.chase(h, target)
    World.step("a wild one runs at you")
    pcall(call, "TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", h, target, -1, 1.2, 3.0)
end
function World.flee(h, from)
    World.step("a wild one runs away")
    NpcDirector.set_flee_from_player(h, from)
end
-- A bite. Never the one that kills.
function World.bite(me, by, share: number)
    local hp, max = World.health(me), World.max_health(me)
    if not hp then return end
    local n = math.min(max * share, hp - max * 0.1)
    if n < 1 then return end
    World.step("a wild one bites")
    pcall(call, "PED::APPLY_DAMAGE_TO_PED", "h,i32,i32,h,b,u32->", me, math.floor(n), 0, by, false, 0x5595784F)
end

-- the camera stays still while the right stick points at the wheel (look left/right, look up/down)
function World.block_look()
    for _, h in { 0xA987235F, 0xD2047988 } do pcall(call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, h, true) end
end

World.dist2d, World.dist3d, World.heading = WorldNav.dist2d, WorldNav.dist3d, WorldNav.heading_between
return World

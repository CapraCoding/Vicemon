--!nonstrict
-- Vicemon: the phone app, on the frame of the one in Leonida After Dark and Paws & Found.
--
-- A tile on the phone's home screen (vise.gameui.phone) opens a screen drawn with the
-- game's own sprites on a render target of ours, shown by the phone in hand.
-- The way a render target goes on the handset and comes off safely follows
-- phone-kit by dazacode (MIT, see licenses/phone-kit-MIT.txt).
--
-- host = {
--   ready(), free() -> boolean  a character is loaded; no battle is running
--   model() -> { team, diary, types, set }  what to show (see draw_* below)
--   tr(key, ...) -> string      a text in the player's language
--   use(i)                      creature i goes in the jar
--   mark(id)                    the nearest region of that creature, on or off the map
--   toggle(key)                 a setting, on or off
--   log(string), say(key), get(key), set(key, value)
-- }

local Draw = require("vicemon_draw")
local Input = require("vicemon_input")

local App = {}

local ICON = "vicemon_ui/icon_app.png"
local W, H = 440, 440 * 1206 / 690 -- the shape of the phone's screen
local M = 20     -- side margin
local COL = {
    screen = { 10, 10, 11, 1 }, card = { 28, 28, 30, 1 }, line = { 52, 52, 55, 1 }, on = { 240, 240, 240, 1 },
    ink = { 240, 240, 240, 1 }, soft = { 150, 150, 155, 1 }, black = { 12, 12, 12, 1 }, dim = { 90, 90, 92, 1 }, life = { 104, 178, 112, 1 }, low = { 200, 64, 58, 1 },
}
local ROWS = 5

-- The game's menu, script pad and front-end actions, and the gameplay ones, so
-- the phone and the character don't act on the app's buttons. Hashes from the
-- UI kit's ui_kit_game.luau (VISE, MIT).
local MENU_ACTIONS = {
    0x911CB09E, 0x0DC15ADD, 0x6319DB71, 0x4403F97F, 0xB1DA5574, 0x05CA7C52, 0xAD7FCC5B, 0x1AF81D9E,
    0xA65EBAB4, 0x65F9EC5B, 0x82A9B758, 0xDEB34313, 0x43DBF61F, 0x37933367, 0xC7B5340A, 0x308588E6,
    0x22A3B800, 0x156F7119, 0xFBD7B3E6, 0xA4DB0458, 0x6DB8C62F, 0xD596CFB0, 0x771D6E13, 0x7C0162C0,
    0xCBD5B26E, 0xE624C062, 0xE885EF16, 0x110AD1D2, 0x91E9231C, 0x17BEC168,
}
local PLAY_ACTIONS = {
    0x4CF871D0, 0x972F8D1E, 0xAC4BD4F1, 0xD9D0E1C0, 0x8FFC75D6, 0xCEFD9220, 0x07CE1E61, 0xB2F377E8,
    0xE30CD707, 0xDE794E3E, 0xDB096B85, 0x7DCA9C75, 0xB73BCA77, 0xF19BE385, 0xF6BB7378, 0x424BD2D2,
}

local host: any = nil
local open, tab, pick, card_open = false, 1, 1, false
local scroll = 0 -- in the moves of a type
local POWERS = 5 -- of them in sight
local tile: number? = nil
local tile_try, tile_tries = 0.0, 0
local hold_block = 0.0 -- keeps the buttons off the phone just after closing
local spoke = false

local function phone(): any
    local g = (vise :: any).gameui
    return if type(g) == "table" and type(g.phone) == "table" then g.phone else nil
end

function App.phone_open(): boolean
    local p = phone()
    if not p then return false end
    local ok, v = pcall(p.is_open)
    return ok and v == true
end

function App.is_open(): boolean return open end
-- straight from the home screen, without its tile
function App.shortcut() if tile and not open and hold_block <= 0 and not rt and host.free() and App.phone_open() then App.open() end end
function App.has_tile(): boolean return tile ~= nil end

local function overlay(on: boolean)
    local p = phone()
    if p and tile and type(p.overlay_set) == "function" then
        pcall(p.overlay_set, tile, on, if on then "Vicemon" else nil)
    end
end

local function block()
    for _, h in MENU_ACTIONS do
        pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, h, true)
        pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 2, h, true)
    end
    for _, h in PLAY_ACTIONS do
        pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, h, true)
    end
end

function App.setup(h: any)
    host = h
    local at = host.get("inside_step")
    if type(at) == "string" then
        host.log("the game closed while the phone's screen was being swapped (" .. at .. ")")
        host.set("inside_step", false)
    end
end

-- The tile is added once the game's UI is up. The home screen shows it the next
-- time the phone is opened.
local function tick_tile(dt: number)
    if tile or tile_tries >= 12 then return end
    tile_try -= dt
    if tile_try > 0 then return end
    tile_try = 5
    local g, p = (vise :: any).gameui, phone()
    if not p or type(p.app_add) ~= "function" then return end
    local oka, up = pcall(g.available)
    if not oka or up ~= true or not host.ready() then return end
    tile_tries += 1
    local okp, key, why = pcall(g.picture_load, ICON, "vicemon_icon_app")
    if not okp or type(key) ~= "string" then
        if tile_tries == 1 or tile_tries == 12 then host.log("app icon not loaded: " .. tostring(if okp then why else key)) end
        return
    end
    local ok, id, err = pcall(p.app_add, "vicemon", "Vicemon", key)
    if ok and type(id) == "number" then
        tile = id
        host.log("phone app registered")
    elseif tile_tries == 1 or tile_tries == 12 then
        host.log("phone app not registered: " .. tostring(if ok then err else id))
    end
end

---------------------------------------------------------------------------
-- Drawing. Positions are in the kit's units: the screen is 1080 high.
-- The game shows about 400 sprites a frame and each letter is one, so the
-- texts here stay short.
---------------------------------------------------------------------------

local call = vise.native.call
local now = 0.0

local function alive(h): boolean
    if type(h) ~= "string" or not vise.native.handle_valid(h) then return false end
    local ok, e = pcall(call, "ENTITY::DOES_ENTITY_EXIST", "h->b", h)
    return ok and e == true
end

-- The phone the player holds.
local handset: any = nil
local handset_at = -10.0
local function find_handset(): any
    if handset and alive(handset) then return handset end
    handset = nil
    if now - handset_at < 0.3 then return nil end
    handset_at = now
    local okp, me = pcall(call, "PLAYER::PLAYER_PED_ID", "->h")
    if not okp or not alive(me) then return nil end
    local okm, model = pcall(call, "MOBILE::_GET_MOBILE_PHONE_MODEL_FOR_PED", "h->u64", me)
    if not okm then return nil end
    for _, hand in { "ENTITY::_GET_ENTITY_ATTACHED_TO_PED_RIGHT_HAND", "ENTITY::_GET_ENTITY_ATTACHED_TO_PED_LEFT_HAND" } do
        local ok, h = pcall(call, hand, "h->h", me)
        if ok and alive(h) then
            local oke, em = pcall(call, "ENTITY::GET_ENTITY_MODEL", "h->u64", h)
            if oke and string.lower(tostring(em)) == string.lower(tostring(model)) then
                handset = h
                return h
            end
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- Inside: a render target of ours on the phone
---------------------------------------------------------------------------
local RT_W, RT_H, RT_FORMAT = 690, 1206, 28
local WARM = 3        -- frames drawn before the phone shows it
local SETTLE = 0.6    -- the game draws a little behind: free the target this long after it is off
local STEADY = 3.0    -- on the phone this long without trouble: not a risky moment any more
local OFF_MAX = 2.0   -- the swap back may never be reported if the phone is gone

local rt: any = nil      -- { id, ped's phone, original, attached, seen, draws, off_at, restored, free_at }
local failed = false     -- the phone's screen could not be used this time
local waited = 0.0       -- for the phone to reach the hand
local mark_left = 0.0    -- seconds until the crash mark is lifted

-- Only set around the risky moments (putting our screen on, taking it off), so
-- closing the game with the app open is not taken for a crash.
local function mark(step: any)
    if (host.get("inside_step") or false) ~= step then host.set("inside_step", step) end
end

local function screen_of(h): number
    local ok, id = pcall(call, "HUD::_GET_ENTITY_RENDER_TARGET_ID", "h,i32->i32", h, 0)
    return if ok and type(id) == "number" then id else -1
end

local function put_screen(h, id: number): boolean
    return (pcall(call, "GRAPHICS::_UPDATE_RENDER_TARGET_ON_ENTITY", "h,i32,i32->i32", h, 0, id))
end

local function inside_failed(why: string)
    host.log("the app can't go on the phone: " .. why)
    failed = true
end

-- Gives the phone its own screen back, then frees ours. Called every tick while
-- the app is not drawn inside; true once there is nothing left to free.
local function rt_off(): boolean
    if not rt then return true end
    if not rt.off_at then
        rt.off_at = now
        mark("taking off")
    end
    if rt.attached and not rt.restored then
        if not alive(rt.phone) or now - rt.off_at > OFF_MAX then
            rt.restored = true
        else
            if not rt.asked then
                rt.asked = true
                host.log("step: phone gets its own screen back")
                put_screen(rt.phone, rt.original)
            end
            if screen_of(rt.phone) ~= rt.original then return false end
            rt.restored = true
        end
    end
    rt.free_at = rt.free_at or now + SETTLE
    if now < rt.free_at then return false end
    host.log("step: app screen freed")
    pcall(call, "GRAPHICS::_DEALLOCATE_RENDER_TARGET", "i32->", rt.id)
    rt = nil
    mark_left = 2
    return true
end

-- Draws with fn on our target and puts it on the phone. False: not possible now.
local function draw_inside(dt: number, fn: () -> ()): boolean
    local h = find_handset()
    if not h then
        waited += dt
        if waited > (if rt then 1.5 else 3) then inside_failed("the phone is not in hand") end
        return false
    end
    waited = 0
    if rt and rt.phone ~= h then
        rt_off() -- another phone in hand: ours comes off, then goes on this one
        return false
    end
    if not rt then
        mark("making")
        host.log("step: app screen made")
        local ok, id = pcall(call, "GRAPHICS::_ALLOCATE_RENDER_TARGET", "i32,i32,i32,b->i32", RT_W, RT_H, RT_FORMAT, false)
        if not ok or type(id) ~= "number" or id <= 0 then
            inside_failed("no render target (" .. tostring(id) .. ")")
            mark_left = 1
            return false
        end
        rt = { id = id, phone = h, draws = 0, attached = false }
    elseif rt.draws >= WARM then
        local id = screen_of(h)
        if not rt.attached then
            if id <= 0 or id == rt.id then
                inside_failed("the phone has no screen to swap (" .. id .. ")")
                return false
            end
            host.log(string.format("step: app screen %d goes on the phone in place of %d", rt.id, id))
            mark("putting on")
            rt.original, rt.attached = id, true
            put_screen(h, rt.id)
            rt.steady_at = now + STEADY
        elseif id == rt.id then
            rt.seen = true
        -- The game may go on naming the old screen while ours shows (seen on 1.0.2.1),
        -- so another number only means something once ours has been named.
        elseif rt.seen then
            inside_failed("the game put its own screen back (" .. id .. ")")
            return false
        end
        if rt.steady_at and now >= rt.steady_at then
            rt.steady_at = nil
            mark(false)
            host.log(string.format("app is inside the phone (the game names screen %d)", id))
        end
    end
    local okd, default = pcall(call, "HUD::GET_DEFAULT_SCRIPT_RENDERTARGET_RENDER_ID", "->i32")
    if not okd or type(default) ~= "number" then default = 0 end
    local sw, sh = Draw.state.screen_w, Draw.state.screen_h
    local ok = pcall(call, "HUD::SET_TEXT_RENDER_ID", "i32->", rt.id)
    local drawn, err = false, "SET_TEXT_RENDER_ID"
    if ok then
        Draw.set_screen(RT_W, RT_H)
        drawn, err = pcall(fn)
        Draw.set_screen(sw, sh)
    end
    pcall(call, "HUD::SET_TEXT_RENDER_ID", "i32->", default)
    if not drawn then
        inside_failed("drawing failed: " .. tostring(err))
        return false
    end
    rt.draws += 1
    return true
end

local function text(s: string, x: number, y: number, size: number, c: any, o: any?)
    local opt = o or {}
    return Draw.text(s, x, y, { size = size, color = c, face = opt.face or "plain", align = opt.align, max_width = opt.max, wrap = opt.wrap })
end

local function portrait(e: any, x: number, y: number, size: number)
    local f = e.image
    local p = if e.known and type(f) == "string" and f ~= "" and not string.find(f, "..", 1, true) then Draw.picture("vicemon_ui/" .. f) else nil
    if p then
        Draw.image(p, x, y, size, size)
    elseif e.known then
        Draw.rect(x, y, size, size, COL.line)
        Draw.shape("circle", x + size * 0.3, y + size * 0.3, size * 0.4, size * 0.4, e.color)
    else
        Draw.rect(x, y, size, size, COL.line)
        text("?", x + size / 2, y + size * 0.16, size * 0.55, COL.soft, { align = "center", face = "bold" })
    end
end

-- a long name gets smaller letters instead of being cut
local function fitted(label: string, size: number, max: number): number
    local w = Draw.text(label, 0, 0, { size = size, face = "bold", measure = true })
    return if w > max then math.max(16, math.floor(size * max / w)) else size
end
local function bar(x: number, y: number, w: number, share: number, c: any?)
    Draw.rect(x, y, w, 5, COL.line)
    Draw.rect(x, y, w * math.clamp(share, 0, 1), 5, c or (if share < 0.25 then COL.low else COL.life))
end
local function pair(label: string, value: string, y: number, c: any?)
    text(label, M + 4, y, 18, COL.soft, { max = 150 })
    text(value, W - M - 4, y - 1, 20, c or COL.ink, { align = "right", face = "bold", max = 236 })
end

-- team entry: { known, name, line, image, color, share, life, xp, active, note, stats, moves }
-- diary entry: { known, name, line, image, color, kept, note, facts = { { label, value } } }
local function draw_list(list: { any })
    if #list == 0 then
        text(host.tr("a_none"), W / 2, 330, 22, COL.soft, { align = "center", wrap = W - 90 })
        return
    end
    local first = math.clamp(pick - 2, 1, math.max(1, #list - ROWS + 1))
    for n = 0, ROWS - 1 do
        local i = first + n
        local e = list[i]
        if not e then break end
        local y, on = 118 + n * 110, i == pick
        if on then Draw.rect(0, y, W, 110, COL.on) else Draw.rect(M + 106, y + 109, W - M - 106, 1, COL.line) end
        if not e.key then portrait(e, M, y + 12, 86) end
        local x, w = if e.key then M else M + 106, W - M * 2 - (if e.key then 0 else 122)
        if e.key then text(host.tr(if e.on then "s_on" else "s_off"), W - M, y + 44, 20, if on then COL.black elseif e.on then COL.ink else COL.soft, { align = "right", face = "bold" }) end
        text(e.name, x, y + 16, fitted(e.name, 24, w - 60), if on then COL.black elseif e.known then COL.ink else COL.soft, { face = "bold", max = w - 60 })
        text(e.line, x, y + 48, 18, if on then COL.dim else COL.soft, { max = w })
        if e.share then bar(x, y + 80, w, e.share) end
        if e.active or e.kept then Draw.shape("check", W - M - 28, y + 18, 24, 24, if on then COL.black else COL.ink) end
    end
    if #list > ROWS then
        -- where the list is
        local h = ROWS * 110
        Draw.rect(W - 5, 118 + h * (first - 1) / #list, 3, h * ROWS / #list, COL.soft)
    end
end

local function button(label: string, on: boolean)
    Draw.rect(M, 634, W - M * 2, 54, if on then COL.on else COL.card)
    text(label, W / 2, 647, fitted(label, 22, W - 60), if on then COL.black else COL.soft, { align = "center", face = "bold", max = W - 60 })
end

local function draw_card(e: any)
    portrait(e, M, 72, 132)
    local x, w = M + 146, W - M * 2 - 146
    text(e.name, x, 80, fitted(e.name, 30, w), COL.ink, { face = "bold", max = w })
    text(e.line, x, 120, 19, COL.soft, { max = w })
    if e.share then
        text(e.life, x, 148, 18, COL.soft, { max = w })
        bar(x, 178, w, e.share)
        bar(x, 190, w, e.xp, COL.soft)
    end
    text(e.note, M + 4, 220, 18, COL.soft, { wrap = W - M * 2 - 8 })
    local y = 304
    if e.facts then
        for i, f in e.facts do
            pair(f[1], f[2], y + (i - 1) * 46)
            if f[1] ~= "" and i > 1 then Draw.rect(M, y + (i - 1) * 46 - 12, W - M * 2, 1, COL.line) end
        end
        if e.powers then
            y += #e.facts * 46 + 8
            text(host.tr("a_moves"), M + 4, y, 20, COL.ink, { face = "bold" })
            text(host.tr("a_power"), W - M - 4, y + 2, 16, COL.soft, { align = "right" })
            if #e.powers == 0 then text(host.tr("a_no_moves"), M + 4, y + 40, 18, COL.soft, { wrap = W - M * 2 - 8 }) end
            for n = 1, POWERS do
                local m = e.powers[scroll + n]
                if not m then break end
                local my = y + 34 + (n - 1) * 47
                Draw.rect(M, my, W - M * 2, 42, COL.card)
                text(m.name, M + 14, my + 10, 19, COL.ink, { max = 210 })
                text(tostring(m.accuracy) .. "%", W - M - 12, my + 11, 18, COL.soft, { align = "right" })
                text(if m.power > 0 then tostring(m.power) else m.effect or "-", W - M - 74, my + 11, if m.power > 0 then 19 else 15, COL.ink, { align = "right", max = 130 })
            end
        else
            button(host.tr(if e.all_map then "a_all_map" elseif e.marked then "a_unmark" elseif e.seen == 0 then "a_no_spot" elseif e.seen then "a_mark_seen" else "a_mark"), not e.all_map and e.seen ~= 0)
        end
        return
    end
    for i, s in e.stats do
        local sw = (W - M * 2) / 3
        local sx = M + (i - 0.5) * sw
        text(s[1], sx, y, 17, COL.soft, { align = "center", max = sw - 6 })
        text(tostring(s[2]), sx, y + 22, 26, COL.ink, { align = "center", face = "bold" })
    end
    for i, m in e.moves do
        local my = 374 + (i - 1) * 54
        Draw.rect(M, my, W - M * 2, 48, COL.card)
        text(m[1], M + 16, my + 12, 20, COL.ink, { max = 280 })
        if m[2] > 0 then text(tostring(m[2]), W - M - 16, my + 10, 21, COL.soft, { align = "right", face = "bold" }) end
    end
    button(host.tr(if e.active then "a_in_use" else "a_use"), not e.active)
end

local function list_of(m: any): { any } return if tab == 1 then m.team elseif tab == 2 then m.diary elseif tab == 3 then m.types else m.set end
-- what accept does on an open card
local function card_acts(e: any): boolean return if tab == 1 then not e.active elseif tab == 2 then not e.all_map else false end

local function draw(m: any)
    Draw.rect(0, 0, W, H, COL.screen)
    local list = list_of(m)
    text("Vicemon", M, 22, 27, COL.ink, { face = "bold" })
    text(tostring(if #list == 0 then 0 else pick) .. " / " .. #list, W - M, 26, 20, COL.soft, { align = "right" })
    if card_open and list[pick] then
        draw_card(list[pick])
    else
        for i, t in { "a_team", "a_diary", "a_types", "a_set" } do
            local tw = (W - M * 2) / 4
            local tx = M + (i - 1) * tw
            text(host.tr(t), tx + tw / 2, 71, fitted(host.tr(t), 19, tw - 8), if i == tab then COL.ink else COL.soft, { align = "center", face = "bold", max = tw - 6 })
            Draw.rect(tx, 104, tw, if i == tab then 3 else 1, if i == tab then COL.ink else COL.line)
        end
        draw_list(list)
    end
    local e = list[pick]
    local can = e and (if card_open then card_acts(e) else e.known)
    local more = card_open and e and e.powers and #e.powers > POWERS
    text(if e and e.key then host.tr("a_hint_set", Input.name("accept"), Input.name("back")) elseif more then host.tr("a_scroll", Input.name("down"), Input.name("back")) elseif can then host.tr("a_hint", Input.name("accept"), Input.name("back")) else host.tr("a_hint_back", Input.name("back")),
        W / 2, H - 38, 17, COL.soft, { align = "center", max = W - 40 })
end

local function show(m: any, dt: number)
    draw_inside(dt, function()
        local k = Draw.width() / W
        Draw.map({ 0, 0, k, k })
        draw(m)
    end)
    Draw.map(nil)
    if failed then
        App.close()
        host.say("a_none_phone")
    end
end

local function read_screen()
    local a, b = buffer.create(8), buffer.create(8)
    local ok = pcall(vise.native.call, "GRAPHICS::GET_ACTUAL_SCREEN_RESOLUTION", "buf,buf->", a, b)
    local w, h = buffer.readi32(a, 0), buffer.readi32(b, 0)
    if ok and w >= 320 and h >= 200 and w <= 16384 and h <= 16384 then Draw.set_screen(w, h) end
end

function App.open()
    if open then return end
    open, tab, pick, card_open = true, 1, 1, false
    Input.settle()
    read_screen()
    failed, waited = false, 0
    overlay(true)
    host.log("app opened")
end

function App.close()
    if not open then return end
    open = false
    hold_block = 0.35
    overlay(false)
    host.log("app closed")
end

---------------------------------------------------------------------------
local function buttons(m: any)
    if Input.pressed("back") then
        if card_open then card_open = false else App.close() end
        return
    end
    if not (rt and rt.attached) then return end -- not on the phone yet
    local list = list_of(m)
    if card_open and list[pick] and list[pick].powers then
        local last = math.max(0, #list[pick].powers - POWERS)
        if Input.pressed("down") then scroll += 1 end
        if Input.pressed("up") then scroll -= 1 end
        scroll = math.clamp(scroll, 0, last)
        return
    end
    if Input.pressed("down") and #list > 0 then pick = pick % #list + 1 end
    if Input.pressed("up") and #list > 0 then pick = (pick - 2) % #list + 1 end
    local by = if Input.pressed("right") or Input.pressed("tab_right") then 1 elseif Input.pressed("left") or Input.pressed("tab_left") then -1 else 0
    if not card_open and by ~= 0 then
        tab, pick = (tab - 1 + by) % 4 + 1, 1
        return
    end
    -- in the diary, a card only for the ones already met
    if card_open and not (list[pick] and list[pick].known) then card_open = false end
    if not Input.pressed("accept") or not list[pick] then return end
    if list[pick].key then
        host.toggle(list[pick].key)
    elseif not card_open then
        card_open, scroll = list[pick].known, 0
    elseif not card_acts(list[pick]) then
        return
    elseif tab == 1 then
        host.use(pick)
        card_open = false
    else
        host.mark(list[pick].id)
    end
end

-- Once per tick, after the rest of the mod.
function App.tick(dt: number)
    now += dt
    -- our screen is off the phone or coming off; the mark goes once that went well
    if not open and rt then rt_off() end
    if not rt and mark_left > 0 then
        mark_left -= dt
        if mark_left <= 0 then mark(false) end
    end
    tick_tile(dt)
    if tile then
        local ok, launched = pcall(phone().app_poll, tile)
        if ok and type(launched) == "number" and launched ~= 0 and not open and hold_block <= 0 and not rt and host.free() then App.open() end
    end
    if not open then
        if hold_block > 0 then
            block()
            Input.poll(dt)
            if not rt and not (Input.held("back") or Input.held("accept")) then hold_block -= dt end
        end
        return
    end
    if not App.phone_open() or not host.free() then
        App.close()
        return
    end
    block()
    Draw.begin_frame(dt)
    local backend = Draw.backend()
    if backend ~= "game" and not App.test then
        host.log("app can't be drawn here (" .. tostring(backend) .. ")")
        App.close()
        host.say("a_none_phone")
        return
    end
    Input.poll(dt)
    buttons(host.model())
    if open then
        show(host.model(), dt)
        if not spoke then
            spoke = true
            host.log(string.format("app drawn with %d sprites", Draw.count()))
        end
    end
    Draw.end_frame()
end

-- The game is closing on purpose.
function App.shutdown() mark(false) end

function App.unload()
    if open then App.close() end
    -- freeing the target at once can crash the game, so on a reload it is only taken off
    if rt and rt.attached and not rt.restored and alive(rt.phone) then put_screen(rt.phone, rt.original) end
    mark(false)
    local p = phone()
    if p and tile then pcall(p.app_remove, tile) end
    tile = nil
end

return App

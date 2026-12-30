--!nonstrict
-- Vicemon: everything on screen, drawn with the game's sprites (never the VISE overlay).
-- Plain black panels, white text and thin bars, like the game's own menus.
local Draw = require("vicemon_draw") :: any
local Hud = {}
local ready = false
local PANEL, HEAD, PAPER, SOFT, BLACK = { 0, 0, 0, 0.62 }, { 0, 0, 0, 0.85 }, { 240, 240, 240, 1 }, { 165, 165, 165, 1 }, { 12, 12, 12, 1 }
local LIFE, LOW, TRACK = { 104, 178, 112, 1 }, { 200, 64, 58, 1 }, { 60, 60, 60, 0.9 }

local function begin(dt: number): boolean
    if not ready then
        ready = true
        local a, b = buffer.create(8), buffer.create(8)
        local ok = pcall(vise.native.call, "GRAPHICS::GET_ACTUAL_SCREEN_RESOLUTION", "buf,buf->", a, b)
        local w, h = buffer.readi32(a, 0), buffer.readi32(b, 0)
        if ok and w >= 320 and h >= 200 and w <= 16384 and h <= 16384 then Draw.set_screen(w, h) end
    end
    Draw.begin_frame(dt)
    return Draw.backend() == "game" or Hud.test
end
local function picture(file: any, x: number, y: number, size: number, c: any)
    local p = if type(file) == "string" and file ~= "" and not string.find(file, "..", 1, true) then Draw.picture("vicemon_ui/" .. file) else nil
    if p then
        Draw.image(p, x, y, size, size)
    else
        Draw.rect(x, y, size, size, { 34, 34, 36, 1 })
        Draw.shape("circle", x + size * 0.3, y + size * 0.3, size * 0.4, size * 0.4, c)
    end
end
-- the jar that tries to hold a creature: the creature as motes of light, the light turning
-- behind the glass, a flash when it closes or opens
local function capture(c: any)
    local w = Draw.width()
    local col = c.color
    for _, m in c.motes do
        local s = m.size * 170
        Draw.shape("soft", m.at[1] * w - s / 2, m.at[2] * 1080 - s / 2, s, s, { col[1], col[2], col[3], 0.85 * m.alpha })
        Draw.shape("soft", m.at[1] * w - s / 6, m.at[2] * 1080 - s / 6, s / 3, s / 3, { 255, 255, 255, 0.8 * m.alpha })
    end
    if not c.u then return end
    local x, y, h = c.u * w, c.v * 1080, math.max(26, c.size * 1080)
    if c.full then
        local speed = if c.still then 1.6 else 7
        for i = 0, 4 do
            local a, r = c.t * speed - i * 0.55, 1 - i * 0.14
            local s = h * 0.55 * r
            Draw.shape("soft", x + math.cos(a) * h * 0.13 - s / 2, y + math.sin(a * 1.3) * h * 0.16 - s / 2, s, s, { col[1], col[2], col[3], 0.7 * r })
        end
        Draw.shape("soft", x - h * 0.1, y - h * 0.1, h * 0.2, h * 0.2, { 255, 255, 255, 0.5 + 0.3 * math.sin(c.t * 9) })
    end
    if c.drawn then
        -- the game made no jar: ours, at its place
        local p = Draw.picture("vicemon_ui/jar.png")
        if p then Draw.image(p, x - h / 3, y - h * 0.6, h * 2 / 3, h) else Draw.frame(x - h / 3, y - h / 2, h * 2 / 3, h, 3, PAPER) end
    end
    if c.flash and c.flash < 1 then
        local s, a = h * (1.2 + c.flash * 3), 1 - c.flash
        Draw.shape("soft", x - s / 2, y - s / 2, s, s, { col[1], col[2], col[3], 0.8 * a })
        Draw.shape("soft", x - s / 4, y - s / 4, s / 2, s / 2, { 255, 255, 255, 0.9 * a })
    end
end
local function bar(x: number, y: number, w: number, h: number, share: number, right: boolean?)
    share = math.clamp(share, 0, 1)
    Draw.rect(x, y, w, h, TRACK)
    Draw.rect(if right then x + w * (1 - share) else x, y, w * share, h, if share < 0.25 then LOW else LIFE)
end

-- The way the jar will go. a: { dots = { { x, y } }, ring = { { x, y } }, color, name, at }, places 0 to 1.
function Hud.arc(a: any)
    local w = Draw.width()
    local c = a.color
    for i, p in a.dots do
        local k = i / #a.dots
        local r = 11 - 5 * k
        Draw.shape("circle", p[1] * w - r / 2 - 1.5, p[2] * 1080 - r / 2 - 1.5, r + 3, r + 3, { 8, 12, 22, 0.45 })
        Draw.shape("circle", p[1] * w - r / 2, p[2] * 1080 - r / 2, r, r, { c[1], c[2], c[3], 0.55 + 0.4 * k })
    end
    for _, p in a.ring do Draw.shape("circle", p[1] * w - 4, p[2] * 1080 - 4, 8, 8, c) end
    if a.name and a.at then
        Draw.text(a.name, a.at[1] * w, a.at[2] * 1080 + 22, { size = 24, face = "bold", align = "center", color = c })
    end
end

-- s: { name, line, image, color, share, hint1, hint2, note }
-- tags: { { at, name, level, share, near } }: name, level and health over the ones out in the world
local function world_tags(tags: { any })
    for _, t in tags do
        local size = if t.near then 18 else 15
        local name_w = Draw.text(t.name, 0, 0, { size = size, face = "bold", measure = true })
        local level_w = Draw.text(t.level, 0, 0, { size = size - 2, measure = true })
        local w = math.max(name_w + level_w + 8, if t.near then 96 else 76)
        local x, y = t.at[1] * Draw.width() - w / 2, t.at[2] * 1080 - size - 24
        Draw.rect(x - 8, y - 5, w + 16, size + 21, PANEL)
        Draw.text(t.name, x, y, { size = size, face = "bold", color = PAPER })
        Draw.text(t.level, x + w, y + 1, { size = size - 2, align = "right", color = SOFT })
        bar(x, y + size + 6, w, 4, t.share)
    end
end

-- s: nil while the jar is put away
function Hud.hand(dt: number, s: any, tags: { any })
    if not s and #tags == 0 then return end
    if begin(dt) then
        world_tags(tags)
    end
    if s and (Draw.backend() == "game" or Hud.test) then
        local x, y = Draw.width() - 440, 846
        Draw.rect(x, y, 380, 92, PANEL)
        picture(s.image, x, y, 92, s.color)
        Draw.text(s.name, x + 108, y + 11, { size = 25, face = "bold", color = PAPER, max_width = 256 })
        Draw.text(s.line, x + 108, y + 43, { size = 18, color = SOFT, max_width = 256 })
        bar(x + 108, y + 73, 256, 6, s.share)
        Draw.text(s.hint1, x + 380, y + 104, { size = 18, align = "right", color = PAPER, max_width = 560 })
        Draw.text(s.hint2, x + 380, y + 130, { size = 17, align = "right", color = SOFT, max_width = 380 })
        if s.arc then
            Hud.arc(s.arc)
        else
            Draw.shape("circle", Draw.width() / 2 - 3, 537, 6, 6, { 255, 255, 255, 0.85 })
        end
    end
    Draw.end_frame()
end

-- The wheel of creatures: portraits in a ring, the one pointed at in the middle.
-- s: { items = { { image, color, share, on, now, dim } }, center = { name, line, share, note }, hint, page }
function Hud.wheel(dt: number, s: any)
    if begin(dt) then
        local cx, cy, ring = Draw.width() / 2, 540, 268
        local disc = Draw.picture("vicemon_ui/wheel.png")
        if disc then Draw.image(disc, cx - 370, cy - 370, 740, 740) else Draw.shape("circle", cx - 370, cy - 370, 740, 740, { 0, 0, 0, 0.6 }) end
        for i, p in s.items do
            local a = (i - 1) / #s.items * math.pi * 2
            local size = if p.on then 136 else 108
            local x, y = cx + math.sin(a) * ring - size / 2, cy - math.cos(a) * ring - size / 2
            if p.on then Draw.rect(x - 5, y - 5, size + 10, size + 22, PAPER) elseif p.now then Draw.rect(x - 3, y - 3, size + 6, size + 20, SOFT) end
            picture(p.image, x, y, size, p.color)
            if p.dim then Draw.rect(x, y, size, size, { 0, 0, 0, 0.6 }) end
            Draw.rect(x, y + size, size, 14, BLACK)
            bar(x + 5, y + size + 4, size - 10, 6, p.share)
        end
        local c = s.center
        if c then
            Draw.text(c.name, cx, cy - 54, { size = 32, face = "bold", align = "center", color = PAPER, max_width = 290 })
            Draw.text(c.line, cx, cy - 10, { size = 19, align = "center", color = SOFT, max_width = 290 })
            bar(cx - 100, cy + 26, 200, 6, c.share)
            Draw.text(if c.note ~= "" then c.note else s.hint, cx, cy + 48, { size = 17, align = "center", color = if c.note ~= "" then LOW else SOFT, max_width = 290 })
        end
        if s.page ~= "" then
            local tw = Draw.text(s.page, 0, 0, { size = 19, face = "bold", measure = true })
            Draw.rect(cx - tw / 2 - 18, 932, tw + 36, 42, PANEL)
            Draw.text(s.page, cx, 941, { size = 19, face = "bold", align = "center", color = PAPER })
        end
    end
    Draw.end_frame()
end

local seen: { [string]: number } = {}
function Hud.reset() seen = {} end
-- one fighter, at a top corner of the screen
local function corner(right: boolean, s: any, dt: number)
    local side = if right then "right" else "left"
    local w, h = 560, 96
    local x, y = if right then Draw.width() - 60 - w else 60, 84 -- under the launcher's FPS counter
    local shown = seen[side] or s.share
    shown += math.clamp(s.share - shown, -dt * 0.7, dt * 0.7)
    seen[side] = shown
    Draw.rect(x, y, w, h, PANEL)
    picture(s.image, if right then x + w - h else x, y, h, s.color)
    local near, far = if right then x + w - h - 16 else x + h + 16, if right then x + 16 else x + w - 16
    local other = if right then "left" else "right"
    Draw.text(s.name, near, y + 9, { size = 27, face = "bold", align = side, color = PAPER, max_width = 290 })
    Draw.text(s.owner, far, y + 14, { size = 17, face = "bold", align = other, color = SOFT })
    Draw.text(s.line, near, y + 43, { size = 18, align = side, color = SOFT })
    Draw.text(s.life, far, y + 42, { size = 19, face = "bold", align = other, color = PAPER })
    bar(math.min(near, far), y + 74, math.abs(far - near), 8, shown, right)
end

-- s: { mine, foe, title, message, rows = { { label, right, color } }, pick, cap, tags = { { at, name, color } } }
function Hud.battle(dt: number, s: any)
    if begin(dt) then
        local w = Draw.width()
        if s.cap then capture(s.cap) end
        -- a name over each animal: the small ones get lost in the grass
        for _, t in s.tags do
            local x, y = t.at[1] * w, t.at[2] * 1080
            Draw.text(t.name, x, y - 44, { size = 20, face = "bold", align = "center", color = PAPER })
            Draw.shape("tri_down", x - 9, y - 18, 18, 18, t.color)
        end
        corner(false, s.mine, dt)
        corner(true, s.foe, dt)
        if s.message ~= "" then
            -- like the game's subtitles
            local tw = Draw.text(s.message, 0, 0, { size = 28, measure = true })
            Draw.rect(w / 2 - tw / 2 - 22, 942, tw + 44, 50, PANEL)
            Draw.text(s.message, w / 2, 950, { size = 28, align = "center", color = PAPER })
        end
        if s.rows then
            local n, rh, x = #s.rows, 46, w - 520 -- on the right: the minimap is on the left
            local y = 1020 - n * rh
            Draw.rect(x, y - 44, 460, 44, HEAD)
            Draw.text(s.title, x + 16, y - 36, { size = 20, face = "bold", color = PAPER, max_width = 330 })
            Draw.text(s.pick .. " / " .. n, x + 444, y - 35, { size = 18, align = "right", color = SOFT })
            for i, r in s.rows do
                local on, ry = i == s.pick, y + (i - 1) * rh
                Draw.rect(x, ry, 460, rh, if on then PAPER else PANEL)
                Draw.text(r[1], x + 16, ry + 9, { size = 22, color = if on then BLACK else PAPER, max_width = 290 })
                if r[2] then Draw.text(r[2], x + 444, ry + 12, { size = 18, align = "right", color = if on then { 70, 70, 70, 1 } else SOFT, max_width = 140 }) end
            end
        end
    end
    Draw.end_frame()
end

return Hud

--!nonstrict
-- Vicemon: the battle camera, a slow swing beside the two animals.
local World = require("vicemon_world")
local call = vise.native.call
local Camera = {}
local cam: number? = nil
local at: any = nil

local function aim(p, q): (number, number)
    local dx, dy, dz = q[1] - p[1], q[2] - p[2], q[3] - p[3]
    return math.atan2(dz, math.sqrt(dx * dx + dy * dy)), math.atan2(-dx, dy)
end
local function place(): ({ number }, { number })
    local a = at.angle + math.sin(at.t * 0.22) * 0.3
    return { at.x + math.cos(a) * at.r, at.y + math.sin(a) * at.r, at.z + at.h }, { at.x, at.y, at.z + 0.35 }
end

function Camera.stop()
    local c = cam
    cam, at = nil, nil
    if not c then return end
    pcall(call, "CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, false, 0, true, false, 0)
    pcall(call, "CAMERA::SET_CAM_ACTIVE", "i32,b->", c, false)
    pcall(call, "CAMERA::DESTROY_CAM", "i32,b->", c, false)
end

-- Beside the middle of the two, on the side the angle says.
function Camera.start(x: number, y: number, z: number, angle: number, r: number, h: number)
    Camera.stop()
    World.step("battle camera")
    at = { x = x, y = y, z = z, angle = angle, r = r, h = h, t = 0 }
    local p, q = place()
    local rx, rz = aim(p, q)
    local ok, c = pcall(call, "CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32", vise.joaat("DEFAULT_SCRIPTED_CAMERA"),
        p[1], p[2], p[3], rx, 0, rz, 48, true, 2)
    if not ok or type(c) ~= "number" or c == 0 then
        World.log("camera not made: " .. tostring(c))
        at = nil
        return
    end
    cam = c
    pcall(call, "CAMERA::SET_CAM_ACTIVE", "i32,b->", c, true)
    pcall(call, "CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, false, 0, true, false, 0)
end

-- Goes smoothly to another place to look at, and another distance and height.
function Camera.frame(dt: number, x: number, y: number, z: number, r: number, h: number)
    if not cam then return end
    local k = math.min(1, dt * 2.5)
    at.x += (x - at.x) * k
    at.y += (y - at.y) * k
    at.z += (z - at.z) * k
    at.r += (r - at.r) * k
    at.h += (h - at.h) * k
end
-- where it is, for a light
function Camera.spot(): (number?, number?, number?)
    if not cam then return nil, nil, nil end
    local p = place()
    return p[1], p[2], p[3]
end

function Camera.tick(dt: number)
    if not cam then return end
    at.t += dt
    local p, q = place()
    local rx, rz = aim(p, q)
    pcall(call, "CAMERA::SET_CAM_COORD", "i32,v3,b->", cam, p[1], p[2], p[3], false)
    pcall(call, "CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", cam, rx, 0, rz, 2, false)
end

return Camera

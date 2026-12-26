-- Cronos VR - surface frame (gravity boots)
--
-- Wall walking turns the pawn capsule onto walls and ceilings (no engine custom
-- gravity: CharacterMovement gravity stays (0,0,-1)). The game's View is always
-- built as capsule frame * local yaw * local pitch, so the capsule's up vector is
-- "up" for looking, holsters and anything placed around the head.
--
-- roomscale_turn.lua publishes the current surface up each tick (M.setUp); on flat
-- ground it is world Z and every helper below reduces to the old yaw-only math.
--
-- Vectors are plain tables {X, Y, Z} (UE world space). Angles in radians unless named *Deg.

local M = {}

local DEG = math.pi / 180

local up = { X = 0, Y = 0, Z = 1 }

function M.vec(x, y, z) return { X = x, Y = y, Z = z } end
function M.copy(v) return { X = v.X, Y = v.Y, Z = v.Z } end
function M.dot(a, b) return a.X * b.X + a.Y * b.Y + a.Z * b.Z end
function M.cross(a, b)
    return { X = a.Y * b.Z - a.Z * b.Y, Y = a.Z * b.X - a.X * b.Z, Z = a.X * b.Y - a.Y * b.X }
end
function M.scale(v, s) return { X = v.X * s, Y = v.Y * s, Z = v.Z * s } end
function M.add(a, b) return { X = a.X + b.X, Y = a.Y + b.Y, Z = a.Z + b.Z } end
function M.sub(a, b) return { X = a.X - b.X, Y = a.Y - b.Y, Z = a.Z - b.Z } end
function M.len(v) return math.sqrt(M.dot(v, v)) end
function M.normalize(v)
    local l = M.len(v)
    if l < 1e-9 then return nil end
    return { X = v.X / l, Y = v.Y / l, Z = v.Z / l }
end

-- v with its component along unit n removed, normalized (nil if v is parallel to n)
function M.projectOnPlane(v, n)
    return M.normalize(M.sub(v, M.scale(n, M.dot(v, n))))
end

-- Rodrigues: v rotated by angle about unit axis (positive = X towards Y about Z, like UE yaw)
function M.rotateAbout(v, axis, angle)
    local c, s = math.cos(angle), math.sin(angle)
    local kxv = M.cross(axis, v)
    local kd = M.dot(axis, v) * (1 - c)
    return { X = v.X * c + kxv.X * s + axis.X * kd,
             Y = v.Y * c + kxv.Y * s + axis.Y * kd,
             Z = v.Z * c + kxv.Z * s + axis.Z * kd }
end

-- v carried by the smallest rotation that takes unit `from` onto unit `to`
-- (parallel transport: no spin about the new up)
function M.transport(v, from, to)
    local c = M.dot(from, to)
    if c > 0.9999999 then return M.copy(v) end
    local axis = M.normalize(M.cross(from, to))
    if axis == nil then
        -- opposite: any axis perpendicular to `from`
        axis = M.projectOnPlane(math.abs(from.X) < 0.9 and M.vec(1, 0, 0) or M.vec(0, 1, 0), from)
        return M.rotateAbout(v, axis, math.pi)
    end
    return M.rotateAbout(v, axis, math.acos(math.max(-1, math.min(1, c))))
end

-- signed angle from a to b about unit n (a, b in the plane of n)
function M.signedAngle(a, b, n)
    return math.atan(M.dot(M.cross(a, b), n), M.dot(a, b))
end

-- UE FRotationMatrix axes of a rotator (degrees)
function M.axes(pitchDeg, yawDeg, rollDeg)
    local p, y, r = pitchDeg * DEG, yawDeg * DEG, rollDeg * DEG
    local SP, CP, SY, CY, SR, CR = math.sin(p), math.cos(p), math.sin(y), math.cos(y), math.sin(r), math.cos(r)
    return { X = CP * CY, Y = CP * SY, Z = SP },
           { X = SR * SP * CY - CR * SY, Y = SR * SP * SY + CR * CY, Z = -SR * CP },
           { X = -(CR * SP * CY + SR * SY), Y = CY * SR - CR * SP * SY, Z = CR * CP }
end

function M.axesOf(rot)
    return M.axes(rot.Pitch or rot.pitch or 0, rot.Yaw or rot.yaw or 0, rot.Roll or rot.roll or 0)
end

-- rotator (degrees) of an orthonormal frame given its forward X and up Z (UE FMatrix::Rotator)
function M.rotatorFromXZ(X, Z)
    local Y = M.cross(Z, X)
    local pitch = math.atan(X.Z, math.sqrt(X.X * X.X + X.Y * X.Y))
    local yaw = math.atan(X.Y, X.X)
    local syAxis = { X = -math.sin(yaw), Y = math.cos(yaw), Z = 0 }
    local roll = math.atan(M.dot(Z, syAxis), M.dot(Y, syAxis))
    return pitch / DEG, yaw / DEG, roll / DEG
end

-- Heading (unit, in the plane of n) of a frame with axes X (forward), Y (right).
-- Forward projected onto the plane; near straight up/down the right vector decides.
function M.heading(X, Y, n)
    if math.abs(M.dot(X, n)) < 0.9999 then
        local h = M.projectOnPlane(X, n)
        if h ~= nil then return h end
    end
    local r = M.projectOnPlane(Y, n)
    if r == nil then return nil end
    return M.cross(r, n)
end

-- pitch (radians) of forward X above the plane of n
function M.pitch(X, n)
    return math.asin(math.max(-1, math.min(1, M.dot(X, n))))
end

-- quaternion {X,Y,Z,W} of the frame with axes f (forward), r (right), u (up)
function M.quatFromAxes(f, r, u)
    local trace = f.X + r.Y + u.Z
    if trace > 0 then
        local s = 0.5 / math.sqrt(trace + 1)
        return { X = (r.Z - u.Y) * s, Y = (u.X - f.Z) * s, Z = (f.Y - r.X) * s, W = 0.25 / s }
    elseif f.X > r.Y and f.X > u.Z then
        local s = 2 * math.sqrt(1 + f.X - r.Y - u.Z)
        return { X = 0.25 * s, Y = (r.X + f.Y) / s, Z = (u.X + f.Z) / s, W = (r.Z - u.Y) / s }
    elseif r.Y > u.Z then
        local s = 2 * math.sqrt(1 + r.Y - f.X - u.Z)
        return { X = (r.X + f.Y) / s, Y = 0.25 * s, Z = (u.Y + r.Z) / s, W = (u.X - f.Z) / s }
    else
        local s = 2 * math.sqrt(1 + u.Z - f.X - r.Y)
        return { X = (u.X + f.Z) / s, Y = (u.Y + r.Z) / s, Z = 0.25 * s, W = (f.Y - r.X) / s }
    end
end

-- ─── current surface up (set by roomscale_turn.lua) ───

function M.setUp(v)
    local n = v and M.normalize(v)
    up = n or { X = 0, Y = 0, Z = 1 }
end

function M.up() return M.copy(up) end

-- Head-relative basis for zones placed around the player: forward = head heading in the
-- surface plane, right, up = surface up. On flat ground: (cos yaw, sin yaw, 0), (-sin, cos, 0), Z.
function M.headBasis(headRot)
    local u = M.copy(up)
    local X, Y = M.axesOf(headRot)
    local f = M.heading(X, Y, u) or M.projectOnPlane(M.vec(1, 0, 0), u) or M.vec(1, 0, 0)
    return f, M.cross(u, f), u
end

return M

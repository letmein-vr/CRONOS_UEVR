-- Cronos VR - body and legs in IK Arms mode (2026-12-28)
--
-- Follows the Outer Worlds 2 / Avowed ik_body: the game's own animated character (pawn.Mesh) stays hidden and is only the
-- source of the LEG animation; a PoseableMeshComponent copy of the same mesh is posed from it every tick, with the upper
-- body put upright under the IK arm rig. Neck and forearms of the copy are scaled away (the head is the camera, the
-- forearms are the rig's), its upper arms are the rig's.
--
-- What is different because Cronos is a third-person game (measured 2026-12-28):
--   * Character materials dither when the camera is close to the ROOT of their attachment chain, so the copy can't hang on
--     the pawn. It hangs on the rig mesh (rooted on the HMD component), like the gun.
--   * The rig takes the full HMD rotation around an offset 21 cm below the eye: looking down swings the shoulders 20 cm
--     back and up. Fine for bare arms, not for a torso. While the body is on, the rig stands upright (heading only) and its
--     shoulders pivot about the neck (uprightRig).
--   * Walking: the locomotion is directional (its MoveXYAngle = velocity relative to the capsule, and the capsule follows
--     the head, roomscale_turn.lua), so strafing and backpedalling legs already match the movement. Nothing to do.
--   * Standing: the stance is bladed, hips turned ~38 deg to the right. It is squared while standing (squareStance).
--   * Turning: the game plays no turn animation because the capsule follows the head 1:1, the feet would swivel with every
--     look. While standing the hips stay put and the spine twists, until the head has turned HIP_TWIST_MAX. Measured
--     against the roomscale base heading, so stick turns (the player's own legs don't move) carry the hips along.
--   * Pelvis height: the animations lower it a lot (running backwards 96 -> 75 cm) while the VR head stays up. The spine is
--     only allowed to stretch / compress a little, the rest moves the pelvis, and the legs are solved back onto the
--     animated feet. This also bends the knees when the player really crouches.
-- Everything is built about the capsule's up vector (cronos/surface_frame.lua), so it holds on walls (gravity boots).
--   * The helmet and the fittings around it (rings, hoses) are skinned to spine_04, like the chest, so scaling the neck
--     away doesn't remove them (mesh data, 2026-12-28). The helmet is a material slot of its own and is not drawn. The
--     fittings share the "Parts" slot with belt, bag, shoulder and belly parts: that slot is drawn by a second copy, in
--     which spine_04 is collapsed. Costs only some small fittings on the chest.
-- Hidden during cutscenes, vents and ladders: the game's own body is shown there (hands.lua).

local uevrUtils = require("libs/uevr_utils")
local configui  = require("libs/configui")
local ik        = require("libs/ik")
local sf        = require("cronos/surface_frame")

local PELVIS, CHEST, NECK = "pelvis", "spine_05", "neck_01"
local SPINE = { "spine_01", "spine_02", "spine_03", "spine_04", "spine_05" } -- parents before children
local CLAVICLES = { "clavicle_l", "clavicle_r" }
local ARMS = { -- the upper arm first; its other helper bones hang off these
    { "upperarm_l", "upperarm_twist_01_l", "upperarm_twist_02_l", "upperarm_correctiveRoot_l" },
    { "upperarm_r", "upperarm_twist_01_r", "upperarm_twist_02_r", "upperarm_correctiveRoot_r" },
}
local LEGS = { { "thigh_l", "calf_l", "foot_l", "ball_l" }, { "thigh_r", "calf_r", "foot_r", "ball_r" } }
local HIDDEN_BONES = { NECK, "lowerarm_l", "lowerarm_r" }

local TICK_PRIORITY = -600       -- after the rig's solve (0), before the gun lock (-1000)
local ALWAYS_TICK_POSE_AND_REFRESH_BONES = 0
local RTS_COMPONENT = 2
local SETTLE_S = 0.3             -- a new PoseableMesh re-initialises its bones on its first ticks
local CHECK_S = 0.5              -- mesh / material change check
local BOUNDS_SCALE = 4.0
local HELMET_MATERIAL = "helmet" -- in the name of the slot's material (MID_Trav_Helmet_ML_...)
local PARTS_MATERIAL = "_parts"  -- Trav_Parts_ML
local PARTS_COLLAPSED = "spine_04" -- the bone the fittings around the head hang on
local NO_SECTION = 999           -- ShowMaterialSection: no such section, so the material slot number counts
local NECK_PIVOT = 9.0           -- cm below the eye: the head turns about this point, the shoulders hang below it
local SPINE_MIN, SPINE_MAX = 0.85, 1.25 -- allowed spine length, relative to the reference pose
local PELVIS_MIN_Z = 25.0
local KNEE_TOE_PULL = 8.0        -- cm: a nearly straight leg has no knee direction of its own, its toes give it
local WALK_SPEED = 15.0          -- cm/s: slower counts as standing
local HIP_TWIST_MAX = math.rad(50)
local HIP_TURN_RATE = 7.0        -- 1/s, how fast the hips catch up
local STANCE_RATE = 5.0          -- 1/s, blend between squared (standing) and animated (moving) hips

_G.CRONOS_SECTIONS = _G.CRONOS_SECTIONS or {}
table.insert(_G.CRONOS_SECTIONS, { order = 1.5, label = "Body and Legs", layout = {
    { widgetType = "checkbox", id = "ikb_enabled", label = "Show my body and legs (IK Arms only)", initialValue = false },
    { widgetType = "slider_float", id = "ikb_body_forward", label = "Body forward / back (cm)", initialValue = -13.0, range = {-30.0, 30.0} },
    { widgetType = "slider_float", id = "ikb_body_up", label = "Chest height (cm)", initialValue = 0.0, range = {-20.0, 20.0} },
    { widgetType = "checkbox", id = "ikb_square_stance", label = "Square stance while standing (off = the game's sideways stance)", initialValue = true },
    { widgetType = "checkbox", id = "ikb_hip_twist", label = "Legs stay put when I only turn my head", initialValue = true },
    { widgetType = "text", id = "ikb_status", label = "Body: -" },
}})

local function num(id, default)
    local v = configui.getValue(id)
    return type(v) == "number" and v or default
end

local function log(text)
    pcall(function() uevr.params.functions.log_info("[ik_body] " .. text) end)
end

local lastStatus = nil
local function setStatus(text)
    if lastStatus == text then return end
    lastStatus = text
    configui.setLabel("ikb_status", "Body: " .. text)
    log(text)
end

local fnames = {}
local function fname(s)
    if fnames[s] == nil then fnames[s] = uevrUtils.fname_from_string(s) end
    return fnames[s]
end

local function addressOf(object)
    local ok, address = pcall(function() return object:get_address() end)
    return ok and address or nil
end

-- ---------------------------------------------------------------------------------------------
-- Quaternions { x, y, z, w } and vectors { X, Y, Z } as plain tables
-- ---------------------------------------------------------------------------------------------
local function qmul(a, b) -- b first, then a (UE order)
    return { x = a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
             y = a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
             z = a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
             w = a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z }
end
local function qinv(q) return { x = -q.x, y = -q.y, z = -q.z, w = q.w } end
local function qnorm(q)
    local l = math.sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
    return { x = q.x / l, y = q.y / l, z = q.z / l, w = q.w / l }
end
local function qrot(q, v)
    local u = { X = q.x, Y = q.y, Z = q.z }
    local t = sf.scale(sf.cross(u, v), 2)
    return sf.add(sf.add(v, sf.scale(t, q.w)), sf.cross(u, t))
end
local function qyaw(angle) return { x = 0, y = 0, z = math.sin(angle / 2), w = math.cos(angle / 2) } end
local function yawOf(q) return math.atan(2 * (q.w * q.z + q.x * q.y), 1 - 2 * (q.y * q.y + q.z * q.z)) end
-- part t (0..1) of the rotation q
local function qpart(q, t)
    local s = q.w < 0 and -1 or 1
    return qnorm({ x = q.x * s * t, y = q.y * s * t, z = q.z * s * t, w = q.w * s * t + (1 - t) })
end
-- smallest rotation from direction a to direction b
local function qbetween(a, b)
    local na, nb = sf.normalize(a), sf.normalize(b)
    if na == nil or nb == nil then return { x = 0, y = 0, z = 0, w = 1 } end
    local d = sf.dot(na, nb)
    if d < -0.9999 then return { x = 0, y = 0, z = 0, w = 1 } end
    local c = sf.cross(na, nb)
    return qnorm({ x = c.X, y = c.Y, z = c.Z, w = 1 + d })
end
local function qrotator(q) -- FQuat::Rotator, degrees
    local s = q.z * q.x - q.w * q.y
    local yaw = math.atan(2 * (q.w * q.z + q.x * q.y), 1 - 2 * (q.y * q.y + q.z * q.z))
    if s < -0.4999995 then return -90, math.deg(yaw), math.deg(-yaw - 2 * math.atan(q.x, q.w)) end
    if s > 0.4999995 then return 90, math.deg(yaw), math.deg(yaw - 2 * math.atan(q.x, q.w)) end
    return math.deg(math.asin(2 * s)), math.deg(yaw),
           math.deg(math.atan(-2 * (q.w * q.x + q.y * q.z), 1 - 2 * (q.x * q.x + q.y * q.y)))
end
-- an engine transform as { q, p }
local function readTransform(t)
    local r, p = t.Rotation, t.Translation
    return { q = { x = r.X, y = r.Y, z = r.Z, w = r.W }, p = { X = p.X, Y = p.Y, Z = p.Z } }
end

-- ---------------------------------------------------------------------------------------------
-- State
-- ---------------------------------------------------------------------------------------------
local body = nil            -- the posed copy (PoseableMeshComponent)
local small = nil           -- the second copy, draws only the small parts
local bodyMaterials = {}    -- [slot] = material address
local assetAddress = nil    -- skeletal mesh of the copy
local source = { address = nil, comp = nil, tickOption = nil }
local ref = nil             -- [bone] = { q, p } reference pose in component space
local unsupported = nil     -- mesh asset address without the expected bones
local builtAt, nextCheck = 0, 0
local uprightOn = false     -- read by the rig hook: the body is wanted, stand upright
local hip = { angle = nil, turning = false, square = 1 } -- hips heading relative to the roomscale base (radians)

local function destroyBody()
    if body ~= nil and uevrUtils.getValid(body) ~= nil then uevrUtils.destroyComponent(body, true, false) end
    if small ~= nil and uevrUtils.getValid(small) ~= nil then uevrUtils.destroyComponent(small, true, false) end
    small = nil
    body, bodyMaterials, assetAddress, ref = nil, {}, nil, nil
end

local function release()
    uprightOn = false
    if source.address == nil then return end
    destroyBody()
    if source.tickOption ~= nil and uevrUtils.getValid(source.comp) ~= nil then
        pcall(function() source.comp.VisibilityBasedAnimTickOption = source.tickOption end)
    end
    source = { address = nil, comp = nil, tickOption = nil }
    hip = { angle = nil, turning = false, square = 1 }
end

-- ---------------------------------------------------------------------------------------------
-- The rig stands upright while the body is on
-- ---------------------------------------------------------------------------------------------
-- heading of the head in the plane of `up`; the head's up vector takes over when looking steeply down or up
local function headFrame(rot)
    local up = sf.up()
    local X, Y, Z = sf.axesOf(rot)
    local flatX = sf.sub(X, sf.scale(up, sf.dot(X, up)))
    local flatZ = sf.sub(Z, sf.scale(up, sf.dot(Z, up)))
    local forward = sf.normalize(sf.add(flatX, sf.scale(flatZ, -sf.dot(X, up))))
    if forward == nil then forward = sf.heading(X, Y, up) end
    return forward, sf.cross(up, forward), up, X, Y, Z
end

-- Replaces Rig:applyEnhancedMeshRotation on this rig (libs/ik.lua calls it at the start of each solve). The mesh hangs on
-- the HMD component with an absolute rotation, so its relative location is in the head's own frame.
local function hookRig(rig)
    if rig == nil or rig.applyEnhancedMeshRotation == nil or rawget(rig, "ikBodyHooked") then return end
    local original = rig.applyEnhancedMeshRotation
    rawset(rig, "ikBodyHooked", true)
    rawset(rig, "applyEnhancedMeshRotation", function(self, mesh, rotation)
        local offset = self.meshLocationOffset
        if not uprightOn or rotation == nil or mesh == nil or offset == nil or self.coupling ~= 2 or mesh.AttachParent == nil then
            return original(self, mesh, rotation)
        end
        local forward, _, up, X, Y, Z = headFrame(mesh.AttachParent:K2_GetComponentRotation())
        local s = sf.add(sf.add(sf.scale(X, offset.X), sf.scale(Y, offset.Y)), sf.scale(Z, -NECK_PIVOT))
        s = sf.add(s, sf.scale(up, offset.Z + NECK_PIVOT))
        local pitch, yaw, roll = sf.rotatorFromXZ(forward, up)
        mesh:K2_SetRelativeLocationAndRotation(uevrUtils.vector(sf.dot(s, X), sf.dot(s, Y), sf.dot(s, Z)),
            kismet_math_library:ComposeRotators(self.meshRotationOffset, uevrUtils.rotator(pitch, yaw, roll)),
            false, reusable_hit_result, false)
    end)
end
ik.registerOnMeshCreatedCallback(function(meshList, rig) pcall(hookRig, rig) end)

-- ---------------------------------------------------------------------------------------------
-- Building the copy
-- ---------------------------------------------------------------------------------------------
local function readReference(comp)
    local result = {}
    local function get(bone)
        if result[bone] ~= nil then return result[bone] end
        local index = comp:GetBoneIndex(fname(bone))
        if index < 0 then return nil end
        local t = readTransform(comp:GetRefPoseTransform(index))
        if index > 0 then
            local parent = get(comp:GetParentBone(fname(bone)):to_string())
            if parent == nil then return nil end
            t = { q = qnorm(qmul(parent.q, t.q)), p = sf.add(parent.p, qrot(parent.q, t.p)) }
        end
        result[bone] = t
        return t
    end
    local function need(list)
        for _, bone in ipairs(list) do if get(bone) == nil then return false end end
        return true
    end
    if not (need({ PELVIS }) and need(SPINE) and need(CLAVICLES) and need(HIDDEN_BONES)
        and need(ARMS[1]) and need(ARMS[2]) and need(LEGS[1]) and need(LEGS[2])) then return nil end
    return result
end

local function newCopy(asset, rigMesh)
    local copy = uevrUtils.create_component_of_class("Class /Script/Engine.PoseableMeshComponent")
    if copy == nil then return nil end
    copy:SetVisibility(false, false)
    copy:SetSkinnedAssetAndUpdate(asset, true)
    copy:K2_AttachTo(rigMesh, fname("None"), 0, false)
    copy.VisibilityBasedAnimTickOption = ALWAYS_TICK_POSE_AND_REFRESH_BONES
    copy.BoundsScale = BOUNDS_SCALE
    copy:SetCastShadow(false) -- it would be a shadow without head and forearms; the game's ShadowMesh is untouched
    return copy
end

local function build(comp, rigMesh)
    destroyBody()
    local asset = comp.SkeletalMesh
    if asset == nil then return end
    local address = addressOf(asset)
    if unsupported == address then return end
    ref = readReference(comp)
    if ref == nil then
        unsupported = address
        setStatus("this character's skeleton is not supported")
        return
    end
    body = newCopy(asset, rigMesh)
    if body == nil then return end
    small = newCopy(asset, rigMesh)
    assetAddress, bodyMaterials = address, {}
    builtAt, nextCheck = os.clock(), 0
    log("copy made: " .. asset:get_full_name())
end

local function showSlot(copy, slot, value)
    for lod = 0, copy:GetNumLODs() - 1 do copy:ShowMaterialSection(slot, NO_SECTION, value, lod) end
end

local function updateMaterials(comp)
    local materials = comp:GetMaterials() or {}
    for i = 1, #materials do
        local address = addressOf(materials[i])
        if address ~= nil and bodyMaterials[i] ~= address then
            bodyMaterials[i] = address
            local name = (materials[i]:get_full_name():match("([^%.]+)$") or ""):lower()
            local isPart = small ~= nil and name:find(PARTS_MATERIAL, 1, true) ~= nil
            body:SetMaterial(i - 1, materials[i])
            showSlot(body, i - 1, not isPart and name:find(HELMET_MATERIAL, 1, true) == nil)
            if small ~= nil then
                small:SetMaterial(i - 1, materials[i])
                showSlot(small, i - 1, isPart)
            end
        end
    end
end

-- ---------------------------------------------------------------------------------------------
-- Posing
-- ---------------------------------------------------------------------------------------------
local one, tiny = nil, nil

local function setTransform(bone, transform, space)
    body:SetBoneTransformByName(fname(bone), transform, space)
    if small ~= nil then
        small:SetBoneTransformByName(fname(bone), transform, space)
        -- its children get their own full-size transforms after this
        if bone == PARTS_COLLAPSED then small:SetBoneScaleByName(fname(bone), tiny, EBoneSpaces.ComponentSpace) end
    end
end

local function setBone(bone, q, p)
    local pitch, yaw, roll = qrotator(q)
    setTransform(bone, kismet_math_library:MakeTransform(uevrUtils.vector(p.X, p.Y, p.Z), uevrUtils.rotator(pitch, yaw, roll), one),
        EBoneSpaces.ComponentSpace)
end

-- how far the hips are turned away from the torso (radians), see the header
local function hipTwist(pawn, forward, up, delta)
    local v = pawn.CharacterMovement.Velocity
    local moving = v.X * v.X + v.Y * v.Y + v.Z * v.Z > WALK_SPEED * WALK_SPEED
    local step = math.min(1, delta * STANCE_RATE)
    hip.square = hip.square + ((moving and 0 or 1) - hip.square) * step

    local base = _G.cronosBaseHeading ~= nil and _G.cronosBaseHeading() or nil
    if base == nil or configui.getValue("ikb_hip_twist") == false then
        hip.angle = nil
        return 0
    end
    local head = sf.signedAngle(base, forward, up)
    if hip.angle == nil then hip.angle = head end
    local twist = (hip.angle - head + math.pi) % (2 * math.pi) - math.pi
    if moving or math.abs(twist) > HIP_TWIST_MAX then hip.turning = true end
    if hip.turning then
        twist = twist * math.max(0, 1 - delta * HIP_TURN_RATE)
        if not moving and math.abs(twist) < 0.05 then hip.turning = false end
    end
    hip.angle = head + twist
    return twist
end

-- the leg from its (moved) hip back onto the foot position `target`; a bent knee keeps its side, a straight one follows the toes
local function solveLeg(bones, thigh, calf, foot, ball, target)
    local a, b = sf.len(sf.sub(calf.p, thigh.p)), sf.len(sf.sub(foot.p, calf.p))
    local line = sf.sub(target, thigh.p)
    local distance = sf.len(line)
    local dir = sf.normalize(line)
    if dir == nil then return end
    distance = math.max(math.abs(a - b) + 1, math.min(distance, (a + b) * 0.998))
    local toes = sf.normalize(sf.vec(ball.p.X - foot.p.X, ball.p.Y - foot.p.Y, 0))
    if toes == nil or toes.Y <= 0 then toes = sf.vec(0, 1, 0) end -- a trailing foot points down / back
    local bend = sf.sub(calf.p, thigh.p)
    bend = sf.sub(bend, sf.scale(dir, sf.dot(bend, dir)))
    local pole = sf.projectOnPlane(sf.add(bend, sf.scale(toes, KNEE_TOE_PULL)), dir)
    if pole == nil then return end
    local along = (a * a + distance * distance - b * b) / (2 * distance)
    local out = math.sqrt(math.max(0, a * a - along * along))
    local knee = sf.add(thigh.p, sf.add(sf.scale(dir, along), sf.scale(pole, out)))
    local ankle = sf.add(thigh.p, sf.scale(dir, distance))
    setBone(bones[1], qmul(qbetween(sf.sub(calf.p, thigh.p), sf.sub(knee, thigh.p)), thigh.q), thigh.p)
    setBone(bones[2], qmul(qbetween(sf.sub(foot.p, calf.p), sf.sub(ankle, knee)), calf.q), knee)
    setBone(bones[3], foot.q, ankle)
end

local function pose(pawn, comp, rigMesh, delta)
    if one == nil then one, tiny = uevrUtils.vector(1, 1, 1), uevrUtils.vector(0.001, 0.001, 0.001) end
    if rigMesh.AttachParent == nil then return false end
    local forward, right, up = headFrame(rigMesh.AttachParent:K2_GetComponentRotation())

    -- shoulders = the rig mesh's origin (the hidden spine is scaled down onto it), above the plane the character stands on
    local s, floor = rigMesh:K2_GetComponentLocation(), comp:K2_GetComponentLocation()
    local shoulderZ = (s.X - floor.X) * up.X + (s.Y - floor.Y) * up.Y + (s.Z - floor.Z) * up.Z
    if shoulderZ < 10 or shoulderZ > 260 then return false end
    local shift = num("ikb_body_forward", -13.0) - ref[CLAVICLES[1]].p.Y
    local origin = sf.vec(s.X + forward.X * shift - up.X * shoulderZ, s.Y + forward.Y * shift - up.Y * shoulderZ,
                          s.Z + forward.Z * shift - up.Z * shoulderZ)
    local left = sf.scale(right, -1) -- component axes: X = left, Y = forward, Z = up
    local pitch, yaw, roll = sf.rotatorFromXZ(left, up)
    local place, turned = uevrUtils.vector(origin.X, origin.Y, origin.Z), uevrUtils.rotator(pitch, yaw, roll)
    body:K2_SetWorldLocationAndRotation(place, turned, false, reusable_hit_result, false)
    if small ~= nil then small:K2_SetWorldLocationAndRotation(place, turned, false, reusable_hit_result, false) end

    local arms = {}
    for side, bones in ipairs(ARMS) do
        arms[side] = {}
        for i, bone in ipairs(bones) do arms[side][i] = rigMesh:GetBoneTransformByName(fname(bone), EBoneSpaces.WorldSpace) end
    end

    body:CopyPoseFromSkeletalComponent(comp)
    if small ~= nil then small:CopyPoseFromSkeletalComponent(comp) end

    -- pelvis: always over the same spot, rotation from the animation (turned as a whole, legs included)
    local anim = readTransform(comp:GetSocketTransform(fname(PELVIS), RTS_COMPONENT))
    local twist = hipTwist(pawn, forward, up, delta)
    if configui.getValue("ikb_square_stance") ~= false then
        twist = twist - yawOf(qmul(anim.q, qinv(ref[PELVIS].q))) * hip.square
    end
    local turn = qyaw(twist)
    local pelvisQ = qnorm(qmul(turn, anim.q))

    -- its height: the animation's as long as the spine keeps a sane length
    local chestZ = shoulderZ + num("ikb_body_up", 0.0) - (ref[CLAVICLES[1]].p.Z - ref[CHEST].p.Z)
    local spineLength = ref[CHEST].p.Z - ref[PELVIS].p.Z
    local pelvisZ = math.max(chestZ - spineLength * SPINE_MAX, math.min(anim.p.Z, chestZ - spineLength * SPINE_MIN))
    -- not higher than the legs reach
    pelvisZ = math.max(PELVIS_MIN_Z, math.min(pelvisZ, math.max(anim.p.Z, ref[PELVIS].p.Z)))
    local pelvisP = sf.vec(ref[PELVIS].p.X, ref[PELVIS].p.Y, pelvisZ)
    setBone(PELVIS, pelvisQ, pelvisP)

    if math.abs(pelvisZ - anim.p.Z) > 0.5 then
        for _, bones in ipairs(LEGS) do
            local moved = {}
            for i, bone in ipairs(bones) do
                local t = readTransform(comp:GetSocketTransform(fname(bone), RTS_COMPONENT))
                moved[i] = { q = qnorm(qmul(turn, t.q)), p = sf.add(pelvisP, qrot(turn, sf.sub(t.p, anim.p))) }
            end
            local target = sf.copy(moved[3].p)
            target.Z = target.Z - (pelvisZ - anim.p.Z) -- the foot stays at its animated height
            solveLeg(bones, moved[1], moved[2], moved[3], moved[4], target)
        end
    end

    -- spine: upright from the pelvis to the shoulders; the hips' turn and lean fade out on the way up
    local hipDelta = qmul(pelvisQ, qinv(ref[PELVIS].q))
    for _, bone in ipairs(SPINE) do
        local b = ref[bone]
        local f = (b.p.Z - ref[PELVIS].p.Z) / spineLength
        setBone(bone, qmul(qpart(hipDelta, 1 - f), b.q), sf.vec(b.p.X, b.p.Y, pelvisZ + f * (chestZ - pelvisZ)))
    end

    -- arms: the clavicle points at the rig's arm joint, the upper arm is the rig's
    local lift = chestZ - ref[CHEST].p.Z
    for side, bone in ipairs(CLAVICLES) do
        local c, a = ref[bone], ref[ARMS[side][1]]
        local at = sf.vec(c.p.X, c.p.Y, c.p.Z + lift)
        local w = arms[side][1].Translation
        local d = sf.vec(w.X - origin.X, w.Y - origin.Y, w.Z - origin.Z)
        local joint = sf.vec(sf.dot(d, left), sf.dot(d, forward), sf.dot(d, up))
        setBone(bone, qmul(qbetween(sf.sub(a.p, c.p), sf.sub(joint, at)), c.q), at)
        for i, armBone in ipairs(ARMS[side]) do
            setTransform(armBone, arms[side][i], EBoneSpaces.WorldSpace)
        end
    end
    for _, bone in ipairs(HIDDEN_BONES) do
        body:SetBoneScaleByName(fname(bone), tiny, EBoneSpaces.ComponentSpace)
        if small ~= nil then small:SetBoneScaleByName(fname(bone), tiny, EBoneSpaces.ComponentSpace) end
    end
    return true
end

-- ---------------------------------------------------------------------------------------------
-- Tick
-- ---------------------------------------------------------------------------------------------
local function setVisible(value)
    -- asked of the component: hiding / showing the rig (hands.lua) reaches its children too
    if body ~= nil and body.bVisible ~= value then body:SetVisibility(value, false) end
    if small ~= nil and small.bVisible ~= value then small:SetVisibility(value, false) end
end

local function update(delta)
    local pawn = uevrUtils.getValid(uevr.api:get_local_pawn(0))
    local comp = pawn ~= nil and pawn.View ~= nil and uevrUtils.getValid(pawn.Mesh) or nil
    if comp == nil or configui.getValue("ikb_enabled") ~= true or _G.cronosIsIKMode == nil or not _G.cronosIsIKMode() then
        release()
        setStatus("off")
        return
    end
    if source.address ~= addressOf(comp) then -- first time or a new pawn
        release()
        source = { address = addressOf(comp), comp = comp, tickOption = comp.VisibilityBasedAnimTickOption }
    end
    uprightOn = true

    -- the game's own body plays in cutscenes, vents and on ladders
    if _G.cronosIsCutscene ~= nil and _G.cronosIsCutscene() then
        if body ~= nil and uevrUtils.getValid(body) ~= nil then setVisible(false) end
        hip.angle = nil
        setStatus("hidden (cutscene / ladder)")
        return
    end

    local rigMesh = uevrUtils.getValid(ik.getCurrentMesh())
    if rigMesh == nil then return end -- being rebuilt
    if body ~= nil and uevrUtils.getValid(body) == nil then destroyBody() end
    if small ~= nil and uevrUtils.getValid(small) == nil then small = nil destroyBody() end -- both or none
    if body == nil then
        build(comp, rigMesh)
        if body == nil then return end
    end
    if body.AttachParent ~= rigMesh then body:K2_AttachTo(rigMesh, fname("None"), 0, false) end
    if small ~= nil and small.AttachParent ~= rigMesh then small:K2_AttachTo(rigMesh, fname("None"), 0, false) end

    local now = os.clock()
    if now >= nextCheck then
        nextCheck = now + CHECK_S
        if addressOf(comp.SkeletalMesh) ~= assetAddress then build(comp, rigMesh) return end -- skin change
        -- it is never drawn itself, so its bones would stand still
        if comp.VisibilityBasedAnimTickOption ~= ALWAYS_TICK_POSE_AND_REFRESH_BONES then
            comp.VisibilityBasedAnimTickOption = ALWAYS_TICK_POSE_AND_REFRESH_BONES
        end
        updateMaterials(comp)
    end
    if now < builtAt + SETTLE_S then return end

    if pose(pawn, comp, rigMesh, delta) then
        setVisible(true)
        setStatus("shown")
    else
        setVisible(false)
        setStatus("waiting for the arms")
    end
end

local lastError = nil
uevrUtils.registerPostEngineTickCallback(function(engine, delta)
    local ok, err = pcall(update, delta or 0.014)
    if not ok and lastError ~= tostring(err) then
        lastError = tostring(err)
        log("ERROR " .. lastError)
        configui.setLabel("ikb_status", "Body: ERROR " .. lastError)
    end
end, TICK_PRIORITY)

uevrUtils.registerPreLevelChangeCallback(function()
    -- the level takes the pawn, its mesh and the copy's owner actor with it
    body, small = nil, nil
    bodyMaterials, assetAddress, ref, unsupported = {}, nil, nil, nil
    source = { address = nil, comp = nil, tickOption = nil }
    hip = { angle = nil, turning = false, square = 1 }
end)

uevr.sdk.callbacks.on_script_reset(function() pcall(release) end)

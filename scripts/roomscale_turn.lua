-- Cronos VR - Roomscale turning
--
-- Cronos does not look through PlayerController.ControlRotation. The look
-- direction lives in the pawn's View component (SHCharacterPlayViewComponent),
-- which drives SpringArm -> Camera. The right stick rotates View; UEVR only
-- adds the HMD to the rendered image, so physical head/body turns never reach
-- the game (interaction prompts, look checks) and the capsule never follows.
--
-- Per tick:
--   * Any change to View since our last push (stick turn, game look-at) is
--     absorbed into the base heading.
--   * View is pushed to the direction actually rendered last frame
--     (base + HMD), and on flat ground the pawn capsule + ControlRotation are
--     set to the same yaw (1:1 body follow).
-- Per eye (early): the game camera rotation is replaced with the base, so
-- UEVR's HMD rotation lands exactly on View instead of turning twice. This also
-- bypasses the spring arm's rotation lag.
-- Per eye (post): the final rendered rotation is recorded for the next tick.
--
-- Gravity boots (wall walking, gravity jumps) stay first person. The game turns
-- the capsule onto the surface and builds View as capsule frame * local yaw *
-- local pitch (measured 2026-12-26, View right vector always in the surface
-- plane, jumps included). Everything here therefore works about the capsule's
-- up vector ("surface up", world Z on flat ground):
--   * the base heading lies in the surface plane and is carried along when the
--     up changes (smallest rotation, no spin), so the view tilts with the
--     capsule over edges and during jumps;
--   * the base is a full rotation (pitch/roll too), so decoupled pitch is
--     switched off while the up is tilted (UEVR's flatten would strip the tilt);
--   * View is pushed with OverrideControlRotation (absolute, exact).
--     AddToControlRotation adds in world rotator space and knocks View out of the
--     surface frame there; it stays in use on flat ground;
--   * no body follow on a surface: the wall-walk ability owns the capsule.
-- The backend places UObjectHook hands in the same (tilted) base (UObjectHook
-- tick_attachments, 2026-12-26), so hands and gun stay on the controllers.
--
-- Requires the UObjectHook camera attach (uobjecthook/camera_state.json) to
-- have zero horizontal offset, otherwise the eye orbits the capsule when the
-- body turns. Its 174 cm height offset is rotated with the mesh by UEVR, so the
-- eye sits along the capsule's up on walls.

local uevrUtils = require("libs/uevr_utils")
local configui  = require("libs/configui")
local sf        = require("cronos/surface_frame")

local DEG = math.pi / 180

-- Section of the merged "Cronos VR" panel (built by zz_cronos_vr_panel.lua)
_G.CRONOS_SECTIONS = _G.CRONOS_SECTIONS or {}
table.insert(_G.CRONOS_SECTIONS, { order = 3, label = "Roomscale", layout = {
    { widgetType = "checkbox", id = "roomscaleEnabled", label = "Roomscale turning (head drives game view)", initialValue = true },
    { widgetType = "checkbox", id = "roomscaleBodyFollow", label = "Body follows head 1:1", initialValue = true },
    { widgetType = "checkbox", id = "roomscalePitch", label = "Head pitch drives game view", initialValue = true },
    { widgetType = "checkbox", id = "wallWalkFirstPerson", label = "Gravity boots in first person (off = third person body)", initialValue = true },
    { widgetType = "checkbox", id = "gravJumpGunAim", label = "Aim gravity jumps with the gun (off = head)", initialValue = true },
}})

local function angDiff(a, b)
    local d = (a - b) % 360
    if d > 180 then d = d - 360 end
    return d
end

local WORLD_UP = sf.vec(0, 0, 1)

local active         = false  -- true while we own the view (not in cutscene/menu)
local baseFwd        = nil    -- render base heading (world, in the surface plane), without HMD
local lastUp         = nil    -- surface up the state above is expressed in
local lastSetRight   = nil    -- View right vector right after our last push
local rendered       = nil    -- { X, Y, up } axes of the last rendered eye + the up at that time

-- How far UEVR's HMD rotation turns the image away from the base it is given
-- (rendered heading - input heading, about the surface up). Measured every
-- frame, including while we are inactive, so a restart after a cutscene can
-- subtract it; otherwise the view snaps by however far the player has
-- physically turned.
local stereoInput    = nil    -- { X, Y } of the early-stereo input rotation
local hmdYawOffset   = nil    -- radians
local wasCutscene    = false

local gameTime       = 0      -- seconds, summed engine tick deltas
local holdViewUntil  = 0      -- gameTime: game view changes are not absorbed until then
local surfaceMode    = false  -- capsule up is tilted (or the boots are on): full-rotation base
local decoupledOff   = false  -- we switched decoupled pitch off for surfaceMode

local function reset()
    active       = false
    baseFwd      = nil
    lastSetRight = nil
    rendered     = nil
end

local function isWallWalking(pawn)
    local ok, ww = pcall(function()
        local c = pawn.WallWalkComponent
        return c ~= nil and c["isEnabled?"] == true
    end)
    return ok and ww == true
end

-- First-person gravity boots need the roomscale base; without it the old
-- third-person fallback (hands.lua treats wall walking as a cutscene) applies.
_G.cronosWallWalkFirstPerson = function()
    return configui.getValue("roomscaleEnabled") ~= false and configui.getValue("wallWalkFirstPerson") ~= false
end
_G.cronosSurfaceMode = function() return surfaceMode end
-- heading the player faces without their own head turn (ik_body.lua: hips); nil while roomscale is not in control
_G.cronosBaseHeading = function() return active and baseFwd or nil end

local function log(text)
    pcall(function() uevr.params.functions.log_info("[roomscale] " .. text) end)
end

local function cineViewTarget(pc)
    local ok, name = pcall(function()
        local vt = pc:GetViewTarget()
        if vt == nil then return nil end
        local n = vt:get_full_name()
        if n:find("CineCamera", 1, true) == nil then return nil end
        return n
    end)
    if ok then return name end
    return nil
end

-- Changing walls with the gravity boots plays a level sequence (LS_WallWalk*) that
-- cuts to its own CineCamera for the switch. In first-person mode that cut is not a
-- cutscene: hands, gun and UObjectHook stay, and we keep rendering from the head.
local wasWallWalkCine = false
local function isWallWalkCine(pc, pawn)
    if not _G.cronosWallWalkFirstPerson() then return false end
    if cineViewTarget(pc) == nil then return false end
    return isWallWalking(pawn) or surfaceMode
end
_G.cronosWallWalkCine = function()
    local pc   = uevr.api:get_player_controller(0)
    local pawn = uevr.api:get_local_pawn(0)
    if pc == nil or pawn == nil then return false end
    return isWallWalkCine(pc, pawn)
end

local function isCutscene(pc, pawn)
    if cineViewTarget(pc) ~= nil and not isWallWalkCine(pc, pawn) then return true end

    if not _G.cronosWallWalkFirstPerson() and isWallWalking(pawn) then return true end

    -- Ladder climb: MOVE_Custom (6) with custom mode 1 (same rule as hands.lua)
    local ok3, ladder = pcall(function()
        local cm = pawn.CharacterMovement
        return cm ~= nil and cm.MovementMode == 6 and cm.CustomMovementMode == 1
    end)
    return ok3 and ladder
end

local function setSurfaceMode(on)
    if on == surfaceMode then return end
    surfaceMode = on
    if on then
        pcall(function() uevr.params.vr.set_decoupled_pitch_enabled(false) end)
        decoupledOff = true
        print("[roomscale] Surface mode on (gravity boots, first person)")
    else
        -- hands.lua owns decoupled pitch during cutscenes
        if decoupledOff and not (_G.cronosIsCutscene ~= nil and _G.cronosIsCutscene()) then
            pcall(function() uevr.params.vr.set_decoupled_pitch_enabled(true) end)
        end
        decoupledOff = false
        print("[roomscale] Surface mode off")
    end
end

-- ─── Throwable aiming ───
-- Trap mines (hold left grip, release to throw) are launched natively along the
-- game's aim rotation (View) plus ThrowAdditionalPitch, not through a weapon
-- trace, so CronosAimFix.dll can't redirect them. While the mine ability is
-- active, View follows the right controller instead of the head; rendering is
-- driven by the base, so the player's view doesn't move.
local characterStatics    = nil
local rightController     = nil
local controllerClass     = nil

local function findRightController()
    if rightController ~= nil and UEVR_UObjectHook.exists(rightController) then
        return rightController
    end
    rightController = nil
    if controllerClass == nil then
        controllerClass = uevr.api:find_uobject("Class /Script/HeadMountedDisplay.MotionControllerComponent")
        if controllerClass == nil then return nil end
    end
    for _, c in ipairs(UEVR_UObjectHook.get_objects_by_class(controllerClass, false)) do
        local ok, source = pcall(function() return c.MotionSource:to_string() end)
        if ok and source == "Right" then
            rightController = c
            break
        end
    end
    return rightController
end

local function getCharacterStatics()
    if characterStatics == nil then
        local cls = uevr.api:find_uobject("Class /Script/Cronos.SHCharacterStatics")
        if cls == nil then return nil end
        characterStatics = cls:get_class_default_object()
    end
    return characterStatics
end

local function isMineAiming(pawn)
    local statics = getCharacterStatics()
    if statics == nil then return false end
    local ok, aiming = pcall(function() return statics:IsInTrapMineAim(pawn) end)
    return ok and aiming == true
end

-- ─── Gravity jump aiming ───
-- GA_WallWalk picks the landing pad with a sphere trace (MaxTraceRange 40 m) from
-- the camera along the camera forward (BTWeaponModeContainer.GetPerfectShootVector
-- = camera forward = View, measured 2026-12-26), and tints the crosshair green
-- when it finds one. CronosAimFix only redirects weapon shots, so with roomscale
-- the pad was picked by the head while the VR reticule shows the gun. While aiming
-- (left trigger) on the boots, View points from the trace start at the spot the gun
-- barrel hits, so the pick, the green tint and the reticule agree. Rendering is
-- driven by the base, so the player's view doesn't move (same as mine aiming).
local GRAV_JUMP_TRACE_RANGE = 4000 -- cm, GA_WallWalk_C.MaxTraceRange
local wasGravJumpAim = false

local function isGravJumpAiming(pawn)
    if configui.getValue("gravJumpGunAim") == false then return false end
    if not isWallWalking(pawn) then return false end
    local okJ, jumping = pcall(function() return pawn.WallWalkComponent.bGravityJumpActive == true end)
    if okJ and jumping then return false end
    local statics = getCharacterStatics()
    if statics == nil then return false end
    local ok, aiming = pcall(function() return statics:IsInRangedAim(pawn) end)
    return ok and aiming == true
end

-- Unit direction from the game camera to where the gun barrel points (hit, or the
-- trace range along the barrel), or nil without a gun
local function gunAimDirection(pawn, pc)
    if _G.cronosGunRay == nil then return nil end
    local origin, dir = _G.cronosGunRay()
    if origin == nil then return nil end
    local ignore = { pawn }
    pcall(function() table.insert(ignore, pawn.WeaponPlayerComponent.MultiModeGun) end)
    local okT, target = pcall(uevrUtils.getTargetLocation, origin, dir, 0, ignore, false, 10, GRAV_JUMP_TRACE_RANGE)
    if not okT or target == nil then
        target = { X = origin.X + dir.X * GRAV_JUMP_TRACE_RANGE, Y = origin.Y + dir.Y * GRAV_JUMP_TRACE_RANGE, Z = origin.Z + dir.Z * GRAV_JUMP_TRACE_RANGE }
    end
    -- the pad trace starts at the active weapon mode's GetStartTraceLoc (near the chest; the
    -- game camera itself sits ~2 m away on the spring arm, measured 2026-12-26)
    local okS, start = pcall(function()
        return pawn.WeaponPlayerComponent:GetWeaponModeContainer().TraceComponent:GetStartTraceLoc()
    end)
    if not okS or start == nil then
        okS, start = pcall(function() return pc.PlayerCameraManager:GetCameraLocation() end)
    end
    if not okS or start == nil then return sf.normalize(sf.vec(dir.X, dir.Y, dir.Z)) end
    return sf.normalize(sf.vec(target.X - start.X, target.Y - start.Y, target.Z - start.Z))
end

local function surfaceUp(pawn, fromMesh)
    if fromMesh then
        -- during the wall-switch sequence: the mesh (the sequence may animate it and set the
        -- capsule only at the end); same up as the capsule otherwise (relative yaw only)
        local ok, v = pcall(function() return pawn.Mesh:GetUpVector() end)
        if ok and v ~= nil then
            local n = sf.normalize(sf.vec(v.X, v.Y, v.Z))
            if n ~= nil then return n end
        end
    end
    local ok, v = pcall(function() return pawn:GetActorUpVector() end)
    if ok and v ~= nil then
        local n = sf.normalize(sf.vec(v.X, v.Y, v.Z))
        if n ~= nil then return n end
    end
    return sf.copy(WORLD_UP)
end

-- View right vector in the surface plane (View is built in the capsule frame, so
-- this is exact on walls; never degenerate, even looking straight up or down)
local function viewRight(rot, up)
    local _, Y = sf.axesOf(rot)
    return sf.projectOnPlane(Y, up)
end

uevr.sdk.callbacks.on_pre_engine_tick(function(engine, delta)
    gameTime = gameTime + (delta or 0)
    if not uevr.params.vr.is_hmd_active() or configui.getValue("roomscaleEnabled") == false then
        reset()
        setSurfaceMode(false)
        sf.setUp(WORLD_UP)
        return
    end

    local pawn = uevr.api:get_local_pawn(0)
    local pc   = uevr.api:get_player_controller(0)
    if pawn == nil or pc == nil then reset() setSurfaceMode(false) sf.setUp(WORLD_UP) return end

    -- On entering a cutscene/vent camera, recenter the VR view: the game's camera
    -- doesn't know about the player's physical turn, so without this the player
    -- can start the sequence facing sideways or backwards.
    local cutscene = isCutscene(pc, pawn)
    if cutscene and not wasCutscene then
        pcall(function() uevr.params.vr.recenter_view() end)
    end
    wasCutscene = cutscene

    local wallWalkCine = isWallWalkCine(pc, pawn)
    local now = gameTime
    if wallWalkCine ~= wasWallWalkCine then
        local function fmt(v) return string.format("(%.2f, %.2f, %.2f)", v.X, v.Y, v.Z) end
        log((wallWalkCine and "Wall-switch camera start: " or "Wall-switch camera end: ")
            .. tostring(cineViewTarget(pc)) .. " capsule up " .. fmt(surfaceUp(pawn, false))
            .. " mesh up " .. fmt(surfaceUp(pawn, true)))
        wasWallWalkCine = wallWalkCine
    end
    if wallWalkCine then holdViewUntil = now + 0.3 end

    local up = surfaceUp(pawn, wallWalkCine)
    sf.setUp(up)

    local view = uevrUtils.getValid(pawn.View)
    if view == nil or cutscene then
        reset()
        setSurfaceMode(false)
        lastUp = up
        return
    end

    setSurfaceMode(_G.cronosWallWalkFirstPerson() and (isWallWalking(pawn) or sf.dot(up, WORLD_UP) < 0.9995))

    local ok, viewRot = pcall(function() return view:GetViewRotation() end)
    if not ok or viewRot == nil then reset() return end
    local vRight = viewRight(viewRot, up)
    if vRight == nil then reset() return end

    if not active then
        -- (Re)start: the image currently renders at View + HMD offset. Taking
        -- the HMD offset off the base keeps the image where it is, and the push
        -- below then swings View onto the head with no visible snap.
        active       = true
        baseFwd      = sf.rotateAbout(sf.cross(vRight, up), up, -(hmdYawOffset or 0))
        lastSetRight = vRight
        lastUp       = up
        return
    end

    -- Carry the state from the previous up onto the current one (capsule turning
    -- onto a wall, flipping during a gravity jump). No-op on flat ground.
    if lastUp ~= nil and sf.dot(lastUp, up) < 0.9999999 then
        baseFwd      = sf.transport(baseFwd, lastUp, up)
        lastSetRight = sf.transport(lastSetRight, lastUp, up)
    end
    lastUp = up
    baseFwd      = sf.projectOnPlane(baseFwd, up) or sf.cross(vRight, up)
    lastSetRight = sf.projectOnPlane(lastSetRight, up) or vRight

    -- Absorb stick turns and game-driven look changes since our last push. Not during the
    -- wall-switch camera (and briefly after): the sequence and the game's re-aim afterwards
    -- would swing the player's view; View follows the head instead.
    local external = sf.signedAngle(lastSetRight, vRight, up)
    if now < holdViewUntil then external = 0 end
    baseFwd = sf.rotateAbout(baseFwd, up, external)

    if rendered == nil then return end

    -- Last rendered eye, carried onto the current up
    local rX, rY = rendered.X, rendered.Y
    if sf.dot(rendered.up, up) < 0.9999999 then
        rX = sf.transport(rX, rendered.up, up)
        rY = sf.transport(rY, rendered.up, up)
    end

    -- The next frame renders at (new base + HMD) = last rendered + external
    local heading = sf.heading(rX, rY, up)
    if heading == nil then return end
    heading = sf.rotateAbout(heading, up, external)

    local viewX = sf.axesOf(viewRot)
    local pitch = sf.pitch(viewX, up)
    if configui.getValue("roomscalePitch") ~= false then
        pitch = sf.pitch(rX, up)
    end

    if isMineAiming(pawn) then
        local controller = findRightController()
        if controller ~= nil then
            local ok3, ctrlRot = pcall(function() return controller:K2_GetComponentRotation() end)
            if ok3 and ctrlRot ~= nil then
                local cX, cY = sf.axesOf(ctrlRot)
                heading = sf.heading(cX, cY, up) or heading
                pitch   = sf.pitch(cX, up)
            end
        end
    end

    local gravJumpAim = isGravJumpAiming(pawn)
    local aimDir = gravJumpAim and gunAimDirection(pawn, pc) or nil
    if gravJumpAim ~= wasGravJumpAim then
        log(gravJumpAim and ("Gravity jump aim start (gun ray " .. (aimDir ~= nil and "found" or "missing: head aim") .. ")")
            or "Gravity jump aim end")
        wasGravJumpAim = gravJumpAim
    end
    if aimDir ~= nil then
        heading = sf.heading(aimDir, rY, up) or heading
        pitch   = sf.pitch(aimDir, up)
    end

    -- Target View: heading + pitch in the surface frame
    local cp, spch = math.cos(pitch), math.sin(pitch)
    local tX = sf.add(sf.scale(heading, cp), sf.scale(up, spch))
    local tZ = sf.add(sf.scale(heading, -spch), sf.scale(up, cp))
    local tPitch, tYaw, tRoll = sf.rotatorFromXZ(tX, tZ)

    if surfaceMode then
        pcall(function()
            local blocked = view:IsRotationBlocked()
            if not blocked then
                view:OverrideControlRotation(uevrUtils.rotator(tPitch, tYaw, tRoll), nil)
            end
        end)
    else
        pcall(function()
            view:AddToControlRotation(uevrUtils.rotator(angDiff(tPitch, viewRot.Pitch), angDiff(tYaw, viewRot.Yaw), 0), nil)
        end)
    end

    -- Read back so a blocked/scaled rotation isn't mistaken for a stick turn
    local ok2, after = pcall(function() return view:GetViewRotation() end)
    lastSetRight = (ok2 and after ~= nil) and viewRight(after, up) or vRight
    lastSetRight = lastSetRight or vRight

    if not surfaceMode and configui.getValue("roomscaleBodyFollow") ~= false then
        pcall(function()
            pawn:K2_SetActorRotation(uevrUtils.rotator(0, tYaw, 0), false)
            pc:SetControlRotation(uevrUtils.rotator(0, tYaw, 0))
        end)
    end
end)

uevr.sdk.callbacks.on_early_calculate_stereo_view_offset(function(device, view_index, world_to_meters, position, rotation, is_double)
    if active and baseFwd ~= nil and lastUp ~= nil then
        local p, y, r = sf.rotatorFromXZ(baseFwd, lastUp)
        rotation.Pitch = p
        rotation.Yaw   = y
        rotation.Roll  = r
    end
    local X, Y = sf.axes(rotation.Pitch, rotation.Yaw, rotation.Roll)
    stereoInput = { X = X, Y = Y }
end)

uevr.sdk.callbacks.on_post_calculate_stereo_view_offset(function(device, view_index, world_to_meters, position, rotation, is_double)
    local up = lastUp or WORLD_UP
    local X, Y = sf.axes(rotation.Pitch, rotation.Yaw, rotation.Roll)
    if stereoInput ~= nil then
        local hIn  = sf.heading(stereoInput.X, stereoInput.Y, up)
        local hOut = sf.heading(X, Y, up)
        if hIn ~= nil and hOut ~= nil then
            hmdYawOffset = sf.signedAngle(hIn, hOut, up)
        end
    end
    if not active then return end
    rendered = { X = X, Y = Y, up = sf.copy(up) }
end)

uevr.sdk.callbacks.on_script_reset(function()
    reset()
    setSurfaceMode(false)
    sf.setUp(WORLD_UP)
end)

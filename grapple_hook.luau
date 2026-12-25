-- Grapple Hook v1.1.6 for GTA VI (1.0.2.1) — VISE Luau Edition
-- Momentum-driven Just Cause 4-style parkour grapple + 2-point slingshot physics tether.
--
-- Controls:
--   Hold R (Cancel / Gamepad B) :
--       - Shows compact 32% opacity target ring (Green=wall/obj, Yellow=vehicle, Red=ped, Cyan=ground)
--       - Keeps continuous immortality while held (even across multiple Jumps)
--   Double-Tap R (within 0.32 s) :
--       - Quickly snaps & clears all active 2-point tethers (without detaching player)
--   Hold R + Press Jump (Space / Gamepad A) :
--       - Fire or chain-retarget player grapple up to 200 m (ignores static ground below waist)
--       - Auto-cancels previous grapple/attachment
--   Press Jump while grappled (without holding R) :
--       - 0.5 s search for nearest horizontal ledge ABOVE waist -> smooth physical pull + native climb!
--   Hold R + Press Aim (RMB / Gamepad LT) :
--       - Places Tether Point 1 (within 50 m; allows walls, objects, vehicles, peds, and ground)
--   Press Aim again (within 50 m of Point 1) :
--       - Places Tether Point 2 and locks rope length + slingshot rope physics
--       - Ring shows validity (normal color = valid; gray/X = >50 m or ground-cancel)
--       - If Point 2 hits static ground, Point 1 is cancelled
--   Press Jump while NOT grappled & NOT holding R (with active 2-point tether) :
--       - Smoothly ramps up tether reel-in, ragdolls tethered peds, and snaps at peak slingshot speed!
--   X (Keyboard X) : Instant emergency detach, unstuck & clear all tethers
--   F7             : Toggle grapple mod on/off (default ON)

local CFG = {
    enabled = true,
    range = 200.0,              -- max player grapple range (m)
    tetherRange = 50.0,         -- max 2-point tether range (m)
    tetherMinLen = 1.0,         -- minimum 2-point rope length (m)
    tetherLifeSecs = 180.0,     -- 2-point tether max lifetime (s) = 3 minutes
    tetherMaxCount = 3,         -- max simultaneous active 2-point tethers
    tetherReelSpeed = 14.0,     -- controlled rope shortening speed when reeling (m/s)
    tetherForceScale = 0.50,    -- halved pull impulse (prevents bullet-like launches)
    tetherRampSecs = 0.40,      -- smooth acceleration ramp-up duration (s)
    doubleTapRSecs = 0.32,      -- double-tap R window to clear all tethers (s)
    minRange = 1.1,             -- minimum fire distance (m)
    flightSpeed = 36.0,         -- base reel-in speed (m/s)
    maxSpeed = 85.0,            -- hard speed cap (m/s)
    wallRopeLen = 0.85,         -- short-rope standoff from wall (m)
    wallSwingAccel = 28.0,      -- A/D swing acceleration along wall (m/s^2)
    wallMaxSwing = 13.5,        -- max tangential swing speed (m/s)
    maxClingSecs = 120.0,       -- max wall/vehicle cling duration (s)
    ledgeGraceSecs = 0.22,      -- 0.22 s snappy ledge search window on Jump
    postDetachSphereR = 3.00,   -- 3.0 m 360-deg sphere parkour search after detach (incl. vehicles)
    postDetachScanSecs = 0.45,  -- post-detach airborne sphere parkour search duration (s)
    chordWindowSecs = 0.14,     -- simultaneous Jump+R tolerance (s)
    chainCooldownSecs = 0.15,   -- rapid chain-grapple cooldown while holding R (s)
    bowlingForce = 26.0,        -- ped bowling knockback impulse
    ringAlpha = 0.32,           -- 32% opacity target ring
    ringWorldRadius = 0.21,     -- compact 3D ring radius on surface (m)
    carWalkSpeed = 2.8,         -- WASD walk speed on car roof (m/s)
    detachBoostZ = 7.5,         -- upward leap on wall/air/car detach (m/s)
    safeAfterDetach = 2.0,      -- post-detach / post-R-release immortality grace (s)
}

local function log(s) vise.log("grapple: " .. s) end
local failed = {}
local function call(name, sig, ...)
    local r = table.pack(pcall(vise.native.call, name, sig, ...))
    if not r[1] then
        if not failed[name] then
            failed[name] = true
            log(name .. " failed: " .. tostring(r[2]))
        end
        return nil
    end
    return table.unpack(r, 2, r.n)
end

local function playerPed() return call("PLAYER::PLAYER_PED_ID", "->h") end
local function now() return vise.time.clock() end

-- ---- vectors ----
local function dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local function len(a) return math.sqrt(dot(a, a)) end
local function add(a, b, k) k = k or 1; return { a[1] + b[1] * k, a[2] + b[2] * k, a[3] + b[3] * k } end
local function mul(a, k) return { a[1] * k, a[2] * k, a[3] * k } end
local function unit(a, d)
    local l = len(a)
    if l < 1e-5 then return d or { 0, 0, 1 } end
    return mul(a, 1 / l)
end
local function cross(a, b)
    return {
        a[2] * b[3] - a[3] * b[2],
        a[3] * b[1] - a[1] * b[3],
        a[1] * b[2] - a[2] * b[1],
    }
end
local function flat(a) return { a[1], a[2], 0 } end
local function clamp01(x) return math.clamp(x, 0, 1) end
local function clampSpeed(v, maxSpd)
    local l = len(v)
    if l > maxSpd and maxSpd > 0 then return mul(v, maxSpd / l) end
    return v
end
local function euler(r, f, u)
    return math.asin(math.clamp(f[3], -1, 1)), math.atan2(-r[3], u[3]), math.atan2(-f[1], f[2])
end

-- ---- raycast ----
-- 1 = world, 2 = vehicles, 4/8 = peds, 16 = objects, 256 = trees
local SOLID_FLAGS = 1 + 2 + 16
local WORLD_OBJ_FLAGS = 1 + 16
local WORLD_ENV_FLAGS = 1 + 16 + 256
local VEH_PED_FLAGS = 2 + 4 + 8
local TARGET_FLAGS = 1 + 2 + 4 + 8 + 16 + 256
local NOBODY = string.rep("\0", 16)
local bHit, bPos, bNor, bEnt = buffer.create(8), buffer.create(16), buffer.create(16), buffer.create(16)

local function ray(a, b, flags, skip)
    local id = call(
        "SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE",
        "v3,v3,i32,h,i32->i32",
        a[1], a[2], a[3], b[1], b[2], b[3],
        flags or TARGET_FLAGS,
        playerPed(),
        skip ~= nil and skip or 4
    )
    if not id then return nil end
    buffer.fill(bHit, 0, 0)
    buffer.fill(bEnt, 0, 0)
    call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,i32->i32", id, bHit, bPos, bNor, bEnt, 0)
    if buffer.readu8(bHit, 0) == 0 then return nil end
    local p = { buffer.readf32(bPos, 0), buffer.readf32(bPos, 4), buffer.readf32(bPos, 8) }
    local n = { buffer.readf32(bNor, 0), buffer.readf32(bNor, 4), buffer.readf32(bNor, 8) }
    local ent = buffer.readstring(bEnt, 0, 16)
    return p, n, len(add(p, a, -1)), ent
end

-- ---- invisible carrier prop (for wall_swing & car_ride — 100% aim/shoot compatible) ----
local CARRIER_MODEL = "prop_am_orn_clown_01b"
local car = { phase = "wait", t = now() - 2, h = nil, p = nil }

local function classifyEntity(e, ped)
    if not e or e == NOBODY then return "world", nil end
    if (ped and e == ped) or (car.h and e == car.h) then return "self", nil end
    if not call("ENTITY::DOES_ENTITY_EXIST", "h->b", e) then return "world", nil end
    if call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", e) then return "vehicle", e end
    if call("ENTITY::IS_ENTITY_A_PED", "h->b", e) then return "ped", e end
    if call("ENTITY::IS_ENTITY_AN_OBJECT", "h->b", e) then return "object", e end
    return "world", nil
end

-- ---- camera & cinematic flight shake ----
local function camBasis(rx, rz)
    local f = { -math.sin(rz) * math.cos(rx), math.cos(rz) * math.cos(rx), math.sin(rx) }
    local r = { math.cos(rz), math.sin(rz), 0 }
    return f, r, cross(r, f)
end

local function readCamera()
    local ok, rx, ry, rz = pcall(vise.native.call, "CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    if not ok or type(rx) ~= "number" or type(rz) ~= "number" then return nil end
    local x, y, z = call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    if not x then return nil end
    local f, r, u = camBasis(rx, rz)
    local fov = call("CAMERA::GET_FINAL_RENDERED_CAM_FOV", "->f32") or 50
    return { p = { x, y, z }, f = f, r = r, u = u, rot = { rx, ry, rz }, yaw = rz, fov = fov }
end

local CAMFX = {
    shaking = false,
    shakeName = nil,
}

local function setFlightCamShake(on, amp)
    if on then
        amp = math.clamp(amp or 0.18, 0.08, 0.35)
        if not CAMFX.shaking then
            if CAMFX.shakeName == false then return end
            if type(CAMFX.shakeName) == "string" then
                if pcall(vise.native.call, "CAMERA::SHAKE_GAMEPLAY_CAM", "s,f32->", CAMFX.shakeName, amp) then
                    CAMFX.shaking = true
                end
                return
            end
            for _, sname in ipairs({ "SKY_DIVING_SHAKE", "VIBRATE_SHAKE", "HAND_SHAKE" }) do
                if pcall(vise.native.call, "CAMERA::SHAKE_GAMEPLAY_CAM", "s,f32->", sname, amp) then
                    CAMFX.shakeName = sname
                    CAMFX.shaking = true
                    log("flight cam shake bound: " .. sname)
                    return
                end
            end
            CAMFX.shakeName = false
        else
            pcall(vise.native.call, "CAMERA::SET_GAMEPLAY_CAM_SHAKE_AMPLITUDE", "f32->", amp)
        end
    elseif CAMFX.shaking then
        pcall(vise.native.call, "CAMERA::STOP_GAMEPLAY_CAM_SHAKING", "b->", false)
        CAMFX.shaking = false
    end
end

-- ---- controls ----
local J = vise.joaat
local CTRL_JUMP_HASH = J("INPUT_JUMP")
local CTRL_MOVE_UP_HASH = J("INPUT_MOVE_UP_ONLY")
local CTRL_JUMP = { CTRL_JUMP_HASH, J("INPUT_FRONTEND_ACCEPT") }
local CTRL_CANCEL = { J("INPUT_FRONTEND_CANCEL"), J("INPUT_RELOAD") }
local CTRL_AIM = { J("INPUT_AIM"), J("INPUT_ATTACK2") }
local CTRL_SHOOT = { J("INPUT_ATTACK") }
local CTRL_CHUTE = { J("INPUT_PARACHUTE_DEPLOY"), J("INPUT_PARACHUTE_DETACH") }
local HAND_R = J("SKEL_R_Hand")

local function heldAny(list)
    for _, h in ipairs(list) do
        if call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, h) then return true end
    end
    return false
end

local function isJumpDown()
    return vise.input.is_down("SPACE") or heldAny(CTRL_JUMP)
end

local function isCancelDown()
    return vise.input.is_down("R") or heldAny(CTRL_CANCEL)
end

local function isAimDown()
    return vise.input.is_key_down(0x02) or heldAny(CTRL_AIM)
end

local function isCombatDown()
    return vise.input.is_key_down(0x01) or vise.input.is_key_down(0x02)
        or heldAny(CTRL_AIM) or heldAny(CTRL_SHOOT)
end

local function readMoveInput(cam)
    local d = function(k) return vise.input.is_down(k) and 1 or 0 end
    local x, y = d("D") - d("A"), d("W") - d("S")
    if x == 0 and y == 0 then
        x = call("PAD::GET_CONTROL_NORMAL", "i32,u32->f32", 0, 0x4D8FB4C1) or 0
        y = -(call("PAD::GET_CONTROL_NORMAL", "i32,u32->f32", 0, 0xFDA83190) or 0)
        if x * x + y * y < 0.04 then x, y = 0, 0 end
    end
    local l = math.sqrt(x * x + y * y)
    if l > 1 then x /= l; y /= l end
    local world = add(mul(cam.r, x), unit(flat(cam.f)), y)
    return x, y, world
end

-- ---- native helpers: airborne check, climb & Superman/Just-Cause flight anim + FK pose ----
local function isEntityInAir(ped)
    local ok, air = pcall(vise.native.call, "ENTITY::IS_ENTITY_IN_AIR", "h->b", ped)
    return ok and air == true
end

local function poseId(h)
    if not h then return nil end
    local b = buffer.fromstring(h)
    return string.format("0x%08x%08x", buffer.readu32(b, 4), buffer.readu32(b, 0))
end

local function eulerToQuat(r)
    local hx, hy, hz = math.rad(r[1]) * 0.5, math.rad(r[2]) * 0.5, math.rad(r[3]) * 0.5
    local cx, sx, cy, sy, cz, sz = math.cos(hx), math.sin(hx), math.cos(hy), math.sin(hy), math.cos(hz), math.sin(hz)
    return {
        x = sx * cy * cz - cx * sy * sz,
        y = cx * sy * cz + sx * cy * sz,
        z = cx * cy * sz - sx * sy * cz,
        w = cx * cy * cz + sx * sy * sz,
    }
end

-- 100% client-only flight animation: GTA VI's native "gameplay@behaviors@falling@loops / vertical_up"
-- combined with 3D head-first carrier pitch along velocity + procedural Just Cause FK grapple-zip pose!
local ANIM_FALL_DICT = "gameplay@behaviors@falling@loops"
local ANIM_FALL_CLIP = "vertical_up"

local ZIP_FK_BONES = {
    skel_neck_1 = { -22, 0, 0 },
    skel_head = { -16, 0, 0 },
    skel_spine2 = { 10, 0, -5 },
    skel_r_clavicle = { -14, 10, 16 },
    skel_r_upperarm = { -55, 20, 26 },
    skel_r_forearm = { -14, 0, 10 },
    skel_l_upperarm = { 28, -16, -22 },
    skel_l_forearm = { 20, 0, -12 },
    skel_r_thigh = { -10, 0, 4 },
    skel_l_thigh = { 18, 0, -4 },
    skel_l_calf = { 34, 0, 0 },
}

local FLANIM = {
    active = false,
    dict = nil,
    clip = nil,
    preloaded = false,
    lastCheck = 0,
}

local function preloadFlightAnim()
    if FLANIM.preloaded or not vise.anim then return end
    FLANIM.preloaded = true
    pcall(vise.anim.request_dict, ANIM_FALL_DICT)
    log("flight anim: client-only falling_loop + 3D tilted zip FK pose ready")
end

local function clearFlightFK(ped)
    if vise.anim and vise.anim.pose and ped then
        local pid = poseId(ped)
        if pid then pcall(vise.anim.pose.clear, pid) end
    end
end

local function applyFlightFK(ped)
    if not (vise.anim and vise.anim.pose and ped) then return end
    local pid = poseId(ped)
    if not pid then return end
    for bone, deg in pairs(ZIP_FK_BONES) do
        pcall(vise.anim.pose.set, pid, bone, {
            rot = eulerToQuat(deg),
            additive = true,
            weight = 0.90,
            ttl = 0,
        })
    end
end

local function startFlightAnim(ped)
    if not (vise.anim and ped) then return end
    preloadFlightAnim()
    local dict, clip = ANIM_FALL_DICT, ANIM_FALL_CLIP
    local ok, res = pcall(vise.anim.play, ped, dict, clip, {
        loop = true,
        blend_in = 0.16,
        blend_out = 0.22,
        rate = 1.0,
        auto_request = true,
        ik_flags = vise.anim.ik_flags and vise.anim.ik_flags.DISABLE_LEG_IK or nil,
    })
    if ok and (type(res) ~= "table" or res.status ~= "unavailable") then
        FLANIM.active = true
        FLANIM.dict = dict
        FLANIM.clip = clip
        FLANIM.lastCheck = now()
        applyFlightFK(ped)
    end
end

local function keepFlightAnim(ped)
    if not (vise.anim and ped) then return end
    local t = now()
    if not FLANIM.active then
        startFlightAnim(ped)
        return
    end
    if t - FLANIM.lastCheck < 0.25 then return end
    FLANIM.lastCheck = t
    local ok, on = pcall(vise.anim.is_playing, ped, FLANIM.dict, FLANIM.clip)
    if ok and not on then
        startFlightAnim(ped)
    end
end

local function stopFlightAnim(ped, blendOut)
    if FLANIM.active and vise.anim and ped and FLANIM.dict and FLANIM.clip then
        pcall(vise.anim.stop, ped, FLANIM.dict, FLANIM.clip, blendOut or 0.20)
    end
    FLANIM.active = false
    FLANIM.dict = nil
    FLANIM.clip = nil
    clearFlightFK(ped)
end

local function triggerTaskClimb(ped)
    return pcall(vise.native.call, "TASK::TASK_CLIMB", "h,b->", ped, true)
end

local function isPedClimbing(ped)
    local ok1, c1 = pcall(vise.native.call, "PED::IS_PED_CLIMBING", "h->b", ped)
    if ok1 and c1 then return true end
    local ok2, c2 = pcall(vise.native.call, "PED::IS_PED_VAULTING", "h->b", ped)
    if ok2 and c2 then return true end
    return false
end

local function carrierTick(ped)
    if car.phase == "ready" then
        if not call("ENTITY::DOES_ENTITY_EXIST", "h->b", car.h) then
            car.h = nil; car.phase = "wait"; car.t = now() - 3
            log("carrier gone, respawning")
        end
        return
    end
    local hash = vise.mm3_64(CARRIER_MODEL)
    if car.phase == "wait" and now() - car.t > 2.5 then
        car.phase = "load"; car.t = now()
    elseif car.phase == "load" then
        if call("STREAMING::HAS_MODEL_LOADED", "u64->b", hash) then
            local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
            if x then
                car.p = { x, y, z - 7 }
                car.phase = "find"; car.t = now()
                call("VISE::_CREATE_OBJECT", "u64,v3,b->i32", hash, x, y, z - 7, false)
            end
        else
            call("STREAMING::REQUEST_MODEL", "u64,i32->", hash, 0)
            if now() - car.t > 40 then car.phase = "wait"; car.t = now() end
        end
    elseif car.phase == "find" then
        local o = call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,b,b,b->h",
            car.p[1], car.p[2], car.p[3], 1.1, hash, false, false, true)
        if o and o ~= NOBODY and call("ENTITY::DOES_ENTITY_EXIST", "h->b", o) then
            call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", o, true, true)
            call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", o, false)
            call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", o, false, false, false)
            call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", o, true)
            car.h = o; car.phase = "ready"
            log("carrier ready")
        elseif now() - car.t > 5 then
            car.phase = "wait"; car.t = now()
        end
    end
end

-- ---- mod, tether & HUD state ----
local G = {
    ped = nil,
    pedWas = nil,
    pos = { 0, 0, 0 },
    mode = "idle",      -- "idle" | "fly" | "wall_swing" | "parkour_pull" | "climb" | "car_ride" | "hard_attach"
    held = false,
    carried = false,
    godOn = false,
    p = { 0, 0, 0 },
    v = { 0, 0, 0 },
    fwd = { 0, 1, 0 },
    up = { 0, 0, 1 },
    anchor = nil,
    swingVel = { 0, 0, 0 },
    parkour = nil,      -- { top, wall, n, pullPt, t0, climbT0, climbed }
    hijack = nil,       -- { veh, vel, t0, tries }
    rideOff = { 0, 0, 1.35 },
    flightStuckT = 0,
    flightLastPos = { 0, 0, 0 },
    ledgeSearchUntil = 0,
    postDetachScanUntil = 0,
    postDetachIgnoreEnt = nil,
    safeUntil = 0,
    aimPlayer = nil,
    aimTether = nil,
    aimTick = 0,
    sphereTick = 0,
    jumpWas = false,
    cancelWas = false,
    aimWas = false,
    lastJumpPress = -9,
    lastCancelPress = -9,
    prevCancelTapT = -9,
    lastFireT = -9,
    handLocal = nil,
    handWorld = nil,
    loose = nil,
}

local T = {
    pending = nil,
    list = {},
    snapped = {},
}

local HUD = {
    cam = nil,
    aim = nil,
    cable = nil,
    tethers = {},
    flightSpeed = 0,
}

local function setGodMode(ped, on)
    G.godOn = on
    call("PLAYER::SET_PLAYER_INVINCIBLE", "i32,b->", 0, on)
    call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, on)
    call("ENTITY::SET_ENTITY_CAN_BE_DAMAGED", "h,b->", ped, not on)
end

local function setAntiRagdoll(ped, on)
    call("PED::SET_PED_CAN_RAGDOLL", "h,b,i32->", ped, not on, 2)
end

local function clearParachute(ped)
    local st = call("PED::GET_PED_PARACHUTE_STATE", "h->i32", ped) or -1
    local dive = call("PED::IS_PED_IN_PARACHUTE_FREE_FALL", "h->b", ped)
    if dive or st >= 1 then
        call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, true, false)
        return true
    end
    return false
end

local function placeCarrier()
    local f = unit(add(G.fwd, G.up, -dot(G.fwd, G.up)), { 0, 1, 0 })
    if G.carried and car.h then
        call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->",
            car.h, G.p[1], G.p[2], G.p[3], false, false, true, -1.0)
        local rx, ry, rz = euler(cross(f, G.up), f, G.up)
        call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", car.h, rx, ry, rz, 2, false)
    else
        call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", G.ped, G.v[1], G.v[2], G.v[3])
        call("ENTITY::SET_ENTITY_HEADING", "h,f32->", G.ped, math.atan2(-f[1], f[2]))
    end
end

local function takeCarrierControl(ped)
    if G.held then return end
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local vx, vy, vz = call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", ped, -1)
    local h = call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0
    setGodMode(ped, true)
    setAntiRagdoll(ped, true)
    setFlightCamShake(false)
    stopFlightAnim(ped, 0.15)
    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, true, false)
    G.p = { x or G.pos[1], y or G.pos[2], z or G.pos[3] }
    G.v = { vx or 0, vy or 0, vz or 0 }
    G.fwd = { -math.sin(h), math.cos(h), 0 }
    G.up = { 0, 0, 1 }
    G.held = true
    G.carried = (car.phase == "ready" and car.h ~= nil)
    if G.carried then
        placeCarrier()
        call("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->",
            ped, car.h, -1, 0, 0, 0, 0, 0, 0, false, false, false, false, 2)
    end
end

local function detachIfAttached(ped)
    if G.held or G.mode == "hard_attach" or call("ENTITY::IS_ENTITY_ATTACHED", "h->b", ped) then
        call("ENTITY::DETACH_ENTITY", "h,b,b->", ped, true, true)
    end
    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
    call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ped, true, true, false)
    call("ENTITY::SET_ENTITY_HAS_GRAVITY", "h,b->", ped, true)
    G.held = false
    G.carried = false
end

local function releaseControl(ped, why, outVel, liftZ)
    local t = now()
    setFlightCamShake(false)
    stopFlightAnim(ped, 0.20)
    if G.anchor then
        G.loose = { a = G.anchor.p, b = G.handWorld or G.p, t = t, v = outVel or G.v }
    end

    local wasCarried = G.carried
    detachIfAttached(ped)
    setAntiRagdoll(ped, true)

    if wasCarried then
        local placeZ = G.p[3] + (liftZ or 0.0)
        local gp = ray({ G.p[1], G.p[2], placeZ + 0.5 }, { G.p[1], G.p[2], placeZ - 1.5 }, SOLID_FLAGS, 4)
        if gp and placeZ < gp[3] + 1.10 then
            placeZ = gp[3] + 1.15
        end
        call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->",
            ped, G.p[1], G.p[2], placeZ, false, false, true, -1.0)
        local f = unit(flat(G.fwd), { 0, 1, 0 })
        call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", ped, 0, 0, math.atan2(-f[1], f[2]), 2, false)
    elseif liftZ and liftZ > 0 then
        local px, py, pz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
        if px then
            call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->",
                ped, px, py, pz + liftZ, false, false, true, -1.0)
        end
    end

    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, true, false)

    local v = outVel or G.v
    call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", ped, v[1], v[2], v[3])

    G.mode = "idle"
    G.anchor = nil
    G.parkour = nil
    G.ledgeSearchUntil = 0
    G.safeUntil = math.max(G.safeUntil, t + CFG.safeAfterDetach)
    log(string.format("detach (%s) spd=%.1f", why, len(v)))
end

-- ---- 5-point capsule sweep (for wall_swing carrier movement) ----
local PROBE_OFFS = { { 0, 0, 0.50 }, { 0, 0, 0 }, { 0, 0, -0.55 } }
local function sweep(p, dp, flags)
    local hitN = nil
    local R = 0.40
    local rFlags = flags or SOLID_FLAGS
    for _ = 1, 3 do
        local l = len(dp)
        if l < 1e-4 then break end
        local d = mul(dp, 1 / l)
        local side = unit(cross(d, math.abs(d[3]) > 0.9 and { 1, 0, 0 } or { 0, 0, 1 }))
        local best, bn = nil, nil
        for k = 1, 5 do
            local a = add(p, k <= 3 and PROBE_OFFS[k] or mul(side, k == 4 and 0.30 or -0.30))
            local q, n, e = ray(a, add(a, d, l + R), rFlags, 4)
            if q and dot(n, d) < 0 and (not best or e < best) then
                best, bn = e, n
            end
        end
        if not best then
            p = add(p, dp)
            break
        end
        local go = math.clamp(best - R, 0, l)
        p = add(p, d, go)
        hitN = bn
        local rest = mul(d, l - go)
        dp = add(rest, bn, -dot(rest, bn) + 0.002)
    end
    return p, hitN
end

-- ---- target validation & VEHICLE-FIRST OBB aiming (never pierces through cars!) ----
local NEAR_VEH_OUT = buffer.create(8)
local DIM_LO_BUF = buffer.create(16)
local DIM_HI_BUF = buffer.create(16)
local MODEL_DIMS = {}
local DEFAULT_CAR_DIMS = { { -1.0, -2.4, -0.7 }, { 1.0, 2.4, 0.7 } }

local function getNearbyVehicles(ped)
    local memRead = vise.memory and vise.memory.read
    if not memRead or not ped then return {} end
    buffer.fill(NEAR_VEH_OUT, 0, 0)
    call("PED::GET_PED_NEARBY_VEHICLES", "h,buf->", ped, NEAR_VEH_OUT)
    local at = buffer.readu32(NEAR_VEH_OUT, 0) + buffer.readu32(NEAR_VEH_OUT, 4) * 4294967296
    if at == 0 then return {} end
    local head = memRead(at, 40)
    if not head or buffer.readu32(head, 16) ~= 16 then return {} end
    local n = math.min(buffer.readu32(head, 8), 64)
    if n <= 0 then return {} end
    local body = memRead(at + 40, n * 16)
    if not body then return {} end
    local list = {}
    for i = 0, n - 1 do
        list[#list + 1] = buffer.readstring(body, i * 16, 16)
    end
    return list
end

local function getModelDims(ent)
    local m = call("ENTITY::GET_ENTITY_MODEL", "h->u64", ent)
    if not m then return DEFAULT_CAR_DIMS end
    local cached = MODEL_DIMS[m]
    if cached then return cached end
    buffer.fill(DIM_LO_BUF, 0, 0)
    buffer.fill(DIM_HI_BUF, 0, 0)
    call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", m, DIM_LO_BUF, DIM_HI_BUF)
    local lo, hi = {}, {}
    for i = 1, 3 do
        local a = buffer.readf32(DIM_LO_BUF, i * 4 - 4)
        local b = buffer.readf32(DIM_HI_BUF, i * 4 - 4)
        if not (a < -0.1 and a > -90 and b > 0.1 and b < 90) then
            return DEFAULT_CAR_DIMS
        end
        lo[i], hi[i] = a, b
    end
    local dims = { lo, hi }
    MODEL_DIMS[m] = dims
    return dims
end

-- Exact Ray-vs-OBB intersection against all nearby vehicles (catches windows, doors, wheel wells & thin panels!)
local function raycastNearbyVehicleOBB(from, dir, maxDist, me)
    local vehs = getNearbyVehicles(G.ped)
    if #vehs == 0 then return nil, nil, nil, nil end
    local myVeh = call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", G.ped, false)
    local bestT = maxDist
    local bestP, bestN, bestEnt = nil, nil, nil

    for _, veh in ipairs(vehs) do
        if veh ~= car.h and veh ~= myVeh
            and call("ENTITY::DOES_ENTITY_EXIST", "h->b", veh) == true
            and call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", veh) == true then
            local vx, vy, vz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, true)
            if vx then
                local center = { vx, vy, vz }
                local rel = add(center, from, -1)
                local proj = dot(rel, dir)
                if proj > -6.0 and proj < bestT + 8.0 then
                    local perp2 = dot(rel, rel) - proj * proj
                    if perp2 < 49.0 then -- within 7 m rough bounding radius
                        local fx, fy, fz = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", veh)
                        local fwd = unit({ fx or 0, fy or 1, fz or 0 }, { 0, 1, 0 })
                        local right = unit(cross(fwd, { 0, 0, 1 }), { 1, 0, 0 })
                        local up = unit(cross(right, fwd), { 0, 0, 1 })

                        local dims = getModelDims(veh)
                        local lo, hi = dims[1], dims[2]
                        local pad = 0.10
                        local bMin = { lo[1] - pad, lo[2] - pad, lo[3] - pad }
                        local bMax = { hi[1] + pad, hi[2] + pad, hi[3] + pad }

                        local oW = add(from, center, -1)
                        local oL = { dot(oW, right), dot(oW, fwd), dot(oW, up) }
                        local dL = { dot(dir, right), dot(dir, fwd), dot(dir, up) }

                        local tMin, tMax = 0.0, bestT
                        local hitAxis, hitSign = 1, 1
                        local miss = false

                        for axis = 1, 3 do
                            local da = dL[axis]
                            if math.abs(da) < 1e-6 then
                                if oL[axis] < bMin[axis] or oL[axis] > bMax[axis] then
                                    miss = true
                                    break
                                end
                            else
                                local invD = 1.0 / da
                                local t1 = (bMin[axis] - oL[axis]) * invD
                                local t2 = (bMax[axis] - oL[axis]) * invD
                                local s = -1
                                if t1 > t2 then
                                    t1, t2 = t2, t1
                                    s = 1
                                end
                                if t1 > tMin then
                                    tMin = t1
                                    hitAxis = axis
                                    hitSign = s
                                end
                                if t2 < tMax then tMax = t2 end
                                if tMin > tMax then
                                    miss = true
                                    break
                                end
                            end
                        end

                        if not miss and tMin >= 0.25 and tMin < bestT then
                            local hp = add(from, dir, tMin)
                            local dMe = len(add(hp, me, -1))
                            if dMe >= CFG.minRange and dMe <= CFG.range then
                                local axes = { right, fwd, up }
                                bestT = tMin
                                bestP = hp
                                bestN = mul(axes[hitAxis], hitSign)
                                bestEnt = veh
                            end
                        end
                    end
                end
            end
        end
    end

    return bestP, bestN, bestT, bestEnt
end

local function isStaticGround(p, n, kind, mePos)
    return kind == "world" and n[3] >= 0.65 and p[3] < mePos[3]
end

local function isStaticFloorAnyHeight(n, kind)
    return kind == "world" and n[3] >= 0.70
end

local function makeAimItem(p, n, ent, me)
    local kind, h = classifyEntity(ent, G.ped)
    if kind == "self" then return nil end
    local d = len(add(p, me, -1))
    if d < CFG.minRange or d > CFG.range then return nil end
    local isGround = isStaticGround(p, n, kind, me)
    return { p = p, n = n, kind = kind, ent = h, dist = d, isGround = isGround }
end

local function probeTargets(cam)
    local me = G.held and G.p or G.pos
    local startDist = math.max(0.35, dot(add(me, cam.p, -1), cam.f) + 0.25)
    local from = add(cam.p, cam.f, startDist)
    local to = add(from, cam.f, CFG.range)

    -- 1) Dedicated Vehicle + Ped ray with options=0 (catches exact mesh surface when solid)
    local vpItem = nil
    local vpP, vpN, vpDist, vpEnt = ray(from, to, VEH_PED_FLAGS, 0)
    if vpP then
        vpItem = makeAimItem(vpP, vpN, vpEnt, me)
    end

    -- 2) World + Objects ray
    local wItem = nil
    local wP, wN, wDist, wEnt = ray(from, to, WORLD_ENV_FLAGS, 4)
    if wP then
        wItem = makeAimItem(wP, wN, wEnt, me)
    end

    -- 3) Solid 3D OBB Raycast against ALL nearby vehicles (NEVER pierces through car windows/doors/wheel-wells!)
    local obbMax = math.min(CFG.range, (wDist or CFG.range) + 0.85)
    local oP, oN, oDist, oEnt = raycastNearbyVehicleOBB(from, cam.f, obbMax, me)
    if oP and oEnt then
        if not vpItem or (oDist < (vpDist or 1e9) - 0.15) then
            local d = len(add(oP, me, -1))
            vpItem = { p = oP, n = oN, kind = "vehicle", ent = oEnt, dist = d, isGround = false }
            vpDist = oDist
        end
    end

    -- 4) Tight vehicle/ped magnetic assist cone if still no vehicle/ped hit
    if not vpItem then
        local bestD = (wDist or CFG.range) + 0.85
        for k = 0, 3 do
            local a = k * math.pi * 0.5
            local aimDir = unit(add(add(mul(cam.f, 45), cam.r, math.cos(a) * 0.40), cam.u, math.sin(a) * 0.40))
            local q, m, cd, e2 = ray(from, add(from, aimDir, math.min(bestD, CFG.range)), VEH_PED_FLAGS, 0)
            if q and cd < bestD then
                local cand = makeAimItem(q, m, e2, me)
                if cand then
                    vpItem = cand
                    vpDist = cd
                    bestD = cd
                end
            end
        end
    end

    -- Pick closest valid hit (Vehicle/Ped wins whenever it is in front of or within 0.85 m of world hit!)
    local chosen = nil
    if vpItem and (not wItem or (vpDist or 0) <= (wDist or 1e9) + 0.85) then
        chosen = vpItem
    elseif wItem then
        chosen = wItem
    end

    local playerHit, tetherHit = nil, nil
    if chosen then
        tetherHit = chosen
        if not chosen.isGround then
            playerHit = chosen
        end
    end

    -- Fallback cone for walls/objects if center ray hit nothing or ground-only
    if not playerHit then
        for k = 0, 3 do
            local a = k * math.pi * 0.5
            local aimDir = unit(add(add(mul(cam.f, 45), cam.r, math.cos(a) * 0.75), cam.u, math.sin(a) * 0.75))
            local q, m, _, e2 = ray(from, add(from, aimDir, CFG.range), TARGET_FLAGS, 0)
            if q then
                local cand = makeAimItem(q, m, e2, me)
                if cand then
                    if not tetherHit then tetherHit = cand end
                    if not cand.isGround then
                        playerHit = cand
                        break
                    end
                end
            end
        end
    end

    return playerHit, tetherHit
end

-- ---- parkour ledge detection: fast, reliable horizontal surface search (zero perf hitch) ----
local function hasHeadroom(topPt)
    -- 1.45 m clearance allows covered balconies, porches & awnings while rejecting sealed overhangs
    return ray(add(topPt, { 0, 0, 0.22 }), add(topPt, { 0, 0, 1.45 }), SOLID_FLAGS, 4) == nil
end

local function detectLedgeAboveWaist(wallPt, wallNorm, waistZ, maxAbove, flags, ignoreEnt)
    local nf = unit(flat(wallNorm), { 0, 1, 0 })
    if len(flat(wallNorm)) < 0.20 then return nil end
    local rFlags = flags or SOLID_FLAGS
    local minTopZ = waistZ - 0.18
    local heights = { 0.25, 0.75, 1.35, 2.05, 2.95 }
    local baseZ = math.max(wallPt[3] - 0.35, minTopZ)
    for _, h in ipairs(heights) do
        if h <= (maxAbove or 3.5) then
            local probeZ = baseZ + h
            local from = { wallPt[1] + nf[1] * 0.55, wallPt[2] + nf[2] * 0.55, probeZ }
            local to = { wallPt[1] - nf[1] * 0.68, wallPt[2] - nf[2] * 0.68, probeZ }
            if not ray(from, to, rFlags, 0) then
                for _, inset in ipairs({ 0.35, 0.68 }) do
                    local downFrom = { wallPt[1] - nf[1] * inset, wallPt[2] - nf[2] * inset, probeZ + 0.18 }
                    local downTo = { wallPt[1] - nf[1] * inset, wallPt[2] - nf[2] * inset, minTopZ }
                    local top, tn, _, te = ray(downFrom, downTo, rFlags, 0)
                    if top and tn[3] >= 0.58 and top[3] >= minTopZ
                        and (not ignoreEnt or te ~= ignoreEnt) and hasHeadroom(top) then
                        local kind = classifyEntity(te, G.ped)
                        return { top = top, wall = { wallPt[1], wallPt[2], top[3] }, n = nf, kind = kind }
                    end
                end
            end
        end
    end
    return nil
end

-- 360-degree spherical parkour search around the player (radius = 3.0 m, includes walls, objects & VEHICLES!)
local SPHERE_DIRS = {}
for i = 0, 7 do
    local a = i * (math.pi * 0.25)
    SPHERE_DIRS[#SPHERE_DIRS + 1] = { math.cos(a), math.sin(a), 0 }
end

local function scanSphereParkourLedge(me, radius, ignoreEnt)
    local waistZ = me[3]
    local minTopZ = waistZ - 0.18
    local bestLedge = nil
    local bestDist = radius + 0.05

    -- A) 8-direction horizontal rays at chest height (collect closest 3 walls to avoid 100-ray perf hitches!)
    local wallHits = {}
    local origin = add(me, { 0, 0, 0.48 })
    for _, dir in ipairs(SPHERE_DIRS) do
        local q, n, dHit, e = ray(origin, add(origin, dir, radius), SOLID_FLAGS, 0)
        if q and (not ignoreEnt or e ~= ignoreEnt) then
            local kind = classifyEntity(e, G.ped)
            if kind ~= "self" and kind ~= "ped" then
                if n[3] >= 0.58 and q[3] >= minTopZ and hasHeadroom(q) then
                    local d = len(add(q, me, -1))
                    if d < bestDist then
                        local away = unit(flat(add(me, q, -1)), mul(dir, -1))
                        bestDist = d
                        bestLedge = { top = q, wall = add(q, away, 0.32), n = away, kind = kind }
                        if bestDist <= 1.55 then return bestLedge end
                    end
                elseif n[3] < 0.58 then
                    wallHits[#wallHits + 1] = { q = q, n = n, d = dHit or radius }
                end
            end
        end
    end

    -- Check ledge tops on at most the 3 closest walls
    table.sort(wallHits, function(a, b) return a.d < b.d end)
    for i = 1, math.min(3, #wallHits) do
        local wh = wallHits[i]
        local ledge = detectLedgeAboveWaist(wh.q, wh.n, waistZ, radius + 0.20, SOLID_FLAGS, ignoreEnt)
        if ledge then
            local d = len(add(ledge.top, me, -1))
            if d < bestDist then
                bestDist = d
                bestLedge = ledge
                if bestDist <= 1.55 then return bestLedge end
            end
        end
    end

    -- B) 2 concentric downward probe rings inside the 3.0 m sphere (catches car hoods/roofs, low ledges & balconies)
    for _, ringR in ipairs({ 1.00, 2.30 }) do
        local maxDZ = math.sqrt(math.max(0.25, radius * radius - ringR * ringR))
        for _, dir in ipairs(SPHERE_DIRS) do
            local px = me[1] + dir[1] * ringR
            local py = me[2] + dir[2] * ringR
            local top, tn, _, te = ray({ px, py, waistZ + maxDZ + 0.15 }, { px, py, minTopZ }, SOLID_FLAGS, 0)
            if top and tn[3] >= 0.58 and top[3] >= minTopZ
                and (not ignoreEnt or te ~= ignoreEnt) and hasHeadroom(top) then
                local kind = classifyEntity(te, G.ped)
                if kind ~= "self" and kind ~= "ped" then
                    local d = len(add(top, me, -1))
                    if d < bestDist then
                        local away = mul(dir, -1)
                        bestDist = d
                        bestLedge = { top = top, wall = add(top, away, 0.35), n = away, kind = kind }
                        if bestDist <= 1.55 then return bestLedge end
                    end
                end
            end
        end
    end

    return bestLedge
end

local function scanNearestLedgeAboveWaist(cam)
    local onVehicle = (G.mode == "car_ride" or G.mode == "hard_attach")
    local ignoreEnt = onVehicle and G.anchor and G.anchor.ent or nil
    local me = G.held and G.p or G.pos
    local waistZ = me[3]
    local minTopZ = waistZ - 0.18

    -- 0) Immediate 3.0 m 360-deg sphere around player (includes vehicles!)
    local nearLedge = scanSphereParkourLedge(me, CFG.postDetachSphereR, ignoreEnt)
    if nearLedge then return nearLedge end

    -- 1) Check the actual anchor wall/surface (G.anchor.p) if within 5.5 m
    if not onVehicle and G.anchor and (G.anchor.kind == "world" or G.anchor.kind == "object") then
        local aDist = len(add(G.anchor.p, me, -1))
        if aDist <= 5.5 then
            if G.anchor.n[3] >= 0.58 and G.anchor.p[3] >= minTopZ and hasHeadroom(G.anchor.p) then
                local away = unit(flat(add(me, G.anchor.p, -1)), mul(unit(flat(cam.f), { 0, 1, 0 }), -1))
                return { top = G.anchor.p, wall = add(G.anchor.p, away, 0.35), n = away, kind = G.anchor.kind }
            end
            local ledge = detectLedgeAboveWaist(G.anchor.p, G.anchor.n, waistZ, 3.8, SOLID_FLAGS, ignoreEnt)
            if ledge and len(add(ledge.top, me, -1)) <= 5.5 then return ledge end
        end
    end

    -- 2) Forward 5-ray fan out to 5.5 m (includes walls, objects & vehicles!)
    local fwd = unit(flat(cam.f), { 0, 1, 0 })
    local right = { -fwd[2], fwd[1], 0 }
    local bestLedge = nil
    local bestDist = 5.5
    local origin = add(me, { 0, 0, 0.65 })
    for _, side in ipairs({ 0, -0.32, 0.32, -0.64, 0.64 }) do
        local dir = unit(add(fwd, right, side), fwd)
        local q, n, _, e = ray(origin, add(origin, dir, 5.5), SOLID_FLAGS, 0)
        if q and (not ignoreEnt or e ~= ignoreEnt) then
            local kind = classifyEntity(e, G.ped)
            if kind ~= "self" and kind ~= "ped" then
                local ledge = nil
                if n[3] >= 0.58 and q[3] >= minTopZ and hasHeadroom(q) then
                    local away = unit(flat(add(me, q, -1)), mul(dir, -1))
                    ledge = { top = q, wall = add(q, away, 0.35), n = away, kind = kind }
                elseif n[3] < 0.58 then
                    ledge = detectLedgeAboveWaist(q, n, waistZ, 3.8, SOLID_FLAGS, ignoreEnt)
                end
                if ledge then
                    local d = len(add(ledge.top, me, -1))
                    if d < bestDist then
                        bestDist = d
                        bestLedge = ledge
                    end
                end
            end
        end
    end

    return bestLedge
end

local function isWalkableCar(veh)
    local vx, vy, vz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, true)
    if not vx then return false end
    local ep = { vx, vy, vz }
    local gp = ray(add(ep, { 0, 0, 0.5 }), add(ep, { 0, 0, -10.0 }), 1, 4)
    if not gp or (ep[3] - gp[3]) > 3.5 then return false end
    local rp, rn = ray(add(ep, { 0, 0, 3.2 }), add(ep, { 0, 0, 0.25 }), 2, 0)
    if rp and rn[3] >= 0.72 and (rp[3] - ep[3]) >= 0.45 then
        return true, rp[3] - ep[3]
    end
    return false
end

-- ---- motorcycle / bike / quadbike mid-flight hijack ----
local function isMotorcycle(veh)
    local model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
    if not model then return false end
    if call("VEHICLE::IS_THIS_MODEL_A_BIKE", "u64->b", model) then return true end
    if call("VEHICLE::IS_THIS_MODEL_A_BICYCLE", "u64->b", model) then return true end
    if call("VEHICLE::IS_THIS_MODEL_A_QUADBIKE", "u64->b", model) then return true end
    return false
end

local function ejectVehicleDriver(veh, ped)
    local drv = call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", veh, -1)
    if not drv or drv == NOBODY or drv == ped then return false end
    if not call("ENTITY::DOES_ENTITY_EXIST", "h->b", drv) then return false end
    if not call("ENTITY::IS_ENTITY_A_PED", "h->b", drv) then return false end
    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", drv, true, true)
    call("PED::SET_PED_CAN_RAGDOLL", "h,b,i32->", drv, true, 2)
    call("PED::SET_PED_CAN_RAGDOLL_FROM_PLAYER_IMPACT", "h,b->", drv, true)
    local vx, vy, vz = call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", veh, -1)
    local side = unit(cross({ vx or 0, vy or 1, 0 }, { 0, 0, 1 }), { 1, 0, 0 })
    call("ENTITY::APPLY_FORCE_TO_ENTITY", "h,i32,v3,v3,i32,b,b,b,b,b->",
        drv, 1, side[1] * 14.0, side[2] * 14.0, 6.5, 0, 0, 0.25, 0, false, true, true, false, true)
    return true
end

local function startMotorcycleHijack(ped, veh, bikeVel)
    local t = now()
    setFlightCamShake(false)
    stopFlightAnim(ped, 0.12)
    if G.anchor then
        G.loose = { a = G.anchor.p, b = G.handWorld or G.p, t = t, v = bikeVel }
    end
    detachIfAttached(ped)
    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, true, false)
    setGodMode(ped, true)
    setAntiRagdoll(ped, true)

    local ejected = ejectVehicleDriver(veh, ped)
    call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, veh, -1)
    call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", veh, true, true, false)
    if bikeVel and len(bikeVel) > 1.0 then
        call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", veh, bikeVel[1], bikeVel[2], bikeVel[3])
    end

    G.anchor = nil
    G.parkour = nil
    G.ledgeSearchUntil = 0
    G.postDetachScanUntil = 0
    G.mode = "idle"
    G.safeUntil = math.max(G.safeUntil, t + CFG.safeAfterDetach)
    G.hijack = { veh = veh, vel = bikeVel, t0 = t, tries = 1 }
    log("MOTORCYCLE_HIJACK started (driver_ejected=" .. tostring(ejected) .. ")")
end

local function stepMotorcycleHijack(ped)
    local hj = G.hijack
    if not hj then return end
    local t = now()
    if not call("ENTITY::DOES_ENTITY_EXIST", "h->b", hj.veh) or (t - hj.t0) > 0.45 then
        G.hijack = nil
        return
    end
    if call("PED::IS_PED_IN_ANY_VEHICLE", "h,i32,i32,i32->b", ped, 0, 0, 1) then
        call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", hj.veh, true, true, false)
        if hj.vel and len(hj.vel) > 1.0 and hj.tries <= 3 then
            call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", hj.veh, hj.vel[1], hj.vel[2], hj.vel[3])
        end
        log("MOTORCYCLE_HIJACK seated in driver seat!")
        G.hijack = nil
        return
    end
    hj.tries += 1
    ejectVehicleDriver(hj.veh, ped)
    if hj.tries % 2 == 0 then
        call("TASK::TASK_WARP_PED_INTO_VEHICLE", "h,h,i32->", ped, hj.veh, -1)
    else
        call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, hj.veh, -1)
    end
end

-- ---- ped bowling impact ----
local WEAPON_RAMMED = 0x07FC7D7A
local function applyPedBowling(ped, targetPed, flightVel)
    local spd = math.max(len(flightVel), 16.0)
    local dmg = math.clamp(math.floor(spd * 3.2), 45, 120)
    local dir = unit(flat(flightVel), unit(flat(G.fwd), { 0, 1, 0 }))
    call("PED::SET_PED_CAN_RAGDOLL_FROM_PLAYER_IMPACT", "h,b->", targetPed, true)
    call("PED::APPLY_DAMAGE_TO_PED", "h,i32,i32,h,b,u32->", targetPed, dmg, 0, ped, false, WEAPON_RAMMED)
    local fx = dir[1] * CFG.bowlingForce
    local fy = dir[2] * CFG.bowlingForce
    local fz = math.clamp(CFG.bowlingForce * 0.28, 4.5, 14.0)
    call("ENTITY::APPLY_FORCE_TO_ENTITY", "h,i32,v3,v3,i32,b,b,b,b,b->",
        targetPed, 1, fx, fy, fz, 0, 0, 0.35, 0, false, true, true, false, true)
    log(string.format("ped bowling hit! spd=%.1f dmg=%d", spd, dmg))
end

-- ---- hand bone tracking ----
local function updateHand(ped)
    local x, y, z = call("PED::GET_PED_BONE_COORDS", "h,u32,v3->v3", ped, HAND_R, 0.06, 0, 0)
    if x and (x ~= 0 or y ~= 0) then
        G.handWorld = { x, y, z }
        local lx, ly, lz = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", ped, x, y, z)
        if lx and (lx * lx + ly * ly + lz * lz) < 4 then
            G.handLocal = { lx, ly, lz }
        end
    end
end

local function cableStart()
    if G.held and G.handLocal then
        local u = G.up
        local f = unit(add(G.fwd, u, -dot(G.fwd, u)), { 0, 1, 0 })
        local r = cross(f, u)
        return add(add(add(G.p, r, G.handLocal[1]), f, G.handLocal[2]), u, G.handLocal[3])
    end
    return G.handWorld or add(G.held and G.p or G.pos, { 0, 0, 0.45 })
end

-- ---- 2-Point Just Cause Slingshot Tether System ----
local function spawnSnapVisual(pa, pb, t)
    T.snapped[#T.snapped + 1] = { a = { pa[1], pa[2], pa[3] }, b = { pb[1], pb[2], pb[3] }, t = t }
end

local function releasePromotedNode(node)
    if node and node.promoted and node.ent and call("ENTITY::DOES_ENTITY_EXIST", "h->b", node.ent) then
        call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", buffer.fromstring(node.ent))
        node.promoted = false
    end
end

local function wakeParkedVehicle(node)
    if not node or not node.ent or node.kind ~= "vehicle" then return end
    if not node.promoted then
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", node.ent, true, true)
        node.promoted = true
    end
    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", node.ent, false)
    call("ENTITY::SET_ENTITY_DYNAMIC", "h,b->", node.ent, true)
    call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", node.ent, false)
    call("PHYSICS::ACTIVATE_PHYSICS", "h->", node.ent)
    node.woken = true
end

local function clearAllTethers(reason)
    local t = now()
    local had = (T.pending ~= nil) or (#T.list > 0)
    for _, th in ipairs(T.list) do
        spawnSnapVisual(th.a.p, th.b.p, t)
        releasePromotedNode(th.a)
        releasePromotedNode(th.b)
    end
    if T.pending then releasePromotedNode(T.pending) end
    T.pending = nil
    T.list = {}
    if had then
        log("tethers cleared (" .. reason .. ")")
    end
end

local function makeTetherNode(target)
    if target.ent and (target.ent == G.ped or (car.h and target.ent == car.h)) then
        return nil
    end
    local off = nil
    if target.ent and call("ENTITY::DOES_ENTITY_EXIST", "h->b", target.ent) then
        local ox, oy, oz = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3",
            target.ent, target.p[1], target.p[2], target.p[3])
        if ox and (ox * ox + oy * oy + oz * oz) < 1600 then
            off = { ox, oy, oz }
        end
    end
    return {
        p = { target.p[1], target.p[2], target.p[3] },
        n = { target.n[1], target.n[2], target.n[3] },
        kind = target.kind,
        ent = target.ent,
        off = off,
        vel = { 0, 0, 0 },
        woken = false,
        promoted = false,
        stuckT = 0,
        isDynamic = (target.kind == "ped" or target.kind == "vehicle" or target.kind == "object"),
    }
end

local function refreshTetherNode(node)
    if not node.ent then return true end
    if node.ent == G.ped or (car.h and node.ent == car.h) then return false end
    if not call("ENTITY::DOES_ENTITY_EXIST", "h->b", node.ent) then return false end
    if node.off then
        local wx, wy, wz = call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3",
            node.ent, node.off[1], node.off[2], node.off[3])
        if wx then node.p = { wx, wy, wz } end
    else
        local ex, ey, ez = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", node.ent, true)
        if ex then node.p = { ex, ey, ez + 0.5 } end
    end
    if node.isDynamic then
        local vx, vy, vz = call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", node.ent, -1)
        if vx then node.vel = { vx, vy, vz } end
    end
    return true
end

local function applyTetherForce(node, dir, mag, isReeling, dt)
    if not node.isDynamic or not node.ent then return end
    if node.ent == G.ped or (car.h and node.ent == car.h) then return end
    local scaled = mag * CFG.tetherForceScale
    if scaled < 0.25 then return end

    if node.kind == "ped" then
        if isReeling or scaled > 4.0 then
            call("PED::SET_PED_CAN_RAGDOLL", "h,b,i32->", node.ent, true, 2)
            call("PED::SET_PED_CAN_RAGDOLL_FROM_PLAYER_IMPACT", "h,b->", node.ent, true)
        end
        local curV = node.vel or { 0, 0, 0 }
        if dot(curV, dir) < 16.0 then
            local f = math.clamp(scaled, 1.0, isReeling and 13.0 or 8.0)
            call("ENTITY::APPLY_FORCE_TO_ENTITY", "h,i32,v3,v3,i32,b,b,b,b,b->",
                node.ent, 1, dir[1] * f, dir[2] * f, dir[3] * f + (isReeling and 1.1 or 0.35),
                0, 0, 0.2, 0, false, true, true, false, true)
        end
    elseif node.kind == "vehicle" then
        -- Wake parked-dummy cars ONCE into real RAGE9 rigid-body physics (ZERO coord teleports, ZERO velocity overrides!)
        if (isReeling or scaled > 2.0) and not node.woken then
            wakeParkedVehicle(node)
        end
        local curV = node.vel or { 0, 0, 0 }
        local curSpd = len(curV)
        local alongSpd = dot(curV, dir)
        if isReeling and curSpd < 0.8 then
            call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", node.ent, false)
            call("PHYSICS::ACTIVATE_PHYSICS", "h->", node.ent)
        end

        -- 100% pure RAGE9 physics force (real suspension, wheels, collisions & inertia, smoothly capped at ~22 m/s)
        local speedCap = isReeling and 22.0 or 16.0
        if alongSpd < speedCap then
            local staticBoost = (isReeling and curSpd < 1.2) and 1.35 or 1.0
            local fade = clamp01((speedCap - math.max(alongSpd, 0)) / 8.0)
            local f = math.clamp(scaled * 0.95 * staticBoost, 1.5, isReeling and 13.5 or 8.5) * math.max(fade, 0.25)
            local off = node.off or { 0, 0, 0 }
            local lift = (isReeling and curSpd < 1.5) and 0.55 or (isReeling and 0.22 or 0.08)
            call("ENTITY::APPLY_FORCE_TO_ENTITY", "h,i32,v3,v3,i32,b,b,b,b,b->",
                node.ent, 1, dir[1] * f, dir[2] * f, dir[3] * f + lift,
                math.clamp(off[1] * 0.30, -0.7, 0.7), math.clamp(off[2] * 0.30, -0.9, 0.9), 0.15,
                0, false, true, true, false, true)
        end
    elseif node.kind == "object" then
        if isReeling then
            call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", node.ent, false)
            call("PHYSICS::ACTIVATE_PHYSICS", "h->", node.ent)
        end
        local curV = node.vel or { 0, 0, 0 }
        if dot(curV, dir) < 18.0 then
            local f = math.clamp(scaled * 0.85, 1.0, isReeling and 10.0 or 6.5)
            call("ENTITY::APPLY_FORCE_TO_ENTITY", "h,i32,v3,v3,i32,b,b,b,b,b->",
                node.ent, 1, dir[1] * f, dir[2] * f, dir[3] * f + 0.3,
                0, 0, 0, 0, false, true, true, false, true)
        end
    end
end

local function stepTethers(dt)
    local t = now()
    if T.pending then
        if not refreshTetherNode(T.pending) or (t - T.pending.t0 > 25.0) or len(add(T.pending.p, G.pos, -1)) > CFG.tetherRange + 5.0 then
            T.pending = nil
            log("tether pending expired")
        end
    end

    local keptSnaps = {}
    for _, sn in ipairs(T.snapped) do
        if (t - sn.t) < 0.30 then
            keptSnaps[#keptSnaps + 1] = sn
        end
    end
    T.snapped = keptSnaps

    local kept = {}
    for _, th in ipairs(T.list) do
        local age = t - th.t0
        local okA = refreshTetherNode(th.a)
        local okB = refreshTetherNode(th.b)
        if okA and okB and age < CFG.tetherLifeSecs then
            local diff = add(th.b.p, th.a.p, -1)
            local dist = len(diff)
            local spdA = th.a.isDynamic and len(th.a.vel) or 0
            local spdB = th.b.isDynamic and len(th.b.vel) or 0
            local maxEntSpd = math.max(spdA, spdB)

            if dist > 78.0 then
                spawnSnapVisual(th.a.p, th.b.p, t)
                log("tether snapped (distance)")
            else
                local snapped = false
                if th.reeling then
                    th.restLen = math.max(CFG.tetherMinLen, th.restLen - CFG.tetherReelSpeed * dt)
                    if maxEntSpd > th.peakSpd then th.peakSpd = maxEntSpd end

                    local reelAge = t - (th.reelT0 or t)
                    local hasVeh = (th.a.kind == "vehicle" or th.b.kind == "vehicle")
                    local slingshotSpd = hasVeh and 10.5 or 8.5
                    local nearEnd = dist <= math.max(CFG.tetherMinLen + 2.4, th.startLen * 0.24)
                    local atMin = dist <= (CFG.tetherMinLen + 0.35)

                    if reelAge > 0.45 and nearEnd and th.peakSpd >= slingshotSpd then
                        snapped = true
                        spawnSnapVisual(th.a.p, th.b.p, t)
                        log(string.format("tether slingshot snap! peakSpd=%.1f dist=%.1fm", th.peakSpd, dist))
                    elseif atMin then
                        th.atMinT = (th.atMinT or 0) + dt
                        if th.atMinT >= 0.40 then
                            snapped = true
                            spawnSnapVisual(th.a.p, th.b.p, t)
                            log("tether snapped (reached 1m soft stop)")
                        end
                    end
                end

                if not snapped and not th.reeling then
                    local stretch = dist - th.restLen
                    if stretch > 3.8 and maxEntSpd > 14.0 then
                        th.overloadT = (th.overloadT or 0) + dt
                    else
                        th.overloadT = math.max(0, (th.overloadT or 0) - dt * 1.5)
                    end
                    if (stretch > 7.5 and maxEntSpd > 17.0) or (th.overloadT >= 0.55) then
                        snapped = true
                        spawnSnapVisual(th.a.p, th.b.p, t)
                        log(string.format("tether overload snap! stretch=%.1fm spd=%.1f", stretch, maxEntSpd))
                    end
                end

                if not snapped then
                    local stretch = dist - th.restLen
                    -- Store current visual sag amount for dark physics rope rendering
                    th.sag = th.reeling and 0.02 or math.clamp((th.restLen - dist) * 0.38 + (stretch < 0.1 and 0.14 or 0.02), 0.02, 1.85)
                    if (stretch > 0.05 or th.reeling) and dist > CFG.tetherMinLen then
                        local dirAB = unit(diff, { 0, 0, 1 })
                        local dirBA = mul(dirAB, -1)

                        local ramp = th.reeling and clamp01((t - (th.reelT0 or t)) / CFG.tetherRampSecs) or 1.0
                        local softStop = clamp01((dist - CFG.tetherMinLen) / 0.85)
                        local baseMag = th.reeling
                            and math.clamp(12.0 + dist * 1.1, 10.0, 34.0)
                            or math.clamp(stretch * 8.0, 2.0, 22.0)
                        local pullMag = baseMag * ramp * softStop

                        if th.a.isDynamic and th.b.isDynamic then
                            applyTetherForce(th.a, dirAB, pullMag, th.reeling, dt)
                            applyTetherForce(th.b, dirBA, pullMag, th.reeling, dt)
                        elseif th.a.isDynamic then
                            applyTetherForce(th.a, dirAB, pullMag * 1.25, th.reeling, dt)
                        elseif th.b.isDynamic then
                            applyTetherForce(th.b, dirBA, pullMag * 1.25, th.reeling, dt)
                        end
                    end
                    kept[#kept + 1] = th
                end
            end
        elseif okA and okB and age >= CFG.tetherLifeSecs then
            spawnSnapVisual(th.a.p, th.b.p, t)
            log("tether expired (3m lifetime)")
        end
    end
    T.list = kept
end

local function evaluateTetherPt2(target)
    if not T.pending then return true, nil, 0 end
    if not target then return false, "NO TARGET", 0 end
    if isStaticFloorAnyHeight(target.n, target.kind) then
        return false, "CANCEL (FLOOR)", len(add(target.p, T.pending.p, -1))
    end
    local d12 = len(add(target.p, T.pending.p, -1))
    if d12 > CFG.tetherRange then
        return false, string.format(">%dm", math.floor(CFG.tetherRange)), d12
    end
    if d12 < CFG.tetherMinLen then
        return false, "<1m", d12
    end
    if T.pending.ent and target.ent and T.pending.ent == target.ent then
        return false, "SAME", d12
    end
    return true, string.format("%dm", math.floor(d12 + 0.5)), d12
end

local function handleTetherAimPress(target)
    local t = now()
    if not T.pending then
        if not target or target.dist > CFG.tetherRange then
            log("tether pt1: no target within " .. tostring(CFG.tetherRange) .. "m")
            return
        end
        local node = makeTetherNode(target)
        if not node then return end
        node.t0 = t
        T.pending = node
        log(string.format("TETHER PT1 -> %s dist=%.1fm (waiting for PT2)", target.kind, target.dist))
    else
        local valid, reason, d12 = evaluateTetherPt2(target)
        if not valid then
            T.pending = nil
            log("TETHER PT1 cancelled (" .. tostring(reason) .. ")")
            return
        end
        local nodeB = makeTetherNode(target)
        if not nodeB then
            T.pending = nil
            return
        end
        local initLen = math.max(CFG.tetherMinLen, d12)
        local th = {
            a = T.pending,
            b = nodeB,
            restLen = initLen,
            startLen = initLen,
            sag = 0.14,
            reeling = false,
            reelT0 = nil,
            peakSpd = 0,
            overloadT = 0,
            atMinT = 0,
            t0 = t,
        }
        T.pending = nil
        if #T.list >= CFG.tetherMaxCount then
            local old = table.remove(T.list, 1)
            if old then spawnSnapVisual(old.a.p, old.b.p, t) end
        end
        T.list[#T.list + 1] = th
        log(string.format("TETHER LOCKED: %s <-> %s len=%.1fm (active=%d)",
            th.a.kind, th.b.kind, initLen, #T.list))
    end
end

-- ---- fire / chain-retarget ----
local function fireGrapple(ped, cam, target)
    local t = now()
    if G.anchor then
        G.loose = { a = G.anchor.p, b = G.handWorld or G.pos, t = t, v = G.v }
    end
    detachIfAttached(ped)
    G.parkour = nil

    setGodMode(ped, true)
    setAntiRagdoll(ped, false)

    local px, py, pz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    G.p = { px or G.pos[1], py or G.pos[2], pz or G.pos[3] }

    local off = nil
    local vel = { 0, 0, 0 }
    if target.ent and call("ENTITY::DOES_ENTITY_EXIST", "h->b", target.ent) then
        local ox, oy, oz = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3",
            target.ent, target.p[1], target.p[2], target.p[3])
        if ox and (ox * ox + oy * oy + oz * oz) < 1600 then
            off = { ox, oy, oz }
        end
        local vx, vy, vz = call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", target.ent, -1)
        if vx then vel = { vx, vy, vz } end
        if target.kind == "vehicle" then
            call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", ped, target.ent, true)
        end
    end

    -- Take carrier control during flight -> 100% guaranteed ground & water liftoff + real 3D head-first zip pose!
    local inWater = call("ENTITY::IS_ENTITY_IN_WATER", "h->b", ped) == true
    local subLvl = inWater and (call("ENTITY::GET_ENTITY_SUBMERGED_LEVEL", "h->f32", ped) or 0) or 0
    takeCarrierControl(ped)
    if inWater and subLvl > 0.15 then
        -- Burst cleanly out of water so swimming state & water-detach never pull player back in!
        G.p[3] = G.p[3] + 0.95
    else
        local gp = ray(G.p, add(G.p, { 0, 0, -2.0 }), SOLID_FLAGS, 4)
        if gp and (G.p[3] - gp[3]) < 1.50 then
            G.p[3] = math.max(G.p[3] + 0.55, gp[3] + 1.55)
        end
    end

    local to = add(target.p, G.p, -1)
    local dir = unit(to, cam.f)
    G.v = clampSpeed(add(mul(dir, CFG.flightSpeed), vel), CFG.maxSpeed)
    if inWater and subLvl > 0.15 then
        G.v[3] = math.max(G.v[3], 8.0)
    end
    G.fwd = unit(flat(dir), unit(flat(cam.f), { 0, 1, 0 }))
    G.up = { 0, 0, 1 }
    placeCarrier()

    setFlightCamShake(true, 0.16)
    startFlightAnim(ped)

    G.anchor = {
        p = target.p,
        n = target.n,
        kind = target.kind,
        ent = target.ent,
        off = off,
        vel = vel,
        t0 = t,
        clingT0 = 0,
    }
    G.mode = "fly"
    G.ledgeSearchUntil = 0
    G.postDetachScanUntil = 0
    G.postDetachIgnoreEnt = nil
    G.swingVel = { 0, 0, 0 }
    G.flightStuckT = t
    G.flightLastPos = { G.p[1], G.p[2], G.p[3] }
    log(string.format("FIRE -> %s dist=%.1fm", target.kind, target.dist))
end

-- ---- update moving anchor ----
local function refreshAnchor()
    local a = G.anchor
    if not a or not a.ent then return true end
    if not call("ENTITY::DOES_ENTITY_EXIST", "h->b", a.ent) then return false end
    if a.off then
        local wx, wy, wz = call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3",
            a.ent, a.off[1], a.off[2], a.off[3])
        if wx then a.p = { wx, wy, wz } end
    else
        local ex, ey, ez = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", a.ent, true)
        if ex then a.p = { ex, ey, ez + 0.5 } end
    end
    local vx, vy, vz = call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", a.ent, -1)
    if vx then a.vel = clampSpeed({ vx, vy, vz }, CFG.maxSpeed) end
    return true
end

-- ---- ZERO-TELEPORT Parkour Pull + Native Game Mantle ----
local function startParkourPull(ped, ledge)
    local t = now()
    setFlightCamShake(false)
    stopFlightAnim(ped, 0.14)
    if G.anchor then
        G.loose = { a = G.anchor.p, b = G.handWorld or G.pos, t = t, v = G.v }
    end
    detachIfAttached(ped)
    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, true, false)
    setGodMode(ped, true)
    setAntiRagdoll(ped, true)

    local nf = unit(flat(ledge.n), { 0, 1, 0 })
    -- Target entry spot in GTA VI's native TASK_CLIMB sweet spot (0.42 m out, 0.56 m below lip)
    local pullPt = {
        ledge.wall[1] + nf[1] * 0.42,
        ledge.wall[2] + nf[2] * 0.42,
        ledge.top[3] - 0.56,
    }
    local faceH = math.atan2(nf[1], -nf[2])
    call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", ped, 0, 0, faceH, 2, false)

    G.anchor = nil
    G.ledgeSearchUntil = 0
    G.postDetachScanUntil = 0
    G.postDetachIgnoreEnt = nil
    G.parkour = {
        top = ledge.top,
        wall = ledge.wall,
        n = nf,
        pullPt = pullPt,
        faceH = faceH,
        t0 = t,
        climbT0 = nil,
        climbed = false,
    }
    G.mode = "parkour_pull"
    log(string.format("PARKOUR_PULL (%s) -> ledge=(%.1f, %.1f, %.1f) dist=%.1fm",
        tostring(ledge.kind or "world"), ledge.top[1], ledge.top[2], ledge.top[3], len(add(pullPt, G.pos, -1))))
end

local function stepParkourPull(dt)
    local pk = G.parkour
    local t = now()
    if not pk then G.mode = "idle"; return end

    local to = add(pk.pullPt, G.pos, -1)
    local dist = len(to)
    local age = t - pk.t0

    -- Reached arm's reach right below ledge lip -> hand off to GTA VI's native climb/mantle!
    if dist <= 0.45 or age >= 0.65 then
        call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", G.ped, 0, 0, pk.faceH, 2, false)
        call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", G.ped, -pk.n[1] * 1.6, -pk.n[2] * 1.6, 0.65)
        triggerTaskClimb(G.ped)
        call("PAD::SET_CONTROL_VALUE_NEXT_FRAME", "i32,u32,f32->", 0, CTRL_MOVE_UP_HASH, 1.0)
        call("PAD::SET_CONTROL_VALUE_NEXT_FRAME", "i32,u32,f32->", 0, CTRL_JUMP_HASH, 1.0)
        pk.climbT0 = t
        G.mode = "climb"
        log(string.format("PARKOUR_MANTLE_TRIGGERED (dist=%.2fm dz=%.2fm)", dist, pk.top[3] - G.pos[3]))
        return
    end

    -- Abort cleanly if an overhang knocked the ped far away from the ledge
    if age > 0.30 and dist > 2.40 and (pk.top[3] - G.pos[3]) > 2.20 then
        G.mode = "idle"
        G.parkour = nil
        G.safeUntil = math.max(G.safeUntil, t + CFG.safeAfterDetach)
        log(string.format("parkour_pull aborted (blocked dist=%.1fm)", dist))
        return
    end

    -- Smooth physical pull toward ledge lip (strong enough upward to beat gravity)
    local dir = unit(to, { 0, 0, 1 })
    local spd = math.clamp(dist * 9.5 + 11.0, 12.5, 24.0)
    local v = mul(dir, spd)
    if to[3] > 0.15 then
        v[3] = math.max(v[3], 6.5)
    end
    call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", G.ped, 0, 0, pk.faceH, 2, false)
    if not isEntityInAir(G.ped) then
        local step = mul(dir, math.min(spd * dt, dist))
        step[3] = math.max(step[3], 0.30)
        local np = sweep(G.pos, step)
        call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->",
            G.ped, np[1], np[2], np[3], false, false, true, -1.0)
    end
    call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", G.ped, v[1], v[2], v[3])
end

local function stepClimb()
    local pk = G.parkour
    local t = now()
    if not pk then G.mode = "idle"; return end

    local dtClimb = t - (pk.climbT0 or pk.t0)
    local climbingNow = isPedClimbing(G.ped)
    if climbingNow then pk.climbed = true end

    -- Feed Jump+Forward briefly without overriding velocity unless falling fast
    if dtClimb < 0.28 and not climbingNow then
        call("PAD::SET_CONTROL_VALUE_NEXT_FRAME", "i32,u32,f32->", 0, CTRL_MOVE_UP_HASH, 1.0)
        call("PAD::SET_CONTROL_VALUE_NEXT_FRAME", "i32,u32,f32->", 0, CTRL_JUMP_HASH, 1.0)
        if dtClimb >= 0.10 and dtClimb < 0.16 then
            triggerTaskClimb(G.ped)
        end
        local vx, vy, vz = call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", G.ped, -1)
        if vz and vz < -1.2 then
            call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", G.ped, -pk.n[1] * 1.8, -pk.n[2] * 1.8, 0.8)
        end
    end

    -- Native climb succeeded!
    if G.pos[3] >= pk.top[3] + 0.65 and dtClimb > 0.28 and not climbingNow then
        G.mode = "idle"
        G.parkour = nil
        G.safeUntil = math.max(G.safeUntil, t + CFG.safeAfterDetach)
        log("parkour_climb_done")
        return
    end

    -- If geometry refused native mantle after 0.36 s -> smooth physical arc hop onto the ledge
    if (dtClimb > 0.36 and not pk.climbed) or dtClimb > 1.55 then
        if G.pos[3] < pk.top[3] + 0.55 then
            local dz = math.max(0.2, pk.top[3] - G.pos[3])
            local hopZ = math.clamp(math.sqrt(2.0 * 9.81 * (dz + 0.85)) + 1.2, 4.8, 9.2)
            local toTop = unit(flat(add(pk.top, G.pos, -1)), mul(pk.n, -1))
            call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", G.ped, toTop[1] * 4.5, toTop[2] * 4.5, hopZ)
        end
        G.mode = "idle"
        G.parkour = nil
        G.safeUntil = math.max(G.safeUntil, t + CFG.safeAfterDetach)
        log("parkour_hop_finish")
    end
end

-- ---- active mode steps ----
local function stepFlight(dt, cam)
    local t = now()
    local a = G.anchor

    if not G.carried then
        local px, py, pz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", G.ped, true)
        if px then G.p = { px, py, pz } end
        local vx, vy, vz = call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", G.ped, -1)
        if vx then G.v = { vx, vy, vz } end
    end

    local aimPos = a.p
    if a.kind == "vehicle" then
        aimPos = add(a.p, { 0, 0, 1.25 })
        if a.ent then
            call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", G.ped, a.ent, true)
        end
    elseif a.kind == "ped" then
        aimPos = add(a.p, { 0, 0, 0.20 })
    elseif a.kind == "world" or a.kind == "object" then
        aimPos = add(a.p, a.n, CFG.wallRopeLen)
    end

    local to = add(aimPos, G.p, -1)
    local dist = len(to)
    local rawAnchorDist = len(add(a.p, G.p, -1))

    local vehSpd = (a.kind == "vehicle") and len(a.vel) or 0
    local arriveR = a.kind == "vehicle" and math.clamp(2.8 + vehSpd * 0.14, 2.8, 6.5)
        or (a.kind == "ped" and 2.0 or 0.60)

    if a.kind == "vehicle" and a.ent then
        local cx, cy, cz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", a.ent, true)
        if cx then
            local cDist = len(add({ cx, cy, cz + 1.0 }, G.p, -1))
            if cDist < dist then dist = cDist end
        end
    end

    -- Auto-parkour on buildings as soon as player reaches 0.5 m of the hooked spot!
    if (a.kind == "world" or a.kind == "object") and (dist <= 0.60 or rawAnchorDist <= 1.35) then
        setFlightCamShake(false)
        stopFlightAnim(G.ped, 0.14)
        local ledge = nil
        if a.n[3] >= 0.60 and a.p[3] >= G.p[3] - 0.15 and hasHeadroom(a.p) then
            local away = unit(flat(add(G.p, a.p, -1)), mul(unit(flat(cam.f), { 0, 1, 0 }), -1))
            ledge = { top = a.p, wall = add(a.p, away, 0.35), n = away, kind = a.kind }
        end
        if not ledge then
            ledge = detectLedgeAboveWaist(a.p, a.n, G.p[3], 4.5, SOLID_FLAGS, nil)
        end
        if not ledge then
            ledge = scanSphereParkourLedge(G.p, CFG.postDetachSphereR, nil)
        end
        if ledge then
            log("AUTO_BUILDING_PARKOUR triggered at 0.5m!")
            startParkourPull(G.ped, ledge)
            return
        end
        local inVel = { G.v[1], G.v[2], G.v[3] }
        takeCarrierControl(G.ped)
        local nf = unit(flat(a.n), { 0, 1, 0 })
        local tang = { -nf[2], nf[1], 0 }
        G.swingVel = mul(tang, math.clamp(dot(inVel, tang) * 0.45, -7.0, 7.0))
        a.clingT0 = t
        G.up = { 0, 0, 1 }
        G.mode = "wall_swing"
        log("WALL_SWING_ENTER")
        return
    end

    if dist <= arriveR then
        setFlightCamShake(false)
        stopFlightAnim(G.ped, 0.16)
        if a.kind == "ped" then
            if a.ent then applyPedBowling(G.ped, a.ent, G.v) end
            releaseControl(G.ped, "ped_bowling", { 0, 0, 0.8 }, 0.15)
            return
        elseif a.kind == "vehicle" and a.ent then
            if isMotorcycle(a.ent) then
                startMotorcycleHijack(G.ped, a.ent, a.vel)
                return
            end
            local walkable, roofH = isWalkableCar(a.ent)
            if walkable then
                takeCarrierControl(G.ped)
                local ox, oy = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3",
                    a.ent, G.p[1], G.p[2], G.p[3])
                G.rideOff = {
                    math.clamp(ox or 0, -0.90, 0.90),
                    math.clamp(oy or 0, -1.20, 1.20),
                    math.max((roofH or 0.9) + 0.96, 1.38),
                }
                a.clingT0 = t
                G.mode = "car_ride"
                G.up = { 0, 0, 1 }
                log(string.format("CAR_ROOF_RIDE roofOff=(%.2f,%.2f,%.2f)", G.rideOff[1], G.rideOff[2], G.rideOff[3]))
                return
            else
                detachIfAttached(G.ped)
                setAntiRagdoll(G.ped, true)
                call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", G.ped, true, false)
                local ox, oy, oz = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3",
                    a.ent, G.p[1], G.p[2], G.p[3])
                call("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->",
                    G.ped, a.ent, -1, ox or 0, oy or 0, (oz or 0) + 0.25, 0, 0, 0, false, false, false, false, 2)
                a.clingT0 = t
                G.mode = "hard_attach"
                log("NON_CAR_HARD_ATTACH")
                return
            end
        end
    end

    local dir = unit(to, cam.f)
    local spd = math.clamp(CFG.flightSpeed + math.max(0, dist - 15) * 0.40 + vehSpd * 0.45, 26, CFG.maxSpeed)
    local targetV = clampSpeed(add(mul(dir, spd), a.vel), CFG.maxSpeed)

    if dist > 2.5 then
        local gp = ray(G.p, add(G.p, { 0, 0, -2.0 }), SOLID_FLAGS, 4)
        if gp and (G.p[3] - gp[3]) < 1.35 then
            targetV[3] = math.max(targetV[3], 6.5)
        end
    end

    local blend = math.clamp(dt * 14, 0.25, 1.0)
    G.v = clampSpeed(add(mul(G.v, 1 - blend), targetV, blend), CFG.maxSpeed)
    local curSpd = len(G.v)

    if G.carried and car.h then
        -- Smooth swept carrier flight (never stuck on pavement) + dynamic head-first 3D grapple-zip tilt!
        local sweepFlags = (a.kind == "vehicle" or a.kind == "ped") and WORLD_OBJ_FLAGS or SOLID_FLAGS
        G.p = sweep(G.p, mul(G.v, dt), sweepFlags)
        local vDir = unit(G.v, dir)
        local flatDir = unit(flat(vDir), G.fwd)
        local tilt = clamp01((curSpd - 6.0) / 20.0) * 1.85
        local upBlend = unit(add({ 0, 0, 1 }, { vDir[1], vDir[2], math.max(vDir[3], -0.35) }, tilt), { 0, 0, 1 })
        local rotBlend = math.clamp(dt * 10, 0.15, 1.0)
        G.up = unit(add(mul(G.up, 1 - rotBlend), upBlend, rotBlend), { 0, 0, 1 })
        G.fwd = flatDir
        placeCarrier()
    else
        G.fwd = unit(flat(dir), G.fwd)
        G.up = { 0, 0, 1 }
        call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", G.ped, G.v[1], G.v[2], G.v[3])
    end

    setFlightCamShake(true, math.clamp(curSpd / 180.0, 0.10, 0.30))
    keepFlightAnim(G.ped)

    if t - a.t0 > 12.0 then
        releaseControl(G.ped, "flight_timeout", G.v)
    end
end

local function stepWallSwing(dt, cam)
    local t = now()
    local a = G.anchor
    local nf = unit(flat(a.n), { 0, 1, 0 })
    local tang = { -nf[2], nf[1], 0 }
    local screenSign = dot(cam.r, tang) >= 0 and 1 or -1
    local moveX = readMoveInput(cam)

    local rel = add(G.p, a.p, -1)
    local tangOff = dot(rel, tang)
    local normOff = dot(rel, nf)

    local tangSpd = dot(G.swingVel, tang)
    tangSpd += (moveX * screenSign * CFG.wallSwingAccel - tangOff * 7.0) * dt
    local damp = math.abs(moveX) < 0.08 and math.exp(-3.0 * dt) or math.exp(-0.5 * dt)
    tangSpd = math.clamp(tangSpd * damp, -CFG.wallMaxSwing, CFG.wallMaxSwing)
    G.swingVel = mul(tang, tangSpd)

    local normV = math.clamp((CFG.wallRopeLen - normOff) * 9.0, -7.0, 7.0)
    local arcLift = math.min(tangOff * tangOff * 0.14, 0.55)
    local desiredZ = a.p[3] - 0.45 + arcLift
    local vz = math.clamp((desiredZ - G.p[3]) * 8.0, -6.5, 6.5)

    G.v = {
        G.swingVel[1] + nf[1] * normV,
        G.swingVel[2] + nf[2] * normV,
        vz,
    }
    G.p = sweep(G.p, mul(G.v, dt))

    if isCombatDown() then
        G.fwd = unit(flat(cam.f), G.fwd)
        G.up = { 0, 0, 1 }
    else
        G.fwd = unit(mul(nf, -1), G.fwd)
        local lean = math.clamp(tangSpd / CFG.wallMaxSwing, -1, 1) * 0.30
        G.up = unit(add({ 0, 0, 1 }, tang, -lean), { 0, 0, 1 })
    end
    placeCarrier()

    if t - a.clingT0 >= CFG.maxClingSecs then
        releaseControl(G.ped, "cling_timeout", G.swingVel)
    end
end

local function stepCarRide(dt, cam)
    local a = G.anchor
    if not a or not a.ent or not call("ENTITY::DOES_ENTITY_EXIST", "h->b", a.ent) then
        releaseControl(G.ped, "vehicle_gone", a and a.vel or G.v)
        return
    end

    local mx, my, moveWorld = readMoveInput(cam)
    if math.abs(mx) > 0.08 or math.abs(my) > 0.08 then
        local wx, wy, wz = call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3",
            a.ent, G.rideOff[1], G.rideOff[2], G.rideOff[3])
        if wx then
            local nextW = add({ wx, wy, wz }, moveWorld, CFG.carWalkSpeed * dt)
            local lx, ly = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3",
                a.ent, nextW[1], nextW[2], nextW[3])
            if lx then
                G.rideOff[1] = math.clamp(lx, -0.90, 0.90)
                G.rideOff[2] = math.clamp(ly, -1.20, 1.20)
            end
        end
    end
    local rx, ry, rz = call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3",
        a.ent, G.rideOff[1], G.rideOff[2], G.rideOff[3])
    if rx then
        G.p = { rx, ry, rz }
        G.v = a.vel
        G.fwd = unit(flat(cam.f), G.fwd)
        G.up = { 0, 0, 1 }
        placeCarrier()
    end
end

-- ---- main tick ----
local lastT = nil
vise.on_tick(function()
    local t = now()
    local dt = math.clamp(lastT and (t - lastT) or (1 / 60), 1 / 240, 0.05)
    lastT = t

    local ped = playerPed()
    if not ped then return end
    G.ped = ped

    if G.pedWas and G.pedWas ~= ped then
        G.held = false; G.carried = false; G.mode = "idle"; G.anchor = nil; G.parkour = nil
        T.pending = nil; T.list = {}; T.snapped = {}
        setFlightCamShake(false)
    end
    G.pedWas = ped

    carrierTick(ped)
    preloadFlightAnim()
    stepMotorcycleHijack(ped)

    if vise.input.just_pressed("F7") then
        CFG.enabled = not CFG.enabled
        if not CFG.enabled then
            if G.mode ~= "idle" then releaseControl(ped, "disabled", G.v) end
            clearAllTethers("disabled")
        end
        log("mod " .. (CFG.enabled and "ENABLED" or "DISABLED"))
    end

    if not CFG.enabled then
        if G.godOn then
            setGodMode(ped, false)
            setAntiRagdoll(ped, false)
        end
        setFlightCamShake(false)
        HUD.aim = nil; HUD.cable = nil; HUD.tethers = {}; HUD.flightSpeed = 0
        return
    end

    local cam = readCamera()
    if not cam then return end
    HUD.cam = cam

    local px, py, pz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if px then G.pos = { px, py, pz } end

    if call("ENTITY::IS_ENTITY_DEAD", "h->b", ped) then
        if G.mode ~= "idle" then releaseControl(ped, "dead", { 0, 0, 0 }) end
        HUD.aim = nil; HUD.cable = nil; HUD.tethers = {}; HUD.flightSpeed = 0
        return
    end

    if G.mode == "idle" and call("PED::IS_PED_IN_ANY_VEHICLE", "h,i32,i32,i32->b", ped, 0, 0, 1) then
        HUD.aim = nil; HUD.cable = nil; HUD.tethers = {}; HUD.flightSpeed = 0
        return
    end

    local jumpNow = isJumpDown()
    local cancelNow = isCancelDown()
    local aimNow = isAimDown()
    local jumpEdge = jumpNow and not G.jumpWas
    local cancelEdge = cancelNow and not G.cancelWas
    local aimEdge = aimNow and not G.aimWas
    local cancelReleased = (not cancelNow) and G.cancelWas
    G.jumpWas = jumpNow
    G.cancelWas = cancelNow
    G.aimWas = aimNow

    if jumpEdge then G.lastJumpPress = t end
    if cancelEdge then
        if (t - G.prevCancelTapT) <= CFG.doubleTapRSecs and (not jumpNow) then
            clearAllTethers("double_tap_R")
            G.prevCancelTapT = -9
        else
            G.prevCancelTapT = t
        end
        G.lastCancelPress = t
    end

    if cancelNow then
        setGodMode(ped, true)
    elseif cancelReleased then
        G.safeUntil = math.max(G.safeUntil, t + CFG.safeAfterDetach)
    elseif G.mode == "idle" and G.godOn and t >= G.safeUntil then
        G.safeUntil = 0
        setGodMode(ped, false)
        setAntiRagdoll(ped, false)
    end

    if vise.input.just_pressed("X") then
        clearAllTethers("emergency_X")
        if G.mode ~= "idle" then
            releaseControl(ped, "emergency_X", G.v, 0.35)
        else
            detachIfAttached(ped)
            setAntiRagdoll(ped, true)
            setFlightCamShake(false)
            call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, true, false)
            call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->",
                ped, G.pos[1], G.pos[2], G.pos[3] + 0.55, false, false, true, -1.0)
            call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", ped, 0, 0, 1.5)
            if not cancelNow then
                setGodMode(ped, false)
                setAntiRagdoll(ped, false)
            end
            log("emergency_X unstuck executed")
        end
    end

    local wantFire = (
        (cancelNow and jumpEdge)
        or (jumpNow and cancelEdge and (t - G.lastJumpPress <= CFG.chordWindowSecs))
    ) and (t - G.lastFireT > CFG.chainCooldownSecs)

    local wantTether = (G.mode == "idle") and (
        (not T.pending and cancelNow and aimEdge)
        or (T.pending ~= nil and aimEdge)
    )

    G.aimTick = (G.aimTick + 1) % 2
    if cancelNow or T.pending ~= nil or wantFire or wantTether then
        if G.aimTick == 0 or wantFire or wantTether then
            G.aimPlayer, G.aimTether = probeTargets(cam)
        end
    else
        G.aimPlayer, G.aimTether = nil, nil
    end

    if wantFire then
        G.lastFireT = t
        if G.aimPlayer then
            fireGrapple(ped, cam, G.aimPlayer)
        else
            log("fire: no valid player target within " .. tostring(CFG.range) .. "m")
        end
    elseif wantTether then
        handleTetherAimPress(G.aimTether)
    elseif jumpEdge and (not cancelNow) then
        if G.mode ~= "idle" and G.mode ~= "parkour_pull" and G.mode ~= "climb" and (t - G.lastFireT > 0.20) then
            if G.ledgeSearchUntil == 0 then
                local immediateLedge = scanNearestLedgeAboveWaist(cam)
                if immediateLedge then
                    startParkourPull(ped, immediateLedge)
                else
                    G.ledgeSearchUntil = t + CFG.ledgeGraceSecs
                    log("jump -> 0.22s parkour ledge search started")
                end
            end
        elseif G.mode == "idle" and #T.list > 0 then
            local started = 0
            for _, th in ipairs(T.list) do
                if not th.reeling then
                    th.reeling = true
                    th.reelT0 = t
                    th.peakSpd = 0
                    th.atMinT = 0
                    started += 1
                end
            end
            if started > 0 then
                log("TETHER REEL-IN ACTIVATED (" .. tostring(started) .. " tether(s))")
            end
        end
    end

    stepTethers(dt)

    if G.mode ~= "idle" then
        for _, h in ipairs(CTRL_CHUTE) do
            call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, h, true)
        end
        if G.mode == "wall_swing" or G.ledgeSearchUntil > 0 then
            call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, CTRL_JUMP_HASH, true)
        end
        if clearParachute(ped) and G.carried and car.h then
            call("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->",
                ped, car.h, -1, 0, 0, 0, 0, 0, 0, false, false, false, false, 2)
        end
        setGodMode(ped, true)
        updateHand(ped)

        if G.ledgeSearchUntil > 0 then
            local ledge = scanNearestLedgeAboveWaist(cam)
            if ledge then
                startParkourPull(ped, ledge)
            elseif t >= G.ledgeSearchUntil then
                G.ledgeSearchUntil = 0
                local launchV = G.v
                local liftZ = 0.0
                if G.mode == "wall_swing" then
                    local nf = unit(flat(G.anchor.n), { 0, 1, 0 })
                    local cf = unit(flat(cam.f), nf)
                    launchV = {
                        G.swingVel[1] + cf[1] * 8.0 + nf[1] * 3.5,
                        G.swingVel[2] + cf[2] * 8.0 + nf[2] * 3.5,
                        CFG.detachBoostZ,
                    }
                elseif G.mode == "car_ride" or G.mode == "hard_attach" then
                    local bv = G.anchor and G.anchor.vel or { 0, 0, 0 }
                    local _, _, moveW = readMoveInput(cam)
                    local pushDir = len(moveW) > 0.1 and unit(flat(moveW)) or unit(flat(cam.f), { 0, 1, 0 })
                    launchV = {
                        bv[1] * 0.45 + pushDir[1] * 7.5,
                        bv[2] * 0.45 + pushDir[2] * 7.5,
                        math.max(bv[3], 0) + CFG.detachBoostZ,
                    }
                    liftZ = 0.45
                else
                    launchV = { G.v[1], G.v[2], math.max(G.v[3], 0) + CFG.detachBoostZ * 0.7 }
                end
                local jumpedOffEnt = (G.mode == "car_ride" or G.mode == "hard_attach") and G.anchor and G.anchor.ent or nil
                releaseControl(ped, "jump_after_search", launchV, liftZ)
                G.postDetachScanUntil = t + CFG.postDetachScanSecs
                G.postDetachIgnoreEnt = jumpedOffEnt
            end
        end

        if G.mode ~= "idle" then
            if G.mode == "parkour_pull" then
                stepParkourPull(dt)
            elseif G.mode == "climb" then
                stepClimb()
            elseif not refreshAnchor() then
                releaseControl(ped, "anchor_gone", G.v)
            elseif G.mode == "fly" then
                stepFlight(dt, cam)
            elseif G.mode == "wall_swing" then
                stepWallSwing(dt, cam)
            elseif G.mode == "car_ride" then
                stepCarRide(dt, cam)
            elseif G.mode == "hard_attach" then
                if G.anchor and now() - G.anchor.clingT0 >= CFG.maxClingSecs then
                    releaseControl(ped, "cling_timeout", G.anchor.vel)
                end
            end
        end

        if G.mode ~= "idle" and G.mode ~= "car_ride" and G.mode ~= "hard_attach" then
            local launchAge = G.anchor and (t - G.anchor.t0) or 9.9
            if launchAge > 1.0 and (G.mode ~= "fly" or G.v[3] <= 0.5) then
                local wet = call("ENTITY::IS_ENTITY_IN_WATER", "h->b", ped)
                    and (call("ENTITY::GET_ENTITY_SUBMERGED_LEVEL", "h->f32", ped) or 0) or 0
                if wet > 0.85 then
                    releaseControl(ped, "water", { 0, 0, 0 })
                end
            end
        end
    else
        setFlightCamShake(false)
        if G.postDetachScanUntil > 0 then
            local _, _, curVz = call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", ped, -1)
            if t >= G.postDetachScanUntil or (curVz and curVz < -4.5) then
                G.postDetachScanUntil = 0
                G.postDetachIgnoreEnt = nil
            elseif (not cancelNow) and (not isPedClimbing(ped)) then
                G.sphereTick = (G.sphereTick + 1) % 2
                if G.sphereTick == 0 then
                    local ledge = scanSphereParkourLedge(G.pos, CFG.postDetachSphereR, G.postDetachIgnoreEnt)
                    if ledge then
                        log("post-detach 3m sphere hit (" .. tostring(ledge.kind or "world") .. ")")
                        startParkourPull(ped, ledge)
                    end
                end
            end
        end
    end

    -- Prepare HUD data
    HUD.flightSpeed = (G.mode == "fly") and len(G.v) or 0

    local hudTarget = nil
    local hudInvalid = false
    local hudLabel = nil
    if T.pending ~= nil then
        hudTarget = G.aimTether
        if hudTarget then
            local valid, label = evaluateTetherPt2(hudTarget)
            hudInvalid = not valid
            hudLabel = label
        end
    elseif cancelNow then
        hudTarget = G.aimPlayer or (G.aimTether and G.aimTether.dist <= CFG.tetherRange and G.aimTether or nil)
        if hudTarget then
            hudLabel = string.format("%dm", math.floor(hudTarget.dist + 0.5))
        end
    end

    if hudTarget then
        HUD.aim = {
            p = hudTarget.p,
            n = hudTarget.n,
            kind = hudTarget.isGround and "ground" or hudTarget.kind,
            dist = hudTarget.dist,
            invalid = hudInvalid,
            label = hudLabel,
            scanning = (G.ledgeSearchUntil > 0),
        }
    else
        HUD.aim = nil
    end

    if G.anchor and (G.mode == "fly" or G.mode == "wall_swing") then
        local aPt = G.anchor.p
        local hPt = cableStart()
        local age = t - G.anchor.t0
        local k = clamp01(age / 0.08)
        local tip = add(hPt, add(aPt, hPt, -1), k)
        local whip = age < 0.28 and (1 - age / 0.28) * 0.22 or 0.0
        local sag = G.mode == "wall_swing" and 0.06 or 0.03
        HUD.cable = { a = hPt, b = tip, alpha = 1.0, anchorDot = (k >= 0.99), sag = sag, whip = whip, t = t }
    elseif G.loose then
        local k = (t - G.loose.t) / 0.25
        if k >= 1 then
            G.loose = nil
            HUD.cable = nil
        else
            local endPt = add(G.loose.a, add(G.loose.b, G.loose.a, -1), 1 - k)
            HUD.cable = { a = G.loose.b, b = endPt, alpha = 1 - k, anchorDot = false, sag = 0.25 * k, whip = 0.15, t = t }
        end
    else
        HUD.cable = nil
    end

    local tHud = {}
    if T.pending then
        local ptB = (G.aimTether and G.aimTether.p) or add(cam.p, cam.f, 12.0)
        tHud[#tHud + 1] = {
            a = T.pending.p,
            b = ptB,
            alpha = hudInvalid and 0.35 or 0.55,
            reeling = false,
            preview = true,
            invalid = hudInvalid,
            sag = 0.08,
            whip = 0,
            t = t,
        }
    end
    for _, th in ipairs(T.list) do
        tHud[#tHud + 1] = {
            a = th.a.p,
            b = th.b.p,
            alpha = 0.96,
            reeling = th.reeling,
            preview = false,
            invalid = false,
            sag = th.sag or 0.12,
            whip = th.reeling and 0.035 or 0.0,
            t = t,
        }
    end
    for _, sn in ipairs(T.snapped) do
        local k = clamp01((t - sn.t) / 0.30)
        local mid = add(sn.a, add(sn.b, sn.a, -1), 0.5)
        tHud[#tHud + 1] = { a = sn.a, b = add(mid, add(sn.a, mid, -1), k), alpha = (1 - k) * 0.85, reeling = false, preview = false, invalid = false, sag = 0.35 * k, whip = 0.22, t = t }
        tHud[#tHud + 1] = { a = sn.b, b = add(mid, add(sn.b, mid, -1), k), alpha = (1 - k) * 0.85, reeling = false, preview = false, invalid = false, sag = 0.35 * k, whip = 0.22, t = t }
    end
    HUD.tethers = tHud
end)

vise.on_unload(function()
    setFlightCamShake(false)
    local ped = playerPed()
    if ped then stopFlightAnim(ped, 0.15) end
    if ped then
        if G.mode ~= "idle" then releaseControl(ped, "unload", { 0, 0, 0 }) end
        setGodMode(ped, false)
        setAntiRagdoll(ped, false)
    end
    if car.h then
        local b = buffer.create(16)
        buffer.writestring(b, 0, car.h, 16)
        call("ENTITY::DELETE_ENTITY", "buf->", b)
        car.h = nil
    end
end)

-- ---- HUD rendering (render thread: no natives) ----
local function project(cam, p, vw, vh)
    local d = add(p, cam.p, -1)
    local z = dot(d, cam.f)
    if z < 0.05 then return nil end
    local k = (vh * 0.5) / math.tan(math.rad(cam.fov) * 0.5) / z
    return vw * 0.5 + dot(d, cam.r) * k, vh * 0.5 - dot(d, cam.u) * k, k
end

local function clipLine(cam, a, b)
    local za = dot(add(a, cam.p, -1), cam.f)
    local zb = dot(add(b, cam.p, -1), cam.f)
    if za < 0.1 and zb < 0.1 then return nil end
    if za < 0.1 then
        a = add(a, add(b, a, -1), (0.1 - za) / (zb - za))
    elseif zb < 0.1 then
        b = add(b, add(a, b, -1), (0.1 - zb) / (za - zb))
    end
    return a, b
end

-- Realistic dark tactical steel cable with catenary gravity sag + whip/vibration physics
local function drawDarkSteelCable(cable, cam, vw, vh, rCore, gCore, bCore, dotBoth)
    local a, b = clipLine(cam, cable.a, cable.b)
    if not a then return end
    local alpha = cable.alpha
    local sag = cable.sag or 0.05
    local whip = cable.whip or 0.0
    local tt = cable.t or 0
    local diff = add(b, a, -1)
    local dir = unit(diff, { 0, 1, 0 })
    local side = unit(cross(dir, math.abs(dir[3]) > 0.9 and { 1, 0, 0 } or { 0, 0, 1 }))

    local segs = 14
    local px, py, pk = project(cam, a, vw, vh)
    if not px then return end
    for i = 1, segs do
        local f = i / segs
        local pt = add(a, diff, f)
        -- Parabolic catenary gravity sag (0 at both endpoints, max at midpoint)
        local env = 4.0 * f * (1.0 - f)
        pt[3] = pt[3] - sag * env
        -- Dynamic whip / high-tension wave oscillation
        if whip > 0.001 then
            local wave = math.sin(f * math.pi * 3.0 - tt * 34.0) * whip * env
            pt = add(pt, side, wave)
        end
        local x, y, k = project(cam, pt, vw, vh)
        if not x then return end
        local w = math.clamp(((pk + k) * 0.5) * 0.017, 1.8, 10.5)
        -- Deep charcoal outer jacket + dark gunmetal steel core
        vise.ui.draw_line(px, py, x, y, 0.04, 0.05, 0.06, 0.92 * alpha, w + 2.0)
        vise.ui.draw_line(px, py, x, y, rCore or 0.24, gCore or 0.27, bCore or 0.31, 0.96 * alpha, w * 0.65)
        px, py, pk = x, y, k
    end

    local s = 3.0 * (vh / 1080)
    if cable.anchorDot or dotBoth then
        local ax, ay = project(cam, b, vw, vh)
        if ax then
            vise.ui.draw_rect(ax - s, ay - s, s * 2, s * 2, 0.16, 0.18, 0.22, 0.95 * alpha, s)
            vise.ui.draw_rect(ax - s * 0.5, ay - s * 0.5, s, s, 0.55, 0.60, 0.66, 0.95 * alpha, s * 0.5)
        end
    end
    if dotBoth then
        local ax, ay = project(cam, a, vw, vh)
        if ax then
            vise.ui.draw_rect(ax - s, ay - s, s * 2, s * 2, 0.16, 0.18, 0.22, 0.95 * alpha, s)
            vise.ui.draw_rect(ax - s * 0.5, ay - s * 0.5, s, s, 0.55, 0.60, 0.66, 0.95 * alpha, s * 0.5)
        end
    end
end

local function drawSpeedLines(spd, vw, vh)
    if spd < 26.0 then return end
    local k = clamp01((spd - 26.0) / 45.0)
    local cx, cy = vw * 0.5, vh * 0.5
    local diag = math.sqrt(cx * cx + cy * cy)
    local count = 14
    local phase = (now() * 18.0) % 1.0
    for i = 1, count do
        local ang = (i / count) * (math.pi * 2) + phase * 0.08
        local ca, sa = math.cos(ang), math.sin(ang)
        local r1 = diag * (0.72 - 0.10 * k)
        local r2 = diag * 1.02
        vise.ui.draw_line(
            cx + ca * r1, cy + sa * r1,
            cx + ca * r2, cy + sa * r2,
            0.90, 0.95, 1.0, 0.16 * k, 1.5 * (vh / 1080)
        )
    end
end

local function targetColor(kind, invalid)
    if invalid then
        return 0.62, 0.64, 0.68
    elseif kind == "vehicle" then
        return 0.98, 0.86, 0.15
    elseif kind == "ped" then
        return 0.96, 0.22, 0.22
    elseif kind == "ground" then
        return 0.45, 0.85, 1.00
    else
        return 0.15, 0.95, 0.35
    end
end

local function drawTargetRing(aim, cam, vw, vh)
    local cx, cy, ck = project(cam, aim.p, vw, vh)
    if not cx then return end
    local s = vh / 1080
    local r, g, b = targetColor(aim.kind, aim.invalid)
    local alpha = aim.scanning and 0.55 or CFG.ringAlpha

    local n = unit(aim.n, mul(cam.f, -1))
    local ref = math.abs(n[3]) > 0.92 and { 1, 0, 0 } or { 0, 0, 1 }
    local t1 = unit(cross(n, ref))
    local t2 = unit(cross(n, t1))

    local worldR = math.clamp(CFG.ringWorldRadius, 5.5 * s / math.max(ck, 1), 23.0 * s / math.max(ck, 1))
    local segs = 20
    local thick = 2.0 * s

    local prevX, prevY = nil, nil
    for i = 0, segs do
        local ang = (i / segs) * (math.pi * 2)
        local pt = add(add(aim.p, t1, math.cos(ang) * worldR), t2, math.sin(ang) * worldR)
        local sx, sy = project(cam, pt, vw, vh)
        if sx and prevX then
            vise.ui.draw_line(prevX, prevY, sx, sy, r, g, b, alpha, thick)
        end
        prevX, prevY = sx, sy
    end

    if aim.invalid then
        local xs = 5.0 * s
        vise.ui.draw_line(cx - xs, cy - xs, cx + xs, cy + xs, 0.95, 0.35, 0.35, alpha + 0.18, thick)
        vise.ui.draw_line(cx - xs, cy + xs, cx + xs, cy - xs, 0.95, 0.35, 0.35, alpha + 0.18, thick)
    else
        local dotR = 1.8 * s
        vise.ui.draw_rect(cx - dotR, cy - dotR, dotR * 2, dotR * 2, r, g, b, alpha, dotR)
    end

    if aim.label and type(vise.ui.draw_text) == "function" then
        pcall(vise.ui.draw_text, cx + 12 * s, cy - 6 * s, aim.label, r, g, b, math.min(alpha + 0.25, 0.85))
    end
end

vise.ui.on_hud(function()
    local cam = HUD.cam
    if not cam then return end
    local vw, vh = vise.ui.viewport_size()
    if vw <= 0 then return end

    if HUD.flightSpeed > 26.0 then
        drawSpeedLines(HUD.flightSpeed, vw, vh)
    end
    if HUD.cable then
        drawDarkSteelCable(HUD.cable, cam, vw, vh, 0.24, 0.27, 0.31, false)
    end
    for _, th in ipairs(HUD.tethers) do
        if th.reeling then
            drawDarkSteelCable(th, cam, vw, vh, 0.42, 0.36, 0.26, true)
        elseif th.preview then
            if th.invalid then
                drawDarkSteelCable(th, cam, vw, vh, 0.72, 0.28, 0.28, true)
            else
                drawDarkSteelCable(th, cam, vw, vh, 0.34, 0.44, 0.52, true)
            end
        else
            drawDarkSteelCable(th, cam, vw, vh, 0.24, 0.27, 0.31, true)
        end
    end
    if HUD.aim then
        drawTargetRing(HUD.aim, cam, vw, vh)
    end
end)

log("v1.1.6 ready (3m sphere parkour, 0.5m building auto-mantle, motorcycle hijack, 3D tilted client-only flight pose)")

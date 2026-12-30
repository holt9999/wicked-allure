-- ===========================================================================
-- MODULE: Host — Wicked Island / UE4SS binding (every game-facing helper lives here)
--   object helpers (valid/unwrap/idx/obj_name...), held-item reads, class resolution,
--   rotator/vector helpers, player queries, hand sockets + reach, launch_point (muzzle + aim).
--   Returned as a table; main.lua and the other modules pull the functions they need.
-- ===========================================================================
local WI = WI
local M = WI.M
local SPELL = WI.SPELL
local HANDLE_KEYS = {
  'ItemHandle_60_EFC3446F4BEB3A00026CE2A9EAC341F7',
  'ItemHandle',
}
local HAND_SOCKETS = { 'hand_r', 'hand_l' }
local CAMERA_AIM_DIST = SPELL.aimDistance
local COLLISION_MESH_SCALE = SPELL.hitMeshScale
local HAND_MUZZLE_FWD = SPELL.muzzle.handFwd
local HAND_MUZZLE_UP = SPELL.muzzle.handUp
local BODY_MUZZLE_FWD = SPELL.muzzle.bodyFwd
local BODY_MUZZLE_UP = SPELL.muzzle.bodyUp

-- ---------------------------------------------------------------------------
-- Unreal object helpers
-- ---------------------------------------------------------------------------
local function valid(o)
  if o == nil then return false end
  local ok, v = pcall(function() return o:IsValid() end)
  if not ok or not v then return false end
  local ok2, f = pcall(function() return o:HasAnyInternalFlags(0x10200000) end)
  if ok2 and f then return false end
  return true
end

local function unwrap(v)
  if type(v) ~= 'userdata' then return v end
  local ok, t = pcall(function() return v:type() end)
  if ok and (t == 'RemoteUnrealParam' or t == 'LocalUnrealParam') then
    local ok2, got = pcall(function() return v:get() end)
    if ok2 and got ~= nil then return got end
  end
  return v
end

local function idx(o, k)
  if o == nil then return nil end
  local ok, v = pcall(function() return o[k] end)
  if ok then return v end
  return nil
end

local function fname_str(fn)
  if fn == nil then return nil end
  local ok, s = pcall(function() return fn:ToString() end)
  if ok and type(s) == 'string' and s ~= '' then return s end
  return tostring(fn)
end

-- v1.52: FString / FText / Lua string -> plain Lua string (nil when unreadable). Struct string fields come back as
-- an FString userdata whose tostring is only "FString: 0x..." (v1.36 probe log) -> :ToString() gives the real text.
local function text_str(v, depth)
  if v == nil then return nil end
  depth = depth or 0
  if depth > 4 then return nil end
  local u = unwrap(v)
  if u == nil then return nil end
  local t = type(u)
  if t == 'string' then
    if u == '' or u == 'nil' or u:match('^FString: ') or u:match('^FText: ') then return nil end
    return u
  end
  if t == 'table' then
    for _, k in ipairs({ 'SourceString', 'Text', 'Name', 'String' }) do
      local sub = rawget(u, k)
      if sub ~= nil and sub ~= u then
        local s = text_str(sub, depth + 1)
        if s ~= nil then return s end
      end
    end
    for _, sub in pairs(u) do
      if sub ~= u and type(sub) ~= 'function' then
        local s = text_str(sub, depth + 1)
        if s ~= nil then return s end
      end
    end
    return nil
  end
  local ok1, s1 = pcall(function() return u:ToString() end)
  if ok1 and type(s1) == 'string' and s1 ~= '' and s1 ~= 'nil' and not s1:match('^FString: ') and not s1:match('^FText: ') then return s1 end
  local ok2, s2 = pcall(function() return u:GetString() end)
  if ok2 and type(s2) == 'string' and s2 ~= '' and s2 ~= 'nil' and not s2:match('^FString: ') then return s2 end
  local ok3, g = pcall(function() return u:get() end)
  if ok3 and g ~= nil and g ~= u then return text_str(g, depth + 1) end
  return nil
end

local function obj_name(o)
  if o == nil then return 'nil' end
  local ok, s = pcall(function() return o:GetName() end)
  if ok and type(s) == 'string' and s ~= '' then return s end
  local ok2, s2 = pcall(function() return o:GetFullName() end)
  if ok2 and type(s2) == 'string' and s2 ~= '' then return s2 end
  return tostring(o)
end

local function safe_tostring(v)
  if v == nil then return 'nil' end
  local ok, s = pcall(tostring, v)
  if ok then return s end
  return '<unprintable>'
end

local function get_comp(owner, name)
  local c = unwrap(idx(owner, name))
  if valid(c) then return c end
  return nil
end

-- ---------------------------------------------------------------------------
-- Held item: row name + whether it is actually equipped (drawn) + the item actor
-- ---------------------------------------------------------------------------
local function row_from_item_data(data)
  local d = unwrap(data)
  if d == nil then return nil end
  for _, key in ipairs(HANDLE_KEYS) do
    local h = unwrap(idx(d, key))
    if h ~= nil then
      local s = fname_str(unwrap(idx(h, 'RowName')))
      if s and s ~= '' and s ~= 'nil' then return s end
    end
  end
  return nil
end

local function read_held(player)
  local row, src = nil, nil
  local r1 = row_from_item_data(idx(player, 'UsableItem'))
  if r1 then row, src = r1, 'UsableItem' end
  local actor = unwrap(idx(player, 'UsableItemActor'))
  if not valid(actor) then actor = nil end
  if not row and actor then
    local r2 = row_from_item_data(idx(actor, 'ItemData'))
    if r2 then row, src = r2, 'UsableItemActor.ItemData' end
  end
  local okE, eq = pcall(function() return player.Equipped end)
  local equipped = (okE and eq == true)
  return row, src, equipped, actor
end

local function find_player()
  local ok, p = pcall(FindFirstOf, 'BP_Character_Player_C')
  if ok and valid(p) then return p end
  return nil
end

-- ---------------------------------------------------------------------------
-- Class resolution
-- ---------------------------------------------------------------------------
local function looks_like_class(o)
  local nm = obj_name(o)
  local cl = ''
  pcall(function() cl = obj_name(o:GetClass()) end)
  if tostring(nm):find('_C') or tostring(cl):find('Class') then return true end
  return false
end

local function resolve_class(assetPath)
  local pkg, name = assetPath:match('^(.*)/([^/]+)$')
  if not pkg then return nil end
  local candidates = {
    pkg .. '/' .. name .. '.' .. name .. '_C',
    pkg .. '/' .. name .. '.' .. name,
    assetPath,
  }
  for _, full in ipairs(candidates) do
    local ok, res = pcall(LoadAsset, full)
    if ok and res ~= nil and valid(res) and looks_like_class(res) then return full end
    local ok2, f = pcall(StaticFindObject, full)
    if ok2 and f ~= nil and valid(f) and looks_like_class(f) then return full end
  end
  return nil
end

-- reload the class with LoadAsset every time (cached asset refs can be GC'd -> dangling object crash)
local function reload_class(full)
  if full == nil then return nil end
  local ok, res = pcall(LoadAsset, full)
  if ok and res ~= nil and valid(res) then return res end
  return nil
end

-- ---------------------------------------------------------------------------
-- Vectors / rotators / player queries
-- ---------------------------------------------------------------------------
local function rot_vec(r)
  local pitch = math.rad(tonumber(idx(r, 'Pitch')) or 0)
  local yaw = math.rad(tonumber(idx(r, 'Yaw')) or 0)
  return { X = math.cos(pitch) * math.cos(yaw), Y = math.cos(pitch) * math.sin(yaw), Z = math.sin(pitch) }
end

local function call_first(obj, names)
  for _, n in ipairs(names) do
    local ok, v = pcall(function() return obj[n](obj) end)
    v = unwrap(v)
    if ok and v ~= nil then return v, n end
  end
  return nil, nil
end

local function vec_table(v)
  if v == nil then return nil end
  local x, y, z = tonumber(idx(v, 'X')), tonumber(idx(v, 'Y')), tonumber(idx(v, 'Z'))
  if x and y and z then return { X = x, Y = y, Z = z } end
  return nil
end

local function rot_table(r)
  if r == nil then return nil end
  local p, y, ro = tonumber(idx(r, 'Pitch')), tonumber(idx(r, 'Yaw')), tonumber(idx(r, 'Roll'))
  if p and y and ro then return { Pitch = p, Yaw = y, Roll = ro } end
  return nil
end

local function rot_close(r, want)
  if not r or not want then return false end
  return math.abs(r.Pitch - want.Pitch) < 0.75 and math.abs(r.Yaw - want.Yaw) < 0.75 and math.abs(r.Roll - want.Roll) < 0.75
end

local function get_player_loc(player)
  local v = call_first(player, { 'K2_GetActorLocation', 'GetActorLocation' })
  local loc = vec_table(v)
  if loc then return loc end
  local rc = unwrap(idx(player, 'RootComponent'))
  if valid(rc) then
    loc = vec_table(call_first(rc, { 'K2_GetComponentLocation', 'GetComponentLocation' }))
    if loc then return loc end
  end
  return nil
end

local function get_player_rot(player)
  local rot = rot_table(call_first(player, { 'GetControlRotation', 'GetBaseAimRotation', 'K2_GetActorRotation', 'GetActorRotation' }))
  if rot then return rot end
  local pc = call_first(player, { 'GetController' })
  if pc ~= nil and valid(pc) then
    rot = rot_table(call_first(pc, { 'GetControlRotation', 'K2_GetActorRotation' }))
    if rot then return rot end
  end
  return nil
end

-- horizontal velocity components (cm/s) of the player (CharacterMovement velocity, else actor velocity); nil if unknown
local function get_player_velocity2d(player)
  local v = nil
  local cm = unwrap(idx(player, 'CharacterMovement'))
  if valid(cm) then
    v = vec_table(unwrap(call_first(cm, { 'GetVelocity' })))
    if v == nil then v = vec_table(idx(cm, 'Velocity')) end
  end
  if v == nil then v = vec_table(unwrap(call_first(player, { 'GetVelocity' }))) end
  if v == nil then return nil end
  return v.X, v.Y
end

-- horizontal speed (cm/s) of the player
local function get_player_speed2d(player)
  local vx, vy = get_player_velocity2d(player)
  if vx == nil then return nil end
  return math.sqrt(vx * vx + vy * vy)
end

-- camera location + rotation from the PlayerCameraManager (the crosshair is the camera's centre ray)
local function get_camera_info(player)
  local pc = unwrap(call_first(player, { 'GetController' }))
  if not valid(pc) then
    local raw = unwrap(idx(player, 'Controller'))
    if valid(raw) then pc = raw end
  end
  if not valid(pc) then return nil end
  local cam = unwrap(idx(pc, 'PlayerCameraManager'))
  if not valid(cam) then cam = unwrap(call_first(pc, { 'GetPlayerCameraManager' })) end
  if not valid(cam) then return nil end
  local cl = vec_table(unwrap(call_first(cam, { 'GetCameraLocation', 'K2_GetActorLocation', 'GetActorLocation' })))
  local cr = rot_table(unwrap(call_first(cam, { 'GetCameraRotation', 'K2_GetActorRotation', 'GetActorRotation' })))
  if not (cl and cr) then
    for _, cn in ipairs({ 'CameraCachePrivate', 'CameraCache' }) do
      local pov = idx(idx(cam, cn), 'POV')
      if pov ~= nil then
        cl = cl or vec_table(idx(pov, 'Location'))
        cr = cr or rot_table(idx(pov, 'Rotation'))
      end
    end
  end
  if cl and cr then return cl, cr end
  return nil
end

-- ---------------------------------------------------------------------------
-- Hand sockets on the character mesh (player.Mesh = CharacterMesh0): hand_r / hand_l
-- ---------------------------------------------------------------------------
local function read_hand_sockets(player)
  local out = {}
  local comp = unwrap(idx(player, 'Mesh'))
  if not valid(comp) then comp = get_comp(player, 'CharacterMesh0') end
  if not valid(comp) then return out end
  for _, n in ipairs(HAND_SOCKETS) do
    local okE, ex = pcall(function() return comp:DoesSocketExist(FName(n)) end)
    if okE and ex == true then
      local okL, sl = pcall(function() return comp:GetSocketLocation(FName(n)) end)
      local t = okL and vec_table(unwrap(sl)) or nil
      if t then out[#out + 1] = { name = n, loc = t } end
    end
  end
  return out
end

-- forward reach (cm along the aim from the body centre) of a hand socket
local function hand_reach(player, sock)
  local loc = get_player_loc(player)
  local ctrl = get_player_rot(player)
  if loc == nil or ctrl == nil then return nil end
  local comp = unwrap(idx(player, 'Mesh'))
  if not valid(comp) then comp = get_comp(player, 'CharacterMesh0') end
  if not valid(comp) then return nil end
  local okE, ex = pcall(function() return comp:DoesSocketExist(FName(sock)) end)
  if not (okE and ex == true) then return nil end
  local okL, sl = pcall(function() return comp:GetSocketLocation(FName(sock)) end)
  local t = okL and vec_table(unwrap(sl)) or nil
  if t == nil then return nil end
  local f = rot_vec(ctrl)
  return (t.X - loc.X) * f.X + (t.Y - loc.Y) * f.Y + (t.Z - loc.Z) * f.Z
end

-- ---------------------------------------------------------------------------
-- Muzzle + aim: the forward-most hand socket (the outstretched casting hand) a few cm ahead along the
-- aim; the aim is from that point toward the camera-ray point CAMERA_AIM_DIST away (the crosshair).
-- Falls back to the body centre if the hand sockets can't be read.
-- ---------------------------------------------------------------------------
local trace_camera_aim -- forward declaration (defined below)

local function launch_point(player, loc, ctrl, fwd)
  local base, handName = nil, nil
  local hands = read_hand_sockets(player)
  if #hands > 0 then
    for _, h in ipairs(hands) do
      h.fwd = (h.loc.X - loc.X) * fwd.X + (h.loc.Y - loc.Y) * fwd.Y + (h.loc.Z - loc.Z) * fwd.Z
    end
    local chosen = hands[1]
    for _, h in ipairs(hands) do if h.fwd > chosen.fwd then chosen = h end end
    base, handName = chosen.loc, chosen.name
  end
  local fromHand = base ~= nil
  if not fromHand then base = loc end
  local dir = fwd
  local aimSrc = 'fwd'
  local camLoc, camRot = get_camera_info(player)
  if camLoc ~= nil then
    local cd = rot_vec(camRot)
    local tx, ty, tz = nil, nil, nil
    -- v0.32 (Q3 aim trace): aim at what the crosshair is actually on (first camera-ray hit, up to 100 m)
    -- instead of a fixed 25 m point -> no lateral parallax when the casting hand is far off-axis (e.g. rolling
    -- left while firing: the hand socket sits ~0.5 m left of the camera ray and the old fixed aim point made
    -- close-range bolts land slightly off). Falls back to the fixed 25 m point when there is no hit.
    if trace_camera_aim ~= nil then
      local tp, thit = trace_camera_aim(player, 10000.0)
      if tp ~= nil and thit then
        local td = math.sqrt((tp.X - camLoc.X) ^ 2 + (tp.Y - camLoc.Y) ^ 2 + (tp.Z - camLoc.Z) ^ 2)
        if td > 100.0 then -- ignore hits on geometry right at the camera (camera clipping a wall)
          tx, ty, tz = tp.X, tp.Y, tp.Z
          aimSrc = string.format('trace %.1fm', td / 100.0)
        end
      end
    end
    if tx == nil then
      tx, ty, tz = camLoc.X + cd.X * CAMERA_AIM_DIST, camLoc.Y + cd.Y * CAMERA_AIM_DIST, camLoc.Z + cd.Z * CAMERA_AIM_DIST
      aimSrc = string.format('fixed %.0fm', CAMERA_AIM_DIST / 100.0)
    end
    local dx, dy, dz = tx - base.X, ty - base.Y, tz - base.Z
    local l = math.sqrt(dx * dx + dy * dy + dz * dz)
    if l > 1.0 then dir = { X = dx / l, Y = dy / l, Z = dz / l } end
  end
  local fwdLen = fromHand and HAND_MUZZLE_FWD or BODY_MUZZLE_FWD
  local upLen = fromHand and HAND_MUZZLE_UP or BODY_MUZZLE_UP
  local muzzle = { X = base.X + dir.X * fwdLen, Y = base.Y + dir.Y * fwdLen, Z = base.Z + dir.Z * fwdLen + upLen }
  -- keep the spawn centre clear of the ground (hitbox radius 0.25x + margin, measured from the body centre)
  local clearZ = loc.Z + (((M.fireRadius or 50.1) * COLLISION_MESH_SCALE) + 12.0)
  if muzzle.Z < clearZ then muzzle.Z = clearZ end
  local aimedRot = {
    Pitch = math.deg(math.atan(dir.Z, math.sqrt(dir.X * dir.X + dir.Y * dir.Y))),
    Yaw = math.deg(math.atan(dir.Y, dir.X)),
    Roll = 0.0,
  }
  return muzzle, aimedRot, dir, base, handName, aimSrc
end
-- ---------------------------------------------------------------------------
-- Camera-ray aim target: line trace from the camera along the view ray (first blocking hit) so the
-- aim point is what the crosshair is actually on; falls back to the fixed CAMERA_AIM_DIST point when
-- the trace is unavailable or misses (UEHelpers + KismetSystemLibrary:LineTraceSingle; reference:
-- built-in LineTraceMod). Returns target {X,Y,Z}, hit(boolean), camDir {X,Y,Z}.
-- ---------------------------------------------------------------------------
trace_camera_aim = function(player, maxDist)
  local camLoc, camRot = get_camera_info(player)
  if camLoc == nil then return nil end
  local d = rot_vec(camRot)
  local dist = maxDist or CAMERA_AIM_DIST
  local endp = { X = camLoc.X + d.X * dist, Y = camLoc.Y + d.Y * dist, Z = camLoc.Z + d.Z * dist }
  local hitLoc = nil
  local okU, UEHelpers = pcall(require, 'UEHelpers')
  if okU and type(UEHelpers) == 'table' then
    local okK, ksl = pcall(function() return UEHelpers.GetKismetSystemLibrary() end)
    if okK and valid(ksl) then
      local hit = {}
      local okT, wasHit = pcall(function()
        return ksl:LineTraceSingle(player, camLoc, endp, 0, false, {}, 0, hit, true,
          { R = 0, G = 0, B = 0, A = 0 }, { R = 0, G = 0, B = 0, A = 0 }, 0.0)
      end)
      if okT and wasHit then
        local loc = vec_table(idx(hit, 'Location')) or vec_table(idx(hit, 'ImpactPoint'))
        if loc then hitLoc = loc end
      end
    end
  end
  return hitLoc or endp, hitLoc ~= nil, d
end

local FLOAT_CLASS_PATH = '/Game/EasySurvivalRPG/Blueprints/Misc/Other/BP_FloatingText.BP_FloatingText_C'

-- v1.32: robust class lookup (v1.31's reload_class(LoadAsset) failed from the 2nd call on: "class not
-- resolvable"): try the cached class object, cached path, the known full class path - StaticFindObject
-- first, then LoadAsset - then a fresh resolve_class.
local function float_class()
  local M = WI.M
  if M.hintClassObj ~= nil and valid(M.hintClassObj) then return M.hintClassObj end
  local paths = {}
  if M.hintClassPath ~= nil then paths[#paths + 1] = M.hintClassPath end
  paths[#paths + 1] = FLOAT_CLASS_PATH
  local function try(full)
    local ok1, f = pcall(StaticFindObject, full)
    if ok1 and f ~= nil and valid(f) then M.hintClassObj = f; M.hintClassPath = full; return f end
    local ok2, res = pcall(LoadAsset, full)
    if ok2 and res ~= nil and valid(res) then M.hintClassObj = res; M.hintClassPath = full; return res end
    return nil
  end
  for _, full in ipairs(paths) do
    local c = try(full)
    if c ~= nil then return c end
  end
  local p = resolve_class('/Game/EasySurvivalRPG/Blueprints/Misc/Other/BP_FloatingText')
  if p ~= nil then
    local c = try(p)
    if c ~= nil then return c end
  end
  return nil
end

-- brief floating text near the player (v1.31): the game's own floating-text actor BP_FloatingText_C (the same
-- class that shows floating damage numbers above targets). v1.30 HUD AddEventMessage called OK but showed
-- nothing; v1.29 PrintString is compiled out in this Shipping build. Placed ~110 cm above the player (head).
local function hint(player, text, seconds, key)
  if not valid(player) then return false end
  local M = WI.M
  local ok, err = pcall(function()
    local loc = get_player_loc(player)
    if loc == nil then error('no player location') end
    local okw, world = pcall(function() return player:GetWorld() end)
    world = unwrap(world)
    if not (okw and valid(world)) then error('no world') end
    local cls = float_class()
    if cls == nil then error('BP_FloatingText class not resolvable (StaticFindObject + LoadAsset + resolve_class all failed)') end
    local pos = { X = loc.X, Y = loc.Y, Z = loc.Z + 110.0 }
    local okS, actor = pcall(function() return world:SpawnActor(cls, pos, { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }) end)
    actor = okS and unwrap(actor) or nil
    if not valid(actor) then error('SpawnActor failed: ' .. tostring(actor)) end
    local fn = actor['Spawn From Pool']
    if fn == nil then error('no Spawn From Pool function') end
    fn(actor, FText(tostring(text)), { R = 1.0, G = 0.85, B = 0.45, A = 1.0 }, 0, seconds or 2.5)
  end)
  if ok then
    if not M.hintOkLogged then
      M.hintOkLogged = true
      WI.log('hint: OK via BP_FloatingText - "' .. tostring(text) .. '"')
    end
  else
    M.hintErrLogged = M.hintErrLogged or {}
    if not M.hintErrLogged[text] then
      M.hintErrLogged[text] = true
      WI.log('hint failed for "' .. tostring(text) .. '": ' .. tostring(err))
    end
  end
  return ok
end

-- the game's HUD widget (UI_HUD_C) — for HUD-side tricks (v1.41: spellbook probe reaches WG_Library/WG_Book)
local function get_hud(player)
  if not valid(player) then return nil end
  local pc = unwrap(call_first(player, { 'GetController' }))
  if not valid(pc) then pc = unwrap(idx(player, 'Controller')) end
  if valid(pc) then
    for _, k in ipairs({ 'HUDWdigetReference', 'HUD Widget Ref' }) do
      local h = unwrap(idx(pc, k))
      if valid(h) then return h end
    end
  end
  local ok, h = pcall(FindFirstOf, 'UI_HUD_C')
  h = ok and unwrap(h) or nil
  if valid(h) then return h end
  return nil
end

return {
  valid = valid, unwrap = unwrap, idx = idx, fname_str = fname_str, text_str = text_str, obj_name = obj_name,
  hint = hint, get_hud = get_hud,
  safe_tostring = safe_tostring, get_comp = get_comp,
  row_from_item_data = row_from_item_data, read_held = read_held, find_player = find_player,
  looks_like_class = looks_like_class, resolve_class = resolve_class, reload_class = reload_class,
  rot_vec = rot_vec, call_first = call_first, vec_table = vec_table, rot_table = rot_table, rot_close = rot_close,
  get_player_loc = get_player_loc, get_player_rot = get_player_rot, get_player_speed2d = get_player_speed2d,
  get_player_velocity2d = get_player_velocity2d,
  get_camera_info = get_camera_info, read_hand_sockets = read_hand_sockets, hand_reach = hand_reach,
  launch_point = launch_point, trace_camera_aim = trace_camera_aim,
}

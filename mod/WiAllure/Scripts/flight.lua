-- ===========================================================================
-- MODULE: Flight (release v0.15) — the Flight spell: short self-flight via CharacterMovement MOVE_Flying
--   Probe-verified (2026-12-28): SetMovementMode(5) sticks; WASD moves horizontally; staff locomotion anims stay.
--   Controls (mirroring the dragon mount's scheme): hold W + look up/down = climb/dive (pitch steering),
--   SPACE = climb (IA_PlayerJump events, 0.6 s climb window per press), LEFT ALT (held) = descend,
--   cast again = land. Horizontal drift fixed: BrakingDecelerationFlying raised while flying (restored after).
--   v0.15: if flight ends in mid-air, do NOT drop/fall-damage — auto-descend (Flying mode, 450 cm/s down, no
--   horizontal drift) until just above the ground, then switch to Walking + StopMovementImmediately.
--   Cast: ON -> SetMovementMode(5,0) + MaxFlySpeed; expires after spell.durationSec; cooldown starts at touchdown.
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx = Host.valid, Host.unwrap, Host.idx
local get_player_loc = Host.get_player_loc
local Flight = {}
local S = {
  active = false, landing = false, landWhy = nil,
  expireAt = 0, cdUntilTick = 0, denyLogTick = -100, modeChanged = false,
  dur = 30.0, cd = 10.0, flySpeed = 1000.0,
  climbUntilTick = -1, hooks = false, lastLogTick = -100,
  savedBrake = nil, savedAccel = nil,
}
local DESCEND_SPEED = -450.0
local AUTO_LAND_ALT_SPEED = -500.0
local LAND_HEIGHT = 115.0 -- capsule half height + small margin (cm above ground)

-- v0.18 (user visual experiment): while flying, play the dragon-rider idle montage on the character; while
-- sprinting (LeftShift) stop it so the normal staff locomotion shows; on landing stop it. Asset paths from
-- _Game/Animations/Riding (A_Rider_Idle_Dragon_Montage, 5.33 s). Uses the character's own
-- `Play Animation Montage(Montage)` function; stop via AnimInstance:Montage_Stop.
local DEFAULT_POSE_MONTAGE = '/Game/_Game/Animations/Idle/Female_Idle_Base1_Montage.Female_Idle_Base1_Montage'
local FALLBACK_POSE_MONTAGE = '/Game/_Game/Animations/Riding/A_Rider_Idle_Dragon_Montage.A_Rider_Idle_Dragon_Montage'
local RIDER_SEQ = '/Game/_Game/Animations/Riding/A_Rider_Idle_Dragon.A_Rider_Idle_Dragon'
local rider = { playing = false, mode = nil, warned = false, lastSprintTick = -100 }
local RIDER_STOP_BLEND = 0.35 -- s blend-out when sprinting starts (rider pose -> staff locomotion)
local RIDER_REPLAY_HOLD = 2   -- ticks (0.2 s) after sprint release before re-entering the rider pose

local function get_mesh(player)
  local m = unwrap(idx(player, 'Mesh'))
  if valid(m) then return m end
  return nil
end

local function play_rider_anim(player, why)
  if rider.playing then return end
  if S.poseMontage == nil or S.poseMontage == false then return end -- v0.21: no pose overlay -> normal staff locomotion
  local mesh = get_mesh(player)
  if mesh == nil then return end
  local candidates = {}
  candidates[#candidates + 1] = S.poseMontage
  local played, how, used = false, nil, nil
  for _, path in ipairs(candidates) do
    local okL, mont = pcall(LoadAsset, path)
    if okL and mont ~= nil then
      local okP, err = pcall(function() player['Play Animation Montage'](player, mont) end)
      if okP then played, used = true, path:match('([^/%.]+)%.[^/%.]+$') or path; how = 'montage ' .. tostring(used); rider.mode = 'montage' end
      if played then break end
      how = 'montage err ' .. tostring(err)
    end
  end
  if not played then
    local okS, seq = pcall(LoadAsset, RIDER_SEQ)
    if okS and seq ~= nil then
      played = pcall(function() mesh:PlayAnimation(seq, true) end)
      how = played and 'PlayAnimation(seq A_Rider_Idle_Dragon)' or ('PlayAnimation err ' .. tostring(how))
      if played then rider.mode = 'single' end
    end
  end
  rider.playing = played
  log(string.format('flight: flight anim play (%s) ok=%s %s', tostring(why), tostring(played), tostring(how or '')))
end

local function stop_rider_anim(player, why)
  if not rider.playing then return end
  rider.playing = false
  local mesh = get_mesh(player)
  if mesh == nil then return end
  local ok, err = pcall(function()
    local anim = mesh:GetAnimInstance()
    if anim == nil then error('no anim instance') end
    anim:Montage_Stop(RIDER_STOP_BLEND, nil)
  end)
  if not ok then ok = pcall(function() mesh:StopAnimMontage() end) end
  if not ok then ok = pcall(function() mesh:Stop() end) end
  log(string.format('flight: flight anim stop (%s) ok=%s err=%s', tostring(why), tostring(ok), tostring(err)))
end

local function norm_pitch(p)
  p = tonumber(p) or 0.0
  return ((p + 180.0) % 360.0) - 180.0 -- control rotation can arrive as e.g. 341 (= -19)
end

local function get_cm(player)
  local cm = unwrap(idx(player, 'CharacterMovement'))
  if valid(cm) then return cm end
  return nil
end

local function read_mode(cm)
  return tonumber(unwrap(idx(cm, 'MovementMode')))
end

local function set_mode(cm, mode)
  local ok, err = pcall(function() cm:SetMovementMode(mode, 0) end)
  if not ok then ok, err = pcall(function() cm:SetMovementMode(mode) end) end
  return ok, err
end

local function stop_movement(cm)
  local ok = pcall(function() cm:StopMovementImmediately() end)
  if not ok then ok = pcall(function() cm.Velocity = { X = 0.0, Y = 0.0, Z = 0.0 } end) end
  return ok
end

-- v0.16: the character's current EFFECTIVE walking speed (includes whatever bonuses the game applies):
-- CharacterMovement.MaxWalkSpeed property (stays readable in Flying mode) / GetMaxSpeed() while walking.
local function read_walk_speed(cm)
  local ws = nil
  pcall(function() ws = tonumber(unwrap(idx(cm, 'MaxWalkSpeed'))) end)
  if ws == nil or ws <= 0 then
    pcall(function() ws = tonumber(unwrap(cm:GetMaxSpeed())) end)
  end
  if ws == nil or ws <= 0 then return nil end
  return ws
end

local function read_vel(player)
  local vx, vy, vz = 0.0, 0.0, 0.0
  pcall(function()
    local v = unwrap(player:GetVelocity())
    vx = tonumber(idx(v, 'X')) or 0.0
    vy = tonumber(idx(v, 'Y')) or 0.0
    vz = tonumber(idx(v, 'Z')) or 0.0
  end)
  return vx, vy, vz
end

local function say(player, text, secs)
  pcall(function() Host.hint(player, text, secs or 2.5) end)
end

-- height of the player above the ground below (line trace straight down); nil if no trace available/hit
local function ground_below(player)
  local loc = get_player_loc(player)
  if loc == nil then return nil end
  local okU, UEHelpers = pcall(require, 'UEHelpers')
  if not (okU and type(UEHelpers) == 'table') then return nil end
  local okK, ksl = pcall(function() return UEHelpers.GetKismetSystemLibrary() end)
  if not (okK and valid(ksl)) then return nil end
  local hit = {}
  local startp = { X = loc.X, Y = loc.Y, Z = loc.Z }
  local endp = { X = loc.X, Y = loc.Y, Z = loc.Z - 3000.0 }
  local okT, wasHit = pcall(function()
    return ksl:LineTraceSingle(player, startp, endp, 0, false, {}, 0, hit, true,
      { R = 0, G = 0, B = 0, A = 0 }, { R = 0, G = 0, B = 0, A = 0 }, 0.0)
  end)
  if okT and wasHit then
    local hl = unwrap(idx(hit, 'Location')) or unwrap(idx(hit, 'ImpactPoint'))
    local hz = hl and tonumber(idx(hl, 'Z'))
    if hz then return loc.Z - hz end
  end
  return nil
end

-- is a key currently held? (APlayerController:IsInputKeyDown(FKey))
local function key_down(player, keyname)
  local pc = unwrap(Host.call_first(player, { 'GetController' }))
  if not valid(pc) then pc = unwrap(idx(player, 'Controller')) end
  if not valid(pc) then return false end
  local ok, v = pcall(function() return pc:IsInputKeyDown({ KeyName = FName(keyname) }) end)
  if ok and v == true then return true end
  return false
end

-- ---------- Space climb: hooks the player's own IA_PlayerJump input events ----------
local JUMP_EVENTS = {
  '/Game/EasySurvivalRPG/Blueprints/Characters/Base/BP_Character_Player.BP_Character_Player_C:InpActEvt_IA_PlayerJump_K2Node_EnhancedInputActionEvent_23',
  '/Game/EasySurvivalRPG/Blueprints/Characters/Base/BP_Character_Player.BP_Character_Player_C:InpActEvt_IA_PlayerJump_K2Node_EnhancedInputActionEvent_24',
}
local function on_jump_input(tag)
  local ok, err = pcall(function()
    if not S.active then return end
    S.climbUntilTick = (M.ticks or 0) + 6
    if (M.ticks or 0) >= (S.climbLogTick or -100) + 10 then
      S.climbLogTick = M.ticks or 0
      log('flight: space climb (' .. tostring(tag) .. ')')
    end
  end)
  if not ok then log('flight: jump hook err ' .. tostring(err)) end
end

local function install_hooks()
  if S.hooks then return end
  S.hooks = true
  for i, path in ipairs(JUMP_EVENTS) do
    local ok = pcall(RegisterHook, path, function() on_jump_input('jump' .. i) end)
    log('flight: jump-input hook ' .. i .. ' registered=' .. tostring(ok))
  end
end

-- flight movement params: brake hard when no input (no drift), snappier acceleration; restored at touchdown
local function apply_fly_params(cm)
  if S.savedBrake == nil then S.savedBrake = tonumber(unwrap(idx(cm, 'BrakingDecelerationFlying'))) end
  if S.savedAccel == nil then S.savedAccel = tonumber(unwrap(idx(cm, 'MaxAcceleration'))) end
  pcall(function() cm.BrakingDecelerationFlying = 1500.0 end)
  pcall(function() cm.MaxAcceleration = 1600.0 end)
end

local function restore_fly_params(cm)
  if cm == nil then return end
  if S.savedBrake ~= nil then pcall(function() cm.BrakingDecelerationFlying = S.savedBrake end) end
  if S.savedAccel ~= nil then pcall(function() cm.MaxAcceleration = S.savedAccel end) end
  if S.savedFlySpeed ~= nil then pcall(function() cm.MaxFlySpeed = S.savedFlySpeed end) end
  S.savedBrake, S.savedAccel, S.savedFlySpeed = nil, nil, nil
end

-- final touchdown: switch back to Walking, stop all movement, restore params, start the cooldown
local function finish_land(player, why)
  local cm = player and valid(player) and get_cm(player) or nil
  local okStop = false
  if cm then
    set_mode(cm, 1)
    okStop = stop_movement(cm)
    restore_fly_params(cm)
  end
  S.landing = false
  S.active = false
  stop_rider_anim(player, 'landed')
  S.cdUntilTick = (M.ticks or 0) + math.floor(S.cd * 10)
  log(string.format('flight: OFF (%s) landed okStop=%s | cooldown %.0fs', tostring(why), tostring(okStop), S.cd))
  if valid(player) then say(player, 'Flight ended (' .. tostring(why) .. ')', 2.5) end
end

-- request to end the flight: gently auto-descend if in the air (no fall damage), else land now
local function end_flight(player, why)
  if not S.active and not S.landing then return end
  S.active = false
  S.landing = true
  S.landWhy = why
  local dist = ground_below(player)
  log(string.format('flight: ending (%s) - %s', tostring(why),
    dist and string.format('height above ground %.0f cm -> auto-descend', dist) or 'ground height unknown -> auto-descend'))
  if valid(player) then say(player, 'Flight ending - descending', 2.0) end
  if dist ~= nil and dist <= LAND_HEIGHT then
    S.landing = false
    finish_land(player, why)
  end
end

function Flight.cast(spell, row)
  local player = M.player
  if not valid(player) then log('flight: no player'); return end
  local cm = get_cm(player)
  if cm == nil then log('flight: CharacterMovement not found'); return end
  local duration = tonumber(spell and spell.durationSec) or 30.0
  local cooldown = tonumber(spell and spell.cooldownSec) or 10.0
  local flySpeed = tonumber(spell and spell.flySpeed) or 1000.0
  local matchMove = not (spell and spell.matchMoveSpeed == false)
  S.speedMult = tonumber(spell and spell.speedMult) or 1.0
  S.sprintMult = tonumber(spell and spell.sprintMult) or 1.6
  S.poseMontage = spell and spell.poseMontage or false -- v0.21: false/nil = no pose overlay (normal staff locomotion)
  local walkSpeed = read_walk_speed(cm)
  if matchMove and walkSpeed ~= nil then
    flySpeed = walkSpeed * S.speedMult
  end
  S.walkSpeed = walkSpeed
  S.matchMove = matchMove
  S.dur, S.cd, S.flySpeed = duration, cooldown, flySpeed
  if S.landing then
    say(player, 'Flight: descending…', 1.5)
    return
  end
  if S.active then
    end_flight(player, 'cast again')
    return
  end
  local nowTick = M.ticks or 0
  if nowTick < S.cdUntilTick then
    if nowTick >= S.denyLogTick + 10 then
      S.denyLogTick = nowTick
      local left = math.ceil((S.cdUntilTick - nowTick) / 10)
      log(string.format('flight: cooldown (%.0fs left)', left))
      say(player, string.format('Flight: cooling down (%ds)', left), 1.5)
    end
    return
  end
  if S.savedFlySpeed == nil then S.savedFlySpeed = tonumber(unwrap(idx(cm, 'MaxFlySpeed'))) end
  local ok, err = set_mode(cm, 5)
  pcall(function() cm.MaxFlySpeed = flySpeed end)
  apply_fly_params(cm)
  S.active = true
  S.landing = false
  S.expireAt = os.time() + math.floor(duration + 0.5)
  S.modeChanged = false
  S.lastLogTick = -100
  rider.playing = false
  rider.lastSprintTick = -100
  local ctrlKey = key_down(player, 'LeftControl')
  log(string.format('cast: %s -> Flight (%.0fs, flySpeed=%.0f%s) SetMovementMode(5) ok=%s err=%s | mode now=%s | key probe LeftControl=%s',
    tostring(row or 'flight'), duration, flySpeed,
    walkSpeed and string.format(' = walkSpeed %.0f x %.2f (sprint x %.2f)', walkSpeed, S.speedMult, S.sprintMult) or ' (walk speed unknown - fallback)',
    tostring(ok), tostring(err), tostring(read_mode(cm)), tostring(ctrlKey)))
  say(player, 'FLIGHT ON - W + look up/down, SPACE climb, CTRL descend, SHIFT sprint, cast again to land', 4.0)
  if WI.Events and WI.Events.emit then WI.Events.emit('cast', { spellId = 'flight', row = row }) end
end

-- 10 Hz from main tick: expiry, mode-change check, 1/s status log
function Flight.tick()
  if M.player and valid(M.player) then install_hooks() end
  if not S.active then return end
  local player = M.player
  if not valid(player) then S.active = false; return end
  local cm = get_cm(player)
  if cm == nil then S.active = false; return end
  local mode = read_mode(cm)
  if mode ~= nil and mode ~= 5 and not S.modeChanged then
    S.modeChanged = true
    end_flight(player, 'movement mode changed to ' .. tostring(mode))
    return
  end
  if os.time() >= S.expireAt then
    end_flight(player, 'expired')
    return
  end
  local nowTick = M.ticks or 0
  if nowTick >= S.lastLogTick + 10 then
    S.lastLogTick = nowTick
    -- v0.16/0.17: re-sync MaxFlySpeed with the current walking speed (gear/buff changes while flying);
    -- v0.17: holding LeftShift (IA_PlayerSprint) multiplies fly speed by sprintMult
    local ws = read_walk_speed(cm)
    local sprinting = key_down(player, 'LeftShift')
    -- v0.18/0.19: dragon-rider idle pose while flying; sprinting blends out to the normal staff locomotion
    -- (running pose = "flying fast"); after releasing sprint wait RIDER_REPLAY_HOLD ticks, then blend back in
    if sprinting then
      rider.lastSprintTick = nowTick
      stop_rider_anim(player, 'sprint')
    elseif nowTick - (rider.lastSprintTick or -100) >= RIDER_REPLAY_HOLD then
      play_rider_anim(player, 'flying')
    end
    if S.matchMove and ws ~= nil then
      S.walkSpeed = ws
      S.flySpeed = ws * S.speedMult * (sprinting and (S.sprintMult or 1.6) or 1.0)
      pcall(function() cm.MaxFlySpeed = S.flySpeed end)
    end
    local vx, vy, vz = read_vel(player)
    local ctrl = Host.get_player_rot(player)
    local pitch = norm_pitch(ctrl and ctrl.Pitch)
    local climb = nowTick <= S.climbUntilTick
    local desc = key_down(player, 'LeftControl')
    log(string.format('flight: pitch=%.0f speed=%.0f vz=%.0f climb=%s ctrl=%s sprint=%s walk=%.0f flySpeed=%.0f',
      pitch, math.sqrt(vx * vx + vy * vy), vz, tostring(climb), tostring(desc), tostring(sprinting), S.walkSpeed or 0, S.flySpeed))
  end
end

-- 16 ms loop from main.lua: vertical steering (pitch / Space / Alt), auto-descent landing, hover hover-fix
function Flight.loop()
  if not (S.active or S.landing) then return end
  local player = M.player
  if not valid(player) then return end
  local cm = get_cm(player)
  if cm == nil then return end
  local mode = read_mode(cm)
  if mode ~= nil and mode ~= 5 then return end
  local vx, vy, vz = read_vel(player)
  if S.landing then
    -- auto-descent: kill horizontal drift, sink at DESCEND_SPEED until just above the ground, then land
    local dist = ground_below(player)
    if dist ~= nil and dist <= LAND_HEIGHT then
      finish_land(player, S.landWhy or 'landing')
      return
    end
    local nvx, nvy = vx * 0.5, vy * 0.5
    local nvz = vz + (DESCEND_SPEED - vz) * 0.5
    pcall(function() cm.Velocity = { X = nvx, Y = nvy, Z = nvz } end)
    return
  end
  local hs = math.sqrt(vx * vx + vy * vy)
  local ctrl = Host.get_player_rot(player)
  local pitch = norm_pitch(ctrl and ctrl.Pitch)
  if pitch > 60.0 then pitch = 60.0 elseif pitch < -60.0 then pitch = -60.0 end
  local targetVz = 0.0
  if hs > 40.0 then targetVz = hs * math.tan(math.rad(pitch)) end
  -- Space (jump input events) = climb even while hovering
  -- v1.29 (post-2026-12-29-update: the IA_PlayerJump function hooks no longer register -> "flight: jump-input hook
  -- registered=false" -> Space did nothing): poll the SpaceBar key directly as a fallback
  if key_down(player, 'SpaceBar') then S.climbUntilTick = (M.ticks or 0) + 1 end
  if (M.ticks or 0) <= S.climbUntilTick then targetVz = math.max(targetVz, 600.0) end
  -- v0.17: LeftControl held = descend (LeftAlt is IA_PlayerDodge on foot -> conflicted with the dodge/roll input)
  if key_down(player, 'LeftControl') then targetVz = math.min(targetVz, AUTO_LAND_ALT_SPEED) end
  local maxVz = 900.0
  if targetVz > maxVz then targetVz = maxVz elseif targetVz < -maxVz then targetVz = -maxVz end
  local newVz = vz + (targetVz - vz) * 0.35
  if math.abs(newVz - vz) > 1.0 then
    pcall(function() cm.Velocity = { X = vx, Y = vy, Z = newVz } end)
  end
end

return Flight

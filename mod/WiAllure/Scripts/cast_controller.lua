-- ===========================================================================
-- MODULE: CastController (release v0.43 - v0.42 freeze reverted; aim-turn stationary only) — ANIMATION-GATED cast (hand-reach gate, same as the lab) and the
--   projectile spells are BURST-FIRE (registry spell.burst: one cast = N bolts at small intervals).
--   v0.30 (user: "how bout we use the same animation based gate but make the spells burstfire?"):
--     TryAttack / TryUseItem / Ability.Use -> arm (castWanted)
--     16 ms gate loop: while wanted/handOut -> turn_tick(aim), watch the casting hand reach:
--       reach >= hand_l reachOn (45) with hand not out -> release Projectiles.cast(spell) once (burst fires)
--       reach <= reachOff (32) -> handOut = false -> ready for the next click
--     Fallback: if no reach shows up within ~0.96 s (FALLBACK_TICKS 60) -> release anyway.
--     Ability.Use arriving ~1 s after a TryAttack click is ignored (debounce 90 gate ticks ≈ 1.44 s).
-- ===========================================================================
local WI = WI
local M = WI.M
local SPELL = WI.SPELL
local Host = WI.Host
local Projectiles = WI.Projectiles
local log = WI.log
local valid, read_held = Host.valid, Host.read_held
local get_comp, idx, unwrap = Host.get_comp, Host.idx, Host.unwrap
local get_player_rot, get_player_speed2d, hand_reach = Host.get_player_rot, Host.get_player_speed2d, Host.hand_reach
local get_player_velocity2d = Host.get_player_velocity2d
local CATALYSTS = WI.Registry.CATALYSTS
local ATTACK_HOOK = '/Game/EasySurvivalRPG/Blueprints/Characters/Base/BP_Character_Player.BP_Character_Player_C:TryAttack'
local USE_HOOK = '/Game/EasySurvivalRPG/Blueprints/Characters/Base/BP_Character_Player.BP_Character_Player_C:TryUseItem'
local ABILITY_USE_HOOK = '/Game/EasySurvivalRPG/Blueprints/Abilities/Base/BP_Ability_Base.BP_Ability_Base_C:Use'
local CAST_HAND = SPELL.cast.hand
local HAND_REACH_ON = SPELL.cast.reachOn
local HAND_RETURN_OFF = SPELL.cast.reachOff
local CAST_WANTED_TTL = SPELL.cast.wantedTtlTicks
local CAST_TURN_RATE = SPELL.cast.turnRate
local CAST_TURN_MAX_ANGLE = SPELL.cast.turnMaxAngle or 90.0 -- v0.45: no big pirouette on click
local CAST_TURN_MAX_SPEED = SPELL.cast.turnMaxSpeed
local CAST_TURN_BACKPEDAL_MAX_SPEED = SPELL.cast.turnBackpedalMaxSpeed or 700.0
local CAST_TURN_BACKPEDAL_MIN_DOT = SPELL.cast.turnBackpedalMinDot or -0.2
local CAST_TURN_BACKPEDAL_RATE = SPELL.cast.turnBackpedalRate or 1400.0
-- v0.31: cast-lock aim-turn for strafing/running while a cast is active + duplicate TryAttack guard
local CAST_TURN_LOCK_RATE = SPELL.cast.turnLockRate or 1800.0
local CAST_TURN_LOCK_MAX_SPEED = SPELL.cast.turnLockMaxSpeed or 1000.0
local DUPLICATE_ATTACK_TICKS = 20 -- ignore a repeat TryAttack this soon after the gate released (same click, twice)
local FALLBACK_TICKS = 60 -- legacy tick fallback (only if os.clock is unavailable)
local FALLBACK_SEC = 0.55 -- v0.33: real-time fallback (the 16 ms loop really ticks ~27-33 ms -> 60 ticks was ~1.7 s)
local ABILITY_USE_DEBOUNCE_TICKS = 90 -- ~1.44 s (the game calls Ability.Use ~1.03 s after TryAttack for one click)
-- v0.44 (user: "still spam casting. so many spells... difficult to track"): hard cast cadence cap - a new
-- cast cannot start within minIntervalSec (0.9 s) of the last release, whatever the hand-reach gate says
-- (the gate alone let clicks fire 20-30 ms apart when the hand pose sat above the reach threshold).
local CAST_MIN_INTERVAL_SEC = SPELL.cast.minIntervalSec or 0.9
-- v0.46 (user): (1) cast only if the character already faces the crosshair direction (no spin-to-cast);
-- (2) cooldown = complete the swing montage (hand returns) + a small buffer, with minIntervalSec as a floor.
local CAST_FACE_GATE_DEG = SPELL.cast.faceGateDeg or 60.0
local CAST_SWING_BUFFER_SEC = SPELL.cast.swingBufferSec or 0.3
-- v0.82 (user goal: drop the keypress-facing + sidestep while casting): engine-level AIM FACING. While a
-- spell (sigil) is in hand the pawn flag bUseControllerRotationYaw is kept true -> the engine itself turns
-- the body toward the camera/crosshair yaw (camera stays independent; no per-tick actor-rotation writes, the
-- thing that jiggled the camera in v0.54-0.59). F7 toggles it ON/OFF for A/B. Skipped during dodge/roll
-- bursts (> aimFaceMaxSpeed) so the roll keeps the game's own facing.
local AIM_FACE_MAX_SPEED = SPELL.cast.aimFaceMaxSpeed or 700.0
local CastController = {}

local function arm_cast(row, spellId, source, player)
  -- v1.04: polymorph probe — no spell casts while the player's form is swapped (the mesh/anim are a creature's)
  if M.polymorphActive then
    local nowP = os.clock()
    if M.polyCastLogAt == nil or (nowP - M.polyCastLogAt) >= 1.0 then
      M.polyCastLogAt = nowP
      log('cast: ignored ' .. tostring(source) .. ' - polymorphed (press F5 to restore first)')
      if valid(player) and Host.hint then pcall(Host.hint, player, 'Polymorph: press F5 to return before casting', 1.5) end
    end
    return
  end
  local nowT = M.gateTickN or 0
  if source == 'Ability.Use' and M.castAt ~= nil and (nowT - M.castAt) <= ABILITY_USE_DEBOUNCE_TICKS then
    return -- late Ability.Use of a click already being handled
  end
  if source == 'TryAttack' and M.handOut and M.castFiredAt ~= nil and (nowT - M.castFiredAt) <= DUPLICATE_ATTACK_TICKS then
    log(string.format('cast: ignored duplicate TryAttack %d ticks after release', nowT - M.castFiredAt))
    return -- v0.31: one click hooks TryAttack twice -> the 2nd arm used to linger and auto-fire later
  end
  if M.castWanted and M.castSpell == spellId then return end
  -- v0.46 (1) facing gate: must already face roughly toward the crosshair direction (no spin-to-cast); applies to
  -- TryAttack (click) only - Ability.Use / TryUseItem duplicates follow the same click anyway
  -- v0.47 (user: still fired while turned away / backwards): the gate must cover EVERY source - the game's
  -- own Ability.Use fires ~1 s after the click and bypassed the TryAttack-only gate (log 12:21:08 `arm ... via Ability.Use`).
  if CAST_FACE_GATE_DEG > 0 and valid(player) then
    local ctrl = get_player_rot(player)
    local r = Host.rot_table(Host.unwrap(Host.call_first(player, { 'K2_GetActorRotation', 'GetActorRotation' })))
    if ctrl ~= nil and r ~= nil then
      local diff = (ctrl.Yaw - r.Yaw + 540.0) % 360.0 - 180.0
      if math.abs(diff) > CAST_FACE_GATE_DEG then
        if M.faceLogAt == nil or (os.clock() - M.faceLogAt) >= 0.6 then
          M.faceLogAt = os.clock()
          log(string.format('cast: ignored %s - not facing the aim (%.0f deg off, max %.0f)', tostring(source), math.abs(diff), CAST_FACE_GATE_DEG))
        end
        M.castAt = nowT -- v0.47: make the late Ability.Use of this rejected click debounce out too
        return
      end
    end
  end
  local nowC = os.clock()
  -- v0.46 (2) cooldown = swing montage finished (hand back -> handOut false) + buffer
  if M.handOut then
    if M.swingLogAt == nil or (nowC - M.swingLogAt) >= 0.6 then
      M.swingLogAt = nowC
      log('cast: ignored ' .. tostring(source) .. ' - swing animation still in progress')
    end
    return
  end
  if M.swingEndClock ~= nil and (nowC - M.swingEndClock) < CAST_SWING_BUFFER_SEC then
    if M.swingLogAt == nil or (nowC - M.swingLogAt) >= 0.6 then
      M.swingLogAt = nowC
      log(string.format('cast: ignored %s - recovering after swing (%.2fs of %.2fs left)', tostring(source),
        CAST_SWING_BUFFER_SEC - (nowC - M.swingEndClock), CAST_SWING_BUFFER_SEC))
    end
    return
  end
  if M.lastCastClock ~= nil and (nowC - M.lastCastClock) < CAST_MIN_INTERVAL_SEC then
    if M.cadenceLogAt == nil or (nowC - M.cadenceLogAt) >= 0.6 then
      M.cadenceLogAt = nowC
      log(string.format('cast: ignored %s - cast cooldown (%.2fs of %.2fs left)', tostring(source),
        CAST_MIN_INTERVAL_SEC - (nowC - M.lastCastClock), CAST_MIN_INTERVAL_SEC))
    end
    return
  end
  M.castAt = nowT
  M.castSource = source
  M.castWanted = true
  M.castWantedUntil = nowT + CAST_WANTED_TTL
  M.castWantedAt = nowT
  M.castWantedClock = os.clock()
  M.castSpell = spellId
  log('cast: arm ' .. tostring(row) .. ' -> ' .. tostring(spellId) .. ' via ' .. tostring(source))
end

function CastController.on_attack()
  local player = M.player
  if not valid(player) then return end
  local row, src, equipped = read_held(player)
  local spellId = (equipped and row) and CATALYSTS[row] or nil
  -- v1.65: an offensive swing with a non-spell item (weapon / tool / empty hands) breaks an active Veil;
  -- spell casts break at release (Projectiles.cast -> Veil.on_player_cast, which keeps Veil itself + Return Home)
  if spellId == nil and WI.Veil and WI.Veil.on_attack then pcall(WI.Veil.on_attack, row) end
  if not (equipped and row) then return end
  if spellId ~= nil then arm_cast(row, spellId, 'TryAttack', player) end
end

function CastController.on_use_item(source)
  local player = M.player
  if not valid(player) then return end
  local row, src, equipped = read_held(player)
  if not (equipped and row) then return end
  local spellId = CATALYSTS[row]
  if spellId ~= nil then arm_cast(row, spellId, source or 'TryUseItem', player) end
end

function CastController.register_hooks()
  if M.hooksRegistered then return end
  M.hooksRegistered = true
  local ok = pcall(RegisterHook, ATTACK_HOOK, function()
    local okh, err = pcall(CastController.on_attack)
    if not okh then log('attack hook error: ' .. tostring(err)) end
  end)
  if not ok then log('attack hook: register FAILED') end
  local okU = pcall(RegisterHook, USE_HOOK, function()
    local oku, erru = pcall(CastController.on_use_item, 'TryUseItem')
    if not oku then log('use item hook error: ' .. tostring(erru)) end
  end)
  if not okU then log('use item hook: register FAILED') end
  local okA = pcall(RegisterHook, ABILITY_USE_HOOK, function()
    local oka, erra = pcall(CastController.on_use_item, 'Ability.Use')
    if not oka then log('ability use hook error: ' .. tostring(erra)) end
  end)
  if not okA then log('ability use hook: register FAILED') end
end

-- v0.82: F7 toggle for the engine aim-facing lock (see aim_face_tick)
function CastController.toggle_face(player)
  player = player or M.player
  if M.aimFace == nil then M.aimFace = (SPELL.cast.aimFace ~= false) end
  M.aimFace = not M.aimFace
  local rb = nil
  if valid(player) then pcall(function() rb = player.bUseControllerRotationYaw end) end
  log('face: F7 aim facing = ' .. tostring(M.aimFace) .. ' (body faces crosshair while a spell is in hand) | bUseControllerRotationYaw readback=' .. tostring(rb))
  if valid(player) then pcall(function() Host.hint(player, 'Aim facing: ' .. (M.aimFace and 'ON' or 'OFF'), 1.5) end) end
end

-- v0.82: keep bUseControllerRotationYaw = true while a spell/sigil is in hand (or a cast is in flight),
-- restore the original value when the spell leaves the hand, when F7 turned it off, or during a roll.
function CastController.aim_face_tick()
  local player = M.player
  if not valid(player) then return end
  if M.aimFace == nil then M.aimFace = (SPELL.cast.aimFace ~= false) end
  local row, _, equipped = read_held(player)
  local isSpell = (equipped and row ~= nil and CATALYSTS[row] ~= nil) or M.castWanted or M.handOut
  local want = isSpell and (M.aimFace ~= false)
  local why = nil
  if want then
    local spd = get_player_speed2d(player)
    if spd ~= nil and spd > AIM_FACE_MAX_SPEED then want = false; why = 'roll' end
  end
  if want then
    local cur = nil
    pcall(function() cur = player.bUseControllerRotationYaw end)
    if M.faceOrig == nil then M.faceOrig = (cur == true) end
    if cur ~= true then
      local ok = pcall(function() player.bUseControllerRotationYaw = true end)
      if not ok then
        if not M.faceErr then M.faceErr = true; log('face: could not set bUseControllerRotationYaw (property write failed)') end
        return
      end
    end
    if M.faceOn ~= true then
      M.faceOn = true
      log('face: ON - body faces the camera/crosshair while a spell is in hand (held=' .. tostring(row) .. ') | bUseControllerRotationYaw=true')
    end
  elseif M.faceOn == true then
    M.faceOn = false
    local restore = (M.faceOrig == true)
    pcall(function() player.bUseControllerRotationYaw = restore end)
    log('face: OFF (held=' .. tostring(row or 'none') .. (why and (', ' .. why) or '') .. (M.aimFace == false and ', toggled off' or '') .. ') | bUseControllerRotationYaw=' .. tostring(restore))
  end
end

-- turn the character toward the camera yaw while casting: stationary 900 deg/s, backpedal 1400 deg/s,
-- v0.31: any other movement (strafe/forward) while a cast is active -> cast-lock 1800 deg/s up to 1000 cm/s
-- so the cast animation + hand-reach gate keep facing the aim (user: pressing buttons while casting made the
-- animation play sideways); dodge/roll bursts (faster than the lock cap) keep the game's facing.
function CastController.turn_tick(player)
  -- v0.46 (user: "if the player isnt already facing the same general direction of the cross hair they dont
  -- cast"): NO forced rotation any more. Facing is enforced by the face gate in arm_cast (within faceGateDeg
  -- of the camera yaw); the character is turned by the player's own movement / the game's windup turn (~240 deg/s).
  return
end

function CastController.gate_tick()
  local player = M.player
  if not valid(player) then return end
  M.gateTickN = (M.gateTickN or 0) + 1
  -- v1.04: polymorph probe — drop any cast that was armed just before the swap (never fire it as a creature)
  if M.polymorphActive then
    M.castWanted = false
    M.handOut = false
    return
  end
  if M.castWanted and M.gateTickN > M.castWantedUntil then
    M.castWanted = false -- click never saw an outstretch (animation interrupted etc.)
  end
  if not (M.castWanted or M.handOut) then
    M.turnLogMode = nil
    return
  end
  CastController.turn_tick(player)
  local reach = hand_reach(player, CAST_HAND)
  if reach == nil then return end
  local fire, why = false, 'reach'
  if not M.handOut and reach >= HAND_REACH_ON then
    M.handOut = true
    if M.castWanted then fire = true end
  elseif M.handOut and reach <= HAND_RETURN_OFF then
    M.handOut = false
    M.swingEndClock = os.clock() -- v0.46: swing montage complete (hand back down) -> buffer before next cast
  end
  if not fire and M.castWanted then
    -- v0.33 (user): fallback in REAL seconds (0.55 s) — just past a normal swing's hand reach (~0.25-0.5 s),
    -- so a cast that shows no reach still comes out promptly instead of ~1.7 s later (60 ticks)
    local elapsed = (M.castWantedClock ~= nil and os.clock) and (os.clock() - M.castWantedClock) or nil
    local tickElapsed = M.castWantedAt ~= nil and (M.gateTickN - M.castWantedAt) or 0
    if (elapsed ~= nil and elapsed >= FALLBACK_SEC) or (elapsed == nil and tickElapsed >= FALLBACK_TICKS) then
      fire = true
      why = string.format('cast fallback %.2fs (hand reach %.0f < %.0f)', elapsed or (tickElapsed * 0.016), reach, HAND_REACH_ON)
    end
  end
  if not fire then return end
  M.castWanted = false
  M.castFiredAt = M.gateTickN
  M.lastCastClock = os.clock()
  if why ~= 'reach' then log('cast: ' .. why) end
  local okF, errF = pcall(Projectiles.cast, M.castSpell)
  if not okF then log('fire error: ' .. tostring(errF)) end
end

function CastController.loop()
  pcall(CastController.aim_face_tick) -- v0.82: engine aim-facing while a spell is in hand
  pcall(CastController.gate_tick)
end

return CastController

-- ===========================================================================
-- MODULE: CastController (release v0.30) — ANIMATION-GATED cast (hand-reach gate, same as the lab) and the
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
local CastController = {}

local function arm_cast(row, spellId, source)
  local nowT = M.gateTickN or 0
  if source == 'Ability.Use' and M.castAt ~= nil and (nowT - M.castAt) <= ABILITY_USE_DEBOUNCE_TICKS then
    return -- late Ability.Use of a click already being handled
  end
  if source == 'TryAttack' and M.handOut and M.castFiredAt ~= nil and (nowT - M.castFiredAt) <= DUPLICATE_ATTACK_TICKS then
    log(string.format('cast: ignored duplicate TryAttack %d ticks after release', nowT - M.castFiredAt))
    return -- v0.31: one click hooks TryAttack twice -> the 2nd arm used to linger and auto-fire later
  end
  if M.castWanted and M.castSpell == spellId then return end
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
  if not (equipped and row) then return end
  local spellId = CATALYSTS[row]
  if spellId ~= nil then arm_cast(row, spellId, 'TryAttack') end
end

function CastController.on_use_item(source)
  local player = M.player
  if not valid(player) then return end
  local row, src, equipped = read_held(player)
  if not (equipped and row) then return end
  local spellId = CATALYSTS[row]
  if spellId ~= nil then arm_cast(row, spellId, source or 'TryUseItem') end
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

-- turn the character toward the camera yaw while casting: stationary 900 deg/s, backpedal 1400 deg/s,
-- v0.31: any other movement (strafe/forward) while a cast is active -> cast-lock 1800 deg/s up to 1000 cm/s
-- so the cast animation + hand-reach gate keep facing the aim (user: pressing buttons while casting made the
-- animation play sideways); dodge/roll bursts (faster than the lock cap) keep the game's facing.
function CastController.turn_tick(player)
  local ctrl = get_player_rot(player)
  if ctrl == nil then return end
  local sp = get_player_speed2d(player)
  local rate = CAST_TURN_RATE
  if sp ~= nil and sp > CAST_TURN_MAX_SPEED then
    local vx, vy = nil, nil
    if get_player_velocity2d ~= nil then vx, vy = get_player_velocity2d(player) end
    local along = nil
    if vx ~= nil then
      local cy = math.rad(ctrl.Yaw)
      along = vx * math.cos(cy) + vy * math.sin(cy) -- < 0: velocity away from the aim yaw
    end
    local mode = nil
    if sp <= CAST_TURN_BACKPEDAL_MAX_SPEED and along ~= nil and along <= sp * CAST_TURN_BACKPEDAL_MIN_DOT then
      rate, mode = CAST_TURN_BACKPEDAL_RATE, 'backpedal'
    elseif sp <= CAST_TURN_LOCK_MAX_SPEED then
      rate, mode = CAST_TURN_LOCK_RATE, 'cast-lock'
    else
      return -- dodge/roll burst: leave facing to the game
    end
    if M.turnLogMode ~= mode then
      M.turnLogMode = mode
      log(string.format('turn: %s aim-turn on (speed=%.0f%s rate=%.0f)', mode, sp,
        along and string.format(' along=%.0f', along) or '', rate))
    end
  end
  local r = Host.rot_table(Host.unwrap(Host.call_first(player, { 'K2_GetActorRotation', 'GetActorRotation' })))
  if r == nil then return end
  local diff = (ctrl.Yaw - r.Yaw + 540.0) % 360.0 - 180.0
  if math.abs(diff) < 0.5 then return end
  local maxStep = rate * 0.016
  local step = math.max(-maxStep, math.min(maxStep, diff))
  local newYaw = (r.Yaw + step) % 360.0
  pcall(function() player:K2_SetActorRotation({ Pitch = 0.0, Yaw = newYaw, Roll = 0.0 }, false) end)
end

function CastController.gate_tick()
  local player = M.player
  if not valid(player) then return end
  M.gateTickN = (M.gateTickN or 0) + 1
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
  if why ~= 'reach' then log('cast: ' .. why) end
  local okF, errF = pcall(Projectiles.cast, M.castSpell)
  if not okF then log('fire error: ' .. tostring(errF)) end
end

function CastController.loop()
  pcall(CastController.gate_tick)
end

return CastController

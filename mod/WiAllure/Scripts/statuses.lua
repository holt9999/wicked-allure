-- ===========================================================================
-- MODULE: Statuses — Lua-owned status effects (MAGIC.md §11.9)
--   All state lives in this mod's memory (M.status), ticked from the 10 Hz loop; the game's own
--   status-effect system (DT_StatusEffects / BP_StatusEffect_*) is never touched.
--   Kinds today:
--     burn  (Pyromancer, v1.26 verified) — damage over time.
--     bleed (Sanguine, v1.27)            — damage over time + LIFESTEAL: each tick heals the caster
--                                          `healFrac` of the damage dealt (player ChangeHealth_BPI(+heal)).
--   Each spell carries its own spec: spell.burn = { durationSec, tickSec, damage, maxStacks }
--   (bleed adds healFrac). Applied by the projectile hit hook on hostile characters; re-applying
--   refreshes the duration and adds a stack (capped per spell). Expires on tick count; dropped
--   when the actor is gone or dead.
--   Statuses.apply_hit(target, spell)   called on a projectile hit (reads spell.burn / spell.bleed)
--   Statuses.tick()                     10 Hz: ticks + expiry (from main.lua tick)
--   Statuses.count()                    active effect count (debug)
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx, obj_name = Host.valid, Host.unwrap, Host.idx, Host.obj_name

local Statuses = {}
local TICK_HZ = 10 -- main.lua loop tick rate (ticks per second)
local KINDS = { 'burn', 'bleed', 'frost', 'shock' } -- order = application order when a spell carries several

local function short_name(actor)
  local nm = tostring(obj_name(actor))
  return (nm:match('^[^%s]+') or nm)
end

-- Health / MaxHealth through the character's own GetHealthInfo_BPI interface (out tables)
local function read_hp(actor)
  if not valid(actor) then return nil end
  local ok, hp, mx = pcall(function()
    local t1, t2, t3 = {}, {}, {}
    actor:GetHealthInfo_BPI(t1, t2, t3)
    return tonumber(unwrap(idx(t1, 'Health'))), tonumber(unwrap(idx(t2, 'MaxHealth')))
  end)
  if ok then return hp, mx end
  return nil
end

-- Ask the game's own relation query: TargetIsEnemy_BPI(TargetActor, out Result).
-- Tries the actor first, then the player. Returns true / false / nil (unknown).
local function ask_enemy(who, whom)
  local out = {}
  local ok, ret = pcall(function() who:TargetIsEnemy_BPI(whom, out) end)
  if not ok then return nil end
  local v = unwrap(idx(out, 'Result'))
  if v == nil then v = unwrap(ret) end
  if v == true or v == false then return v end
  return nil
end

local function is_enemy_of(actor, player)
  local r = ask_enemy(actor, player)
  if r ~= nil then return r end
  if valid(player) then return ask_enemy(player, actor) end
  return nil
end

-- CharacterMovement component of a character (property first, then GetCharacterMovement) — used by frost
local function get_movement(actor)
  local cm = unwrap(idx(actor, 'CharacterMovement'))
  if valid(cm) then return cm end
  cm = unwrap(Host.call_first(actor, { 'GetCharacterMovement' }))
  if valid(cm) then return cm end
  return nil
end

local function read_walk_speed(cm)
  return tonumber(unwrap(idx(cm, 'MaxWalkSpeed')))
end

local function player_context()
  local player = M.player
  if not (player and valid(player)) then return nil, nil end
  local pc = unwrap(Host.call_first(player, { 'GetController' }))
  return player, pc
end

local function drop_kind(bucket, kind, st, why)
  local hp, mx = read_hp(st.actor)
  log(string.format('%s end: %s (%s) hp=%s/%s stacks=%d', kind, tostring(st.name), tostring(why),
    hp and string.format('%.0f', hp) or '?', mx and string.format('%.0f', mx) or '?', st.stacks or 1))
  bucket[kind] = nil
end

-- Shock detonation (v1.33): if the target is burning, pay out its remaining burn ticks as one instant
-- burst through the same ChangeHealth_BPI damage call and consume the burn.
local function detonate_burn(bucket)
  local b = bucket.burn
  if b == nil then return end
  local now = M.ticks
  local tickTicks = math.max(1, b.tickTicks or 10)
  local ticksLeft = math.max(1, math.floor((b.untilTick - now) / tickTicks + 0.5))
  local burst = (b.dmgPerStack or 0) * (b.stacks or 1) * ticksLeft
  bucket.burn = nil
  local actor = b.actor
  if not valid(actor) then return end
  local hp0 = read_hp(actor)
  local causedBy, pc = player_context()
  local ok, err = pcall(function() actor:ChangeHealth_BPI(-burst, false, causedBy, pc) end)
  local hp1, mx1 = read_hp(actor)
  if hp0 ~= nil and hp1 ~= nil and hp1 < hp0 and WI.Pyromancy ~= nil and WI.Pyromancy.mark_spell_hit ~= nil then
    pcall(WI.Pyromancy.mark_spell_hit, actor) -- v1.128: shock detonation damage = spell-related kill credit
  end
  log(string.format('shock detonate: %s burn x%d ticks consumed -> -%.1f hp %s -> %s/%s ok=%s%s', tostring(b.name), ticksLeft, burst,
    hp0 and string.format('%.0f', hp0) or '?', hp1 and string.format('%.0f', hp1) or '?', mx1 and string.format('%.0f', mx1) or '?',
    tostring(ok), (not ok) and (' err=' .. tostring(err)) or ''))
end

-- Apply (or refresh + stack) one status `kind` on `target` from the spell's spec (spell[kind])
local function apply_kind(target, spell, kind)
  local spec = spell and spell[kind]
  if spec == nil then return end
  if not valid(target) then return end
  local player = M.player
  if target == player then return end

  -- only hostile targets are affected (friendlies absorb hits harmlessly - the game's own rule)
  local enemy = is_enemy_of(target, player)
  if enemy ~= true then
    M.skipLogged = M.skipLogged or {}
    local nm = short_name(target)
    if not M.skipLogged[kind .. ':' .. nm] then
      M.skipLogged[kind .. ':' .. nm] = true
      log(kind .. ' skip: ' .. nm .. ' not enemy (TargetIsEnemy_BPI=' .. tostring(enemy) .. ')')
    end
    return
  end

  local now = M.ticks
  local key = tostring(obj_name(target))
  M.status = M.status or {}
  local bucket = M.status[key]
  if bucket == nil then bucket = {}; M.status[key] = bucket end

  local durTicks = math.max(1, math.floor((spec.durationSec or 3.0) * TICK_HZ + 0.5))

  -- frost / shock: control the target's walk speed (reversible write: original MaxWalkSpeed kept in st.savedSpeed)
  --   frost: slow to savedSpeed x slowFactor for durationSec
  --   shock: stagger (slowFactor 0 for ~0.6 s) + detonateBurn (remaining burn paid instantly, see detonate_burn)
  if kind == 'frost' or kind == 'shock' then
    local cm = get_movement(target)
    local cur = cm and read_walk_speed(cm) or nil
    if cm == nil or cur == nil then
      M.slowErr = M.slowErr or {}
      local nm = short_name(target)
      if not M.slowErr[kind .. ':' .. nm] then
        M.slowErr[kind .. ':' .. nm] = true
        log(kind .. ': ' .. nm .. ' no CharacterMovement/MaxWalkSpeed (cm=' .. tostring(cm ~= nil) .. ' speed=' .. tostring(cur) .. ')')
      end
    else
      local factor = tonumber(spec.slowFactor) or (kind == 'shock' and 0.0 or 0.4)
      local st = bucket[kind]
      if st == nil then
        st = { kind = kind, actor = target, name = short_name(target), cm = cm, savedSpeed = cur, factor = factor, untilTick = now + durTicks }
        bucket[kind] = st
      else
        st.actor = target
        st.cm = cm
        st.name = short_name(target)
        st.factor = factor
        st.untilTick = now + durTicks -- refresh; keep the baseline (savedSpeed)
      end
      st.target = st.savedSpeed * st.factor
      local okS, errS = pcall(function() st.cm.MaxWalkSpeed = st.target end)
      log(string.format('%s: %s MaxWalkSpeed x%.2f -> %.0f -> %.0f (%.1fs) ok=%s%s', kind, st.name, st.factor,
        st.savedSpeed, st.target, durTicks / TICK_HZ, tostring(okS), (not okS) and (' err=' .. tostring(errS)) or ''))
    end
    if kind == 'shock' and spec.detonateBurn then detonate_burn(bucket) end
    return
  end

  local tickTicks = math.max(1, math.floor((spec.tickSec or 1.0) * TICK_HZ + 0.5))
  local cap = math.max(1, math.floor(spec.maxStacks or 1))
  local dmg = tonumber(spec.damage) or 2.0
  local st = bucket[kind]
  if st == nil then
    st = { kind = kind, actor = target, name = short_name(target), stacks = 1, maxStacks = cap,
           dmgPerStack = dmg, tickTicks = tickTicks, untilTick = now + durTicks, nextTickAt = now + tickTicks,
           healFrac = tonumber(spec.healFrac) or 0.0 }
    bucket[kind] = st
    log(string.format('%s: applied to %s (1/%d stacks, %.1f dmg/tick, %.0fs%s)', kind, st.name, cap, dmg, durTicks / TICK_HZ,
      st.healFrac > 0 and string.format(', lifesteal %.0f%%', st.healFrac * 100) or ''))
  else
    st.actor = target
    st.name = short_name(target)
    st.maxStacks = cap
    st.dmgPerStack = dmg
    st.tickTicks = tickTicks
    st.healFrac = tonumber(spec.healFrac) or 0.0
    st.stacks = math.min(cap, (st.stacks or 1) + 1)
    st.untilTick = now + durTicks
    st.nextTickAt = math.min(st.nextTickAt or (now + tickTicks), now + tickTicks)
    log(string.format('%s: %s -> %d/%d stacks (%.1f dmg/tick, %.0fs)', kind, st.name, st.stacks, cap, dmg, durTicks / TICK_HZ))
  end
end

-- Entry point from the projectile hit hook: apply every status the spell carries
function Statuses.apply_hit(target, spell)
  if spell == nil then return end
  for _, kind in ipairs(KINDS) do
    if spell[kind] ~= nil then apply_kind(target, spell, kind) end
  end
end

-- Lifesteal: heal the caster for a fraction of the damage a bleed tick just dealt (player ChangeHealth_BPI)
local function lifesteal(heal, st)
  local player, pc = player_context()
  if player == nil or heal <= 0 then return end
  local hp0, mx0 = read_hp(player)
  local ok, err = pcall(function() player:ChangeHealth_BPI(heal, false, player, pc) end)
  local hp1 = read_hp(player)
  log(string.format('lifesteal: +%.1f (%s on %s) hp %s -> %s/%s ok=%s%s', heal, st.kind, st.name,
    hp0 and string.format('%.0f', hp0) or '?', hp1 and string.format('%.0f', hp1) or '?',
    mx0 and string.format('%.0f', mx0) or '?', tostring(ok), (not ok) and (' err=' .. tostring(err)) or ''))
end

-- 10 Hz tick: deal DoT damage on interval, expire, drop dead/gone actors
function Statuses.tick()
  local status = M.status
  if status == nil then return end
  local now = M.ticks
  for key, bucket in pairs(status) do
    for kind, st in pairs(bucket) do
      local actor = st.actor
      if not valid(actor) then
        log(kind .. ' end: ' .. tostring(st.name) .. ' (actor gone)')
        bucket[kind] = nil
      elseif kind == 'frost' or kind == 'shock' then
        -- v1.34: keep track of what the GAME wants for MaxWalkSpeed while the slow/stagger is active:
        --  - re-assert our target only when the current speed is above it
        --  - if the game moved MaxWalkSpeed to a new value (not our target, not our baseline), adopt that
        --    value as the new baseline so expiry restores what the game currently wants (v1.33 bug: a stale
        --    baseline captured at application was restored -> creature stayed slow after the status ended)
        --  - on expiry restore the baseline only if the current value is still our target (otherwise the game
        --    already manages the value -> leave it)
        if now >= st.untilTick then
          local cur = read_walk_speed(st.cm)
          if cur == nil or math.abs(cur - st.target) <= 0.5 then
            local okR, errR = pcall(function() st.cm.MaxWalkSpeed = st.savedSpeed end)
            log(string.format('%s end: %s (expired) MaxWalkSpeed restored %.0f ok=%s%s', kind, st.name, st.savedSpeed, tostring(okR), (not okR) and (' err=' .. tostring(errR)) or ''))
          else
            log(string.format('%s end: %s (expired) MaxWalkSpeed left at %.0f (game-managed; baseline %.0f, target %.0f)', kind, st.name, cur, st.savedSpeed, st.target))
          end
          bucket[kind] = nil
        else
          local cur = read_walk_speed(st.cm)
          if cur ~= nil and math.abs(cur - st.target) > 0.5 then
            if math.abs(cur - st.savedSpeed) > 0.5 then
              st.savedSpeed = cur
              st.target = cur * st.factor
              log(string.format('%s: %s baseline -> %.0f (game changed MaxWalkSpeed; target now %.0f)', kind, st.name, st.savedSpeed, st.target))
            end
            pcall(function() st.cm.MaxWalkSpeed = st.target end)
            if not st.reassertLogged then
              st.reassertLogged = true
              log(string.format('%s: re-assert on %s (was %.0f -> %.0f)', kind, st.name, cur, st.target))
            end
          end
        end
      else
        if now >= st.nextTickAt then
          local dmg = (st.dmgPerStack or 0) * (st.stacks or 1)
          local hp0 = read_hp(actor)
          local causedBy, pc = player_context()
          local ok, err = pcall(function() actor:ChangeHealth_BPI(-dmg, false, causedBy, pc) end)
          local hp1, mx1 = read_hp(actor)
          local landed = ok and hp0 ~= nil and hp1 ~= nil and hp1 < hp0
          if landed and WI.Pyromancy ~= nil and WI.Pyromancy.mark_spell_hit ~= nil then
            pcall(WI.Pyromancy.mark_spell_hit, actor) -- v1.128: DoT tick landed = spell-related kill credit
          end
          st.nextTickAt = st.nextTickAt + st.tickTicks
          log(string.format('%s tick: %s -%.1f (stacks=%d) hp %s -> %s/%s ok=%s%s', kind, st.name, dmg, st.stacks or 1,
            hp0 and string.format('%.0f', hp0) or '?', hp1 and string.format('%.0f', hp1) or '?',
            mx1 and string.format('%.0f', mx1) or '?', tostring(ok), (not ok) and (' err=' .. tostring(err)) or ''))
          if landed and (st.healFrac or 0) > 0 then
            lifesteal(dmg * st.healFrac, st)
          end
          if hp1 ~= nil and hp1 <= 0 then
            log(kind .. ' end: ' .. st.name .. ' (dead)')
            bucket[kind] = nil
          end
        end
        if bucket[kind] ~= nil and now >= st.untilTick then
          drop_kind(bucket, kind, st, 'expired')
        end
      end
    end
    if next(bucket) == nil then status[key] = nil end
  end
end

function Statuses.count()
  local n = 0
  if M.status then for _, bucket in pairs(M.status) do for _ in pairs(bucket) do n = n + 1 end end end
  return n
end

return Statuses

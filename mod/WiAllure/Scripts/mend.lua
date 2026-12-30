-- ===========================================================================
-- MODULE: Mend (v1.63b; v1.90 SIT GATE PARKED) — "Mend" spell (Conjuration / hedge, sigil SigilMend). ITEM REPAIR spell
--   v1.90 (user 2026-12-30: "just park the sit idea for mend until we can focus on it"): registry sitGate = false
--   -> no ToggleSitting, no stand-up, no stand-up cancel: the channel runs standing (movement gate stays). The
--   sit-gate code below is kept for when we pick the sit idea back up (sitGate = true re-enables it).
--   (user 2026-12-29: "spell idea...mend. repairs items in player inventories" + "mend has a tick while
--   using that is accompanied by the hammer strike on anvil sound" + "a simple one time effect for the
--   mend, if players are like me they will be watching the durability bar on their items. the mend could
--   trigger the sit animation (be careful there is a sit/hotkey mod already) so its not abused on the fly"):
--     * SIT GATE: the caster must be seated while mending. If the player is not sitting, Mend calls the
--       player's own ToggleSitting() (the sit animation) and remembers that WE sat them; it stands them back
--       up (ToggleSitting again) when the channel ends - only if they are still sitting. A player who was
--       already sitting (own hotkey / sit mod) is left seated. No keybind is registered here (the sit mod's
--       hotkey stays its own): if the player stands up mid-channel (cur isSitting == false after it had been
--       true) or moves more than spec.maxMoveCm from the cast spot, the channel is cancelled (no repair,
--       no cooldown). If ToggleSitting fails / isSitting is unreadable the channel still runs (movement gate
--       only) - logged.
--     * CHANNEL: spec.channelTicks (4) hammer strikes, one every spec.tickSec (0.5 s) - first strike immediate
--       on cast, the rest from Mend.tick() (main.lua 10 Hz tick). Every strike plays the hammer-on-anvil sound
--       (spec.sound.candidates: _Game/Audio/Smithing/MS_Smithing_Impact first, then -01/-02/-03 SoundWaves;
--       PlaySound2D, fallback SpawnSoundAtLocation).
--     * ONE-TIME REPAIR: the whole repair lands ONCE on the final strike - every damaged item in the player's
--       InventoryContainer / HotbarContainer / EquipmentContainer gets spec.repairPercent (50) % of its
--       MaxDurability back through the container's own BP_ContainerComponent:ChangeItemDurability(Slot,
--       +Value) (checks ItemIsRepairable, updates the slot, refreshes the UI). Slot = TArray index - 1.
--       Durability is read from container.Items (STR_ItemData Durability_66_... / MaxDurability_20_...) before +
--       after every call and logged (READBACK-UNCHANGED marks a call that did not land).
--     * cast again while channelling = stop early (stands back up, no repair, no cooldown). Finishing the
--       channel stands the caster up, spawns the burst VFX (Projectiles.spawn_hit_vfx groups, spec.vfx) and
--       starts the spec.cooldownSec (60 s) cooldown. Nothing damaged -> hint, no sit toggle, no channel.
--   Config: Registry.SPELLS.mend.mend. Logs tagged `mend: ...`.
--   Entry: Projectiles.cast -> kind == 'mend' -> Mend.cast(spell); Mend.tick() from main.lua's 10 Hz tick.
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx = Host.valid, Host.unwrap, Host.idx
local Mend = {}

-- STR_ItemData field keys (the big item struct in container.Items)
local ID = {
  handle = 'ItemHandle_60_EFC3446F4BEB3A00026CE2A9EAC341F7',
  amount = 'Amount_63_A266101D46331E1C405B5BBCCD66B5AB',
  durability = 'Durability_66_D195200D4BAEAC1676AF609078EDE41E',
  maxDurability = 'MaxDurability_20_1F5A413E4DE4565794CBD38CAAF2CAD9',
}
local CONTAINERS = { 'InventoryContainer', 'HotbarContainer', 'EquipmentContainer' }

local function hint(player, text, secs)
  pcall(function() Host.hint(player, text, secs or 2.5) end)
end

local function fmt(v, pat)
  if v == nil then return '?' end
  return string.format(pat or '%.1f', v)
end

local function fname_str(v)
  if v == nil then return nil end
  local ok, s = pcall(function() return v:ToString() end)
  if ok and type(s) == 'string' and s ~= '' then return s end
  return tostring(v)
end

local function array_len(arr)
  if arr == nil then return 0 end
  local ok, n = pcall(function() return #arr end)
  if ok and type(n) == 'number' and n > 0 then return n end
  local ok2, n2 = pcall(function() return arr:GetArrayNum() end)
  if ok2 and type(n2) == 'number' then return n2 end
  return 0
end

-- row name / amount / durability / max durability of one STR_ItemData element (read-only)
local function item_info(it)
  local row, amount, dur, maxDur = nil, -1, nil, nil
  pcall(function()
    local h = unwrap(idx(it, ID.handle))
    row = fname_str(unwrap(idx(h, 'RowName')))
  end)
  pcall(function() amount = tonumber(unwrap(idx(it, ID.amount))) or -1 end)
  pcall(function() dur = tonumber(unwrap(idx(it, ID.durability))) end)
  pcall(function() maxDur = tonumber(unwrap(idx(it, ID.maxDurability))) end)
  return row, amount, dur, maxDur
end

-- stock burst FX via Projectiles.spawn_hit_vfx (groups = { { scale, ttl, assets = { paths... } }, ... })
local function spawn_burst(player, groups)
  if groups == nil or #groups == 0 then return end
  local Proj = WI.Projectiles
  if not (Proj and Proj.spawn_hit_vfx) then log('mend: vfx skipped - Projectiles.spawn_hit_vfx missing'); return end
  local loc = Host.get_player_loc(player)
  if loc == nil then return end
  -- v1.64b: lift the burst to chest height (+45 cm) so it is visible while sitting / watching the character
  pcall(Proj.spawn_hit_vfx, { X = loc.X, Y = loc.Y, Z = loc.Z + 45.0 }, groups)
end

-- asset path with the .AssetName suffix LoadAsset needs (same normalisation as projectiles.lua)
local function with_asset_name(path)
  if path == nil then return nil end
  if not path:match('%.[^/]+$') then
    local name = path:match('([^/]+)$')
    if name then return path .. '.' .. name end
  end
  return path
end

-- play one sound asset: SpawnSoundAtLocation (10 args) first, fallback PlaySound2D (8 args). UE4SS needs the
-- FULL parameter list (v1.64 live log: PlaySound2D expected 8 parameters / SpawnSoundAtLocation expected 10).
local function play_sound(player, path, volume, pitch)
  local full = with_asset_name(path)
  local okLd, asset = pcall(LoadAsset, full)
  if not (okLd and asset ~= nil and valid(asset)) then return false, 'load FAILED ' .. tostring(full) end
  local gs = nil
  local okU, UEHelpers = pcall(require, 'UEHelpers')
  if okU and type(UEHelpers) == 'table' then pcall(function() gs = UEHelpers.GetGameplayStatics() end) end
  if not (gs ~= nil and valid(gs)) then return false, 'GameplayStatics not found' end
  local vol, pt = tonumber(volume) or 1.0, tonumber(pitch) or 1.0
  local err1, err2 = nil, nil
  local loc = Host.get_player_loc(player)
  if loc ~= nil then
    local ok1, r1 = pcall(function()
      return gs:SpawnSoundAtLocation(player, asset, loc, { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }, vol, pt, 0.0, nil, nil, true)
    end)
    if ok1 then return true, full end
    err1 = r1
  end
  local ok2, r2 = pcall(function() return gs:PlaySound2D(player, asset, vol, pt, 0.0, nil, nil, false) end)
  if ok2 then return true, full .. ' (PlaySound2D)' end
  err2 = r2
  return false, 'SpawnSoundAtLocation err=' .. tostring(err1) .. ' ; PlaySound2D err=' .. tostring(err2)
end

-- hammer-on-anvil strike sound (first candidate that loads + plays wins; logged once per channel)
local function play_strike_sound(player, spec, st)
  local snd = spec.sound or {}
  local cands = snd.candidates or {}
  if #cands == 0 then return end
  local jitter = tonumber(snd.pitchJitter) or 0.0
  local pitch = (tonumber(snd.pitch) or 1.0)
  if jitter > 0 then pitch = pitch * (1.0 + (math.random() * 2.0 - 1.0) * jitter) end
  local lastWhy = nil
  for _, path in ipairs(cands) do
    local ok, why = play_sound(player, path, snd.volume, pitch)
    if ok then
      if not st.soundLogged then
        st.soundLogged = true
        log(string.format('mend: hammer sound OK (%s) volume=%s pitch=%.2f', tostring(why), tostring(snd.volume or 1.0), pitch))
      end
      return true
    end
    lastWhy = why
  end
  if not st.soundLogged then
    st.soundLogged = true
    log('mend: hammer sound FAILED for all candidates: ' .. tostring(lastWhy))
  end
  return false
end

-- the player's sit state: isSitting bool property first, then GetSitting(out Sitting). true / false / nil.
local function is_sitting(player)
  if not valid(player) then return nil end
  local v = idx(player, 'isSitting')
  if type(v) == 'boolean' then return v end
  local out = {}
  local ok = pcall(function() player['GetSitting'](player, out) end)
  if ok then
    local r = unwrap(idx(out, 'Sitting'))
    if type(r) == 'boolean' then return r end
  end
  return nil
end

-- the player's own sit toggle (the sit animation). Never bound to a key here (the sit/hotkey mod keeps its own).
local function toggle_sitting(player)
  if not valid(player) then return false, 'no player' end
  local ok, err = pcall(function() player:ToggleSitting() end)
  return ok, err
end

-- one repair pass: every damaged item in the player's containers gets `pct` % of MaxDurability back
-- (pct <= 0 = scan only). returns repaired (calls that landed), checked (durable items seen), atFull,
-- damaged (items below max), notes (per-item log strings), keys (repaired items)
local function repair_all(player, pct)
  local repaired, checked, atFull, damaged, notes, keys = 0, 0, 0, 0, {}, {}
  for _, cname in ipairs(CONTAINERS) do
    local cont = unwrap(idx(player, cname))
    if valid(cont) then
      local items = idx(cont, 'Items')
      local n = array_len(items)
      for i = 1, n do
        local it = nil
        pcall(function() it = items[i] end)
        if it ~= nil then
          local row, amount, dur, maxDur = item_info(it)
          if row ~= nil and row ~= '' and amount > 0 and maxDur ~= nil and maxDur > 0 and dur ~= nil then
            checked = checked + 1
            if dur < maxDur - 0.5 then
              damaged = damaged + 1
              if pct > 0 then
                local add = maxDur * pct / 100.0
                if dur + add > maxDur then add = maxDur - dur end
                if add > 0.01 then
                  local slot = i - 1 -- BP slot index (0-based TArray); Lua Items[i] is 1-based
                  local ok, err = pcall(function() cont:ChangeItemDurability(slot, add) end)
                  local it2 = nil
                  pcall(function() it2 = items[i] end)
                  local dur2 = nil
                  if it2 ~= nil then
                    local _, _, d2 = item_info(it2)
                    dur2 = d2
                  end
                  local changed = (dur2 ~= nil and dur2 > dur + 0.01)
                  if ok and changed then
                    repaired = repaired + 1
                    keys[#keys + 1] = cname .. '[' .. i .. '] ' .. tostring(row)
                  end
                  notes[#notes + 1] = string.format('%s[%d] %s slot=%d dur %.1f -> %s / %.1f (+%.1f, ok=%s%s%s)',
                    cname, i, tostring(row), slot, dur, fmt(dur2), maxDur, add, tostring(ok),
                    (dur2 == nil or not changed) and ' READBACK-UNCHANGED' or '',
                    ok and '' or (' err=' .. tostring(err)))
                end
              end
            else
              atFull = atFull + 1
            end
          end
        end
      end
    end
  end
  return repaired, checked, atFull, damaged, notes, keys
end

-- stand the caster back up if WE sat them and they are still sitting (never toggles a player who was
-- already sitting before the cast, and never double-toggles after the sit hotkey was used)
local function stand_up_if_ours(player, st, tag)
  if st == nil or st.satByMend ~= true then return false end
  local cur = is_sitting(player)
  if cur == false then return false end -- already standing (e.g. the player/sit mod toggled it)
  local ok, err = toggle_sitting(player)
  log(string.format('mend: %s - caster stood back up (ToggleSitting ok=%s%s)', tag, tostring(ok),
    ok and '' or (' err=' .. tostring(err))))
  return ok and true or false
end

-- stop the channel without repairing (recast, stood up, moved, player gone)
local function cancel_channel(player, why)
  local st = M.mendState
  M.mendState = nil
  local stood = false
  if st ~= nil and valid(player) then stood = stand_up_if_ours(player, st, 'cancelled') end
  hint(player, 'Mend: cancelled (' .. tostring(why) .. ')', 2.0)
  log(string.format('mend: cancelled (%s) after %d/%d strike(s) - no repair, no cooldown (stood up=%s)',
    tostring(why), st and st.strike or 0, st and st.tickTotal or 0, tostring(stood)))
end

local function finish_channel(player, spec, st)
  M.mendState = nil
  local cooldown = tonumber(spec.cooldownSec) or 60.0
  local stood = stand_up_if_ours(player, st, 'finished')
  spawn_burst(player, spec.vfx)
  if (st.repaired or 0) > 0 then
    M.mendNextClock = os.clock() + cooldown
    hint(player, string.format('Mend: repaired %d item%s', st.repaired, st.repaired == 1 and '' or 's'), 2.5)
    log(string.format('mend: done - %d strike(s), repaired %d item(s) (+%.0f%% max durability, one-time), stood up=%s, next cast in %.0fs',
      st.strike or 0, st.repaired, st.totalPct or 0, tostring(stood), cooldown))
    if WI.Events and WI.Events.emit then
      WI.Events.emit('cast', { spellId = 'mend', row = Host.read_held(player) })
    end
  else
    hint(player, 'Mend: nothing to repair', 2.0)
    log(string.format('mend: done - %d strike(s), nothing repaired (stood up=%s)', st.strike or 0, tostring(stood)))
  end
end

local function mend_strike(player, spec, st)
  local now = os.clock()
  st.strike = (st.strike or 0) + 1
  play_strike_sound(player, spec, st)
  local last = (st.strike >= (st.tickTotal or 1))
  log(string.format('mend: hammer strike %d/%d%s', st.strike, st.tickTotal or 1, last and ' (final - repair lands now)' or ''))
  if last then
    -- ONE-TIME EFFECT: the whole repair lands on the final strike (the durability bars jump once)
    local repaired, checked, atFull, damaged, notes = repair_all(player, st.totalPct or 50.0)
    if #notes > 0 then log('mend: one-time repair: ' .. table.concat(notes, ' ; ')) end
    st.repaired = repaired
    finish_channel(player, spec, st)
    return
  end
  st.nextClock = now + (st.tickSec or 0.5)
end

function Mend.cast(spell)
  local player = M.player
  if not valid(player) then log('mend: no player'); return end
  local spec = (spell and spell.mend) or {}
  if M.mendState ~= nil then
    cancel_channel(player, 'cast again')
    return
  end
  local now = os.clock()
  local cooldown = tonumber(spec.cooldownSec) or 60.0
  if M.mendNextClock ~= nil and now < M.mendNextClock then
    local left = math.ceil(M.mendNextClock - now)
    hint(player, string.format('Mend: recovering (%ds)', left), 2.0)
    log(string.format('mend: cooling down (%ds left)', left))
    return
  end
  local totalPct = tonumber(spec.repairPercent) or 50.0
  local ticks = math.max(1, math.floor(tonumber(spec.channelTicks) or 4))
  local tickSec = tonumber(spec.tickSec) or 0.5
  -- pre-check: anything damaged at all? (pct 0 = scan only)
  local _, checked, atFull, damaged = repair_all(player, 0.0)
  if damaged == 0 then
    hint(player, checked > 0 and 'Mend: nothing to repair' or 'Mend: no repairable items carried', 2.0)
    log(string.format('mend: nothing to repair (checked=%d at full=%d)', checked, atFull))
    return
  end
  -- SIT GATE (v1.64b): must be seated while mending. ToggleSitting is called sitDelaySec AFTER the cast
  -- release: the live v1.64 test called it during the cast swing, the flag flipped but the sit animation
  -- never showed (the swing animation swallowed it) - now the first strike is delayed by the same amount.
  local sitting = is_sitting(player)
  local sitDelay = tonumber(spec.sitDelaySec) or 0.4
  local st = { tickTotal = ticks, tickSec = tickSec, totalPct = totalPct, satByMend = false,
               sitGate = false, seenSitting = (sitting == true), graceUntil = 0,
               castLoc = Host.get_player_loc(player), nextClock = now + sitDelay,
               pendingSit = (spec.sitGate ~= false), sitWas = sitting,
               strike = 0, soundLogged = false, repaired = 0 }
  M.mendState = st
  log(string.format('mend: channel queued - %d hammer strike(s) every %.2fs (one-time repair %.0f%% of max durability on the final strike), damaged items=%d, sit=%s, first strike in %.2fs',
    ticks, tickSec, totalPct, damaged, spec.sitGate == false and 'off (parked)' or tostring(sitting == true and 'already sitting' or 'toggle pending'), sitDelay))
end

-- 10 Hz: pending sit toggle + sit/move gate + channel ticks (one hammer strike every spec.tickSec)
function Mend.tick()
  local st = M.mendState
  if st == nil then return end
  local player = M.player
  if not valid(player) then
    M.mendState = nil
    log('mend: channel cancelled - player gone')
    return
  end
  local spell = WI.Registry and WI.Registry.SPELLS and WI.Registry.SPELLS.mend
  local spec = (spell and spell.mend) or {}
  local now = os.clock()
  if st.pendingSit then
    if now < (st.nextClock or 0) then return end
    st.pendingSit = false
    local sitting = is_sitting(player)
    if sitting ~= true then
      local okS, errS = toggle_sitting(player)
      if okS then
        st.satByMend = true
        log('mend: caster was standing -> ToggleSitting() (sit animation) ok=true')
      else
        log('mend: ToggleSitting() FAILED (continuing without sit gate, movement gate only): ' .. tostring(errS))
      end
    else
      log('mend: caster already sitting -> channel starts seated (left seated afterwards)')
    end
    st.sitGate = (spec.sitGate ~= false) and (sitting == true or st.satByMend)
    st.seenSitting = (sitting == true)
    st.graceUntil = now + 0.35
    st.nextClock = now
    mend_strike(player, spec, st) -- first strike
    return
  end
  if st.sitGate and now >= (st.graceUntil or 0) then
    local cur = is_sitting(player)
    if cur == true then
      st.seenSitting = true
    elseif cur == false and st.seenSitting then
      cancel_channel(player, 'stood up')
      return
    end
  end
  if st.castLoc ~= nil then
    local loc = Host.get_player_loc(player)
    if loc ~= nil then
      local dx, dy, dz = loc.X - st.castLoc.X, loc.Y - st.castLoc.Y, loc.Z - st.castLoc.Z
      local limit = tonumber(spec.maxMoveCm) or 150.0
      if (dx * dx + dy * dy + dz * dz) > limit * limit then
        cancel_channel(player, 'moved')
        return
      end
    end
  end
  if now < (st.nextClock or 0) then return end
  mend_strike(player, spec, st)
end

return Mend

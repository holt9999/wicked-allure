-- ===========================================================================
-- MODULE: Raise (v1.89) — the Reanimate spell (Necromancy / Bone): raises the last enemy your magic struck,
-- if it is dead, as a TEMPORARY servant of the player through the game's own servant system.
--   Verified in probe tests (v1.87/v1.88, STATUS.md):
--     AC_ServantHandler (component on BP_PlayerController) on pc:
--       AddNewServantFromActor(deadActor, guidOut, successOut) -> registers the servant definition + token and
--         also flags it as summoned
--       UnsummonServant(guid, out)                        -> clears that flag again
--       Summon Servant By GUID(guid, LevelStart, out)     -> the game's own spawn: Success=true + real ally in UI
--         (creature types without a servant class - e.g. Wererat - return Success=false, no crash)
--       GetSummonedCount() / GetMaxServants(out) / IsServantSummoned(guid, out)
--     Temporary: we track our own guid + expireTick; on expiry UnsummonServant(guid) + RemoveServantItem(guid).
--     The player's own followers are never touched: we only refuse (with a message) when a slot is not free.
--   Raise.cast(spell)  called from Projectiles.cast for spells with kind == 'raise' (dev-selected via F6 cycle)
--   Raise.tick()       10 Hz from main tick: expiry of our temp servants
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx, obj_name, safe_tostring = Host.valid, Host.unwrap, Host.idx, Host.obj_name, Host.safe_tostring
local Raise = {}

-- v1.153b: raisable creature families — one per Servant_* token row in DT_Items (Troll, Ogre, Werewolf,
-- Werebear, Wereboar, Satyr, Minotaur, Drake, Nightmare, Reaper, Archdemon, Dragon, Slave). Only these
-- creatures can become servants. Calling AddNewServantFromActor on any other actor (human NPCs like the
-- Justicar, Scorpion, ...) makes the game add a servant entry that the summon then refuses, and the servant
-- counter can stay stuck at 1/1 (seen with Graverobber on a fresh save, 2026-12-27) -> pre-check first.
local RAISABLE_TOKENS = { 'Troll', 'Ogre', 'Werewolf', 'Werebear', 'Wereboar', 'Satyr', 'Minotaur', 'Drake',
  'Nightmare', 'Reaper', 'Archdemon', 'Dragon', 'Slave' }
local function short_name(a)
  local s = tostring(obj_name(a))
  return (s:match('^(%S+)') or s) -- obj_name can be "BP_UAI_Werewolf_C /Game/Levels/..." -> keep the actor name only
end
local function class_name(a)
  local okc, c = pcall(function() return a:GetClass() end)
  if okc and c ~= nil and valid(c) then return tostring(obj_name(c)) end
  return ''
end
local function is_raisable(a)
  if not valid(a) then return false end
  local toks = (WI.Registry and WI.Registry.RAISABLE_TOKENS) or RAISABLE_TOKENS
  local txt = tostring(short_name(a)) .. ' ' .. class_name(a)
  for _, tok in ipairs(toks) do
    if txt:find(tok, 1, true) ~= nil then return true end
  end
  return false
end

local function tbl_summary(t)
  if type(t) ~= 'table' then return safe_tostring(t) end
  local parts = {}
  for k, v in pairs(t) do
    parts[#parts + 1] = tostring(k) .. '=' .. safe_tostring(unwrap(v))
  end
  return '{' .. table.concat(parts, ', ') .. '}'
end

-- call a BP bool-returning function whose result is an out param (UE4SS needs an out table)
local function call_bool_fn(obj, fname)
  if obj == nil then return nil end
  local out = {}
  local ok, ret = pcall(function() return obj[fname](obj, out) end)
  if ok then
    local v = unwrap(idx(out, 'Result'))
    if v == nil then v = unwrap(idx(out, fname)) end
    if v == nil then
      for _, val in pairs(out) do
        local u = unwrap(val)
        if type(u) == 'boolean' then v = u; break end
      end
    end
    if v == nil then v = unwrap(ret) end
    if type(v) == 'table' then v = unwrap(idx(v, 'Result')) end
    return v
  end
  local ok2, ret2 = pcall(function() return obj[fname](obj) end)
  if ok2 then return unwrap(ret2) end
  return nil
end

local function read_summoned(sh)
  local ok, ret = pcall(function() return sh:GetSummonedCount() end)
  if ok then return tonumber(unwrap(ret)) end
  return nil
end

local function read_max_servants(sh)
  local mo = {}
  local ok = pcall(function() sh:GetMaxServants(mo) end)
  if not ok then return nil end
  local n = tonumber(unwrap(idx(mo, 'MaxServants')))
  if n == nil then
    for _, v in pairs(mo) do n = tonumber(unwrap(v)); if n then break end end
  end
  return n
end

local function servant_handler(player)
  if not valid(player) then return nil end
  local pc = unwrap(Host.call_first(player, { 'GetController' }))
  if not valid(pc) then pc = unwrap(idx(player, 'Controller')) end
  if not valid(pc) then return nil end
  return Host.get_comp(pc, 'AC_ServantHandler')
end

-- one-line floating hint + log
local function say(player, text, secs)
  pcall(function() Host.hint(player, text, secs or 3.0) end)
end

-- end one of OUR temporary servants: unsummon + remove its token (never touches the player's own followers)
local function expire_entry(e, why)
  local sh, guid = e.sh, e.guid
  local un, ri = {}, {}
  local okU, okR = false, false
  if sh and valid(sh) then
    okU = pcall(function() sh:UnsummonServant(guid, un) end)
    okR = pcall(function() sh:RemoveServantItem(guid, ri) end)
  end
  log(string.format('raise: %s %s - UnsummonServant ok=%s %s | RemoveServantItem ok=%s %s', tostring(why), tostring(e.name),
    tostring(okU), tbl_summary(un), tostring(okR), tbl_summary(ri)))
end

-- release our oldest raised dead to make room at the stock servant cap (v0.34: called by raise.lua + charm.lua)
function Raise.release_oldest()
  local list = M.raises
  if list ~= nil and #list > 0 then
    local old = table.remove(list, 1)
    expire_entry(old, 'released')
    return old
  end
  return nil
end

-- v1.153d: aim pick — choose the dead, raisable body closest to the camera-ray aim point (so in a pile of
-- bodies you raise the one you are aiming at). Score = distance from the camera ray + half the distance to the
-- aim point. Called when no explicit target is passed (Raise the Dead staff / dev cast).
local function pick_aim_corpse(player)
  local aimPoint, hit, camDir = Host.trace_camera_aim(player, 4000.0)
  if aimPoint == nil or camDir == nil then return nil end
  local ploc = Host.get_player_loc(player)
  if ploc == nil then return nil end
  local okA, arr = pcall(FindAllOf, 'BP_UAI_Base_C')
  if not (okA and type(arr) == 'table') then return nil end
  local best, bestScore, bestInfo = nil, nil, nil
  for _, cand in ipairs(arr) do
    local a = unwrap(cand)
    if valid(a) and a ~= player then
      local dead = call_bool_fn(a, 'Is Dead')
      if dead == true and is_raisable(a) then
        local loc = Host.get_player_loc(a)
        if loc ~= nil then
          local px, py, pz = loc.X - ploc.X, loc.Y - ploc.Y, loc.Z - ploc.Z
          local pdist = math.sqrt(px * px + py * py + pz * pz)
          if pdist <= 3000.0 then
            local dx, dy, dz = loc.X - aimPoint.X, loc.Y - aimPoint.Y, loc.Z - aimPoint.Z
            local adist = math.sqrt(dx * dx + dy * dy + dz * dz)
            local along = dx * camDir.X + dy * camDir.Y + dz * camDir.Z
            local perp2 = adist * adist - along * along
            local perp = perp2 > 0 and math.sqrt(perp2) or 0
            local score = perp + adist * 0.5
            if adist <= 1500.0 and (bestScore == nil or score < bestScore) then
              best, bestScore = a, score
              bestInfo = string.format('%s (rayDist=%.0f aimDist=%.0f)', short_name(a), perp, adist)
            end
          end
        end
      end
    end
  end
  if best ~= nil then log('raise: aim pick ' .. tostring(bestInfo)) end
  return best
end

-- ---------------------------------------------------------------------------
-- Raise.cast(spell[, targetOverride]): the Reanimate spell
--   targets targetOverride (Graverobber proc passes the enemy it just killed), else the dead raisable body
--   nearest the camera aim (v1.153d), else M.lastHitTarget (last enemy any of our spells damaged)
-- ---------------------------------------------------------------------------
function Raise.cast(spell, targetOverride)
  local player = M.player
  if not valid(player) then log('raise: no player'); return end
  local spec = (spell and spell.raise) or {}
  local durationSec = tonumber(spec.durationSec) or 30.0

  -- v1.93 (user direction): raised dead do NOT stack on their own - the game's servant cap regulates it:
  -- Base.MaxServants = 1 + 1 per servant accessory (up to 5) limits ALL allies (your own + raised dead).
  -- There is no separate maxActive any more. Chain raising: win a fight -> raise the fallen -> use it to win
  -- the next fight -> raise the next fallen. The player's own followers are NEVER touched.
  M.raises = M.raises or {}

  local target = targetOverride
  if not (target and valid(target)) then target = pick_aim_corpse(player) end
  if not (target and valid(target)) then target = M.lastHitTarget end
  if not (target and valid(target)) then
    say(player, 'Raise the Dead: no fallen creature at your aim')
    log('raise: no target (aim pick + M.lastHitTarget empty)')
    return
  end
  local name = short_name(target)

  local dead = call_bool_fn(target, 'Is Dead')
  if dead ~= true then
    say(player, 'Reanimate: ' .. name .. ' still lives')
    log('raise: target ' .. name .. ' is not dead (IsDead=' .. safe_tostring(dead) .. ')')
    return
  end

  -- v1.153b: don't even register a servant definition for creatures with no servant class (keeps the
  -- game's servant counter clean; humans/scorpions are not raisable)
  if not is_raisable(target) then
    say(player, 'Reanimate: ' .. name .. ' cannot be raised')
    log('raise: skipped ' .. name .. ' (not a raisable creature - no Servant token)')
    return
  end

  local sh = servant_handler(player)
  if not valid(sh) then log('raise: AC_ServantHandler not found'); return end

  -- stock servant cap (the game enforces it on summon too). If it is full and some of OUR raised dead are what
  -- fills it, release OUR oldest raised one first to make room (chain rotation). If it is full because of the
  -- player's own followers, refuse with a message - never touch them.
  local cnt = read_summoned(sh)
  local maxN = read_max_servants(sh)
  while cnt ~= nil and maxN ~= nil and cnt >= maxN do
    -- v0.34: release OUR oldest raised dead first; if none, one of our charmed creatures (charm.lua)
    local old = Raise.release_oldest()
    if old == nil and WI.Charm and WI.Charm.release_oldest then old = WI.Charm.release_oldest() end
    if old == nil then break end
    cnt = cnt - 1
    if cnt < 0 then cnt = 0 end
  end
  if cnt ~= nil and maxN ~= nil and cnt >= maxN then
    say(player, string.format('Reanimate: no free servant slot (%d/%d)', cnt, maxN))
    log(string.format('raise: rejected - no free servant slot (%d/%d); existing followers untouched', cnt, maxN))
    return
  end

  -- 1) register the corpse as a servant definition (+ token), the handler marks it summoned
  local guidOut, succOut = {}, {}
  local okA, errA = pcall(function() sh:AddNewServantFromActor(target, guidOut, succOut) end)
  if not (okA and type(succOut) == 'table' and succOut.Success == true and type(guidOut) == 'table' and next(guidOut) ~= nil) then
    say(player, 'Reanimate: ' .. name .. ' does not answer')
    log('raise: AddNewServantFromActor failed for ' .. name .. ' ok=' .. tostring(okA) .. ' err=' .. tostring(errA)
      .. ' guid=' .. tbl_summary(guidOut) .. ' out=' .. tbl_summary(succOut))
    return
  end
  local gil = tostring(guidOut.A)

  -- 2) toggle the flag off, then summon for real (the game's own spawn -> real ally in the servant UI)
  local unOut = {}
  pcall(function() sh:UnsummonServant(guidOut, unOut) end)
  local sumOut = {}
  local okS, errS = pcall(function() sh['Summon Servant By GUID'](sh, guidOut, false, sumOut) end)
  if not (okS and type(sumOut) == 'table' and sumOut.Success == true) then
    -- the game refused the summon: clean up the token AND the servant definition so the servant counter
    -- does not stay stuck (v1.153b), tell the player
    local riOut, rmOut, un2 = {}, {}, {}
    pcall(function() sh:RemoveServantItem(guidOut, riOut) end)
    local okRm = pcall(function() sh:RemoveServant(guidOut, rmOut) end)
    pcall(function() sh:UnsummonServant(guidOut, un2) end)
    local cntAfter = read_summoned(sh)
    say(player, 'Reanimate: ' .. name .. ' cannot be raised')
    log('raise: summon failed for ' .. name .. ' ok=' .. tostring(okS) .. ' err=' .. tostring(errS)
      .. ' out=' .. tbl_summary(sumOut) .. ' CleanupItem=' .. tbl_summary(riOut)
      .. ' RemoveServant ok=' .. tostring(okRm) .. ' ' .. tbl_summary(rmOut) .. ' count=' .. tostring(cntAfter))
    return
  end

  -- 3) remember our temporary servant (v1.92: expiry is wall-clock os.time - the 10 Hz tick loop runs ~15% slow)
  M.raises[#M.raises + 1] = {
    guid = guidOut, sh = sh, name = name,
    expireAt = os.time() + math.floor(durationSec + 0.5),
    expireIn = durationSec,
  }
  say(player, string.format('Raised: %s (%ds)', name, math.floor(durationSec + 0.5)))
  log(string.format('raise: OK %s -> temporary servant guid.A=%s %.0fs (raised %d/%s active, cap %s)',
    name, gil, durationSec, #M.raises, tostring(cnt ~= nil and (cnt + 1) or '?'), tostring(maxN)))
  if WI.Events and WI.Events.emit then WI.Events.emit('cast', { spellId = spell and spell.id or 'reanimate', target = name }) end
end

-- v1.153c: is the player in a UI (naming dialogue, menu)? Expiry cleanups wait while UI input is up —
-- removing a servant during the naming dialogue left the player key-locked (Graverobber playtest 2026-12-27).
local function ui_input_open()
  local player = M.player
  if not (player and valid(player)) then return false end
  local pc = unwrap(Host.call_first(player, { 'GetController' }))
  if not valid(pc) then pc = unwrap(idx(player, 'Controller')) end
  if not valid(pc) then return false end
  local okc, cur = pcall(function() return pc.bShowMouseCursor end)
  if okc and cur == true then return true end
  local oki, ui = pcall(function() return pc:IsInputUIOnly() end)
  if oki and ui == true then return true end
  return false
end

-- v0.35 (same fix as charm.lua): pause expiry while the player is in an adult scene (AC_Sex component)
local function scene_comp(player)
  if not (player and valid(player)) then return nil end
  local c = Host.get_comp(player, 'AC_Sex')
  if valid(c) then return c end
  local pc = unwrap(Host.call_first(player, { 'GetController' }))
  if not valid(pc) then pc = unwrap(idx(player, 'Controller')) end
  if valid(pc) then c = Host.get_comp(pc, 'AC_Sex') end
  return valid(c) and c or nil
end
local function in_scene(player)
  local c = scene_comp(player)
  if c == nil then return false end
  local ok, res = pcall(function() return call_bool_fn(c, 'Is Having Sex') end)
  if ok and res == true then return true end
  local out = {}
  local ok2, ret = pcall(function() return c['Is In A Scene '](c, out) end)
  if ok2 then
    local v = unwrap(idx(out, 'Runtime Scene Running'))
    if v == nil then v = unwrap(idx(out, 'Result')) end
    if v == nil then for _, val in pairs(out) do local u = unwrap(val); if type(u) == 'boolean' then v = u; break end end end
    if v == nil then v = unwrap(ret) end
    if v == true then return true end
  end
  return false
end

-- v0.39: robust transition cleanup (same as charm.lua): retry every tick until the tracked guid is no longer
-- summoned and its token is removed (new handler/inventory may load a moment after the new player actor).
local PENDING_MAX_TRIES = 80
local function process_pending(player)
  local p = M.raisePending
  if p == nil or #p == 0 then return end
  local sh = servant_handler(player)
  if not valid(sh) then return end
  local keep = {}
  for _, e in ipairs(p) do
    e.tries = (e.tries or 0) + 1
    local un, ri, so = {}, {}, {}
    local okU = pcall(function() sh:UnsummonServant(e.guid, un) end)
    local okR = pcall(function() sh:RemoveServantItem(e.guid, ri) end)
    local okS = pcall(function() sh:IsServantSummoned(e.guid, so) end)
    local summoned = (unwrap(idx(so, 'Summoned')) == true) or (unwrap(idx(so, 'Result')) == true)
    if e.tries == 1 or (e.tries % 10 == 0) then
      log(string.format('raise: level change cleanup %s name=%s try=%d - UnsummonServant ok=%s | RemoveServantItem ok=%s %s | IsServantSummoned ok=%s %s',
        tostring(e.phase or '?'), tostring(e.name), e.tries, tostring(okU), tostring(okR), tbl_summary(ri), tostring(okS), tbl_summary(so)))
    end
    local done = (not summoned) and (e.tries >= 4 or (okR and type(ri) == 'table' and ri.ItemFound == true))
    if done then
      log('raise: level change cleanup done ' .. tostring(e.name) .. ' (tries=' .. e.tries .. ', tokenFound=' .. tostring(ri.ItemFound) .. ')')
    elseif e.tries >= PENDING_MAX_TRIES then
      log('raise: level change cleanup GAVE UP ' .. tostring(e.name) .. ' after ' .. e.tries .. ' tries (summoned=' .. tostring(summoned) .. ')')
    else
      keep[#keep + 1] = e
    end
  end
  M.raisePending = keep
  if #keep == 0 then
    log('raise: level change cleanup finished (summoned count now=' .. tostring(read_summoned(sh)) .. ')')
  end
end

-- ---------------------------------------------------------------------------
-- Raise.tick(): expire our temporary servants (unsummon + remove token; definitions stay in the handler map)
-- paused while a UI/dialogue is open OR the player is in an adult scene (paused time is added back on resume)
-- ---------------------------------------------------------------------------
function Raise.tick()
  if M.raisePending ~= nil and #M.raisePending > 0 and valid(M.player) then
    pcall(process_pending, M.player)
  end
  local list = M.raises
  if list == nil or #list == 0 then return end
  local now = os.time()
  local paused = ui_input_open() and 'ui' or nil
  if paused == nil and in_scene(M.player) then paused = 'scene' end
  if paused ~= nil then
    if M.raisePauseAt == nil then
      M.raisePauseAt = now
      log('raise: expiry paused (' .. paused .. ')')
    end
    return
  end
  if M.raisePauseAt ~= nil then
    local d = now - M.raisePauseAt
    M.raisePauseAt = nil
    if d > 0 then
      for _, e in ipairs(list) do e.expireAt = e.expireAt + d end
    end
    log(string.format('raise: expiry resumed (+%ds paused)', d))
  end
  local keep = {}
  for _, e in ipairs(list) do
    if now >= e.expireAt then
      expire_entry(e, 'expired')
      if M.player and valid(M.player) then say(M.player, tostring(e.name) .. ' falls still again', 2.5) end
    else
      keep[#keep + 1] = e
    end
  end
  M.raises = keep
end

-- v0.37 (same fix as charm.lua): on a level/area transition the player actor is re-created and the game
-- re-loads servants; expire every tracked raised dead on the NEW handler and reset the list so temp allies
-- never become permanent followers across portals.
function Raise.on_level_change(player)
  local list = M.raises
  if list == nil or #list == 0 then M.raises = {}; M.raisePauseAt = nil; return end
  M.raisePending = M.raisePending or {}
  for _, e in ipairs(list) do
    e.phase = 'queued'
    e.tries = 0
    M.raisePending[#M.raisePending + 1] = e
  end
  log(string.format('raise: level/player change - queued %d tracked raised servant(s) for cleanup (pending=%d)',
    #list, #M.raisePending))
  M.raises = {}
  M.raisePauseAt = nil
end

return Raise

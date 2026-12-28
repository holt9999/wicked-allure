-- ===========================================================================
-- MODULE: Charm (release v0.34) — the Charm spell (Allure / Illusion): charms a LIVING creature at your aim
-- as a TEMPORARY ally through the game's own servant system (AC_ServantHandler on the player controller).
--   Same verified sequence as Raise the Dead (raise.lua), but the target is ALIVE instead of a corpse:
--     aim-pick living servant-capable creature -> stock servant cap check (release OUR oldest temp ally when
--     the cap is full; never touch the player's own followers) -> AddNewServantFromActor(target, guid, succ)
--     -> UnsummonServant(guid) -> 'Summon Servant By GUID'(guid, false, out) -> remember guid + wall-clock
--     expiry -> remove the original living creature (the summoned servant is the charmed ally).
--   UNTESTED IN GAME: AddNewServantFromActor on a LIVING actor is the pending probe — every step is logged
--   (`charm: …` lines), including whether the original is still alive / a servant after the summon.
--   Charm.cast(spell)  called from Projectiles.cast for spells with kind == 'charm'
--   Charm.tick()       10 Hz from main tick: expiry of our charmed servants (os.time; paused while a UI is open)
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx, obj_name, safe_tostring = Host.valid, Host.unwrap, Host.idx, Host.obj_name, Host.safe_tostring
local Charm = {}

-- one per Servant_* token row in DT_Items (same list as raise.lua): only these creature families have a
-- servant class that 'Summon Servant By GUID' can spawn; any other actor would only leave a stuck servant entry.
local CHARMABLE_TOKENS = { 'Troll', 'Ogre', 'Werewolf', 'Werebear', 'Wereboar', 'Satyr', 'Minotaur', 'Drake',
  'Nightmare', 'Reaper', 'Archdemon', 'Dragon', 'Slave' }

local function short_name(a)
  local s = tostring(obj_name(a))
  return (s:match('^(%S+)') or s)
end
local function class_name(a)
  local okc, c = pcall(function() return a:GetClass() end)
  if okc and c ~= nil and valid(c) then return tostring(obj_name(c)) end
  return ''
end
local function is_charmable(a)
  if not valid(a) then return false end
  local toks = (WI.Registry and WI.Registry.RAISABLE_TOKENS) or CHARMABLE_TOKENS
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

local function say(player, text, secs)
  pcall(function() Host.hint(player, text, secs or 3.0) end)
end

-- end one of OUR temporary charmed servants: unsummon + remove its token (never touches the player's followers)
local function expire_entry(e, why)
  local sh, guid = e.sh, e.guid
  local un, ri = {}, {}
  local okU, okR = false, false
  if sh and valid(sh) then
    okU = pcall(function() sh:UnsummonServant(guid, un) end)
    okR = pcall(function() sh:RemoveServantItem(guid, ri) end)
  end
  log(string.format('charm: %s %s - UnsummonServant ok=%s %s | RemoveServantItem ok=%s %s', tostring(why), tostring(e.name),
    tostring(okU), tbl_summary(un), tostring(okR), tbl_summary(ri)))
end

-- release our oldest charmed creature to make room at the stock servant cap (caller frees the slot)
function Charm.release_oldest()
  local list = M.charms
  if list ~= nil and #list > 0 then
    local old = table.remove(list, 1)
    expire_entry(old, 'released')
    return old
  end
  return nil
end

-- aim pick: the LIVING, charmable creature closest to the camera-ray aim point (same scoring as raise.lua)
local function pick_aim_living(player)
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
      if dead ~= true and is_charmable(a) then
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
            if adist <= 1800.0 and (bestScore == nil or score < bestScore) then
              best, bestScore = a, score
              bestInfo = string.format('%s (rayDist=%.0f aimDist=%.0f playerDist=%.0f)', short_name(a), perp, adist, pdist)
            end
          end
        end
      end
    end
  end
  if best ~= nil then log('charm: aim pick ' .. tostring(bestInfo)) end
  return best
end

-- Charm.cast(spell): charm the living creature at the aim into a temporary servant (30 s default)
function Charm.cast(spell)
  local player = M.player
  if not valid(player) then log('charm: no player'); return end
  local spec = (spell and spell.charm) or {}
  local durationSec = tonumber(spec.durationSec) or 30.0

  -- no separate maxActive (same rule as Raise the Dead): the game's servant cap regulates allies; a new charm
  -- at a full cap releases OUR oldest raised/charmed ally first - the player's own followers are never touched.
  M.charms = M.charms or {}

  local target = pick_aim_living(player)
  if not (target and valid(target)) then
    say(player, 'Charm: no living creature at your aim')
    log('charm: no target (no living charmable creature near the aim)')
    return
  end
  local name = short_name(target)

  local dead = call_bool_fn(target, 'Is Dead')
  if dead == true then
    say(player, 'Charm: ' .. name .. ' is already dead')
    log('charm: target ' .. name .. ' is dead (IsDead=true) - use Raise the Dead')
    return
  end

  if not is_charmable(target) then
    say(player, 'Charm: ' .. name .. ' cannot be charmed')
    log('charm: skipped ' .. name .. ' (not a creature with a servant bond)')
    return
  end

  local sh = servant_handler(player)
  if not valid(sh) then log('charm: AC_ServantHandler not found'); return end

  local cnt = read_summoned(sh)
  local maxN = read_max_servants(sh)
  while cnt ~= nil and maxN ~= nil and cnt >= maxN do
    local old = Charm.release_oldest()
    if old == nil and WI.Raise and WI.Raise.release_oldest then old = WI.Raise.release_oldest() end
    if old == nil then break end
    cnt = cnt - 1
    if cnt < 0 then cnt = 0 end
  end
  if cnt ~= nil and maxN ~= nil and cnt >= maxN then
    say(player, string.format('Charm: no free servant slot (%d/%d)', cnt, maxN))
    log(string.format('charm: rejected - no free servant slot (%d/%d); existing followers untouched', cnt, maxN))
    return
  end

  log(string.format('charm: target %s living (IsDead=%s IsEntityServant=%s class=%s)', name, safe_tostring(dead),
    safe_tostring(call_bool_fn(target, 'Is Entity Servant')), class_name(target)))

  -- 1) register the living creature as a servant definition (+ token), the handler marks it summoned
  local guidOut, succOut = {}, {}
  local okA, errA = pcall(function() sh:AddNewServantFromActor(target, guidOut, succOut) end)
  if not (okA and type(succOut) == 'table' and succOut.Success == true and type(guidOut) == 'table' and next(guidOut) ~= nil) then
    say(player, 'Charm: ' .. name .. ' resists the charm')
    log('charm: AddNewServantFromActor(living) failed for ' .. name .. ' ok=' .. tostring(okA) .. ' err=' .. tostring(errA)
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
    local riOut, rmOut, un2 = {}, {}, {}
    pcall(function() sh:RemoveServantItem(guidOut, riOut) end)
    local okRm = pcall(function() sh:RemoveServant(guidOut, rmOut) end)
    pcall(function() sh:UnsummonServant(guidOut, un2) end)
    local cntAfter = read_summoned(sh)
    say(player, 'Charm: ' .. name .. ' cannot be charmed')
    log('charm: summon failed for ' .. name .. ' ok=' .. tostring(okS) .. ' err=' .. tostring(errS)
      .. ' out=' .. tbl_summary(sumOut) .. ' CleanupItem=' .. tbl_summary(riOut)
      .. ' RemoveServant ok=' .. tostring(okRm) .. ' ' .. tbl_summary(rmOut) .. ' count=' .. tostring(cntAfter))
    return
  end

  -- 3) remember our temporary servant (wall-clock expiry os.time, like raise.lua)
  local spawned = sumOut.SpawnedActor
  M.charms[#M.charms + 1] = {
    guid = guidOut, sh = sh, name = name,
    expireAt = os.time() + math.floor(durationSec + 0.5),
    expireIn = durationSec,
    spawned = spawned,
  }

  -- 4) the charm took: the summoned servant is the charmed ally. The original living creature is still in the
  -- world and hostile -> log its state, then remove it (config removeOriginal = false to keep it for probing).
  local stillAlive = valid(target) and call_bool_fn(target, 'Is Dead') ~= true
  if stillAlive then
    log(string.format('charm: original %s still alive after summon (IsEntityServant=%s)', name,
      safe_tostring(call_bool_fn(target, 'Is Entity Servant'))))
    if spec.removeOriginal ~= false then
      local okD, errD = pcall(function() target:K2_DestroyActor() end)
      if not okD then okD, errD = pcall(function() target:DestroyActor() end) end
      log('charm: original removed ok=' .. tostring(okD) .. ' err=' .. tostring(errD))
    end
  end

  say(player, string.format('Charmed: %s (%ds)', name, math.floor(durationSec + 0.5)))
  log(string.format('charm: OK %s -> temporary servant guid.A=%s %.0fs (charmed %d/%s active, cap %s) spawned=%s',
    name, gil, durationSec, #M.charms, tostring(cnt ~= nil and (cnt + 1) or '?'), tostring(maxN), tostring(spawned ~= nil)))
  if WI.Events and WI.Events.emit then WI.Events.emit('cast', { spellId = spell and spell.id or 'charm', target = name }) end
end

-- is the player in a UI (naming dialogue, menu)? Expiry cleanups wait while UI input is up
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

-- v0.35 (user: "when i used dialogue to start a scene, the werewolf disappeared part way through it"):
-- also pause expiry while the player is IN AN ADULT SCENE (AC_Sex component on the player:
-- 'Is Having Sex' -> Result, 'Is In A Scene ' [trailing space in the BP name] -> Runtime Scene Running);
-- the UI check alone only covered the dialogue before the scene started.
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

-- Charm.tick(): expire our charmed servants (unsummon + remove token); paused while a UI is open or
-- the player is in a scene, and the paused time is added back to expireAt when it resumes
function Charm.tick()
  local list = M.charms
  if list == nil or #list == 0 then return end
  local now = os.time()
  local paused = ui_input_open() and 'ui' or nil
  if paused == nil and in_scene(M.player) then paused = 'scene' end
  if paused ~= nil then
    if M.charmPauseAt == nil then
      M.charmPauseAt = now
      log('charm: expiry paused (' .. paused .. ')')
    end
    return
  end
  if M.charmPauseAt ~= nil then
    local d = now - M.charmPauseAt
    M.charmPauseAt = nil
    if d > 0 then
      for _, e in ipairs(list) do e.expireAt = e.expireAt + d end
    end
    log(string.format('charm: expiry resumed (+%ds paused)', d))
  end
  local keep = {}
  for _, e in ipairs(list) do
    if now >= e.expireAt then
      expire_entry(e, 'expired')
      if M.player and valid(M.player) then say(M.player, tostring(e.name) .. ' shakes off the charm', 2.5) end
    else
      keep[#keep + 1] = e
    end
  end
  M.charms = keep
end

return Charm

-- ===========================================================================
-- MODULE: Charm (v1.79 — FACTION-FLIP redesign; replaces the v0.34-v0.91 servant-summon version).
--   User 2026-12-30: "the charmed creature is replaced by a new one, that delay breaks immersion, especially
--   if you get a creature that is different in color etc with different hp ... if you could simply flip the
--   faction of a target creature without spawning a new one. that would be golden"
--
--   Instead of summoning a substitute servant (which consumed the original and respawned a fresh copy on
--   expiry), Charm now flips the target creature's own Faction bytes (E_Faction) to Player (0) for
--   durationSec (30 s). No spawn, no servant token: same actor, same look, same HP.
--     * BP_HelperFunctions:GetAttitude(Observer, Target) reads GetFaction_BPI on both -> the attitude is
--       live: the creature stops seeing the player as an enemy (DT_Relationships row Player is friendly
--       with Player/Human/FriendlyToPlayer/Slave) and sees the player's enemies (Feral, Werebeast,
--       Trollkin, Wildling, Demon, IronCreed) as hostile - and those enemies see the Player faction as
--       hostile, so they fight it.
--     * On expiry / release / level change the saved Faction / GroupFaction bytes are written back ->
--       the creature turns on you again (hostile attitude) if you are still around.
--     * cap spec.maxActive (1); re-charm cooldown spec.recharmCooldownSec (10 s) after expiry; expiry
--       pauses while a UI is open or in an AC_Sex scene (paused time added back), same as before.
--     * every step logged `charm: ...` with the raw property values + GetFaction_BPI + TargetIsEnemy_BPI
--       before/after the flip (the first live run is also the probe for the write).
--   Entry: Projectiles.cast -> kind == 'charm' -> Charm.cast(spell); Charm.tick() 10 Hz from main.lua.
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx, obj_name, safe_tostring = Host.valid, Host.unwrap, Host.idx, Host.obj_name, Host.safe_tostring
local Charm = {}
local RECHARM_COOLDOWN_SEC = 3.0 -- v1.81: lowered from 10 s (user: "maybe lower cd so i can use it more")

-- E_Faction (exports EasySurvivalRPG/Blueprints/Enumerations/E_Faction.json): the enum indices
local FACTION_NAMES = { [0] = 'Player', [1] = 'Undead', [2] = 'SmallAnimals', [3] = 'Human', [4] = 'Chickens',
  [5] = 'Pigs', [6] = 'Feral', [7] = 'Werebeast', [8] = 'Trollkin', [9] = 'Dragon', [10] = 'Wildling',
  [11] = 'Demon', [12] = 'FriendlyToPlayer', [13] = 'Slave', [14] = 'IronCreed' }
local PLAYER_FACTION = 0

local function fname_of(n)
  if n == nil then return '?' end
  return string.format('%s(%s)', FACTION_NAMES[n] or '?', tostring(n))
end

local function short_name(a)
  local s = tostring(obj_name(a))
  return (s:match('^(%S+)') or s)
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
    if type(v) == 'boolean' then return v end
  end
  local ok2, ret2 = pcall(function() return obj[fname](obj) end)
  if ok2 then
    local v = unwrap(ret2)
    if type(v) == 'boolean' then return v end
  end
  return nil
end

local function say(player, text, secs)
  pcall(function() Host.hint(player, text, secs or 3.0) end)
end

-- byte enum value (number / numeric string / 'E_Faction::NewEnumeratorN') -> enum index or nil
local function enum_to_int(v)
  local u = unwrap(v)
  if type(u) == 'number' then return math.floor(u) end
  if type(u) == 'string' then
    local n = tonumber(u)
    if n ~= nil then return math.floor(n) end
    local ne = u:match('NewEnumerator(%d+)')
    if ne ~= nil then
      ne = tonumber(ne)
      if ne <= 4 then return ne end -- E_Faction: NewEnumerator0..3 = 0..3, NewEnumerator5..15 = 4..14
      return ne - 1
    end
  end
  return nil
end

-- raw property read/write of the Faction bytes (E_Faction)
local function read_prop_num(a, prop)
  local n = nil
  pcall(function()
    local v = idx(a, prop)
    if v ~= nil then n = enum_to_int(v) end
  end)
  return n
end

local function write_prop_num(a, prop, n)
  if a == nil or prop == nil or n == nil then return false end
  local ok = pcall(function() a[prop] = n end)
  return ok
end

-- faction through the character's own GetFaction_BPI(out Faction)
local function read_faction_bpi(a)
  if not valid(a) then return nil end
  local f = nil
  pcall(function()
    local o = {}
    local r = a['GetFaction_BPI'](a, o)
    local v = unwrap(idx(o, 'Faction'))
    if v == nil then v = r end
    f = enum_to_int(v)
  end)
  return f
end

-- TargetIsEnemy_BPI(TargetActor, out Result) -> bool / nil
local function ask_enemy(who, whom)
  if not (valid(who) and valid(whom)) then return nil end
  local out = {}
  local ok, ret = pcall(function() who:TargetIsEnemy_BPI(whom, out) end)
  if ok then
    local v = unwrap(idx(out, 'Result'))
    if v == nil then v = unwrap(ret) end
    if type(v) == 'boolean' then return v end
  end
  return nil
end

local function read_target_name(a)
  if not valid(a) then return 'nil' end
  for _, fname in ipairs({ 'GetTargetActor', 'Get Target' }) do
    local out = {}
    local ok, ret = pcall(function() return a[fname](a, out) end)
    if ok then
      local t = unwrap(idx(out, 'Target'))
      if not valid(t) then t = unwrap(ret) end
      if valid(t) then return tostring(obj_name(t)) end
    end
  end
  return 'none'
end

local function clear_target(a)
  local o1, o2 = {}, {}
  local ok1 = pcall(function() a:ClearTargetActor_BPI(o1) end)
  local ok2 = pcall(function() a:ClearThreatActor_BPI(o2) end)
  return ok1, ok2
end

-- v1.80 (live v1.79 run: "if it's already attacked you, there seems to be a delay before it stops attacking
-- you" / "unless there's another creature to attack it keeps attacking you" / "cross-faction works better than
-- two creatures of the same faction"; user: "maybe clear aggro as part of the chain"): the nudge chain -
-- 1) clear aggro (ClearTargetActor_BPI + ClearThreatActor_BPI), 2) find the nearest Player-enemy creature
-- (TargetIsEnemy_BPI(charmed, cand) == true) within nudgeRadius of the charmed creature, 3)
-- AssignTarget + ForceSetTarget + AlertLocation on it. Runs on cast and every nudgeIntervalSec while charmed
-- whenever the creature's current target is not already a valid enemy (e.g. still the player or nobody).
local function current_target_actor(a)
  if not valid(a) then return nil end
  for _, fname in ipairs({ 'GetTargetActor', 'Get Target' }) do
    local out = {}
    local ok, ret = pcall(function() return a[fname](a, out) end)
    if ok then
      local t = unwrap(idx(out, 'Target'))
      if not valid(t) then t = unwrap(ret) end
      if valid(t) then return t end
    end
  end
  return nil
end

local function find_nudge_enemy(charmed, tloc, radius)
  if tloc == nil then return nil, nil, 0, 0 end
  local okA, arr = pcall(FindAllOf, 'BP_UAI_Base_C')
  if not (okA and type(arr) == 'table') then return nil, nil, 0, 0 end
  local player = M.player
  local best, bestD, scanned, enemySeen = nil, nil, 0, 0
  for _, cand0 in ipairs(arr) do
    local cand = unwrap(cand0)
    if valid(cand) and cand ~= charmed and cand ~= player then
      scanned = scanned + 1
      if call_bool_fn(cand, 'Is Dead') ~= true and ask_enemy(charmed, cand) == true then
        enemySeen = enemySeen + 1
        local l = Host.get_player_loc(cand)
        if l ~= nil then
          local dx, dy, dz = l.X - tloc.X, l.Y - tloc.Y, l.Z - tloc.Z
          local d = math.sqrt(dx * dx + dy * dy + dz * dz)
          if d <= radius and (bestD == nil or d < bestD) then best, bestD = cand, d end
        end
      end
    end
  end
  return best, bestD, scanned, enemySeen
end

-- returns true when an enemy was assigned, false when nothing to do / no enemy
local function nudge_entry(e, reason)
  local t = e and e.target or nil
  local player = M.player
  if not (valid(t) and valid(player)) then return false end
  local cur = current_target_actor(t)
  if cur ~= nil and cur ~= player and ask_enemy(t, cur) == true then
    -- already fighting a valid enemy
    return false
  end
  -- 1) clear aggro (target + threat) - part of the chain
  local okC, okH = clear_target(t)
  -- 2) nearest Player-enemy creature within radius
  local tloc = Host.get_player_loc(t) or Host.get_player_loc(player)
  local radius = tonumber(e.nudgeRadius) or 3000.0
  local best, bestD, scanned, enemySeen = find_nudge_enemy(t, tloc, radius)
  if best == nil then
    local nowName = current_target_actor(t)
    local msg = string.format('charm: nudge (%s) %s - no enemy within %.0f cm (scanned %d, enemy-seen %d; aggro cleared=%s/%s) -> target now=%s',
      tostring(reason), tostring(e.name), radius, scanned, enemySeen, tostring(okC), tostring(okH),
      nowName ~= nil and tostring(obj_name(nowName)) or 'none')
    if e.lastNudgeMsg ~= msg then e.lastNudgeMsg = msg; log(msg) end
    return false
  end
  -- 3) assign / force the new target + alert at its location
  local how = {}
  local ok1 = pcall(function() t:AssignTarget(best) end)
  how[#how + 1] = 'AssignTarget=' .. tostring(ok1)
  local ok2 = pcall(function() t:ForceSetTarget(best) end)
  how[#how + 1] = 'ForceSetTarget=' .. tostring(ok2)
  local bl = Host.get_player_loc(best)
  local ok3 = false
  if bl ~= nil then ok3 = pcall(function() t:AlertLocation({ X = bl.X, Y = bl.Y, Z = bl.Z }) end) end
  how[#how + 1] = 'AlertLocation=' .. tostring(ok3)
  local after = current_target_actor(t)
  local msg = string.format('charm: nudge (%s) %s -> enemy %s (dist=%.0f; clear=%s/%s; %s) -> target now=%s', tostring(reason),
    tostring(e.name), tostring(obj_name(best)), bestD or -1, tostring(okC), tostring(okH), table.concat(how, ','),
    after ~= nil and tostring(obj_name(after)) or 'none')
  if e.lastNudgeMsg ~= msg then e.lastNudgeMsg = msg; log(msg) end
  return true
end

-- diagnostic line while charmed: current target, attitude vs player + nearest peer creature
local function status_entry(e)
  local t = e and e.target or nil
  local player = M.player
  if not (valid(t) and valid(player)) then return end
  local cur = current_target_actor(t)
  local tloc = Host.get_player_loc(t)
  local peer, peerD, peerFac, peerEnemy = nil, nil, nil, nil
  if tloc ~= nil then
    local okA, arr = pcall(FindAllOf, 'BP_UAI_Base_C')
    if okA and type(arr) == 'table' then
      for _, cand0 in ipairs(arr) do
        local cand = unwrap(cand0)
        if valid(cand) and cand ~= t and cand ~= player then
          local l = Host.get_player_loc(cand)
          if l ~= nil then
            local dx, dy, dz = l.X - tloc.X, l.Y - tloc.Y, l.Z - tloc.Z
            local d = math.sqrt(dx * dx + dy * dy + dz * dz)
            if d <= 2500.0 and (peerD == nil or d < peerD) then peer, peerD = cand, d end
          end
        end
      end
    end
  end
  if peer ~= nil then
    peerFac = read_prop_num(peer, 'Faction')
    peerEnemy = ask_enemy(t, peer)
  end
  log(string.format('charm: status %s target=%s | TargetIsEnemy(t->player)=%s | nearest=%s fac=%s TargetIsEnemy(t->nearest)=%s dist=%s',
    tostring(e.name), cur ~= nil and tostring(obj_name(cur)) or 'none', tostring(ask_enemy(t, player)),
    peer ~= nil and tostring(obj_name(peer)) or 'none', fname_of(peerFac), tostring(peerEnemy),
    peerD ~= nil and string.format('%.0f', peerD) or '-'))
end

-- pick the living creature nearest the camera-ray aim (any living UAI creature can be charmed now - no
-- servant-token requirement since nothing is summoned). Skips: dead, own followers/servants, the creature
-- we are already charming, and creatures still in the post-charm cooldown.
local function pick_aim_living(player)
  local aimPoint, hit, camDir = Host.trace_camera_aim(player, 4000.0)
  if aimPoint == nil or camDir == nil then return nil end
  local ploc = Host.get_player_loc(player)
  if ploc == nil then return nil end
  local okA, arr = pcall(FindAllOf, 'BP_UAI_Base_C')
  if not (okA and type(arr) == 'table') then return nil end
  local best, bestScore, bestInfo = nil, nil, nil
  local blockedName, blockedScore = nil, nil
  local now = os.time()
  for _, cand in ipairs(arr) do
    local a = unwrap(cand)
    if valid(a) and a ~= player then
      local dead = call_bool_fn(a, 'Is Dead')
      local inuse = false
      if M.charms ~= nil then
        for _, e in ipairs(M.charms) do
          if e.target == a then inuse = true; break end
        end
      end
      local cooling = false
      if M.charmCooldown ~= nil and M.charmCooldown[a] ~= nil then
        if now < M.charmCooldown[a] then cooling = true else M.charmCooldown[a] = nil end
      end
      if not inuse and dead ~= true and call_bool_fn(a, 'Is Entity Servant') ~= true and call_bool_fn(a, 'GetIsFollower') ~= true then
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
            if adist <= 1800.0 then
              if cooling then
                if blockedScore == nil or score < blockedScore then blockedName, blockedScore = short_name(a), score end
              elseif bestScore == nil or score < bestScore then
                best, bestScore = a, score
                bestInfo = string.format('%s (rayDist=%.0f aimDist=%.0f playerDist=%.0f)', short_name(a), perp, adist, pdist)
              end
            end
          end
        end
      end
    end
  end
  if best ~= nil then log('charm: aim pick ' .. tostring(bestInfo)) end
  return best, blockedName
end

-- the Faction byte (and GroupFaction byte) snapshot at cast + restore on end
local function restore_faction(e)
  local t = e.target
  if not valid(t) then return false, 'actor no longer valid' end
  local back = e.origFaction
  if back == nil then back = e.origBpi end
  if back ~= nil then write_prop_num(t, 'Faction', back) end
  if e.origGroupFaction ~= nil then write_prop_num(t, 'GroupFaction', e.origGroupFaction) end
  local okc = clear_target(t)
  local f = read_prop_num(t, 'Faction')
  local b = read_faction_bpi(t)
  return true, string.format('Faction=%s GetFaction_BPI=%s ClearTarget=%s TargetIsEnemy(target->player)=%s oldTarget=%s',
    fname_of(f), fname_of(b), tostring(okc), tostring(ask_enemy(t, M.player)), tostring(read_target_name(t)))
end

-- end one of OUR charmed creatures: restore its faction bytes (+ re-charm cooldown if alive)
local function expire_entry(e, why)
  if e == nil then return end
  local name = tostring(e.name)
  if not valid(e.target) then
    log(string.format('charm: ended (%s) %s - target actor no longer valid (nothing to restore)', tostring(why), name))
    return
  end
  if call_bool_fn(e.target, 'Is Dead') == true then
    -- v1.83: write the original faction bytes back on the corpse too (so a dead ex-charmed creature is not
    -- left Player-faction for Raise / loot / other creatures' scans); no re-charm cooldown
    local back = e.origFaction
    if back == nil then back = e.origBpi end
    if back ~= nil then write_prop_num(e.target, 'Faction', back) end
    if e.origGroupFaction ~= nil then write_prop_num(e.target, 'GroupFaction', e.origGroupFaction) end
    log(string.format('charm: ended (%s) %s - target died while charmed; faction written back (Faction=%s GetFaction_BPI=%s)',
      tostring(why), name, fname_of(read_prop_num(e.target, 'Faction')), fname_of(read_faction_bpi(e.target))))
    return
  end
  local ok, note = restore_faction(e)
  log(string.format('charm: ended (%s) %s - faction restored (%s) %s', tostring(why), name, tostring(ok), tostring(note)))
  local cd = tonumber(e.recharmSec) or RECHARM_COOLDOWN_SEC
  if cd > 0 and ok then
    M.charmCooldown = M.charmCooldown or {}
    M.charmCooldown[e.target] = os.time() + math.floor(cd + 0.5)
    log(string.format('charm: %s cannot be re-charmed for %.0fs (cooldown)', name, cd))
  end
end

-- used by Raise the Dead at the stock servant cap (raise.lua calls WI.Charm.release_oldest): ends our oldest
-- charm (restores its faction) to make room
function Charm.release_oldest()
  local list = M.charms
  if list ~= nil and #list > 0 then
    local old = table.remove(list, 1)
    expire_entry(old, 'released')
    return old
  end
  return nil
end

-- Charm.cast(spell): flip the living creature at the aim to the Player faction for durationSec (30 s default)
function Charm.cast(spell)
  local player = M.player
  if not valid(player) then log('charm: no player'); return end
  local spec = (spell and spell.charm) or {}
  local durationSec = tonumber(spec.durationSec) or 30.0
  local recharmSec = tonumber(spec.recharmCooldownSec) or RECHARM_COOLDOWN_SEC
  local maxActive = tonumber(spec.maxActive) or 1
  M.charms = M.charms or {}
  if #M.charms >= maxActive then
    local cur = M.charms[1]
    say(player, 'Charm: ' .. tostring(cur and cur.name or 'someone') .. ' is already charmed')
    log(string.format('charm: refused - already charming %s (%d/%d active)', tostring(cur and cur.name), #M.charms, maxActive))
    return
  end

  local target, blocked = pick_aim_living(player)
  if not (target and valid(target)) then
    if blocked ~= nil then
      say(player, 'Charm: ' .. tostring(blocked) .. ' is still recovering')
      log('charm: no target - ' .. tostring(blocked) .. ' is cooling down after a previous charm')
    else
      say(player, 'Charm: no living creature at your aim')
      log('charm: no target (no living charmable creature near the aim)')
    end
    return
  end
  local name = short_name(target)
  if call_bool_fn(target, 'Is Dead') == true then
    say(player, 'Charm: ' .. name .. ' is already dead')
    log('charm: target ' .. name .. ' is dead (IsDead=true) - use Raise the Dead')
    return
  end

  -- snapshot the Faction bytes + read the attitude before the flip
  local facBefore = read_prop_num(target, 'Faction')
  local grpBefore = read_prop_num(target, 'GroupFaction')
  local bpiBefore = read_faction_bpi(target)
  local enemyBefore = ask_enemy(target, player)
  local backBefore = ask_enemy(player, target)
  local oldTgt = read_target_name(target)
  log(string.format('charm: %s before flip - prop Faction=%s GroupFaction=%s | GetFaction_BPI=%s | TargetIsEnemy(target->player)=%s (player->target)=%s | old target=%s',
    name, fname_of(facBefore), fname_of(grpBefore), fname_of(bpiBefore), tostring(enemyBefore), tostring(backBefore), tostring(oldTgt)))
  if bpiBefore == PLAYER_FACTION then
    say(player, 'Charm: ' .. name .. ' is already on your side')
    log('charm: skipped ' .. name .. ' - already Player faction')
    return
  end

  -- flip to the Player faction (Faction + GroupFaction bytes)
  local w1 = write_prop_num(target, 'Faction', PLAYER_FACTION)
  local w2 = write_prop_num(target, 'GroupFaction', PLAYER_FACTION)
  local facAfter = read_prop_num(target, 'Faction')
  local grpAfter = read_prop_num(target, 'GroupFaction')
  local bpiAfter = read_faction_bpi(target)
  local clrT, clrH = clear_target(target)
  local enemyAfter = ask_enemy(target, player)
  local backAfter = ask_enemy(player, target)
  local okFlip = (bpiAfter == PLAYER_FACTION) or (bpiAfter == nil and facAfter == PLAYER_FACTION)
  log(string.format('charm: %s after flip - write Faction=%s GroupFaction=%s | prop Faction=%s GroupFaction=%s | GetFaction_BPI=%s | TargetIsEnemy(target->player)=%s (player->target)=%s | ClearTarget=%s ClearThreat=%s -> %s',
    name, tostring(w1), tostring(w2), fname_of(facAfter), fname_of(grpAfter), fname_of(bpiAfter),
    tostring(enemyAfter), tostring(backAfter), tostring(clrT), tostring(clrH), okFlip and 'FLIPPED' or 'FLIP FAILED'))
  if not okFlip then
    write_prop_num(target, 'Faction', facBefore or bpiBefore)
    write_prop_num(target, 'GroupFaction', grpBefore)
    say(player, 'Charm: ' .. name .. ' resisted the charm')
    log('charm: faction flip FAILED for ' .. name .. ' - originals restored, no charm applied')
    return
  end

  local entry = {
    target = target, name = name,
    expireAt = os.time() + math.floor(durationSec + 0.5), expireIn = durationSec,
    origFaction = facBefore, origGroupFaction = grpBefore, origBpi = bpiBefore,
    recharmSec = recharmSec,
    nudgeRadius = tonumber(spec.nudgeRadius) or 3000.0,
    nudgeIntervalSec = tonumber(spec.nudgeIntervalSec) or 1.0,
    statusLogSec = tonumber(spec.statusLogSec) or 2.0,
  }
  M.charms[#M.charms + 1] = entry

  say(player, string.format('Charmed: %s (%ds)', name, math.floor(durationSec + 0.5)))
  log(string.format('charm: OK %s -> Faction flipped to %s for %.0fs (charmed %d/%d active; same actor - no spawn, HP kept)',
    name, fname_of(bpiAfter or facAfter), durationSec, #M.charms, maxActive))
  -- v1.80 nudge chain: clear aggro again (the flip's clear can be raced by a queued attack) + force a nearby enemy
  pcall(nudge_entry, entry, 'cast')
  local nsec = tonumber(spec.nudgeIntervalSec) or 1.0
  entry.nextNudgeAt = os.time() + math.max(1, math.floor(nsec + 0.5))
  entry.nextStatusAt = os.time() + 1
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

-- also pause expiry while the player is IN AN ADULT SCENE (AC_Sex component on the player or the controller)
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

-- Charm.tick(): expire our charmed creatures (restore faction + cooldown); paused while a UI is open or the
-- player is in a scene, and the paused time is added back to expireAt when it resumes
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
    -- v1.82 (user 2026-12-30: "just lower cd so i dont have to dodge for 30s if the charm gets one-shot"):
    -- when the charmed creature DIES (or vanishes) end the charm at once and free the slot - no waiting for
    -- the 30 s timer (before, the dead target kept the cap occupied until expireAt; `already charming X`).
    local t = e.target
    local alive = valid(t) and call_bool_fn(t, 'Is Dead') ~= true
    if not alive then
      local why = valid(t) and 'died' or 'gone'
      expire_entry(e, why)
      if M.player and valid(M.player) then
        say(M.player, tostring(e.name) .. (why == 'died' and ' has fallen - you can charm again' or ' is gone - you can charm again'), 2.5)
      end
    elseif now >= e.expireAt then
      expire_entry(e, 'expired')
      if M.player and valid(M.player) then say(M.player, tostring(e.name) .. ' shakes off the charm', 2.5) end
    else
      keep[#keep + 1] = e
      -- v1.80: periodic nudge (clear aggro + force nearest enemy) + diagnostic status line
      if e.nextNudgeAt == nil then e.nextNudgeAt = now + 1 end
      if now >= e.nextNudgeAt then
        local nsec = tonumber(e.nudgeIntervalSec) or 1.0
        e.nextNudgeAt = now + math.max(1, math.floor(nsec + 0.5))
        pcall(nudge_entry, e, 'tick')
      end
      local ssec = tonumber(e.statusLogSec) or 2.0
      if ssec > 0 then
        if e.nextStatusAt == nil then e.nextStatusAt = now + 1 end
        if now >= e.nextStatusAt then
          e.nextStatusAt = now + math.max(1, math.floor(ssec + 0.5))
          pcall(status_entry, e)
        end
      end
    end
  end
  M.charms = keep
end

-- called from main.lua when the player actor is re-created (level/area transition): restore the faction of any
-- tracked creature still valid and reset the list (nothing is left summoned - there is no summon any more)
function Charm.on_level_change(player)
  local list = M.charms
  if list == nil or #list == 0 then M.charms = {}; M.charmPauseAt = nil; return end
  for _, e in ipairs(list) do
    if valid(e.target) then
      local ok, note = restore_faction(e)
      log(string.format('charm: level change - restored faction on %s ok=%s %s', tostring(e.name), tostring(ok), tostring(note)))
    end
  end
  log(string.format('charm: level/player change - cleared %d charmed creature(s)', #list))
  M.charms = {}
  M.charmCooldown = {}
  M.charmPauseAt = nil
end

return Charm

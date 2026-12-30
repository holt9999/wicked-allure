-- ===========================================================================
-- MODULE: ReturnHome (v0.86 user spell idea "return home"; v0.87 dungeon workaround; v0.90 calm allies; v0.92 bed
--   preference; v0.94 exit = doorway actor itself + bed list diagnostics) — teleports the caster to their bed at
--   home. When the caster is NOT in the home area (no bed in this level, e.g. inside a dungeon = another level)
--   it teleports them to the area EXIT / level-transition doorway; the transition then happens there (walk
--   through / it may trigger right away). v0.94 (user: dungeon exit "caused a respawn inside the dungeon" after
--   the v0.92 clearance spot) teleports straight onto the exit doorway actor's own location instead of a spot
--   180 cm around it (a rim spot could end up on the wrong side of the transition trigger).
--   Home = a bed in THIS level: BP_BuildingComponent_Furniture_Bed_C / ..._Double_Bed_C → BPI_RespawnPoint
--   GetRespawnTransform_BPI. v0.92/v0.94 (user: "first time i used return home after exiting dungeon i went to
--   game start"): the bed's own respawn transform is ALWAYS the destination (nearest bed to the player);
--   BP_PlayerController.RespawnPoint is only logged for diagnostics — it can hold the default game start.
--   After every teleport: clear_ally_aggro(player) drops the AI target/threat of followers/servants near the
--   player that still had an old fight target (v0.90).
--   Teleport: pc:TeleportPlayer(Destination vector); fallback player:K2_TeleportTo(loc, rot).
--   Logs tagged `return_home: ...`.
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx, obj_name = Host.valid, Host.unwrap, Host.idx, Host.obj_name
local ReturnHome = {}

-- level-transition actor classes that can serve as the way out of a dungeon / away area
local EXIT_CLASSES = {
  'BP_LevelTransitionActor_C',
  'BP_Doorway_LevelTransition_C',
  'BP_DoorwayTall_LevelTransition_C',
  'BP_HugeDoorway_LevelTransition_C',
  'BP_HallwayPortal_LevelTransition_C',
  'BP_CryptDoorway_LevelTransition_C',
  'BP_LevelTransition_Mine_C',
  'BP_LevelPortal_Magic_C',
}

local function hint(player, text)
  pcall(function() Host.hint(player, text, 3.0) end)
end

-- read an FTransform-shaped value (table or wrapper) -> { X, Y, Z } or nil
local function read_transform(t)
  if t == nil then return nil end
  local tr = idx(t, 'Translation')
  if tr == nil then return nil end
  local x, y, z = tonumber(idx(tr, 'X')), tonumber(idx(tr, 'Y')), tonumber(idx(tr, 'Z'))
  if x == nil or y == nil or z == nil then return nil end
  return { X = x, Y = y, Z = z }
end

local function is_zero(l)
  return l == nil or (math.abs(l.X) < 1.0 and math.abs(l.Y) < 1.0 and math.abs(l.Z) < 1.0)
end

local function dist3(a, b)
  if a == nil or b == nil then return 1e9 end
  local dx, dy, dz = a.X - b.X, a.Y - b.Y, a.Z - b.Z
  return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- BP bool-returning function with an out param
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
    return v
  end
  local ok2, ret2 = pcall(function() return obj[fname](obj) end)
  if ok2 then return unwrap(ret2) end
  return nil
end

local function read_target_of(a)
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

-- v0.90: calm our returned allies - every follower/servant near the player that still has an AI target gets its
-- target + threat cleared so it stays home instead of running back to the old fight.
local function clear_ally_aggro(player)
  local ploc = Host.get_player_loc(player)
  local okA, arr = pcall(FindAllOf, 'BP_UAI_Base_C')
  if not (okA and type(arr) == 'table') then return 0 end
  local n = 0
  for _, cand in ipairs(arr) do
    local a = unwrap(cand)
    if valid(a) and a ~= player then
      local fol = call_bool_fn(a, 'GetIsFollower')
      local srv = call_bool_fn(a, 'Is Entity Servant')
      if fol == true or srv == true then
        local l = Host.get_player_loc(a)
        local near = true
        if l ~= nil and ploc ~= nil then near = dist3(l, ploc) <= 8000.0 end
        if near then
          local tgt = read_target_of(a)
          if tgt ~= nil then
            local o1, o2 = {}, {}
            local ok1 = pcall(function() return a:ClearTargetActor_BPI(o1) end)
            local ok2 = pcall(function() return a:ClearThreatActor_BPI(o2) end)
            n = n + 1
            log(string.format('return_home: ally %s calmed - had target %s -> ClearTargetActor_BPI ok=%s | ClearThreatActor_BPI ok=%s',
              tostring(obj_name(a)), tostring(obj_name(tgt)), tostring(ok1), tostring(ok2)))
          end
        end
      end
    end
  end
  if n > 0 then log(string.format('return_home: calmed %d returned ally/allies (target + threat cleared)', n)) end
  return n
end

-- the controller's saved respawn transform (diagnostics only in v0.94)
local function respawn_point_from_pc(pc)
  if not valid(pc) then return nil end
  local raw = nil
  pcall(function() raw = unwrap(idx(pc, 'RespawnPoint')) end)
  local l = read_transform(raw)
  if is_zero(l) then return nil, l end
  return l
end

-- beds in this level: nearest to the player (its GetRespawnTransform_BPI is the home point) + all bed positions
-- for the diagnostic line + whether any bed stands near the saved RespawnPoint
local function bed_home(player, rp, nearRadius)
  local ploc = Host.get_player_loc(player)
  local best, bestD, nearRp, count, list = nil, nil, false, 0, {}
  local rpBest, rpBestD = nil, nil -- v1.64b: bed nearest to the saved RespawnPoint (if any bed is near it)
  for _, cls in ipairs({ 'BP_BuildingComponent_Furniture_Bed_C', 'BP_BuildingComponent_Furniture_Double_Bed_C' }) do
    local okA, arr = pcall(FindAllOf, cls)
    if okA and type(arr) == 'table' then
      for _, cand in ipairs(arr) do
        local bed = unwrap(cand)
        if valid(bed) then
          local out = {}
          local okT = pcall(function() return bed:GetRespawnTransform_BPI(out) end)
          local l = okT and (read_transform(out.Transform or out)) or nil
          if l ~= nil and not is_zero(l) then
            count = count + 1
            local rpDist = (rp ~= nil) and dist3(l, rp) or nil
            local near = (rpDist ~= nil and rpDist <= (nearRadius or 1500.0))
            if near then
              nearRp = true
              if rpBestD == nil or rpDist < rpBestD then
                rpBest = { loc = l, name = tostring(obj_name(bed)), actor = bed, dist = dist3(Host.get_player_loc(bed), ploc), rpDist = rpDist }
                rpBestD = rpDist
              end
            end
            local d = dist3(Host.get_player_loc(bed), ploc)
            list[#list + 1] = { name = tostring(obj_name(bed)), loc = l, dist = d, nearRp = near }
            if bestD == nil or d < bestD then
              best, bestD = { loc = l, name = tostring(obj_name(bed)), actor = bed, dist = d }, d
            end
          end
        end
      end
    end
  end
  return best, bestD, nearRp, count, list, rpBest, rpBestD
end

-- nearest level-transition actor in the current level (the way out of a dungeon / away area)
local function nearest_exit(player)
  local ploc = Host.get_player_loc(player)
  local best, bestD = nil, nil
  local seen = {}
  for _, cls in ipairs(EXIT_CLASSES) do
    local okA, arr = pcall(FindAllOf, cls)
    if okA and type(arr) == 'table' then
      for _, cand in ipairs(arr) do
        local a = unwrap(cand)
        if valid(a) and not seen[a] then
          seen[a] = true
          local l = Host.get_player_loc(a)
          if l ~= nil and not is_zero(l) then
            local d = dist3(l, ploc)
            if bestD == nil or d < bestD then
              best, bestD = { actor = a, loc = l, name = tostring(obj_name(a)) }, d
            end
          end
        end
      end
    end
  end
  return best, bestD
end

local function teleport(player, pc, loc)
  local dest = { X = loc.X, Y = loc.Y, Z = loc.Z }
  if valid(pc) then
    local fn = pc.TeleportPlayer
    if fn ~= nil then
      local ok, err = pcall(function() fn(pc, dest) end)
      if ok then return true, 'pc:TeleportPlayer' end
      log('return_home: TeleportPlayer error: ' .. tostring(err))
    end
  end
  local ok2, res = pcall(function()
    return player:K2_TeleportTo(dest, { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 })
  end)
  if ok2 then return true, 'player:K2_TeleportTo' end
  return false, tostring(res)
end

function ReturnHome.cast(spell)
  local player = M.player
  if not valid(player) then log('return_home: no player'); return end
  local spec = (spell and spell.return_home) or {}
  local cd = tonumber(spec.cooldownSec) or 30.0
  local exitCd = tonumber(spec.exitCooldownSec) or 3.0
  local now = os.clock()
  if M.returnHomeNext ~= nil and now < M.returnHomeNext then
    local left = math.ceil(M.returnHomeNext - now)
    hint(player, string.format('Return Home: recovering (%ds)', left))
    log(string.format('return_home: cooling down (%ds left)', left))
    return
  end
  local pc = unwrap(Host.call_first(player, { 'GetController' }))
  if not valid(pc) then pc = unwrap(idx(player, 'Controller')) end

  local rp = valid(pc) and respawn_point_from_pc(pc) or nil
  local bed, bedD, nearRp, bedCount, bedList, rpBed, rpBedD = bed_home(player, rp, tonumber(spec.bedNearRadius) or 1500.0)
  -- v1.64b (live test 2026-12-29: Return Home teleported to the Sanctuary bed instead of home): with more than
  -- one bed in the level, the bed nearest to the saved RespawnPoint is HOME; the nearest-bed-to-player rule is
  -- only the fallback when no bed stands near the RespawnPoint (e.g. RespawnPoint = default game start).
  local homeBy = 'nearest bed to player'
  local noHome = false
  if rpBed ~= nil and spec.preferRespawnBed ~= false then
    bed, bedD = rpBed, rpBedD
    homeBy = string.format('bed near RespawnPoint (%.0f cm)', rpBedD or -1)
  elseif spec.preferRespawnBed ~= false and rp == nil and (tonumber(bedCount) or 0) > 0 then
    -- v1.64b (user: teleporting to another bed "could be used as a discovery exploit"): no saved RespawnPoint
    -- (never slept) + beds exist in this level -> don't grab an arbitrary (possibly undiscovered) bed.
    noHome = true
  end
  local bedTxt = {}
  for i, b in ipairs(bedList or {}) do
    if i > 4 then break end
    bedTxt[#bedTxt + 1] = string.format('%s@%.0f,%.0f,%.0f d=%.0f%s', b.name, b.loc.X, b.loc.Y, b.loc.Z, b.dist or -1,
      b.nearRp and ' nearRp' or '')
  end
  log(string.format('return_home: home check - RespawnPoint=%s beds_here=%d nearest_bed_dist=%s nearRespawn=%s | beds: %s',
    rp ~= nil and string.format('%.0f,%.0f,%.0f', rp.X, rp.Y, rp.Z) or 'none', tonumber(bedCount) or 0,
    bedD ~= nil and string.format('%.0f', bedD) or 'n/a', tostring(nearRp), #bedTxt > 0 and table.concat(bedTxt, ' ; ') or 'none'))

  if noHome then
    hint(player, 'Return Home: no home set - sleep in a bed first')
    log(string.format('return_home: no saved RespawnPoint and %d bed(s) here - no home (not teleporting to an arbitrary bed); sleep in a bed first', tonumber(bedCount) or 0))
    return
  end

  -- v0.94 / v1.64b: a bed in THIS level = home is here; the bed's own respawn transform is the destination.
  -- v1.64b: prefer the bed that stands near the saved RespawnPoint (that is HOME; with several beds in a level
  -- the nearest-to-player rule teleported to the Sanctuary bed in the live 2026-12-29 test); nearest-to-player
  -- remains the fallback when the RespawnPoint is set but no bed is near it (stale respawn saves).
  if bed ~= nil then
    local loc = bed.loc
    local src = 'bed ' .. tostring(bed.name)
    local ok, how = teleport(player, pc, loc)
    if not ok then
      hint(player, 'Return Home: teleport failed (see log)')
      log('return_home: teleport FAILED: ' .. tostring(how))
      return
    end
    local cm = unwrap(idx(player, 'CharacterMovement'))
    if valid(cm) then pcall(function() cm:StopMovementImmediately() end) end
    pcall(clear_ally_aggro, player) -- v0.90: returned allies drop their old fight target
    M.returnHomeNext = now + cd
    hint(player, 'Returned home')
    log(string.format('return_home: teleported home to %.0f,%.0f,%.0f via %s (source=%s, chosen by %s) cooldown=%ds',
      loc.X, loc.Y, loc.Z, tostring(how), tostring(src), tostring(homeBy), math.floor(cd + 0.5)))
    if WI.Events and WI.Events.emit then WI.Events.emit('cast', { spellId = spell and spell.id or 'return_home' }) end
    return
  end

  -- away from home (no bed in this level): go to the area exit doorway itself; walk through / transition
  local ex, exD = nearest_exit(player)
  if ex ~= nil then
    -- v0.94: straight onto the doorway actor's location (the transition trigger / doorway centre) instead of a
    -- rim spot around it (a rim spot could end up on the wrong side of the trigger -> "respawn inside the dungeon")
    local dest = { X = ex.loc.X, Y = ex.loc.Y, Z = ex.loc.Z + 5.0 }
    local ok, how = teleport(player, pc, dest)
    if not ok then
      hint(player, 'Return Home: teleport failed (see log)')
      log('return_home: exit teleport FAILED: ' .. tostring(how))
      return
    end
    local cm = unwrap(idx(player, 'CharacterMovement'))
    if valid(cm) then pcall(function() cm:StopMovementImmediately() end) end
    pcall(clear_ally_aggro, player)
    M.returnHomeNext = now + exitCd
    hint(player, "Away from home - moved to the area exit. Walk through it, then cast again.")
    log(string.format('return_home: away from home -> area exit %s at %.0f,%.0f,%.0f -> teleported to %.0f,%.0f,%.0f via %s (source=exit, spot=actor) cooldown=%ds',
      tostring(ex.name), ex.loc.X, ex.loc.Y, ex.loc.Z, dest.X, dest.Y, dest.Z, tostring(how), math.floor(exitCd + 0.5)))
    if WI.Events and WI.Events.emit then WI.Events.emit('cast', { spellId = spell and spell.id or 'return_home' }) end
    return
  end

  if rp == nil then
    hint(player, 'Return Home: no home set - sleep in a bed first')
    log('return_home: no home set (pc.RespawnPoint zero/absent, no bed here, no area exit found)')
  else
    hint(player, 'Return Home: away from home - no area exit found here')
    log(string.format('return_home: away from home, no area exit actor found in this level (RespawnPoint %.0f,%.0f,%.0f, beds here: %s)',
      rp.X, rp.Y, rp.Z, tostring(bed ~= nil)))
  end
end

return ReturnHome

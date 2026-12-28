-- ===========================================================================
-- MODULE: Graverobber (v1.153) — Weapon_Graverobber: on-kill chance to auto-cast Raise Dead
--   Weapon_Graverobber is a DT_Items row added by wi_patch.json (clone of Weapon_BlackSteelGreatsword with
--   Stormbringer-style stats + Workbench recipe). It is an ordinary melee greatsword; this module watches for
--   characters DOWNED while the player wields it (hook BP_Character_Base_C:On Downed — verified v0.13: fires for
--   NPCs at HP 0 with (self, ByWhom=BP_PlayerController_C, ByWhat=BP_Character_Player_C)).
--   If the player scored the kill with Graverobber equipped: roll `chance` -> queue the dead enemy; after a short
--   delay (downed -> dead) call Raise.cast(reanimate, target) (raise.lua). All the Reanimate rules apply:
--   stock servant cap (refuse/release OUR oldest raised), raisable creature types only, 30 s, never touches the
--   player's own followers. Config: Registry.GRAVEROBBER (row / chance / delayTicks / timeoutTicks).
--   Ticked from the main 10 Hz tick (Graverobber.tick).
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, obj_name, read_held = Host.valid, Host.unwrap, Host.obj_name, Host.read_held
local Graverobber = {}

local BASE = '/Game/EasySurvivalRPG/Blueprints/Characters/Base/BP_Character_Base.BP_Character_Base_C:'
local S = { hooksDone = false, pending = nil }

local function cfg()
  return (WI.Registry and WI.Registry.GRAVEROBBER) or {}
end

-- 'Is Dead' is a BP bool function whose result may arrive as the return value or an out param (see raise.lua)
local function is_dead(actor)
  if not valid(actor) then return nil end
  local out = {}
  local ok, ret = pcall(function() return actor['Is Dead'](actor, out) end)
  if ok then
    local v = unwrap(ret)
    if type(v) == 'boolean' then return v end
    if type(v) == 'table' then v = unwrap(v.Result) end
    if type(v) == 'boolean' then return v end
    for _, val in pairs(out) do
      local u = unwrap(val)
      if type(u) == 'boolean' then return u end
    end
  end
  local ok2, ret2 = pcall(function() return actor['Is Dead'](actor) end)
  if ok2 then
    local u = unwrap(ret2)
    if type(u) == 'boolean' then return u end
  end
  return nil
end

local function on_downed(Context, ByWhom, ByWhat)
  local ok, err = pcall(function()
    local target = unwrap(Context)
    if not valid(target) then return end
    local player = M.player
    if not valid(player) then return end
    local c = cfg()
    local row = c.row or 'Weapon_Graverobber'
    local hrow, _, equipped = read_held(player)
    if not (equipped and hrow == row) then return end -- only kills while Graverobber is the weapon in hand
    -- the kill must come from the player (ByWhat = killer character, ByWhom = killer controller)
    local byWhat, byWhom = unwrap(ByWhat), unwrap(ByWhom)
    local pn = tostring(obj_name(player))
    local killerName = byWhat ~= nil and tostring(obj_name(byWhat)) or ''
    local ctlName = byWhom ~= nil and tostring(obj_name(byWhom)) or ''
    local playerKill = (byWhat == player) or killerName == pn
    if not playerKill and byWhom ~= nil then
      local pc = unwrap(Host.call_first(player, { 'GetController' }))
      if not valid(pc) then pc = unwrap(Host.idx(player, 'Controller')) end
      if valid(pc) and (byWhom == pc or ctlName == tostring(obj_name(pc))) then playerKill = true end
    end
    if not playerKill then return end
    local name = tostring(obj_name(target))
    local chance = tonumber(c.chance) or 0.25
    local roll = math.random()
    if roll < chance then
      local now = M.ticks or 0
      local delay = tonumber(c.delayTicks) or 3
      local timeout = tonumber(c.timeoutTicks) or 30
      S.pending = { actor = target, name = name, at = now + delay, untilTick = now + timeout }
      log(string.format('graverobber: %s slain with %s -> roll %.2f < %.2f -> Raise Dead queued', name, row, roll, chance))
    else
      log(string.format('graverobber: %s slain with %s -> roll %.2f >= %.2f -> no proc', name, row, roll, chance))
    end
  end)
  if not ok then log('graverobber hook err: ' .. tostring(err)) end
end

local function install_hooks()
  if S.hooksDone then return end
  S.hooksDone = true
  local ok = pcall(RegisterHook, BASE .. 'On Downed', on_downed)
  log('graverobber: hook On Downed registered=' .. tostring(ok))
  if not ok then
    local ok2 = pcall(RegisterHook, BASE .. 'OnDowned', on_downed)
    log('graverobber: hook OnDowned fallback registered=' .. tostring(ok2))
  end
end

-- 10 Hz (main tick): register the death hook once; process a queued proc when the victim is dead
function Graverobber.tick()
  local player = M.player
  if not valid(player) then return end
  install_hooks()
  local p = S.pending
  if p == nil then return end
  local now = M.ticks or 0
  if now < p.at then return end
  if not valid(p.actor) then
    S.pending = nil
    log('graverobber: proc target gone (' .. tostring(p.name) .. ')')
    return
  end
  local dead = is_dead(p.actor)
  if dead == true then
    S.pending = nil
    local spell = WI.Registry and WI.Registry.SPELLS and WI.Registry.SPELLS.reanimate
    if WI.Raise and WI.Raise.cast and spell then
      log('graverobber: proc -> Raise Dead on ' .. tostring(p.name))
      local ok, err = pcall(WI.Raise.cast, spell, p.actor)
      if not ok then log('graverobber: raise error: ' .. tostring(err)) end
    end
    return
  end
  if dead == false and now < (p.untilTick or now) then return end -- wait for downed -> dead
  S.pending = nil
  log('graverobber: proc target ' .. tostring(p.name) .. ' never registered dead (IsDead=' .. tostring(dead) .. ')')
end

return Graverobber

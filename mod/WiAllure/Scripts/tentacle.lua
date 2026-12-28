-- ===========================================================================
-- MODULE: Tentacle (release v0.1) — Tentacle Bloom: spawns the game's own BP_TentacleFlower at the
--   camera-ray aim point (same spawn that was verified as the F2 dev probe, v1.82: actor appears,
--   is interactable, triggers the tentacle scene). 10 s cooldown / max 3 alive (Registry spell fields
--   cooldownTicks / maxAlive). Called from Projectiles.cast for spells with kind == 'tentacle'.
--   Ticked by CastController gate -> Projectiles.cast -> here. No persistent state besides M.tentacle*.
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, obj_name = Host.valid, Host.unwrap, Host.obj_name
local Tentacle = {}

local CLASS_PATH = '/Game/EasySurvivalRPG/Blueprints/InteractionObjects/Collectable/BP_TentacleFlower'

local function live_flowers()
  M.tentacleActors = M.tentacleActors or {}
  local keep = {}
  for _, a in ipairs(M.tentacleActors) do
    if valid(a) then keep[#keep + 1] = a end
  end
  M.tentacleActors = keep
  return keep
end

function Tentacle.cast(spell)
  local player = M.player
  if not valid(player) then log('tentacle: no player'); return end
  local cooldown = tonumber(spell and spell.cooldownTicks) or 100
  local maxAlive = tonumber(spell and spell.maxAlive) or 3
  local live = live_flowers()
  if #live >= maxAlive then
    log(string.format('cast: Tentacle Bloom refused - %d/%d flowers already out', #live, maxAlive))
    pcall(function() Host.hint(player, 'Tentacle Bloom: too many flowers out', 2.5) end)
    return
  end
  M.tentacleNextTick = M.tentacleNextTick or 0
  if (M.ticks or 0) < M.tentacleNextTick then
    if (M.ticks or 0) >= (M.tentacleDenyLogTick or -100) + 10 then
      M.tentacleDenyLogTick = M.ticks
      log(string.format('cast: Tentacle Bloom cooldown (%.1fs left)', (M.tentacleNextTick - (M.ticks or 0)) / 10))
      pcall(function() Host.hint(player, 'Tentacle Bloom: cooling down', 1.5) end)
    end
    return
  end
  local target = Host.trace_camera_aim(player, 4000.0)
  if target == nil then log('tentacle: aim trace returned no point'); return end
  local full = Host.resolve_class(CLASS_PATH)
  if full == nil then log('tentacle: class path not resolved'); return end
  local cls = nil
  local okf, f = pcall(StaticFindObject, full)
  if okf and f ~= nil and valid(f) then cls = f end
  if cls == nil then
    local okl, r = pcall(LoadAsset, full)
    if okl and r ~= nil and valid(r) then cls = r end
  end
  if cls == nil then log('tentacle: class object not found (StaticFindObject + LoadAsset failed)'); return end
  local okw, world = pcall(function() return player:GetWorld() end)
  world = unwrap(world)
  if not (okw and valid(world)) then log('tentacle: no world'); return end
  local loc = { X = target.X, Y = target.Y, Z = target.Z + 5.0 }
  local ok, actor = pcall(function() return world:SpawnActor(cls, loc, { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }) end)
  actor = ok and unwrap(actor) or actor
  if ok and valid(actor) then
    live_flowers()
    M.tentacleActors[#M.tentacleActors + 1] = actor
    M.tentacleNextTick = (M.ticks or 0) + cooldown
    local row = Host.read_held(player)
    log(string.format('cast: %s -> Tentacle Bloom at %.0f,%.0f,%.0f (%d/%d active, next in %.0fs)',
      tostring(row), loc.X, loc.Y, loc.Z, #M.tentacleActors, maxAlive, cooldown / 10))
    if WI.Events and WI.Events.emit then WI.Events.emit('cast', { spellId = 'tentacle', row = row }) end
  else
    log('tentacle: spawn FAILED -> ' .. tostring(actor))
  end
end

return Tentacle

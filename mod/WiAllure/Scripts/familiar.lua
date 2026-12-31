-- ===========================================================================
-- MODULE: Familiar (v0.83) — companion Fireball caster.
--   Goal (user): an Isabell look-alike human follower (customizable slave) that casts Fireball at hostiles.
--   The game's human followers (BP_UAI_Customized_Slave_C -> ...Human_Female_C -> ...Human_Base_C -> UAI_Base)
--   only fight in melee, so this module does the ranged part for them: every cooldownSec a human follower
--   (GetIsFollower or Is Entity Servant) that has a living enemy within range throws one real
--   BP_Projectile_Fireball_C from her hand at the enemy's capsule centre (Projectiles.companion_fire ->
--   the same spawn_ball the player's spells use: real game projectile, burn hit hook, cleanup tracker).
--   F12 toggles ON/OFF live (default Registry.FAMILIAR.enabled). Config: Registry.FAMILIAR.
--   Logs tagged `familiar: ...`.
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx, obj_name = Host.valid, Host.unwrap, Host.idx, Host.obj_name
local Familiar = {}

local DEFAULTS = {
  enabled = true, humanOnly = true, cooldownSec = 2.5, range = 2500.0, minRange = 200.0,
  speed = 1500.0, baseDamage = 22.0, ttlSec = 4.0, hint = false,
  requireLineOfSight = true, requireAggro = true, losToleranceCm = 90.0, -- v0.89: no more shooting through walls / at unaware creatures
}

local function cfg()
  local o = {}
  for k, v in pairs(DEFAULTS) do o[k] = v end
  for k, v in pairs((WI.Registry and WI.Registry.FAMILIAR) or {}) do o[k] = v end
  return o
end

local function short_name(a)
  local s = tostring(obj_name(a))
  return s:match('^([^%s/]+)') or s
end

-- BP bool-returning function with an out param (same shape as charm.lua call_bool_fn)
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

-- TargetIsEnemy_BPI(TargetActor, out Result) — same call shape as statuses.lua ask_enemy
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

-- v0.89: two Lua handles of one UObject needn't compare equal -> compare addresses
local function same_obj(a, b)
  if not (valid(a) and valid(b)) then return false end
  if a == b then return true end
  local aa, ab = nil, nil
  pcall(function() aa = a:GetAddress() end)
  pcall(function() ab = b:GetAddress() end)
  return aa ~= nil and aa == ab
end

-- the actor a creature is currently fighting: BP_Character_Base:GetTargetActor / Get Target (out 'Target')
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

-- v0.89: clear line from the follower's hand to the target's aim point? (Kismet line trace, same call shape as
-- Host.trace_camera_aim). Returns true when nothing blocks the shot (or when tracing isn't available).
local function has_line_of_sight(caster, target, origin, aim, c)
  local okU, UEHelpers = pcall(require, 'UEHelpers')
  if not (okU and type(UEHelpers) == 'table') then return true end
  local ksl = nil
  pcall(function() ksl = UEHelpers.GetKismetSystemLibrary() end)
  if not valid(ksl) then return true end
  local hit = {}
  local okT, wasHit = pcall(function()
    return ksl:LineTraceSingle(caster, { X = origin.X, Y = origin.Y, Z = origin.Z }, { X = aim.X, Y = aim.Y, Z = aim.Z }, 0, false, { caster }, 0, hit, true,
      { R = 0, G = 0, B = 0, A = 0 }, { R = 0, G = 0, B = 0, A = 0 }, 0.0)
  end)
  if not okT or not wasHit then return true end
  -- the hit actor: if it IS the target, the shot is clear (capsule edge grazed before the aim point)
  local ha = unwrap(idx(hit, 'Actor')) or unwrap(idx(hit, 'HitActor'))
  if same_obj(ha, target) then return true end
  local loc = Host.vec_table(idx(hit, 'Location')) or Host.vec_table(idx(hit, 'ImpactPoint'))
  if loc == nil then return true end
  local hx, hy, hz = loc.X - aim.X, loc.Y - aim.Y, loc.Z - aim.Z
  local miss = math.sqrt(hx * hx + hy * hy + hz * hz)
  return miss <= (tonumber(c.losToleranceCm) or 90.0)
end

-- aim point of a character: capsule centre minus 28% of the half height (lockon.lua v0.56 bias); actor loc fallback
local function aim_point(a)
  local cc = nil
  pcall(function() cc = unwrap(Host.call_first(a, { 'GetCapsuleComponent' })) end)
  if not valid(cc) then pcall(function() cc = unwrap(idx(a, 'CapsuleComponent')) end) end
  if valid(cc) then
    local l = Host.vec_table(Host.unwrap(Host.call_first(cc, { 'K2_GetComponentLocation', 'GetComponentLocation' })))
    if l ~= nil then
      local hh = nil
      pcall(function() hh = tonumber(Host.unwrap(Host.call_first(cc, { 'GetScaledCapsuleHalfHeight', 'GetUnscaledCapsuleHalfHeight' }))) end)
      local bias = (hh ~= nil and hh > 0) and (hh * 0.28) or 15.0
      return { X = l.X, Y = l.Y, Z = l.Z - bias }
    end
  end
  local l = Host.get_player_loc(a)
  if l ~= nil then return { X = l.X, Y = l.Y, Z = l.Z - 10.0 } end
  return nil
end

-- muzzle: the follower's casting hand socket (hand_r / hand_l) if the mesh has one, else chest height;
-- pushed 35 cm toward the aim so the sphere never overlaps the caster
local function muzzle(caster, aim)
  local loc = Host.get_player_loc(caster)
  if loc == nil then return nil end
  local point = { X = loc.X, Y = loc.Y, Z = loc.Z + 55.0 }
  local mesh = unwrap(idx(caster, 'Mesh'))
  if not valid(mesh) then pcall(function() mesh = unwrap(Host.call_first(caster, { 'GetMesh' })) end) end
  if valid(mesh) then
    for _, sock in ipairs({ 'hand_r', 'hand_l' }) do
      local okS, sl = pcall(function() return mesh:GetSocketLocation(FName(sock)) end)
      local t = okS and Host.vec_table(Host.unwrap(sl)) or nil
      if t ~= nil and (t.X ~= 0 or t.Y ~= 0 or t.Z ~= 0) then
        point = { X = t.X, Y = t.Y, Z = t.Z }
        break
      end
    end
  end
  local dx, dy, dz = aim.X - point.X, aim.Y - point.Y, aim.Z - point.Z
  local l = math.sqrt(dx * dx + dy * dy + dz * dz)
  if l > 1.0 then
    point.X = point.X + dx / l * 35.0
    point.Y = point.Y + dy / l * 35.0
    point.Z = point.Z + dz / l * 15.0
  end
  return point
end

-- v0.85: full asset path for LoadAsset (needs the .AssetName suffix)
local function asset_path(p)
  if p == nil or p == '' then return nil end
  if p:find('%.') then return p end
  return p .. '.' .. (p:match('([^/]+)$') or p)
end

-- v0.85: play the cast animation on the follower's mesh when she throws a fireball. Tries the anim slot the
-- player's own staff cast uses (DefaultSlot dynamic montage, same call shape as the player's attack anims);
-- falls back to single-node PlayAnimation. Returns ok, how.
local function play_cast_anim(f, c)
  if c.castAnimOn == false then return false, 'off' end
  local path = asset_path(c.castAnim)
  if path == nil then return false, 'no castAnim configured' end
  local okL, seq = pcall(LoadAsset, path)
  seq = okL and unwrap(seq) or nil
  if not valid(seq) then return false, 'anim asset load failed: ' .. tostring(path) end
  local mesh = nil
  pcall(function() mesh = unwrap(idx(f, 'Mesh')) end)
  if not valid(mesh) then pcall(function() mesh = unwrap(Host.call_first(f, { 'GetMesh' })) end) end
  if not valid(mesh) then return false, 'no mesh' end
  local inst = nil
  pcall(function() inst = unwrap(Host.call_first(mesh, { 'GetAnimInstance' })) end)
  if valid(inst) then
    local blend = tonumber(c.castAnimBlend) or 0.15
    local called, montage = pcall(function()
      return inst:PlaySlotAnimationAsDynamicMontage(seq, FName('DefaultSlot'), blend, 0.25, 1.0, 1, -1.0, 0.0)
    end)
    if called and valid(unwrap(montage)) then return true, 'slot DefaultSlot' end
  end
  local okP, errP = pcall(function() mesh:PlayAnimation(seq, false) end)
  if okP then return true, 'mesh PlayAnimation' end
  return false, 'slot + PlayAnimation failed: ' .. tostring(errP)
end

-- the companion's fireball: a copy of the Fireball spell with her own speed / damage / ttl (single bolt, no burst)
local function companion_spell(c)
  local base = (WI.Registry and WI.Registry.SPELLS and WI.Registry.SPELLS.fireball) or WI.SPELL
  if base == nil then return nil end
  local sp = {}
  for k, v in pairs(base) do sp[k] = v end
  sp.id = 'familiar_fireball'
  sp.name = 'Fireball'
  sp.speed = tonumber(c.speed) or 1500.0
  sp.baseDamage = tonumber(c.baseDamage) or 22.0
  sp.ttlSeconds = tonumber(c.ttlSec) or 4.0
  sp.burst = nil
  sp.noPyromancy = true -- v1.128: follower fireball stays on FAMILIAR.baseDamage, independent of player Pyromancy rank
  return sp
end

-- v1.94: passive-wildlife fence (same logic as veil.lua) - feedback: followers fireballed peaceful animals
local FACTION_NAMES = { [0] = 'Player', [1] = 'Undead', [2] = 'SmallAnimals', [3] = 'Human', [4] = 'Chickens',
  [5] = 'Pigs', [6] = 'Feral', [7] = 'Werebeast', [8] = 'Trollkin', [9] = 'Dragon', [10] = 'Wildling', [11] = 'Demon',
  [12] = 'FriendlyToPlayer', [13] = 'Slave', [14] = 'IronCreed' }

local function enum_to_int(v)
  local u = unwrap(v)
  if type(u) == 'number' then return u end
  if type(u) == 'string' then
    local n = tonumber(u)
    if n ~= nil then return n end
    local ne = u:match('NewEnumerator(%d+)')
    if ne ~= nil then
      ne = tonumber(ne)
      if ne <= 4 then return ne end
      return ne - 1
    end
  end
  return nil
end

local function read_faction(a)
  if not valid(a) then return nil end
  local f = nil
  local okP, pv = pcall(function() return idx(a, 'Faction') end)
  if okP and pv ~= nil then f = enum_to_int(pv) end
  if f == nil then
    pcall(function()
      local o = {}
      local r = a['GetFaction_BPI'](a, o)
      local v = unwrap(idx(o, 'Faction'))
      if v == nil then v = r end
      f = enum_to_int(v)
    end)
  end
  return f
end

local function is_passive_wildlife(a, c)
  local skipFac = (c and c.nonHostileFactions) or {}
  local skipCls = (c and c.nonHostileClasses) or {}
  local fac = read_faction(a)
  if fac ~= nil and skipFac[fac] ~= nil then return true, fac end
  local cls, sh = nil, short_name(a)
  pcall(function() cls = tostring(obj_name(a:GetClass())) end)
  for _, nm in ipairs(skipCls) do
    if nm == cls or nm == sh then return true, fac end
  end
  return false, fac
end

local function pick_target(f, player, c, arr, fl)
  local best, bestD, bestAim = nil, nil, nil
  for _, cand in ipairs(arr) do
    local a = unwrap(cand)
    if valid(a) and a ~= f and a ~= player then
      -- v1.29: never cast at the polymorphed player's borrowed real-wolf body (it is pinned to the player!):
      -- v1.28 test — Isabelle kept fireballing the wild wolf we had just borrowed (it still had aggro on the player)
      local pb = WI.M.polyState
      local isBody = (pb ~= nil and pb.wolf ~= nil and same_obj(a, pb.wolf))
      if (not isBody) and (not is_passive_wildlife(a, c)) and call_bool_fn(a, 'Is Dead') ~= true and call_bool_fn(a, 'Is Entity Servant') ~= true and call_bool_fn(a, 'GetIsFollower') ~= true then
        if is_enemy_of(a, player) == true then
          -- v0.89 (user: "casting for no reason or targeting through walls at creatures i dont see yet"):
          -- only creatures that are actually fighting us (their AI target is the player or this follower)...
          local engaged = true
          if c.requireAggro ~= false then
            local tt = read_target_of(a)
            engaged = same_obj(tt, player) or same_obj(tt, f)
          end
          local al = engaged and Host.get_player_loc(a) or nil
          if al ~= nil then
            local dx, dy, dz = al.X - fl.X, al.Y - fl.Y, al.Z - fl.Z
            local d = math.sqrt(dx * dx + dy * dy + dz * dz)
            if d >= (tonumber(c.minRange) or 200.0) and d <= (tonumber(c.range) or 2500.0) then
              if bestD == nil or d < bestD then
                local aim = aim_point(a)
                if aim ~= nil then
                  -- ...and only when she has a clear line of sight from her hand to the target
                  local okShot = true
                  if c.requireLineOfSight ~= false then
                    local orig = muzzle(f, aim)
                    if orig ~= nil then okShot = has_line_of_sight(f, a, orig, aim, c) end
                  end
                  if okShot then best, bestD, bestAim = a, d, aim end
                end
              end
            end
          end
        end
      end
    end
  end
  return best, bestAim, bestD
end

-- v1.111 (v1.110 run: AttackMelee hooks fired every ~0.55 s from 26 m away while she ran in, but pick_target
-- returned nil until the enemy was aggro'd/LOS -> only 1 cast in 13 swings): trigger target priority =
--   1. her own AI target (read_target_of(f), the enemy she is swinging at; non-passive, enemy, within triggerRange)
--   2. pick_target (old familiar filter: aggro + LOS + range)
--   3. nearest hostile of the player within triggerRange with line of sight (aggro not required)
local function trigger_target(f, player, c, arr, fl)
  local maxR = tonumber(c.triggerRange) or 3000.0
  local t0 = read_target_of(f)
  if valid(t0) and t0 ~= player and t0 ~= f then
    if call_bool_fn(t0, 'Is Dead') ~= true and call_bool_fn(t0, 'GetIsFollower') ~= true and call_bool_fn(t0, 'Is Entity Servant') ~= true then
      if is_enemy_of(t0, player) == true and not is_passive_wildlife(t0, c) then
        local l = Host.get_player_loc(t0)
        local aim = aim_point(t0)
        if l ~= nil and aim ~= nil then
          local dx, dy, dz = l.X - fl.X, l.Y - fl.Y, l.Z - fl.Z
          local d = math.sqrt(dx * dx + dy * dy + dz * dz)
          if d <= maxR then return t0, aim, d, 'ai-target' end
        end
      end
    end
  end
  local tgt, aim, dist = pick_target(f, player, c, arr, fl)
  if tgt ~= nil then return tgt, aim, dist, 'pick_target' end
  local best, bestAim, bestD = nil, nil, nil
  for _, cand in ipairs(arr) do
    local a = unwrap(cand)
    if valid(a) and a ~= f and a ~= player then
      if call_bool_fn(a, 'Is Dead') ~= true and call_bool_fn(a, 'GetIsFollower') ~= true and call_bool_fn(a, 'Is Entity Servant') ~= true then
        if is_enemy_of(a, player) == true and not is_passive_wildlife(a, c) then
          local l = Host.get_player_loc(a)
          if l ~= nil then
            local dx, dy, dz = l.X - fl.X, l.Y - fl.Y, l.Z - fl.Z
            local d = math.sqrt(dx * dx + dy * dy + dz * dz)
            if d >= 100.0 and d <= maxR and (bestD == nil or d < bestD) then
              local am = aim_point(a)
              if am ~= nil then
                local orig = muzzle(f, am)
                local los = (orig == nil) or has_line_of_sight(f, a, orig, am, c)
                if los then best, bestAim, bestD = a, am, d end
              end
            end
          end
        end
      end
    end
  end
  if best ~= nil then return best, bestAim, bestD, 'nearest-hostile' end
  return nil, nil, nil, 'none'
end

-- v1.109 (user: 'can we have her trigger our spell chain with her melee attack?'): one-shot cast for a single
-- follower, called from the AttackMelee hook (familiar_native.lua) - same chain as tick: pick_target -> cast anim ->
-- Projectiles.companion_fire. Cooldown shared per follower (address key) via M.familiarNext.
function Familiar.cast_for(f, why)
  local c = cfg()
  local player = M.player or WI.M.player
  if not valid(f) or not valid(player) then return false end
  local Projectiles = WI.Projectiles
  if not (Projectiles and Projectiles.companion_fire) then return false end
  local now = os.clock()
  M.familiarNext = M.familiarNext or {}
  local akey = tostring(obj_name(f))
  pcall(function() akey = tostring(f:GetAddress()) end)
  local nextAt = M.familiarNext[akey] or 0
  if now < nextAt then return false end
  -- v1.110: trigger cooldown (default 0.3 s) so every AI melee swing (~0.55 s) casts; cooldownSec stays for the tick
  local trigCd = tonumber(c.triggerCooldownSec) or 0.3
  local okA, arr = pcall(FindAllOf, 'BP_UAI_Base_C')
  if not (okA and type(arr) == 'table') then return false end
  local fl = Host.get_player_loc(f)
  if fl == nil then return false end
  local tgt, aim, dist, how = trigger_target(f, player, c, arr, fl)
  if tgt == nil or aim == nil then
    if not M.familiarTrigNoTarget then M.familiarTrigNoTarget = true; log('familiar: trigger (' .. tostring(why) .. ') on ' .. akey .. ' - no valid target (none of ai-target/pick_target/nearest-hostile)') end
    return false
  end
  local spell = companion_spell(c)
  local orig = muzzle(f, aim)
  -- v1.112 (user: 'switch the anim back to punches that cast the fireball and i'll check the aesthetics'):
  -- triggerCastAnim=false keeps her normal AttackMelee punch animation on melee-triggered casts (flaming punches)
  if (why == nil) or (c.triggerCastAnim ~= false) then
    local animOk, animHow = play_cast_anim(f, c)
    if animOk then
      if not M.familiarAnimLogged then M.familiarAnimLogged = true; log('familiar: cast anim OK via ' .. tostring(animHow)) end
    elseif not M.familiarAnimErr then
      M.familiarAnimErr = true; log('familiar: cast anim FAILED (' .. tostring(animHow) .. ')')
    end
  end
  if spell == nil or orig == nil then return false end
  local okF, res = pcall(Projectiles.companion_fire, f, spell, orig, aim)
  if not okF then log('familiar: cast error ' .. tostring(res)); return false end
  if res == true then
    M.familiarNext[akey] = now + (why and trigCd or (tonumber(c.cooldownSec) or 2.5))
    log(string.format('familiar: %s casts Fireball at %s (dist=%.0f cm) [trigger=%s via %s]', short_name(f), short_name(tgt), dist or 0, tostring(why), tostring(how)))
    return true
  end
  return false
end

-- F12 toggle
function Familiar.toggle(player)
  player = player or M.player
  local c = cfg()
  if M.familiarOn == nil then M.familiarOn = (c.enabled ~= false) end
  M.familiarOn = not M.familiarOn
  log('familiar: companion Fireball casting = ' .. (M.familiarOn and 'ON' or 'OFF') .. ' (F10)') -- v0.93: F12 is the Steam screenshot key
  if valid(player) then pcall(function() Host.hint(player, 'Companion Fireball: ' .. (M.familiarOn and 'ON' or 'OFF'), 1.5) end) end
end

-- 10 Hz tick from main.lua
function Familiar.tick()
  local c = cfg()
  if M.familiarOn == nil then M.familiarOn = (c.enabled ~= false) end
  if not M.familiarOn then return end
  -- v1.03 overhead: the UAI scan (FindAllOf + GetIsFollower/Is Entity Servant per actor) runs every 5th tick
  -- (~0.5 s) instead of 10 Hz; cast cooldown is 2.5 s so the timing barely changes
  if ((M.ticks or 0) % 5) ~= 0 then return end
  local player = M.player
  if not valid(player) then return end
  local Projectiles = WI.Projectiles
  if not (Projectiles and Projectiles.companion_fire) then return end
  local okA, arr = pcall(FindAllOf, 'BP_UAI_Base_C')
  if not (okA and type(arr) == 'table') then return end
  local now = os.clock()
  M.familiarSeen = M.familiarSeen or {}
  M.familiarNext = M.familiarNext or {}
  for _, cand in ipairs(arr) do
    local f = unwrap(cand)
    if valid(f) and f ~= player then
      local nm = tostring(obj_name(f))
      local isHuman = nm:find('Customized', 1, true) ~= nil
      if (c.humanOnly == false) or isHuman then
        local fol = call_bool_fn(f, 'GetIsFollower')
        local srv = call_bool_fn(f, 'Is Entity Servant')
        if fol == true or srv == true then
          if not M.familiarSeen[nm] then
            M.familiarSeen[nm] = true
            log(string.format('familiar: follower %s found (fol=%s srv=%s human=%s) - casts Fireball at enemies fighting us within %.0f m in line of sight every %.1fs (F10 toggles)',
              short_name(f), tostring(fol), tostring(srv), tostring(isHuman), (tonumber(c.range) or 2500.0) / 100.0, tonumber(c.cooldownSec) or 2.5))
          end
          local nextAt = M.familiarNext[nm] or 0
          if now >= nextAt then
            local fl = Host.get_player_loc(f)
            if fl ~= nil then
              local tgt, aim, dist = pick_target(f, player, c, arr, fl)
              if tgt ~= nil and aim ~= nil then
                local spell = companion_spell(c)
                local orig = muzzle(f, aim)
                -- v0.85: cast animation on the follower (once per cast; logs the first OK / failure only)
                local animOk, animHow = play_cast_anim(f, c)
                if animOk then
                  if not M.familiarAnimLogged then M.familiarAnimLogged = true; log('familiar: cast anim OK via ' .. tostring(animHow)) end
                elseif not M.familiarAnimErr then
                  M.familiarAnimErr = true; log('familiar: cast anim FAILED (' .. tostring(animHow) .. ')')
                end
                local fired = false
                if spell ~= nil and orig ~= nil then
                  local okF, res = pcall(Projectiles.companion_fire, f, spell, orig, aim)
                  fired = (okF and res == true)
                  if not okF then log('familiar: cast error ' .. tostring(res)) end
                end
                if fired then
                  M.familiarNext[nm] = now + (tonumber(c.cooldownSec) or 2.5)
                  log(string.format('familiar: %s casts Fireball at %s (dist=%.0f cm)', short_name(f), short_name(tgt), dist or 0))
                  if c.hint then pcall(function() Host.hint(player, 'Familiar: Fireball', 1.2) end) end
                end
              end
            end
          end
        end
      end
    end
  end
end

return Familiar

-- ===========================================================================
-- MODULE: Projectiles — spell projectile factory + hit hook + stray cleanup tracker + PROBE diagnostics
--   Projectiles.cast(spellId)       dispatch: shower spells -> cast_shower, others -> fire
--   Projectiles.fire(spellId)       single fireball from the caster's hand (uses the held catalyst's spell)
--   Projectiles.cast_shower(spell)  Meteor Shower: schedule a timed volley of fireballs falling from the sky
--   Projectiles.tick_shower()       called from the 10 Hz tick: spawns meteors whose time has come
--   Projectiles.register_hit_hook() CheckHit post-hook: marks balls for removal + Events 'hit'
--   Projectiles.cleanup()           10 Hz: destroy on hit / TTL / upward reflect (emits 'cleanup')
--   Projectiles.find_move_comp(proj)
--   PROBE block: optional read-only damage/crit logging (PROBE = false by default)
-- ===========================================================================
local WI = WI
local M = WI.M
local SPELL = WI.SPELL
local Events = WI.Events
local Host = WI.Host
local log = WI.log
local PROBE = WI.PROBE
local valid, unwrap, idx, obj_name, safe_tostring = Host.valid, Host.unwrap, Host.idx, Host.obj_name, Host.safe_tostring
local read_held, resolve_class, reload_class = Host.read_held, Host.resolve_class, Host.reload_class
local rot_vec, call_first, vec_table, rot_table, rot_close = Host.rot_vec, Host.call_first, Host.vec_table, Host.rot_table, Host.rot_close
local get_player_loc, get_player_rot, launch_point = Host.get_player_loc, Host.get_player_rot, Host.launch_point
local trace_camera_aim = Host.trace_camera_aim
local TEST_ROWS = WI.Registry.CATALYSTS
local PROJ_BASE_HOOK = '/Game/EasySurvivalRPG/Blueprints/InteractionObjects/Projectiles/Base/BP_Projectile_Base.BP_Projectile_Base_C:'
local Projectiles = {}

-- v1.104 (item-in-hand model): LEFT-CLICK casts with a SIGIL equipped in hand; a staff only casts via the
-- F6 dev override / F7 fallback. So any held row that is a sigil row or a catalyst (staff) row counts.
local function cast_held_ok(row)
  if row == nil then return false end
  if TEST_ROWS[row] ~= nil then return true end
  return WI.Registry.SIGILS ~= nil and WI.Registry.SIGILS[row] ~= nil
end

-- ---------------------------------------------------------------------------
-- Projectile helpers
-- ---------------------------------------------------------------------------
function Projectiles.find_move_comp(proj)
  for _, nm in ipairs({ 'ProjectileMovement_GEN_VARIABLE', 'ProjectileMovement' }) do
    local ok, raw = pcall(function() return proj[nm] end)
    if ok and raw ~= nil then
      local cand = unwrap(raw)
      if valid(cand) then return cand end
    end
  end
  local full = nil
  pcall(function() full = proj:GetFullName() end)
  local path = tostring(full or ''):match('(%S+)$')
  if path and path ~= '' then
    for _, cn in ipairs({ path .. '.ProjectileMovement', path .. '.ProjectileMovement_GEN_VARIABLE' }) do
      local okf, f = pcall(StaticFindObject, cn)
      if okf and f ~= nil and valid(f) then return f end
    end
  end
  local cls = nil
  pcall(function() cls = StaticFindObject('/Script/Engine.ProjectileMovementComponent') end)
  if cls ~= nil and valid(cls) then
    local ok, c = pcall(function() return proj:GetComponentByClass(cls) end)
    local cc = ok and unwrap(c) or nil
    if ok and valid(cc) then return cc end
  end
  return nil
end

-- ---------------------------------------------------------------------------
-- PROBE (optional, read-only; PROBE = false by default): damage / crit diagnostics for balance passes
-- ---------------------------------------------------------------------------
local function read_hp(actor)
  if not valid(actor) then return nil end
  -- only characters implement GetHealthInfo_BPI; never call it on terrain / static actors
  local kn = tostring(obj_name(actor))
  local kc = ''
  pcall(function() kc = tostring(obj_name(actor:GetClass())) end)
  local function is_char(s) return s:find('BP_UAI') ~= nil or s:find('BP_Character') ~= nil or s:find('BPI_Character') ~= nil end
  if not (is_char(kn) or is_char(kc)) then return nil end
  local ok, hp, mx = pcall(function()
    local t1, t2, t3 = {}, {}, {}
    actor:GetHealthInfo_BPI(t1, t2, t3)
    return tonumber(unwrap(idx(t1, 'Health'))), tonumber(unwrap(idx(t2, 'MaxHealth')))
  end)
  if ok then return hp, mx end
  return nil
end

local function log_probe_attrs(tag, proj, upd)
  local bd = tonumber(idx(proj, 'BaseDamage'))
  local cm = tonumber(idx(proj, 'CriticalDamageMultiplier'))
  local sp = tonumber(idx(proj, 'Speed'))
  local succ = nil
  if upd ~= nil then succ = upd.Success end
  log(string.format('probe attrs (%s): UpdateSuccess=%s BaseDamage=%s CriticalDamageMultiplier=%s Speed=%s',
    tostring(tag), safe_tostring(succ), tostring(bd), tostring(cm), tostring(sp)))
end

local function register_probe_hooks()
  if M.probeHooks then return end
  M.probeHooks = true
  -- BP function hook (/Game/ path): callback runs AFTER the function. Post-hook sees the out param Success.
  local ok1 = pcall(RegisterHook, PROJ_BASE_HOOK .. 'DealDamageToCharacter', function(Context, DamagedActor, HitResult, Success)
    local ok, err = pcall(function()
      local proj = unwrap(Context)
      local pn = tostring(obj_name(proj))
      if not pn:find('Fireball') then return end
      local target = unwrap(DamagedActor)
      local hp, mx = read_hp(target)
      log(string.format('probe hit: target=%s hpAfter=%s/%s success=%s projBase=%s projCritMult=%s',
        obj_name(target), tostring(hp), tostring(mx), safe_tostring(unwrap(Success)),
        safe_tostring(idx(proj, 'BaseDamage')), safe_tostring(idx(proj, 'CriticalDamageMultiplier'))))
    end)
    if not ok then log('probe hit hook err: ' .. tostring(err)) end
  end)
  if not ok1 then log('probe: DealDamageToCharacter hook register FAILED') end
  -- native function hook (/Script/ path, 2-arg callback): runs BEFORE the function.
  -- The BP node calls UGameplayStatics::ApplyPointDamage (args: DamagedActor, BaseDamage, HitFromDirection,
  -- HitInfo, EventInstigator, DamageCauser=player, DamageTypeClass). Our fireballs are DamageType_Fire.
  local function on_point(Context, DamagedActor, BaseDamage, HitFromDirection, HitInfo, EventInstigator, DamageCauser, DamageTypeClass)
    local ok, err = pcall(function()
      local dtypeName = tostring(obj_name(unwrap(DamageTypeClass)))
      if not dtypeName:find('DamageType_Fire') then return end
      local target = unwrap(DamagedActor)
      local dmg = tonumber(unwrap(BaseDamage))
      local hp, mx = read_hp(target)
      log(string.format('probe point: target=%s damage=%s hpBefore=%s/%s type=%s',
        obj_name(target), tostring(dmg), tostring(hp), tostring(mx), dtypeName))
    end)
    if not ok then log('probe point hook err: ' .. tostring(err)) end
  end
  local ok2 = pcall(RegisterHook, '/Script/Engine.GameplayStatics:ApplyPointDamage', on_point)
  local ok2b = false
  if not ok2 then ok2b = pcall(RegisterHook, '/Script/Engine.Actor:ApplyPointDamage', on_point) end
  -- v1.23: does CheckHit for our fireballs actually reach PlayHitEffects / DealDamageToActor?
  local ok3 = pcall(RegisterHook, PROJ_BASE_HOOK .. 'PlayHitEffects', function(Context)
    local ok, err = pcall(function()
      local nm = tostring(obj_name(unwrap(Context)))
      if not nm:find('Fireball') then return end
      log('probe fx: PlayHitEffects ' .. nm)
    end)
    if not ok then log('probe fx hook err: ' .. tostring(err)) end
  end)
  local ok4 = pcall(RegisterHook, PROJ_BASE_HOOK .. 'DealDamageToActor', function(Context, DamagedActor)
    local ok, err = pcall(function()
      local nm = tostring(obj_name(unwrap(Context)))
      if not nm:find('Fireball') then return end
      log('probe dmg-actor: target=' .. tostring(obj_name(unwrap(DamagedActor))))
    end)
    if not ok then log('probe dmg-actor hook err: ' .. tostring(err)) end
  end)
  log('probe hooks: DealDamageToCharacter=' .. tostring(ok1) .. ' ApplyPointDamage(GameplayStatics)=' .. tostring(ok2) .. ' (Actor)=' .. tostring(ok2b)
    .. ' PlayHitEffects=' .. tostring(ok3) .. ' DealDamageToActor=' .. tostring(ok4))
end

-- ---------------------------------------------------------------------------
-- Hit VFX swap (v1.31): a spell with `hitVfx = { { asset, scale }, ... }` replaces the fireball's fire
-- explosion (the projectile's DefaultHitParticle / Grass / Sand / Rock / Wood / FleshHitParticle, set to
-- nil by spawn_ball) with its own stock Niagara burst spawned at the impact point (one-shot, auto-destroy).
-- ---------------------------------------------------------------------------
local function with_asset_name(path)
  if path == nil then return nil end
  if not path:match('%.[^/]+$') then
    local name = path:match('([^/]+)$')
    if name then return path .. '.' .. name end
  end
  return path
end

local function spawn_one_vfx(path, loc, scale)
  local full = with_asset_name(path)
  local okLd, asset = pcall(LoadAsset, full)
  if not (okLd and asset ~= nil and valid(asset)) then return nil, 'asset load FAILED: ' .. tostring(full) end
  local s = scale or 1.0
  -- v1.34: asset class detection -> Niagara system (SpawnSystemAtLocation) or Cascade ParticleSystem
  -- (GameplayStatics:SpawnEmitterAtLocation); everything else is reported as unsupported.
  -- (v1.33 used asset:GetClass():GetName() -> empty string; GetFullName() is the call other UE4SS mods use)
  local clsName = ''
  local okC, cname = pcall(function() return asset:GetClass():GetFullName() end)
  if okC and type(cname) == 'string' then clsName = cname end
  if clsName == '' then
    local okC2, cname2 = pcall(function() return fname_str(asset:GetClass():GetFName()) end)
    if okC2 and type(cname2) == 'string' then clsName = cname2 end
  end
  local rot = { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }
  local scl = { X = s, Y = s, Z = s }
  local comp, res = nil, nil
  if clsName:find('Niagara') then
    local lib = nil
    pcall(function() lib = StaticFindObject('/Script/Niagara.Default__NiagaraFunctionLibrary') end)
    if lib == nil or not valid(lib) then return nil, 'NiagaraFunctionLibrary not found' end
    local ok = pcall(function()
      res = lib:SpawnSystemAtLocation(M.player, asset, loc, rot, scl, true, true, 0, true)
    end)
    if ok then comp = res end
    if comp == nil or not valid(comp) then return nil, 'SpawnSystemAtLocation FAILED: ' .. safe_tostring(res) .. ' (cls=' .. clsName .. ')' end
    return comp, nil, full
  elseif clsName:find('Particle') then
    local gs = nil
    local okU, UEHelpers = pcall(require, 'UEHelpers')
    if okU and type(UEHelpers) == 'table' then pcall(function() gs = UEHelpers.GetGameplayStatics() end) end
    if gs == nil or not valid(gs) then return nil, 'GameplayStatics not found' end
    local ok = pcall(function()
      res = gs:SpawnEmitterAtLocation(M.player, asset, loc, rot, scl, true, 0, true)
    end)
    if ok then comp = res end
    if comp == nil or not valid(comp) then return nil, 'SpawnEmitterAtLocation FAILED: ' .. safe_tostring(res) .. ' (cls=' .. clsName .. ')' end
    return comp, nil, full
  end
  return nil, 'unsupported VFX asset class: ' .. tostring(clsName) .. ' (' .. tostring(full) .. ')'
end

-- v1.32: each hitVfx entry is a group { scale, ttl, assets = { path1, path2, ... } }: candidates are tried
-- in order until one loads + spawns (e.g. the snow puff lives in the FootStepSystem plugin -> /FootStepSystem/;
-- fallback NS_Sparks_06). The spawned component is tracked in M.hitVfxLive and destroyed after ttl seconds
-- unless the system auto-destroyed itself.
local function spawn_hit_vfx(loc, groups)
  if loc == nil or groups == nil then return end
  M.hitVfxLogged = M.hitVfxLogged or {}
  M.hitVfxLive = M.hitVfxLive or {}
  for _, g in ipairs(groups) do
    local assets = g.assets
    if assets == nil and g.asset ~= nil then assets = { g.asset } end
    assets = assets or {}
    local gkey = tostring(assets[1] or '?')
    local comp, loadedPath, lastErr = nil, nil, nil
    for _, path in ipairs(assets) do
      local c, err, full = spawn_one_vfx(path, loc, g.scale)
      if c ~= nil then comp, loadedPath = c, full; break end
      lastErr = (err or '?') .. ' [' .. tostring(path) .. ']'
      local fkey = 'fail:' .. tostring(path)
      if not M.hitVfxLogged[fkey] then
        M.hitVfxLogged[fkey] = true
        log('hit vfx: ' .. tostring(err) .. ' (' .. tostring(path) .. ')')
      end
    end
    if not M.hitVfxLogged[gkey] then
      M.hitVfxLogged[gkey] = true
      if comp ~= nil then
        log(string.format('hit vfx: OK (%s) scale=%.1f at=%.0f,%.0f,%.0f', tostring(loadedPath), g.scale or 1.0, loc.X, loc.Y, loc.Z))
      else
        log('hit vfx: FAILED - no candidate loaded (' .. tostring(lastErr) .. ')')
      end
    end
    if comp ~= nil then
      M.hitVfxLive[#M.hitVfxLive + 1] = { comp = comp, untilTick = M.ticks + math.floor((g.ttl or 2.0) * 10 + 0.5) }
    end
  end
end

local function tick_hit_vfx()
  local live = M.hitVfxLive
  if live == nil or #live == 0 then return end
  local now = M.ticks
  local keep = {}
  for i = 1, #live do
    local e = live[i]
    if valid(e.comp) then
      if now >= e.untilTick then
        local okD = pcall(function() e.comp:DestroyComponent() end)
        if not okD then pcall(function() e.comp:K2_DestroyComponent(e.comp) end) end
      else
        keep[#keep + 1] = e
      end
    end
  end
  M.hitVfxLive = keep
end

-- mark fireballs for removal on their first hit (the projectile blueprint calls CheckHit when it lands)
function Projectiles.register_hit_hook()
  if M.killHook then return end
  M.killHook = true
  local ok = pcall(RegisterHook, PROJ_BASE_HOOK .. 'CheckHit', function(Context)
    local okc, errc = pcall(function()
      local self = unwrap(Context)
      local nm = tostring(obj_name(self))
      if nm:find('Fireball') then
        M.killBalls[nm] = true
        local pos = nil
        if (M.ballSpell and M.ballSpell[nm] and M.ballSpell[nm].hitVfx) or PROBE then
          pos = vec_table(unwrap(call_first(self, { 'K2_GetActorLocation' })))
        end
        if PROBE then
          log('probe checkhit: ' .. nm .. (pos and string.format(' at=%.0f,%.0f,%.0f', pos.X, pos.Y, pos.Z) or ''))
        end
        -- v1.31: per-spell hit VFX (Frost Bolt: snow burst instead of the fireball explosion)
        local sp = M.ballSpell and M.ballSpell[nm]
        if sp ~= nil and sp.hitVfx ~= nil and pos ~= nil then spawn_hit_vfx(pos, sp.hitVfx) end
        Events.emit('hit', { target = nm })
      end
    end)
    if not okc then log('kill hook err: ' .. tostring(errc)) end
  end)
  if not ok then log('kill hook CheckHit: register FAILED') end
  -- v1.26 status effects (MAGIC.md §11.9): when one of our projectiles damages a character, let
  -- Statuses apply the spell's `burn` spec to that character (only hostile targets burn). The BP
  -- post-hook fires for every character hit with (Context, DamagedActor, HitResult, Success); the
  -- damage decision itself is the game's, we just ask the game if the target is an enemy.
  local okS = pcall(RegisterHook, PROJ_BASE_HOOK .. 'DealDamageToCharacter', function(Context, DamagedActor, HitResult, Success)
    local okh, errh = pcall(function()
      local proj = unwrap(Context)
      local nm = tostring(obj_name(proj))
      if not nm:find('Fireball') then return end
      local sp = M.ballSpell and M.ballSpell[nm]
      if sp == nil then return end
      local target = unwrap(DamagedActor)
      if not valid(target) then return end
      M.lastHitTarget = target -- v1.80: last character a spell damaged (devprobe corpse probe Ctrl+F9)
      -- v1.128: Pyromancy kill credit - mark the victim as recently hit by our spell
      if WI.Pyromancy ~= nil and WI.Pyromancy.mark_spell_hit ~= nil then pcall(WI.Pyromancy.mark_spell_hit, target) end
      WI.Statuses.apply_hit(target, sp) -- v1.28: applies every status the spell carries (burn / bleed / frost)
    end)
    if not okh then log('status hit hook err: ' .. tostring(errh)) end
  end)
  if not okS then log('status hit hook DealDamageToCharacter: register FAILED') end
  if PROBE then register_probe_hooks() end
end

-- ---------------------------------------------------------------------------
-- attach_trail (v1.9): spawn a Niagara trail system attached to the projectile (relative offset 0) so it
-- streams behind the moving actor. The NiagaraSystem asset is re-loaded every call (LoadAsset results are
-- not rooted -> GC could free them), the component is auto-destroyed with the projectile actor.
-- Mirrors the WiWeaponFX spawn call: NiagaraFunctionLibrary:SpawnSystemAttached(asset, parentComp, ...).
-- ---------------------------------------------------------------------------
local function normalize_asset_path(path)
  if path == nil then return nil end
  if not path:match('%.[^/]+$') then
    local name = path:match('([^/]+)$')
    if name then return path .. '.' .. name end
  end
  return path
end

local function attach_trail(proj, assetPath, scale, kind)
  if not assetPath or not valid(proj) then return nil end
  local key = tostring(kind or 'trail')
  local function logonce(msg)
    if not M.trailLogged then M.trailLogged = {} end
    -- v1.37: per asset path so each distinct trail/spark asset reports its own load result once
    local k = key .. '|' .. tostring(assetPath)
    if not M.trailLogged[k] then M.trailLogged[k] = true; log('meteor ' .. key .. ': ' .. msg) end
  end
  local fullPath = normalize_asset_path(assetPath)
  local asset = nil
  local okLd, obj = pcall(LoadAsset, fullPath)
  if okLd and obj ~= nil and valid(obj) then asset = obj end
  if asset == nil then
    logonce('asset load FAILED: ' .. tostring(fullPath))
    return nil
  end
  local lib = nil
  pcall(function() lib = StaticFindObject('/Script/Niagara.Default__NiagaraFunctionLibrary') end)
  if lib == nil or not valid(lib) then
    logonce('NiagaraFunctionLibrary not found')
    return nil
  end
  local parent = unwrap(idx(proj, 'RootComponent'))
  if not valid(parent) then
    logonce('no RootComponent on projectile')
    return nil
  end
  local lib_found = lib
  local comp = nil
  local ok, res = pcall(function()
    return lib_found:SpawnSystemAttached(asset, parent, FName('None'), { X = 0.0, Y = 0.0, Z = 0.0 }, { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }, 0, false, true, 0, false)
  end)
  if ok then comp = res end
  if comp == nil or not valid(comp) then
    logonce('SpawnSystemAttached FAILED: ' .. tostring(res))
    return nil
  end
  local s = scale or 1.0
  if s ~= 1.0 then pcall(function() comp:SetWorldScale3D({ X = s, Y = s, Z = s }) end) end
  logonce('OK (' .. tostring(fullPath) .. ') scale=' .. tostring(s))
  return comp
end

-- ---------------------------------------------------------------------------
-- attach_cascade (v1.37): attach a stock Cascade particle system to the projectile (same role as
-- attach_trail but for UParticleSystem assets: blood trail P_Blood_Trail). Uses GameplayStatics
-- (UEHelpers):SpawnEmitterAttached(EmitterTemplate, AttachToComponent, FName, Location, Rotation, Scale,
-- LocationType(0), bAutoDestroy(false), PoolingMethod(0), bAutoActivate(true)). Shares the projectile
-- lifetime once detached/destroyed with it.
-- ---------------------------------------------------------------------------
local function attach_cascade(proj, assetPath, scale, kind)
  if not assetPath or not valid(proj) then return nil end
  local key = tostring(kind or 'cascade')
  local function logonce(msg)
    if not M.trailLogged then M.trailLogged = {} end
    local k = key .. '|' .. tostring(assetPath)
    if not M.trailLogged[k] then M.trailLogged[k] = true; log('bolt ' .. key .. ': ' .. msg) end
  end
  local fullPath = normalize_asset_path(assetPath)
  local okLd, asset = pcall(LoadAsset, fullPath)
  if not (okLd and asset ~= nil and valid(asset)) then logonce('asset load FAILED: ' .. tostring(fullPath)); return nil end
  local gs = nil
  local okU, UEHelpers = pcall(require, 'UEHelpers')
  if okU and type(UEHelpers) == 'table' then pcall(function() gs = UEHelpers.GetGameplayStatics() end) end
  if gs == nil or not valid(gs) then logonce('GameplayStatics not found'); return nil end
  local parent = unwrap(idx(proj, 'RootComponent'))
  if not valid(parent) then logonce('no RootComponent on projectile'); return nil end
  local s = scale or 1.0
  local comp, res = nil, nil
  local ok = pcall(function()
    res = gs:SpawnEmitterAttached(asset, parent, FName('None'), { X = 0.0, Y = 0.0, Z = 0.0 }, { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 },
      { X = s, Y = s, Z = s }, 0, false, 0, true)
  end)
  if ok then comp = res end
  if comp == nil or not valid(comp) then logonce('SpawnEmitterAttached FAILED: ' .. safe_tostring(res)); return nil end
  logonce('OK (' .. tostring(fullPath) .. ') scale=' .. tostring(s))
  return comp
end

-- ---------------------------------------------------------------------------
-- spawn_ball: spawn one projectile of `spell` at origin/aimedRot with velocity dir * speed and
-- configure it through the blueprint's own API (attributes, movement, collision + visual scale).
-- Shared by Projectiles.fire (hand muzzle) and Projectiles.cast_shower (sky meteors).
-- ---------------------------------------------------------------------------
-- ---------------------------------------------------------------------------
-- attach_core (v1.13): flaming-rock meteor body — a visible StaticMeshComponent (Rock_Pack rock) attached
-- to the projectile at (0,0,0) with NoCollision so it never affects hit detection. Shares the projectile
-- lifetime (destroyed with the actor). One shared small mesh per meteor; no lights/shaders added.
-- ---------------------------------------------------------------------------
local function attach_core(proj, meshPath, sizeCm)
  if not meshPath or not valid(proj) then return nil end
  local function logonce(msg)
    if not M.trailLogged then M.trailLogged = {} end
    if not M.trailLogged['core'] then M.trailLogged['core'] = true; log('meteor core: ' .. msg) end
  end
  local fullPath = normalize_asset_path(meshPath)
  local mesh = nil
  local okLd, obj = pcall(LoadAsset, fullPath)
  if okLd and obj ~= nil and valid(obj) then mesh = obj end
  if mesh == nil then logonce('asset load FAILED: ' .. tostring(fullPath)); return nil end
  -- mesh bounds -> relative scale for the wanted world size (largest axis = sizeCm centimetres)
  local ex, ey, ez = nil, nil, nil
  local okBnd, b = pcall(function() return mesh:GetBounds() end)
  if okBnd and b ~= nil then
    local be = idx(b, 'BoxExtent')
    ex, ey, ez = tonumber(idx(be, 'X')), tonumber(idx(be, 'Y')), tonumber(idx(be, 'Z'))
  end
  local extentMax = (ex and ey and ez) and math.max(ex, ey, ez) or nil
  local s = 0.05
  if extentMax and extentMax > 0 then s = (sizeCm or 70.0) / (2.0 * extentMax) end
  local cls = nil
  pcall(function() cls = StaticFindObject('/Script/Engine.StaticMeshComponent') end)
  if cls == nil or not valid(cls) then logonce('StaticMeshComponent class not found'); return nil end
  local parent = unwrap(idx(proj, 'RootComponent'))
  if not valid(parent) then logonce('no RootComponent on projectile'); return nil end
  local comp = nil
  local okC, errC = pcall(function() comp = StaticConstructObject(cls, proj, 0, 0, 0, nil, false, false, nil) end)
  if not okC or comp == nil or not valid(comp) then
    logonce('StaticConstructObject FAILED: ' .. tostring(comp) .. ' ' .. tostring(errC))
    return nil
  end
  pcall(function() comp:SetMobility(2) end) -- EComponentMobility::Movable: default Static won't follow a moving actor
  pcall(function() comp:SetStaticMesh(mesh) end)
  pcall(function() comp:SetCollisionProfileName(FName('NoCollision')) end)
  local attach_ok, attach_how = false, ''
  local okA, retA = pcall(function() return comp:AttachToComponent(parent, FName('None'), 0, 0, 0, false) end)
  if okA and retA ~= false then attach_ok, attach_how = true, 'AttachToComponent' end
  if not attach_ok then
    local okB, retB = pcall(function() return comp:K2_AttachToComponent(parent, FName('None'), 0, 0, 0, false) end)
    if okB and retB ~= false then attach_ok, attach_how = true, 'K2_AttachToComponent' end
  end
  if not attach_ok then
    local okC2 = pcall(function() comp:SetupAttachment(parent) end)
    if okC2 then attach_ok, attach_how = true, 'SetupAttachment' end
  end
  pcall(function() comp:RegisterComponent() end)
  pcall(function() comp:SetVisibility(true, true) end)
  pcall(function() comp:SetRelativeLocation({ X = 0.0, Y = 0.0, Z = 0.0 }) end)
  -- random tumble so every meteor rock is oriented differently (static per meteor; no per-tick cost)
  pcall(function() comp:SetRelativeRotation({ Pitch = math.random(-35, 35), Yaw = math.random(0, 359), Roll = math.random(-35, 35) }) end)
  pcall(function() comp:SetRelativeScale3D({ X = s, Y = s, Z = s }) end)
  local dims = ''
  if ex and ey and ez then dims = string.format(' | meshExtents=%.0f,%.0f,%.0f', ex, ey, ez) end
  if not attach_ok then
    logonce(string.format('attach FAILED (%s) pcallA=%s/%s%s', tostring(fullPath), tostring(okA), tostring(retA), dims))
    return comp
  end
  logonce(string.format('OK (%s) size=%.0fcm scale=%.4f via %s%s', tostring(fullPath), sizeCm or 70.0, s, attach_how, dims))
  return comp
end

local function spawn_ball(spell, player, heldActor, origin, aimedRot, dir, speed, visualScale, trailScale, smokeScale, coreMesh, coreSize)
  M.classPaths = M.classPaths or {}
  local path = M.classPaths[spell.projectileAsset]
  if not path then
    path = resolve_class(spell.projectileAsset)
    M.classPaths[spell.projectileAsset] = path
  end
  if not path then log('spawn: projectile class not found: ' .. tostring(spell.projectileAsset)); return nil end
  local cls = reload_class(path)
  if cls == nil then log('spawn: reload class failed: ' .. tostring(spell.id)); return nil end
  Projectiles.register_hit_hook()

  local okw, world = pcall(function() return player:GetWorld() end)
  world = unwrap(world)
  if not okw or world == nil or not valid(world) then log('spawn: no world'); return nil end

  local proj = nil
  local okS, eS = pcall(function() proj = world:SpawnActor(cls, origin, aimedRot) end)
  if not (okS and proj ~= nil and valid(proj)) then
    log('launch: spawn FAILED: ' .. safe_tostring(proj) .. ' ' .. safe_tostring(eS))
    return nil
  end
  local nm = obj_name(proj)
  M.killBalls[nm] = nil
  M.ballTTL[nm] = os.time() + (spell.ttlSeconds or 3)
  M.ballDirZ[nm] = dir.Z
  M.ballSpell = M.ballSpell or {}
  M.ballSpell[nm] = spell -- v1.26: spell def (incl. burn spec) for the status hit hook
  pcall(function() proj.Instigator = player end)

  -- the blueprint's own setup runs in UserConstructionScript / UpdateProjectileAttributes
  -- (Instigator must be set first: it reads the caster's attributes)
  pcall(function() proj:UserConstructionScript() end)
  local upd = {}
  pcall(function() proj:UpdateProjectileAttributes(upd) end)
  -- optional per-spell BaseDamage override (e.g. Firebomb 45 vs fireball's calculated ~23)
  if spell.baseDamage then
    pcall(function() proj.BaseDamage = spell.baseDamage end)
  end
  -- v1.31: spells with their own hit VFX drop the fireball's fire hit particles (PlayHitEffects then
  -- spawns no fire explosion; the CheckHit hook spawns the spell's own burst instead)
  if spell.hitVfx then
    for _, prop in ipairs({ 'DefaultHitParticle', 'GrassHitParticle', 'SandHitParticle', 'RockHitParticle', 'WoodHitParticle', 'FleshHitParticle' }) do
      pcall(function() proj[prop] = nil end)
    end
  end
  if PROBE then log_probe_attrs('spawn', proj, upd) end
  -- v1.94 TESTING AID: global damage multiplier (registry.lua Registry.DEV_DAMAGE_MULT; 1.0 = normal)
  local dm = tonumber(WI.Registry and WI.Registry.DEV_DAMAGE_MULT) or 1.0
  if dm ~= 1.0 then
    local curDmg = tonumber(idx(proj, 'BaseDamage'))
    if curDmg ~= nil then
      local okDm = pcall(function() proj.BaseDamage = curDmg * dm end)
      if PROBE and okDm then log(string.format('dmg mult x%.2f: BaseDamage %.1f -> %.1f', dm, curDmg, curDmg * dm)) end
    end
  end
  -- v1.128 baseline spell damage buff (per-spell damageMult) + Pyromancy rank multiplier (mods hook)
  local sm = tonumber(spell.damageMult)
  local curDmg2 = tonumber(idx(proj, 'BaseDamage'))
  if curDmg2 ~= nil then
    if sm ~= nil and sm ~= 1.0 then pcall(function() proj.BaseDamage = curDmg2 * sm end) end
    if WI.Pyromancy ~= nil and WI.Pyromancy.on_projectile ~= nil then pcall(WI.Pyromancy.on_projectile, proj, spell) end
  end

  -- collision mesh: the preset leaves ProjectileMesh without a StaticMesh; give it SM_FireBall_001,
  -- measure its bounds once, and scale the (invisible) hit sphere to the spell's hitMeshScale
  local hmscale = spell.hitMeshScale or 0.25
  local mesh = unwrap(idx(proj, 'ProjectileMesh'))
  if valid(mesh) and not valid(unwrap(idx(mesh, 'StaticMesh'))) then
    local okLd, smObj = pcall(LoadAsset, spell.hitMeshAsset)
    if okLd and smObj ~= nil and valid(smObj) then
      pcall(function() mesh:SetStaticMesh(smObj) end)
      local okB, b = pcall(function() return smObj:GetBounds() end)
      if okB and b ~= nil then
        local be = idx(b, 'BoxExtent')
        local ex, ey, ez = tonumber(idx(be, 'X')), tonumber(idx(be, 'Y')), tonumber(idx(be, 'Z'))
        if ex and ey and ez then M.fireRadius = math.max(ex, ey, ez) end
      end
      pcall(function() mesh:SetWorldScale3D({ X = hmscale, Y = hmscale, Z = hmscale }) end)
    end
  end
  -- never collide with the caster or the held item actor
  if valid(mesh) then
    pcall(function() mesh:IgnoreActorWhenMoving(player, true) end)
    if valid(heldActor) then pcall(function() mesh:IgnoreActorWhenMoving(heldActor, true) end) end
  end

  -- visible particle component (separate from the hit sphere): scale it, hide it (hideFlame), or, for
  -- spells with particleAsset, hide the stock flame card and attach the spell's own Cascade particle
  -- (v1.37 Drain Life -> P_Blood_Trail; v1.35's SetTemplate swap reported OK but rendered nothing)
  local psc = unwrap(idx(proj, 'ParticleSystem'))
  local particleOK = false
  if spell.particleAsset then
    if valid(psc) then pcall(function() psc:SetVisibility(false, true) end) end
    particleOK = attach_cascade(proj, spell.particleAsset, spell.particleScale or 1.0, 'particle') ~= nil
  elseif valid(psc) then
    local ps = visualScale or spell.visualScale or 1.7
    if spell.hideFlame then
      local okH = pcall(function() psc:SetVisibility(false, true) end)
      if not okH then pcall(function() psc:Deactivate() end) end
    else
      pcall(function() psc:SetWorldScale3D({ X = ps, Y = ps, Z = ps }) end)
    end
  end

  -- optional fire + smoke trails attached to the projectile (Meteor Shower: spell.shower.trailAsset /
  -- smokeTrailAsset; other spells like Firebomb: spell-level trailAsset / smokeTrailAsset)
  local trailPath = (spell.shower and spell.shower.trailAsset) or spell.trailAsset
  local trailOK = false
  if trailScale and trailPath then trailOK = attach_trail(proj, trailPath, trailScale, 'trail') ~= nil end
  local smokePath = (spell.shower and spell.shower.smokeTrailAsset) or spell.smokeTrailAsset
  if smokeScale and smokePath then attach_trail(proj, smokePath, smokeScale, 'smoke') end
  -- optional flaming rock core (Meteor Shower: per-meteor coreMesh + coreScale)
  if coreMesh and coreSize then attach_core(proj, coreMesh, coreSize) end

  -- v1.35/1.37: hide the visible round hit-sphere mesh for spells that bring their own particle/trail
  -- (Drain Life); skipped if nothing attached so the bolt is never invisible
  if spell.hideBody and valid(mesh) and (particleOK or trailOK or (spell.particleAsset == nil and spell.trailAsset == nil)) then
    pcall(function() mesh:SetVisibility(false, true) end)
  end

  -- pin the exact aim rotation (SpawnActor's Lua-table rotator comes out scrambled on steep pitches,
  -- which made the local-space velocity point upward); K2_SetActorRotation sets it correctly
  local rNow = rot_table(unwrap(call_first(proj, { 'K2_GetActorRotation', 'GetActorRotation' })))
  if not rot_close(rNow, aimedRot) then
    pcall(function() proj:K2_SetActorRotation(aimedRot, false) end)
  end

  local pm = Projectiles.find_move_comp(proj)
  if pm ~= nil then
    pcall(function() pm.ProjectileGravityScale = spell.gravityScale or 0.0 end)
    pcall(function() pm.bShouldBounce = false end)
    pcall(function() pm.Bounciness = 0.0 end)
    pcall(function() pm:SetVelocityInLocalSpace({ X = speed, Y = 0, Z = 0 }) end)
    -- world-space velocity too, so flight follows `dir` even if the actor rotation were off
    pcall(function()
      pm.Velocity = { X = dir.X * speed, Y = dir.Y * speed, Z = dir.Z * speed }
    end)
    pcall(function() pm.InitialSpeed = speed end)
    pcall(function() pm.MaxSpeed = speed end)
  end
  pcall(function() proj.Speed = speed end)
  return proj, nm
end

-- ---------------------------------------------------------------------------
-- Fire one projectile from the caster's hand (e.g. Fireball): spawn at the muzzle and configure it.
-- ---------------------------------------------------------------------------
function Projectiles.fire(spellId)
  local player = M.player
  if not valid(player) then log('fire: no player yet'); return end
  local row, src, equipped, actor = read_held(player)
  if not (equipped and cast_held_ok(row)) then
    log('fire: ignored - staff or sigil not held (row=' .. tostring(row) .. ' equipped=' .. tostring(equipped) .. ')')
    return
  end
  local spell = (spellId and WI.Registry.SPELLS[spellId]) or WI.Registry.SPELLS[TEST_ROWS[row]] or SPELL
  if spell.shower then return Projectiles.cast_shower(spell) end
  if spell.lob then return Projectiles.cast_lob(spell) end
  if spell.scatter then return Projectiles.cast_scatter(spell) end

  local loc = get_player_loc(player)
  if loc == nil then log('fire: no player loc'); return end
  local ctrl = get_player_rot(player)
  if ctrl == nil then log('fire: no aim rotation'); return end
  local fwd = rot_vec(ctrl)
  local muzzle, aimedRot, dir, base, handName, aimSrc = launch_point(player, loc, ctrl, fwd)
  local speed = spell.speed or 1800.0
  -- v1.28: pass spell.trailScale too so straight-line spells can carry a trail (Frost Bolt: NS_Ice)
  local proj = spawn_ball(spell, player, actor, muzzle, aimedRot, dir, speed, nil, spell.trailScale, spell.smokeTrailScale)
  if proj == nil then return end

  log(string.format('cast: %s -> %s at %.0f cm/s (hand=%s aim=%s muzzle=%.1f,%.1f,%.1f pitch=%.1f yaw=%.1f)',
    tostring(row), tostring(spell.name or spell.id), speed, tostring(handName or 'body'), tostring(aimSrc or '?'), muzzle.X, muzzle.Y, muzzle.Z, aimedRot.Pitch, aimedRot.Yaw))
  Events.emit('cast', { spellId = spell.id, row = row, hand = handName })
end

-- ---------------------------------------------------------------------------
-- Meteor Shower: schedule `shower.count` fireballs of `spell` to streak in along a tilted shower axis
-- and land in a scatter disk around the camera-ray aim point (line trace; fixed-distance fallback),
-- then an optional bigger `shower.finale` meteor at the centre. Each meteor gets a random landing
-- point within shower.radius, a spawn point `height` back along its incoming direction, a slightly
-- varied fall speed and (via m.visualScale) its own flame size. The 10 Hz tick calls tick_shower()
-- which spawns the meteors as their tick comes (M.ticks is the tick counter).
-- ---------------------------------------------------------------------------
function Projectiles.cast_shower(spell)
  local player = M.player
  if not valid(player) then log('shower: no player yet'); return end
  local row, src, equipped, actor = read_held(player)
  if not (equipped and cast_held_ok(row)) then
    log('shower: ignored - staff or sigil not held (row=' .. tostring(row) .. ' equipped=' .. tostring(equipped) .. ')')
    return
  end
  local sh = spell.shower
  local target, hit = trace_camera_aim(player, sh.traceDistance or 8000.0)
  if target == nil then log('shower: no aim target'); return end

  local count = sh.count or 8
  local radius = sh.radius or 500.0
  local height = sh.height or 1800.0
  local hJit = sh.heightJitter or 0.0
  local tiltDeg = sh.tiltDeg or 0.0
  local tiltYawDeg = sh.tiltYawDeg or 0.0
  local tiltJit = sh.tiltJitterDeg or 0.0
  local yawJit = sh.yawJitterDeg or 0.0
  local sMin = sh.scaleMin or spell.visualScale or 1.7
  local sMax = sh.scaleMax or spell.visualScale or 1.7
  local spdMin = sh.speedMin or spell.speed or 2400.0
  local spdMax = sh.speedMax or spell.speed or 2400.0
  local baseTick = M.ticks + (sh.startDelayTicks or 5)
  local stagger = sh.staggerTicks or 2

  M.shower = M.shower or {}

  -- queue one meteor: lands at (lx,ly,lz) arriving FROM direction dir = (sin tilt cos yaw, sin tilt sin yaw, -cos tilt)
  local function add_meteor(atTick, lx, ly, lz, tilt, yaw, h, speed, scale, trailScale, smokeScale, coreMesh, coreSize)
    local st, ct = math.sin(tilt), math.cos(tilt)
    local dir = { X = st * math.cos(yaw), Y = st * math.sin(yaw), Z = -ct }
    local dist = h / math.max(ct, 0.2)
    local origin = { X = lx - dir.X * dist, Y = ly - dir.Y * dist, Z = lz - dir.Z * dist }
    local aimedRot = {
      Pitch = math.deg(math.atan(dir.Z, math.sqrt(dir.X * dir.X + dir.Y * dir.Y))),
      Yaw = math.deg(math.atan(dir.Y, dir.X)),
      Roll = 0.0,
    }
    M.shower[#M.shower + 1] = {
      atTick = atTick, spell = spell.id, origin = origin, rot = aimedRot, dir = dir,
      speed = speed, visualScale = scale, trailScale = trailScale, smokeScale = smokeScale,
      coreMesh = coreMesh, coreSize = coreSize, actor = actor,
    }
  end

  local mainTrail = sh.trailScale or 1.0
  local finTrail = sh.trailScaleFinale or mainTrail
  local mainSmoke = sh.smokeTrailScale or 0.8
  local finSmoke = sh.smokeTrailScaleFinale or mainSmoke
  local cores = sh.coreMeshes
  local cMin = sh.coreSizeMin or 55.0
  local cMax = sh.coreSizeMax or 95.0
  local function pick_core() if cores and #cores > 0 then return cores[math.random(#cores)] end return nil end
  for i = 1, count do
    local ang = math.random() * 2.0 * math.pi
    local rad = math.sqrt(math.random()) * radius
    local lx = target.X + math.cos(ang) * rad
    local ly = target.Y + math.sin(ang) * rad
    local tilt = math.rad(tiltDeg + (math.random() - 0.5) * 2.0 * tiltJit)
    local yaw = math.rad(tiltYawDeg + (math.random() - 0.5) * 2.0 * yawJit)
    local h = height + math.random() * hJit
    local speed = spdMin + math.random() * (spdMax - spdMin)
    local scale = sMin + math.random() * (sMax - sMin)
    local csize = cMin + math.random() * (cMax - cMin)
    add_meteor(baseTick + (i - 1) * stagger + math.random(0, 1), lx, ly, target.Z, tilt, yaw, h, speed, scale, mainTrail, mainSmoke, pick_core(), csize)
  end

  local fin = sh.finale
  if fin then
    local fcount = fin.count or 1
    local fdelay = fin.delayTicks or 3
    for k = 1, fcount do
      local ang = math.random() * 2.0 * math.pi
      local rad = (fin.radius or 0.0) * math.sqrt(math.random())
      local lx = target.X + math.cos(ang) * rad
      local ly = target.Y + math.sin(ang) * rad
      local tilt = math.rad(tiltDeg)
      local yaw = math.rad(tiltYawDeg)
      add_meteor(baseTick + count * stagger + fdelay + (k - 1) * 2, lx, ly, target.Z, tilt, yaw,
        fin.height or (height + hJit), fin.speed or (spdMax + 200.0), fin.scale or (sMax + 1.0), finTrail, finSmoke,
        pick_core(), sh.coreSizeFinale or 150.0)
    end
  end

  table.sort(M.shower, function(a, b) return a.atTick < b.atTick end)
  log(string.format('cast: %s -> %s (%d meteors%s, %s) target=%.0f,%.0f,%.0f', tostring(row), tostring(spell.name or spell.id),
    count, fin and (' + finale x' .. tostring(fin.count or 1)) or '', hit and 'trace' or 'ray-25m', target.X, target.Y, target.Z))
  Events.emit('cast', { spellId = spell.id, row = row })
end

-- called from the 10 Hz tick: spawn the meteors whose tick has come
function Projectiles.tick_shower()
  local list = M.shower
  if list == nil or #list == 0 then return end
  local player = M.player
  if not valid(player) then M.shower = {}; return end
  local keep = {}
  for i = 1, #list do
    local m = list[i]
    if m.atTick <= M.ticks then
      local spell = WI.Registry.SPELLS[m.spell] or SPELL
      local proj, nm = spawn_ball(spell, player, m.actor, m.origin, m.rot, m.dir, m.speed, m.visualScale, m.trailScale, m.smokeScale, m.coreMesh, m.coreSize)
      if PROBE and nm then log('probe meteor: ' .. tostring(nm)) end
    else
      keep[#keep + 1] = m
    end
  end
  M.shower = keep
end

-- ---------------------------------------------------------------------------
-- Firebomb (lob spells): ballistic arc to the traced camera aim point. Flight time T = clamp(dist /
-- lob.flightSpeed, minTime, maxTime); g = 980 * spell.gravityScale; velocity = (d/T) + 0.5*g*T up.
-- Rough v1.17: the impact is the normal fireball explosion + direct-hit damage (no AoE yet).
-- ---------------------------------------------------------------------------
function Projectiles.cast_lob(spell)
  local player = M.player
  if not valid(player) then log('lob: no player yet'); return end
  local row, src, equipped, actor = read_held(player)
  if not (equipped and cast_held_ok(row)) then
    log('lob: ignored - staff or sigil not held (row=' .. tostring(row) .. ' equipped=' .. tostring(equipped) .. ')')
    return
  end
  local lob = spell.lob or {}
  local target, hit, camDir = trace_camera_aim(player, lob.traceDistance or 6000.0)
  if target == nil then log('lob: no aim target'); return end
  if not hit and camDir then
    -- trace missed (aiming at sky / beyond range): fall back to a point fallbackDistance along the ray
    local td = lob.traceDistance or 6000.0
    local extra = td - (lob.fallbackDistance or 2500.0)
    target = { X = target.X - camDir.X * extra, Y = target.Y - camDir.Y * extra, Z = target.Z - camDir.Z * extra }
  end
  local loc = get_player_loc(player)
  if loc == nil then log('lob: no player loc'); return end
  local ctrl = get_player_rot(player)
  if ctrl == nil then log('lob: no aim rotation'); return end
  local fwd = rot_vec(ctrl)
  local muzzle = launch_point(player, loc, ctrl, fwd)
  if muzzle == nil then muzzle = { X = loc.X, Y = loc.Y, Z = loc.Z + 60.0 } end
  -- push the spawn a bit further out along the camera aim so the bomb does not pop in front of the camera
  local push = lob.muzzlePush or 0.0
  muzzle = { X = muzzle.X + fwd.X * push, Y = muzzle.Y + fwd.Y * push, Z = muzzle.Z + fwd.Z * push }
  local dx, dy, dz = target.X - muzzle.X, target.Y - muzzle.Y, target.Z - muzzle.Z
  local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
  local T = dist / (lob.flightSpeed or 1500.0)
  T = math.max(lob.minTime or 0.45, math.min(lob.maxTime or 1.8, T))
  local G = 980.0 * (spell.gravityScale or 1.0)
  local vx, vy, vz = dx / T, dy / T, dz / T + 0.5 * G * T
  local speed = math.sqrt(vx * vx + vy * vy + vz * vz)
  if speed < 1.0 then log('lob: degenerate velocity'); return end
  local dir = { X = vx / speed, Y = vy / speed, Z = vz / speed }
  local aimedRot = {
    Pitch = math.deg(math.atan(dir.Z, math.sqrt(dir.X * dir.X + dir.Y * dir.Y))),
    Yaw = math.deg(math.atan(dir.Y, dir.X)),
    Roll = 0.0,
  }
  local proj, nm = spawn_ball(spell, player, actor, muzzle, aimedRot, dir, speed, nil, nil, spell.smokeTrailScale or 1.0)
  if proj == nil then return end
  M.ballTarget = M.ballTarget or {}
  if nm then M.ballTarget[nm] = target end
  log(string.format('cast: %s -> %s lob T=%.2fs speed=%.0f target=%.0f,%.0f,%.0f (%s)',
    tostring(row), tostring(spell.name or spell.id), T, speed, target.X, target.Y, target.Z, hit and 'trace' or 'ray-25m'))
  Events.emit('cast', { spellId = spell.id, row = row })
end

-- ---------------------------------------------------------------------------
-- Scatter shot (v1.25): one cast spawns `scatter.count` fireballs fanned out horizontally around the
-- aim direction (uniform spread + random yaw/pitch jitter). Each pellet is a metatable copy of the
-- spell with the scatter overrides (visualScale / hitMeshScale / baseDamage / smokeTrailScale).
-- ---------------------------------------------------------------------------
function Projectiles.cast_scatter(spell)
  local player = M.player
  if not valid(player) then log('scatter: no player yet'); return end
  local row, src, equipped, actor = read_held(player)
  if not (equipped and cast_held_ok(row)) then
    log('scatter: ignored - staff or sigil not held (row=' .. tostring(row) .. ' equipped=' .. tostring(equipped) .. ')')
    return
  end
  local sc = spell.scatter or {}
  local loc = get_player_loc(player)
  if loc == nil then log('scatter: no player loc'); return end
  local ctrl = get_player_rot(player)
  if ctrl == nil then log('scatter: no aim rotation'); return end
  local fwd = rot_vec(ctrl)
  local muzzle, aimedRot, dir = launch_point(player, loc, ctrl, fwd)
  local count = sc.count or 3
  local spread = math.rad(sc.spreadDeg or 20.0)
  local yawBase = math.atan(dir.Y, dir.X)
  local pitchBase = math.atan(dir.Z, math.sqrt(dir.X * dir.X + dir.Y * dir.Y))
  local speed = spell.speed or 1500.0
  local made = 0
  for i = 1, count do
    local t = 0.0
    if count > 1 then t = -0.5 + (i - 1) / (count - 1) end
    local yaw = yawBase + t * spread + math.rad((math.random() - 0.5) * 2.0 * (sc.jitterDeg or 0.0))
    local pitch = pitchBase + math.rad((math.random() - 0.5) * 2.0 * (sc.pitchJitterDeg or 0.0))
    local d = { X = math.cos(pitch) * math.cos(yaw), Y = math.cos(pitch) * math.sin(yaw), Z = math.sin(pitch) }
    local rot = { Pitch = math.deg(pitch), Yaw = math.deg(yaw), Roll = 0.0 }
    local pellet = setmetatable({
      visualScale = sc.visualScale or spell.visualScale,
      hitMeshScale = sc.hitMeshScale or spell.hitMeshScale,
      baseDamage = sc.baseDamage or spell.baseDamage,
      smokeTrailScale = sc.smokeTrailScale or spell.smokeTrailScale,
    }, { __index = spell })
    local proj = spawn_ball(pellet, player, actor, muzzle, rot, d, speed, pellet.visualScale, nil, pellet.smokeTrailScale)
    if proj ~= nil then made = made + 1 end
  end
  log(string.format('cast: %s -> %s scatter x%d (spread %.0f deg) at %.0f cm/s (hand=%s pitch=%.1f yaw=%.1f)', tostring(row), tostring(spell.name or spell.id), made, sc.spreadDeg or 0, speed, tostring(aimedRot and 'hand_l' or 'body'), aimedRot and aimedRot.Pitch or 0, aimedRot and aimedRot.Yaw or 0))
  Events.emit('cast', { spellId = spell.id, row = row })
end

-- ---------------------------------------------------------------------------
-- v0.30 (user): BURST-FIRE — one cast releases spell.burst.count bolts at spell.burst.intervalTicks (10 Hz
-- tick steps) with a small random jitter around the aim direction. First bolt spawns right away, the rest are
-- queued in M.burstQueue and spawned by Projectiles.tick_burst() from the 10 Hz main tick.
-- ---------------------------------------------------------------------------
function Projectiles.cast_burst(spell)
  local player = M.player
  if not valid(player) then log('burst: no player yet'); return end
  local row, src, equipped, actor = read_held(player)
  if not (equipped and cast_held_ok(row)) then
    log('burst: ignored - spell item not held (row=' .. tostring(row) .. ' equipped=' .. tostring(equipped) .. ')')
    return
  end
  local b = spell.burst or {}
  local count = math.max(1, tonumber(b.count) or 3)
  local interval = math.max(0, tonumber(b.intervalTicks) or 1)
  local jitter = math.rad(tonumber(b.jitterDeg) or 1.5)
  local pjitter = math.rad(tonumber(b.pitchJitterDeg) or 1.0)
  local loc = get_player_loc(player)
  if loc == nil then log('burst: no player loc'); return end
  local ctrl = get_player_rot(player)
  if ctrl == nil then log('burst: no aim rotation'); return end
  local fwd = rot_vec(ctrl)
  local muzzle, aimedRot, dir, _bp, _bh, aimSrc = launch_point(player, loc, ctrl, fwd)
  local speed = spell.speed or 1800.0
  local baseYaw = math.atan(dir.Y, dir.X)
  local basePitch = math.atan(dir.Z, math.sqrt(dir.X * dir.X + dir.Y * dir.Y))
  M.burstQueue = M.burstQueue or {}
  local nowT = M.ticks or 0
  for i = 1, count do
    M.burstQueue[#M.burstQueue + 1] = {
      at = nowT + (i - 1) * interval, spell = spell, row = row, player = player, actor = actor,
      muzzle = { X = muzzle.X, Y = muzzle.Y, Z = muzzle.Z },
      baseYaw = baseYaw, basePitch = basePitch, jitter = jitter, pjitter = pjitter, speed = speed,
    }
  end
  log(string.format('cast: %s -> %s burst x%d (interval %.1fs, jitter %.1f deg) at %.0f cm/s (hand=%s aim=%s)',
    tostring(row), tostring(spell.name or spell.id), count, interval / 10, math.deg(jitter), speed,
    tostring(aimedRot and 'hand_l' or 'body'), tostring(aimSrc or '?')))
end

function Projectiles.tick_burst()
  local q = M.burstQueue
  if q == nil or #q == 0 then return end
  local nowT = M.ticks or 0
  local keep = {}
  for _, e in ipairs(q) do
    if nowT >= e.at then
      local yaw = e.baseYaw + (math.random() - 0.5) * 2.0 * e.jitter
      local pitch = e.basePitch + (math.random() - 0.5) * 2.0 * e.pjitter
      local d = { X = math.cos(pitch) * math.cos(yaw), Y = math.cos(pitch) * math.sin(yaw), Z = math.sin(pitch) }
      local rot = { Pitch = math.deg(pitch), Yaw = math.deg(yaw), Roll = 0.0 }
      spawn_ball(e.spell, e.player, e.actor, e.muzzle, rot, d, e.speed, nil, e.spell.trailScale, e.spell.smokeTrailScale)
    else
      keep[#keep + 1] = e
    end
  end
  M.burstQueue = keep
end

-- dispatch: shower spells -> cast_shower, lob spells -> cast_lob, scatter -> cast_scatter, else -> fire
function Projectiles.cast(spellId)
  local id = spellId
  if id == nil then
    local player = M.player
    local row = nil
    if valid(player) then
      local r, _, eq = read_held(player)
      if eq then row = r end
    end
    id = (row and (TEST_ROWS[row] or (WI.Registry.SIGILS and WI.Registry.SIGILS[row]))) or 'fireball'
  end
  local spell = WI.Registry.SPELLS[id] or SPELL
  -- v1.128: Pyromancy XP - every spell that goes off grants small XP (global Exp Multiplier applied inside)
  if WI.Pyromancy ~= nil and WI.Pyromancy.on_cast ~= nil then pcall(WI.Pyromancy.on_cast, id) end
  -- v1.63c: casting any other spell breaks an active Veil (Veil.on_player_cast ignores id == 'veil' itself)
  if WI.Veil and WI.Veil.on_player_cast then pcall(WI.Veil.on_player_cast, id) end
  if spell.kind == 'raise' then -- v1.89: Reanimate -> raise.lua (AC_ServantHandler)
    if WI.Raise and WI.Raise.cast then return WI.Raise.cast(spell) end
    log('cast: raise spell but the Raise module is missing')
    return
  end
  if spell.kind == 'tentacle' then -- release v0.1: Tentacle Bloom -> tentacle.lua (spawn BP_TentacleFlower at aim)
    if WI.Tentacle and WI.Tentacle.cast then return WI.Tentacle.cast(spell) end
    log('cast: tentacle spell but the Tentacle module is missing')
    return
  end
  if spell.kind == 'flight' then -- release v0.10: Flight -> flight.lua (CharacterMovement MOVE_Flying)
    if WI.Flight and WI.Flight.cast then return WI.Flight.cast(spell) end
    log('cast: flight spell but the Flight module is missing')
    return
  end
  if spell.kind == 'charm' then -- release v0.34: Charm -> charm.lua (living target -> temporary servant)
    if WI.Charm and WI.Charm.cast then return WI.Charm.cast(spell) end
    log('cast: charm spell but the Charm module is missing')
    return
  end
  if spell.kind == 'return_home' then -- v0.86: Return Home -> return_home.lua (teleport to the bed / respawn point)
    if WI.ReturnHome and WI.ReturnHome.cast then return WI.ReturnHome.cast(spell) end
    log('cast: return_home spell but the ReturnHome module is missing')
    return
  end
  if spell.kind == 'feast' then -- v1.62: Feast -> feast.lua (food buffs + hunger + clears tiredness + burst heal)
    if WI.Feast and WI.Feast.cast then return WI.Feast.cast(spell) end
    log('cast: feast spell but the Feast module is missing')
    return
  end
  if spell.kind == 'mend' then -- v1.63: Mend -> mend.lua (repairs durability of items in the player's containers)
    if WI.Mend and WI.Mend.cast then return WI.Mend.cast(spell) end
    log('cast: mend spell but the Mend module is missing')
    return
  end
  if spell.kind == 'veil' then -- v1.63: Veil -> veil.lua (unseen: detector off + nearby hostiles lose target/threat)
    if WI.Veil and WI.Veil.cast then return WI.Veil.cast(spell) end
    log('cast: veil spell but the Veil module is missing')
    return
  end
  if spell.kind == 'effigy' then -- v1.115: Effigy: Young Isabelle -> isabell_look.lua toggle on the aimed follower
    if WI.IsabellLook and WI.IsabellLook.cast_effigy then return WI.IsabellLook.cast_effigy(spell) end
    log('cast: effigy spell but the IsabellLook module is missing')
    return
  end
  if spell.kind == 'harvest' then -- v1.64: Harvest -> harvest.lua (ores + trees aimed cluster, stamina cost)
    if WI.Harvest and WI.Harvest.cast then return WI.Harvest.cast(spell) end
    log('cast: harvest spell but the Harvest module is missing')
    return
  end
  if spell.shower then return Projectiles.cast_shower(spell) end
  if spell.lob then return Projectiles.cast_lob(spell) end
  if spell.scatter then return Projectiles.cast_scatter(spell) end
  if spell.burst then return Projectiles.cast_burst(spell) end -- v0.30: burst-fire spells
  return Projectiles.fire(spell.id)
end

-- ---------------------------------------------------------------------------
-- Projectiles.cleanup: destroy fireballs that landed (CheckHit hook), outlived their TTL, or
-- reflected upward after being fired level/downward (they must never escape into the sky)
-- ---------------------------------------------------------------------------
function Projectiles.cleanup()
  tick_hit_vfx() -- v1.32: destroy hit-VFX bursts past their ttl (looping systems); one-shots already auto-destroyed
  if next(M.killBalls) == nil and next(M.ballTTL) == nil then return end
  local okK, arrK = pcall(FindAllOf, 'BP_Projectile_Fireball_C')
  if not (okK and type(arrK) == 'table') then return end
  local nowT = os.time()
  local seen = {}
  for _, p in ipairs(arrK) do
    local nm = obj_name(p)
    seen[nm] = true
    local z = nil
    local lx, ly = nil, nil
    if M.ballDirZ[nm] ~= nil then
      local okL, lv = pcall(function() return p:K2_GetActorLocation() end)
      local lt = okL and vec_table(unwrap(lv)) or nil
      if lt then z = lt.Z; lx = lt.X; ly = lt.Y end
    end
    local why = nil
    if M.killBalls[nm] then why = 'hit'
    elseif M.ballTTL[nm] ~= nil and nowT >= M.ballTTL[nm] then why = 'ttl'
    elseif z ~= nil and M.ballDirZ[nm] ~= nil and M.ballDirZ[nm] <= 0.0 and M.ballPrevZ[nm] ~= nil and (z - M.ballPrevZ[nm]) > 8.0 then
      why = 'bounce'
    end
    if z ~= nil then M.ballPrevZ[nm] = z end
    if why ~= nil then
      pcall(function() p:K2_DestroyActor() end)
      if PROBE then
        local msg = 'probe cleanup: ' .. nm .. ' why=' .. tostring(why)
        if lx and ly and z then
          msg = msg .. string.format(' at=%.0f,%.0f,%.0f', lx, ly, z)
          local tg = M.ballTarget and M.ballTarget[nm]
          if tg then
            local ddx, ddy, ddz = lx - tg.X, ly - tg.Y, z - tg.Z
            msg = msg .. string.format(' targetDist=%.0f', math.sqrt(ddx * ddx + ddy * ddy + ddz * ddz))
          end
        end
        log(msg)
      end
      if M.ballTarget then M.ballTarget[nm] = nil end
      Events.emit('cleanup', nm, why)
      M.killBalls[nm] = nil
      M.ballTTL[nm] = nil
      M.ballDirZ[nm] = nil
      M.ballPrevZ[nm] = nil
      if M.ballSpell then M.ballSpell[nm] = nil end
    end
  end
  for nm in pairs(M.ballTTL) do if not seen[nm] then M.ballTTL[nm] = nil; M.ballDirZ[nm] = nil; M.ballPrevZ[nm] = nil; if M.ballSpell then M.ballSpell[nm] = nil end end end
  for nm in pairs(M.killBalls) do if not seen[nm] then M.killBalls[nm] = nil; if M.ballSpell then M.ballSpell[nm] = nil end end end
end

-- v1.103: exported for StaffStrike (school hit bursts reuse the same group format + ttl cleanup)
Projectiles.spawn_hit_vfx = spawn_hit_vfx
Projectiles.spawn_one_vfx = spawn_one_vfx

-- v0.83 FAMILIAR (familiar.lua): a companion casts one fireball. caster = follower actor (instigator),
-- origin / aim = world points (cm); reuses spawn_ball -> real BP_Projectile_Fireball_C, burn hit hook,
-- cleanup tracker (M.ballTTL / M.killBalls / M.ballSpell keyed by projectile name).
function Projectiles.companion_fire(caster, spell, origin, aim)
  if not (valid(caster) and spell ~= nil and origin ~= nil and aim ~= nil) then return false end
  local dx, dy, dz = aim.X - origin.X, aim.Y - origin.Y, aim.Z - origin.Z
  local len = math.sqrt(dx * dx + dy * dy + dz * dz)
  if len < 1.0 then return false end
  local dir = { X = dx / len, Y = dy / len, Z = dz / len }
  local aimedRot = {
    Pitch = math.deg(math.atan(dir.Z, math.sqrt(dir.X * dir.X + dir.Y * dir.Y))),
    Yaw = math.deg(math.atan(dir.Y, dir.X)),
    Roll = 0.0,
  }
  local speed = spell.speed or 1500.0
  local proj = spawn_ball(spell, caster, nil, { X = origin.X, Y = origin.Y, Z = origin.Z }, aimedRot, dir, speed, nil, spell.trailScale, spell.smokeTrailScale)
  return proj ~= nil
end

return Projectiles

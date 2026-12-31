-- ===========================================================================
-- MODULE: FamiliarNative (v1.94 probe F4; v1.99 DEFAULT ON) — native ranged-attack for the human followers.
--   Feedback (Izrok): followers punch in melee / charge in when ordered to attack ("when i give the order
--   to attack, they engage with fists"); user: "can we gate/remove [melee] ... the satyr. it also has very
--   accurate targeting". BP_UAI_Base has a native ranged-attack branch: bool `Ranged` + class
--   `RangedProjectile` + `RangedRange` + `RangedAttackDelayBase` (Satyr: Ranged=true + BP_Projectile_Stone_C;
--   Troll / WildlingFemale archers: Ranged=true + arrow projectiles; Isabell's blueprint references
--   BP_Projectile_Fireball_C but Ranged stays false).
--   v1.99 (user: "we already know baseline behavior doesnt work with the spellcasting ... make F4 the default
--   unless you need the F4 press for probing"): AUTO mode - every customized human follower (class
--   'Customized', GetIsFollower or Is Entity Servant) gets Ranged=true + RangedProjectile=BP_Projectile_Fireball_C
--   + RangedRange/AttackDelay from Registry.FAMILIAR_NATIVE as soon as she is found (game-thread tick; new
--   actors after area transitions get it automatically). Lua Familiar fireballs are OFF by default now
--   (Registry.FAMILIAR.enabled=false; F10 turns them on as a fallback).
--   F4 = manual override / probe: switches native ranged OFF (restores the original values) and back ON; auto
--   mode stays off while manually disabled. Logs tagged `familiar-native: ...`. main.lua binds F4 + ticks this.
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx, obj_name = Host.valid, Host.unwrap, Host.idx, Host.obj_name
local FamiliarNative = {}

local function cfg()
  return (WI.Registry and WI.Registry.FAMILIAR_NATIVE) or {}
end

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
  return nil
end

local function read_num(a, k)
  local ok, v = pcall(function() return a[k] end)
  if ok and v ~= nil then return tonumber(unwrap(v)) end
  return nil
end

-- v1.102 forced-cast helpers (same logic familiar.lua used for the Lua fireballs)
local function same_obj(a, b)
  if not (valid(a) and valid(b)) then return false end
  if a == b then return true end
  local aa, ab = nil, nil
  pcall(function() aa = a:GetAddress() end)
  pcall(function() ab = b:GetAddress() end)
  return aa ~= nil and aa == ab
end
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

-- v1.100: GetName alone failed on class objects (v1.99 run logged 'UClass: 0x...') -> try the usual accessors
local function class_name_of(v)
  if v == nil then return 'nil' end
  local u = unwrap(v)
  for _, f in ipairs({
    function() return u:GetName() end,
    function() return u:GetFullName() end,
    function() return u:GetPathName() end,
    function() return u:ToString() end,
  }) do
    local ok, n = pcall(f)
    if ok and type(n) == 'string' and n ~= '' then return n end
  end
  return tostring(u)
end

-- unique per-actor key (obj_name(actor) is the class name for actors -> collisions with 2+ followers)
local function akey(a)
  local addr = nil
  pcall(function() addr = a:GetAddress() end)
  if addr ~= nil then return tostring(addr) end
  local fn = nil
  pcall(function() fn = a:GetFullName() end)
  if fn ~= nil then return tostring(fn) end
  return tostring(obj_name(a))
end

local function find_followers(player)
  local out = {}
  local okA, arr = pcall(FindAllOf, 'BP_UAI_Base_C')
  if not (okA and type(arr) == 'table') then return out end
  for _, cand in ipairs(arr) do
    local a = unwrap(cand)
    if valid(a) and a ~= player then
      local nm = tostring(obj_name(a))
      local isHuman = nm:find('Customized', 1, true) ~= nil
      if isHuman and (call_bool_fn(a, 'GetIsFollower') == true or call_bool_fn(a, 'Is Entity Servant') == true) then
        out[#out + 1] = a
      end
    end
  end
  return out
end

-- v1.97: class resolution with per-candidate diagnostics (v1.96 run: Host.resolve_class failed for
-- BP_Projectile_Fireball from the F4 keybind callback -> probe bailed before touching anything)
local function resolve_class_dbg(path)
  if path == nil then return nil, nil end
  local full = Host.resolve_class and Host.resolve_class(path) or nil
  local cls = nil
  if full ~= nil and Host.reload_class ~= nil then cls = Host.reload_class(full) end
  if cls ~= nil then return cls, full end
  local pkg, name = path:match('^(.*)/([^/]+)$')
  local notes = {}
  if pkg ~= nil then
    for _, cand in ipairs({ pkg .. '/' .. name .. '.' .. name .. '_C', pkg .. '/' .. name .. '.' .. name, path, pkg .. '/' .. name }) do
      local okL, rL = pcall(LoadAsset, cand)
      local vL = unwrap(rL)
      local okF, rF = pcall(StaticFindObject, cand)
      local vF = unwrap(rF)
      notes[#notes + 1] = string.format('%s[L ok=%s type=%s valid=%s | F ok=%s valid=%s]',
        tostring(cand:match('[^/]+$')), tostring(okL), type(rL), tostring(vL ~= nil and valid(vL)), tostring(okF), tostring(vF ~= nil and valid(vF)))
      for _, v in ipairs({ vL, vF }) do
        if v ~= nil and valid(v) and Host.looks_like_class ~= nil and Host.looks_like_class(v) then
          return v, cand
        end
      end
    end
  end
  log('familiar-native: resolve detail - resolve_class=' .. tostring(full) .. ' | ' .. table.concat(notes, ' | '))
  return nil, nil
end

local function read_before(a)
  return {
    Ranged = idx(a, 'Ranged'),
    RangedRange = read_num(a, 'RangedRange'),
    RangedAttackDelayBase = read_num(a, 'RangedAttackDelayBase'),
    RangedProjectile = idx(a, 'RangedProjectile'),
    MeleeRange = read_num(a, 'MeleeRange'),
  }
end

local function write_native(a, cls, c)
  local ok1, e1 = pcall(function() a.Ranged = true end)
  local ok2, e2 = pcall(function() a.RangedRange = tonumber(c.range) or 1500.0 end)
  local ok3, e3 = pcall(function() a.RangedAttackDelayBase = tonumber(c.attackDelay) or 2.5 end)
  local ok4, e4 = pcall(function() a.RangedProjectile = cls end)
  -- v1.105 PROBE: inflate MeleeRange (AI melee-range trick; nil keeps the original)
  if c.meleeRange ~= nil then pcall(function() a.MeleeRange = tonumber(c.meleeRange) end) end
  return ok1, e1, ok2, e2, ok3, e3, ok4, e4
end

local function apply_one(a, cls, c, tag)
  local key = akey(a)
  local before = read_before(a)
  local ok1, e1, ok2, e2, ok3, e3, ok4, e4 = write_native(a, cls, c)
  if M.fnProbeSaved[key] == nil then M.fnProbeSaved[key] = before end
  log(string.format('familiar-native: %s %s BEFORE Ranged=%s RangedRange=%s AttackDelay=%s RangedProjectile=%s',
    tag, tostring(obj_name(a)), tostring(before.Ranged), tostring(before.RangedRange), tostring(before.RangedAttackDelayBase),
    class_name_of(before.RangedProjectile)))
  log(string.format('familiar-native: %s %s SET Ranged=%s(%s) RangedRange=%s(%s) AttackDelay=%s(%s) RangedProjectile=%s(%s) | readback Ranged=%s RangedRange=%s AttackDelay=%s RangedProjectile=%s MeleeRange=%s',
    tag, tostring(obj_name(a)), tostring(ok1), tostring(e1), tostring(ok2), tostring(e2), tostring(ok3), tostring(e3), tostring(ok4), tostring(e4),
    tostring(idx(a, 'Ranged')), tostring(read_num(a, 'RangedRange')), tostring(read_num(a, 'RangedAttackDelayBase')),
    class_name_of(idx(a, 'RangedProjectile')), tostring(read_num(a, 'MeleeRange'))))
  return idx(a, 'Ranged') == true
end

-- manual apply (F4 ON / dress_actor-style callers)
function FamiliarNative.apply(player)
  player = player or M.player
  if not valid(player) then log('familiar-native: no player'); return end
  local c = cfg()
  local cls, how = resolve_class_dbg(c.projectile)
  if cls == nil then log('familiar-native: fireball class not resolved from ' .. tostring(c.projectile)); return end
  log('familiar-native: fireball class resolved via ' .. tostring(how))
  local fol = find_followers(player)
  if #fol == 0 then log('familiar-native: no customized follower found'); return end
  M.fnProbeSaved = M.fnProbeSaved or {}
  for _, a in ipairs(fol) do
    apply_one(a, cls, c, 'F4')
    M.fnAutoActive = M.fnAutoActive or {}
    M.fnAutoActive[akey(a)] = true
  end
  if M.familiarOn == true then
    M.fnPrevFamiliarOn = true
    M.familiarOn = false
  end
  M.fnProbeOn = true
  log('familiar-native: native ranged ON (' .. tostring(#fol) .. ' follower(s)); Lua familiar fireballs paused while on')
  pcall(function() Host.hint(player, 'Native ranged fireballs ON (F4 toggles)', 3.0) end)
end

function FamiliarNative.restore(player)
  player = player or M.player
  local saved = M.fnProbeSaved or {}
  local n = 0
  local okA, arr = pcall(FindAllOf, 'BP_UAI_Base_C')
  if okA and type(arr) == 'table' then
    for _, cand in ipairs(arr) do
      local a = unwrap(cand)
      if valid(a) then
        local key = akey(a)
        local b = saved[key]
        if b ~= nil then
          pcall(function() a.Ranged = (b.Ranged == true) end)
          if b.RangedRange ~= nil then pcall(function() a.RangedRange = b.RangedRange end) end
          if b.RangedAttackDelayBase ~= nil then pcall(function() a.RangedAttackDelayBase = b.RangedAttackDelayBase end) end
          if b.MeleeRange ~= nil then pcall(function() a.MeleeRange = b.MeleeRange end) end
          pcall(function() a.RangedProjectile = b.RangedProjectile end)
          log(string.format('familiar-native: RESTORED %s Ranged=%s RangedRange=%s AttackDelay=%s RangedProjectile=%s',
            tostring(obj_name(a)), tostring(idx(a, 'Ranged')), tostring(read_num(a, 'RangedRange')),
            tostring(read_num(a, 'RangedAttackDelayBase')), class_name_of(idx(a, 'RangedProjectile'))))
          saved[key] = nil
          if M.fnAutoActive ~= nil then M.fnAutoActive[key] = nil end
          n = n + 1
        end
      end
    end
  end
  M.fnProbeOn = false
  if M.fnPrevFamiliarOn ~= nil then
    M.familiarOn = M.fnPrevFamiliarOn
    M.fnPrevFamiliarOn = nil
  end
  log('familiar-native: restore done (' .. tostring(n) .. ' follower(s)); Lua familiar=' .. tostring(M.familiarOn))
  pcall(function() Host.hint(player, 'Native ranged fireballs OFF', 2.5) end)
end

-- v1.99: class cached as a path (LoadAsset results are not rooted -> reload on use)
local function ensure_class(c)
  local cls = nil
  if M.fnClassPath ~= nil and Host.reload_class ~= nil then cls = Host.reload_class(M.fnClassPath) end
  if cls ~= nil then return cls end
  local how = nil
  cls, how = resolve_class_dbg(c.projectile)
  if cls == nil then
    if not M.fnResolveFailLogged then
      M.fnResolveFailLogged = true
      log('familiar-native: auto - fireball class not resolved from ' .. tostring(c.projectile) .. ' (will retry)')
    end
    return nil
  end
  M.fnResolveFailLogged = false
  M.fnClassPath = how
  log('familiar-native: auto - fireball class resolved via ' .. tostring(how))
  return cls
end

-- v1.100 diagnostic (v1.99 run: Ranged=true + fireball class written & read back, but "combat no fireballs"):
-- hook the follower's attack entry points to see WHICH one her AI actually calls in combat.
local FN_HOOKS = {
  { name = 'AttackRanged', path = '/Game/Blueprints/Characters/BP_UAI_Base.BP_UAI_Base_C:AttackRanged' },
  { name = 'AttackMelee', path = '/Game/Blueprints/Characters/BP_UAI_Base.BP_UAI_Base_C:AttackMelee' },
  { name = 'Shoot_BPI', path = '/Game/Blueprints/Characters/BP_UAI_Base.BP_UAI_Base_C:Shoot_BPI' },
}
local function install_hooks()
  if M.fnHooksDone then return end
  M.fnHooksDone = true
  if RegisterHook == nil then log('familiar-native: hooks - RegisterHook missing'); return end
  M.fnHookCounts = M.fnHookCounts or {}
  local parts = {}
  for _, h in ipairs(FN_HOOKS) do
    local ok = pcall(RegisterHook, h.path, function(self, ...)
      pcall(function()
        local a = self ~= nil and self.get ~= nil and self:get() or self
        a = unwrap(a)
        if not valid(a) then return end
        local nm = tostring(obj_name(a))
        if not nm:find('Customized', 1, true) then return end
        if call_bool_fn(a, 'GetIsFollower') ~= true and call_bool_fn(a, 'Is Entity Servant') ~= true then return end
        if h.name == 'AttackRanged' then M.fnLastRangedHook = os.clock() end
        local n = (M.fnHookCounts[h.name] or 0) + 1
        M.fnHookCounts[h.name] = n
        if n <= 12 then
          local dnote = ''
          local pa = M.player
          if valid(pa) then
            local l1, l2 = Host.get_player_loc(a), Host.get_player_loc(pa)
            if l1 ~= nil and l2 ~= nil then
              local dx, dy, dz = l1.X - l2.X, l1.Y - l2.Y, l1.Z - l2.Z
              dnote = string.format(' dist=%.0fcm', math.sqrt(dx * dx + dy * dy + dz * dz))
            end
          end
          log(string.format('familiar-native: hook %s #%d on %s (Ranged=%s MeleeRange=%s%s)', h.name, n, nm,
            tostring(idx(a, 'Ranged')), tostring(read_num(a, 'MeleeRange')), dnote))
        end
        -- v1.109: her melee attack is the trigger for our own spell chain (Lua fireball + cast anim)
        if h.name == 'AttackMelee' and M.fnTriggerCast ~= false then
          -- v1.121: a Goddess-effigy follower switches from ABP_Godess to her own anim BP for the swing/cast
          if WI.GoddessEffigy ~= nil and WI.GoddessEffigy.on_attack ~= nil then pcall(WI.GoddessEffigy.on_attack, a) end
          local Fam = WI.Familiar
          if Fam ~= nil and Fam.cast_for ~= nil then pcall(Fam.cast_for, a, 'AttackMelee') end
        end
      end)
    end)
    parts[#parts + 1] = h.name .. '=' .. tostring(ok)
  end
  log('familiar-native: attack hooks - ' .. table.concat(parts, ' '))
end

-- v1.106: play the player's staff cast animation on the follower's mesh right after the forced AttackRanged
-- (AttackRanged itself plays her MeleeAttack fist anim -> looked like a distant punch). Same call shape as
-- familiar.lua v0.85 play_cast_anim (worked in game: 'cast anim OK via slot DefaultSlot').
local function asset_path(p)
  if p == nil or p == '' then return nil end
  if p:find('%.') then return p end
  return p .. '.' .. (p:match('([^/]+)$') or p)
end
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

-- v1.102: pick the nearest hostile that is actually fighting us (its AI target is the player or this follower)
-- within RangedRange of the follower (old familiar.lua pick_target filter, without the LOS trace)
local function find_ranged_target(player, follower, c)
  local okA, arr = pcall(FindAllOf, 'BP_UAI_Base_C')
  if not (okA and type(arr) == 'table') then return nil, nil end
  local fl = Host.get_player_loc(follower)
  if fl == nil then return nil, nil end
  local maxR = tonumber(c.range) or 1500.0
  local minR = 150.0
  local best, bestD = nil, nil
  for _, cand in ipairs(arr) do
    local a = unwrap(cand)
    if valid(a) and a ~= follower and a ~= player then
      if call_bool_fn(a, 'GetIsFollower') ~= true and call_bool_fn(a, 'Is Entity Servant') ~= true and call_bool_fn(a, 'Is Dead') ~= true then
        if is_enemy_of(a, player) == true then
          local tt = read_target_of(a)
          local engaged = same_obj(tt, player) or same_obj(tt, follower)
          if engaged then
            local al = Host.get_player_loc(a)
            if al ~= nil then
              local dx, dy, dz = al.X - fl.X, al.Y - fl.Y, al.Z - fl.Z
              local d = math.sqrt(dx * dx + dy * dy + dz * dz)
              if d >= minR and d <= maxR and (bestD == nil or d < bestD) then
                best, bestD = a, d
              end
            end
          end
        end
      end
    end
  end
  return best, bestD
end

-- v1.99 AUTO mode: native ranged fireballs are the default for every customized follower (10 Hz tick from
-- main.lua; scans every 5th tick = 0.5 s, only while at least one customized follower exists)
function FamiliarNative.tick()
  local c = cfg()
  if c.auto == false then return end
  if M.fnManualOff == true then return end
  if not M.fnHooksDone then install_hooks() end
  if ((M.ticks or 0) % 5) ~= 0 then return end
  local player = M.player
  if not valid(player) then return end
  local fol = find_followers(player)
  if #fol == 0 then return end
  local cls = ensure_class(c)
  if cls == nil then return end
  M.fnProbeSaved = M.fnProbeSaved or {}
  M.fnAutoActive = M.fnAutoActive or {}
  for _, a in ipairs(fol) do
    local key = akey(a)
    if M.fnProbeSaved[key] == nil then
      -- new follower actor (first seen / re-spawned after an area transition): snapshot + native ranged
      apply_one(a, cls, c, 'auto')
      M.fnAutoActive[key] = true
      M.fnProbeOn = true
    elseif M.fnAutoActive[key] and idx(a, 'Ranged') ~= true then
      -- the game reset Ranged -> re-assert (log once per actor)
      if not M.fnReassertLogged[key] then
        M.fnReassertLogged[key] = true
        log('familiar-native: auto - Ranged was reset by game on ' .. tostring(obj_name(a)) .. ', re-applying')
      end
      pcall(function() a.Ranged = true end)
      pcall(function() a.RangedRange = tonumber(c.range) or 1500.0 end)
      pcall(function() a.RangedAttackDelayBase = tonumber(c.attackDelay) or 2.5 end)
      pcall(function() a.RangedProjectile = cls end)
    end
  end
  -- v1.102: the follower AI ignores Ranged=true (v1.101 hooks: AttackMelee only) -> drive the game's own
  -- AttackRanged(HitTarget) on a cooldown so the engine plays her attack + spawns RangedProjectile (fireball)
  if c.forceCast ~= false then
    local now = os.clock()
    M.fnCastNext = M.fnCastNext or {}
    for _, a in ipairs(fol) do
      local key = akey(a)
      local nxt = M.fnCastNext[key] or 0
      if now >= nxt then
        local lastHook = M.fnLastRangedHook or 0
        if now - lastHook >= 2.0 then
          local target, d = find_ranged_target(player, a, c)
          if target ~= nil then
            M.fnCastNext[key] = now + (tonumber(c.attackDelay) or 2.5)
            local ok, err = pcall(function() return a['AttackRanged'](a, target) end)
            log(string.format('familiar-native: forced AttackRanged on %s -> %s dist=%.0f ok=%s%s', tostring(obj_name(a)), tostring(obj_name(target)),
              d or 0, tostring(ok), ok and '' or (' err=' .. tostring(err):sub(1, 100))))
            -- v1.106: override the fist anim with the staff cast anim
            if ok then
              local cOk, cHow = play_cast_anim(a, c)
              M.fnCastAnimCount = (M.fnCastAnimCount or 0) + 1
              if M.fnCastAnimCount <= 3 then
                log(string.format('familiar-native: cast anim on follower ok=%s (%s) [%d]', tostring(cOk), tostring(cHow), M.fnCastAnimCount))
              end
            end
          end
        end
      end
    end
  end
end

-- F4 = manual override: OFF (restore originals, auto stays off) / ON (apply now, auto resumes)
function FamiliarNative.toggle(player)
  player = player or M.player
  if M.fnManualOff == true then
    M.fnManualOff = false
    M.fnProbeOn = true
    log('familiar-native: F4 - native ranged auto ON again')
    FamiliarNative.apply(player)
  else
    M.fnManualOff = true
    FamiliarNative.restore(player)
    log('familiar-native: F4 - native ranged OFF (manual override; F4 again turns it back on)')
  end
end

return FamiliarNative

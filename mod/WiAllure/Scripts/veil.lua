-- ===========================================================================
-- MODULE: Veil (v1.65) — "Veil" spell (Illusion / allure, sigil SigilVeil). Stealth utility, redesigned after
--   the live v1.64 test (AIDetectorCollision turned out to be the player's own awareness component, clearing
--   target/threat every 0.5 s could not hold aggro, and nothing hid the caster).
--   Mechanics (user 2026-12-29: "i like the pacify bubble approach as long as the overhead isnt too much ...
--   also like the idea of unallowed while in a combat state"; "you can loot boxes and such that dont need a
--   key"):
--     * CAST GATE (v1.67; v1.71 game state; v1.72 + enemy targeting, wildlife excluded): only out of combat —
--       refused while the game's own combat state says so (player `Combat Status` E_Combat: 0 Peaceful /
--       1 Tension / 2 Combat ~= 0, or the player `In Combat` bool true; `Get Combat Status` / `is In Combat`
--       only when the enum is unreadable) OR an ENEMY hostile (`TargetIsEnemy_BPI == true`) within
--       spec.radius has the PLAYER as its target. Passive wildlife (Faction SmallAnimals / FriendlyToPlayer… or
--       class name in nonHostileClasses) is excluded from the hostile scan entirely (v1.72 - deer/stag fleeing
--       the player both target the player AND return enemy=true while the game says Peaceful(0)).
--       Hint `Veil: cannot vanish in combat`, no cooldown.
--     * while veiled (spec.durationSec 30 s at most):
--         - the caster's actor is hidden (SetActorHiddenInGame(true), restored on end) — invisible look
--           (a true translucent material would need a pak);
--         - PACIFY BUBBLE every spec.tickSec (0.5 s) within spec.radius (25 m): each hostile gets
--           ClearTargetActor_BPI + ClearThreatActor_BPI + `Pacify Entity(true, spec.pacifySec)` (fallback
--           `Set Pacified`), refreshed each tick; all pacified actors are released (`Pacify Entity(false)`)
--           when the veil ends. Distance check first so distant actors cost one call.
--     * BREAKS: hit (Health drops), casting any other spell (Projectiles.cast -> Veil.on_player_cast), opening
--       a LOCKED chest (UI_HUD:OpenContainer hook -> owner is BP_LockedChest with IsLocked == true), or
--       recasting Veil (manual drop). Unlocked containers never break the veil (loot while unseen).
--     * cooldown spec.cooldownSec (30 s) starts when the veil ends; burst VFX at the caster's feet cast + end.
--   Config: Registry.SPELLS.veil.veil. Logs tagged `veil: ...`.
--   Entry: Projectiles.cast -> kind == 'veil' -> Veil.cast(spell); Veil.tick() from main.lua's 10 Hz tick;
--          Projectiles.cast -> Veil.on_player_cast(spellId); UI_HUD:OpenContainer hook -> Veil.on_container_open.
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx, obj_name = Host.valid, Host.unwrap, Host.idx, Host.obj_name
local Veil = {}

local END_HINT = {
  level = 'Veil ended (area change)',
  duration = 'Veil faded',
  cancelled = 'Veil dropped',
  hit = 'Veil broken (hit)',
  cast = 'Veil broken (cast)',
  locked = 'Veil broken (locked chest)',
  attack = 'Veil broken (attack)',
}
local HOOK_PATH = '/Game/EasySurvivalRPG/Blueprints/UserInterface/HUD/UI_HUD.UI_HUD_C:OpenContainer'

local function hint(player, text, secs)
  pcall(function() Host.hint(player, text, secs or 2.5) end)
end

local function short_name(a)
  local s = tostring(obj_name(a))
  return s:match('^([^%s/]+)') or s
end

local function dist3(a, b)
  if a == nil or b == nil then return 1e9 end
  local dx, dy, dz = a.X - b.X, a.Y - b.Y, a.Z - b.Z
  return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- call a BP bool-returning function with an out param (same helper shape as charm.lua / familiar.lua)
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

local function read_hp(player)
  if not valid(player) then return nil end
  local ok, hp, mx = pcall(function()
    local t1, t2, t3 = {}, {}, {}
    player:GetHealthInfo_BPI(t1, t2, t3)
    return tonumber(unwrap(idx(t1, 'Health'))), tonumber(unwrap(idx(t2, 'MaxHealth')))
  end)
  if ok then return hp, mx end
  return nil
end

-- pacify call (same as charm.lua uses for the charmed original): 'Pacify Entity'(on, seconds, ...) or
-- fallback 'Set Pacified'(on, seconds)
local function set_pacified(actor, on, seconds)
  if not valid(actor) then return false, 'invalid actor' end
  local ok, err = pcall(function() actor['Pacify Entity'](actor, on, seconds or 0.0, 0.0) end)
  if ok then return true, 'Pacify Entity' end
  local ok2, err2 = pcall(function() actor['Set Pacified'](actor, on, seconds or 0.0) end)
  if ok2 then return true, 'Set Pacified' end
  return false, tostring(err) .. ' | ' .. tostring(err2)
end

-- hide / show the caster's actor while veiled (the invisible look); restored on end
local function set_player_hidden(player, hidden)
  local ok, err = pcall(function() player:SetActorHiddenInGame(hidden) end)
  if ok then return true, 'SetActorHiddenInGame(' .. tostring(hidden) .. ')' end
  local mesh = unwrap(idx(player, 'Mesh'))
  if valid(mesh) then
    local ok2, err2 = pcall(function() mesh:SetVisibility(not hidden, false) end)
    if ok2 then return true, 'Mesh:SetVisibility(' .. tostring(not hidden) .. ')' end
    return false, tostring(err) .. ' | ' .. tostring(err2)
  end
  return false, tostring(err)
end

-- stock burst FX via Projectiles.spawn_hit_vfx (groups = { { scale, ttl, assets = { paths... } }, ... })
local function spawn_burst(player, groups)
  if groups == nil or #groups == 0 then return end
  local Proj = WI.Projectiles
  if not (Proj and Proj.spawn_hit_vfx) then log('veil: vfx skipped - Projectiles.spawn_hit_vfx missing'); return end
  local loc = Host.get_player_loc(player)
  if loc == nil then return end
  pcall(Proj.spawn_hit_vfx, loc, groups)
end

-- v1.66 (user 2026-12-30: "footsteps for sure, maaaybe the orb too"): hidden-caster position cues so the
-- player can judge their position (jumps etc.) while the mesh is hidden.
-- orb = one small persistent glow spawned at the feet at cast, moved to the caster each tick, destroyed on end
-- (a separate world component - the hidden actor would hide an attached one).
local function spawn_orb(player, spec)
  if spec.markerOrb ~= true then return nil end -- v1.66: opt-in only (user: the orb is too diffuse to track)
  local Proj = WI.Projectiles
  if not (Proj and Proj.spawn_one_vfx) then return nil, 'Projectiles.spawn_one_vfx missing' end
  local loc = Host.get_player_loc(player)
  if loc == nil then return nil, 'no player location' end
  local p = { X = loc.X, Y = loc.Y, Z = loc.Z + (tonumber(spec.markerOrbZ) or 5.0) }
  local comp, err = Proj.spawn_one_vfx(spec.markerOrbAsset or '/Game/VFX/RPGEffects/ParticlesNiagara/StatusEffects/MagicGlow/NS_Status_Magic_Glow',
    p, tonumber(spec.markerOrbScale) or 0.35)
  if comp == nil then return nil, tostring(err) end
  return comp
end

local function move_orb(st, player, spec)
  if st == nil or not valid(st.orb) then return end
  local loc = Host.get_player_loc(player)
  if loc == nil then return end
  local p = { X = loc.X, Y = loc.Y, Z = loc.Z + (tonumber(spec and spec.markerOrbZ) or 5.0) }
  local ok = pcall(function() st.orb:SetWorldLocation(p) end)
  if not ok then pcall(function() st.orb:K2_SetWorldLocation(p, false, nil, false) end) end
end

local function destroy_orb(st)
  local comp = st and st.orb or nil
  if st ~= nil then st.orb = nil end
  if comp ~= nil and valid(comp) then
    local ok = pcall(function() comp:DestroyComponent() end)
    if not ok then pcall(function() comp:K2_DestroyComponent(comp) end) end
    return true
  end
  return false
end

local function veil_spec()
  local spell = WI.Registry and WI.Registry.SPELLS and WI.Registry.SPELLS.veil
  return (spell and spell.veil) or {}
end

-- v1.72 (user 2026-12-30: "there is only so much wildlife in the game. can we exclude them by name to
-- workaround the broader tag issue?"): passive wildlife is tagged hostile by TargetIsEnemy_BPI/GetAttitude
-- (deer/stag returned enemy=true in the live log). Exclude wildlife from the hostile scan (combat gate +
-- pacify bubble) by Faction enum E_Faction (SmallAnimals=2, Chickens=4, Pigs=5, FriendlyToPlayer=12,
-- Slave=13) with a class-name fallback list - Registry.SPELLS.veil.veil.nonHostileFactions / nonHostileClasses.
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
      if ne <= 4 then return ne end -- E_Faction: NewEnumerator0..3 = 0..3, NewEnumerator5..15 = 4..14
      return ne - 1
    end
  end
  return nil
end

-- the actor's Faction: property 'Faction' (E_Faction byte) then GetFaction_BPI out 'Faction'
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

-- true when the actor is passive wildlife (Faction in nonHostileFactions, or class in nonHostileClasses)
local function is_passive_wildlife(a, vsp)
  local skipFac = (vsp and vsp.nonHostileFactions) or {}
  local skipCls = (vsp and vsp.nonHostileClasses) or {}
  local fac = read_faction(a)
  if fac ~= nil and skipFac[fac] ~= nil then return true, fac end
  local cls, sh = nil, short_name(a)
  pcall(function() cls = tostring(obj_name(a:GetClass())) end)
  for _, nm in ipairs(skipCls) do
    if nm == cls or nm == sh then return true, fac end
  end
  return false, fac
end

-- hostiles near the caster: yields actor, name (not follower/servant, alive, enemy, NOT passive wildlife, within radius)
local function each_hostile(player, radius, fn)
  local ploc = Host.get_player_loc(player)
  local okA, arr = pcall(FindAllOf, 'BP_UAI_Base_C')
  if not (okA and type(arr) == 'table') then return end
  local vsp = veil_spec()
  for _, cand in ipairs(arr) do
    local a = unwrap(cand)
    if valid(a) and a ~= player then
      -- distance first: distant actors cost just the location read
      local loc = Host.get_player_loc(a)
      if dist3(loc, ploc) <= radius then
        local wild = is_passive_wildlife(a, vsp)
        if not wild then
          local fol = call_bool_fn(a, 'GetIsFollower')
          local srv = call_bool_fn(a, 'Is Entity Servant')
          if fol ~= true and srv ~= true and call_bool_fn(a, 'Is Dead') ~= true and is_enemy_of(a, player) ~= false then
            fn(a)
          end
        end
      end
    end
  end
end

-- v1.71 cast gate: the GAME's own combat state ONLY (live v1.67/v1.69/v1.70 runs: deer/stag fleeing the
-- player showed up as targeting the player AND TargetIsEnemy_BPI returned true for them, so any creature-based
-- clause blocked the cast while the game's own state was Peaceful(0)). Gate = player 'Combat Status' enum
-- not Peaceful(0) (1 Tension / 2 Combat) OR the player 'In Combat' bool true; 'is In Combat' / 'Get Combat
-- Status' are fallbacks for when the enum property is unreadable. Nearby creatures are still counted + logged.
local COMBAT_ENUM = { [0] = 'Peaceful', [1] = 'Tension', [2] = 'Combat' }

local function same_actor(a, b)
  if not (valid(a) and valid(b)) then return false end
  if a == b then return true end
  local ok, same = pcall(function() return obj_name(a) == obj_name(b) end)
  return ok and same == true
end

-- the game's own combat state on the player:
--   property 'Combat Status' (E_Combat byte: 0 Peaceful, 1 Tension, 2 Combat) + bool props 'In Combat' /
--   'Threatened' / 'Get Combat Status' out 'Result In Combat' / 'is In Combat' out Result (bool).
--   Any read may fail -> nil, never fatal.
local function read_combat_state(player)
  local cs, isC, inC, threat = nil, nil, nil, nil
  local okP, pv = pcall(function() return idx(player, 'Combat Status') end)
  if okP and pv ~= nil then
    local u = unwrap(pv)
    cs = tonumber(u)
    if cs == nil then cs = tonumber(tostring(u):match('(%d+)')) end
  end
  pcall(function()
    local v = unwrap(idx(player, 'In Combat'))
    if type(v) == 'boolean' then inC = v end
  end)
  pcall(function()
    local v = unwrap(idx(player, 'Threatened'))
    if type(v) == 'boolean' then threat = v end
  end)
  local okG, gOut, gRet = pcall(function()
    local o = {}
    local r = player['Get Combat Status'](player, o)
    return o, r
  end)
  if cs == nil and okG then
    local v = (type(gOut) == 'table' and unwrap(idx(gOut, 'Result In Combat'))) or gRet
    cs = tonumber(unwrap(v))
  end
  local okI, iOut, iRet = pcall(function()
    local o = {}
    local r = player['is In Combat'](player, o)
    return o, r
  end)
  if okI then
    local v = (type(iOut) == 'table' and unwrap(idx(iOut, 'Result'))) or iRet
    v = unwrap(v)
    if type(v) == 'boolean' then isC = v end
  else
    local okI2, r2 = pcall(function() return player['is In Combat'](player) end)
    if okI2 and type(unwrap(r2)) == 'boolean' then isC = unwrap(r2) end
  end
  local raw
  if cs ~= nil then raw = string.format('%s(%s)', COMBAT_ENUM[cs] or '?', tostring(cs)) else raw = 'unreadable' end
  return cs, isC, raw, inC, threat
end

local function combat_scan(player, radius)
  local nIn, nWith, nTarget, nTargetAny, nEnemy, notes = 0, 0, 0, 0, 0, {}
  each_hostile(player, radius, function(a)
    nIn = nIn + 1
    local enemy = is_enemy_of(a, player)
    if enemy == true then nEnemy = nEnemy + 1 end
    local tgt = read_target_of(a)
    if tgt ~= nil then
      nWith = nWith + 1
      local isMe = same_actor(tgt, player)
      if isMe then
        nTargetAny = nTargetAny + 1
        if enemy == true then nTarget = nTarget + 1 end
      end
      if #notes < 6 then
        local fac = read_faction(a)
        notes[#notes + 1] = string.format('%s->%s%s(enemy=%s,fac=%s)', short_name(a), short_name(tgt),
          isMe and '(YOU)' or '', tostring(enemy), tostring(fac ~= nil and (FACTION_NAMES[fac] or fac) or '?'))
      end
    end
  end)
  local cs, isC, raw, inC, threat = read_combat_state(player)
  -- v1.75 (user 2026-12-30: "relax the combat only gate"): block only when the game says Combat(2) (or the
  -- enum is unreadable and the bool fallbacks say in combat) - Tension(1) (hostiles merely nearby, none
  -- targeting) is allowed so you can veil as they start to notice you.
  local flagged = ((cs ~= nil) and (cs == 2)) or (inC == true) or (cs == nil and isC == true)
  return { inRadius = nIn, withTarget = nWith, targeting = nTarget, targetingAny = nTargetAny, enemies = nEnemy,
           notes = notes, cs = cs, isInCombat = isC, inCombat = inC, threatened = threat, csRaw = raw,
           flagged = flagged }
end

-- v1.65 pacify bubble: clear target + threat and pacify every hostile in radius (state = veil state)
local function suppress(player, radius, state)
  local n, names = 0, {}
  local pSec = (state and tonumber(state.pacifySec)) or 0.0
  each_hostile(player, radius, function(a)
    local o1, o2 = {}, {}
    pcall(function() a:ClearTargetActor_BPI(o1) end)
    pcall(function() a:ClearThreatActor_BPI(o2) end)
    if pSec > 0 then
      local okP, howP = set_pacified(a, true, pSec)
      if okP and state ~= nil then
        if not state.pacifyHow then
          state.pacifyHow = howP
          log(string.format('veil: pacify via %s ok=true (%.2fs per refresh)', tostring(howP), pSec))
        end
        state.pacified[a] = true
      elseif state ~= nil and not state.pacifyFailLogged then
        state.pacifyFailLogged = true
        log('veil: pacify FAILED: ' .. tostring(howP))
      end
    end
    n = n + 1
    if #names < 4 then names[#names + 1] = short_name(a) end
  end)
  return n, names
end

-- v1.75/v1.77 noise muffle while veiled (user 2026-12-30: "try a muffle" + "being detected through walls
-- breaks the fantasy"): hearing in UE AI perception has no wall occlusion, so while veiled:
--   (a) the player's PawnNoiseEmitter component (BP_Character_Base property 'PawnNoiseEmitter') is deactivated
--       (SetActive(false, false) - v1.77: 2 args, the 1-arg call failed "expected 2 parameters") and its
--       bAIPerceptionSystemCompatibilityMode set to false -> footsteps make no AI hearing noise;
--   (b) every UAI's AIPerception component (utility AI controllers: controller['AIPerception']) gets its
--       hearing sense disabled via SetSenseEnabled(UAISense_Hearing, false) -> no hearing stimuli at all
--       (nothing to "hear through walls"); restored on veil end.
-- v1.77: StaticFindObject('/Script/AIModule.Sense_Hearing') failed in the v1.76 run -> find_hearing_class()
-- tries several lookup routes (StaticFindObject variants, LoadAsset, FindFirstOf, and the SensesConfig
-- objects' GetSenseClass) and logs each attempt.
local function each_ai_perception(fn)
  local okA, arr = pcall(FindAllOf, 'BP_UAI_Base_C')
  if not (okA and type(arr) == 'table') then return 0 end
  local n = 0
  for _, cand in ipairs(arr) do
    local a = unwrap(cand)
    if valid(a) then
      local ctrl = nil
      pcall(function() ctrl = unwrap(Host.call_first(a, { 'GetController', 'GetAIController' })) end)
      if not valid(ctrl) then ctrl = unwrap(idx(a, 'Controller')) end
      local perc = nil
      if valid(ctrl) then perc = unwrap(idx(ctrl, 'AIPerception')) end
      if valid(perc) then
        n = n + 1
        fn(a, ctrl, perc)
      end
    end
  end
  return n
end

local function flat_err(v)
  local s = tostring(v or ''):gsub('%s+', ' ')
  if #s > 110 then s = s:sub(1, 110) .. '...' end
  return s
end

-- a found object -> the sense CLASS (a class object stays itself, an instance returns its GetClass)
local function hearing_class_from(obj, label, tried)
  local u = unwrap(obj)
  if not valid(u) then tried[#tried + 1] = label .. '=nil'; return nil end
  local cls = u
  local okc, c = pcall(function() return u:GetClass() end)
  c = okc and unwrap(c) or nil
  if valid(c) then
    local cname = tostring(obj_name(c))
    if cname ~= 'Class' and cname ~= 'ScriptClass' then cls = c end
  end
  local cname = tostring(obj_name(cls))
  tried[#tried + 1] = label .. '=' .. cname
  if cname:lower():find('hearing') then return cls end
  return nil
end

local function find_hearing_class(percs)
  local tried = {}
  local function t(label, fn)
    local ok, o = pcall(fn)
    if not ok then tried[#tried + 1] = label .. '=ERR:' .. flat_err(o) end
    return hearing_class_from(ok and o or nil, label, tried)
  end
  -- v1.83 (live v1.82 log: SensesConfig showed the config class is `AISenseConfig_Hearing` -> the UE class is
  -- UAISense_Hearing whose reflected name is `AISense_Hearing`, NOT `Sense_Hearing`): try both spellings.
  for _, nm in ipairs({ 'AISense_Hearing', 'Sense_Hearing' }) do
    if cls == nil then cls = t('StaticFindObject(/Script/AIModule.' .. nm .. ')', function() return StaticFindObject('/Script/AIModule.' .. nm) end) end
    if cls == nil then cls = t('LoadAsset(/Script/AIModule.' .. nm .. ')', function() return LoadAsset('/Script/AIModule.' .. nm) end) end
    if cls == nil then cls = t('LoadAsset(...' .. nm .. '.' .. nm .. ')', function() return LoadAsset('/Script/AIModule.' .. nm .. '.' .. nm) end) end
    if cls == nil then cls = t('FindFirstOf(' .. nm .. ')', function() return FindFirstOf(nm) end) end
    if cls == nil then cls = t('FindFirstOf(/Script/AIModule.' .. nm .. ')', function() return FindFirstOf('/Script/AIModule.' .. nm) end) end
  end
  -- from the AIs' AIPerception SensesConfig: each sense config's GetSenseClass()
  if cls == nil and percs ~= nil and #percs > 0 then
    local cfgNames = {}
    local heardCfg = nil
    for i = 1, #percs do
      local perc = percs[i]
      if valid(perc) then
        local arr = idx(perc, 'SensesConfig')
        local n = 0
        if arr ~= nil then
          local okn, ln = pcall(function() return #arr end)
          if okn and type(ln) == 'number' and ln > 0 then n = ln end
          if n == 0 then pcall(function() n = tonumber(arr:GetArrayNum()) or 0 end) end
        end
        for k = 1, n do
          local cfg = nil
          pcall(function() cfg = unwrap(arr[k]) end)
          if cfg == nil then pcall(function() cfg = unwrap(arr:GetArrayElement(k - 1)) end) end
          if valid(cfg) then
            local cname = '?'
            pcall(function() cname = tostring(obj_name(cfg:GetClass())) end)
            cfgNames[#cfgNames + 1] = cname
            if cname:lower():find('hearing') then heardCfg = cname end
            local sc = nil
            local okg, g = pcall(function() return cfg['GetSenseClass'](cfg) end)
            if okg then sc = unwrap(g) end
            if valid(sc) then
              local sname = tostring(obj_name(sc))
              tried[#tried + 1] = 'cfg[' .. cname .. ']:GetSenseClass=' .. sname
              if sname:lower():find('hearing') then cls = sc; break end
            end
          end
        end
      end
      if cls ~= nil then break end
    end
    if #cfgNames > 0 then tried[#tried + 1] = 'SensesConfig=[' .. table.concat(cfgNames, ',') .. ']' end
    -- v1.83: derive the sense class name from the config class name (AISenseConfig_Hearing -> AISense_Hearing)
    if cls == nil and heardCfg ~= nil then
      local derived = heardCfg:match('([%w_]+)$') or heardCfg
      derived = derived:gsub('SenseConfig', 'Sense')
      for _, cand in ipairs({ derived, 'AISense_Hearing' }) do
        if cls == nil then cls = t('static-config-derived (/Script/AIModule.' .. cand .. ')', function() return StaticFindObject('/Script/AIModule.' .. cand) end) end
      end
    end
  end
  log('veil: noise muffle - hearing class lookup: ' .. table.concat(tried, ' ; '))
  return cls
end

local function set_noise_muffle(player, st, spec)
  if st == nil or spec.muffleNoise == false then return end
  local m = { percs = {}, okHearing = 0, failHearing = 0, scanned = 0 }
  st.muffle = m
  local comp = unwrap(idx(player, 'PawnNoiseEmitter'))
  if valid(comp) then
    m.noiseComp = comp
    local okA, errA = pcall(function() comp:SetActive(false, false) end)
    local howA = 'SetActive(false,false)'
    if not okA then
      local okA1, errA1 = pcall(function() comp:SetActive(false) end)
      if okA1 then okA, errA, howA = true, nil, 'SetActive(false) 1-arg' else errA = tostring(errA) .. ' | ' .. tostring(errA1) end
    end
    local oldCompat = nil
    local okOld = pcall(function() oldCompat = comp.bAIPerceptionSystemCompatibilityMode end)
    local okSet, errSet = pcall(function() comp.bAIPerceptionSystemCompatibilityMode = false end)
    m.noiseCompatOld = okOld and oldCompat or nil
    log(string.format('veil: noise muffle - PawnNoiseEmitter (%s) %s ok=%s ; bAIPerceptionSystemCompatibilityMode %s -> false ok=%s%s%s',
      tostring(obj_name(comp)), howA, tostring(okA), tostring(oldCompat), tostring(okSet),
      okA and '' or (' errA=' .. flat_err(errA)), okSet and '' or (' errSet=' .. flat_err(errSet))))
  else
    log('veil: noise muffle - PawnNoiseEmitter component not found on the player (only AI hearing sense mute applies)')
  end
  m.scanned = each_ai_perception(function(a, ctrl, perc) m.percs[#m.percs + 1] = perc end)
  local hcls = find_hearing_class(m.percs)
  m.hearingCls = hcls
  if hcls ~= nil then
    for i = 1, #m.percs do
      local perc = m.percs[i]
      if valid(perc) then
        local ok, err = pcall(function() perc:SetSenseEnabled(hcls, false) end)
        if ok then
          m.okHearing = m.okHearing + 1
        else
          m.failHearing = m.failHearing + 1
          if m.firstErr == nil then m.firstErr = flat_err(err) end
        end
      end
    end
    log(string.format('veil: noise muffle - AI hearing sense disabled on %d/%d AIPerception comp(s) (scanned %d UAI, failed %d%s)',
      m.okHearing, #m.percs, m.scanned, m.failHearing, m.firstErr and (' err=' .. m.firstErr) or ''))
  else
    log(string.format('veil: noise muffle - hearing sense class NOT found (%d UAI scanned, %d AIPerception comps) -> AI hearing sense NOT muted',
      m.scanned, #m.percs))
  end
end

local function restore_noise_muffle(st)
  local m = st and st.muffle or nil
  if m == nil then return 0, false end
  local restored = 0
  if m.hearingCls ~= nil then
    for i = 1, #(m.percs or {}) do
      local p = m.percs[i]
      if valid(p) then
        if pcall(function() p:SetSenseEnabled(m.hearingCls, true) end) then restored = restored + 1 end
      end
    end
  end
  local noiseOK = false
  if m.noiseComp ~= nil and valid(m.noiseComp) then
    local okA = pcall(function() m.noiseComp:SetActive(true, false) end)
    if not okA then pcall(function() m.noiseComp:SetActive(true) end) end
    if m.noiseCompatOld ~= nil then
      pcall(function() m.noiseComp.bAIPerceptionSystemCompatibilityMode = m.noiseCompatOld end)
    end
    noiseOK = true
  end
  st.muffle = nil
  return restored, noiseOK
end

-- end the veil (any reason) -> restore mesh, release pacified enemies, cooldown, hint
local function end_veil(player, spec, why)
  local st = M.veilState
  M.veilActive = false
  M.veilState = nil
  local shown, unpacified = false, 0
  if st ~= nil and st.hidden and valid(player) then
    local okS = set_player_hidden(player, false)
    shown = okS and true or false
  end
  local orbGone = destroy_orb(st)
  local hearingRestored, noiseRestored = restore_noise_muffle(st)
  if st ~= nil and st.pacified ~= nil then
    for a in pairs(st.pacified) do
      if valid(a) then
        local okU = set_pacified(a, false, 0.0)
        if okU then unpacified = unpacified + 1 end
      end
    end
  end
  spec = spec or {}
  local cooldown = tonumber(spec.cooldownSec) or 30.0
  M.veilNextClock = os.clock() + cooldown
  spawn_burst(player, spec.vfx)
  hint(player, END_HINT[why] or ('Veil ended (' .. tostring(why) .. ')'), 2.0)
  log(string.format('veil: ended (%s) after %.1fs - mesh shown=%s, orb removed=%s, muffle restored (hearing=%d, noiseComp=%s), enemies released=%d, step puffs=%d, cooldown %.0fs starts now',
    tostring(why), st and st.wasActiveSec or 0, tostring(shown), tostring(orbGone), hearingRestored, tostring(noiseRestored), unpacified, st and st.stepPuffs or 0, cooldown))
end

-- UI_HUD:OpenContainer hook target: opening a LOCKED chest breaks the veil; unlocked containers never do
function Veil.on_container_open(containerComp)
  if not M.veilActive then return end
  local spec = veil_spec()
  if spec.breakOnLockedContainer == false then return end
  local player = M.player
  if not valid(player) then return end
  local cont = containerComp
  if type(containerComp) == 'userdata' then
    local okg, g = pcall(function() return containerComp:get() end)
    if okg and g ~= nil then cont = g end
  end
  cont = unwrap(cont)
  local owner = nil
  if valid(cont) then
    owner = unwrap(Host.call_first(cont, { 'GetOwner', 'K2_GetOwner' }))
  end
  local cls, locked = 'none', false
  local lockedRaw = nil
  if valid(owner) then
    local okc, c = pcall(function() cls = tostring(obj_name(owner:GetClass())) end)
    if not okc or cls == nil then cls = short_name(owner) end
    lockedRaw = idx(owner, 'IsLocked')
    if lockedRaw == true then
      locked = true
    elseif lockedRaw == nil and tostring(cls):find('LockedChest') then
      locked = true -- locked-chest class with an unreadable flag: treat as locked
    end
  end
  if tostring(cls):find('LockedChest') and lockedRaw == false then locked = false end
  log(string.format('veil: container opened (class=%s, IsLocked=%s) -> %s', tostring(cls), tostring(lockedRaw),
    locked and 'LOCKED chest breaks the veil' or 'unlocked - veil persists'))
  if locked then end_veil(player, spec, 'locked') end
end

local function ensure_hook()
  if M.veilHookDone then return end
  M.veilHookDone = true
  if RegisterHook == nil then return end
  local ok = pcall(RegisterHook, HOOK_PATH, function(Context, ContainerComp)
    local okh, err = pcall(Veil.on_container_open, ContainerComp)
    if not okh then log('veil: container hook err: ' .. tostring(err)) end
  end)
  log('veil: UI_HUD:OpenContainer hook registered=' .. tostring(ok))
end

-- called by Projectiles.cast for every spell the player casts: casting another spell breaks the veil.
-- Exceptions: Veil itself (recast = manual drop, handled in cast) and spec.castKeep spells (Return Home).
function Veil.on_player_cast(spellId)
  if not M.veilActive then return end
  if spellId == nil or spellId == 'veil' then return end
  local spec = veil_spec()
  if spec.breakOnCast == false then return end
  if spec.castKeep ~= nil and spec.castKeep[spellId] == true then
    log(string.format('veil: cast %s keeps the veil (castKeep)', tostring(spellId)))
    return
  end
  local player = M.player
  if not valid(player) then
    M.veilActive = false
    M.veilState = nil
    return
  end
  end_veil(player, spec, 'cast')
end

-- v1.65 (user: "any offensive action or spell casting should break it, except maybe return home"): called by
-- CastController.on_attack when the player swings a non-spell item (weapon/tool/fists). Spell casts with a
-- held catalyst are handled at release by on_player_cast.
function Veil.on_attack(row)
  if not M.veilActive then return end
  local spec = veil_spec()
  if spec.breakOnAttack == false then return end
  local player = M.player
  if not valid(player) then
    M.veilActive = false
    M.veilState = nil
    return
  end
  log(string.format('veil: offensive swing with %s breaks the veil', tostring(row or 'empty hands')))
  end_veil(player, spec, 'attack')
end

function Veil.cast(spell)
  local player = M.player
  if not valid(player) then log('veil: no player'); return end
  local spec = (spell and spell.veil) or {}
  if M.veilActive then
    end_veil(player, spec, 'cancelled')
    return
  end
  local now = os.clock()
  local cooldown = tonumber(spec.cooldownSec) or 30.0
  if M.veilNextClock ~= nil and now < M.veilNextClock then
    local left = math.ceil(M.veilNextClock - now)
    hint(player, string.format('Veil: recovering (%ds)', left), 2.0)
    log(string.format('veil: cooling down (%ds left)', left))
    return
  end
  local dur = tonumber(spec.durationSec) or 30.0
  local radius = tonumber(spec.radius) or 2500.0
  local tickSec = tonumber(spec.tickSec) or 0.5
  -- CAST GATE (v1.65; v1.71 game state; v1.72: + enemy targeting clause again, wildlife excluded from the scan)
  if spec.requireOutOfCombat ~= false then
    local sc = combat_scan(player, radius)
    local inCombat = sc.flagged or sc.targeting > 0
    local reasons = {}
    if sc.flagged then
      reasons[#reasons + 1] = 'game combat status=' .. tostring(sc.csRaw)
        .. ' inCombat=' .. tostring(sc.inCombat) .. ' threatened=' .. tostring(sc.threatened)
        .. ' isInCombat=' .. tostring(sc.isInCombat)
    end
    if sc.targeting > 0 then
      reasons[#reasons + 1] = string.format('%d enemy(s) targeting you', sc.targeting)
    end
    log(string.format('veil: combat check - game=%s inCombat=%s threatened=%s isInCombat=%s | in %.0f cm: %d hostile(s) (%d enemy), %d with a target, %d enemy targeting you (%d any) %s-> %s',
      tostring(sc.csRaw), tostring(sc.inCombat), tostring(sc.threatened), tostring(sc.isInCombat), radius, sc.inRadius, sc.enemies,
      sc.withTarget, sc.targeting, sc.targetingAny, #sc.notes > 0 and ('[' .. table.concat(sc.notes, ', ') .. '] ') or '',
      inCombat and 'IN COMBAT' or 'out of combat'))
    if inCombat then
      hint(player, 'Veil: cannot vanish in combat', 2.0)
      log('veil: cast refused - in combat (' .. table.concat(reasons, '; ') .. ')')
      return
    end
  end
  ensure_hook()
  local hp0, hpMax0 = read_hp(player)
  local st = { startedClock = now, untilClock = now + dur, nextSuppressClock = now + tickSec,
               loggedCount = -1, suppressRuns = 0, lastHp = hp0, lastMaxHp = hpMax0, wasActiveSec = 0,
               hidden = false, pacified = {}, pacifySec = tonumber(spec.pacifySec) or 1.0, pacifyHow = nil }
  M.veilState = st
  M.veilActive = true
  if spec.hideMesh ~= false then
    local okH, errH = set_player_hidden(player, true)
    st.hidden = okH and true or false
    log(string.format('veil: hide caster mesh -> %s ok=%s%s', tostring(okH), tostring(okH), okH and '' or (' err=' .. tostring(errH))))
  end
  -- v1.75 muffle: player noise emitter off + AI hearing sense disabled on every UAI perception (restored on end)
  set_noise_muffle(player, st, spec)
  -- v1.66 position cues while hidden: footstep dust puffs while moving (default) + optional glow orb
  -- (markerOrb is opt-in; user 2026-12-30: the orb is too diffuse/bloomy to judge position by)
  st.nextStepClock = now + (tonumber(spec.markerStepSec) or 0.45)
  if spec.markerOrb == true then
    local orb, orbErr = spawn_orb(player, spec)
    if orb ~= nil then
      st.orb = orb
      log(string.format('veil: marker orb spawned (%s scale=%.2f)', tostring(spec.markerOrbAsset or 'NS_Status_Magic_Glow'), tonumber(spec.markerOrbScale) or 0.35))
    else
      log('veil: marker orb FAILED: ' .. tostring(orbErr))
    end
  end
  local n, names = suppress(player, radius, st)
  st.loggedCount = n
  st.suppressRuns = 1
  spawn_burst(player, spec.vfx)
  hint(player, string.format('Veil: unseen for %.0fs', dur), 2.5)
  log(string.format('veil: cast - veiled up to %.0fs (breaks on hit=%s, cast=%s, locked chest=%s), radius %.0f, tick %.2fs, mesh hidden=%s, pacify %.1fs, initial pacify bubble %d hostile(s)%s',
    dur, tostring(spec.breakOnHit ~= false), tostring(spec.breakOnCast ~= false), tostring(spec.breakOnLockedContainer ~= false),
    radius, tickSec, tostring(st.hidden), st.pacifySec, n, n > 0 and (' [' .. table.concat(names, ', ') .. ']') or ''))
  if WI.Events and WI.Events.emit then
    WI.Events.emit('cast', { spellId = (spell and spell.id) or 'veil', row = Host.read_held(player) })
  end
end

-- 10 Hz: break checks (duration / hit) + pacify bubble every spec.tickSec
function Veil.tick()
  if not M.veilActive then return end
  local st = M.veilState
  local player = M.player
  if st == nil or not valid(player) then
    if st ~= nil then destroy_orb(st); restore_noise_muffle(st) end
    M.veilActive = false
    M.veilState = nil
    return
  end
  local spec = veil_spec()
  local now = os.clock()
  st.wasActiveSec = now - (st.startedClock or now)
  if now >= (st.untilClock or 0) then
    end_veil(player, spec, 'duration')
    return
  end
  -- HIT: the caster's Health dropped since the last tick -> the veil breaks.
  -- v1.77 (live v1.76 stream run: 607.0 -> 606.8 and 610.0 -> 609.2 broke the veil instantly - sub-1-HP drift
  -- from buffs/stat recalcs): ignore drops below eps = max(1.5 HP, 0.25% of max HP); real hits are far larger.
  local hp, hpMax = read_hp(player)
  if hp ~= nil then
    local eps = math.max(1.5, (tonumber(hpMax) or tonumber(st.lastMaxHp) or 0) * 0.0025)
    if spec.breakOnHit ~= false and st.lastHp ~= nil and (st.lastHp - hp) >= eps then
      log(string.format('veil: hit detected - health %.1f -> %.1f (drop %.1f >= %.1f)', st.lastHp, hp, st.lastHp - hp, eps))
      end_veil(player, spec, 'hit')
      return
    end
    st.lastHp = hp
    if hpMax ~= nil then st.lastMaxHp = hpMax end
  end
  -- v1.69 (user 2026-12-30: "there could be a hint to notify the player they have 5s left on the timer"):
  -- one HUD hint when spec.warnSec seconds remain before the veil fades (st.warned = once per veil)
  local warnSec = tonumber(spec.warnSec) or 0.0
  if warnSec > 0 and not st.warned then
    local left = (st.untilClock or 0) - now
    if left <= warnSec then
      st.warned = true
      local secs = math.max(1, math.floor(left + 0.5))
      local msg = string.format('Veil: %ds left', secs)
      hint(player, msg, 2.0)
      log(string.format('veil: timer warning - %.1fs left (%s)', left, msg))
    end
  end
  if now >= (st.nextSuppressClock or 0) then
    local tickSec = tonumber(spec.tickSec) or 0.5
    st.nextSuppressClock = now + tickSec
    st.suppressRuns = (st.suppressRuns or 0) + 1
    local n, names = suppress(player, tonumber(spec.radius) or 2500.0, st)
    if n ~= st.loggedCount then
      st.loggedCount = n
      log(string.format('veil: pacify bubble run %d -> %d hostile(s)%s', st.suppressRuns, n,
        n > 0 and (' [' .. table.concat(names, ', ') .. ']') or ''))
    end
  end
  -- v1.66 position cues: orb follows the caster; footstep dust puff every markerStepSec while moving
  if st.orb ~= nil then move_orb(st, player, spec) end
  if spec.markerFootsteps ~= false then
    local stepSec = tonumber(spec.markerStepSec) or 0.45
    if now >= (st.nextStepClock or 0) then
      st.nextStepClock = now + stepSec
      local spd = (Host.get_player_speed2d ~= nil) and Host.get_player_speed2d(player) or nil
      local moving = (spd ~= nil and spd >= (tonumber(spec.markerMoveMinSpeed) or 30.0))
      if moving and spec.markerFootVfx ~= nil then
        local loc = Host.get_player_loc(player)
        if loc ~= nil and WI.Projectiles and WI.Projectiles.spawn_hit_vfx then
          pcall(WI.Projectiles.spawn_hit_vfx, { X = loc.X, Y = loc.Y, Z = loc.Z + 2.0 }, spec.markerFootVfx)
          st.stepPuffs = (st.stepPuffs or 0) + 1
        end
      end
    end
  end
end

-- v1.83 (live v1.82 log: a level transition while veiled changed the player actor; the veil survived and the
-- hp difference of the new actor looked like a "hit"): end the veil cleanly when the player actor changes.
function Veil.on_level_change(player)
  if not M.veilActive then return end
  local spec = veil_spec()
  M.player = player or M.player
  log('veil: player changed while veiled -> ending the veil')
  end_veil(M.player, spec, 'level')
end

return Veil

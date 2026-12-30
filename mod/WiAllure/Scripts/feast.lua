-- ===========================================================================
-- MODULE: Feast (v1.62) — "Feast" spell (Conjuration / hedge, sigil SigilFeast).
--   Support spell with a small burst heal baked in (user 2026-12-29: the heal stays its own spell for
--   later; the burst is only a small bonus; option 1 = one feast per buff window + a short heal cooldown):
--     * burst heal: healPerLevel (50) x Level skill (E_ActivitySkill 25 "Level") on the caster every cast.
--       Cast cooldown 60 s so the heal stays usable in a fight.
--     * feast (only while the food buffs are NOT active): applies the game's own food status effects
--       Effect_DemonBurger (+250 MaxHealth, +5 HealthRegen, 35 min) and Effect_Deathbread (+60 MaxEnergy,
--       +7 EnergyRegen, 35 min) through the player's AbilitySystemComponent_Old:ApplyStatusEffect
--       (DT_StatusEffects row handles), clears Tired / Weary / Exhausted (RemoveStatusEffectByID 'sleep')
--       and fills the hunger bar: the effects carry AbilitySystem.Cost.Hunger.Value +85 each; after
--       applying, if the hunger bar still reads below spec.hungerFill, ChangeHunger_BPI tops it up.
--       Gate: CheckStatusEffectByID('FoodHP' / 'FoodEnergy'); fallback = our own M.feastBuffUntil clock.
--       Inside the 35-min buff window a cast only heals -> the survival loop stays relevant.
--     * burst VFX at the caster's feet: one of spec.vfxCandidates (each = { name, vfx = { { asset, scale,
--       zOffset, ttl }, ... } }), spawned with Projectiles.spawn_one_vfx (Niagara / Cascade auto-detected),
--       destroyed by Feast.tick after ttl. F5 = Feast.cycle_vfx(): selects the next candidate, plays it at
--       your feet right away and logs it (visual check); casts use the selected candidate until restart.
--   Config: Registry.SPELLS.feast.feast. Logs tagged `feast: ...`.
--   Entry: Projectiles.cast -> kind == 'feast' -> Feast.cast(spell); Feast.tick() from main.lua's 10 Hz tick.
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx, obj_name = Host.valid, Host.unwrap, Host.idx, Host.obj_name
local Feast = {}

local DT_STATUS_PATH = '/Game/EasySurvivalRPG/Blueprints/DataTables/DT_StatusEffects.DT_StatusEffects'
local TICK_HZ = 10 -- main.lua tick rate

local function hint(player, text, secs)
  pcall(function() Host.hint(player, text, secs or 3.0) end)
end

local function fmt(v, pat)
  if v == nil then return '?' end
  return string.format(pat or '%.0f', v)
end

local function tbl_summary(t)
  if type(t) ~= 'table' then return tostring(t) end
  local parts = {}
  for k, v in pairs(t) do
    parts[#parts + 1] = tostring(k) .. '=' .. tostring(v)
    if #parts >= 6 then break end
  end
  return '{' .. table.concat(parts, ', ') .. '}'
end

-- the DT_StatusEffects data table object (StaticFindObject first, then LoadAsset)
local function get_status_dt()
  local ok, dt = pcall(StaticFindObject, DT_STATUS_PATH)
  if ok and dt ~= nil and valid(dt) then return dt end
  local ok2, dt2 = pcall(LoadAsset, DT_STATUS_PATH)
  if ok2 and dt2 ~= nil and valid(dt2) then return dt2 end
  return nil
end

-- Health / MaxHealth through the character's own GetHealthInfo_BPI (out tables)
local function read_hp(actor)
  if not valid(actor) then return nil end
  local ok, hp, mx = pcall(function()
    local t1, t2, t3 = {}, {}, {}
    actor:GetHealthInfo_BPI(t1, t2, t3)
    return tonumber(unwrap(idx(t1, 'Health'))), tonumber(unwrap(idx(t2, 'MaxHealth')))
  end)
  if ok then return hp, mx end
  return nil
end

-- Hunger / MaxHunger through GetHungerInfo_BPI (out tables)
local function read_hunger(player)
  if not valid(player) then return nil end
  local ok, h, mx = pcall(function()
    local t1, t2, t3 = {}, {}, {}
    player:GetHungerInfo_BPI(t1, t2, t3)
    return tonumber(unwrap(idx(t1, 'Hunger'))), tonumber(unwrap(idx(t2, 'MaxHunger')))
  end)
  if ok then return h, mx end
  return nil
end

-- character Level = AC_SkillProficiency 'Get Skill Info'(25, ...) -> out Level (v1.81 probe)
local function read_level(player)
  if not valid(player) then return nil end
  local sk = unwrap(idx(player, 'AC_SkillProficiency'))
  if not valid(sk) then return nil end
  local ok, lvl = pcall(function()
    local tName, tDesc, tLevel, tAdv, tMult = {}, {}, {}, {}, {}
    sk['Get Skill Info'](sk, 25, tName, tDesc, tLevel, tAdv, tMult)
    return tonumber(unwrap(idx(tLevel, 'Level')))
  end)
  if ok then return lvl end
  return nil
end

local function asc_of(player)
  local asc = unwrap(idx(player, 'AbilitySystemComponent_Old'))
  if valid(asc) then return asc end
  return nil
end

-- CheckStatusEffectByID(EffectID:FName, Result:bool OUT) -> true / false / nil (call failed)
local function has_effect_id(asc, id)
  if not valid(asc) or id == nil then return nil end
  local out = {}
  local ok = pcall(function() asc:CheckStatusEffectByID(FName(id), out) end)
  if not ok then return nil end
  local v = unwrap(idx(out, 'Result'))
  if v == true or v == false then return v end
  return nil
end

-- ApplyStatusEffect(EffectHandle:DataTableRowHandle, InstigatorPawn:Actor, Success:bool OUT)
local function apply_status(asc, dt, row, player)
  if not (valid(asc) and dt ~= nil) then return false, 'no asc/dt' end
  local handle = { DataTable = dt, RowName = FName(row) }
  local out = {}
  local ok, err = pcall(function() asc:ApplyStatusEffect(handle, player, out) end)
  if not ok then return false, 'err=' .. tostring(err) end
  local succ = unwrap(idx(out, 'Success'))
  return succ == true, 'out=' .. tbl_summary(out)
end

-- RemoveStatusEffectByID signatures (exports + live logs): BP_AbilitySystemComponent:RemoveStatusEffectByID(
-- EffectID: FName, Success: bool OUT) - 2 params (v1.72 log: "expected 2 parameters, received 1" for the 1-arg
-- call); BP_Character_Base:RemoveStatusEffectByID(ID: FName) - 1 param. v1.73: try the ASC 2-arg form first
-- (out Success), then the player 1-arg form; error strings flattened to one line (was a big stack trace in
-- the log).
local function remove_effect_id(asc, id, player)
  local notes, okAny = {}, false
  local function flat(v)
    local s = tostring(v or ''):gsub('%s+', ' ')
    if #s > 90 then s = s:sub(1, 90) .. '...' end
    return s
  end
  if valid(asc) then
    local out = {}
    local ok, ret = pcall(function() return asc:RemoveStatusEffectByID(FName(id), out) end)
    local succ = ok and (unwrap(idx(out, 'Success')) == true or unwrap(ret) == true)
    if succ then okAny = true end
    notes[#notes + 1] = string.format('asc:2-arg ok=%s success=%s%s', tostring(ok), tostring(succ),
      ok and '' or (' err=' .. flat(ret)))
  end
  if not okAny and valid(player) then
    local ok, ret = pcall(function() return player:RemoveStatusEffectByID(FName(id)) end)
    local succ = ok and (unwrap(ret) == true)
    if succ then okAny = true end
    notes[#notes + 1] = string.format('player:1-arg ok=%s success=%s%s', tostring(ok), tostring(succ),
      ok and '' or (' err=' .. flat(ret)))
  end
  return okAny, table.concat(notes, ' ; ')
end

-- if the hunger bar still reads below fillTarget, add the difference with ChangeHunger_BPI(Value, Percent)
local function topup_hunger(player, fillTarget)
  local h0, mx = read_hunger(player)
  if h0 == nil then return false, 'hunger unreadable (GetHungerInfo_BPI failed)' end
  local goal = fillTarget
  if mx ~= nil and mx > 0 and goal > mx then goal = mx end
  if h0 >= goal - 0.5 then
    return false, string.format('hunger %.0f/%s already >= %.0f - no ChangeHunger needed', h0, fmt(mx), goal)
  end
  local add = goal - h0
  local ok, err = pcall(function() player:ChangeHunger_BPI(add, false) end)
  local h1 = read_hunger(player)
  return ok, string.format('ChangeHunger_BPI(+%.0f,false) hunger %.0f -> %s/%s ok=%s%s', add, h0, fmt(h1), fmt(mx),
    tostring(ok), ok and '' or (' err=' .. tostring(err)))
end

-- v1.78 (user 2026-12-30: "add the healing and buffs to companions if possible"): the caster's followers /
-- servants near the caster (familiar/slave followers + charmed/raised temporary servants) get the same burst
-- heal on every cast and the same served buffs (their own AbilitySystemComponent_Old:ApplyStatusEffect).
local function call_bool(obj, fname)
  if obj == nil then return nil end
  local out = {}
  local ok, ret = pcall(function() return obj[fname](obj, out) end)
  if ok then
    local v = unwrap(idx(out, 'Result'))
    if v == nil then
      for _, val in pairs(out) do
        local u = unwrap(val)
        if type(u) == 'boolean' then v = u; break end
      end
    end
    if v == nil then v = unwrap(ret) end
    if type(v) == 'boolean' then return v end
  end
  local ok2, ret2 = pcall(function() return obj[fname](obj) end)
  if ok2 and type(unwrap(ret2)) == 'boolean' then return unwrap(ret2) end
  return nil
end

local function each_companion(player, radius, fn)
  local ploc = Host.get_player_loc(player)
  if ploc == nil then return 0 end
  local okA, arr = pcall(FindAllOf, 'BP_UAI_Base_C')
  if not (okA and type(arr) == 'table') then return 0 end
  local n = 0
  for _, cand in ipairs(arr) do
    local a = unwrap(cand)
    if valid(a) and a ~= player then
      local loc = Host.get_player_loc(a)
      if loc ~= nil then
        local dx, dy, dz = loc.X - ploc.X, loc.Y - ploc.Y, loc.Z - ploc.Z
        if (dx * dx + dy * dy + dz * dz) <= radius * radius then
          local fol = call_bool(a, 'GetIsFollower')
          local srv = call_bool(a, 'Is Entity Servant')
          local dead = call_bool(a, 'Is Dead')
          if (fol == true or srv == true) and dead ~= true then
            n = n + 1
            fn(a)
          end
        end
      end
    end
  end
  return n
end

local function heal_companions(player, spec, heal, pc)
  if heal <= 0 then return 0 end
  local radius = tonumber(spec.companionRadius) or 2500.0
  return each_companion(player, radius, function(a)
    local h0 = read_hp(a)
    local ok, err = pcall(function() a:ChangeHealth_BPI(heal, false, player, pc) end)
    local h1, mx = read_hp(a)
    log(string.format('feast: companion %s heal +%.0f hp %s -> %s/%s ok=%s%s', tostring(obj_name(a)), heal,
      fmt(h0), fmt(h1), fmt(mx), tostring(ok), ok and '' or (' err=' .. tostring(err):gsub('%s+', ' '):sub(1, 80))))
  end)
end

local function buff_companions(player, spec, dt)
  local radius = tonumber(spec.companionRadius) or 2500.0
  local effects = spec.effects or {}
  return each_companion(player, radius, function(a)
    local casc = asc_of(a)
    if not valid(casc) then
      log('feast: companion ' .. tostring(obj_name(a)) .. ' has no AbilitySystemComponent_Old - buffs skipped')
      return
    end
    local okN, notes = 0, {}
    for _, erow in ipairs(effects) do
      local okA = apply_status(casc, dt, erow, a)
      if okA then okN = okN + 1 end
      notes[#notes + 1] = erow .. '->ok=' .. tostring(okA)
    end
    local confirm = {}
    for _, id in ipairs(spec.effectIDs or {}) do confirm[#confirm + 1] = id .. '=' .. tostring(has_effect_id(casc, id)) end
    log(string.format('feast: companion %s buffs %d/%d [%s] CheckStatusEffectByID: %s', tostring(obj_name(a)), okN, #effects,
      table.concat(notes, ' '), table.concat(confirm, ' ')))
  end)
end


-- the VFX groups the Feast cast uses: the selected candidate (F5 cycle, M.feastVfxIndex) of
-- spec.vfxCandidates, else spec.vfx (single static list)
local function active_vfx(spec)
  local cands = spec.vfxCandidates or {}
  if #cands > 0 then
    local i = M.feastVfxIndex or 1
    if i < 1 or i > #cands then i = 1 end
    local c = cands[i]
    if c ~= nil then return c.vfx or {}, c.name or tostring(i), i, #cands end
  end
  return spec.vfx or {}, 'default', 1, 1
end

-- stock burst VFX at the caster's feet (one entry per group: { asset, scale, zOffset, ttl })
local function spawn_vfx_groups(player, groups, tag)
  if groups == nil or #groups == 0 then return end
  local loc = Host.get_player_loc(player)
  if loc == nil then log('feast: vfx skipped - no player location'); return end
  local Proj = WI.Projectiles
  if not (Proj and Proj.spawn_one_vfx) then log('feast: vfx skipped - Projectiles.spawn_one_vfx missing'); return end
  M.feastVfxLive = M.feastVfxLive or {}
  local label = tag ~= nil and ('[' .. tostring(tag) .. '] ') or ''
  for _, g in ipairs(groups) do
    local p = {
      X = loc.X + (tonumber(g.xOffset) or 0.0),
      Y = loc.Y + (tonumber(g.yOffset) or 0.0),
      Z = loc.Z + (tonumber(g.zOffset) or 0.0),
    }
    local scale = tonumber(g.scale) or 1.0
    local comp, err, full = Proj.spawn_one_vfx(g.asset, p, scale)
    if comp ~= nil then
      local ttl = tonumber(g.ttl) or 2.5
      M.feastVfxLive[#M.feastVfxLive + 1] = { comp = comp, untilTick = (M.ticks or 0) + math.floor(ttl * TICK_HZ + 0.5) }
      log(string.format('feast: vfx %sOK %s scale=%.2f ttl=%.1fs at=%.0f,%.0f,%.0f', label, tostring(full or g.asset), scale, ttl, p.X, p.Y, p.Z))
    else
      log(string.format('feast: vfx %sFAILED %s: %s', label, tostring(g.asset), tostring(err)))
    end
  end
end

local function spawn_vfx(player, spec)
  local groups, name, i, n = active_vfx(spec)
  local tag = n > 1 and string.format('%d/%d %s', i, n, tostring(name)) or tostring(name)
  spawn_vfx_groups(player, groups, tag)
end

-- v1.62 (user 2026-12-29): F5 visual check - cycle through the Feast AoE VFX candidates
-- (Registry.SPELLS.feast.feast.vfxCandidates). Each press selects the next candidate, plays it at the
-- player's feet right away and logs its name; Feast casts use the selected candidate until the game restarts.
function Feast.cycle_vfx()
  local player = M.player
  if not valid(player) then log('feast: vfx cycle - no player'); return end
  local spell = WI.Registry and WI.Registry.SPELLS and WI.Registry.SPELLS.feast
  local spec = (spell and spell.feast) or {}
  local cands = spec.vfxCandidates or {}
  if #cands == 0 then log('feast: vfx cycle - no vfxCandidates configured'); return end
  local i = (M.feastVfxIndex or 0) + 1 -- first press = candidate 1 (the default), then 2, 3, ... N, 1
  if i > #cands then i = 1 end
  M.feastVfxIndex = i
  local c = cands[i]
  local groups = c.vfx or {}
  local names = {}
  for _, g in ipairs(groups) do
    local a = tostring(g.asset or '?')
    names[#names + 1] = a:match('([^/]+)$') or a
  end
  local tag = string.format('%d/%d %s', i, #cands, tostring(c.name or i))
  log(string.format("feast: vfx cycle -> %s (%s)", tag, #names > 0 and table.concat(names, ' + ') or 'no assets'))
  hint(player, string.format('Feast VFX %d/%d: %s', i, #cands, tostring(c.name or i)), 2.5)
  spawn_vfx_groups(player, groups, tag)
end

-- v1.85/v1.86 (user 2026-12-30: "thats why i was suggesting rest removes it" / "have resting remove the buff
-- entirely so the pc can fill satiated after resting"): sleeping in a bed (SurvivalComponent rest) clears the
-- food buffs entirely - FoodHP + FoodEnergy (Effect_DemonBurger / Effect_Deathbread) - when the player falls
-- asleep AND again on waking, so the next Feast sees an empty buff window and serves the full feast again
-- (buffs + hunger/satiation fill) without waiting out the 35-min window.
local function clear_food_buffs(player, reason)
  local asc = asc_of(player)
  if not valid(asc) then return false, 'no ASC' end
  local before, hadAny = {}, false
  for _, id in ipairs({ 'FoodHP', 'FoodEnergy' }) do
    local v = has_effect_id(asc, id)
    if v == true then hadAny = true end
    before[#before + 1] = id .. '=' .. tostring(v)
  end
  local notes = {}
  for _, id in ipairs({ 'FoodHP', 'FoodEnergy' }) do
    local out = {}
    local ok, ret = pcall(function() return asc:RemoveStatusEffectByID(FName(id), out) end)
    local succ = ok and (unwrap(idx(out, 'Success')) == true or unwrap(ret) == true)
    notes[#notes + 1] = string.format('%s ok=%s success=%s', id, tostring(ok), tostring(succ))
  end
  local after = {}
  for _, id in ipairs({ 'FoodHP', 'FoodEnergy' }) do after[#after + 1] = id .. '=' .. tostring(has_effect_id(asc, id)) end
  M.feastBuffUntil = nil
  -- v1.90: rest is a new day -> also reset the 60 s Feast cast cooldown, so a fresh Feast can be served right
  -- after sleeping (live v1.89: sleep cleared the buffs, then every cast hit 'feast: cooling down (49s left)').
  local cdReset = M.feastNextClock ~= nil
  M.feastNextClock = nil
  log(string.format('feast: clear food buffs (%s) before [%s] -> [%s] after [%s] cooldown reset=%s', tostring(reason),
    table.concat(before, ' '), table.concat(notes, ' ; '), table.concat(after, ' '), tostring(cdReset)))
  return true, table.concat(after, ' '), hadAny
end

-- v1.86: returns sleeping(bool|nil), via(string) - IsSleep property first, GetSleepState_BPI out param fallback
local function read_sleeping(player)
  if not valid(player) then return nil, 'no player' end
  local okP, v = pcall(function() return unwrap(Host.idx(player, 'IsSleep')) end)
  if okP and type(v) == 'boolean' then return v, 'IsSleep prop' end
  local x = nil
  local okB = pcall(function()
    local o = {}
    player:GetSleepState_BPI(o)
    x = unwrap(idx(o, 'IsSleep'))
  end)
  if okB and type(x) == 'boolean' then return x, 'GetSleepState_BPI' end
  return nil, 'unreadable (IsSleep prop=' .. tostring(v) .. ' GetSleepState_BPI=' .. tostring(x) .. ')'
end

-- 10 Hz: bed-sleep check (falling asleep + waking both clear the food buffs) + destroy the burst VFX after ttl
function Feast.tick()
  if M.feastSleepHooksDone ~= true then pcall(Feast.install_sleep_hooks) end
  local player = M.player
  local sleeping, via = read_sleeping(player)
  if M.feastSleepProbe ~= true then
    M.feastSleepProbe = true
    log('feast: sleep probe - sleeping=' .. tostring(sleeping) .. ' via=' .. tostring(via))
  end
  if sleeping ~= nil then
    local sp = (WI.Registry and WI.Registry.SPELLS and WI.Registry.SPELLS.feast and WI.Registry.SPELLS.feast.feast) or {}
    if sleeping == true and M.feastWasSleeping ~= true then
      M.feastWasSleeping = true
      log('feast: player sleeping (bed) - clearing the food buffs so the next Feast serves')
      if sp.clearFoodOnWake ~= false then clear_food_buffs(player, 'fell asleep') end
    elseif sleeping == false and M.feastWasSleeping == true then
      M.feastWasSleeping = false
      if sp.clearFoodOnWake ~= false then
        local ok, note, hadAny = clear_food_buffs(player, 'woke from sleep')
        if ok and hadAny then
          hint(player, 'Feast: a good rest cleared the food buffs', 3.0)
        end
      end
    end
  end
  local live = M.feastVfxLive
  if live == nil or #live == 0 then return end
  local now = M.ticks or 0
  local keep = {}
  for _, e in ipairs(live) do
    if valid(e.comp) then
      if now >= e.untilTick then
        local okD = pcall(function() e.comp:DestroyComponent() end)
        if not okD then pcall(function() e.comp:K2_DestroyComponent(e.comp) end) end
      else
        keep[#keep + 1] = e
      end
    end
  end
  M.feastVfxLive = keep
end

function Feast.cast(spell)
  local player = M.player
  if not valid(player) then log('feast: no player'); return end
  local spec = (spell and spell.feast) or {}
  local now = os.clock()
  local cooldown = tonumber(spec.cooldownSec) or 60.0
  if M.feastNextClock ~= nil and now < M.feastNextClock then
    local left = math.ceil(M.feastNextClock - now)
    hint(player, string.format('Feast: recovering (%ds)', left), 2.0)
    log(string.format('feast: cooling down (%ds left)', left))
    return
  end
  local pc = unwrap(Host.call_first(player, { 'GetController' }))
  if not valid(pc) then pc = unwrap(idx(player, 'Controller')) end
  local asc = asc_of(player)
  local dt = get_status_dt()

  -- 1) burst heal (every cast) -------------------------------------------------
  local perLvl = tonumber(spec.healPerLevel) or 0.0
  local lvl = read_level(player)
  local heal = 0.0
  if perLvl > 0 then
    local lv = tonumber(lvl) or tonumber(spec.fallbackLevel) or 1
    heal = perLvl * lv
  end
  local hp0 = read_hp(player)
  local healOk, healErr = nil, nil
  if heal > 0 then
    healOk, healErr = pcall(function() player:ChangeHealth_BPI(heal, false, player, pc) end)
  end
  local hp1, mx1 = read_hp(player)
  log(string.format('feast: burst heal +%.0f (%.0f/lvl x level %s) hp %s -> %s/%s ok=%s%s',
    heal, perLvl, lvl ~= nil and string.format('%.0f', lvl) or 'fallback', fmt(hp0), fmt(hp1), fmt(mx1),
    tostring(healOk), (healOk == false) and (' err=' .. tostring(healErr)) or ''))
  -- v1.78: the same burst heal also lands on the caster's followers/servants nearby (every cast, like the player)
  if heal > 0 then pcall(heal_companions, player, spec, heal, pc) end

  -- 2) feast gate: only while the food buffs are NOT active ---------------------
  local ids = spec.effectIDs or {}
  local active, queryOk = false, false
  if valid(asc) then
    for _, id in ipairs(ids) do
      local r = has_effect_id(asc, id)
      if r ~= nil then queryOk = true end
      if r == true then active = true end
    end
  end
  if not queryOk then
    active = (M.feastBuffUntil ~= nil and os.time() < M.feastBuffUntil)
    log(string.format('feast: CheckStatusEffectByID unavailable (asc=%s) -> own buff clock active=%s',
      tostring(valid(asc)), tostring(active)))
  end

  local heldRow = Host.read_held(player)
  local function done()
    M.feastNextClock = now + cooldown
    if WI.Events and WI.Events.emit then
      WI.Events.emit('cast', { spellId = (spell and spell.id) or 'feast', row = heldRow })
    end
  end

  if active then
    hint(player, heal > 0 and string.format('Feast: +%.0f HP (buffs still active)', heal) or 'Feast: buffs still active', 2.5)
    log(string.format('feast: buffs still active (%s) -> heal only (%+.0f hp), next cast in %.0fs',
      table.concat(ids, '/'), heal, cooldown))
    done()
    return
  end

  if not (valid(asc) and dt ~= nil) then
    hint(player, heal > 0 and string.format('Feast: +%.0f HP (feast failed - see log)', heal) or 'Feast: feast failed - see log', 2.5)
    log(string.format('feast: cannot serve the feast (asc=%s statusDT=%s) -> heal only (%+.0f hp)',
      tostring(valid(asc)), tostring(dt ~= nil), heal))
    done()
    return
  end

  -- 3) serve the feast ---------------------------------------------------------
  local hungerBefore, hungerMax = read_hunger(player)
  local sleepID = spec.sleepID or 'sleep'
  -- clear tiredness first (RemoveStatusEffectByID('sleep') removes the whole sleep family: Tired, Weary,
  -- Exhausted). v1.86: Feast no longer applies any 'sleep' effect (Effect_WellRested removed), so nothing
  -- of ours can be stripped by this clear.
  if spec.clearSleep ~= false then
    local before = has_effect_id(asc, sleepID)
    local okR, noteR = remove_effect_id(asc, sleepID, player)
    local after = has_effect_id(asc, sleepID)
    log(string.format('feast: clear tiredness (%s) before=%s RemoveStatusEffectByID ok=%s [%s] after=%s',
      sleepID, tostring(before), tostring(okR), tostring(noteR), tostring(after)))
  end
  local effects = spec.effects or {}
  local applied, applyNotes = 0, {}
  for _, erow in ipairs(effects) do
    local okA, noteA = apply_status(asc, dt, erow, player)
    if okA then applied = applied + 1 end
    applyNotes[#applyNotes + 1] = erow .. ' -> ok=' .. tostring(okA) .. ' (' .. tostring(noteA) .. ')'
  end
  local confirm = {}
  for _, id in ipairs(ids) do confirm[#confirm + 1] = id .. '=' .. tostring(has_effect_id(asc, id)) end
  log('feast: ApplyStatusEffect ' .. table.concat(applyNotes, ' ; ') .. ' | CheckStatusEffectByID: ' .. table.concat(confirm, ' '))
  -- v1.78: companions get the served buffs too (their own ASC)
  if dt ~= nil then pcall(buff_companions, player, spec, dt) end

  local hungerAfter = read_hunger(player)
  local fillTarget = tonumber(spec.hungerFill) or 100.0
  local fillNote, fillOk = 'skipped', false
  if fillTarget > 0 then
    fillOk, fillNote = topup_hunger(player, fillTarget)
  end
  log(string.format('feast: hunger before=%s after_food_effects=%s/%s topup=%s',
    fmt(hungerBefore), fmt(hungerAfter), fmt(hungerMax), tostring(fillNote)))

  if applied > 0 then
    M.feastBuffUntil = os.time() + (tonumber(spec.buffDurationSec) or 2100)
  end
  spawn_vfx(player, spec)
  local buffMin = math.floor((tonumber(spec.buffDurationSec) or 2100) / 60 + 0.5)
  hint(player, heal > 0 and string.format('Feast: +%.0f HP, feast served (hunger + %d min buffs)', heal, buffMin)
    or string.format('Feast served (hunger + %d min buffs)', buffMin), 3.0)
  log(string.format('feast: SERVED applied=%d/%d effects, heal +%.0f, hunger topup=%s, buff window %d min, next cast in %.0fs',
    applied, #effects, heal, tostring(fillOk), buffMin, cooldown))
  done()
end

-- v1.84 TEST HELPER (user 2026-12-30: "feast has like a 35min duration. testing is a little tough, i have to wait
-- til its off cd"): F8 = strip the food buffs (FoodHP = DemonBurger, FoodEnergy = Deathbread) from the caster so
-- the next Feast cast serves a full feast (companion buffs + satiation top-up) without waiting 35 min.
function Feast.dev_clear_buffs()
  local player = M.player
  if not valid(player) then log('feast: dev clear - no player'); return end
  local ok, note = clear_food_buffs(player, 'dev F8')
  if not ok then log('feast: dev clear - ' .. tostring(note)); return end
  hint(player, 'Feast test: food buffs cleared', 2.0)
end

-- v1.89/v1.90 (live v1.87/v1.88: the user slept in bed - the game granted Well Rested - but IsSleep never read
-- true in the 10 Hz poll; live v1.89: hooking ApplyRestedBuff + FallAsleep/WakeUp cleared the buffs at the
-- wrong times - ApplyRestedBuff fires on load and repeatedly on rest-state refreshes, wiping saved Feast buffs
-- -> "that broke feast"): ONLY the SurvivalComponent's StartSleep(Safe, Home) entry point is hooked now (it
-- fired exactly when the player actually went to bed). Starting a sleep clears FoodHP + FoodEnergy AND
-- resets the Feast cast cooldown (clear_food_buffs). The IsSleep poll above stays as a fallback (wake path).
local SLEEP_HOOKS = {
  { name = 'StartSleep', wake = true, path = '/Game/Blueprints/Components/SurvivalComponent.SurvivalComponent_C:StartSleep' },
}

local function on_sleep_hook(name, wake)
  local player = M.player
  if not valid(player) then return end
  local sp = (WI.Registry and WI.Registry.SPELLS and WI.Registry.SPELLS.feast and WI.Registry.SPELLS.feast.feast) or {}
  local n = M.feastSleepHookCount or 0
  if n < 16 then
    M.feastSleepHookCount = n + 1
    log('feast: sleep hook fired - ' .. tostring(name))
  end
  if sp.clearFoodOnWake == false then return end
  local ok, note, hadAny = clear_food_buffs(player, 'sleep hook ' .. tostring(name))
  if wake and ok and hadAny then
    hint(player, 'Feast: a good rest cleared the food buffs', 3.0)
  end
end

function Feast.install_sleep_hooks()
  if M.feastSleepHooksDone then return end
  M.feastSleepHooksDone = true
  if RegisterHook == nil then log('feast: sleep hooks - RegisterHook missing'); return end
  local parts = {}
  for _, h in ipairs(SLEEP_HOOKS) do
    local ok = pcall(RegisterHook, h.path, function(Context) pcall(on_sleep_hook, h.name, h.wake) end)
    parts[#parts + 1] = h.name .. '=' .. tostring(ok)
  end
  log('feast: sleep hooks - ' .. table.concat(parts, ' '))
end

return Feast

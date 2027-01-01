-- ===========================================================================
-- MODULE: Pyromancy (v1.128 — leveling system v1)
--   Progress carrier: "Tome of Pyromancy" (DT_Items row PyromancyTome, weight 0). Cumulative XP is stored in the
--   Tome item's Charges field (take + re-give with the new charges — same verified path the old Sigil Codex used),
--   so progress lives inside the game's own save: nothing written to disk (runtime-only promise kept).
--   Rank curve = the vanilla skill formula (probed v1.127): XP to next rank at rank L = 2300 + (L-1)*300.
--   XP events (design locked with user 2026-12-31):
--     * any spell cast (Projectiles.cast dispatch for every sigil spell incl. Charm/Raise Dead/effigy/utility)
--       = small XP (Registry.PYROMANCY.xpCast, +40 base)
--     * any spell-related kill (the victim was hit by one of our spell projectiles / burn / bleed / shock within
--       killMarkSec, OR the killer is one of our charmed creatures, OR one of our raised dead) = bigger XP
--       (xpKill, +350 base) — the SAME from every source
--     * every gain is multiplied by the player's AC_SkillProficiency 'Global Exp Multiplier' (the cheat-menu
--       Experience Multiplier slider; probed v1.127: x2 slider reads 1.9587 and vanilla gains scale with it)
--     * plain weapon/unarmed kills: no Pyromancy XP (only via the spell-hit window above if a spell did hit)
--   Rank effect v1: damage multiplier = 1 + damagePerRank*(rank-1) capped at maxDamageMult; applied to our spell
--   projectiles in spawn_ball (hook `on_projectile`). Future perks (heal/AoE/CD) are extra fields on `mods(spell)`.
--   Follower fireball (spell.noPyromancy) is independent of the player's Pyromancy rank (FAMILIAR.baseDamage).
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx = Host.valid, Host.unwrap, Host.idx

local Pyromancy = {}

local CHARGE_KEY = 'Charges_71_A809A459457F6D92E0E74AB2D742ADB8'
local BASE_HOOK = '/Game/EasySurvivalRPG/Blueprints/Characters/Base/BP_Character_Base.BP_Character_Base_C:'

local DEFAULTS = {
  enabled = true,
  giveTome = true,
  tomeRow = 'PyromancyTome',
  giveTomeDelayTicks = 40,
  xpCast = 40.0,
  xpKill = 350.0,
  baseThreshold = 2300.0, -- vanilla: XP to next rank at rank L = base + step*(L-1)
  thresholdStep = 300.0,
  damagePerRank = 0.05,
  maxDamageMult = 2.0,
  killMarkSec = 6.0,
  useGlobalXpMult = true,
  -- v1.127 probe (kept, off by default; set true to log vanilla AC_SkillProficiency state again)
  probe = false,
  probeEveryTicks = 30,
}
local function cfg()
  local o = {}
  for k, v in pairs(DEFAULTS) do o[k] = v end
  for k, v in pairs((WI.Registry and WI.Registry.PYROMANCY) or {}) do o[k] = v end
  return o
end

local S = { xp = 0.0, loaded = false, lastRank = nil, writes = 0, preload = 0.0, dirty = false, pendingHint = nil, failLogTick = -99, cleanupXp = nil }

local function addr_of(o)
  if not valid(o) then return nil end
  local a = nil
  pcall(function() a = o:GetAddress() end)
  if a ~= nil then return tostring(a) end
  return tostring(o)
end

-- ---------------------------------------------------------------------------
-- rank math (vanilla skill curve)
-- ---------------------------------------------------------------------------
-- returns rank (1+), xp inside the rank, xp needed for the next rank
function Pyromancy.rank_info(xp, c)
  c = c or cfg()
  xp = tonumber(xp) or 0.0
  if xp < 0 then xp = 0.0 end
  local base = tonumber(c.baseThreshold) or 2300.0
  local step = tonumber(c.thresholdStep) or 300.0
  local rank = 1
  local need = base
  while xp >= need and rank < 999 do
    xp = xp - need
    rank = rank + 1
    need = base + step * (rank - 1)
  end
  return rank, xp, need
end

function Pyromancy.rank()
  local rank = Pyromancy.rank_info(S.xp)
  return rank
end

-- one modifier layer for every spell (future perks: heal/AoE/cooldown fields go here)
function Pyromancy.mods(spell)
  local c = cfg()
  local rank = Pyromancy.rank_info(S.xp, c)
  local dmg = 1.0 + (tonumber(c.damagePerRank) or 0.05) * (rank - 1)
  local cap = tonumber(c.maxDamageMult) or 2.0
  if dmg > cap then dmg = cap end
  return { rank = rank, damageMult = dmg, healMult = dmg, cooldownMult = 1.0, aoeMult = 1.0 }
end

function Pyromancy.damage_mult()
  return Pyromancy.mods(nil).damageMult
end

-- ---------------------------------------------------------------------------
-- Tome item (XP in Charges)
-- v1.141: Tome lookup/write/cleanup across ALL player containers (backpack + hotbar + equipment). Dragging the
-- Tome onto the hotbar used to hide it from the backpack-only scan -> auto-grant made a duplicate Tome.
-- ---------------------------------------------------------------------------
local function carried_entries(player)
  local Inv = WI.Inventory
  if not (Inv and valid(player)) then return {} end
  if Inv.carried_entries then
    local ok, list = pcall(Inv.carried_entries, player)
    if ok and type(list) == 'table' and #list > 0 then return list end
  end
  if Inv.list then
    local ok, _, list = pcall(Inv.list, player)
    if ok and type(list) == 'table' then return list end
  end
  return {}
end

local function prop_of(e)
  return (e and e.prop) or 'InventoryContainer'
end

local function inv_take(prop, items, player)
  local Inv = WI.Inventory
  if Inv.take_from then return Inv.take_from(prop or 'InventoryContainer', items, player) end
  if Inv.take then return Inv.take(items, player) end
  return false, 'no inventory take'
end

local function inv_give(prop, items, player)
  local Inv = WI.Inventory
  if Inv.give_to then return Inv.give_to(prop or 'InventoryContainer', items, player) end
  if Inv.give then return Inv.give(items, player) end
  return false, 'no inventory give'
end

local function tome_entries(player)
  local out = {}
  local row = cfg().tomeRow
  for _, e in ipairs(carried_entries(player)) do
    if e.row == row then out[#out + 1] = e end
  end
  return out
end

local function tome_entry(player)
  return tome_entries(player)[1]
end

local function item_charges(raw)
  local v = nil
  pcall(function() v = tonumber(idx(raw, CHARGE_KEY)) end)
  return v
end

-- if several Tomes exist (e.g. a stray one), the one with the highest Charges is the latest XP snapshot
local function best_tome_entry(player)
  local best, bestch = nil, nil
  for _, e in ipairs(tome_entries(player)) do
    local ch = item_charges(e.raw)
    if ch ~= nil and (best == nil or ch > bestch) then best, bestch = e, ch end
  end
  return best or tome_entry(player)
end

local function write_tome_xp(player, xp)
  local c = cfg()
  local Inv = WI.Inventory
  if not (Inv and valid(player)) then return false end
  local charges = math.floor(tonumber(xp) or 0)
  if charges < 0 then charges = 0 end
  local e = best_tome_entry(player)
  if e == nil then
    local okG, noteG = Inv.give({ { row = c.tomeRow, amount = 1, charges = charges } }, player)
    local e2 = tome_entry(player)
    local rb = e2 and item_charges(e2.raw) or nil
    return okG == true and tonumber(rb) == charges, rb
  end
  local prop = prop_of(e)
  local before = item_charges(e.raw)
  if before ~= nil and math.floor(before) == charges then return true, before end
  inv_take(prop, { { row = c.tomeRow, amount = 1 } }, player)
  local okG, noteG = inv_give(prop, { { row = c.tomeRow, amount = 1, charges = charges } }, player)
  -- readback: highest Charges among Tomes in the same container
  local rb = nil
  for _, x in ipairs(tome_entries(player)) do
    if prop_of(x) == prop then
      local v = item_charges(x.raw)
      if v ~= nil and (rb == nil or v > rb) then rb = v end
    end
  end
  S.writes = S.writes + 1
  if not (okG == true and tonumber(rb) == charges) then
    log(string.format('pyromancy: TOME WRITE FAILED xp=%d container=%s before=%s ok=%s note=%s readback=%s', charges, prop, tostring(before), tostring(okG), tostring(noteG), tostring(rb)))
    return false, rb
  end
  return true, rb
end

-- load xp from the Tome once it exists in the inventory (after spawn settle)
local function try_load(player, c)
  if S.loaded then return true end
  local entries = tome_entries(player)
  if #entries > 1 and S.cleanupXp == nil then
    -- duplicate Tomes (hot-fix test builds / an auto-grant while the Tome was momentarily not found).
    -- XP never goes down, so the highest Charges value is the latest snapshot: collapse all Tome stacks
    -- (any container) into one fresh Tome in the backpack carrying that XP.
    local best = 0
    for _, ent in ipairs(entries) do
      local ch = item_charges(ent.raw) or 0
      if ch > best then best = ch end
    end
    S.cleanupXp = math.floor(best)
    log(string.format('pyromancy: duplicate Tomes found (%d) - collapsing to one, keeping XP=%d', #entries, S.cleanupXp))
  end
  if S.cleanupXp ~= nil then
    local want = S.cleanupXp
    local guard = 0
    while guard < 16 do
      local cur = tome_entries(player)
      if #cur == 0 then break end
      inv_take(prop_of(cur[1]), { { row = c.tomeRow, amount = 1 } }, player)
      guard = guard + 1
    end
    local left = #tome_entries(player)
    if left > 0 then
      log(string.format('pyromancy: Tome cleanup remove incomplete (%d left) - retry next tick', left))
      return false
    end
    local okG, noteG = WI.Inventory.give({ { row = c.tomeRow, amount = 1, charges = want } }, player)
    local after = tome_entries(player)
    local rb = after[1] and item_charges(after[1].raw) or nil
    if okG == true and #after == 1 and rb ~= nil and math.floor(rb) == want then
      log(string.format('pyromancy: duplicate Tomes cleaned -> 1 Tome, kept XP=%d', want))
      S.cleanupXp = nil
      entries = after
    else
      log(string.format('pyromancy: Tome cleanup give failed (ok=%s note=%s count=%d rb=%s) - retry next tick', tostring(okG), tostring(noteG), #after, tostring(rb)))
      return false
    end
  end
  local e = entries[1]
  if e == nil then
    -- grant a fresh Tome after the settle delay (only when there is no Tome in ANY player container)
    if Pyromancy.giveAt == nil then Pyromancy.giveAt = (M.ticks or 0) + (tonumber(c.giveTomeDelayTicks) or 40) end
    if c.giveTome and (M.ticks or 0) >= Pyromancy.giveAt then
      local okG, noteG = WI.Inventory.give({ { row = c.tomeRow, amount = 1, charges = math.floor(S.xp or 0) } }, player)
      log(string.format('pyromancy: Tome of Pyromancy granted (ok=%s, %s)', tostring(okG), tostring(noteG)))
      e = tome_entry(player)
    end
    if e == nil then return false end
  end
  local ch = item_charges(e.raw)
  if ch == nil then return false end
  S.xp = math.max(0.0, math.floor(ch)) + (S.preload or 0.0)
  if (S.preload or 0.0) > 0 then S.dirty = true end
  S.preload = 0.0
  S.loaded = true
  local rank, inRank, need = Pyromancy.rank_info(S.xp, c)
  S.lastRank = rank
  log(string.format('pyromancy: loaded Tome XP=%d -> rank %d (%d/%d)', math.floor(S.xp), rank, math.floor(inRank), math.floor(need)))
  return true
end

-- ---------------------------------------------------------------------------
-- XP gain (scaled by the game's Global Exp Multiplier)
-- ---------------------------------------------------------------------------
local function global_mult(player, c)
  if c.useGlobalXpMult == false then return 1.0 end
  local comp = Host.get_comp(player, 'AC_SkillProficiency')
  if not valid(comp) then return 1.0 end
  local v = nil
  pcall(function() v = tonumber(unwrap(idx(comp, 'Global Exp Multiplier'))) end)
  if v == nil or v <= 0 then return 1.0 end
  return v
end

function Pyromancy.gain(base, why, player)
  local c = cfg()
  if c.enabled == false then return end
  player = player or M.player
  if not valid(player) then return end
  local gm = global_mult(player, c)
  local delta = (tonumber(base) or 0.0) * gm
  -- v1.136: NO inventory writes here - gain() runs inside cast / death-event callbacks (user report: game crashed
  -- after the 2nd fireball cast). XP is accumulated in memory and the Tome is written once per tick in
  -- Pyromancy.tick (flush) - container mutations stay out of the cast / kill code paths.
  if S.loaded then
    S.xp = S.xp + delta
  else
    S.preload = (S.preload or 0.0) + delta
  end
  S.dirty = true
  local shown = S.loaded and S.xp or (S.preload or 0.0)
  local rank, inRank, need = Pyromancy.rank_info(shown, c)
  local parts = {}
  if why ~= nil and why ~= '' then parts[#parts + 1] = tostring(why) end
  parts[#parts + 1] = string.format('x%.2f global', gm)
  if not S.loaded then parts[#parts + 1] = 'pending load' end
  log(string.format('pyromancy: +%.1f XP (%s) -> %d total, rank %d (%d/%d)', delta, table.concat(parts, ', '),
    math.floor(shown), rank, math.floor(inRank), math.floor(need)))
  if S.loaded then
    local prev = S.lastRank
    S.lastRank = rank
    if prev ~= nil and rank > prev then
      log(string.format('pyromancy: RANK UP %d -> %d (damage x%.2f)', prev, rank, Pyromancy.mods(nil).damageMult))
      S.pendingHint = 'Pyromancy rank ' .. tostring(rank)
    end
  end
end

-- called from Projectiles.cast for every spell that actually goes off
function Pyromancy.on_cast(spellId)
  local c = cfg()
  if c.enabled == false then return end
  local sp = (WI.Registry and WI.Registry.SPELLS and WI.Registry.SPELLS[spellId]) or nil
  local nm = (sp and sp.name) or tostring(spellId or '?')
  Pyromancy.gain(c.xpCast, 'cast ' .. tostring(nm))
end

-- ---------------------------------------------------------------------------
-- spell hit marks (for kill credit) + kill hook
-- ---------------------------------------------------------------------------
function Pyromancy.mark_spell_hit(target)
  if not valid(target) then return end
  local a = addr_of(target)
  if a == nil then return end
  M.pyroSpellMark = M.pyroSpellMark or {}
  M.pyroSpellMark[a] = os.clock()
end

local function guid_key_of_actor(actor)
  -- servant GUID of a character via the player controller's AC_ServantHandler -> 'A-B-C-D' (same as isabell_look)
  local player = M.player
  if not valid(player) then return nil end
  local pc = unwrap(Host.call_first(player, { 'GetController' }))
  if not valid(pc) then return nil end
  local sh = Host.get_comp(pc, 'AC_ServantHandler')
  if not valid(sh) then return nil end
  local o = {}
  local ok = pcall(function() return sh:GetGUIDByActorRef(actor, o) end)
  if not ok or type(o) ~= 'table' then return nil end
  local function part(k)
    local v = nil
    pcall(function() v = idx(o, k) end)
    return tonumber(unwrap(v))
  end
  local g = nil
  pcall(function() g = unwrap(idx(o, 'GUID')) end)
  if g == nil then g = o end
  local function gp(t, k) local v = nil; pcall(function() v = idx(t, k) end); return tonumber(unwrap(v)) end
  local a, b, cc, d = gp(g, 'A'), gp(g, 'B'), gp(g, 'C'), gp(g, 'D')
  if a == nil then a, b, cc, d = part('A'), part('B'), part('C'), part('D') end
  if a == nil then return nil end
  return string.format('%d-%d-%d-%d', a, b or 0, cc or 0, d or 0)
end

local function entry_guid_key(g)
  g = unwrap(g)
  if type(g) ~= 'table' then return nil end
  local function gp(k) local v = nil; pcall(function() v = idx(g, k) end); return tonumber(unwrap(v)) end
  local a, b, cc, d = gp('A'), gp('B'), gp('C'), gp('D')
  if a == nil then return nil end
  return string.format('%d-%d-%d-%d', a, b or 0, cc or 0, d or 0)
end

local function killer_is_spell_ally(byWhat)
  if not valid(byWhat) then return nil end
  -- charmed creature? (charm.lua keeps M.charms = { { target = actor, ... } })
  local ka = addr_of(byWhat)
  for _, e in ipairs(M.charms or {}) do
    if valid(e.target) and addr_of(e.target) == ka then return 'charmed ally' end
  end
  -- raised dead? (raise.lua keeps M.raises = { { guid = guidOut table, ... } })
  if M.raises ~= nil and #M.raises > 0 then
    local kg = guid_key_of_actor(byWhat)
    if kg ~= nil then
      for _, e in ipairs(M.raises) do
        if entry_guid_key(e.guid) == kg then return 'raised dead' end
      end
    end
  end
  return nil
end

local function on_downed(Context, ByWhom, ByWhat)
  local ok, err = pcall(function()
    local c = cfg()
    if c.enabled == false then return end
    local target = unwrap(Context)
    if not valid(target) then return end
    local player = M.player
    if not valid(player) then return end
    local why = nil
    -- 1) target recently hit by our spell damage (projectile hit, burn/bleed/shock tick)?
    local a = addr_of(target)
    local markAt = a ~= nil and M.pyroSpellMark ~= nil and M.pyroSpellMark[a] or nil
    if markAt ~= nil and (os.clock() - markAt) <= (tonumber(c.killMarkSec) or 6.0) then
      why = 'spell hit'
    end
    -- 2) killer is one of our charmed creatures / raised dead?
    if why == nil then
      local byWhat = unwrap(ByWhat)
      local ally = killer_is_spell_ally(byWhat)
      if ally ~= nil then why = ally end
    end
    if why == nil then return end
    if a ~= nil and M.pyroSpellMark ~= nil then M.pyroSpellMark[a] = nil end
    local nm = tostring(Host.obj_name(target))
    Pyromancy.gain(c.xpKill, 'kill ' .. nm .. ' [' .. why .. ']', player)
  end)
  if not ok then log('pyromancy: downed hook err ' .. tostring(err)) end
end

local function install_hooks()
  if S.hooksDone then return end
  S.hooksDone = true
  local ok = pcall(RegisterHook, BASE_HOOK .. 'On Downed', on_downed)
  if not ok then ok = pcall(RegisterHook, BASE_HOOK .. 'OnDowned', on_downed) end
  log('pyromancy: kill hook On Downed registered=' .. tostring(ok))
end

-- ---------------------------------------------------------------------------
-- projectile damage: Pyromancy rank multiplier (+ future perk hook)
-- called from projectiles.lua spawn_ball AFTER baseDamage / DEV_DAMAGE_MULT are applied
-- ---------------------------------------------------------------------------
function Pyromancy.on_projectile(proj, spell)
  if not valid(proj) then return end
  if spell ~= nil and spell.noPyromancy == true then return end
  local m = Pyromancy.mods(spell).damageMult
  if m == nil or m == 1.0 then return end
  local cur = nil
  pcall(function() cur = tonumber(idx(proj, 'BaseDamage')) end)
  if cur ~= nil then pcall(function() proj.BaseDamage = cur * m end) end
end

-- ---------------------------------------------------------------------------
-- 10 Hz tick
-- ---------------------------------------------------------------------------
local SKILL_ORDER = { 'Unarmed', 'Sword', '2hSword', 'Spear', 'Claws', 'Hammer', 'Bow', 'Woodcutting', 'Mining',
  'Running', 'Jumping', 'Swimming', 'HeavyArmor', 'Explorer', 'Thievery', 'Parry', 'Harvesting', 'Crafting',
  'Social', 'LightArmor', 'Ass', 'Pussy', 'Oral', 'Birth', 'Domina', 'Level', 'Builder', 'Farmer' }
local SKILL_DOUBLES = { 'Unarmed', 'Sword', '2hSword', 'Spear', 'Claws', 'Hammer', 'Bow', 'Woodcutting', 'Mining',
  'Running', 'Jumping', 'Swimming', 'HeavyArmor', 'Thievery', 'Parry', 'Harvesting', 'Crafting', 'Social',
  'LightArmor', 'Ass', 'Pussy', 'Oral', 'Birth', 'Domina', 'Explorer', 'Farmer', 'Builder' }

local function num(comp, k)
  local v = nil
  pcall(function() v = idx(comp, k) end)
  return tonumber(unwrap(v))
end
local function read_skills(comp)
  local t = {}
  for _, nm in ipairs(SKILL_DOUBLES) do t[nm] = num(comp, nm) or 0.0 end
  return t
end
local function skill_info(comp, enumValue)
  local o = { {}, {}, {}, {}, {} }
  local ok, err = pcall(function() return comp['Get Skill Info'](comp, enumValue, o[1], o[2], o[3], o[4], o[5]) end)
  if not ok then return nil, tostring(err) end
  local function short(t)
    local parts = {}
    if type(t) == 'table' then
      for k, v in pairs(t) do
        if tostring(k) ~= 'Name' and tostring(k) ~= 'Description' then parts[#parts + 1] = tostring(k) .. '=' .. tostring(unwrap(v)) end
      end
    end
    table.sort(parts)
    return table.concat(parts, ', ')
  end
  return string.format('level={%s} adv={%s} mult={%s}', short(o[3]), short(o[4]), short(o[5]))
end
local function probe_tick(player, c)
  if ((M.ticks or 0) % (tonumber(c.probeEveryTicks) or 30)) ~= 0 then return end
  local comp = Host.get_comp(player, 'AC_SkillProficiency')
  if not valid(comp) then return end
  local glob = num(comp, 'Global Exp Multiplier')
  local cur = read_skills(comp)
  if Pyromancy.last == nil then
    Pyromancy.last = cur
    log(string.format('pyromancy: PROBE init globalExpMult=%s totalExp=%s', tostring(glob), tostring(num(comp, 'TotalExp'))))
    return
  end
  for _, nm in ipairs(SKILL_DOUBLES) do
    local a, b = Pyromancy.last[nm] or 0.0, cur[nm] or 0.0
    if math.abs(b - a) > 0.0001 then
      local info = '?'
      for i, n in ipairs(SKILL_ORDER) do if n == nm then info = tostring(skill_info(comp, i - 1)) end end
      log(string.format('pyromancy: PROBE skill %s %.3f -> %.3f (+%.3f) globalExpMult=%s | %s', nm, a, b, b - a, tostring(glob), info))
    end
  end
  Pyromancy.last = cur
end

function Pyromancy.tick()
  local c = cfg()
  if c.enabled == false then return end
  local player = M.player
  if not valid(player) then return end
  install_hooks()
  if c.giveTome then pcall(try_load, player, c) end
  -- v1.136: flush accumulated XP into the Tome here (10 Hz, off the cast / death-event callbacks)
  if S.dirty and S.loaded then
    local okW, rb = write_tome_xp(player, S.xp)
    if okW then
      S.dirty = false
    elseif ((M.ticks or 0) - (S.failLogTick or -99)) >= 30 then
      S.failLogTick = M.ticks or 0
      log('pyromancy: Tome flush failed (will retry) rb=' .. tostring(rb))
    end
  end
  if S.pendingHint ~= nil then
    local txt = S.pendingHint
    S.pendingHint = nil
    pcall(function() Host.hint(player, txt, 2.5) end)
  end
  if c.probe then pcall(probe_tick, player, c) end
end

return Pyromancy

-- ===========================================================================
-- MODULE: EffigyStats (v1.118) — Velyra base stats for the effigies (Effigy: Young Isabelle + Effigy: Goddess).
--   User 2026-12-31: "effigies need those base stats for survival. if they have equipment added via another
--   mod, they should concede those bonuses."
--   Grants the Velyra / Warmage 3-piece set values (what Isabell wears: Top 105/.16/.15 + Legs 105/.16/.15 +
--   Boots 45/.07/.10 = Armor +255, Evasion +0.39, MoveSpeed +0.40; Registry.EFFIGY_STATS) to the follower's
--   `AttributesComponent_Old.EquipmentAttributes` (STR_Attribute array: GameplayTag + float, same fields as
--   the Warmage item rows) while the effigy is on, then recalcs (UpdateEquipmentAttributes / CalculateAttributes
--   / UpdateStateSettings). Concede rule: if the follower already has ANY equipment attributes (another mod's
--   gear: SlaveOutfit etc.) the effigy does NOT add its stats; if foreign gear appears later our entries are
--   removed and theirs kept; when the foreign gear is gone the effigy stats come back. BaseAttributes are
--   never touched, so nothing stacks across re-applies. Everything snapshot/restore-safe.
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx = Host.valid, Host.unwrap, Host.idx

local EffigyStats = {}

local TAG_KEY = 'GameplayTag_2_9682C35B48A5160809F4BFB3A6AECB2C'
local VAL_KEY = 'Value_5_43BD33CA455ADE70795B28BCBCDB22CD'
local PREFIX = 'EasyRPG.Attributes.Base.'

local function comp_of(actor)
  if not valid(actor) then return nil end
  local c = Host.get_comp(actor, 'AttributesComponent_Old')
  if valid(c) then return c end
  return nil
end

local function arr_len(arr)
  if arr == nil then return 0 end
  local ok, n = pcall(function() return #arr end)
  if ok and type(n) == 'number' and n > 0 then return n end
  local ok2, n2 = pcall(function() return arr:GetArrayNum() end)
  if ok2 and type(n2) == 'number' then return n2 end
  return 0
end

-- current EquipmentAttributes as plain { {tag=string, value=number}, ... }
local function read_entries(comp)
  local arr = idx(comp, 'EquipmentAttributes')
  local n = arr_len(arr)
  local out = {}
  for i = 1, n do
    local e = nil
    pcall(function() e = arr[i] end)
    if e ~= nil then
      local tag, val = nil, nil
      pcall(function() tag = unwrap(idx(e, TAG_KEY)) end)
      pcall(function() val = tonumber(unwrap(idx(e, VAL_KEY))) end)
      local tagName = ''
      if tag ~= nil then
        -- v1.119 FIX (live run 05:24:05: tostring(FName) gave "FNameUserdata: 0x..." -> readback never matched ->
        -- stats read as FOREIGN gear): decode the FName via Host.text_str (FName:ToString())
        local raw = nil
        pcall(function() raw = idx(tag, 'TagName') end)
        local s = Host.text_str(raw)
        if s ~= nil and s ~= '' then tagName = s end
      end
      out[#out + 1] = { tag = tagName, value = val or 0.0 }
    end
  end
  return out
end

local function build_array(list)
  local out = {}
  for i, e in ipairs(list) do
    local tag = tostring(e.tag)
    local okf, fn = pcall(FName, tag)
    out[i] = { [TAG_KEY] = { TagName = (okf and fn ~= nil) and fn or tag }, [VAL_KEY] = tonumber(e.value) or 0.0 }
  end
  return out
end

local function write_entries(comp, list)
  local arr = build_array(list)
  local ok, err = pcall(function() comp.EquipmentAttributes = arr end)
  if ok then return true, nil end
  -- retry with plain string TagNames
  local plain = {}
  for i, e in ipairs(list) do
    plain[i] = { [TAG_KEY] = { TagName = tostring(e.tag) }, [VAL_KEY] = tonumber(e.value) or 0.0 }
  end
  local ok2, err2 = pcall(function() comp.EquipmentAttributes = plain end)
  if ok2 then return true, nil end
  return false, tostring(err) .. ' | ' .. tostring(err2)
end

local function call1(comp, name)
  -- v1.121 FIX (live v1.120: 'UpdateEquipmentAttributes=missing, CalculateAttributes=missing' although the
  -- BP_AttributesComponent export lists them): UE4SS exposes UFUNCTION wrappers as callable userdata, not Lua
  -- 'function' -> do NOT type-check; call by name (works for UFUNCTIONs elsewhere, e.g. cards' TryMoveItemToHotbarSlot).
  local ok, err = pcall(function() return comp[name](comp, {}) end)
  if not ok then ok, err = pcall(function() return comp[name](comp) end) end
  if ok then return name .. '=true' end
  local fn = nil
  pcall(function() fn = comp[name] end)
  if fn == nil then return name .. '=missing' end
  return name .. '=FAILED(' .. tostring(err):sub(1, 70) .. ')'
end

-- v1.123 FIX (live v1.122 run: 329 'stats: granted' lines = every-scan re-grant loop): UpdateEquipmentAttributes
-- REBUILDS EquipmentAttributes from the actor's real gear -> it wiped our 3 manual entries right after we wrote
-- them ('effigy stats removed (0 entries)' later), verify saw them missing -> re-granted every scan.
-- UpdateStateSettings is not a function on BP_AttributesComponent (call failed). So: call UpdateEquipmentAttributes
-- only BEFORE reading/writing (refresh from gear, best effort, result ignored for the flow) and calculate with
-- CalculateAttributes (which worked) ONLY after our write.
local function recalc(comp)
  return call1(comp, 'CalculateAttributes')
end

local function stats_list(stats)
  local out = {}
  for i, s in ipairs(stats or {}) do out[i] = { tag = tostring(s.tag), value = tonumber(s.value) or 0.0 } end
  return out
end

-- split current entries into "foreign" (another mod's gear) and "ours" (matching one of our stat entries once)
local function split_ours(list, mine)
  local left = {}
  for i, s in ipairs(mine or {}) do left[i] = { tag = s.tag, value = s.value, n = 1 } end
  local foreign, oursCount = {}, 0
  for _, e in ipairs(list) do
    local matched = false
    for _, s in ipairs(left) do
      if s.n > 0 and tostring(e.tag) == s.tag and math.abs((tonumber(e.value) or 0) - s.value) < 0.001 then
        s.n = s.n - 1
        matched = true
        oursCount = oursCount + 1
        break
      end
    end
    if not matched then foreign[#foreign + 1] = e end
  end
  return foreign, oursCount
end

local function short_tag(t)
  t = tostring(t)
  if t:sub(1, #PREFIX) == PREFIX then return t:sub(#PREFIX + 1) end
  return t
end

local function tag_list(list)
  local parts = {}
  for i, e in ipairs(list) do
    if i > 6 then parts[#parts + 1] = '...'; break end
    parts[#parts + 1] = short_tag(e.tag) .. '=' .. tostring(e.value)
  end
  return table.concat(parts, ', ')
end

-- try to grant the effigy base stats to one follower (only when she has no other equipment bonuses)
function EffigyStats.apply(actor, entry, stats, tag)
  tag = tag or 'effigy: '
  stats = stats or (WI.Registry and WI.Registry.EFFIGY_STATS) or {}
  if entry == nil or #stats == 0 then return false end
  local comp = comp_of(actor)
  if comp == nil then
    if entry.statsNoCompLogged ~= true then
      entry.statsNoCompLogged = true
      log(tag .. 'stats: AttributesComponent_Old not found on ' .. tostring(entry.name) .. ' - no effigy stats')
    end
    return false
  end
  -- v1.123: refresh EquipmentAttributes from real gear first (best effort) so a stale list can't masquerade as
  -- foreign gear; then only add ours when it is empty.
  if entry.statsApplied ~= true then call1(comp, 'UpdateEquipmentAttributes') end
  local cur = read_entries(comp)
  if #cur > 0 then
    entry.statsApplied = false
    if entry.statsConceded ~= true then
      entry.statsConceded = true
      log(tag .. 'stats: conceding - ' .. tostring(entry.name) .. ' already has equipment bonuses from other gear (' ..
        tostring(#cur) .. ' entries: ' .. tag_list(cur) .. '); effigy stats NOT added')
    end
    return false
  end
  local mine = stats_list(stats)
  local ok, err = write_entries(comp, mine)
  local after = read_entries(comp)
  local good = ok and #after == #mine
  if good then
    for i, s in ipairs(mine) do
      if tostring(after[i].tag) ~= s.tag or math.abs((after[i].value or 0) - s.value) > 0.001 then good = false end
    end
  end
  local rc = recalc(comp)
  if good then
    entry.statsApplied = true
    entry.statsConceded = false
    entry.statsList = mine
    local parts = {}
    for _, s in ipairs(mine) do parts[#parts + 1] = short_tag(s.tag) .. ' +=' .. tostring(s.value) end
    log(tag .. 'stats: granted Velyra base stats to ' .. tostring(entry.name) .. ' [' .. table.concat(parts, ', ') .. '] (' .. tostring(#after) .. ' entries, ' .. rc .. ')')
    return true
  end
  entry.statsApplied = false
  log(tag .. 'stats: FAILED to write EquipmentAttributes (ok=' .. tostring(ok) .. ' err=' .. tostring(err) .. ' readback=' .. tostring(#after) .. ')')
  return false
end

-- remove only our entries (keep anything another mod added) + recalc
local function strip_ours(actor, entry, tag)
  local comp = comp_of(actor)
  if comp == nil then
    entry.statsApplied = false
    return 0, 0
  end
  local cur = read_entries(comp)
  local foreign, oursCount = split_ours(cur, entry.statsList or {})
  if oursCount > 0 then
    write_entries(comp, foreign)
    recalc(comp)
  end
  return oursCount, #foreign
end

-- cancel / yield: take the effigy stats back out
function EffigyStats.restore(actor, entry, tag)
  tag = tag or 'effigy: '
  if entry == nil or entry.statsApplied ~= true then return false end
  entry.statsApplied = false
  local oursCount, nForeign = strip_ours(actor, entry, tag)
  entry.statsList = nil
  log(tag .. 'stats: effigy stats removed from ' .. tostring(entry.name) .. ' (' .. tostring(oursCount) .. ' entries, kept ' .. tostring(nForeign) .. ' foreign)')
  return oursCount > 0
end

-- periodic check (called from the effigy check_entry): concede when foreign gear appears; re-grant when it's gone
function EffigyStats.verify(actor, entry, stats, tag)
  tag = tag or 'effigy: '
  if entry == nil then return end
  stats = stats or (WI.Registry and WI.Registry.EFFIGY_STATS) or {}
  if #stats == 0 then return end
  local comp = comp_of(actor)
  if comp == nil then
    if entry.statsApplied == true then entry.statsApplied = false; entry.statsList = nil end
    return
  end
  local cur = read_entries(comp)
  if entry.statsApplied == true then
    local foreign, oursCount = split_ours(cur, entry.statsList or stats_list(stats))
    if #foreign > 0 then
      strip_ours(actor, entry, tag)
      entry.statsApplied = false
      entry.statsConceded = true
      entry.statsList = nil
      log(tag .. 'stats: conceding to equipment added by another mod (' .. tostring(#foreign) .. ' entries: ' ..
        tag_list(foreign) .. ') - effigy stats removed from ' .. tostring(entry.name))
      return
    end
    if oursCount < #(entry.statsList or stats_list(stats)) then
      -- the game wiped our entries -> let the next verify / re-apply grant them again
      entry.statsApplied = false
      entry.statsConceded = false
      entry.statsList = nil
    end
    return
  end
  if #cur == 0 then
    entry.statsConceded = false
    EffigyStats.apply(actor, entry, stats, tag)
  elseif entry.statsConceded ~= true then
    entry.statsConceded = true
    log(tag .. 'stats: conceding - ' .. tostring(entry.name) .. ' has equipment bonuses from other gear (' ..
      tostring(#cur) .. ' entries: ' .. tag_list(cur) .. '); effigy stats NOT added')
  end
end

return EffigyStats

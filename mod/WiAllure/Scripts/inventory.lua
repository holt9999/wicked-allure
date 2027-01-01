-- ===========================================================================
-- MODULE: Inventory (v1.70) — player container access for the grimoire's Inscribe (craft) action
--   Player BP property: InventoryContainer (BP_ContainerComponent_C).
--   Verified primitives:
--     - READ: cont.Items (TArray<STR_ItemData> userdata); each element's ItemHandle_60_...RowName = row name,
--       Amount_63_... = stack count. Inv.list() / Inv.count() work (v1.61+).
--     - ADD: cont['Give Item No Servant'](cont, TArray<STR_Item>) — the container's own give-items function:
--       MakeItemsDataFromItem(STR_Item -> STR_ItemData) then TryAddItem per item. Verified v1.66 (wood 10 -> 11).
--     - REMOVE: cont['RemoveRequiredItems'](cont, TArray<STR_Item>) — the container's own remover (calls
--       CreateRequiredItemsList + RemoveFromItemAmount); same small struct array as give. (v1.67 candidate)
--     - CHECK:  cont['CheckRequiredItems'](cont, TArray<STR_Item>, Result out, FoundItems out) -> have/need.
--     - STR_Item = small struct (ItemHandle DataTableRowHandle + Amount/Charges/Durability/Decay scalars) ->
--       safe Lua->UStruct table; TArray<STR_Item> marshals cleanly.
--   CRASH / NO-OP LESSONS (do NOT repeat):
--     - v1.63 TryAddItem(plain Lua STR_ItemData table) -> game froze (big struct w/ arrays cannot marshal from Lua).
--     - v1.65 writing MakeItemByID's fields onto a live TArray element ("carrier") -> game crashed.
--       Never mutate engine struct elements directly.
--     - v1.66 GreedyRemoveItemAmount(rawElement, ...) reported WasRemoved=true but inventory was unchanged:
--       it is a static struct helper; a Lua-indexed element is a copy. Use RemoveRequiredItems instead.
--   Ctrl+Insert (main.lua) = Inventory.probe(): Check(Wood x2) -> give 1 Wood -> count -> RemoveRequiredItems 1
--   Wood -> count. Floating hint: "Inv probe: give=... wood 10->11, take=... wood->10".
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx, obj_name = Host.valid, Host.unwrap, Host.idx, Host.obj_name
local Inv = {}

local DT_ITEMS_PATH = '/Game/EasySurvivalRPG/Blueprints/DataTables/DT_Items.DT_Items'
-- STR_ItemData field keys (the big item struct in cont.Items)
local ID = {
  handle = 'ItemHandle_60_EFC3446F4BEB3A00026CE2A9EAC341F7',
  amount = 'Amount_63_A266101D46331E1C405B5BBCCD66B5AB',
  name = 'Name_6_4BDAD3B24B564228353D28A42C703448',
}
-- STR_Item field keys (small struct accepted by Give Item No Servant / MakeItemsDataFromItem)
local SI = {
  handle = 'ItemHandle_7_C710A1C84E59897AF5D07A9F7AEC8675',
  amount = 'Amount_6_4E9E27B048CE9B81CC24A195AFBC1B95',
  charges = 'Charges_10_339CC79547E72677180335A322817578',
  durability = 'Durability_13_57164427438EA821765796B788C2C8ED',
  decay = 'Decay_15_5179498C4EF3D3A6F5D208A100EA90C4',
}

local function fname_str(v)
  if v == nil then return '?' end
  local ok, s = pcall(function() return v:ToString() end)
  if ok and type(s) == 'string' then return s end
  return tostring(v)
end

local function array_len(arr)
  if arr == nil then return 0 end
  local ok, n = pcall(function() return #arr end)
  if ok and type(n) == 'number' and n > 0 then return n end
  local ok2, n2 = pcall(function() return arr:GetArrayNum() end)
  if ok2 and type(n2) == 'number' then return n2 end
  return 0
end

local function item_row_amount(it)
  local rn, amt = '?', -1
  pcall(function()
    local h = unwrap(idx(it, ID.handle))
    rn = fname_str(unwrap(idx(h, 'RowName')))
  end)
  pcall(function() amt = tonumber(unwrap(idx(it, ID.amount))) or -1 end)
  return rn, amt
end

local function get_dt()
  local ok, dt = pcall(StaticFindObject, DT_ITEMS_PATH)
  if ok and dt ~= nil and valid(dt) then return dt end
  local ok2, dt2 = pcall(LoadAsset, DT_ITEMS_PATH)
  if ok2 and dt2 ~= nil and valid(dt2) then return dt2 end
  return nil
end

function Inv.container(player)
  if not valid(player) then return nil end
  local c = unwrap(idx(player, 'InventoryContainer'))
  if valid(c) then return c end
  return nil
end

-- v1.141: item read for any player container (backpack / hotbar / equipment)
local function read_container(cont, prop)
  local list = {}
  if not valid(cont) then return 0, list end
  local items = idx(cont, 'Items')
  local n = array_len(items)
  for i = 1, n do
    local it = nil
    pcall(function() it = items[i] end)
    if it ~= nil then
      local rn, amt = item_row_amount(it)
      list[#list + 1] = { row = rn, amount = amt, raw = it, prop = prop }
    end
  end
  return n, list
end

local CARRIED_PROPS = { 'InventoryContainer', 'HotbarContainer', 'EquipmentContainer' }

-- container object for a named player container property (InventoryContainer = backpack)
function Inv.container_prop(player, prop)
  if not valid(player) then return nil end
  local c = unwrap(idx(player, prop or 'InventoryContainer'))
  if valid(c) then return c end
  return nil
end

-- read inventory items as a list { row, amount, raw, prop } (direct property: cont.Items = TArray<STR_ItemData>)
function Inv.list(player)
  local cont = Inv.container(player or M.player)
  return read_container(cont, 'InventoryContainer')
end

-- read one named player container ('InventoryContainer' / 'HotbarContainer' / 'EquipmentContainer')
function Inv.list_prop(prop, player)
  local cont = Inv.container_prop(player or M.player, prop)
  return read_container(cont, prop)
end

-- v1.141: entries across backpack + hotbar + equipment (each entry has .prop). Used by Pyromancy so a Tome
-- dragged onto the hotbar is still found (was: backpack-only scan -> auto-granted a duplicate Tome).
function Inv.carried_entries(player)
  player = player or M.player
  local out = {}
  for _, prop in ipairs(CARRIED_PROPS) do
    local cont = Inv.container_prop(player, prop)
    if valid(cont) then
      local _, list = read_container(cont, prop)
      for i = 1, #list do out[#out + 1] = list[i] end
    end
  end
  return out
end

-- total owned of a row across stacks
function Inv.count(player, row)
  local _, list = Inv.list(player or M.player)
  local total = 0
  for _, e in ipairs(list) do
    if e.row == row and e.amount > 0 then total = total + e.amount end
  end
  return total
end

-- v1.118: total owned of a row across ALL player containers (backpack + hotbar + equipment) — "carried".
--   Used by the carried-staff rules (sigil casting / sigil inscription) and the cards-you-own filter: the
--   staff/sigils usually sit on the hotbar, not in the backpack. Hotbar/Equipment containers are
--   BP_ContainerComponent_C too (same Items TArray<STR_ItemData>).
function Inv.carried(player, row)
  player = player or M.player
  if not valid(player) then return 0 end
  local total = 0
  for _, prop in ipairs({ 'InventoryContainer', 'HotbarContainer', 'EquipmentContainer' }) do
    local c = unwrap(idx(player, prop))
    if valid(c) then
      local items = idx(c, 'Items')
      local n = array_len(items)
      for i = 1, n do
        local it = nil
        pcall(function() it = items[i] end)
        if it ~= nil then
          local rn, amt = item_row_amount(it)
          if rn == row and amt > 0 then total = total + amt end
        end
      end
    end
  end
  return total
end

-- build a TArray<STR_Item> (small struct: row handle + amount; the format Give/Remove/Check take)
function Inv.build_items(items)
  local dt = get_dt()
  if dt == nil then return nil, 'DT_Items not found' end
  if type(items) == 'string' then items = { { row = items, amount = 1 } } end
  local arr = {}
  for i, e in ipairs(items) do
    local it = {}
    it[SI.handle] = { DataTable = dt, RowName = FName(e.row) }
    it[SI.amount] = tonumber(e.amount) or 1
    -- v1.135: optional explicit charges / durability (default -1 = let the game fill it) — used to store the
    -- learned-sigil bitmask in the Sigil Codex item's Charges field.
    it[SI.charges] = (e.charges ~= nil) and (tonumber(e.charges) or -1) or -1
    it[SI.durability] = (e.durability ~= nil) and (tonumber(e.durability) or -1.0) or -1.0
    it[SI.decay] = -1.0
    arr[i] = it
  end
  return arr
end

-- ADD: give items through the container's own function (verified v1.66: wood 10 -> 11).
--   items = { { row = 'Component_Wood', amount = 1 }, ... }  (or a single row string for x1)
-- returns ok, note
local function give_cont(cont, items)
  if cont == nil then return false, 'no container' end
  local arr, berr = Inv.build_items(items)
  if arr == nil then return false, berr end
  local fn = cont['Give Item No Servant']
  if fn == nil then return false, 'Give Item No Servant not found on container' end
  local ok, err = pcall(function() fn(cont, arr) end)
  if not ok then return false, 'Give Item No Servant err: ' .. tostring(err) end
  return true, 'ok'
end

function Inv.give(items, player)
  return give_cont(Inv.container(player or M.player), items)
end

-- v1.141: give into a named player container (prop = 'InventoryContainer' / 'HotbarContainer' / 'EquipmentContainer')
function Inv.give_to(prop, items, player)
  return give_cont(Inv.container_prop(player or M.player, prop), items)
end

-- REMOVE: the container's own RemoveRequiredItems(TArray<STR_Item>) (same array shape as give).
-- (v1.66: GreedyRemoveItemAmount on a Lua-indexed element only mutates a copy -> inventory unchanged;
--  it is a struct helper, not the container remover.)
-- returns ok, note
local function take_cont(cont, items)
  if cont == nil then return false, 'no container' end
  local arr, berr = Inv.build_items(items)
  if arr == nil then return false, berr end
  local fn = cont['RemoveRequiredItems']
  if fn == nil then return false, 'RemoveRequiredItems not found on container' end
  -- signature: (RequiredItems array, BabyItem out) -> pass an out table for BabyItem (v1.68)
  local babyOut = {}
  local ok, err = pcall(function() fn(cont, arr, babyOut) end)
  if not ok then return false, 'RemoveRequiredItems err: ' .. tostring(err) end
  return true, 'ok'
end

function Inv.take(items, player)
  return take_cont(Inv.container(player or M.player), items)
end

-- v1.141: take from a named player container
function Inv.take_from(prop, items, player)
  return take_cont(Inv.container_prop(player or M.player, prop), items)
end

-- CHECK: the container's own CheckRequiredItems(TArray<STR_Item>) -> bool (have/need).
-- returns have (bool), note
function Inv.has(items, player)
  player = player or M.player
  local cont = Inv.container(player)
  if cont == nil then return false, 'no container' end
  local arr, berr = Inv.build_items(items)
  if arr == nil then return false, berr end
  local fn = cont['CheckRequiredItems']
  if fn == nil then return false, 'CheckRequiredItems not found on container' end
  local resOut, foundOut = {}, {}
  local ok, err = pcall(function() fn(cont, arr, resOut, foundOut) end)
  if not ok then return false, 'CheckRequiredItems err: ' .. tostring(err) end
  local r = unwrap(idx(resOut, 'Result'))
  return r == true, 'Result=' .. tostring(r)
end

-- CTRL+INSERT outside the grimoire (v1.70 dev key): give a stack of every raw reagent material so the
-- Inscribe recipes can be tested without gathering first. (Inside the book, Ctrl+Insert = Inscribe.)
local DEV_KIT = {
  { row = 'Component_Coal', amount = 5 },
  { row = 'Component_Brimstone', amount = 5 },
  { row = 'Component_RedFlowers', amount = 5 },
  { row = 'Component_Dragonscales', amount = 5 },
  { row = 'Component_BlueFlowers', amount = 5 },
  { row = 'Component_Mushroom', amount = 5 },
  { row = 'Component_Copper', amount = 5 },
}
function Inv.dev_kit(player)
  player = player or M.player
  if not valid(player) then log('inv: no player'); return end
  log('inv: dev kit - giving raw reagent materials x5 one by one ...')
  local parts, okN = {}, 0
  for _, e in ipairs(DEV_KIT) do
    local ok, note = Inv.give({ { row = e.row, amount = e.amount } }, player)
    if ok then okN = okN + 1 end
    log(string.format('inv: kit %s x%d ok=%s (%s) now=%d', e.row, e.amount, tostring(ok), tostring(note), Inv.count(player, e.row)))
    parts[#parts + 1] = e.row:gsub('^Component_', '') .. '=' .. tostring(Inv.count(player, e.row))
  end
  log('inv: dev kit done ' .. tostring(okN) .. '/' .. tostring(#DEV_KIT) .. ' | ' .. table.concat(parts, ' '))
  Host.hint(player, string.format('Dev kit: reagent materials +5 (%d/%d)', okN, #DEV_KIT), 4.0)
end

-- Ctrl+Insert probe: give 1x Component_Wood via Give Item No Servant, verify count, then take 1 back
-- via RemoveRequiredItems and verify the count returns.
function Inv.probe()
  local player = M.player
  if not valid(player) then log('inv: no player'); return end
  local cont = Inv.container(player)
  if cont == nil then log('inv: player.InventoryContainer not found/valid'); return end
  local cname = '?'
  pcall(function() cname = tostring(obj_name(cont:GetClass())) end)
  local n, list = Inv.list(player)
  log('inv: container=' .. tostring(cname) .. ' items n=' .. tostring(n) .. ' parsed=' .. tostring(#list))
  local woodBefore = Inv.count(player, 'Component_Wood')
  log('inv: wood before = ' .. tostring(woodBefore))
  local have0 = Inv.has({ { row = 'Component_Wood', amount = 2 } }, player)
  log('inv: CheckRequiredItems(Wood x2) = ' .. tostring(have0))
  -- native give (TArray<STR_Item>) — proven v1.66
  log('inv: calling Give Item No Servant(Component_Wood x1) ...')
  local okGive, noteGive = Inv.give({ { row = 'Component_Wood', amount = 1 } }, player)
  log('inv: give ok=' .. tostring(okGive) .. ' (' .. tostring(noteGive) .. ')')
  local n2 = Inv.list(player)
  local woodAfter = Inv.count(player, 'Component_Wood')
  log('inv: after give: n=' .. tostring(n2) .. ' wood=' .. tostring(woodAfter) .. ' delta=' .. tostring(woodAfter - woodBefore))
  -- native remove (TArray<STR_Item>) — new in v1.67
  log('inv: calling RemoveRequiredItems(Component_Wood x1) ...')
  local okTake, noteTake = Inv.take({ { row = 'Component_Wood', amount = 1 } }, player)
  log('inv: take ok=' .. tostring(okTake) .. ' (' .. tostring(noteTake) .. ')')
  local n3 = Inv.list(player)
  local woodEnd = Inv.count(player, 'Component_Wood')
  log('inv: after take: n=' .. tostring(n3) .. ' wood=' .. tostring(woodEnd) .. ' delta=' .. tostring(woodEnd - woodBefore))
  -- on-screen confirmation (floating text above the character, 8 s — v1.69)
  local pass = (okGive == true) and (woodEnd == woodBefore)
  Host.hint(player, string.format('Inv probe %s: wood %d->%d->%d', pass and 'OK' or 'FAIL', woodBefore, woodAfter, woodEnd), 8.0)
end

return Inv

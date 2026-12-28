-- ===========================================================================
-- MODULE: Events — tiny publish/subscribe bus (quests / progression / UI subscribe here later)
--   Events.on(name, fn) / Events.emit(name, ...) — handlers are pcall-isolated.
--   Events emitted today: 'cast' {spellId, row, hand}, 'hit' {target}, 'cleanup' (ballName, why)
-- ===========================================================================
local Events = { handlers = {} }
function Events.on(name, fn)
  Events.handlers[name] = Events.handlers[name] or {}
  table.insert(Events.handlers[name], fn)
  return fn
end
function Events.emit(name, ...)
  local list = Events.handlers[name]
  if not list then return end
  for i = 1, #list do
    local ok, err = pcall(list[i], ...)
    if not ok then print(WI.TAG .. 'event ' .. tostring(name) .. ' handler error: ' .. tostring(err) .. '\n') end
  end
end

return Events

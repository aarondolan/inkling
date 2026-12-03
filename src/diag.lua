-- DIAGNOSTIC BUILD ONLY (bundle.py --diag appends this): writes diag.txt in the app's folder
-- (SD: XTApps/inkling/files/diag.txt): startup steps, draw counts of the first frames, errors,
-- link steps. No notification text is logged.
local __lines, __t0, __frames = {}, nil, 0
local function __now()
  local ok, t = pcall(function() return ctx.clock:millis() end)
  if ok and tonumber(t) then __t0 = __t0 or t; return t - __t0 end
  return -1
end
local function __mem()
  local ok, info = pcall(function() return ctx.perf:info() end)
  if not ok or type(info) ~= 'table' then return '' end
  local out = {}
  for k, v in pairs(info) do if type(v) ~= 'table' and type(v) ~= 'function' then out[#out + 1] = tostring(k) .. '=' .. tostring(v) end end
  table.sort(out)
  return ' [' .. table.concat(out, ' ') .. ']'
end
function __diag(s)
  __lines[#__lines + 1] = string.format('%6d %s', __now(), tostring(s))
  if #__lines > 300 then table.remove(__lines, 1) end
  pcall(function() ctx.storage:write('diag.txt', table.concat(__lines, '\n') .. '\n') end)
end
local __on_load, __on_draw, __on_input, __on_leave = on_load, on_draw, on_input, on_leave
function on_load(c)
  ctx = c
  __diag('on_load start' .. __mem())
  local ok, err = pcall(__on_load, c)
  __diag('on_load end ok=' .. tostring(ok) .. (ok and '' or (' err=' .. tostring(err))) .. __mem())
end
function on_draw(c, g)
  __frames = __frames + 1
  local log_it = __frames <= 6 or __frames % 50 == 0
  local n, kinds = 0, {}
  local proxy = setmetatable({}, { __index = function(_, k)
    local f = g[k]
    if type(f) ~= 'function' then return f end
    return function(_, ...)
      n = n + 1; kinds[k] = (kinds[k] or 0) + 1
      return f(g, ...)
    end
  end })
  if log_it then __diag('draw ' .. __frames .. ' start') end
  local ok, err = pcall(__on_draw, c, proxy)
  if log_it or not ok then
    local ks = {}
    for k, v in pairs(kinds) do ks[#ks + 1] = k .. '=' .. v end
    table.sort(ks)
    __diag('draw ' .. __frames .. ' end ok=' .. tostring(ok) .. ' cmds=' .. n .. ' (' .. table.concat(ks, ' ') .. ')' ..
           (ok and '' or (' err=' .. tostring(err))) .. __mem())
  end
end
function on_input(c, ev)
  __diag('input ' .. tostring(ev.type) .. ' ' .. tostring(ev.key or ev.gesture or '') .. ' ' .. tostring(ev.phase or ''))
  local ok, err = pcall(__on_input, c, ev)
  if not ok then __diag('input err=' .. tostring(err)) end
end
function on_leave(...)
  __diag('on_leave')
  if __on_leave then pcall(__on_leave, ...) end
end

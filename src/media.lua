-- Inkling: what's playing on the iPhone (Apple Media Service, AMS). Parsing and state only, no
-- Bluetooth and no drawing, so tests/test_media.py can run it offline.
--
-- AMS (Apple's spec): the iPhone is the media source. Write [entity, attr...] to Entity Update to
-- register; it then notifies [entity, attr, flags, value...] whenever a value changes (flags bit 0
-- = value truncated to fit the packet). Write one command byte to Remote Command; it notifies the
-- list of commands the current app supports.

local M = {}

M.SERVICE = '89d3502b-0f36-433a-8ef4-c502ad55f8dc'
M.RC = '9b3c81d8-57b1-4a8a-b8df-0e56f7ca51c2'      -- Remote Command (write, notify)
M.EU = '2f7cabce-808d-411f-9a0c-bb92ba96c102'      -- Entity Update (write with response, notify)

local PLAYER, TRACK = 0, 2
M.REG_PLAYER = string.char(PLAYER, 0, 1, 2)        -- name, playback info, volume
M.REG_TRACK = string.char(TRACK, 0, 1, 2, 3)       -- artist, album, title, duration

M.CMD = { play = 0, pause = 1, toggle = 2, next = 3, prev = 4, vol_up = 5, vol_down = 6,
          skip_fwd = 9, skip_back = 10 }

function M.new()
  return { available = nil, why = nil, supported = nil,
           player = nil, artist = nil, album = nil, title = nil, duration = nil,
           playing = false, rate = 0, elapsed = 0, at = 0, volume = nil }
end

local function bytes(data)
  if type(data) == 'string' then return data end
  local parts = {}
  if type(data) == 'table' then for i = 1, #data do parts[i] = string.char(data[i] or 0) end end
  return table.concat(parts)
end
M.bytes = bytes

-- one Entity Update notification -> { entity, attr, truncated, value } or nil
function M.parse_eu(data)
  local s = bytes(data)
  if #s < 3 then return nil end
  local e, a, f = s:byte(1, 3)
  if e > 2 or a > 3 then return nil end
  return { entity = e, attr = a, truncated = (f & 1) == 1, value = s:sub(4) }
end

-- the Remote Command notification: the commands the app on the phone accepts right now
function M.parse_rc(data)
  local out = {}
  local s = bytes(data)
  for i = 1, #s do out[s:byte(i)] = true end
  return out
end

-- apply an update; now = seconds (a float is fine) on the reader's clock
function M.apply(st, u, now)
  if not u then return false end
  local v = u.value
  if u.truncated and v ~= '' then
    while #v > 0 and not utf8.len(v) do v = v:sub(1, -2) end   -- don't end inside a letter
    v = v .. '…'
  end
  if u.entity == PLAYER then
    if u.attr == 0 then st.player = v ~= '' and v or nil
    elseif u.attr == 1 then
      -- "state,rate,elapsed": state 0 paused, 1 playing, 2 rewinding, 3 fast-forwarding
      local ps, rate, el = v:match('^(%d+),([%d%.%-]*),([%d%.%-]*)')
      if ps then
        st.playing = ps ~= '0'
        st.rate = tonumber(rate) or (st.playing and 1 or 0)
        st.elapsed = tonumber(el) or 0
        st.at = now or 0
      end
    elseif u.attr == 2 then st.volume = tonumber(v)
    end
  elseif u.entity == TRACK then
    if u.attr == 0 then st.artist = v ~= '' and v or nil
    elseif u.attr == 1 then st.album = v ~= '' and v or nil
    elseif u.attr == 2 then st.title = v ~= '' and v or nil
    elseif u.attr == 3 then st.duration = tonumber(v)
    end
  end
  return true
end

-- seconds into the track now: the phone reports elapsed at a moment; it moves at `rate` since then
function M.elapsed(st, now)
  local e = st.elapsed or 0
  if st.playing then e = e + (st.rate or 1) * math.max(0, (now or 0) - (st.at or 0)) end
  if st.duration and st.duration > 0 then e = math.min(e, st.duration) end
  return math.max(0, e)
end

function M.progress(st, now)
  if not st.duration or st.duration <= 0 then return 0 end
  return M.elapsed(st, now) / st.duration
end

function M.has_track(st) return st.title ~= nil or st.artist ~= nil end

-- may the reader send this command? (if the phone hasn't said, assume yes)
function M.can(st, name)
  local id = M.CMD[name]
  if id == nil then return false end
  return st.supported == nil or st.supported[id] == true
end

function M.mmss(sec)
  sec = math.floor(sec or 0)
  return string.format('%d:%02d', sec // 60, sec % 60)
end

-- the home screen's bottom line while music is known
function M.summary(st)
  if not M.has_track(st) then return nil end
  return (st.playing and 'Playing: ' or 'Paused: ') .. (st.title or st.artist)
end

return M

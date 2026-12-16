local ADDON, A = ...

-- Community prices: price history that many players' scans made, put together by the price site and saved as a file the game loads
-- (AuctionatorToGo/Community.lua, which the site writes and the player drops over the empty one that ships). The format is
-- docs/community-file.md; this is the only file that reads the price part of it.
--
-- DISPLAY ONLY. These prices are other people's, so they must never be saved into this addon's own saved file (ATG_DB) and from
-- there be sent back to the site as if this player had seen them. So this module is NOT one of Adapter's SOURCES, which the
-- saved-file copy (Core/Export.lua), the long-term history (Tracker/History.lua) and the scan counts all read through
-- Adapter.Keys and Adapter.GetSeries. Only Adapter.DisplayKeys and Adapter.DisplaySeries add it, and only what is shown asks those.
-- This file never touches ATG_DB: tests/test_community_display.lua reads its source to prove it and walks the saved data to prove
-- no community price got there.
--
-- A market's prices are two long strings, so the game's limit on constants per file is not spent on prices: `index` (one fixed-width
-- record per series, sorted, found by binary search) and `data` (the series one after the other, each a run of varints). A series
-- is decoded only when it is asked for, so loading the file costs the game its parse and the memory of the strings, and the
-- addon nothing more. A file of a format this addon does not know, a market this player is not on, or a damaged block is ignored.
local Community = {}
A.Community = Community
Community.FORMAT = 1
Community.name = "community"
Community.errors = 0            -- series that could not be read in this session, and the last reason (for /atg debug)
Community.lastError = nil

local byte, floor = string.byte, math.floor

-- The cost of loading the file, as the game itself saw it: the clock and memory when Core/Init.lua ran, against now (this file loads
-- right after the file the player drops in, so almost all of the difference is the game reading it). The memory is the Lua counter
-- right after the load, before the game collects what the parse left behind, so it is the high-water mark and not what stays.
do
  local start = A.loadClock
  local now = A.env.debugprofilestop and A.env.debugprofilestop()
  if start and start.ms and now then Community.loadMs = now - start.ms end
  if start and start.kb and collectgarbage then Community.loadKB = collectgarbage("count") - start.kb end
end

-- 64 symbols. A fixed-width number is big-endian base 64; a varint is little-endian groups of 5 bits, one symbol each, where
-- symbols 0-31 end the number and 32-63 mean more follows.
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_"
local VAL = {}
for i = 1, 64 do VAL[byte(DIGITS, i)] = i - 1 end

local REC, KEY_DIGITS = 13, 8         -- characters of an index record; of its key number (the rest is the offset into `data`)
local ID_STEP, CLASS_STEP = 262144, 65536   -- key number = id * ID_STEP + class * CLASS_STEP + sub (class 0 plain, 1 "g:", 2 "gr:")
local MAX_ID, MAX_SUB = 2 ^ 30, CLASS_STEP

local function bad(what) error("community file: " .. what, 0) end

local function fixed(s, pos, n)
  local v = 0
  for p = pos, pos + n - 1 do
    local d = VAL[byte(s, p) or -1]
    if not d then bad("not a digit at " .. p) end
    v = v * 64 + d
  end
  return v
end

local function var(s, pos)
  local acc, mult = 0, 1
  for _ = 1, 11 do
    local d = VAL[byte(s, pos) or -1]
    if not d then bad("not a digit at " .. pos) end
    pos = pos + 1
    if d < 32 then return acc + d * mult, pos end
    acc = acc + (d - 32) * mult
    mult = mult * 32
  end
  bad("a number that does not end")
end

local function unzig(z)
  if z % 2 == 0 then return floor(z / 2) end
  return -floor((z + 1) / 2)
end

local function unescape(s)
  return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

-- ---------------------------------------------------------------------------
-- One market's block
-- ---------------------------------------------------------------------------
local opened = setmetatable({}, { __mode = "k" })     -- [block] = its handle, or false when it is not a usable block

local function whole(n) return type(n) == "number" and n == floor(n) and n >= 0 end

-- A handle for a block that looks like one: the right kinds of values and an index of the size its count says. Nothing is decoded.
local function open(block)
  if type(block) ~= "table" then return nil end
  local h = opened[block]
  if h ~= nil then return h or nil end
  local index, data, suffixes = block.index, block.data, block.suffixes
  if whole(block.count) and whole(block.base) and type(index) == "string" and type(data) == "string"
    and (suffixes == nil or type(suffixes) == "string") and #index == block.count * REC then
    h = { block = block, count = block.count, index = index, data = data, base = block.base }
  else
    h = false
  end
  opened[block] = h
  return h or nil
end

-- The suffix names of the "gr:" keys, in the order the keys count them from 0.
local function suffixes(h)
  if h.names then return h.names, h.byName end
  local names, byName = {}, {}
  local text = h.block.suffixes or ""
  if text ~= "" then
    for part in (text .. "\n"):gmatch("([^\n]*)\n") do
      local name = unescape(part)
      names[#names + 1] = name
      if byName[name] == nil then byName[name] = #names - 1 end
    end
  end
  h.names, h.byName = names, byName
  return names, byName
end

local function canonical(text)
  local n = tonumber(text)
  return n and n < MAX_ID and tostring(n) == text and n or nil
end

-- The key number a key is filed under, or nil for anything this file cannot hold.
local function numberOf(h, key)
  if type(key) ~= "string" then return nil end
  local id = key:match("^(%d+)$")
  if id then
    id = canonical(id)
    return id and id >= 1 and id * ID_STEP or nil
  end
  local gid, ilvl = key:match("^g:(%d+):(%d+)$")
  if gid then
    gid, ilvl = canonical(gid), canonical(ilvl)
    return gid and ilvl and gid >= 1 and ilvl < MAX_SUB and gid * ID_STEP + CLASS_STEP + ilvl or nil
  end
  local rid, suffix = key:match("^gr:(%d+):(.+)$")
  if rid then
    rid = canonical(rid)
    local at = select(2, suffixes(h))[suffix]
    return rid and at and rid >= 1 and rid * ID_STEP + 2 * CLASS_STEP + at or nil
  end
  return nil
end

local function keyOf(h, num)
  local id = floor(num / ID_STEP)
  local rest = num - id * ID_STEP
  local class = floor(rest / CLASS_STEP)
  local sub = rest - class * CLASS_STEP
  if id < 1 then return nil end
  if class == 0 and sub == 0 then return tostring(id) end
  if class == 1 then return "g:" .. id .. ":" .. sub end
  if class == 2 then
    local name = suffixes(h)[sub + 1]
    if name then return "gr:" .. id .. ":" .. name end
  end
  return nil
end

local function find(h, num)
  local lo, hi = 0, h.count - 1
  while lo <= hi do
    local mid = floor((lo + hi) / 2)
    local v = fixed(h.index, mid * REC + 1, KEY_DIGITS)
    if v == num then return mid end
    if v < num then lo = mid + 1 else hi = mid - 1 end
  end
  return nil
end

local function offsetOf(h, i) return fixed(h.index, i * REC + KEY_DIGITS + 1, REC - KEY_DIGITS) end

-- The series at record `i`: { key, last, lastDay, days = { {day, low, high, qty} ... } }, days ascending, qty nil where the file has none.
local function decode(h, i, key)
  local from = offsetOf(h, i) + 1
  local to = (i + 1 < h.count and offsetOf(h, i + 1) or #h.data) + 1
  if from >= to or to > #h.data + 1 then bad("a series outside the data") end
  local s = h.data
  local first, lastCode, lastBack
  first, from = var(s, from)
  lastCode, from = var(s, from)
  if lastCode ~= 0 then lastBack, from = var(s, from) end
  local days, day, low, code = {}, h.base + first, 0, 0
  while from < to do
    local g, z, extra, q
    g, from = var(s, from)
    local flag = g % 2
    if #days > 0 then day = day + 1 + floor((g - flag) / 2) end
    z, from = var(s, from)
    low = low + unzig(z)
    local high = low
    if flag == 1 then
      extra, from = var(s, from)
      high = low + extra
    end
    q, from = var(s, from)
    code = code + unzig(q)
    if low < 0 or code < 0 then bad("a price or quantity below zero") end
    days[#days + 1] = { day = day, low = low, high = high, qty = code > 0 and code - 1 or nil }
  end
  if from ~= to then bad("a series that overruns its place") end
  local newest = days[#days]
  local last, lastDay
  if lastCode ~= 0 then
    last = newest.low + unzig(lastCode - 1)
    lastDay = newest.day - unzig(lastBack)
  else
    lastDay = newest.day
  end
  return { key = key, last = last, lastDay = lastDay, days = days }
end

local function failed(err)
  Community.errors = Community.errors + 1
  Community.lastError = tostring(err)
end

-- The series for `key` in `block`, or nil: not there, or damaged (counted; never raised).
function Community.SeriesIn(block, key)
  local h = open(block)
  if not h or h.count == 0 then return nil end
  local ok, result = pcall(function()
    local num = numberOf(h, key)
    local i = num and find(h, num)
    return i and decode(h, i, key) or nil
  end)
  if not ok then
    failed(result)
    return nil
  end
  return result
end

-- Every key the block holds, in no promised order.
function Community.KeysIn(block)
  local out = {}
  local h = open(block)
  if not h then return out end
  local ok, err = pcall(function()
    for i = 0, h.count - 1 do
      local key = keyOf(h, fixed(h.index, i * REC + 1, KEY_DIGITS))
      if key then out[#out + 1] = key end
    end
  end)
  if not ok then
    failed(err)
    return {}
  end
  return out
end

-- ---------------------------------------------------------------------------
-- The file and the market that is on
-- ---------------------------------------------------------------------------
-- The file's table, or nil and why: "none" (no file), "format" (one this addon does not read).
local function file()
  local d = A.CommunityData
  if type(d) ~= "table" then return nil, "none" end
  if d.format ~= Community.FORMAT then return nil, "format" end
  return d
end

-- The block of the market this character is on, or nil.
local function current()
  local d = file()
  if not d or type(d.markets) ~= "table" then return nil end
  local name = A.Adapter and A.Adapter.SettledRealm and A.Adapter.SettledRealm()
  return name and d.markets[name] or nil, name
end

local keysOf = setmetatable({}, { __mode = "k" })

function Community.Keys()
  local block = current()
  if not open(block) then return {} end
  local list = keysOf[block]
  if not list then
    list = Community.KeysIn(block)
    keysOf[block] = list
  end
  return list
end

function Community.Series(key)
  local block = current()
  return block and Community.SeriesIn(block, key) or nil
end

-- When the file was made (unix seconds), while it has prices for this market; nil otherwise. It is not a scan of this player's, so
-- Adapter.LastScan does not count it: it is only how Adapter.DisplaySeries tells which of two prices on one day is newer.
function Community.LastScan()
  if not open((current())) then return nil end
  local at = tonumber(file().generated)
  return at and at > 0 and at or nil
end

-- What is known of the file, for the debug report and the window: state is "none" (nothing but the empty file that ships),
-- "format" (a version this addon cannot read), "other" (it holds other markets only), "damaged" or "ready".
function Community.Info()
  local d, why = file()
  local info = { state = "none", markets = {}, generated = d and tonumber(d.generated) or nil }
  if not d then
    if why == "format" then
      info.state = "format"
      info.format = A.CommunityData.format
    end
    return info
  end
  for name in pairs(type(d.markets) == "table" and d.markets or {}) do info.markets[#info.markets + 1] = name end
  table.sort(info.markets)
  if #info.markets == 0 then return info end
  local block, name = current()
  info.market = name
  if not block then
    info.state = "other"
    return info
  end
  local h = open(block)
  if not h then
    info.state = "damaged"
    return info
  end
  info.state, info.count = "ready", h.count
  info.size = #h.index + #h.data + #(h.block.suffixes or "")
  info.first, info.last = tonumber(block.first), tonumber(block.last)
  return info
end

local function kb(n) return string.format("%.1f", n / 1024) end

-- One line for /atg debug.
function Community.DebugLine()
  local info = Community.Info()
  local made = info.generated and info.generated > 0 and A.Format and A.Format.DateTime(info.generated) or nil
  local errors = Community.errors > 0 and (", " .. Community.errors .. " series could not be read: " .. tostring(Community.lastError)) or ""
  if info.state == "format" then
    return "Community prices: the file is format " .. tostring(info.format) .. ", which this version cannot read (update the addon)"
  elseif info.state == "none" then
    return "Community prices: no file loaded (the empty one that ships)" .. errors
  elseif info.state == "other" then
    return "Community prices: the file has " .. table.concat(info.markets, ", ") .. ", not " .. tostring(info.market or "this market") .. errors
  elseif info.state == "damaged" then
    return "Community prices: the block for " .. tostring(info.market) .. " is damaged and is not used" .. errors
  end
  local cost = Community.loadMs and string.format(", loaded in %.0f ms, memory up %.1f MB", Community.loadMs, (Community.loadKB or 0) / 1024) or ""
  return string.format("Community prices: %d items for %s, file made %s, %s KB%s%s (display only, never saved)", info.count,
    tostring(info.market), made or "at an unknown time", kb(info.size), cost, errors)
end

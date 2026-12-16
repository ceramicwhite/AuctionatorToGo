-- Writes a SYNTHETIC community price file (docs/community-file.md) of about the size you ask for, so the size the game handles can be
-- tried: drop the output over AuctionatorToGo/Community.lua in the game's AddOns folder, log in, and /atg debug says how long
-- the file took to load and how much memory it holds (the numbers the game gives, which no stand-in can). The prices are made up
-- (random walks shaped like the site's measurements: a low that changes on ~88% of days, high = low on ~48%, mostly consecutive
-- days, a quantity that changes on ~80%). Never ship its output.
--
--   lua scripts/make-community-file.lua <out.lua> [--mb 4] [--days 14] [--market "PvP Horde"] [--seed 1] [--measure]
--
-- --measure also times, in plain Lua on this machine, the parse of the file, the index, and the decode of series.
local here = (arg[0]:match("^(.*)/[^/]*$")) or "."
local Enc = dofile(here .. "/community_encode.lua")

local out, mb, days, market, seed, measure = nil, 4, 14, "PvP Horde", 1, false
local i = 1
while i <= #arg do
  local a = arg[i]
  if a == "--mb" then mb = tonumber(arg[i + 1]); i = i + 1
  elseif a == "--days" then days = tonumber(arg[i + 1]); i = i + 1
  elseif a == "--market" then market = arg[i + 1]; i = i + 1
  elseif a == "--seed" then seed = tonumber(arg[i + 1]); i = i + 1
  elseif a == "--measure" then measure = true
  elseif not out then out = a
  else io.stderr:write("make-community-file: unknown argument " .. a .. "\n"); os.exit(1) end
  i = i + 1
end
if not out then io.stderr:write("usage: lua scripts/make-community-file.lua <out.lua> [--mb N] [--days N] [--market NAME] [--seed N] [--measure]\n"); os.exit(1) end

math.randomseed(seed)
local random = math.random
local NOW = 1798000000
local TODAY = math.floor((NOW - 1577836800) / 86400)
local SUFFIXES = {}
for n = 1, 140 do SUFFIXES[n] = "of the " .. string.char(65 + n % 26) .. string.char(97 + (n * 7) % 26) .. "elk " .. n end

local function walk(first)
  local rows, day = {}, TODAY - days + 1
  local low = math.floor(math.exp(random() * 12)) + 5
  local qty = random(1, 200)
  for _ = 1, days do
    if random() < 0.97 then
      if random() < 0.88 then low = math.max(1, low + math.floor((random() - 0.5) * low * 0.12) + random(-3, 3)) end
      local high = random() < 0.48 and low or low + random(1, math.max(2, math.floor(low * 0.2)))
      if random() < 0.8 then qty = math.max(0, qty + random(-20, 20)) end
      rows[#rows + 1] = { day = day, low = low, high = high, qty = random() < 0.08 and nil or qty }
    end
    day = day + 1
  end
  if #rows == 0 then rows[1] = { day = TODAY, low = low, high = low, qty = qty } end
  return rows
end

-- Series until the encoded size reaches the goal: one market's index + data is about 13 + 8 + 6 * rows characters a series.
local list, seen, bytes, goal = {}, {}, 0, mb * 1024 * 1024
local id = 1000
while bytes < goal do
  id = id + random(1, 40)
  local keys = { tostring(id) }
  if random() < 0.7 then
    for _ = 1, random(1, 14) do keys[#keys + 1] = "gr:" .. id .. ":" .. SUFFIXES[random(1, #SUFFIXES)] end
  end
  if random() < 0.15 then keys[#keys + 1] = "g:" .. id .. ":" .. random(60, 300) end
  for _, key in ipairs(keys) do
    if not seen[key] then
      seen[key] = true
      local rows = walk()
      list[#list + 1] = { key = key, last = rows[#rows].low + random(-2, 2) > 0 and rows[#rows].low or nil, days = rows }
      bytes = bytes + 13 + 8 + #rows * 6
    end
  end
end

local block = Enc.market(list)
local text = Enc.file({ generated = NOW, today = TODAY, markets = { [market] = block } })
local f = assert(io.open(out, "w"))
f:write(text)
f:close()
print(string.format("wrote %s: %d series, %d days each at most, %.2f MB (index %.2f MB, data %.2f MB)", out, block.count, days,
  #text / 1048576, #block.index / 1048576, #block.data / 1048576))

if measure then
  local function clock() return os.clock() * 1000 end
  collectgarbage(); collectgarbage()
  local kb0, t0 = collectgarbage("count"), clock()
  local chunk = assert(loadfile(out))
  local t1 = clock()
  local A = {}
  chunk("AuctionatorToGo", A)
  local t2 = clock()
  collectgarbage(); collectgarbage()
  local kb1 = collectgarbage("count")
  print(string.format("parse the file: %.0f ms, run it: %.0f ms, memory kept: %.2f MB (file %.2f MB)", t1 - t0, t2 - t1, (kb1 - kb0) / 1024,
    #text / 1048576))
  local C = (function()
    local TA = { env = {} }
    local ok = loadfile(here .. "/../AuctionatorToGo/Data/Community.lua")
    ok("AuctionatorToGo", TA)
    return TA.Community
  end)()
  local d = A.CommunityData.markets[market]
  local t3 = clock()
  local keys = C.KeysIn(d)
  local t4 = clock()
  print(string.format("list all %d keys: %.0f ms", #keys, t4 - t3))
  local n = 5000
  local t5 = clock()
  local rows = 0
  for _ = 1, n do
    local s = C.SeriesIn(d, keys[random(1, #keys)])
    rows = rows + #s.days
  end
  local t6 = clock()
  print(string.format("decode %d random series (%d rows): %.0f ms, %.1f us a series", n, rows, t6 - t5, (t6 - t5) * 1000 / n))
  local t7 = clock()
  local total = 0
  for _, key in ipairs(keys) do total = total + #C.SeriesIn(d, key).days end
  local t8 = clock()
  print(string.format("decode every series (%d rows): %.0f ms", total, t8 - t7))
end

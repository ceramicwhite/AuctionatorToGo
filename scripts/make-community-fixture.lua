-- Writes the small example pair that scripts/check-community.lua is tested with: `example.lua` (a community price file) and
-- `example.json` (its sidecar), made from the reference encoder, so the checker has something to agree with before the site's own sample
-- files exist. The site writes the same two files from its database with ITS encoder; if they differ on a byte, the checker says where.
--
--   lua scripts/make-community-fixture.lua tests/fixtures/community
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "scripts"
local Enc = dofile(here .. "/community_encode.lua")
local Check = dofile(here .. "/check-community.lua")
local json = Check.json

local dir = arg and arg[1] or error("usage: lua scripts/make-community-fixture.lua <directory>")
local NOW = 1800000000

-- ---------------------------------------------------------------------------
-- Prices: the three series of the worked example in docs/community-file.md, and a few that bend the rules
-- ---------------------------------------------------------------------------
local horde = {
  { key = "19019", last = 95, days = { { day = 2181, low = 100, high = 100, qty = 5 }, { day = 2182, low = 90, high = 120 } } },
  { key = "g:19019:60", last = 5200000, days = { { day = 2182, low = 5200000, high = 5200000, qty = 0 } } },
  { key = "gr:15001:of the Eagle", days = { { day = 2180, low = 900, high = 900, qty = 3 }, { day = 2182, low = 950, high = 1000, qty = 3 } } },
  -- the last price comes from a day after the newest row, and a quantity goes 0 -> none -> 0
  { key = "2589", last = 40, lastDay = 2185, days = { { day = 2180, low = 30, high = 31, qty = 0 }, { day = 2181, low = 30, high = 30 },
    { day = 2184, low = 33, high = 90, qty = 0 } } },
  -- a price over a million gold in copper, and a name no escape may be left out of
  { key = "gr:15002:of % ] the\nEagle", last = 1500000000000, days = { { day = 2183, low = 1500000000000, high = 1500000000000, qty = 1 } } },
}
local alliance = { { key = "6948", last = 1, days = { { day = 2182, low = 1, high = 1, qty = 9 } } } }

-- ---------------------------------------------------------------------------
-- The player's own data (for one market), in the shape the addon keeps it in
-- ---------------------------------------------------------------------------
local bundle = {
  ledger = { entries = {
    { id = 7, kind = "sold", time = NOW - 5000, itemID = 2589, itemName = "Linen Cloth", qty = 20, total = 8000, unit = 400, fee = 400,
      char = "Tom", surname = "Lee", party = "Ann", source = "mail", confirmed = true, mailTime = NOW - 5100, mailSig = "sold|2589|20|8000|Ann" },
    { id = 8, kind = "posted", time = NOW - 4000, itemID = 19019, itemName = "Thunderfury\tBlessed Blade", qty = 1, total = 5200000, deposit = 30,
      char = "Tom", surname = "Lee", source = "ah", approx = true, postKey = "k8" },
  } },
  chars = { ["Tom-Lee"] = { key = "Tom-Lee", name = "Tom", surname = "Lee", class = "MAGE", faction = "Horde", lastSeen = NOW - 100,
    loc = { bags = { [2589] = 40, [6948] = 1 }, bank = {} }, stamps = { bags = NOW - 120, bank = NOW - 900 } } },
  guilds = { ["Guild-1"] = { name = "The Crew", tabs = { [1] = { [2589] = 200 } }, stamps = { [1] = NOW - 60 } } },
  warband = { items = { [6948] = 3 }, stamp = NOW - 70 },
  history = { watched = { [2589] = { price = 35, day = 2184, time = NOW - 3 } } },
  discovery = { first = { [2589] = 2100, [6948] = 2150 }, floor = 2050 },
  alerts = { [2589] = { below = 20, above = 90, hit = "below" }, [19019] = { above = 6000000 } },
}

-- ---------------------------------------------------------------------------
-- The two files
-- ---------------------------------------------------------------------------
local function fileSpec()
  return {
    generated = NOW,
    markets = { ["PvP Horde"] = Enc.market(horde), ["PvE Alliance"] = Enc.market(alliance) },
    personal = { ["PvP Horde"] = Enc.personal(bundle) },
  }
end

local function rows(series)
  local out = {}
  for _, d in ipairs(series.days) do out[#out + 1] = { d.day, d.low, d.high, d.qty == nil and json.null or d.qty } end
  return out
end

local function marketSide(list)
  local out = { count = #list, series = {}, absent = { "19020", "gr:15001:of the Bear" } }
  for _, s in ipairs(list) do
    out.series[s.key] = { last = s.last == nil and json.null or s.last, lastDay = s.lastDay or s.days[#s.days].day, days = rows(s) }
  end
  return out
end

local function sidecar()
  return { format = 1, generated = NOW, markets = { ["PvP Horde"] = marketSide(horde), ["PvE Alliance"] = marketSide(alliance) },
    personal = { ["PvP Horde"] = Check.canonical(bundle) } }
end

-- A stable JSON text: object keys sorted, two-space indent, numbers without exponents.
local function encode(v, indent)
  indent = indent or ""
  if v == json.null then return "null" end
  local t = type(v)
  if t == "number" then return string.format("%.0f", v) end
  if t == "boolean" then return tostring(v) end
  if t == "string" then
    return '"' .. v:gsub('[%c"\\]', function(c)
      local named = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\t"] = "\\t", ["\r"] = "\\r" }
      return named[c] or string.format("\\u%04x", c:byte())
    end) .. '"'
  end
  local inner, parts = indent .. "  ", {}
  if v[1] ~= nil or next(v) == nil then
    local flat, n = true, 0
    for k in pairs(v) do n = math.max(n, k) end                         -- a row may have holes: a missing price is null
    for i = 1, n do
      local x = v[i]
      if type(x) == "table" and x ~= json.null then flat = false end
      parts[i] = x == nil and "null" or encode(x, inner)
    end
    if flat then return "[" .. table.concat(parts, ", ") .. "]" end
    return "[\n" .. inner .. table.concat(parts, ",\n" .. inner) .. "\n" .. indent .. "]"
  end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do parts[#parts + 1] = encode(k) .. ": " .. encode(v[k], inner) end
  return "{\n" .. inner .. table.concat(parts, ",\n" .. inner) .. "\n" .. indent .. "}"
end

local function write(name, text)
  local f = assert(io.open(dir .. "/" .. name, "wb"))
  f:write(text, "\n")
  f:close()
end

os.execute('mkdir -p "' .. dir .. '"')
write("example.lua", Enc.file(fileSpec()))
write("example.json", encode(sidecar()))
print("wrote " .. dir .. "/example.lua and example.json")

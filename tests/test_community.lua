local H = require("harness")
local test = H.test

-- The community price file, read by Data/Community.lua (docs/community-file.md). Pure decoding is tested here against the
-- reference encoder (scripts/community_encode.lua) and a hand-checked example; how the prices are shown, and that they never reach
-- the saved file, is tests/test_community_display.lua. Checked against plain Lua only: the game has not loaded one of these files.

local Enc = dofile(H.root .. "/scripts/community_encode.lua")

local function load()
  local A = H.newA({ "Core/Init.lua", "Data/Community.lua" }, {})
  return A
end

-- The example in docs/community-file.md, character by character.
local TINY = {
  count = 3, base = 2180, first = 2180, last = 2182,
  suffixes = "of the Eagle",
  index = "003Gpw0000000004Fb0000000d004Fbg0Y0000o",
  data = "000EU183A3O101b00E6c1jub2100wEIZ92",
}

local function tinyExpected()
  return {
    ["19019"] = { key = "19019", last = 95, days = { { day = 2181, low = 100, high = 100, qty = 5 }, { day = 2182, low = 90, high = 120 } } },
    ["g:19019:60"] = { key = "g:19019:60", last = 5200000, days = { { day = 2182, low = 5200000, high = 5200000, qty = 0 } } },
    ["gr:15001:of the Eagle"] = { key = "gr:15001:of the Eagle", days = { { day = 2180, low = 900, high = 900, qty = 3 },
      { day = 2182, low = 950, high = 1000, qty = 3 } } },
  }
end

test("the worked example in the contract decodes to the values the contract gives", function()
  local C = load().Community
  H.truthy(C, "the module is loaded")
  for key, want in pairs(tinyExpected()) do
    local got = C.SeriesIn(TINY, key)
    H.truthy(got, key .. " is found")
    H.eq(got.key, want.key)
    H.eq(got.last, want.last, key .. " last price")
    H.eq(#got.days, #want.days, key .. " days")
    for i, d in ipairs(want.days) do
      H.eq(got.days[i].day, d.day, key .. " day " .. i)
      H.eq(got.days[i].low, d.low, key .. " low " .. i)
      H.eq(got.days[i].high, d.high, key .. " high " .. i)
      H.eq(got.days[i].qty, d.qty, key .. " qty " .. i)
    end
  end
  local keys = C.KeysIn(TINY)
  table.sort(keys)
  H.eq(keys, { "19019", "g:19019:60", "gr:15001:of the Eagle" })
  H.falsy(C.SeriesIn(TINY, "19020"), "a key that is not in the file")
  H.falsy(C.SeriesIn(TINY, "gr:15001:of the Bear"), "a suffix that is not in the file")
end)

test("a quantity of zero and no quantity stay different", function()
  local C = load().Community
  local m = Enc.market({ { key = "5", days = { { day = 10, low = 1, high = 1, qty = 0 }, { day = 11, low = 1, high = 1 },
    { day = 12, low = 1, high = 1, qty = 0 } } } })
  local s = C.SeriesIn(m, "5")
  H.eq(s.days[1].qty, 0)
  H.eq(s.days[2].qty, nil)
  H.eq(s.days[3].qty, 0)
end)

test("every value comes back exactly: big prices, falls, gaps, high above low, a last price on another day", function()
  local C = load().Community
  local list = {
    { key = "1", last = 100000000000, days = { { day = 0, low = 100000000000, high = 100000000000, qty = 10000000 } } },
    { key = "2", last = 1, lastDay = 40, days = { { day = 39, low = 50000, high = 90000, qty = 7 }, { day = 40, low = 1, high = 1, qty = 7 } } },
    { key = "3", last = 3, lastDay = 5, days = { { day = 5, low = 3, high = 3, qty = 1 }, { day = 9, low = 3, high = 4 }, { day = 4000, low = 0, high = 0, qty = 0 } } },
    { key = "g:4:200", last = 9, days = { { day = 7, low = 9, high = 9 } } },
    { key = "gr:4:of % ] the\nEagle", last = 9, days = { { day = 7, low = 9, high = 9 } } },
  }
  local m = Enc.market(list)
  for _, want in ipairs(list) do
    local got = C.SeriesIn(m, want.key)
    H.truthy(got, want.key)
    H.eq(got.last, want.last, want.key .. " last")
    H.eq(got.lastDay, want.lastDay or want.days[#want.days].day, want.key .. " last day")
    for i, d in ipairs(want.days) do
      H.eq(got.days[i], { day = d.day, low = d.low, high = d.high or d.low, qty = d.qty }, want.key .. " day " .. i)
    end
  end
end)

test("a long random market comes back exactly, key by key, and nothing else is in it", function()
  local C = load().Community
  math.randomseed(20261216)
  local list, want = {}, {}
  local function add(key)
    local day, low = math.random(0, 3), math.random(1, 5000000)
    local days = {}
    for _ = 1, math.random(1, 25) do
      low = math.max(0, low + math.random(-300, 300) * (math.random() < 0.15 and 1000 or 1))
      local high = math.random() < 0.5 and low or low + math.random(1, 4000)
      local qty = math.random() < 0.1 and nil or math.random(0, 900)
      days[#days + 1] = { day = day, low = low, high = high, qty = qty }
      day = day + (math.random() < 0.85 and 1 or math.random(2, 9))
    end
    local last = math.random() < 0.9 and math.max(0, days[#days].low + math.random(-5, 5)) or nil
    local s = { key = key, last = last, days = days }
    list[#list + 1] = s
    want[key] = s
  end
  for id = 1, 400 do
    if math.random() < 0.6 then add(tostring(id * 37)) end
    if math.random() < 0.3 then add("g:" .. id * 37 .. ":" .. math.random(10, 500)) end
    if math.random() < 0.3 then add("gr:" .. id * 37 .. ":of the " .. ({ "Eagle", "Bear", "Wolf", "Monkey" })[math.random(1, 4)]) end
  end
  local seen = {}
  for _, s in ipairs(list) do
    if seen[s.key] then s.key = nil end
    if s.key then seen[s.key] = true end
  end
  local unique = {}
  for _, s in ipairs(list) do if s.key then unique[#unique + 1] = s end end
  local m = Enc.market(unique)
  H.eq(m.count, #unique)
  local keys = C.KeysIn(m)
  H.eq(#keys, #unique, "as many keys as series")
  local inFile = {}
  for _, k in ipairs(keys) do inFile[k] = true end
  for _, s in ipairs(unique) do
    H.truthy(inFile[s.key], s.key .. " listed")
    local got = C.SeriesIn(m, s.key)
    H.truthy(got, s.key .. " found")
    H.eq(got.last, s.last, s.key .. " last")
    H.eq(#got.days, #s.days, s.key .. " days")
    for i, d in ipairs(s.days) do
      H.eq(got.days[i], { day = d.day, low = d.low, high = d.high, qty = d.qty }, s.key .. " day " .. i)
    end
  end
end)

test("a damaged block gives nothing and never raises", function()
  local C = load().Community
  local good = Enc.market({ { key = "7", last = 5, days = { { day = 1, low = 5, high = 6, qty = 2 } } },
    { key = "8", last = 6, days = { { day = 1, low = 6, high = 6, qty = 2 }, { day = 2, low = 7, high = 7, qty = 2 } } } })
  local function copy(over)
    local m = {}
    for k, v in pairs(good) do m[k] = v end
    for k, v in pairs(over) do m[k] = v end
    return m
  end
  H.truthy(C.SeriesIn(good, "7"))
  local damage = {
    copy({ data = good.data:sub(1, #good.data - 1) }),               -- the last number cut short
    copy({ data = good.data:gsub("^.", "!") }),                      -- a character that is no digit
    copy({ index = good.index:sub(1, #good.index - 1) }),            -- an index of the wrong size
    copy({ count = good.count + 1 }),
    copy({ count = "2" }), copy({ base = "x" }), copy({ data = 5 }), copy({ index = false }), copy({ suffixes = 4 }),
    copy({ count = -1 }), copy({ count = 1.5 }),
    copy({ data = string.rep("w", 40) }),                             -- a number that never ends
    copy({ index = good.index:gsub("^........", "________") }),       -- a key number that is not one
  }
  for i, m in ipairs(damage) do
    H.nothrows(function()
      C.SeriesIn(m, "7")
      C.SeriesIn(m, "8")
      C.KeysIn(m)
    end, "damage " .. i)
  end
  H.eq(C.SeriesIn(damage[1], "8"), nil, "a series that runs past the end of the data is not one")
  H.falsy(C.SeriesIn(nil, "7"))
  H.falsy(C.SeriesIn("text", "7"))
  H.eq(C.KeysIn(nil), {})
end)

test("a key that is not an item key, or is not written the way the file writes it, is not found", function()
  local C = load().Community
  local m = Enc.market({ { key = "7", last = 5, days = { { day = 1, low = 5, high = 5 } } } })
  for _, key in ipairs({ "07", "7.0", " 7", "g:7", "p:7", "", "x", "gr:7:", 7 }) do
    H.falsy(C.SeriesIn(m, key), tostring(key))
  end
  H.truthy(C.SeriesIn(m, "7"))
end)

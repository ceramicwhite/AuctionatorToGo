local H = require("harness")
local Boot = require("boot_ui")
local Fx = require("fixtures")
local test = H.test

-- The community prices are shown and never kept (docs/community-file.md, "Display only"). This file is the guarantee: what the item
-- list, the item view and the chart show, what the saved file, the long-term history, the first-seen days, the watch list and the
-- deal messages must NOT take from them, and the one test that walks the whole saved table looking for a community price.
-- Checked against the stand-ins only: no game has loaded one of these files.

local Enc = dofile(H.root .. "/scripts/community_encode.lua")

local SENT = 7700000            -- every community price in these tests is a number from here: easy to find anywhere it should not be
local function sent(n) return SENT + n end

local function rows(from, to, low)
  local out = {}
  for day = from, to do out[#out + 1] = { day = day, low = low or sent(day - from), high = (low or sent(day - from)) + 5, qty = 40 + day % 7 } end
  return out
end

-- The fixture market is "TestRealm" (tests/fixtures.lua). 12359 is Auctionator's too (days 1000-1005): the community adds earlier days and
-- a newer one. 19019 has Auctionator's day 1004 only: the community has that day too. 20001 and its version 20001/60 are the
-- community's alone.
local function file(over)
  over = over or {}
  local list = over.list or {
    { key = "12359", last = sent(900), days = rows(995, 1006) },
    { key = "19019", last = sent(901), days = rows(1004, 1004) },
    { key = "20001", last = sent(902), days = rows(1000, 1005) },
    { key = "g:20001:60", last = sent(903), days = rows(1004, 1005) },
  }
  return {
    format = 1, generated = over.generated or (Fx.NOW - 3600), today = 1006,
    markets = { [over.market or "TestRealm"] = Enc.market(list) },
  }
end

local function login(A, env)
  A.FireEvent("PLAYER_LOGIN")
  env.C_Timer.flush()
end

local function boot(data, o)
  o = o or {}
  local A, env = Boot.boot({ noReload = true, saved = o.saved, fixture = o.fixture })
  A.CommunityData = data
  login(A, env)
  return A, env
end

local function snapshot(A) return { A.Adapter.GetSeries("12359"), A.Adapter.GetSeries("19019"), A.Adapter.LastScan().time } end

test("the empty file that ships holds nothing and says so", function()
  local A, env = Boot.boot()
  H.eq(A.CommunityData.format, 1)
  H.eq(A.Community.Info().state, "none")
  H.eq(A.Community.Keys(), {})
  H.falsy(A.Community.LastScan())
  H.truthy(A.Community.DebugLine():find("no file", 1, true))
end)

test("the display list has the community's items and the list that is saved does not", function()
  local A = boot(file())
  local own, display = {}, {}
  for _, k in ipairs(A.Adapter.Keys()) do own[k] = true end
  for _, k in ipairs(A.Adapter.DisplayKeys()) do display[k] = true end
  H.falsy(own["20001"] or own["g:20001:60"], "Adapter.Keys is the player's own")
  H.truthy(display["20001"] and display["g:20001:60"], "Adapter.DisplayKeys adds the community's")
  for k in pairs(own) do H.truthy(display[k], k .. " is still in the display list") end
  for _, source in ipairs(A.Adapter.Sources()) do H.truthy(source.name ~= "community", "not one of the sources the saved copy reads") end
  local item = A.Controller.Variants(20001)
  table.sort(item)
  H.eq(item, { "20001", "g:20001:60" }, "the item list groups the community's versions like any other")
end)

test("an item both know has the days of both when shown, and the player's own series is untouched", function()
  local A0 = Boot.boot()
  local before = snapshot(A0)
  local A = boot(file())
  H.eq(snapshot(A), before, "GetSeries and LastScan do not change with a community file")
  local own = A.Adapter.GetSeries("12359")
  H.eq(#own.days, 5)
  local shown = A.Adapter.DisplaySeries("12359")
  H.eq(#shown.days, 12, "995 to 1006: the union of the days")
  H.eq(shown.days[1].day, 995)
  H.eq(shown.days[#shown.days].day, 1006)
  H.eq(shown.last, sent(900), "the community's price is of a later day, so it is the last price")
  -- a day both have: the lowest low, the highest high, the larger quantity, as two scans on one day merge in Auctionator itself
  local d1000 = shown.days[6]
  H.eq(d1000.day, 1000)
  H.eq(d1000.low, 11000, "the player's own low is lower than the community's")
  H.truthy(d1000.high >= 11500)
end)

test("on a day both saw, the newer of the two scans gives the last price", function()
  local A = boot(file({ generated = Fx.NOW - 3600 }))          -- made after the player's own scan (two hours ago)
  H.eq(A.Adapter.DisplaySeries("19019").last, sent(901), "the community's file is newer than the player's scan")
  local B = boot(file({ generated = Fx.NOW - 86400 }))         -- made the day before
  H.eq(B.Adapter.DisplaySeries("19019").last, 5000000, "the player's own scan is newer, so its price stays")
end)

test("a community-only item has no series of the player's, and one when shown", function()
  local A = boot(file())
  H.falsy(A.Adapter.GetSeries("20001"))
  local shown, own, tookLast = A.Adapter.DisplaySeries("20001")
  H.truthy(shown)
  H.falsy(own, "no series of the player's own behind it")
  H.eq(tookLast, true)
  H.eq(#shown.days, 6)
end)

test("an item the player has only as a version keeps its own price, counts and watch price when the file has the plain item", function()
  local A = boot(file({ list = { { key = "15001", last = sent(910), days = rows(1000, 1006) } } }))
  local s = A.Controller.Summary(15001)
  H.eq(s.last, 900, "the player's version stays the one shown")
  H.eq(s.community, nil)
  H.eq(A.Controller.pricedCount, 5)
  H.eq(A.Controller.OwnPriceOf(15001), 900)
end)

test("a community day with no last price gives its low as the price when it is the newer one, and not otherwise", function()
  local A = boot(file({ list = { { key = "10620", days = { { day = 1006, low = sent(1), high = sent(2) } } } } }))
  local s = A.Controller.Summary(10620)
  H.eq(s.last, sent(1))
  H.eq(s.communityPrice, true)
  local B = boot(file({ list = { { key = "10620", days = { { day = 1001, low = sent(1), high = sent(2) } } } } }))
  H.eq(B.Controller.Summary(10620).last, 4810)
  H.eq(B.Controller.Summary(10620).communityPrice, nil)
end)

test("a community price is as old as the day the file says it was last seen, not as the last day of its history", function()
  local A = boot(file({ list = {
    { key = "20001", last = sent(902), lastDay = 1000, days = rows(1000, 1005) },
    { key = "10620", last = sent(903), lastDay = 1006, days = rows(1006, 1008) },
  } }))
  H.eq(A.Controller.Summary(20001).ageDays, 5)
  H.eq(A.Controller.Summary(10620).ageDays, -1, "an item both know: the chosen price's own day, not the history's last (1008)")
end)

test("the community file is not a scan: the time of the last scan does not move", function()
  local A = boot(file())
  H.eq(A.Adapter.LastScan().time, Fx.NOW - 7200)
  H.eq(A.Adapter.LastScan().community, nil)
end)

test("the list prices community items and says which, and the player's own counts stay the player's", function()
  local A = boot(file())
  local c = A.Controller
  local s = c.Summary(20001)
  H.truthy(s, "a community-only item has a price in the list")
  H.eq(s.last, sent(902))
  H.eq(s.community, true)
  H.eq(s.communityPrice, true)
  H.eq(c.Summary(12359).community, true, "an item with days from both")
  H.eq(c.Summary(12359).communityPrice, true, "whose newest price is the community's")
  H.eq(c.Summary(10620).community, nil, "an item only the player has seen")
  H.eq(c.pricedCount, 5, "items priced on this realm: the player's own")
  H.eq(c.communityCount, 1, "and the ones only the community has")
  H.eq(c.newestDay, Fx.TODAY, "the newest and oldest day are the player's own, not 1006 or 995")
  H.eq(c.oldestDay, 1000)
  H.truthy(c.Series(20001).live, "the item view has its series")
end)

test("what the player has not scanned is not remembered as the day it was first seen", function()
  local A = boot(file())
  local first = A.db.discovery.first
  H.eq(first[20001], nil, "an item only the community has")
  H.eq(first[12359], 1000, "the day the player's own data begins, not the community's 995")
  H.eq(A.db.discovery.floor, 1000)
end)

test("the watch list takes the player's price, never the community's", function()
  local A, env = boot(file())
  A.UI.Detail.ToggleWatch(12359)
  A.UI.Detail.ToggleWatch(20001)
  H.eq(A.History.WatchInfo(12359).price, 11240, "Auctionator's last price, not the community's newer one")
  H.eq(A.History.WatchInfo(20001).price, nil, "nothing of the player's to remember for an item only the community prices")
end)

test("the deal finder looks at the player's own scans, not at prices the community gave", function()
  local days = {}
  for day = 1000, 1005 do days[#days + 1] = { day = day, low = day < 1005 and 10000 or 5000, high = day < 1005 and 10000 or 5000, qty = 3 } end
  local A = boot(file({ list = { { key = "20001", last = 5000, days = days } } }))
  local s = A.Controller.Summary(20001)
  H.truthy(s and s.communityPrice, "its price is the community's")
  H.eq(A.Deals.Evaluate(s, {}), nil, "so it is no deal of the player's")
  local own = {}
  for k, v in pairs(s) do own[k] = v end
  own.communityPrice, own.community = nil, nil
  H.truthy(A.Deals.Evaluate(own, {}), "the same prices from the player's own scan would be a flip")
  for _, d in ipairs(A.Deals.Rows()) do H.truthy(d.id ~= 20001, "not on the finder page") end
end)

test("an item only the community prices is named for the list but kept out of the saved item facts", function()
  local A = boot(file())
  H.truthy(A.Items.Get(20001), "named in memory")
  H.eq(A.db.items[20001], nil, "not written to the saved file")
  H.truthy(A.db.items[12359], "the player's own item facts are")
end)

test("an item that becomes the player's own after a scan is then kept", function()
  local A, env = boot(file())
  H.eq(A.db.items[20001], nil)
  env.Auctionator.Database.db["20001"] = { m = 600, h = { ["1005"] = 600 }, l = {}, a = { ["1005"] = 2 } }
  A.Controller.Reload()
  env.C_Timer.flush()
  H.truthy(A.db.items[20001], "now the player has seen it")
end)

-- ---------------------------------------------------------------------------
-- The one that matters
-- ---------------------------------------------------------------------------
local function walk(t, path, hits, seen)
  seen = seen or {}
  if seen[t] then return end
  seen[t] = true
  for k, v in pairs(t) do
    local where = path .. "." .. tostring(k)
    if type(k) == "number" and k >= SENT and k < SENT + 1000 then hits[#hits + 1] = "key " .. where end
    if type(k) == "string" and k:find("7700%d%d%d") then hits[#hits + 1] = "key " .. where end
    if type(v) == "number" and v >= SENT and v < SENT + 1000 then hits[#hits + 1] = where .. " = " .. v end
    if type(v) == "string" and v:find("7700%d%d%d") then hits[#hits + 1] = where .. " = " .. v:sub(1, 60) end
    if type(v) == "table" then walk(v, where, hits, seen) end
  end
end

local function allPrices(A)
  local hits = {}
  walk(A.db, "ATG_DB", hits)
  return hits
end

test("no price from the community file ever reaches the saved data", function()
  local A, env = boot(file())
  H.truthy(A.Controller.Summary(20001), "the community's items are shown")
  -- everything a player does that reads a price or writes something about an item
  A.Controller.Select(20001)
  A.Controller.Select(12359)
  A.UI.Detail.ToggleWatch(20001)
  A.UI.Detail.ToggleWatch(12359)
  A.Main.OnDataReloaded()
  A.Controller.CheckForNewData(true)
  env.C_Timer.flush()
  A.History.Snapshot(A.Adapter, A.History.TrackedIDs({ { [20001] = true, [12359] = true } }), A.Adapter.Today(), 365)
  A.Discovery.Observe(A.Controller.summaries, A.Controller.oldestDay)
  A.FireEvent("PLAYER_LOGOUT")                       -- the saved-file copy is made now
  env.C_Timer.flush()
  local db = A.db
  H.truthy(db.export and db.export.market, "the saved-file copy was written")
  H.eq(allPrices(A), {}, "a community price is somewhere in the saved data")
  -- and no item that only the community has
  H.eq(db.export.market["20001"], nil, "the saved-file copy")
  H.eq(db.export.market["g:20001:60"], nil)
  H.eq(db.history.items[20001], nil, "the long-term history")
  H.eq(db.discovery.first[20001], nil, "the first-seen days")
  H.eq(db.items[20001], nil, "the item facts")
  for _, v in pairs(db.export.market) do H.falsy(v:find("7700%d%d%d"), "an exported series") end
  -- the player's own series in the saved-file copy is exactly what it is without the file
  local B = Boot.boot()
  B.FireEvent("PLAYER_LOGOUT")
  H.eq(db.export.market["12359"], B.db.export.market["12359"], "an item both know is exported as the player's own, nothing added")
  local own, without = {}, {}
  for k in pairs(db.export.market) do own[#own + 1] = k end
  for k in pairs(B.db.export.market) do without[#without + 1] = k end
  table.sort(own); table.sort(without)
  H.eq(own, without, "the same keys as with no community file")
end)

test("the saved copy read back without Auctionator holds nothing of the community's", function()
  local A, env = boot(file())
  A.FireEvent("PLAYER_LOGOUT")
  local saved = A.db
  -- the next session: Auctionator disabled, the same community file still in the folder
  local FILES = { "Core/Init.lua", "Core/Format.lua", "Data/Community.lua", "Data/Fees.lua", "Data/Adapter.lua", "Data/Zygor.lua",
    "Data/ScanStore.lua", "Data/Kept.lua", "Data/Depth.lua", "Core/Export.lua" }
  local e2 = Fx.env({ time = function(t) if t then return Fx.DAY0 end return Fx.NOW end, UnitFactionGroup = function() return "Horde" end })
  for _, name in ipairs({ "Auctionator", "AUCTIONATOR_PRICE_DATABASE", "AUCTIONATOR_SAVEDVARS", "AUCTIONATOR_SHOPPING_LISTS",
    "AUCTIONATOR_POSTING_HISTORY" }) do e2[name] = false end
  e2.WOW_PROJECT_ID, e2.WOW_PROJECT_MAINLINE = 1, 1
  e2.GetNormalizedRealmName = function() return "TestRealm" end
  e2.GetAutoCompleteRealms = function() return {} end
  local B = H.newA(FILES, e2)
  B.db = saved
  B.Depth.Init(saved)
  B.CommunityData = file()
  H.eq(B.Adapter.SettledRealm(), "TestRealm")
  local kept = {}
  for _, k in ipairs(B.Kept.Keys()) do kept[k] = true end
  H.falsy(kept["20001"] or kept["g:20001:60"], "Kept reads the saved copy: nothing of the community's is in it")
  for _, k in ipairs(B.Adapter.Keys()) do H.truthy(k ~= "20001" and k ~= "g:20001:60", "Adapter.Keys without Auctionator") end
  local series = B.Kept.Series("12359")
  H.truthy(series)
  for _, d in ipairs(series.days) do H.truthy(d.low < SENT, "a kept day") end
  H.eq(B.Export.Build().market["20001"], nil, "and a copy written now has none either")
end)

-- ---------------------------------------------------------------------------
-- The fence
-- ---------------------------------------------------------------------------
local function files()
  local p = io.popen('find "' .. H.addonDir .. '" -name "*.lua" | sort')
  local list = {}
  for path in p:lines() do list[#list + 1] = { rel = path:sub(#H.addonDir + 2), path = path } end
  p:close()
  return list
end

local function read(path)
  local f = assert(io.open(path, "r"))
  local text = f:read("*a")
  f:close()
  return text
end

local function strip(src) return (src:gsub("%-%-%[=*%[.-%]=*%]", ""):gsub("%-%-[^\n]*", "")) end

test("only the code that shows prices can reach the community's: the fence around what saves them", function()
  -- the display calls: the Adapter defines them, the list and the item view call them
  local allowed = { ["Data/Adapter.lua"] = true, ["Core/Controller.lua"] = true, ["UI/TabHistory.lua"] = true }
  local readers = { ["Data/Adapter.lua"] = true, ["Core/Debug.lua"] = true, ["Data/Community.lua"] = true, ["Community.lua"] = true }
  local found = {}
  for _, f in ipairs(files()) do
    local src = strip(read(f.path))
    if src:find("DisplaySeries", 1, true) or src:find("DisplayKeys", 1, true) then
      if not allowed[f.rel] then found[#found + 1] = f.rel .. " calls the display-only prices" end
    end
    if src:find("A%.Community%f[%W]") and not readers[f.rel] then found[#found + 1] = f.rel .. " reads A.Community" end
  end
  H.eq(found, {}, "a file that saves or sends prices must not read the community's")
  -- the saved-file copy, the long-term history and the scan counts, by name
  for _, rel in ipairs({ "Core/Export.lua", "Tracker/History.lua", "Core/Scanner.lua", "Data/Kept.lua", "Data/Depth.lua", "Data/Sold.lua",
    "Data/Alerts.lua", "Data/Zygor.lua", "Data/ScanStore.lua" }) do
    local src = strip(read(H.addonDir .. "/" .. rel))
    H.falsy(src:find("Display", 1, true) or src:find("Community", 1, true), rel .. " must not mention the display-only prices")
  end
end)

test("the personal part of the file and its prices are read by different code", function()
  local src = strip(read(H.addonDir .. "/Tracker/CommunityMerge.lua"))
  H.falsy(src:find("%.markets") or src:find("Community%.") or src:find("Display") or src:find("Series") or src:find("Keys"),
    "the merge of the player's own data must not read the community's prices")
end)

test("the module that reads the file never touches the saved data", function()
  local src = strip(read(H.addonDir .. "/Data/Community.lua"))
  H.falsy(src:find("A%.db") or src:find("ATG_DB") or src:find("%.db%f[^%w_]"), "Data/Community.lua names the saved data")
end)

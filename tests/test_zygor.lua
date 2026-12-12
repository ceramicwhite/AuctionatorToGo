local H = require("harness")
local Boot = require("boot_ui")
local Fx = require("fixtures")
local Stub = require("ui_stub")
local test = H.test

-- Zygor Guides is an optional second source of prices (Data/Zygor.lua). It keeps one snapshot of the last full scan:
-- ZGV.db.factionrealm.gold_scan_data[1][itemId] = { [unit price in copper] = quantity }, and the time in LastScan.
-- tests/zygor_sample.lua is a trimmed copy of a real one. The expected numbers below were worked out from it by hand.
local SAMPLE = dofile(H.root .. "/tests/zygor_sample.lua")

local function copy(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do out[k] = copy(v) end
  return out
end

local function plain(s)
  s = s:gsub("|c%x%x%x%x%x%x%x%x", "")
  s = s:gsub("|r", "")
  return s
end

-- 2011 is a weapon and 5079 a piece of armor (Zygor stores neither item level nor suffix for them, so what it has for
-- them is the lowest price over all their versions, the same number Auctionator keeps under their plain item id); the
-- client has never heard of 7430; everything else is a plain item.
local CLASS = { [2011] = 2, [5079] = 4 }
local UNKNOWN = { [7430] = true }
local function instant(id)
  if UNKNOWN[id] then return nil end
  return id, "t", "s", "", 100000 + id, CLASS[id] or 7, 1
end

local clock

-- The game as the module tests see it: Auctionator's fixture plus Zygor, at noon on scan day 1005.
-- opts: items (Zygor's price table), scan (LastScan), state (Zygor's scan state), noZygor, timer, now
local function world(opts)
  opts = opts or {}
  clock = { now = opts.now or Fx.NOW }
  local env = Fx.env({
    time = function() return clock.now end,
    UnitFactionGroup = function() return "Horde" end,
    GetRealmName = function() return "TestRealm" end,
  })
  env.C_Item = { GetItemInfoInstant = instant }
  if not opts.noZygor then
    env.ZGV = {
      db = { factionrealm = {
        LastScan = opts.scan or (clock.now - 3600),
        gold_scan_data = { today = 1, [1] = opts.items or copy(SAMPLE.gold_scan_data[1]) },
      } },
      Gold = { Scan = { state = opts.state or "SS_IDLE" } },
    }
  end
  env.C_Timer = opts.timer
  return env
end

local FILES = { "Core/Init.lua", "Core/Format.lua", "Data/Adapter.lua", "Data/Zygor.lua", "Data/Depth.lua", "Core/Export.lua" }

local function load(opts)
  local env = world(opts)
  local A = H.newA(FILES, env)
  A.db = A.InitDB({})
  A.Depth.Init(A.db)
  return A, env
end

local function sync(A)
  local status, stats = A.Zygor.Sync({ now = true })
  return status, stats
end

-- ---------------------------------------------------------------------------
-- Reading Zygor's scan
-- ---------------------------------------------------------------------------
test("Summarize finds the lowest unit price, how many sit at it, and how many are listed", function()
  local A = load()
  H.eq({ A.Zygor.Summarize({ [500] = 2, [450] = 3, [900] = 1 }) }, { 450, 3, 6 })
  H.eq({ A.Zygor.Summarize(SAMPLE.gold_scan_data[1][3797]) }, { 1800, 3, 13 })
  H.eq({ A.Zygor.Summarize(SAMPLE.gold_scan_data[1][12803]) }, { 4650, 2, 275 })
  H.eq({ A.Zygor.Summarize(SAMPLE.gold_scan_data[1][13468]) }, { 88754, 1, 369 })
end)

test("Summarize ignores what is not a listing, including a price above the website's limit", function()
  local A = load()
  H.eq({ A.Zygor.Summarize({ [0] = 5, [-3] = 2, [700] = "x", [800] = 0, [900.5] = 1, [1000] = 2, foo = 3 }) }, { 1000, 2, 2 })
  H.eq({ A.Zygor.Summarize(SAMPLE.gold_scan_data[1][8952]) }, { 298, 10, 593 }, "one listing at about 30 million gold is left out")
  H.eq(A.Zygor.Summarize({ [100000000001] = 1 }), nil, "nothing usable")
  H.eq(A.Zygor.Summarize({}), nil)
  H.eq(A.Zygor.Summarize("junk"), nil)
  H.eq(A.Zygor.Summarize(nil), nil)
end)

test("Read takes the scan time and the snapshot from Zygor's own database", function()
  local A, env = load()
  local scan = A.Zygor.Read()
  H.eq(scan.time, Fx.NOW - 3600)
  H.truthy(scan.items[3797])
  env.ZGV.db.factionrealm.gold_scan_data.today = 2
  env.ZGV.db.factionrealm.gold_scan_data[2] = { [5] = { [10] = 1 } }
  H.eq(A.Zygor.Read().items, { [5] = { [10] = 1 } }, "the slot Zygor says is today's")
end)

test("Read finds nothing without Zygor, a scan time, or any prices", function()
  local none = load({ noZygor = true })
  H.eq(none.Zygor.Read(), nil)
  H.falsy(none.Zygor.Installed())

  local A, env = load()
  H.truthy(A.Zygor.Installed())
  env.ZGV.db.factionrealm.LastScan = nil
  H.eq(A.Zygor.Read(), nil, "no scan time")
  env.ZGV.db.factionrealm.LastScan = 0
  H.eq(A.Zygor.Read(), nil, "a zero scan time")
  env.ZGV.db.factionrealm.LastScan = Fx.NOW
  env.ZGV.db.factionrealm.gold_scan_data = {}
  H.eq(A.Zygor.Read(), nil, "no snapshot")
  env.ZGV.db = nil
  H.eq(A.Zygor.Read(), nil, "Zygor has not made its database yet")
  H.falsy(A.Zygor.Installed())
end)

-- ---------------------------------------------------------------------------
-- Syncing a scan into Auctionator To Go's own store
-- ---------------------------------------------------------------------------
test("Sync copies a scan into Auctionator To Go's own store as one price day per item", function()
  local A = load()
  local status, stats = sync(A)
  H.eq(status, "done")
  H.eq(stats.items, 11, "every item the client knows, weapons and armor with them")
  H.eq(stats.gear, 2, "of which the weapon and the armor")
  H.eq(stats.unknown, 1, "the item the client does not know")
  H.eq(A.Zygor.Series("3797"), { key = "3797", last = 1800, days = { { day = 1005, low = 1800, high = 1800, qty = 13 } } })
  H.eq(A.Zygor.Series("12803").days[1], { day = 1005, low = 4650, high = 4650, qty = 275 })
  H.eq(A.Zygor.Series("13468").last, 88754)
  H.eq(A.Zygor.Series("8952").days[1], { day = 1005, low = 298, high = 298, qty = 593 })
end)

test("weapons and armor are copied under their plain item id; items the client does not know are left out", function()
  local A = load()
  sync(A)
  H.eq(A.Zygor.Series("2011"), { key = "2011", last = 6095, days = { { day = 1005, low = 6095, high = 6095, qty = 25 } } }, "weapon")
  H.eq(A.Zygor.Series("5079"), { key = "5079", last = 17099, days = { { day = 1005, low = 17099, high = 17099, qty = 16 } } }, "armor")
  H.eq(A.Zygor.Series("7430"), nil, "unknown")
  local keys = A.Zygor.Keys()
  table.sort(keys)
  H.eq(keys, { "11942", "12803", "13468", "14196", "14935", "15646", "2011", "3797", "5079", "8952", "9930" })
end)

test("without a way to tell what an item is, nothing is copied rather than guessed", function()
  local A, env = load()
  env.C_Item = nil
  local status = A.Zygor.Sync({ now = true })
  H.eq(status, "unsupported")
  H.eq(A.Zygor.Keys(), {})
end)

test("the same scan is not read twice", function()
  local A = load()
  H.eq((sync(A)), "done")
  H.eq((sync(A)), "unchanged")
  H.eq(#A.Zygor.Series("3797").days, 1)
end)

test("a scan copied before weapons and armor were taken is copied again, once", function()
  local A = load()
  sync(A)
  -- what 2.6.0 left behind for the same scan: no weapons or armor, and a record of it without the mark that gear was taken
  for _, bucket in pairs(A.db.zygor.realms) do bucket["2011"], bucket["5079"] = nil, nil end
  for _, seen in pairs(A.db.zygor.seen) do seen.gear = nil end
  H.eq(A.Zygor.Series("2011"), nil)
  H.eq((sync(A)), "done", "the very same scan, taken again")
  H.eq(A.Zygor.Series("2011").last, 6095, "with its weapon")
  H.eq(A.Zygor.Series("5079").last, 17099, "and its armor")
  H.eq(#A.Zygor.Series("3797").days, 1, "and what was there is not doubled")
  H.eq((sync(A)), "unchanged", "and not again after that")
end)

test("gear is backfilled at the time of the scan that was copied, not of a newer time over the same table", function()
  local A, env = load({ scan = Fx.NOW - 2 * 86400 })           -- copied on day 1003
  sync(A)
  local copiedAt = A.Zygor.LastScan()
  -- what 2.6.0 left: no gear, no mark, and the record's time moved on to a later scan time over the very same table (Zygor
  -- moves LastScan when a scan starts, and 2.6.0 noted that as "unchanged" and copied nothing)
  for _, bucket in pairs(A.db.zygor.realms) do bucket["2011"], bucket["5079"] = nil, nil end
  for _, seen in pairs(A.db.zygor.seen) do seen.gear, seen.time = nil, Fx.NOW - 60 end
  env.ZGV.db.factionrealm.LastScan = Fx.NOW - 60
  H.eq((sync(A)), "done", "the gear is brought in")
  H.eq(A.Zygor.Series("2011").days, { { day = 1003, low = 6095, high = 6095, qty = 25 } }, "on the day of the scan it came from")
  H.eq(A.Zygor.LastScan(), copiedAt, "the newest scan copied is still that one")
  H.eq(#A.Zygor.Series("3797").days, 1, "no second day of the same prices")
  H.eq(A.Zygor.Series("3797").days[1].day, 1003)
  H.eq((sync(A)), "unchanged", "and the later time over the same table is noted as unchanged again")
  H.eq(A.Zygor.LastScan(), copiedAt)
end)

test("a scan older than the one already copied is not copied, whether or not its record has the gear mark", function()
  for _, marked in ipairs({ true, false }) do
    local A, env = load()
    sync(A)
    local newest = A.Zygor.LastScan()
    if not marked then
      for _, seen in pairs(A.db.zygor.seen) do seen.gear = nil end
    end
    env.ZGV.db.factionrealm.LastScan = newest - 600
    env.ZGV.db.factionrealm.gold_scan_data[1][3797] = { [1] = 1 }       -- and not a table that could be told from the same one
    H.eq((sync(A)), "unchanged", "an older time, marked " .. tostring(marked))
    H.eq(A.Zygor.LastScan(), newest, "the newest copy is still the newest, marked " .. tostring(marked))
    H.eq(A.Zygor.Series("3797").last, 1800, "and nothing was overwritten, marked " .. tostring(marked))
  end
end)

test("a newer scan on the same day merges the way Auctionator's own saves do", function()
  local A, env = load()
  sync(A)
  env.ZGV.db.factionrealm.LastScan = Fx.NOW - 600
  env.ZGV.db.factionrealm.gold_scan_data[1][3797] = { [1700] = 1, [1800] = 3 }   -- 4 listed, lowest 1700
  H.eq((sync(A)), "done")
  -- the day's low is the lowest price seen, its high the highest of the scans' lowest prices, its quantity the most listed
  H.eq(A.Zygor.Series("3797"), { key = "3797", last = 1700, days = { { day = 1005, low = 1700, high = 1800, qty = 13 } } })

  -- and a third scan that is dearer than the day's low: the low stays, the high rises, the last price follows the scan
  env.ZGV.db.factionrealm.LastScan = Fx.NOW - 300
  env.ZGV.db.factionrealm.gold_scan_data[1][3797] = { [1900] = 1, [2500] = 20 }   -- 21 listed
  H.eq((sync(A)), "done")
  H.eq(A.Zygor.Series("3797"), { key = "3797", last = 1900, days = { { day = 1005, low = 1700, high = 1900, qty = 21 } } })
end)

test("a scan on a later day adds a day, and days past Auctionator's history window go", function()
  local A, env = load()
  sync(A)
  clock.now = Fx.NOW + 86400
  env.ZGV.db.factionrealm.LastScan = clock.now - 3600
  env.ZGV.db.factionrealm.gold_scan_data[1][3797] = { [2000] = 5 }
  sync(A)
  H.eq(A.Zygor.Series("3797").days, {
    { day = 1005, low = 1800, high = 1800, qty = 13 },
    { day = 1006, low = 2000, high = 2000, qty = 5 },
  })
  H.eq(A.Zygor.Series("3797").last, 2000)

  clock.now = Fx.NOW + 26 * 86400                       -- day 1031: the window is 21 days
  env.ZGV.db.factionrealm.LastScan = clock.now - 3600
  env.ZGV.db.factionrealm.gold_scan_data[1][3797] = { [2500] = 1 }
  env.ZGV.db.factionrealm.gold_scan_data[1][12803] = nil            -- no longer listed at all
  sync(A)
  H.eq(A.Zygor.Series("3797").days, { { day = 1031, low = 2500, high = 2500, qty = 1 } })
  H.eq(A.Zygor.Series("12803"), nil, "an item that has not been seen in the window is forgotten")
end)

test("nothing is read while Zygor is still scanning or analyzing", function()
  local A, env = load({ state = "SS_ANALYZING" })
  H.eq((sync(A)), "scanning")
  H.eq(A.Zygor.Keys(), {})
  for _, state in ipairs({ "SS_QUERYING", "SS_RECEIVING", "SS_SCANNING", "SS_SCANSINGLE" }) do
    env.ZGV.Gold.Scan.state = state
    H.eq((sync(A)), "scanning", state)
  end
  env.ZGV.Gold.Scan.state = "SS_IDLE"
  H.eq((sync(A)), "done", "once it has finished")
  env.ZGV.Gold = nil
  env.ZGV.db.factionrealm.LastScan = Fx.NOW
  env.ZGV.db.factionrealm.gold_scan_data[1][3797] = { [1750] = 2 }
  H.eq((sync(A)), "done", "a Zygor that does not say what it is doing is read")
end)

test("it can be switched off, and its copy is not read then", function()
  local A = load()
  sync(A)
  H.truthy(A.Zygor.Series("3797"))
  A.db.settings.zygor = false
  H.eq((sync(A)), "off")
  H.eq(A.Zygor.Series("3797"), nil, "what was copied is not read while it is off")
  H.eq(A.Zygor.Keys(), {})
  H.eq(A.Zygor.LastScan(), nil)
  H.eq(A.Adapter.GetSeries("3797"), nil)
  A.db.settings.zygor = true
  H.truthy(A.Zygor.Series("3797"), "and is there again when it is switched back on")
end)

test("without Zygor installed nothing changes", function()
  local A = load({ noZygor = true })
  H.eq((sync(A)), "absent")
  H.eq(A.Zygor.Keys(), {})
  H.eq(A.Adapter.BuildIndex().count, 5)
  H.eq(A.Adapter.GetSeries("12359").last, 11240)
end)

test("a big scan is copied a slice at a time and reports once when it is done", function()
  local T = H.fakeTimer()
  local big = {}
  for i = 1, 1200 do big[20000 + i] = { [100 + i] = 1 } end
  local A = load({ items = big, timer = T })
  local done = {}
  local status = A.Zygor.Sync({ onDone = function(stats) done[#done + 1] = stats.items end })
  H.eq(status, "started")
  H.eq(#done, 0)
  H.eq(A.Zygor.Series("21200"), nil, "the last slice has not run yet")
  H.eq(A.Zygor.Sync({ onDone = function() done[#done + 1] = "twice" end }), "busy", "asking again while it runs starts nothing")
  T.flush()
  H.eq(done, { 1200 })
  H.eq(A.Zygor.Series("21200").last, 1300)
  H.eq(A.Zygor.Sync({ onDone = function() done[#done + 1] = "again" end }), "unchanged")
  H.eq(#done, 1, "nothing new, so nothing to announce")
end)

test("finishing in one go (logout) takes over a copy that is still in flight", function()
  local T = H.fakeTimer()
  local big = {}
  for i = 1, 1200 do big[20000 + i] = { [100 + i] = 1 } end
  local A = load({ items = big, timer = T })
  local calls = 0
  H.eq(A.Zygor.Sync({ onDone = function() calls = calls + 1 end }), "started")
  H.eq(A.Zygor.Sync({ now = true }), "done")
  H.truthy(A.Zygor.Series("21200"))
  T.flush()
  H.eq(calls, 0, "the abandoned copy does not report")
end)

test("what Zygor holds is never written to", function()
  local A, env = load()
  local before = copy(env.ZGV.db.factionrealm)
  sync(A)
  H.eq(env.ZGV.db.factionrealm, before)
end)

test("a new saved file has the setting on and an empty store", function()
  local A = H.newA({ "Core/Init.lua" }, {})
  local db = A.InitDB({})
  H.eq(db.settings.zygor, true)
  H.eq(db.zygor, { realms = {}, scans = {}, seen = {} })
  local old = A.InitDB({ version = 2, settings = { minimap = false } })
  H.eq(old.settings.zygor, true, "a file from before Zygor support gains it")
  H.eq(old.settings.minimap, false)
end)

-- ---------------------------------------------------------------------------
-- The Adapter: Auctionator's prices and Zygor's as one
-- ---------------------------------------------------------------------------
test("an item only Zygor has seen is in the index and has a series", function()
  local A = load()
  sync(A)
  local index = A.Adapter.BuildIndex()
  H.eq(index.count, 5 + 11, "Auctionator's five and Zygor's eleven (its weapon and armor are in the index too)")
  H.eq(index.items[3797].base, "3797")
  H.eq(index.items[3797].keys, { "3797" })
  H.eq(A.Adapter.GetSeries("3797").last, 1800)
end)

test("Keys lists each price key once, Auctionator's and Zygor's, and none of the junk", function()
  local A = load({ items = { [12359] = { [10500] = 2 }, [3797] = { [1800] = 3 } } })
  sync(A)
  local keys = A.Adapter.Keys()
  table.sort(keys)
  H.eq(keys, { "10620", "12359", "12363", "19019", "3797", "g:19019:60", "gr:15001:of the Eagle" })
end)

test("where both have a day, the day takes the lowest low, the highest high and the most listed", function()
  local A = load({ items = { [12359] = { [10500] = 2, [11000] = 5 } } })
  sync(A)
  local s = A.Adapter.GetSeries("12359")
  H.eq(#s.days, 5)
  H.eq(s.days[4], { day = 1004, low = 11000, high = 11000, qty = 30 }, "Auctionator's other days are as they were")
  H.eq(s.days[5], { day = 1005, low = 10500, high = 11240, qty = 44 })
  H.eq(s.last, 10500, "the same day: Zygor's scan is the newer (an hour after Auctionator's), so its price is the last")
end)

test("on the same day Auctionator's last price stands when its scan is the newer one", function()
  local A = load({ items = { [12359] = { [10500] = 2, [11000] = 5 } }, scan = Fx.NOW - 10000 })   -- before the browse scan at NOW - 7200
  sync(A)
  local s = A.Adapter.GetSeries("12359")
  H.eq(s.last, 11240)
  H.eq(s.days[5], { day = 1005, low = 10500, high = 11240, qty = 44 }, "the days merge all the same")
end)

test("where both have a day the larger quantity is kept, whichever source it came from", function()
  local A = load({ items = { [12359] = { [10500] = 60 } } })      -- Auctionator saw 44 that day, Zygor 60
  sync(A)
  H.eq(A.Adapter.GetSeries("12359").days[5].qty, 60)
end)

test("a day Auctionator has no quantity for takes Zygor's", function()
  local A = load({ items = { [10620] = { [4000] = 3, [4200] = 2 } } })     -- 10620 is old data: no "a" field
  sync(A)
  H.eq(A.Adapter.GetSeries("10620").days[2], { day = 1005, low = 4000, high = 4810, qty = 5 })
end)

test("a later day from Zygor brings its price forward as the last price", function()
  local A, env = load({ items = { [12359] = { [10500] = 2, [11000] = 5 } } })
  clock.now = Fx.NOW + 86400
  env.ZGV.db.factionrealm.LastScan = clock.now - 3600
  sync(A)
  local s = A.Adapter.GetSeries("12359")
  H.eq(#s.days, 6)
  H.eq(s.days[6], { day = 1006, low = 10500, high = 10500, qty = 7 })
  H.eq(s.last, 10500)
end)

test("the last scan is Zygor's when Zygor's is the newest, and Auctionator's otherwise", function()
  local A, env = load()
  sync(A)
  local scan = A.Adapter.LastScan()
  H.eq(scan.time, Fx.NOW - 3600)
  H.eq(scan.kind, "zygor")
  H.eq(scan.zygor, Fx.NOW - 3600)
  H.eq(scan.browse, Fx.NOW - 7200, "Auctionator's own times are still there")
  H.eq(scan.full, Fx.NOW - 3 * 86400)

  local B, envB = load({ scan = Fx.NOW - 10000 })
  sync(B)
  local older = B.Adapter.LastScan()
  H.eq(older.time, Fx.NOW - 7200)
  H.eq(older.kind, "browse")
  H.eq(older.zygor, Fx.NOW - 10000)
end)

-- ---------------------------------------------------------------------------
-- How many were listed at the lowest price
-- ---------------------------------------------------------------------------
test("Depth.Record keeps a count unless Auctionator To Go has one from a later day, or the same day and this scan is not the newer", function()
  local A = load()
  H.truthy(A.Depth.Record("500", 1800, 3, 13, 1004))
  H.eq({ A.Depth.Get("500") }, { 1800, 3, 13, 1004 })
  H.truthy(A.Depth.Record("500", 1700, 2, 9, 1005), "a newer day replaces it")
  H.eq({ A.Depth.Get("500") }, { 1700, 2, 9, 1005 })
  H.falsy(A.Depth.Record("500", 1600, 1, 4, 1005), "the same day is left alone")
  H.falsy(A.Depth.Record("500", 1500, 1, 4, 1003), "an earlier day is not recorded over a later one")
  H.eq({ A.Depth.Get("500") }, { 1700, 2, 9, 1005 })
  H.truthy(A.Depth.Record("500", 1600, 1, 4, 1005, true), "the same day is replaced when the new scan is the later one")
  H.eq({ A.Depth.Get("500") }, { 1600, 1, 4, 1005 })
  H.falsy(A.Depth.Record("500", 1500, 1, 4, 1003, true), "but never by an earlier day")
end)

test("a second Zygor scan the same day brings its own counts, not the first scan's", function()
  local A, env = load()
  sync(A)
  H.eq({ A.Depth.Get("3797") }, { 1800, 3, 13, 1005 })
  env.ZGV.db.factionrealm.LastScan = Fx.NOW - 60
  env.ZGV.db.factionrealm.gold_scan_data[1][3797] = { [1800] = 9, [2000] = 4 }       -- same lowest price, more at it
  H.eq((sync(A)), "done")
  H.eq({ A.Depth.Get("3797") }, { 1800, 9, 13, 1005 })
  env.ZGV.db.factionrealm.LastScan = Fx.NOW - 30
  env.ZGV.db.factionrealm.gold_scan_data[1][3797] = { [1700] = 2, [2000] = 4 }      -- and a new lowest price
  H.eq((sync(A)), "done")
  H.eq({ A.Depth.Get("3797") }, { 1700, 2, 6, 1005 })
end)

test("a Zygor scan gives the count at the lowest price, which Auctionator's saves do not", function()
  local A = load()
  sync(A)
  H.eq({ A.Depth.Get("3797") }, { 1800, 3, 13, 1005 })
  H.eq({ A.Depth.Get("12803") }, { 4650, 2, 275, 1005 })
  H.eq({ A.Depth.Get("2011") }, { 6095, 1, 25, 1005 }, "a weapon has one too: the count over all its versions")
  H.eq(A.Depth.Get("7430"), nil, "no count for what the game does not know")
end)

test("a count Auctionator To Go heard from Auctionator the same day is not replaced by an older Zygor scan's", function()
  local A, env = load()
  env.AUCTIONATOR_SAVEDVARS.TimeOfLastBrowseScan = Fx.NOW       -- Auctionator scanned just now, after Zygor (an hour ago)
  A.Depth.OnScan({ ["3797"] = { { price = 1900, available = 2 }, { price = 2500, available = 7 } } })
  A.Depth.OnPrice("3797", 1900, 9)
  H.eq({ A.Depth.Get("3797") }, { 1900, 2, 9, 1005 })
  sync(A)
  H.eq({ A.Depth.Get("3797") }, { 1900, 2, 9, 1005 })
  H.eq({ A.Depth.Get("12803") }, { 4650, 2, 275, 1005 }, "other items still get Zygor's")
end)

-- ---------------------------------------------------------------------------
-- The saved file for the website
-- ---------------------------------------------------------------------------
test("Unpack reads what Pack wrote", function()
  local A = load()
  local series = { last = 11240, days = { { day = 1000, low = 11000, high = 11500, qty = 40 }, { day = 1001, low = 11300, high = 11300, qty = 35 } } }
  H.eq(A.Export.Unpack(A.Export.Pack(series)), series)
  H.eq(A.Export.Unpack("|5,100,100,"), { days = { { day = 5, low = 100, high = 100 } } }, "no last price, no quantity")
  H.eq(A.Export.Unpack("9|"), { last = 9, days = {} })
  H.eq(A.Export.Unpack("junk"), nil)
  H.eq(A.Export.Unpack("1|5,100"), nil, "a day with missing numbers")
  H.eq(A.Export.Unpack(nil), nil)
  H.eq(A.Export.Unpack(12), nil)
end)

test("the saved file carries Zygor's items and the merged days", function()
  local A = load({ items = { [12359] = { [10500] = 2, [11000] = 5 }, [3797] = { [1800] = 3, [2000] = 10 } } })
  sync(A)
  local block = A.Export.Build()
  H.eq(block.market["3797"], "1800|1005,1800,1800,13")
  H.eq(block.market["12359"],
    "10500|1000,11000,11500,40;1001,11300,11300,35;1003,10800,11800,52;1004,11000,11000,30;1005,10500,11240,44",
    "Zygor's scan is the newer one that day, so the last price is its lowest")
  H.eq(block.format, 1, "the format is unchanged: the website needs nothing new")
  H.eq(block.market["10620"], "4810|1002,5000,5000,;1005,4810,4810,", "Auctionator's other items as before")
end)

test("logging out reads the newest Zygor scan before the file is written", function()
  local A = load()
  A.FireEvent("PLAYER_LOGOUT")
  H.truthy(A.db.export, "written")
  H.eq(A.db.export.market["3797"], "1800|1005,1800,1800,13")
end)

test("with the website export off, logging out copies nothing: the copy only exists to keep the file current", function()
  local A = load()
  A.db.settings.siteExport = false
  A.FireEvent("PLAYER_LOGOUT")
  H.eq(A.db.export, nil)
  H.eq(A.Zygor.Series("3797"), nil)
end)

-- ---------------------------------------------------------------------------
-- A scan that is not what it seems
-- ---------------------------------------------------------------------------
-- Zygor moves LastScan when a scan starts arriving, but empties and refills its table only when analysis starts. A scan that
-- times out, or whose analysis fails, leaves the new time over the old table (or half a new one).
test("a scan Zygor has just failed is not read", function()
  local A, env = load()
  env.ZGV.Gold.Scan.state = "SS_MESSAGE"
  env.ZGV.Gold.Scan.message_data = { kind = "error", msg = "Fast scan timed out." }
  H.eq((sync(A)), "scanning")
  H.eq(A.Zygor.Keys(), {})
  env.ZGV.Gold.Scan.message_data = { kind = "info", msg = "Done." }
  H.eq((sync(A)), "done", "a message that is not an error is no reason to wait")
  env.ZGV.Gold.Scan.state = "SS_IDLE"
  env.ZGV.Gold.Scan.message_data = { kind = "error", msg = "an old failure" }
  env.ZGV.db.factionrealm.LastScan = Fx.NOW - 60
  env.ZGV.db.factionrealm.gold_scan_data[1][3797] = { [1750] = 2 }
  H.eq((sync(A)), "done", "an old error message does not block a later scan once Zygor is idle")
end)

test("a newer time over the very same prices is not a new scan", function()
  local A, env = load()
  H.eq((sync(A)), "done")
  local first = A.Zygor.LastScan()
  clock.now = Fx.NOW + 86400
  env.ZGV.db.factionrealm.LastScan = clock.now - 3600     -- Zygor's table was never refilled
  H.eq((sync(A)), "unchanged")
  H.eq(#A.Zygor.Series("3797").days, 1, "yesterday's prices are not written as today's")
  H.eq(A.Zygor.LastScan(), first, "and it is not reported as a newer scan")
  H.eq((sync(A)), "unchanged", "asking again does no work")
  env.ZGV.db.factionrealm.LastScan = clock.now - 60
  env.ZGV.db.factionrealm.gold_scan_data[1][3797] = { [1750] = 2 }
  H.eq((sync(A)), "done", "a scan with different prices is read as usual")
  H.eq(#A.Zygor.Series("3797").days, 2)
end)

test("a scan that is mostly empty next to the last one is left alone", function()
  local A, env = load()
  sync(A)                                             -- 12 items in the table
  clock.now = Fx.NOW + 86400
  env.ZGV.db.factionrealm.LastScan = clock.now - 3600
  env.ZGV.db.factionrealm.gold_scan_data[1] = { [3797] = { [1750] = 2 }, [12803] = { [4000] = 1 }, [13468] = { [90000] = 1 } }
  H.eq((sync(A)), "incomplete", "3 items of 12: Zygor was interrupted while refilling it")
  H.eq(A.Zygor.Series("3797").days, { { day = 1005, low = 1800, high = 1800, qty = 13 } })
  H.eq((sync(A)), "incomplete", "asked again, it is looked at again")
  clock.now = Fx.NOW + 2 * 86400
  env.ZGV.db.factionrealm.LastScan = clock.now - 3600
  env.ZGV.db.factionrealm.gold_scan_data[1] = copy(SAMPLE.gold_scan_data[1])
  env.ZGV.db.factionrealm.gold_scan_data[1][3797] = { [1650] = 4 }
  H.eq((sync(A)), "done", "the next full scan is read")
  H.eq(A.Zygor.Series("3797").last, 1650)
end)

test("a scan that was cut short and then finished at the same time is read once it is whole", function()
  local A, env = load()
  sync(A)                                                  -- 12 items
  clock.now = Fx.NOW + 86400
  env.ZGV.db.factionrealm.LastScan = clock.now - 3600
  local whole = env.ZGV.db.factionrealm.gold_scan_data[1]
  env.ZGV.db.factionrealm.gold_scan_data[1] = { [3797] = { [1750] = 2 } }       -- Zygor is not busy, but the table is a stub
  H.eq((sync(A)), "incomplete")
  whole[3797] = { [1750] = 2 }
  env.ZGV.db.factionrealm.gold_scan_data[1] = whole                              -- the same scan, now refilled
  H.eq((sync(A)), "done", "the scan was never marked as dealt with")
  H.eq(A.Zygor.Series("3797").last, 1750)
end)

test("a changed spread of prices is a new scan even when the count and the total value are the same", function()
  local A, env = load({ items = { [3797] = { [100] = 1, [200] = 1 } } })
  sync(A)
  env.ZGV.db.factionrealm.LastScan = Fx.NOW - 60
  env.ZGV.db.factionrealm.gold_scan_data[1] = { [3797] = { [150] = 2 } }        -- 2 listed, 300 in all, as before
  H.eq((sync(A)), "done")
  H.eq(A.Zygor.Series("3797").last, 150)
end)

test("telling one big scan from another does not walk every price", function()
  local walked = 0
  local items = {}
  for i = 1, 3000 do
    items[20000 + i] = setmetatable({ [100 + i] = 1 }, { __pairs = function(t) walked = walked + 1 return next, t, nil end })
  end
  local A, env = load({ items = items })
  sync(A)
  H.truthy(walked >= 3000, "copying reads every item")
  walked = 0
  clock.now = Fx.NOW + 86400
  env.ZGV.db.factionrealm.LastScan = clock.now - 3600                           -- the very same table under a newer time
  H.eq((sync(A)), "unchanged")
  H.truthy(walked > 0 and walked < 1500, "a sample was walked, not all 3000: " .. walked)
end)

test("a scan time that cannot be right is not trusted", function()
  local A, env = load()
  env.ZGV.db.factionrealm.LastScan = Fx.NOW + 40 * 86400
  H.eq((sync(A)), "absent")
  H.eq(A.Zygor.Read(), nil, "forty days ahead of the clock")
  env.ZGV.db.factionrealm.LastScan = 1000
  H.eq(A.Zygor.Read(), nil, "before Auctionator's day zero")
  env.ZGV.db.factionrealm.LastScan = Fx.NOW + 1800
  H.truthy(A.Zygor.Read(), "half an hour ahead is a clock, not a mistake")
  clock.now = Fx.DAY0 + 7306 * 86400 + 100
  env.ZGV.db.factionrealm.LastScan = clock.now - 100
  H.eq(A.Zygor.Read(), nil, "a day the website would refuse")
end)

test("what Zygor imported from its own servers is not copied: it is not this player's scan", function()
  local A, env = load()
  env.ZGV_IMPORT_HOURLY_TIME = env.ZGV.db.factionrealm.LastScan
  H.eq((sync(A)), "absent")
  H.eq(A.Zygor.Keys(), {})
  env.ZGV.db.factionrealm.LastScan = Fx.NOW - 60            -- the player's own scan, since
  H.eq((sync(A)), "done")
end)

test("nothing is copied before Auctionator's prices are loaded", function()
  local A, env = load()
  env.Auctionator.State.Loaded = false
  H.eq((sync(A)), "absent")
  env.Auctionator.State.Loaded = true
  H.eq((sync(A)), "done")
end)

-- ---------------------------------------------------------------------------
-- Copying that goes wrong
-- ---------------------------------------------------------------------------
local function bigScan()
  local big = {}
  for i = 1, 1200 do big[20000 + i] = { [100 + i] = 1 } end
  return big
end

test("a copy that fails does not leave later copies waiting for it", function()
  local T = H.fakeTimer()
  local A, env = load({ items = bigScan(), timer = T })
  local explode, calls = true, 0
  env.C_Item.GetItemInfoInstant = function(id)
    calls = calls + 1
    if explode and calls == 700 then error("boom") end       -- in the second slice of 500
    return instant(id)
  end
  H.eq((A.Zygor.Sync({})), "started")
  H.falsy(pcall(T.flush), "the error is not swallowed")
  explode = false
  H.eq((A.Zygor.Sync({})), "started", "not \"busy\"")
  T.flush()
  H.truthy(A.Zygor.Series("21200"))
end)

test("erasing the copy while one is under way leaves nothing behind and does not mark the scan as copied", function()
  local T = H.fakeTimer()
  local A = load({ items = bigScan(), timer = T })
  H.eq((A.Zygor.Sync({})), "started")
  A.Zygor.Reset()
  T.flush()
  H.eq(A.db.zygor, { realms = {}, scans = {}, seen = {} })
  H.eq((A.Zygor.Sync({ now = true })), "done", "and the scan is copied when asked again")
  H.truthy(A.Zygor.Series("21200"))
end)

test("logging out still writes the file when the Zygor copy fails", function()
  local A = load()
  A.Zygor.Sync = function() error("boom") end
  A.FireEvent("PLAYER_LOGOUT")
  H.truthy(A.db.export, "the website file is written anyway")
end)

-- ---------------------------------------------------------------------------
-- Keeping the copy tidy and trustworthy
-- ---------------------------------------------------------------------------
test("days past the window are dropped as an item is copied, and what the scan no longer lists ages out in slices", function()
  local T = H.fakeTimer()
  local A, env = load({ items = bigScan(), timer = T })
  local bucket = {}
  A.db.zygor.realms["Horde - TestRealm"] = bucket
  for i = 1, 1200 do bucket[tostring(30000 + i)] = "1|900,1,1,1;1004,2,2,2" end    -- not in the scan; day 900 is long gone
  bucket["20001"] = "1|900,1,1,1;1004,2,2,2"                                     -- in the scan, with an old day
  H.eq((A.Zygor.Sync({})), "started")
  H.truthy(A.Zygor.Series("31200"), "the sweep of what the scan does not list has not run yet")
  T.flush()
  H.eq(A.Zygor.Series("20001").days, { { day = 1004, low = 2, high = 2, qty = 2 }, { day = 1005, low = 101, high = 101, qty = 1 } },
    "the old day went, the recent one stayed")
  H.eq(A.Zygor.Series("31200").days, { { day = 1004, low = 2, high = 2, qty = 2 } }, "old day gone, recent day kept")
  bucket["40000"] = "1|900,1,1,1"                                                  -- nothing left in the window
  A.Zygor.Reset()                                                                  -- (start over to sweep it)
  A.db.zygor.realms["Horde - TestRealm"] = { ["40000"] = "1|900,1,1,1" }
  env.ZGV.db.factionrealm.LastScan = Fx.NOW - 60
  A.Zygor.Sync({ now = true })
  H.eq(A.Zygor.Series("40000"), nil, "an item with nothing in the window is forgotten")
end)

test("old copies for other factions and realms are cleared out too", function()
  local A = load()
  A.db.zygor.realms["Alliance - TestRealm"] = { ["3797"] = "1800|900,1800,1800,5", ["12803"] = "1|1004,1,1,1" }
  A.db.zygor.scans["Alliance - TestRealm"] = Fx.NOW - 100 * 86400
  A.db.zygor.realms["Horde - Elsewhere"] = { ["1"] = "1|900,1,1,1" }
  A.db.zygor.scans["Horde - Elsewhere"] = 5
  A.db.zygor.seen["Horde - Elsewhere"] = { time = 5, count = 1, sig = "1:1" }
  A.db.zygor.realms["Junk"] = "not a bucket"
  sync(A)
  H.eq(A.db.zygor.realms["Alliance - TestRealm"], { ["12803"] = "1|1004,1,1,1" }, "the stale item went, the recent one stayed")
  H.eq(A.db.zygor.realms["Horde - Elsewhere"], nil)
  H.eq(A.db.zygor.scans["Horde - Elsewhere"], nil)
  H.eq(A.db.zygor.seen["Horde - Elsewhere"], nil)
  H.eq(A.db.zygor.realms["Junk"], nil)
  H.truthy(A.db.zygor.realms["Horde - TestRealm"], "this realm's own copy is the one just made")
end)

test("a damaged copy is ignored rather than breaking the item list or the website file", function()
  local A = load()
  sync(A)
  local bucket = A.db.zygor.realms["Horde - TestRealm"]
  bucket["junk"] = "1|5,1,1,"
  bucket["4444"] = "oops"
  bucket["5555"] = "1|1005,1800,1700,3"                 -- low above high
  bucket["6666"] = "1|1006,1,1,1;1005,1,1,1"            -- days out of order
  bucket["7777"] = "99999999999999|1005,1,1,1"          -- a price over the website's limit
  H.nothrows(function() A.Adapter.BuildIndex() end)
  local keys = A.Adapter.Keys()
  for _, key in ipairs(keys) do H.truthy(key ~= "junk", "a key that is not an item") end
  local market = A.Export.Build().market
  for _, key in ipairs({ "junk", "4444", "5555", "6666", "7777" }) do H.eq(market[key], nil, key) end
  H.eq(market["3797"], "1800|1005,1800,1800,13", "the rest is untouched")
  A.db.zygor.realms["Horde - TestRealm"] = "oops"        -- the whole copy is not a table
  H.eq(A.Zygor.Keys(), {})
  H.eq(A.Zygor.Series("3797"), nil)
  A.Zygor.Reset()
  A.db.zygor.realms["Horde - TestRealm"] = "oops"
  H.eq((sync(A)), "done", "and is replaced by a good one on the next copy")
  H.truthy(A.Zygor.Series("3797"))
end)

test("Unpack refuses text the website would refuse", function()
  local A = load()
  H.truthy(A.Export.Unpack("1|1005,1800,1800,3;1006,1,1,"))
  H.eq(A.Export.Unpack("1|1005,1800,1800,3;1004,1,1,1"), nil, "days must ascend")
  H.eq(A.Export.Unpack("1|1005,1800,1800,3;1005,1,1,1"), nil, "and not repeat")
  H.eq(A.Export.Unpack("1|1005,1800,1700,3"), nil, "low above high")
  H.eq(A.Export.Unpack("1|1005,1800,1800,10000001"), nil, "quantity over the limit")
  H.eq(A.Export.Unpack("1|1005,1800,100000000001,3"), nil, "price over the limit")
  H.eq(A.Export.Unpack("100000000001|1005,1,1,1"), nil, "last price over the limit")
  H.eq(A.Export.Unpack("1|7306,1,1,1"), nil, "day over the limit")
end)

-- ---------------------------------------------------------------------------
-- Depth, when Auctionator has newer days
-- ---------------------------------------------------------------------------
test("a Zygor count from before Auctionator's newest day for the item is not recorded", function()
  local A = load({ items = { [12359] = { [10500] = 2 }, [3797] = { [1800] = 3 } }, scan = Fx.NOW - 86400 })   -- day 1004
  sync(A)
  H.eq(A.Depth.Get("12359"), nil, "Auctionator already has day 1005 for it: a count from 1004 could pass for the current one")
  H.eq({ A.Depth.Get("3797") }, { 1800, 3, 3, 1004 }, "nothing newer for this one")
end)

test("a Zygor count from the same day as Auctionator's newest is recorded", function()
  local A = load({ items = { [12359] = { [10500] = 2 } } })
  sync(A)
  H.eq({ A.Depth.Get("12359") }, { 10500, 2, 2, 1005 })
end)

-- ---------------------------------------------------------------------------
-- What counts as an item, a listing and a scan
-- ---------------------------------------------------------------------------
test("Horde and Alliance characters on one realm keep separate copies", function()
  local A, env = load()
  sync(A)
  H.truthy(A.Zygor.Series("3797"))
  env.UnitFactionGroup = function() return "Alliance" end
  H.eq(A.Zygor.Series("3797"), nil, "the Alliance has its own copy, and it is empty")
  H.eq(A.Zygor.Keys(), {})
  H.eq(A.Zygor.LastScan(), nil)
end)

test("only real item ids are copied", function()
  local listing = function() return { [100] = 1 } end
  local A = load({ items = { [0] = listing(), [100000000] = listing(), [5.5] = listing(), [-3] = listing(),
    ["12345"] = listing(), [3797] = { [1800] = 3 } } })
  local _, stats = sync(A)
  H.eq(A.Zygor.Keys(), { "3797" })
  H.eq(stats.items, 1)
end)

test("Summarize wants whole numbers, and caps the quantity at the website's limit", function()
  local A = load()
  H.eq(A.Zygor.Summarize({ [100] = 1.5 }), nil, "half an item")
  H.eq({ A.Zygor.Summarize({ [100] = 6000000, [200] = 6000000 }) }, { 100, 6000000, 10000000 })
end)

test("a snapshot with no items in it is no scan", function()
  local A, env = load()
  env.ZGV.db.factionrealm.gold_scan_data = { today = 1, [1] = {} }
  H.eq(A.Zygor.Read(), nil)
  H.eq((sync(A)), "absent")
end)

test("a stored entry that is not text is swept away by the next copy", function()
  local A, env = load()
  sync(A)
  A.db.zygor.realms["Horde - TestRealm"]["8888"] = 42
  clock.now = Fx.NOW + 86400
  env.ZGV.db.factionrealm.LastScan = clock.now - 3600
  env.ZGV.db.factionrealm.gold_scan_data[1][3797] = { [1750] = 2 }
  H.eq((sync(A)), "done")
  H.eq(A.db.zygor.realms["Horde - TestRealm"]["8888"], nil)
end)

-- ---------------------------------------------------------------------------
-- The whole addon
-- ---------------------------------------------------------------------------
-- Boots the real addon in TOC order with Zygor present (or not).
local function bootZ(opts)
  opts = opts or {}
  local w = world(opts)
  local names = {}
  local itemApi = {
    GetItemInfoInstant = instant,
    GetItemInfo = function(id)
      if UNKNOWN[id] then return nil end
      return names[id] or ("Zygor Item " .. id), "|link|", 1, 10, 0, "t", "s", 20, "", 100000 + id, 0, CLASS[id] or 7, 1
    end,
    RequestLoadItemDataByID = function() end,
    GetItemClassInfo = function(c) return ({ [2] = "Weapon", [4] = "Armor", [7] = "Trade Goods" })[c] end,
    GetItemSubClassInfo = function() return nil end,
  }
  local A, env = Boot.boot({
    fixture = { time = w.time, UnitFactionGroup = w.UnitFactionGroup, GetRealmName = w.GetRealmName, ZGV = w.ZGV },
    env = { C_Item = itemApi },
  })
  return A, env
end

test("at login the addon reads Zygor's scan and its items are priced", function()
  local A, env = bootZ()
  H.eq(A.Controller.PriceOf(3797), nil, "not read yet")
  A.Main.OnLogin()
  env.C_Timer.flush()
  H.eq(A.Controller.PriceOf(3797), 1800)
  H.eq(A.Controller.Variants(3797), { "3797" })
  H.eq(A.Controller.PriceOf(12359), 11240, "Auctionator's items are as they were")
  H.eq(A.Controller.PriceOf(2011), 6095, "the weapon is priced by it too: Zygor's lowest for the id is Auctionator's price for the plain key")
  local onAH, atLowest, fromScan = A.Controller.Depth(3797)
  H.eq({ onAH, atLowest, fromScan }, { 13, 3, true }, "the count at the lowest price comes with it")
end)

-- The case a player met: a trinket (armor) that Auctionator last priced at 24,000 (its day's high) after a scan that had it at
-- 500 earlier the same day, while the Auction House now has it at 6,095. Zygor's newer scan had it, and was ignored because it
-- is armor, so the item showed the old price beside a "last scan" that said it was fresh.
test("a newer Zygor scan updates the price of a piece of gear that Auctionator priced earlier the same day", function()
  local A, env = bootZ()
  local realm = env.AUCTIONATOR_PRICE_DATABASE.TestRealm
  realm["2011"] = { m = 24000, h = { ["1005"] = 24000 }, l = { ["1005"] = 500 }, a = { ["1005"] = 27 } }
  A.Main.OnLogin()
  env.C_Timer.flush()
  H.eq(A.Controller.PriceOf(2011), 6095, "Zygor's scan is newer than Auctionator's, so its price is the last one")
  local day = A.Adapter.GetSeries("2011").days[1]
  H.eq({ day.day, day.low, day.high }, { 1005, 500, 24000 }, "and the day still has its lowest and highest of the scans")
end)

test("logging in with only a Zygor scan, not yet copied, does not say there are no prices", function()
  local A, env = bootZ()
  local realm = env.AUCTIONATOR_PRICE_DATABASE.TestRealm
  for k in pairs(realm) do realm[k] = nil end
  local lines = {}
  env.print = function(msg) lines[#lines + 1] = tostring(msg) end
  A.Main.OnLogin()
  env.C_Timer.flush()
  H.falsy(table.concat(lines, "\n"):find("no prices", 1, true), table.concat(lines, "\n"))
  H.eq(A.Controller.PriceOf(3797), 1800, "Zygor's scan priced it")
end)

test("closing the Auction House after a Zygor scan brings its prices in", function()
  local A, env = bootZ()
  A.Main.OnLogin()
  env.C_Timer.flush()
  env.ZGV.db.factionrealm.LastScan = Fx.NOW - 60
  env.ZGV.db.factionrealm.gold_scan_data[1][3797] = { [1500] = 4 }
  A.Bus.Fire("AH_CLOSED")
  env.C_Timer.flush()
  H.eq(A.Controller.PriceOf(3797), 1500)
end)

test("it waits for Zygor to finish analyzing a scan and then reads it", function()
  local A, env = bootZ()
  A.Main.OnLogin()
  env.C_Timer.flush()
  local reads = 0
  setmetatable(env.ZGV.Gold.Scan, { __index = function(_, k)
    if k == "state" then
      reads = reads + 1
      return reads <= 2 and "SS_ANALYZING" or "SS_IDLE"
    end
  end })
  env.ZGV.Gold.Scan.state = nil
  env.ZGV.db.factionrealm.LastScan = Fx.NOW - 60
  env.ZGV.db.factionrealm.gold_scan_data[1][3797] = { [1500] = 4 }
  A.Bus.Fire("AH_CLOSED")
  env.C_Timer.flush()
  H.eq(A.Controller.PriceOf(3797), 1500)
  H.eq(reads, 3, "twice busy, then read")
end)

test("opening the window picks up a scan made since it was last open", function()
  local A, env = bootZ()
  A.Main.OnLogin()
  env.C_Timer.flush()
  env.ZGV.db.factionrealm.LastScan = Fx.NOW - 60
  env.ZGV.db.factionrealm.gold_scan_data[1][3797] = { [1400] = 2 }
  A.Bus.Fire("WINDOW_SHOWN")
  env.C_Timer.flush()
  H.eq(A.Controller.PriceOf(3797), 1400)
end)

test("the status bar says when the newest scan was Zygor's", function()
  local A, env = bootZ()
  A.Main.OnLogin()
  env.C_Timer.flush()
  H.truthy(plain(A.UI.Status.Text()):find("(zygor)", 1, true), plain(A.UI.Status.Text()))
end)

test("diagnostics say what Zygor contributed", function()
  local A, env = bootZ()
  A.Main.OnLogin()
  env.C_Timer.flush()
  local text = plain(table.concat(A.Debug.Lines(), "\n"))
  H.truthy(text:find("Zygor Guides", 1, true), text)
  H.truthy(text:find("11 items", 1, true), "how many it copied")
  H.truthy(text:find("2 of them weapons and armor", 1, true), "how many of those are gear")
  H.truthy(text:find("1 the game does not know", 1, true), "what it left out")

  local B = bootZ({ noZygor = true })
  B.Main.OnLogin()
  H.truthy(plain(table.concat(B.Debug.Lines(), "\n")):find("Zygor Guides: not installed", 1, true))
end)

test("/atg reset zygor erases what was copied and copies the scan Zygor holds again", function()
  local A, env = bootZ()
  A.Main.OnLogin()
  env.C_Timer.flush()
  H.truthy(A.Zygor.Series("3797"))
  A.Slash.Handle("reset zygor")
  H.truthy(A.Zygor.Series("3797"), "it asks for confirm first")
  A.Slash.Handle("reset zygor confirm")
  env.C_Timer.flush()
  H.eq(A.Controller.PriceOf(3797), 1800, "the scan Zygor holds now is copied again at once")
  A.Zygor.Reset()
  H.eq(A.db.zygor, { realms = {}, scans = {}, seen = {} }, "and Reset on its own leaves nothing")
  H.eq(A.Zygor.Series("3797"), nil)
end)

test("Zygor is optional, and so is Auctionator: no addon is required", function()
  local toc = io.open(H.addonDir .. "/AuctionatorToGo.toc"):read("*a")
  H.eq(toc:match("## Dependencies:%s*([^\r\n]+)"), nil)
  H.truthy(toc:match("## OptionalDeps:[^\r\n]*ZygorGuidesViewerForever"), "loads after Zygor when it is there")
  H.truthy(toc:match("## OptionalDeps:[^\r\n]*Auctionator"), "and after Auctionator")
  local files = Boot.tocFiles()
  local at = {}
  for i, f in ipairs(files) do at[f] = i end
  H.truthy(at["Data/Zygor.lua"], "in the TOC")
  H.truthy(at["Data/Zygor.lua"] > at["Data/Adapter.lua"] and at["Data/Zygor.lua"] < at["Data/Depth.lua"])
end)

test("it stops waiting for a Zygor that never finishes, after a minute", function()
  local A, env = bootZ()
  A.Main.OnLogin()
  env.C_Timer.flush()
  local reads = 0
  setmetatable(env.ZGV.Gold.Scan, { __index = function(_, k)
    if k == "state" then
      reads = reads + 1
      return "SS_ANALYZING"
    end
  end })
  env.ZGV.Gold.Scan.state = nil
  env.ZGV.db.factionrealm.LastScan = Fx.NOW - 60
  env.ZGV.db.factionrealm.gold_scan_data[1][3797] = { [1500] = 4 }
  A.Main.SyncZygor()
  env.C_Timer.flush()
  H.eq(reads, 12, "twelve tries, five seconds apart")
  H.eq(A.Controller.PriceOf(3797), 1800, "and nothing was read")
end)

test("diagnostics say when Zygor is switched off, when only an earlier copy is known, and when it has none", function()
  local A, env = bootZ()
  A.Main.OnLogin()
  env.C_Timer.flush()
  A.db.settings.zygor = false
  H.truthy(plain(A.Zygor.DebugLine()):find("switched off", 1, true))
  A.db.settings.zygor = true
  A.Zygor.last = nil                                    -- as after a /reload: the copy is in the file, none made yet this session
  H.truthy(plain(A.Zygor.DebugLine()):find("using the scan of", 1, true))
  A.Zygor.Reset()
  H.truthy(plain(A.Zygor.DebugLine()):find("no Auction House scan of its own found yet", 1, true))
end)

test("the status strip's tooltip lists the Zygor scan", function()
  local A, env = bootZ()
  A.Main.OnLogin()
  env.C_Timer.flush()
  local win = Boot.open(A, env)
  local lines = {}
  env.GameTooltip.AddDoubleLine = function(_, left) lines[#lines + 1] = left end
  for _, child in ipairs(win.statusBar.__children) do Stub.fire(child, "OnEnter") end
  local text = table.concat(lines, "\n")
  H.truthy(text:find("Last Zygor Guides scan", 1, true), text)
  H.truthy(text:find("Last browse scan", 1, true), "Auctionator's own lines are still there")
end)

test("the report says what Zygor's own table holds, what the last check answered, and what Auctionator To Go has copied", function()
  local A, env = bootZ()
  A.Main.OnLogin()
  env.C_Timer.flush()
  local text = plain(table.concat(A.Debug.Lines(), "\n"))
  H.truthy(text:find("Zygor's own table: scan time", 1, true), text)
  H.truthy(text:find("12 items, scan state SS_IDLE", 1, true), "what Zygor holds and what it is doing")
  H.truthy(text:find("Last check: done at", 1, true), "what the last check answered")
  H.truthy(text:find("Auctionator To Go's copy for Horde - TestRealm: 11 items", 1, true), "what Auctionator To Go has copied, and for which faction")

  env.ZGV.db.factionrealm.LastScan = Fx.NOW - 60             -- a newer time over the very same table
  H.eq((A.Zygor.Sync({})), "unchanged")
  H.truthy(plain(table.concat(A.Debug.Lines(), "\n")):find("Last check: unchanged at", 1, true), "and when it declined")

  env.ZGV_IMPORT_HOURLY_TIME = Fx.NOW - 3600
  H.truthy(plain(table.concat(A.Debug.Lines(), "\n")):find(", hourly import ", 1, true), "an hourly import is shown")
end)

test("without Zygor the report has one line about it", function()
  local A = bootZ({ noZygor = true })
  H.eq(#A.Zygor.DebugLines(), 1)
end)

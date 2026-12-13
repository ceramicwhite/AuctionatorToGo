local H = require("harness")
local Fx = require("fixtures")
local test = H.test

local function load(overrides)
  local A = H.newA({ "Core/Init.lua", "Data/Adapter.lua" }, Fx.env(overrides))
  return A.Adapter, A
end

test("ParseKey handles plain, gear, legacy gear, pets and garbage", function()
  local Ad = load()
  local id, variant = Ad.ParseKey("12359")
  H.eq(id, 12359); H.eq(variant, nil)
  id, variant = Ad.ParseKey("g:19019:60")
  H.eq(id, 19019); H.eq(variant, "g:60")
  id, variant = Ad.ParseKey("gr:15001:of the Eagle")
  H.eq(id, 15001); H.eq(variant, "gr:of the Eagle")
  H.eq(Ad.ParseKey("p:1234"), nil)
  H.eq(Ad.ParseKey("garbage"), nil)
  H.eq(Ad.ParseKey("abc:5"), nil)
  H.eq(Ad.ParseKey(nil), nil)
  H.eq(Ad.ParseKey(42), nil)
end)

test("IsReady and RealmData follow Auctionator state", function()
  local Ad = load()
  H.truthy(Ad.IsReady())
  H.truthy(Ad.RealmData()["12359"])

  local notLoaded = load({ Auctionator = { State = { Loaded = false } } })
  H.falsy(notLoaded.IsReady())

  H.eq(notLoaded.BuildIndex().count, 0, "index of nothing is empty, not an error")

  -- no Auctionator at all is another matter: nothing to wait for (Data/ScanStore.lua and Zygor's copy are the sources)
  local none = load({ Auctionator = false })
  H.falsy(none.Installed())
  H.truthy(none.IsReady())
  H.eq(none.RealmData(), nil)
  H.eq(none.BuildIndex().count, 0)
end)

test("RealmData falls back to the saved variable and ignores serialized strings", function()
  local env = Fx.env()
  env.Auctionator.Database = nil
  local A = H.newA({ "Core/Init.lua", "Data/Adapter.lua" }, env)
  H.truthy(A.Adapter.RealmData()["12359"], "falls back to AUCTIONATOR_PRICE_DATABASE[realm]")
  env.AUCTIONATOR_PRICE_DATABASE.TestRealm = "CBORBLOB"
  H.eq(A.Adapter.RealmData(), nil)
end)

test("empty price database (no_price_database option) is ready but empty", function()
  local Ad = load({ Auctionator = { State = { Loaded = true, CurrentRealm = "R" }, Database = { db = {} } } })
  H.truthy(Ad.IsReady())
  H.eq(Ad.BuildIndex().count, 0)
end)

test("BuildIndex groups variants under the base item and skips junk", function()
  local Ad = load()
  local index = Ad.BuildIndex()
  H.eq(index.count, 5, "12359, 10620, 12363, 19019, 15001")
  H.eq(index.items[19019].base, "19019")
  H.eq(index.items[19019].keys, { "19019", "g:19019:60" })
  H.eq(index.items[15001].base, nil, "only a legacy suffix key exists")
  H.eq(index.items[15001].keys, { "gr:15001:of the Eagle" })
  H.eq(index.items[1234], nil, "pets skipped")
end)

test("GetSeries returns ascending numeric days with low/high/qty", function()
  local Ad = load()
  local s = Ad.GetSeries("12359")
  H.eq(s.key, "12359")
  H.eq(s.last, 11240)
  H.eq(#s.days, 5)
  H.eq(s.days[1], { day = 1000, low = 11000, high = 11500, qty = 40 })
  H.eq(s.days[2], { day = 1001, low = 11300, high = 11300, qty = 35 }, "low falls back to high")
  H.eq(s.days[5].day, 1005)
  for i = 2, #s.days do H.truthy(s.days[i].day > s.days[i - 1].day, "ascending") end
end)

test("GetSeries copes with missing quantity, single day, and unknown keys", function()
  local Ad = load()
  local old = Ad.GetSeries("10620")
  H.eq(old.days[1].qty, nil)
  H.eq(#old.days, 2)
  H.eq(#Ad.GetSeries("12363").days, 1)
  H.eq(Ad.GetSeries("999999"), nil)
  H.eq(#Ad.GetSeries("garbage").days, 0, "a last price with no days is still a series")
  local empty = load({ Auctionator = {
    State = { Loaded = true, CurrentRealm = "R" },
    Database = { db = { ["7"] = { h = {}, l = {}, a = {} } } },
  } })
  H.eq(empty.GetSeries("7"), nil, "no days and no price is nothing")
end)

test("GetSeries accepts numeric day keys as well as strings", function()
  local Ad = load({ Auctionator = {
    State = { Loaded = true, CurrentRealm = "R" },
    Database = { db = { ["5"] = { m = 9, h = { [1000] = 9 }, l = {}, a = { [1000] = 2 } } } },
  } })
  local s = Ad.GetSeries("5")
  H.eq(s.days[1], { day = 1000, low = 9, high = 9, qty = 2 })
end)

test("day/time conversion round-trips and uses Auctionator's day zero", function()
  local Ad = load()
  H.eq(Ad.DayToTime(0), Fx.DAY0)
  H.eq(Ad.DayToTime(1005), Fx.DAY0 + 1005 * 86400)
  H.eq(Ad.TimeToDay(Fx.NOW), 1005)
  H.eq(Ad.Today(), 1005)
end)

test("LastScan takes the newest scan timestamp and names its kind", function()
  local Ad = load()
  local scan = Ad.LastScan()
  H.eq(scan.time, Fx.NOW - 7200)
  H.eq(scan.kind, "browse")
  H.eq(scan.browse, Fx.NOW - 7200)
  H.eq(scan.full, Fx.NOW - 3 * 86400)

  local fullNewest = load({ AUCTIONATOR_SAVEDVARS = { TimeOfLastReplicateScan = Fx.NOW - 60, TimeOfLastBrowseScan = Fx.NOW - 999 } })
  H.eq(fullNewest.LastScan().kind, "full")
end)

test("LastScan falls back to the newest data day, then to nothing", function()
  local Ad = load({ AUCTIONATOR_SAVEDVARS = {} })
  local scan = Ad.LastScan(1005)
  H.eq(scan.kind, "data")
  H.eq(scan.time, Fx.DAY0 + 1005 * 86400)
  local none = Ad.LastScan(nil)
  H.eq(none.time, nil)
  H.eq(none.kind, nil)
end)

test("PostingHistory merges an item's keys and sorts by time", function()
  local Ad = load()
  local rows = Ad.PostingHistory(12359)
  H.eq(#rows, 2)
  H.truthy(rows[1].time <= rows[2].time)
  H.eq(rows[2].price, 11900)
  H.eq(rows[2].quantity, 20)
  local gear = Ad.PostingHistory(19019)
  H.eq(#gear, 1, "g: variant keys count for the base item")
  H.eq(Ad.PostingHistory(1), {})
end)

test("PostingHistory tolerates a missing table", function()
  local Ad = load({ AUCTIONATOR_POSTING_HISTORY = false })
  H.eq(Ad.PostingHistory(12359), {})
end)

test("ShoppingLists returns valid lists only", function()
  local Ad = load()
  local lists = Ad.ShoppingLists()
  H.eq(#lists, 2)
  H.eq(lists[1].name, "Smithing")
  H.eq(lists[1].items, { '"Thorium Bar";;;;;;;;;;;;;;', "Arcane Crystal" }, "non-string entries dropped")
  H.eq(load({ AUCTIONATOR_SHOPPING_LISTS = false }).ShoppingLists(), {})
end)

test("ParseSearchTerm splits Auctionator's advanced search strings", function()
  local Ad = load()
  H.eq(Ad.ParseSearchTerm('"Thorium Bar";;;;;;;;;;;;;;'), { query = "Thorium Bar", exact = true })
  H.eq(Ad.ParseSearchTerm("Arcane Crystal"), { query = "Arcane Crystal", exact = false })
  H.eq(Ad.ParseSearchTerm(""), { query = "", exact = false })
end)

test("HistoryDays reads Auctionator config with a default of 21", function()
  H.eq(load().HistoryDays(), 21)
  H.eq(load({ Auctionator = { State = { Loaded = true } } }).HistoryDays(), 21)
  local custom = load({ Auctionator = {
    State = { Loaded = true },
    Config = { Options = { PRICE_HISTORY_DAYS = "price_history_days" }, Get = function() return 45 end },
  } })
  H.eq(custom.HistoryDays(), 45)
end)

test("Realm name comes from Auctionator state", function()
  H.eq(load().Realm(), "TestRealm")
  H.eq(load({ Auctionator = false, GetRealmName = function() return "Fallback" end }).Realm(), "Fallback")
end)

-- With no Auctionator the name is worked out the way Auctionator works it out, so the prices of a player who installs or removes
-- Auctionator stay in the same market, and the saved-file copy names the same one.
test("without Auctionator, on Forever and Classic the realm is the realm's name and the faction, as in Auctionator's legacy source", function()
  local function world(faction)
    return load({
      Auctionator = false,
      WOW_PROJECT_ID = 19, WOW_PROJECT_MAINLINE = 1,            -- not retail
      GetRealmName = function() return "PvP" end,
      UnitFactionGroup = function() return faction end,
      -- (the retail names are not what this client gets)
      RegionalUniqueNamesEnabled = function() return true end,
      GetNormalizedRealmName = function() return "Other" end,
    })
  end
  H.eq(world("Horde").Realm(), "PvP Horde", "what a debug report from the Forever client shows Auctionator calling it")
  H.eq(world("Alliance").Realm(), "PvP Alliance")
end)

-- The Forever client's debug report: GetRealmName() is EMPTY there (the realm line read "realm , faction Horde"), regional unique names
-- are on, and Auctionator's market is called "PvP Horde": the ruleset and the faction.
local function forever(active, faction, realmName)
  return load({
    Auctionator = false,
    WOW_PROJECT_ID = 18, WOW_PROJECT_MAINLINE = 1,
    GetRealmName = function() return realmName or "" end,
    UnitFactionGroup = function() return faction end,
    RegionalUniqueNamesEnabled = function() return true end,
    Enum = { GameRule = { PvPRuleset = 1, RPRuleset = 2, HardcoreRuleset = 3 } },
    C_GameRules = { IsGameRuleActive = function(rule) return rule == active end },
  })
end

test("on the Forever client, where the realm name is empty, the realm is the ruleset and the faction: \"PvP Horde\"", function()
  H.eq(forever(1, "Horde").Realm(), "PvP Horde")
  H.eq(forever(1, "Alliance").Realm(), "PvP Alliance")
  H.eq(forever(2, "Horde").Realm(), "RP Horde")
  H.eq(forever(3, "Horde").Realm(), "HC Horde")
  H.eq(forever(99, "Horde").Realm(), "PvE Horde", "no special ruleset")
end)

test("on Forever the ruleset wins over a realm name the game might give", function()
  H.eq(forever(1, "Horde", "Whatever").Realm(), "PvP Horde")
end)

test("on Forever with no faction yet the name is the ruleset alone, not remembered, and then with it", function()
  local faction = nil
  local Ad = load({
    Auctionator = false,
    WOW_PROJECT_ID = 19, WOW_PROJECT_MAINLINE = 1,
    GetRealmName = function() return "" end,
    UnitFactionGroup = function() return faction end,
    RegionalUniqueNamesEnabled = function() return true end,
    Enum = { GameRule = { PvPRuleset = 1 } },
    C_GameRules = { IsGameRuleActive = function(rule) return rule == 1 end },
  })
  H.eq(Ad.Realm(), "PvP", "early in the load")
  faction = "Horde"
  H.eq(Ad.Realm(), "PvP Horde")
  faction = "Alliance"
  H.eq(Ad.Realm(), "PvP Horde", "and it is remembered")
end)

test("on a client with no regional names and no realm name there is no realm to name, and no error", function()
  local Ad = load({
    Auctionator = false,
    WOW_PROJECT_ID = 19, WOW_PROJECT_MAINLINE = 1,
    GetRealmName = function() return "" end,
    UnitFactionGroup = function() return "Horde" end,
  })
  H.eq(Ad.Realm(), nil)
  local Bd = load({
    Auctionator = false,
    WOW_PROJECT_ID = 19, WOW_PROJECT_MAINLINE = 1,
    GetRealmName = function() return "Some Realm" end,
    UnitFactionGroup = function() return "Horde" end,
  })
  H.eq(Bd.Realm(), "Some Realm Horde", "the realm name and the faction, where the game has a realm name")
end)

test("without Auctionator on retail the realm is the ruleset where names are unique, as in Auctionator's modern source", function()
  local function world(active)
    return load({
      Auctionator = false,
      WOW_PROJECT_ID = 1, WOW_PROJECT_MAINLINE = 1,
      GetRealmName = function() return "Some Unique Name" end,
      RegionalUniqueNamesEnabled = function() return true end,
      Enum = { GameRule = { PvPRuleset = 1, RPRuleset = 2, HardcoreRuleset = 3 } },
      C_GameRules = { IsGameRuleActive = function(rule) return rule == active end },
    })
  end
  H.eq(world(1).Realm(), "PvP")
  H.eq(world(2).Realm(), "RP")
  H.eq(world(3).Realm(), "HC")
  H.eq(world(99).Realm(), "PvE", "no special ruleset")
end)

test("without Auctionator on retail, connected realms share the first of them in sorted order", function()
  local function world(connected)
    return load({
      Auctionator = false,
      WOW_PROJECT_ID = 1, WOW_PROJECT_MAINLINE = 1,
      GetRealmName = function() return "Spaced Realm" end,
      GetNormalizedRealmName = function() return "SpacedRealm" end,
      GetAutoCompleteRealms = function() return connected end,
    })
  end
  H.eq(world({ "Zed", "Alpha", "Mid" }).Realm(), "Alpha")
  H.eq(world({}).Realm(), "SpacedRealm", "not connected: the normalized name")
  local connected = { "Zed", "Alpha" }
  local Ad = world(connected)
  Ad.Realm()
  H.eq(connected, { "Zed", "Alpha" }, "the game's list is not reordered")
end)

test("the realm is worked out once the game can say it, and remembered after that", function()
  local calls, faction = 0, nil
  local Ad = load({
    Auctionator = false,
    GetRealmName = function() calls = calls + 1; return "PvP" end,
    UnitFactionGroup = function() return faction end,
  })
  H.eq(Ad.Realm(), "PvP", "before the game has a faction, the plain name")
  faction = "Horde"
  H.eq(Ad.Realm(), "PvP Horde")
  local before = calls
  Ad.Realm(); Ad.Realm()
  H.eq(calls, before, "then it is remembered: the Adapter asks for it once per item")
end)

test("AllPostings lists every posting with its item id, skipping junk keys", function()
  local Ad = load({ AUCTIONATOR_POSTING_HISTORY = {
    ["__dbversion"] = 1,
    ["12359"] = { { price = 11900, quantity = 20, time = 100 }, { price = 12100, quantity = 5, time = 50 } },
    ["g:19019:60"] = { { price = 5300000, quantity = 1, time = 70 } },
    ["p:7"] = { { price = 1, quantity = 1, time = 1 } },
    ["999"] = "not a table",
  } })
  local rows = Ad.AllPostings()
  H.eq(#rows, 3)
  H.eq({ rows[1].itemID, rows[1].time }, { 12359, 50 }, "sorted by time")
  H.eq({ rows[2].itemID, rows[2].price, rows[2].quantity }, { 19019, 5300000, 1 })
  H.eq(rows[3].price, 11900)
  H.eq(load({ AUCTIONATOR_POSTING_HISTORY = false }).AllPostings(), {})
end)

-- The name of the market for keeping things apart, which is only given once it is settled: a long-term price history filed under a
-- name that later turns out to be another one (the ruleset without its faction, early in the load) would be lost to the real market.
test("SettledRealm is Auctionator's own name, and without Auctionator the name once the game gave it in full", function()
  H.eq(load().SettledRealm(), "TestRealm")
  local faction = nil
  local Ad = load({
    Auctionator = false,
    WOW_PROJECT_ID = 19, WOW_PROJECT_MAINLINE = 1,
    GetRealmName = function() return "" end,
    UnitFactionGroup = function() return faction end,
    RegionalUniqueNamesEnabled = function() return true end,
    Enum = { GameRule = { PvPRuleset = 1 } },
    C_GameRules = { IsGameRuleActive = function(rule) return rule == 1 end },
  })
  H.eq(Ad.SettledRealm(), nil, "early in the load: the ruleset alone is a name, not the market")
  H.eq(Ad.Realm(), "PvP", "(Realm still answers, for what does not mind)")
  faction = "Horde"
  H.eq(Ad.SettledRealm(), "PvP Horde")
  faction = "Alliance"
  H.eq(Ad.SettledRealm(), "PvP Horde", "and it stays")
  H.eq(load({ Auctionator = false, GetRealmName = function() return "" end }).SettledRealm(), nil, "nothing to name it by")
end)

local H = require("harness")
local Boot = require("boot_ui")
local Fx = require("fixtures")
local test = H.test

-- The "Other AHs" tab: an item's price on the player's other Auction Houses, read from what Auctionator and the own scan already keep
-- for them. Read only. Checked against stand-ins: the game's CBOR reader has only a stand-in here.

local function entry(low, day, qty)
  return { m = low, h = { [tostring(day)] = low }, l = {}, a = { [tostring(day)] = qty } }
end

local function boot(extra)
  local A, env = Boot.boot()
  local db = env.AUCTIONATOR_PRICE_DATABASE
  db.__dbversion = 8
  for k, v in pairs(extra or {}) do db[k] = v end
  return A, env
end

test("an item's price on each other Auction House, cheapest first, without the one being played", function()
  local A = boot({
    ["PvP Horde"] = { ["12359"] = entry(9000, 1003, 7) },
    ["PvE Alliance"] = { ["12359"] = entry(8000, 1005, 2) },
    ["RP Alliance"] = { ["10620"] = entry(1, 1005, 1) },      -- has no price for this item
  })
  local rows = A.Adapter.OtherMarkets("12359")
  H.eq(#rows, 2)
  H.eq({ rows[1].market, rows[1].price, rows[1].qty, rows[1].age }, { "PvE Alliance", 8000, 2, 0 })
  H.eq({ rows[2].market, rows[2].price, rows[2].qty, rows[2].age }, { "PvP Horde", 9000, 7, 2 })
end)

test("a market Auctionator keeps packed is read without unpacking it in Auctionator's table", function()
  local A, env = boot({ ["PvP Horde"] = "packed" })
  env.C_EncodingUtil = { DeserializeCBOR = function(raw)
    assert(raw == "packed")
    return { ["12359"] = entry(9000, 1005, 7) }
  end }
  H.eq(A.Adapter.OtherMarkets("12359")[1].price, 9000)
  H.eq(env.AUCTIONATOR_PRICE_DATABASE["PvP Horde"], "packed", "left as Auctionator had it")
end)

test("a market that cannot be unpacked is left out, and the own scan's other markets count too", function()
  local A, env = boot({ ["PvP Horde"] = "broken" })
  env.C_EncodingUtil = { DeserializeCBOR = function() error("bad") end }
  A.db.scan = { realms = { ["Alliance - PvE Alliance"] = { ["12359"] = A.Export.Pack({ last = 7000, days = { { day = 1004, low = 7000, high = 7000, qty = 3 } } }) } } }
  local rows = A.Adapter.OtherMarkets("12359")
  H.eq(#rows, 1)
  H.eq({ rows[1].market, rows[1].price }, { "PvE Alliance", 7000 })
end)

test("the item view has the tab, lists the markets and says so when there are none", function()
  local A, env = boot({ ["PvP Horde"] = { ["12359"] = entry(9000, 1005, 7) } })
  local iv = Boot.open(A, env).itemView
  A.Controller.Select(12359)
  env.C_Timer.flush()
  iv.tabs:Select("markets")
  H.eq(#iv.markets.table.list.data, 1)
  H.falsy(iv.markets.empty:IsShown())
  A.Controller.Select(12363)
  env.C_Timer.flush()
  H.truthy(iv.markets.empty:IsShown())
end)

test("a market with a last price and no daily history is listed, its age unknown", function()
  local A = boot({ ["PvP Horde"] = { ["12359"] = { m = 9000, h = {}, l = {}, a = {} } } })
  local rows = A.Adapter.OtherMarkets("12359")
  H.eq(#rows, 1)
  H.eq(rows[1].price, 9000)
  H.eq(rows[1].age, nil)
end)

test("packed markets are unpacked one at a time, once each, and again only when the packed text changes", function()
  local A, env = boot({ ["PvP Horde"] = "a", ["PvE Alliance"] = "b" })
  local calls = 0
  env.C_EncodingUtil = { DeserializeCBOR = function(raw)
    calls = calls + 1
    return { ["12359"] = entry(raw == "a" and 9000 or raw == "b" and 8000 or 100, 1005, 1) }
  end }
  local iv = Boot.open(A, env).itemView
  A.Controller.Select(12359)
  env.C_Timer.flush()
  iv.tabs:Select("markets")
  H.eq(calls, 1, "one market this frame")
  env.C_Timer.flush()
  H.eq(calls, 2)
  H.eq(#iv.markets.table.list.data, 2)
  A.Adapter.OtherMarkets("12359")
  H.eq(calls, 2, "kept for the session")
  env.AUCTIONATOR_PRICE_DATABASE["PvP Horde"] = "c"
  H.eq(A.Adapter.OtherMarkets("12359")[1].price, 100)
  H.eq(calls, 3)
end)

test("LibCBOR unpacks where the game has no reader, and a market that fails is logged once", function()
  local A, env = boot({ ["PvP Horde"] = "a" })
  env.C_EncodingUtil = nil
  env.LibStub = function() return { Deserialize = function() return { ["12359"] = entry(9000, 1005, 1) } end } end
  H.eq(A.Adapter.OtherMarkets("12359")[1].price, 9000)

  local B, benv = boot({ ["PvP Horde"] = "broken" })
  benv.C_EncodingUtil = { DeserializeCBOR = function() error("bad bytes") end }
  local logged = {}
  B.LogError = function(where) logged[#logged + 1] = where end
  B.Adapter.OtherMarkets("12359")
  B.Adapter.OtherMarkets("12359")
  H.eq(logged, { "Adapter.OtherMarkets" })
  H.eq(B.Adapter.OtherMarketCount(), 1)
end)

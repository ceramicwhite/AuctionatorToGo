local H = require("harness")
local Boot = require("boot_ui")
local test = H.test

-- "Switch AH": the lists, charts and prices show another Auction House's saved prices, read only. Nothing of the viewed market is
-- kept as the player's own. Checked against stand-ins for the game.

local function entry(low, day, qty)
  return { m = low, h = { [tostring(day)] = low }, l = {}, a = { [tostring(day)] = qty } }
end

local function boot(extra)
  local A, env = Boot.boot()
  local db = env.AUCTIONATOR_PRICE_DATABASE
  db.__dbversion = 8
  for k, v in pairs(extra or { ["PvE Alliance"] = { ["12359"] = entry(8000, 1005, 2) } }) do db[k] = v end
  return A, env
end

local function view(A, env, market)
  A.Controller.View(market)
  env.C_Timer.flush()
end

test("the lists and prices are the viewed market's, and come back", function()
  local A, env = boot()
  local home = A.Controller.PriceOf(12359)
  local count = #A.Controller.ids
  H.eq(A.Adapter.Markets(), { "PvE Alliance" })
  view(A, env, "PvE Alliance")
  H.eq(A.Adapter.Viewing(), "PvE Alliance")
  H.eq(A.Controller.ids, { 12359 })
  H.eq(A.Controller.PriceOf(12359), 8000)
  H.eq(A.Controller.Series(12359).merged.days[1].low, 8000)
  H.eq(#A.Controller.Series(12359).merged.days, 1, "none of the home market's long history")
  view(A, env, nil)
  H.eq(A.Adapter.Viewing(), nil)
  H.eq(#A.Controller.ids, count)
  H.eq(A.Controller.PriceOf(12359), home)
end)

test("what is kept or saved stays the player's own market's while another is viewed", function()
  local A, env = boot()
  local home = A.Controller.PriceOf(12359)
  local keys = #A.Adapter.Keys()
  local observed = 0
  A.Discovery.Observe = function() observed = observed + 1 end
  view(A, env, "PvE Alliance")
  A.Main.OnDataReloaded()
  H.eq(observed, 0)
  H.eq(#A.Adapter.Keys(), keys)
  H.eq(A.Controller.OwnPriceOf(12359), home)
  H.eq(A.Sold.ForItem(12359), nil)
  local _, atLow, fromScan = A.Controller.Depth(12359)
  H.eq({ atLow, fromScan }, { nil, false })
  H.truthy(A.Tooltip.LinesFor(12359, 1)[1].left:find("PvE Alliance", 1, true))
end)

test("a packed market and the own scan's market can be viewed", function()
  local A, env = boot({ ["PvP Horde"] = "packed" })
  env.C_EncodingUtil = { DeserializeCBOR = function() return { ["12359"] = entry(9000, 1003, 7) } end }
  A.db.scan = { realms = { ["Alliance - PvE Alliance"] = { ["10620"] = A.Export.Pack({ last = 70, days = { { day = 1004, low = 70, high = 70, qty = 3 } } }) } } }
  view(A, env, "PvP Horde")
  H.eq(A.Controller.PriceOf(12359), 9000)
  H.eq(env.AUCTIONATOR_PRICE_DATABASE["PvP Horde"], "packed", "left as Auctionator had it")
  view(A, env, "PvE Alliance")
  H.eq(A.Controller.PriceOf(10620), 70)
end)

test("the Other AHs tab lists the home market while another is viewed, not the viewed one", function()
  local A, env = boot()
  local home = A.Adapter.SettledRealm()
  view(A, env, "PvE Alliance")
  local rows = A.Adapter.OtherMarkets("12359")
  H.eq(#rows, 1)
  H.eq(rows[1].market, home)
end)

test("the window's Switch AH button switches, and closing the window or opening the Auction House goes back", function()
  local A, env = boot()
  local win = Boot.open(A, env)
  H.truthy(win.marketButton:IsShown())
  win.marketButton:Click()
  H.truthy(win.marketList:IsOpen())
  win.marketList.rows[2]:Click()
  env.C_Timer.flush()
  H.eq(A.Adapter.Viewing(), "PvE Alliance")
  H.truthy(win.statusText:GetText():find("PvE Alliance", 1, true))
  A.FireEvent("AUCTION_HOUSE_SHOW")
  env.C_Timer.flush()
  H.eq(A.Adapter.Viewing(), nil)
  view(A, env, "PvE Alliance")
  win:Hide()
  env.C_Timer.flush()
  H.eq(A.Adapter.Viewing(), nil)
end)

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

test("a deal look still running when the view changes announces nothing", function()
  local A, env = boot()
  local ids = {}
  for i = 1, 5 do ids[i] = i end
  A.RunBudgeted = function(i, _, _, _, fn) fn(i); return i + 1 end      -- one item a frame
  local finished = false
  A.Deals.Find({ ids = ids, summary = function() end, depth = function() end, vendor = function() end }, function() finished = true end)
  A.Controller.View("PvE Alliance")
  env.C_Timer.flush()
  H.falsy(finished)
end)

test("the Auctioneer's newer open event goes back too", function()
  local A, env = boot()
  env.Enum = { PlayerInteractionType = { Auctioneer = 21 } }
  Boot.open(A, env)
  view(A, env, "PvE Alliance")
  A.FireEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 21)
  H.eq(A.Adapter.Viewing(), nil)
end)

test("an item the viewed market lacks keeps its own price, and viewed-only items are not saved", function()
  local A, env = boot({ ["PvE Alliance"] = { ["999999"] = entry(5, 1005, 1) } })
  local home = A.Controller.PriceOf(12359)
  view(A, env, "PvE Alliance")
  H.eq(A.Controller.OwnPriceOf(12359), home)
  H.truthy(A.Items.Volatile(999999))
  view(A, env, nil)
  H.truthy(A.Items.Volatile(999999), "a name that arrives after switching back is not kept either")
  H.falsy(A.Items.Volatile(12359))
end)

test("New finds and Activity's price now are left blank, and a market that cannot be read says so", function()
  local A, env = boot({ ["PvE Alliance"] = { ["999999"] = entry(5, 1005, 1) }, ["PvP Horde"] = "broken" })
  A.Ledger.Recent = function() return { { itemID = 999999, kind = "sold", qty = 1, unit = 10, time = 0 } } end
  view(A, env, "PvE Alliance")
  H.eq(#A.Overview.Rows("newfinds"), 0)
  H.eq(A.Overview.Rows("activity")[1].vsNow, nil)
  env.C_EncodingUtil = { DeserializeCBOR = function() error("bad") end }
  view(A, env, "PvP Horde")
  H.truthy(A.Controller.NoPricesMessage():find("PvP Horde", 1, true))
end)

test("a home item that has only a gear version keeps its price while another market is viewed", function()
  local A, env = boot()
  H.eq(A.Controller.OwnPriceOf(15001), 900)
  view(A, env, "PvE Alliance")
  H.eq(A.Controller.OwnPriceOf(15001), 900)
end)

test("a chart version the viewed market lacks is dropped, and alert lines stay off", function()
  local A, env = boot({ ["PvE Alliance"] = { ["15001"] = entry(500, 1005, 1) } })
  local iv = Boot.open(A, env).itemView
  A.Controller.Select(15001)
  env.C_Timer.flush()
  A.UI.TabHistory.Update(iv.history, 15001, "gr:15001:of the Eagle")
  view(A, env, "PvE Alliance")
  A.UI.TabHistory.Update(iv.history, 15001)
  H.eq(iv.history.variantKey, nil)
  H.eq(#iv.history.table.list.data, 1)
  A.Alerts.Set(15001, 100, nil)
  A.UI.TabHistory.RefreshAlerts(iv.history)
  H.eq(iv.history.graph.opts.alerts, nil)
end)

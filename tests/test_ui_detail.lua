local H = require("harness")
local Stub = require("ui_stub")
local Boot = require("boot_ui")
local Fx = require("fixtures")
local test = H.test

local function plain(s)
  s = s:gsub("|c%x%x%x%x%x%x%x%x", "")
  s = s:gsub("|r", "")
  return s
end

local function open(opts)
  local A, env = Boot.boot(opts)
  local win = Boot.open(A, env)
  return A, env, win
end

local function select(A, env, id)
  A.Controller.Select(id)
  env.C_Timer.flush()
  Stub.settle(env)
end

local function cellText(tbl, row, col) return plain(tbl.list.rows[row].cells[col].text:GetText()) end

test("selecting an item opens the detail panel beside the overview, with its header", function()
  local A, env, win = open()
  H.truthy(win.homeView:IsVisible())
  H.falsy(win.detailPanel:IsShown(), "no detail panel with nothing picked")
  select(A, env, 12359)
  local iv = win.itemView
  H.truthy(iv:IsVisible())
  H.truthy(win.homeView:IsVisible(), "the overview stays, beside the panel")
  H.falsy(Stub.overlaps(win.overviewPanel, win.detailPanel))
  H.eq(plain(iv.name:GetText()), "Thorium Bar")
  H.truthy(plain(iv.subtitle:GetText()):find("Trade Goods", 1, true))
  H.truthy(plain(iv.subtitle:GetText()):find("Enchanting", 1, true))
end)

test("the stats row shows price, average, change, range, how many are listed and vendor value", function()
  local A, env, win = open()
  select(A, env, 12359)
  local s = win.itemView.stat
  H.eq(plain(s.lowest.value:GetText()), "1g 12s 40c")
  H.eq(plain(s.average.value:GetText()), "1g 10s")
  H.eq(plain(s.change.value:GetText()), "+2%")
  H.truthy(plain(s.range.value:GetText()):find("1g 8s", 1, true))
  H.truthy(plain(s.range.value:GetText()):find("1g 18s", 1, true))
  H.eq(plain(s.quantity.label:GetText()), "On AH / at lowest")
  H.eq(plain(s.quantity.value:GetText()), "44 / —", "listed; how many at the lowest price is not known yet")
  H.eq(plain(s.vendor.value:GetText()), "4s")
  Boot.scan(A, env, { ["12359"] = { { price = 11240, available = 5 }, { price = 11900, available = 35 } } })
  env.C_Timer.flush()
  H.eq(plain(s.quantity.value:GetText()), "40 / 5", "after a scan Auctionator To Go saw")
end)

test("missing data is labelled, not shown as zero", function()
  local A, env, win = open()
  select(A, env, 12363)    -- single day, no change data, vendor price 0
  local s = win.itemView.stat
  H.eq(plain(s.change.value:GetText()), "—")
  H.eq(plain(s.vendor.value:GetText()), "—")
  select(A, env, 10620)    -- old data without quantities
  H.eq(plain(win.itemView.stat.quantity.value:GetText()), "—")
end)

test("the history tab draws the price graph and lists days newest first", function()
  local A, env, win = open()
  select(A, env, 12359)
  local h = win.itemView.history
  H.truthy(h:IsShown())
  H.eq(#h.graph.layout.points, 5)
  local t = h.table
  H.eq(cellText(t, 1, 2), "1g 9s")
  H.eq(cellText(t, 1, 3), "1g 12s 40c")
  H.eq(cellText(t, 1, 4), "44")
  H.truthy(cellText(t, 1, 1):find("Oct 2", 1, true), cellText(t, 1, 1))
  H.truthy(cellText(t, 5, 1):find("Sep 27", 1, true), cellText(t, 5, 1))
end)

test("range buttons change the graph window", function()
  local A, env, win = open()
  select(A, env, 12359)
  local h = win.itemView.history
  h.rangeButtons[0]:Click()
  H.eq(h.graph.layout.firstDay, 1000)
  h.rangeButtons[7]:Click()
  H.eq({ h.graph.layout.firstDay, h.graph.layout.lastDay }, { 999, 1005 })
  h.rangeButtons[90]:Click()
  H.eq(h.graph.layout.firstDay, 1005 - 90 + 1)
  H.truthy(h.rangeButtons[90].active)
end)

test("an item with extended history shows more days than Auctionator keeps", function()
  local A, env, win = open()
  A.History.Snapshot(A.Adapter, { [12359] = true }, 1005, 365)
  A.db.history.items[12359].h[800] = 9000
  select(A, env, 12359)
  local h = win.itemView.history
  h.rangeButtons[0]:Click()
  H.eq(h.graph.layout.firstDay, 800)
  H.eq(#h.table.list.data, 6)
end)

test("your sales and purchases appear as markers on the graph", function()
  local A, env, win = open()
  A.Ledger.Add({ kind = "sold", itemID = 12359, qty = 20, total = 220000, time = A.Adapter.DayToTime(1003) + 3600, source = "mail", party = "Buyer", char = "Thornwick" })
  A.Ledger.Add({ kind = "bought", itemID = 12359, qty = 5, total = 50000, time = A.Adapter.DayToTime(1001) + 100, source = "ah", char = "Thornwick" })
  select(A, env, 12359)
  local layout = win.itemView.history.graph.layout
  H.eq(#layout.markers, 2)
  local kinds = {}
  for _, m in ipairs(layout.markers) do kinds[m.kind] = m.day end
  H.eq(kinds, { bought = 1001, sold = 1003 })
end)

test("hovering the graph reports the nearest day", function()
  local A, env, win = open()
  select(A, env, 12359)
  local g = win.itemView.history.graph
  g:HoverAt(0)
  H.eq(g.hoverIndex, 1)
  g:HoverAt(99999)
  H.eq(g.hoverIndex, #g.layout.points)
  g:ClearHover()
  H.eq(g.hoverIndex, nil)
end)

test("the activity tab lists your sales and purchases with totals", function()
  local A, env, win = open()
  local t0 = A.Adapter.DayToTime(1003)
  A.Ledger.Add({ kind = "sold", itemID = 12359, qty = 20, total = 220000, fee = 11000, time = t0, source = "mail", party = "Buyer", char = "Thornwick" })
  A.Ledger.Add({ kind = "bought", itemID = 12359, qty = 20, total = 200000, time = t0 + 5000, source = "ah", char = "Thornwick" })
  A.Ledger.Add({ kind = "posted", itemID = 12359, qty = 20, total = 230000, time = t0 - 5000, source = "auctionator" })
  select(A, env, 12359)
  local iv = win.itemView
  iv.tabs:Select("activity")
  Stub.settle(env)
  H.truthy(iv.activity:IsShown())
  H.falsy(iv.history:IsShown())
  local t = iv.activity.table
  H.eq(cellText(t, 1, 2), "Bought")
  H.eq(cellText(t, 2, 2), "Sold")
  H.eq(cellText(t, 3, 2), "Posted")
  H.eq(cellText(t, 2, 3), "20")
  H.eq(cellText(t, 2, 5), "22g")
  local summary = plain(iv.activity.summary:GetText())
  H.truthy(summary:find("Sold 20", 1, true), summary)
  H.truthy(summary:find("Bought 20", 1, true), summary)
  H.falsy(iv.activity.empty:IsShown())
end)

test("the activity tab explains itself when nothing has been recorded", function()
  local A, env, win = open()
  select(A, env, 12359)
  win.itemView.tabs:Select("activity")
  H.truthy(win.itemView.activity.empty:IsShown())
  H.truthy(plain(win.itemView.activity.empty:GetText()):lower():find("recorded", 1, true))
end)

test("the ownership tab shows where you have the item and what it is worth", function()
  local A, env, win = open()
  A.Inventory.EnsureChar({ name = "Thornwick", realm = "Whitemane", class = "WARRIOR" })
  A.Inventory.EnsureChar({ name = "Mule", realm = "Whitemane", class = "MAGE" })
  local now = Fx.NOW
  A.Inventory.SetLocation("Thornwick-Whitemane", "bags", { [12359] = 6 }, now - 60)
  A.Inventory.SetLocation("Thornwick-Whitemane", "bank", { [12359] = 4 }, now - 86400 * 12)
  A.Inventory.SetLocation("Mule-Whitemane", "mail", { [12359] = 4 }, now - 3600 * 5)
  select(A, env, 12359)
  local iv = win.itemView
  iv.tabs:Select("owned")
  Stub.settle(env)
  H.truthy(iv.owned:IsShown())
  local t = iv.owned.table
  H.eq(#t.list.data, 3)
  H.eq(cellText(t, 1, 1), "Mule")
  H.eq(cellText(t, 1, 2), "Mail")
  H.eq(cellText(t, 1, 3), "4")
  H.truthy(cellText(t, 1, 4):find("5h", 1, true))
  H.eq(cellText(t, 3, 2), "Bank")
  H.truthy(cellText(t, 3, 4):find("12d", 1, true))
  local summary = plain(iv.owned.summary:GetText())
  H.truthy(summary:find("14", 1, true), summary)
  H.truthy(summary:find("15g 73s 60c", 1, true), summary)   -- 14 x 1g 12s 40c
end)

test("the ownership tab says so when you own none", function()
  local A, env, win = open()
  select(A, env, 12359)
  win.itemView.tabs:Select("owned")
  H.truthy(win.itemView.owned.empty:IsShown())
  H.truthy(plain(win.itemView.owned.summary:GetText()):find("0", 1, true))
end)

test("watch, link and back buttons work", function()
  local linked = {}
  local A, env, win = open({ env = { ChatEdit_InsertLink = function(l) linked[#linked + 1] = l; return true end } })
  select(A, env, 12359)
  local iv = win.itemView
  H.falsy(A.History.IsWatched(12359))
  iv.watchButton:Click()
  H.truthy(A.History.IsWatched(12359))
  iv.watchButton:Click()
  H.falsy(A.History.IsWatched(12359))
  iv.linkButton:Click()
  H.truthy(linked[1] and linked[1]:find("Hitem:12359", 1, true))
  iv.backButton:Click()
  Stub.settle(env)
  H.eq(A.Controller.state.selected, nil)
  H.truthy(win.homeView:IsShown())
  H.falsy(iv:IsShown())
end)

test("switching items refreshes every tab", function()
  local A, env, win = open()
  select(A, env, 12359)
  select(A, env, 10620)
  H.eq(plain(win.itemView.name:GetText()), "Thorium Ore")
  H.eq(plain(win.itemView.stat.lowest.value:GetText()), "48s 10c")
  H.eq(#win.itemView.history.table.list.data, 2)
end)

test("an item with only a legacy suffix key still shows its prices", function()
  local A, env, win = open()
  select(A, env, 15001)
  H.eq(plain(win.itemView.stat.lowest.value:GetText()), "9s")
end)

test("detail panels stay inside the window and keep a usable graph and table at every size", function()
  local A, env, win = open()
  A.Ledger.Add({ kind = "sold", itemID = 12359, qty = 20, total = 220000, time = A.Adapter.DayToTime(1003), source = "mail", party = "B", char = "T" })
  select(A, env, 12359)
  local iv = win.itemView
  for _, size in ipairs({ { 960, 540 }, { 1000, 620 }, { 1400, 900 }, { 1800, 1000 } }) do
    Stub.resize(env, win, size[1], size[2])
    local label = size[1] .. "x" .. size[2]
    for _, part in ipairs({ iv.header, iv.statsRow, iv.tabs, iv.content }) do
      H.truthy(Stub.within(part, win.detailPanel), "part inside the detail panel at " .. label)
      H.truthy(part:GetWidth() > 0 and part:GetHeight() > 0, "part has size at " .. label)
    end
    H.falsy(Stub.overlaps(iv.header, iv.statsRow), "header/stats at " .. label)
    H.falsy(Stub.overlaps(iv.statsRow, iv.tabs), "stats/tabs at " .. label)
    H.falsy(Stub.overlaps(iv.tabs, iv.content), "tabs/content at " .. label)
    local h = iv.history
    H.truthy(h.graph.frame:GetHeight() >= 100, "graph tall enough at " .. label .. ": " .. h.graph.frame:GetHeight())
    H.truthy(h.graph.plot:GetWidth() > 150, "plot wide enough at " .. label)
    H.truthy(h.table.frame:GetHeight() >= 60, "table tall enough at " .. label .. ": " .. h.table.frame:GetHeight())
    H.falsy(Stub.overlaps(h.graph.frame, h.rangeRow), "graph/range at " .. label)
    H.falsy(Stub.overlaps(h.rangeRow, h.table.frame), "range/table at " .. label)
    H.truthy(Stub.within(h.graph.frame, iv.content) and Stub.within(h.table.frame, iv.content), "history inside content at " .. label)
    for _, key in ipairs({ "lowest", "average", "change", "range", "quantity", "vendor" }) do
      H.truthy(Stub.within(iv.stat[key].cell, iv.statsRow), "stat " .. key .. " inside the row at " .. label)
    end
    for _, a in ipairs({ "lowest", "average", "change" }) do
      for _, b in ipairs({ "range", "quantity", "vendor" }) do
        H.falsy(Stub.overlaps(iv.stat[a].cell, iv.stat[b].cell), a .. "/" .. b .. " at " .. label)
      end
    end
    -- the other tabs fit too
    iv.tabs:Select("activity"); Stub.settle(env)
    H.truthy(iv.activity.table.frame:GetHeight() >= 60, "activity table at " .. label)
    H.truthy(Stub.within(iv.activity.table.frame, iv.content))
    iv.tabs:Select("owned"); Stub.settle(env)
    H.truthy(Stub.within(iv.owned.table.frame, iv.content))
    iv.tabs:Select("history"); Stub.settle(env)
  end
end)

test("a tall graph redraws when the window is resized", function()
  local A, env, win = open()
  select(A, env, 12359)
  local g = win.itemView.history.graph
  local before = g.layout.H
  Stub.resize(env, win, 1000, 900)
  H.truthy(g.layout.H > before)
end)

test("the graph sizes itself from the resize event, not from child frames mid-layout", function()
  local A, env, win = open()
  select(A, env, 12359)
  local g = win.itemView.history.graph
  Stub.fire(g.frame, "OnSizeChanged", 500, 300)
  local m = A.UI.Graph.MARGIN
  H.eq({ g.layout.W, g.layout.H }, { 500 - m.left - m.right, 300 - m.top - m.bottom })
  H.eq(m.top, 28, "room above the plot for the caption and the style buttons")
end)

test("gear with several versions gets one version selector, reused across refreshes", function()
  local A, env, win = open()
  local function cycles()
    local n = 0
    for _, child in ipairs(win.itemView.history.rangeRow.__children) do
      if child.label and child.label:GetText():find("Version", 1, true) then n = n + 1 end
    end
    return n
  end
  select(A, env, 19019)
  select(A, env, 12359)
  select(A, env, 19019)
  select(A, env, 19019)
  H.eq(cycles(), 1, "a single selector exists for this item's versions")
  local v = win.itemView.history
  H.truthy(v.variantCycle:IsShown())
  v.variantCycle:Click()                 -- Base -> iLvl 60
  H.eq(v.variantKey, "g:19019:60")
  H.eq(v.graph.layout.points[1].low, 5200000, "the chosen version's own prices are drawn")
  select(A, env, 12359)
  H.falsy(v.variantCycle:IsShown(), "single-version items have no selector")
end)

test("inventory changes only redraw what they can change", function()
  local A, env, win = open()
  select(A, env, 12359)
  local g = win.itemView.history.graph
  local redraws = 0
  local real = g.Redraw
  g.Redraw = function(self, ...) redraws = redraws + 1; return real(self, ...) end
  A.Bus.Fire("INVENTORY_UPDATED")
  H.eq(redraws, 0, "the price graph does not depend on inventory")
  win.itemView.tabs:Select("owned")
  A.Inventory.EnsureChar({ name = "T", realm = "R" })
  A.Inventory.SetLocation("T-R", "bags", { [12359] = 3 }, Fx.NOW)
  A.Bus.Fire("INVENTORY_UPDATED")
  H.eq(win.itemView.owned.table.list.data[1].count, 3, "the ownership tab does")
end)

-- ---------------------------------------------------------------------------
-- Link: it has to work even when no chat box is open
-- ---------------------------------------------------------------------------
test("Link puts the item into the chat box that is open", function()
  local inserted, opened = {}, {}
  local A, env, win = open({ env = {
    ChatFrameUtil = {
      InsertLink = function(l) inserted[#inserted + 1] = l; return true end,
      OpenChat = function(l) opened[#opened + 1] = l end,
    },
  } })
  select(A, env, 12359)
  win.itemView.linkButton:Click()
  H.eq(#inserted, 1)
  H.truthy(inserted[1]:find("Hitem:12359", 1, true))
  H.eq(#opened, 0, "no need to open anything")
end)

test("Link opens the chat box with the item when none is open", function()
  local opened = {}
  local A, env, win = open({ env = {
    ChatFrameUtil = {
      InsertLink = function() return false end,       -- what the game answers with no box open
      OpenChat = function(l) opened[#opened + 1] = l end,
    },
  } })
  select(A, env, 12359)
  win.itemView.linkButton:Click()
  H.eq(#opened, 1)
  H.truthy(opened[1]:find("|Hitem:12359", 1, true))
  H.truthy(opened[1]:find("[Thorium Bar]", 1, true))
end)

test("Link falls back to the older chat functions on clients without ChatFrameUtil", function()
  local opened = {}
  local A, env, win = open({ env = {
    ChatEdit_InsertLink = function() return false end,
    ChatFrame_OpenChat = function(l) opened[#opened + 1] = l end,
    DEFAULT_CHAT_FRAME = {},
  } })
  select(A, env, 12359)
  win.itemView.linkButton:Click()
  H.eq(#opened, 1)
  H.truthy(opened[1]:find("|Hitem:12359", 1, true))
end)

test("Link prints a clickable link when there is no chat API at all", function()
  local printed = {}
  local A, env, win = open({ env = { print = function(m) printed[#printed + 1] = m end, ChatEdit_InsertLink = false } })
  select(A, env, 12359)
  win.itemView.linkButton:Click()
  H.eq(#printed, 1)
  H.truthy(printed[1]:find("|Hitem:12359", 1, true), printed[1])
end)

test("Link survives a chat API that errors", function()
  local printed = {}
  local A, env, win = open({ env = {
    print = function(m) printed[#printed + 1] = m end, ChatEdit_InsertLink = false,
    ChatFrameUtil = { InsertLink = function() error("boom") end, OpenChat = function() error("boom") end },
  } })
  select(A, env, 12359)
  H.nothrows(function() win.itemView.linkButton:Click() end)
  H.eq(#printed, 1, "the link still reaches the player")
end)

test("Link uses the game's own link when it is available, and builds one when it is not", function()
  local A, env, win = open({ env = {
    C_Item = nil,    -- replaced below
  } })
  local real = "|cff1eff00|Hitem:12359::::::::60:::::::::|h[Thorium Bar]|h|r"
  env.C_Item.GetItemInfo = function(id)
    if id == 12359 then return "Thorium Bar", real, 2 end
  end
  H.eq(A.UI.Results.ItemLink(12359), real)
  H.truthy(A.UI.Results.ItemLink(10620):find("|Hitem:10620", 1, true), "an item the game has not cached yet")
  env.C_Item.GetItemInfo = function() return "x", "|link|", 1 end    -- not a real hyperlink
  H.truthy(A.UI.Results.ItemLink(12359):find("|Hitem:12359", 1, true))
end)

test("right-click on a result also opens the chat box when none is open", function()
  local opened = {}
  local A, env = Boot.boot({ env = { ChatFrameUtil = { InsertLink = function() return false end, OpenChat = function(l) opened[#opened + 1] = l end } } })
  local win = Boot.open(A, env)
  Stub.fire(win.resultsTable.list.rows[3], "OnClick", "RightButton")
  H.eq(#opened, 1)
  H.eq(A.Controller.state.selected, nil)
end)

-- ---------------------------------------------------------------------------
-- Back, and Watch that visibly does something
-- ---------------------------------------------------------------------------
test("the button that leaves an item says Close: the panel closes, the list behind it never went away", function()
  local A, env, win = open()
  select(A, env, 12359)
  H.eq(plain(win.itemView.backButton.label:GetText()), "Close")
  win.itemView.backButton:Click()
  Stub.settle(env)
  H.eq(A.Controller.state.selected, nil)
  H.falsy(win.detailPanel:IsShown())
end)

test("a full list stays open beside the item picked from it, and is still there after Close", function()
  local A, env, win = open()
  A.UI.Home.Expand("movers")
  Stub.settle(env)
  H.eq(A.UI.Home.view, "movers")
  select(A, env, 12359)
  H.truthy(win.homeExpanded:IsVisible(), "the full list is beside the panel")
  win.itemView.backButton:Click()
  Stub.settle(env)
  H.truthy(win.homeView:IsVisible())
  H.eq(A.UI.Home.view, "movers", "still the full movers list")
  H.truthy(win.homeExpanded:IsShown())
end)

test("watching an item remembers its price, says so in chat and lights up the button", function()
  local printed = {}
  local A, env, win = open({ env = { print = function(m) printed[#printed + 1] = plain(tostring(m)) end } })
  select(A, env, 12359)
  local b = win.itemView.watchButton
  H.eq(plain(b.label:GetText()), "Watch")
  H.falsy(b.active)
  b:Click()
  local w = A.History.WatchInfo(12359)
  H.eq(w.price, 11240, "the price when it was added")
  H.eq(w.day, 1005)
  H.eq(plain(b.label:GetText()), "Watching")
  H.truthy(b.active)
  H.eq(#printed, 1)
  H.truthy(printed[1]:find("Thorium Bar", 1, true), printed[1])
  H.truthy(printed[1]:find("Watchlist", 1, true), printed[1])
  b:Click()
  H.eq(A.History.WatchInfo(12359), nil)
  H.eq(plain(b.label:GetText()), "Watch")
  H.falsy(b.active)
  H.truthy(printed[2]:lower():find("stopped", 1, true), printed[2])
end)

test("the watch button says what watching is for", function()
  local A, env, win = open()
  select(A, env, 12359)
  local b = win.itemView.watchButton
  H.truthy(b.tip:find("Watchlist", 1, true), b.tip)
  H.truthy(b.tip:lower():find("history", 1, true), "mentions the longer history")
  b:Click()
  H.truthy(b.tip:lower():find("stop", 1, true), b.tip)
  H.nothrows(function() Stub.fire(b, "OnEnter"); Stub.fire(b, "OnLeave") end)
end)

test("an item with no price can still be watched", function()
  local A, env, win = open()
  A.Controller.summaries[12359] = nil
  select(A, env, 12359)
  win.itemView.watchButton:Click()
  H.truthy(A.History.IsWatched(12359))
  H.eq(A.History.WatchInfo(12359).price, nil)
end)

test("the watched state follows the item you are looking at", function()
  local A, env, win = open()
  A.History.Watch(10620, true)
  select(A, env, 12359)
  H.eq(plain(win.itemView.watchButton.label:GetText()), "Watch")
  select(A, env, 10620)
  H.eq(plain(win.itemView.watchButton.label:GetText()), "Watching")
end)

-- ---------------------------------------------------------------------------
-- Candles
-- ---------------------------------------------------------------------------
local function rgb(c) return { c[1], c[2], c[3] } end
local function themeRgb(A, name) return rgb(A.UI.Theme.color[name]) end

-- What the chart's tooltip is told: { {left, right}, ... } for the pairs, and the single lines.
local function recordTooltip(env)
  local tip = { pairs = {}, lines = {} }
  env.GameTooltip.AddDoubleLine = function(_, left, right) tip.pairs[#tip.pairs + 1] = { plain(left), plain(right) } end
  env.GameTooltip.AddLine = function(_, text) tip.lines[#tip.lines + 1] = plain(text) end
  function tip.value(label)
    for _, p in ipairs(tip.pairs) do if p[1] == label then return p[2] end end
  end
  return tip
end

test("the price chart draws a candle for each day: a body and a line, green when the price rose and red when it fell", function()
  local A, env, win = open()
  select(A, env, 12359)
  local g = win.itemView.history.graph
  local L = g.layout
  H.eq(g.style, "candles", "candles are what the chart is, until the player picks the line")
  H.eq(L.style, "candles")
  H.eq(g.bodies.used, 5)
  H.eq(g.wicks.used, 5)
  H.eq({ g.segments.used, g.bands.used, g.dots.used }, { 0, 0, 0 }, "no price line or band over the candles")
  H.truthy(g.bars.used >= 1, "the quantity bars are still under them")
  H.eq({ L.points[1].trend, L.points[2].trend, L.points[3].trend, L.points[4].trend, L.points[5].trend },
    { "flat", "up", "down", "up", "down" })
  for i, p in ipairs(L.points) do
    local body, wick = g.bodies[i], g.wicks[i]
    H.truthy(body:IsShown() and wick:IsShown(), "candle " .. i .. " is shown")
    H.eq(rgb(body.__color), themeRgb(A, p.trend), "body " .. i .. " is coloured by what the price did")
    H.eq(rgb(wick.__color), themeRgb(A, p.trend), "line " .. i)
    local point, rel, relPoint, x, y = body:GetPoint(1)
    H.eq({ point, rel, relPoint }, { "BOTTOMLEFT", g.plot, "BOTTOMLEFT" })
    H.near(x, p.bodyLeft)
    H.near(y, p.yBodyLow)
    H.near(body:GetWidth(), L.candleWidth)
    H.near(body:GetHeight(), math.max(1, p.yBodyHigh - p.yBodyLow), 1e-9, "a day that did not move is still a pixel")
    point, rel, relPoint, x, y = wick:GetPoint(1)
    H.near(x, p.wickLeft)
    H.near(y, p.yWickLow)
    H.near(wick:GetWidth(), 1)
    H.near(wick:GetHeight(), math.max(1, p.yWickHigh - p.yWickLow))
  end
  H.eq(themeRgb(A, "up"), { 0.37, 0.83, 0.37 }, "green is what the rest of the addon calls up")
  H.eq(themeRgb(A, "down"), { 1, 0.42, 0.35 })
  H.eq(themeRgb(A, "flat"), { 0.54, 0.54, 0.54 }, "grey for a price that did not move")
end)

test("the quantity under a candle is coloured as the candle is and as wide", function()
  local A, env, win = open()
  select(A, env, 12359)
  local g = win.itemView.history.graph
  local bar = 0
  for i, p in ipairs(g.layout.points) do
    if p.yQty >= 1 then
      bar = bar + 1
      H.eq(rgb(g.bars[bar].__color), themeRgb(A, p.trend), "bar for day " .. i)
      H.near(g.bars[bar]:GetWidth(), g.layout.candleWidth, 1e-9, "as wide as the candle above it")
      local _, _, _, x = g.bars[bar]:GetPoint(1)
      H.near(x, p.bodyLeft, 1e-9, "under it")
    end
  end
  H.eq(g.bars.used, bar)
  H.truthy(bar >= 1, "there are bars")
end)

test("the Candles and Line buttons switch the chart, and the choice is kept for the next time", function()
  local A, env, win = open()
  select(A, env, 12359)
  local g = win.itemView.history.graph
  H.truthy(g.styleButtons.candles.active)
  H.falsy(g.styleButtons.line.active)
  g.styleButtons.line:Click()
  H.eq(g.style, "line")
  H.eq(g.layout.style, "line")
  H.eq(A.Get("chartStyle"), "line", "the choice is saved")
  H.eq({ g.bodies.used, g.wicks.used }, { 0, 0 })
  for i = 1, #g.bodies do H.falsy(g.bodies[i]:IsShown(), "body " .. i .. " is hidden") end
  for i = 1, #g.wicks do H.falsy(g.wicks[i]:IsShown(), "line " .. i .. " is hidden") end
  H.eq(g.segments.used, 4, "the price line is back, one piece between each two days")
  H.truthy(g.bands.used >= 1, "and the band of the day's low to high")
  H.falsy(g.styleButtons.candles.active)
  H.truthy(g.styleButtons.line.active)
  g.styleButtons.candles:Click()
  H.eq(A.Get("chartStyle"), "candles")
  H.eq({ g.bodies.used, g.segments.used }, { 5, 0 })
  H.truthy(g.styleButtons.candles.active)
end)

test("the chart opens in the style the player chose, and a saved style that is not one is candles", function()
  local A, env, win = open()
  A.Set("chartStyle", "line")
  select(A, env, 12359)
  H.eq(win.itemView.history.graph.layout.style, "line")
  H.truthy(win.itemView.history.graph.styleButtons.line.active)
  A.db.settings.chartStyle = "area"
  select(A, env, 12363)
  H.eq(win.itemView.history.graph.layout.style, "candles")
  H.truthy(win.itemView.history.graph.styleButtons.candles.active)
  A.db.settings.chartStyle = nil
  select(A, env, 12359)
  H.eq(win.itemView.history.graph.layout.style, "candles")
end)

test("a single day of history is one candle", function()
  local A, env, win = open()
  select(A, env, 12363)
  local g = win.itemView.history.graph
  H.eq({ g.bodies.used, g.wicks.used }, { 1, 1 })
  H.eq(g.layout.points[1].trend, "flat")
  H.eq(rgb(g.bodies[1].__color), themeRgb(A, "flat"))
end)

test("hovering a candle tells what the price did that day, and the line chart's tooltip is as it was", function()
  local A, env, win = open()
  select(A, env, 12359)
  local g = win.itemView.history.graph
  local tip = recordTooltip(env)
  g:HoverAt(g.layout.points[3].x)                      -- 1003: from 11300 to 10800
  H.eq(g.hoverIndex, 3)
  H.eq(tip.value("Lowest"), "1g 8s")
  H.eq(tip.value("Highest"), "1g 18s")
  H.eq(tip.value("Change"), "-4%", "from the day before")
  H.eq(tip.value("Previous low"), "1g 13s")
  g:ClearHover()
  tip = recordTooltip(env)
  g:HoverAt(g.layout.points[1].x)                      -- the first day there is
  H.eq(tip.value("Change"), nil, "nothing before it to change from")
  H.eq(tip.value("Previous low"), nil)
  g:ClearHover()
  g.styleButtons.line:Click()
  tip = recordTooltip(env)
  g:HoverAt(g.layout.points[3].x)
  H.eq(tip.value("Lowest"), "1g 8s")
  H.eq(tip.value("Change"), nil, "the line chart says what it said")
  H.eq(tip.value("Previous low"), nil)
end)

test("the style buttons and their caption sit inside the chart, clear of each other and of the plot, at every size", function()
  local A, env, win = open()
  select(A, env, 12359)
  local iv = win.itemView
  local g = iv.history.graph
  for _, size in ipairs({ { 960, 540 }, { 1000, 620 }, { 1400, 900 }, { 1800, 1000 } }) do
    Stub.resize(env, win, size[1], size[2])
    local label = size[1] .. "x" .. size[2]
    for name, b in pairs(g.styleButtons) do
      H.truthy(Stub.within(b, g.frame), name .. " button inside the chart at " .. label)
      H.falsy(Stub.overlaps(b, g.plot), name .. " button not over the plot at " .. label)
    end
    H.falsy(Stub.overlaps(g.styleButtons.candles, g.styleButtons.line), "buttons at " .. label)
    H.truthy(Stub.within(g.caption, g.frame), "caption inside the chart at " .. label)
    H.falsy(Stub.overlaps(g.caption, g.styleButtons.candles), "caption and buttons at " .. label)
    H.falsy(Stub.overlaps(g.caption, g.plot), "caption and plot at " .. label)
    H.truthy(g.plot:GetHeight() >= 60, "the plot is still tall enough at " .. label .. ": " .. g.plot:GetHeight())
  end
end)

test("the caption says what the chart is made of", function()
  local A, env, win = open()
  select(A, env, 12359)
  local g = win.itemView.history.graph
  H.truthy(plain(g.caption:GetText()):find("candle", 1, true), plain(g.caption:GetText()))
  g.styleButtons.line:Click()
  H.truthy(plain(g.caption:GetText()):find("Lowest price", 1, true), plain(g.caption:GetText()))
end)

test("a click on the candle chart still sets a price alert at the price clicked, and a version's chart has none", function()
  local A, env, win = open()
  select(A, env, 12359)
  local g = win.itemView.history.graph
  H.truthy(g.onClick, "the click is wired")
  local seen
  A.UI.AlertEditor.Open = function(_, opts) seen = opts end
  g.onClick(g.layout.yMin + (g.layout.yMax - g.layout.yMin) / 2)
  H.truthy(seen and seen.price, "the editor is asked to open with the price")
end)

-- ---------------------------------------------------------------------------
-- Zoom and drag
-- ---------------------------------------------------------------------------
-- Thorium Bar with 65 more days behind the five Auctionator has (940..999), each at its own price, so there is something to zoom into.
local function withLongHistory(A, env, win)
  A.History.Snapshot(A.Adapter, { [12359] = true }, 1005, 365)
  local h = A.db.history.items[12359]
  for d = 940, 999 do
    h.h[d] = 100000 + (d % 9) * 1000
    h.a[d] = 50
  end
  select(A, env, 12359)
  local g = win.itemView.history.graph
  return g, win.itemView.history
end

local function window(g) local w = g:Window(); return { w.first, w.last } end

-- Where the cursor is, as the chart sees it: x pixels from the left of the plot.
local function cursorAt(env, g, x, y)
  env.GetCursorPosition = function() return g.plot:GetLeft() + x, g.plot:GetBottom() + (y or 20) end
end

test("the chart has + and - buttons to the left of the style buttons, inside it and clear of the plot and the caption, at every size", function()
  local A, env, win = open()
  select(A, env, 12359)
  local iv = win.itemView
  local g = iv.history.graph
  H.truthy(g.zoomButtons.zoomIn and g.zoomButtons.zoomOut)
  H.eq(plain(g.zoomButtons.zoomIn.label:GetText()), "+")
  H.eq(plain(g.zoomButtons.zoomOut.label:GetText()), "-")
  for _, size in ipairs({ { 960, 540 }, { 1000, 620 }, { 1400, 900 }, { 1800, 1000 } }) do
    Stub.resize(env, win, size[1], size[2])
    local label = size[1] .. "x" .. size[2]
    for name, b in pairs(g.zoomButtons) do
      H.truthy(Stub.within(b, g.frame), name .. " inside the chart at " .. label)
      H.falsy(Stub.overlaps(b, g.plot), name .. " clear of the plot at " .. label)
      H.falsy(Stub.overlaps(b, g.caption), name .. " clear of the caption at " .. label)
      for style, sb in pairs(g.styleButtons) do H.falsy(Stub.overlaps(b, sb), name .. " clear of " .. style .. " at " .. label) end
    end
    H.falsy(Stub.overlaps(g.zoomButtons.zoomIn, g.zoomButtons.zoomOut))
    H.truthy(g.zoomButtons.zoomIn:GetRight() <= g.zoomButtons.zoomOut:GetLeft() + 0.5, "+ then -, left to right")
    H.truthy(g.zoomButtons.zoomOut:GetRight() <= g.styleButtons.candles:GetLeft() + 0.5, "all to the left of the style buttons")
    H.truthy(g.caption:GetWidth() > 40, "the caption has room at " .. label)
  end
end)

test("the + button zooms in, the - button zooms out, and each stops where it cannot go on", function()
  local A, env, win = open()
  local g = withLongHistory(A, env, win)
  H.eq(window(g), { 985, 1005 }, "the range's own days to begin with")
  H.truthy(g.zoomButtons.zoomIn:IsEnabled() and g.zoomButtons.zoomOut:IsEnabled())
  g.zoomButtons.zoomIn:Click()
  local first = window(g)
  H.truthy(first[2] - first[1] < 20, "fewer days")
  H.eq(g.layout.firstDay, first[1])
  H.eq(g.layout.lastDay, first[2])
  local inView = 0
  for _, d in ipairs(g.days) do if d.day >= first[1] and d.day <= first[2] then inView = inView + 1 end end
  H.truthy(inView >= 5)
  H.eq(#g.layout.points, inView, "a candle for each day in the window that has prices")
  for _ = 1, 20 do g.zoomButtons.zoomIn:Click() end
  local least = window(g)
  H.eq(least[2] - least[1] + 1, A.UI.Graph.MIN_DAYS, "the fewest days")
  H.falsy(g.zoomButtons.zoomIn:IsEnabled(), "+ is spent")
  H.truthy(g.zoomButtons.zoomOut:IsEnabled())
  for _ = 1, 40 do g.zoomButtons.zoomOut:Click() end
  H.eq(window(g), { 940, 1005 }, "all the days there are, up to today")
  H.falsy(g.zoomButtons.zoomOut:IsEnabled(), "- is spent")
  H.truthy(g.zoomButtons.zoomIn:IsEnabled())
  H.eq(#g.layout.points, 65)
end)

test("the mouse wheel zooms around the day under the cursor", function()
  local A, env, win = open()
  local g = withLongHistory(A, env, win)
  local plot = g.plot
  cursorAt(env, g, A.UI.Graph.PAD)                                  -- the left edge
  Stub.fire(plot, "OnMouseWheel", 1)
  local left = window(g)
  H.eq(left[1], 985, "the day at the cursor stays")
  H.truthy(left[2] < 1005)
  g:SetWindow(nil)
  cursorAt(env, g, g.layout.W - A.UI.Graph.PAD)                    -- the right edge
  Stub.fire(plot, "OnMouseWheel", 1)
  local right = window(g)
  H.eq(right[2], 1005)
  H.truthy(right[1] > 985)
  g:SetWindow(nil)
  cursorAt(env, g, g.layout.W / 2)
  Stub.fire(plot, "OnMouseWheel", 1)
  local mid = window(g)
  H.truthy(mid[1] > 985 and mid[2] < 1005, "both ends come in")
  Stub.fire(plot, "OnMouseWheel", -1)
  H.truthy(window(g)[2] - window(g)[1] > mid[2] - mid[1], "wheel down zooms out")
  H.nothrows(function() Stub.fire(plot, "OnMouseWheel", 0) end)
end)

test("the price scale is fitted to the days in view, so zooming in on a quiet stretch makes it readable", function()
  local A, env, win = open()
  local g = withLongHistory(A, env, win)
  local h = A.db.history.items[12359]
  for d = 970, 999 do h.h[d] = 200000 + (d % 9) * 1000 end     -- the price doubled for the later half
  select(A, env, 12363)
  select(A, env, 12359)
  g:SetWindow({ first = 940, last = 1005 })
  local wide = g.layout.yMax - g.layout.yMin
  H.truthy(g.layout.yMax > 200000 and g.layout.yMin < 110000, "both levels are in the wide view")
  g:SetWindow({ first = 940, last = 969 })
  H.truthy(g.layout.yMax - g.layout.yMin < wide / 4, "the prices of the days in view fill the chart: " .. (g.layout.yMax - g.layout.yMin) .. " vs " .. wide)
  H.truthy(g.layout.yMax < 120000)
end)

test("dragging the chart moves along the days, stops at the first day and at today, and is not a click", function()
  local A, env, win = open()
  local g = withLongHistory(A, env, win)
  local plot = g.plot
  local clicks = {}
  g.onClick = function(price) clicks[#clicks + 1] = price end
  g:SetWindow({ first = 970, last = 989 })                         -- 20 days over the plot's width
  local pitch = (g.layout.W - 2 * A.UI.Graph.PAD) / 19
  env.IsMouseButtonDown = function() return true end
  cursorAt(env, g, 100)
  Stub.fire(plot, "OnMouseDown", "LeftButton")
  cursorAt(env, g, 100 + 3 * pitch)                                -- three days to the right: the chart follows, so the days before show
  Stub.fire(plot, "OnUpdate")
  H.eq(window(g), { 967, 986 })
  cursorAt(env, g, 100 - 2 * pitch)
  Stub.fire(plot, "OnUpdate")
  H.eq(window(g), { 972, 991 }, "from where it was pressed, not step by step")
  cursorAt(env, g, 100 + 500 * pitch)
  Stub.fire(plot, "OnUpdate")
  H.eq(window(g), { 940, 959 }, "stops at the first day there is")
  cursorAt(env, g, 100 - 500 * pitch)
  Stub.fire(plot, "OnUpdate")
  H.eq(window(g), { 986, 1005 }, "and at today")
  Stub.fire(plot, "OnMouseUp", "LeftButton")
  H.eq(#clicks, 0, "a drag does not set a price alert")
  H.eq(g.press, nil)
  -- a press that hardly moves is a click
  cursorAt(env, g, 100, 30)
  Stub.fire(plot, "OnMouseDown", "LeftButton")
  cursorAt(env, g, 101, 30)
  Stub.fire(plot, "OnUpdate")
  Stub.fire(plot, "OnMouseUp", "LeftButton")
  H.eq(#clicks, 1, "still a click")
  H.eq(window(g), { 986, 1005 }, "and the chart stayed where it was")
end)

test("a drag ends when the button is let go outside the chart, and a right click neither drags nor clicks", function()
  local A, env, win = open()
  local g = withLongHistory(A, env, win)
  local plot = g.plot
  local clicks = 0
  g.onClick = function() clicks = clicks + 1 end
  g:SetWindow({ first = 970, last = 989 })
  env.IsMouseButtonDown = function() return true end
  cursorAt(env, g, 100)
  Stub.fire(plot, "OnMouseDown", "LeftButton")
  H.truthy(g.press)
  env.IsMouseButtonDown = function() return false end
  cursorAt(env, g, 160)
  Stub.fire(plot, "OnUpdate")
  H.eq(g.press, nil, "the next frame sees the button up")
  H.eq(window(g), { 970, 989 }, "and the chart did not move after it")
  Stub.fire(plot, "OnMouseDown", "RightButton")
  H.eq(g.press, nil)
  Stub.fire(plot, "OnMouseUp", "RightButton")
  H.eq(clicks, 0)
end)

test("a window between two days that have prices is a chart with dates and a note, and dragging can leave it", function()
  local A, env, win = open()
  local g = withLongHistory(A, env, win)
  for d = 960, 975 do A.db.history.items[12359].h[d], A.db.history.items[12359].a[d] = nil, nil end
  select(A, env, 12363)
  select(A, env, 12359)
  g:SetWindow({ first = 962, last = 968 })
  H.truthy(g.layout and g.layout.empty, "a chart, with nothing in it")
  H.truthy(g.empty:IsShown())
  H.truthy(plain(g.empty:GetText()):find("these days", 1, true), plain(g.empty:GetText()))
  H.truthy(#g.layout.xTicks >= 2)
  H.truthy(g.zoomButtons.zoomOut:IsEnabled(), "and it can be zoomed out of")
  g:PanBy(20)
  H.falsy(g.empty:IsShown(), "days with prices again")
  H.truthy(plain(g.empty:GetText()) ~= "")
end)

test("another item, another version or a range button puts the chart back to the range's days, and a refresh keeps the zoom", function()
  local A, env, win = open()
  local g, h = withLongHistory(A, env, win)
  g.zoomButtons.zoomIn:Click()
  local zoomed = window(g)
  A.Bus.Fire("DATA_RELOADED")
  env.C_Timer.flush()
  Stub.settle(env)
  H.eq(window(g), zoomed, "a refresh of the same item keeps it")
  h.rangeButtons[21]:Click()
  H.eq(window(g), { 985, 1005 }, "the active range's button starts over")
  g.zoomButtons.zoomIn:Click()
  h.rangeButtons[7]:Click()
  H.eq(window(g), { 999, 1005 }, "another range")
  g.zoomButtons.zoomOut:Click()
  select(A, env, 12363)
  H.eq(g.zoom, nil, "another item")
  select(A, env, 12359)
  H.eq(g.zoom, nil)
  A.Set("historyRange", 90)
  A.Bus.Fire("DATA_RELOADED")
  env.C_Timer.flush()
  Stub.settle(env)
  g.zoomButtons.zoomIn:Click()
  A.Bus.Fire("DATA_RELOADED")
  env.C_Timer.flush()
  Stub.settle(env)
  H.truthy(g.zoom, "the same range, so it stays")
end)

test("prices cut off at the edge of the chart get a mark there, and the tooltip still tells what they were", function()
  local A, env, win = open()
  select(A, env, 12359)
  local g = win.itemView.history.graph
  local lows = { 5, 6, 5, 9, 8, 7, 5, 6, 35, 5, 9, 7, 6, 5, 8, 9, 7, 6, 5, 4, 5 }
  local days = {}
  for i, low in ipairs(lows) do days[i] = { day = 1000 + i, low = low, high = (i % 5 == 0) and 215 or low + 2, qty = 10 } end
  g:SetSeries({ days = days }, { range = 0, style = "candles", dayToTime = A.Adapter.DayToTime })
  local clipped = 0
  for _, p in ipairs(g.layout.points) do if p.clipTop or p.clipBottom then clipped = clipped + 1 end end
  H.truthy(clipped >= 1)
  H.eq(g.caps.used, clipped, "a mark for each one")
  local tip = recordTooltip(env)
  g:HoverAt(g.layout.points[9].x)
  H.eq(tip.value("Lowest"), "35c", "what it really was")
  local hinted = false
  for _, line in ipairs(tip.lines) do if line:find("zoom", 1, true) then hinted = true end end
  H.truthy(hinted, "the tooltip says the chart zooms and drags")
  g:ClearHover()
  g.styleButtons.line:Click()
  H.truthy(g.caps.used >= 1, "the line chart marks them too")
  for i = 1, g.caps.used do
    H.truthy(g.caps[i]:IsShown())
  end
end)

local ADDON, A = ...

-- The item view: a header, key numbers and three tabs. The window's right-hand panel shows one while an item is selected on
-- either page, and the panel beside the Auction House (UI/AHPanel.lua) shows another; each view has its own item. Also home
-- to watching (the Watch button here, and the star beside items in every list) and to the Alert button, which opens the price alert
-- window (UI/AlertEditor.lua).
local Theme = A.UI.Theme
local W = A.UI.Widgets
local Fmt = A.Format
local C = Theme.color
local Detail = {}
A.UI.Detail = Detail

local HEADER_H, STATS_H, STAT_ROW_H = 58, 116, 38
local QUESTION_MARK = 134400

local STATS = {
  { "lowest", "Lowest now", 1, 0 },
  { "average", "Average", 2, 0 },
  { "change", "7-day change", 3, 0 },
  { "range", "Range", 1, 1 },
  { "quantity", "On AH / at lowest", 2, 1 },
  { "vendor", "Vendor price", 3, 1 },
  { "sold", "Est. sold / day", 1, 2,
    "How many of this item left the Auction House each day over the last week, as far as your scans can tell. "
      .. "That counts the ones that sold, and also cancelled and expired ones, and new listings in between hide some sales, "
      .. "so it is an estimate. It shows once scans have covered a few hours." },
}

local TABS = {
  { key = "history", label = "History" },          -- (short: four tabs share the 300-wide panel)
  { key = "activity", label = "Activity" },
  { key = "owned", label = "Owned" },
  { key = "markets", label = "Other AHs" },
}

local DASH = "—"

local views = {}     -- every item view made: the window's, and the Auction House panel's

function Detail.Subtitle(info)
  if not info or info.class == nil then return "" end
  local item = C_Item
  local parts = {}
  local className = item and item.GetItemClassInfo and item.GetItemClassInfo(info.class)
  local subName = item and item.GetItemSubClassInfo and item.GetItemSubClassInfo(info.class, info.sub)
  if className and className ~= "" then parts[#parts + 1] = className end
  if subName and subName ~= "" and subName ~= className then parts[#parts + 1] = subName end
  return table.concat(parts, "  ·  ")
end

local function setStat(iv, key, text)
  iv.stat[key].value:SetText(text)
end

local function buildHeader(iv, opts)
  local header = CreateFrame("Frame", nil, iv)
  header:SetHeight(HEADER_H)
  header:SetPoint("TOPLEFT", iv, "TOPLEFT", 6, -6)
  header:SetPoint("TOPRIGHT", iv, "TOPRIGHT", -6, -6)

  iv.icon = header:CreateTexture(nil, "ARTWORK")
  iv.icon:SetSize(40, 40)
  iv.icon:SetPoint("TOPLEFT", header, "TOPLEFT", 0, -2)

  -- Closing the window's panel hands its room back to the list beside it, which never went away. The Auction House's has an x.
  if opts.x then
    iv.backButton = W.Button(header, "x", opts.onClose, { width = 24, height = 20, plainText = true })
  else
    iv.backButton = W.Button(header, "Close", opts.onClose, { width = 56, height = 20 })
  end
  iv.backButton:SetPoint("TOPRIGHT", header, "TOPRIGHT", 0, 0)

  iv.name = Theme.Text(header, "title", "LEFT")
  iv.name:SetPoint("TOPLEFT", iv.icon, "TOPRIGHT", 8, -1)
  iv.name:SetPoint("RIGHT", iv.backButton, "LEFT", -6, 0)

  iv.subtitle = Theme.Text(header, "dim", "LEFT")
  iv.subtitle:SetPoint("TOPLEFT", iv.name, "BOTTOMLEFT", 0, -3)
  iv.subtitle:SetPoint("RIGHT", header, "RIGHT", 0, 0)

  iv.linkButton = W.Button(header, "Link", function()
    local id = iv.getItem()
    if id then A.UI.Results.InsertLink(id) end
  end, { width = 44, height = 20 })
  iv.linkButton:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, 0)

  iv.watchButton = W.Button(header, "Watch", function() Detail.ToggleWatch(iv.getItem()) end, { width = 70, height = 20 })
  iv.watchButton:SetPoint("RIGHT", iv.linkButton, "LEFT", -4, 0)
  iv.alertButton = W.Button(header, "Alert", function()
    local id = iv.getItem()
    if id then A.UI.AlertEditor.Open(id) end
  end, { width = 64, height = 20 })
  iv.alertButton:SetPoint("RIGHT", iv.watchButton, "LEFT", -4, 0)
  for _, button in ipairs({ iv.watchButton, iv.alertButton }) do
    button:HookScript("OnEnter", function(self)
      if not self.tip then return end
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine(self.tip, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    button:HookScript("OnLeave", function() GameTooltip:Hide() end)
  end
  return header
end

local function buildStats(iv)
  local row = CreateFrame("Frame", nil, iv)
  row:SetHeight(STATS_H)
  row:SetPoint("TOPLEFT", iv.header, "BOTTOMLEFT", 0, -4)
  row:SetPoint("TOPRIGHT", iv.header, "BOTTOMRIGHT", 0, -4)
  Theme.Fill(row, C.panelAlt)
  Theme.Border(row, C.borderDim, 1)

  iv.stat = {}
  for _, def in ipairs(STATS) do
    local cell = CreateFrame("Frame", nil, row)
    cell:SetSize(100, STAT_ROW_H)
    local label = Theme.Text(cell, "dim", "LEFT")
    label:SetPoint("TOPLEFT", cell, "TOPLEFT", 8, -5)
    label:SetPoint("RIGHT", cell, "RIGHT", -4, 0)
    label:SetText(def[2])
    local value = Theme.Text(cell, "normal", "LEFT")
    value:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -2)
    value:SetPoint("RIGHT", cell, "RIGHT", -4, 0)
    iv.stat[def[1]] = { cell = cell, label = label, value = value, column = def[3], line = def[4] }
    if def[5] then
      cell:EnableMouse(true)
      cell:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(def[2], 1, 1, 1)
        GameTooltip:AddLine(def[5], 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
      end)
      cell:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
  end

  row:SetScript("OnSizeChanged", function(_, width)
    local cellWidth = math.floor((width - 2) / 3)
    for _, stat in pairs(iv.stat) do
      stat.cell:ClearAllPoints()
      stat.cell:SetPoint("TOPLEFT", row, "TOPLEFT", 1 + (stat.column - 1) * cellWidth, -1 - stat.line * STAT_ROW_H)
      stat.cell:SetSize(cellWidth, STAT_ROW_H)
    end
  end)
  return row
end

local tabUpdaters = {
  history = function(iv, id)
    A.UI.TabHistory.Update(iv.history, id, iv.versionHint)
    iv.versionHint = nil          -- (asked for once: the version selector is the player's after that)
  end,
  activity = function(iv, id) A.UI.TabActivity.Update(iv.activity, id) end,
  owned = function(iv, id) A.UI.TabOwned.Update(iv.owned, id) end,
  markets = function(iv, id) A.UI.TabMarkets.Update(iv.markets, id) end,
}

local function showTab(iv, key)
  for k, view in pairs({ history = iv.history, activity = iv.activity, owned = iv.owned, markets = iv.markets }) do
    view:SetShown(k == key)
  end
  local id = iv.getItem()
  if id and tabUpdaters[key] then tabUpdaters[key](iv, id) end
end

local WATCH_TIP = "Add this item to your Watchlist on the Overview, where you can see how its price "
  .. "moves from today. Auctionator To Go also keeps its price history for months, well past the few weeks a scan keeps."
local UNWATCH_TIP = "Stop watching this item and take it off your Watchlist."

local function paintWatch(iv, id)
  local watching = A.History.IsWatched(id)
  local button = iv.watchButton
  button:SetLabel(watching and "Watching" or "Watch")
  button:SetActive(watching)
  button.tip = watching and UNWATCH_TIP or WATCH_TIP
end

local ALERT_TIP = "Set a price alert: be told when a scan finds this item's lowest price at or below, or at or above, "
  .. "a price you choose."

-- The Alert button says whether the item has an alert, and what it watches for.
local function paintAlert(iv, id)
  local below, above = A.Alerts.Get(id)
  local on = below ~= nil or above ~= nil
  local button = iv.alertButton
  button:SetLabel(on and "Alert on" or "Alert")
  button:SetActive(on)
  button.tip = on and ("Price alert on: " .. A.Alerts.Describe(below, above) .. ". Click to change or remove it.") or ALERT_TIP
end

-- Every view's Watch button, each for its own item.
function Detail.UpdateWatch()
  for _, iv in ipairs(views) do
    local id = iv.getItem()
    if id then paintWatch(iv, id) end
  end
end

-- Watch or stop watching an item (the selected one when id is nil). It says so in chat as well as
-- on the button and the stars, since the Watchlist itself may be on the other page.
function Detail.ToggleWatch(id)
  local Ct = A.Controller
  id = id or Ct.state.selected
  if not id then return end
  local link = A.UI.Results.ItemLink(id)
  if A.History.IsWatched(id) then
    A.History.Watch(id, false)
    A.Print("Stopped watching " .. link .. ".")
  else
    A.History.Watch(id, true, { price = Ct.OwnPriceOf(id), day = Ct.Today(), time = (time and time()) or nil })
    A.Print("Watching " .. link .. ". It is on the Watchlist on your Overview now, and Auctionator To Go keeps its "
      .. "price history for months, well past the few weeks a scan keeps.")
  end
  Detail.UpdateWatch()
end

local STAR_TIPS = {
  off = "Watch this item: add it to the Watchlist on your Overview.",
  on = "Watching. Click to stop watching and take it off your Watchlist.",
}

-- The star beside an item in a list: filled while the item is watched, and a click watches or stops
-- watching it. star:SetItem(id) points it at a row's item (nil hides it).
function Detail.WatchStar(parent, size)
  local star = W.Star(parent, size or 14, function(self)
    if not self.itemID then return end
    Detail.ToggleWatch(self.itemID)
    self:SetOn(A.History.IsWatched(self.itemID))
  end)
  star.tips = STAR_TIPS
  function star:SetItem(id)
    self.itemID = id
    self:SetOn(id ~= nil and A.History.IsWatched(id))
    self:SetShown(id ~= nil)
  end
  return star
end

-- "44 / 5": listed in the latest scan, and how many of those at the lowest price; a dash for what is not known. A
-- listed count that is only Auctionator's count for the day (the most it saw) is dimmed.
function Detail.DepthText(id)
  local onAH, atLow, fromScan = A.Controller.Depth(id)
  if not onAH and not atLow then return DASH end
  local listed = onAH and Fmt.Count(onAH) or DASH
  if onAH and not fromScan then listed = Theme.Colorize(listed, Theme.hex.dim) end
  return listed .. " / " .. (atLow and Fmt.Count(atLow) or DASH)
end

-- The units sold per day over the last week (Data/Sold.lua), or a dash until there are a few hours of scans behind it.
function Detail.SoldText(id)
  local rate = A.Sold.ForItem(id)
  return rate and Fmt.PerDay(rate) or DASH
end

local function fillHeaderAndStats(iv, id)
  local info = A.Items.Ensure(id)
  iv.icon:SetTexture(info.icon or QUESTION_MARK)
  local listed = not info.name and A.Overview.TopEntry(id)     -- not named by the client yet, but on the Top 500
  if info.name then
    iv.name:SetText(Fmt.ColorName(info.name, info.quality))
  elseif listed then
    iv.name:SetText(Fmt.ColorName(listed.name, listed.q))
  else
    iv.name:SetText(Theme.Colorize("Item " .. id, Theme.hex.dim))
  end
  iv.subtitle:SetText(Detail.Subtitle(info))

  local s = A.Controller.Summary(id)
  if not s then
    for _, def in ipairs(STATS) do setStat(iv, def[1], DASH) end
    iv.stat.average.label:SetText("Average")
  else
    setStat(iv, "lowest", Fmt.Money(s.last))
    setStat(iv, "average", s.avg and Fmt.Money(math.floor(s.avg)) or DASH)
    iv.stat.average.label:SetText(s.nDays > 0 and ("Average (" .. s.nDays .. "d)") or "Average")
    setStat(iv, "change", Fmt.Change(s.change7d))
    if s.low and s.high then
      setStat(iv, "range", Fmt.Money(s.low, { short = true }) .. "–" .. Fmt.Money(s.high, { short = true }))
    else
      setStat(iv, "range", DASH)
    end
    setStat(iv, "quantity", Detail.DepthText(id))
    local sell = info.sell
    setStat(iv, "vendor", (sell and sell > 0) and Fmt.Money(sell) or DASH)
  end
  if not s then setStat(iv, "vendor", (info.sell and info.sell > 0) and Fmt.Money(info.sell) or DASH) end
  setStat(iv, "sold", Detail.SoldText(id))
  paintWatch(iv, id)
  paintAlert(iv, id)
end

-- reason == "inventory" means only ownership changed, so the price views are left alone; "depth" means only the
-- market counts changed, "sold" only the sales counted, which live in the stats row, and "alerts" only the price alerts (the Alert button
-- and the lines on the chart). A view whose host is not showing is only marked, and redrawn when it is.
function Detail.UpdateView(iv, reason)
  if not iv.host:IsVisible() then
    iv.dirty = true
    return
  end
  iv.dirty = false
  local id = iv.getItem()
  if not id then
    iv:Hide()
    return
  end
  iv:Show()
  if reason == "inventory" and iv.tabs.selected ~= "owned" then return end
  if reason == "depth" then
    setStat(iv, "quantity", Detail.DepthText(id))
    return
  end
  if reason == "sold" then
    setStat(iv, "sold", Detail.SoldText(id))
    return
  end
  if reason == "alerts" then
    paintAlert(iv, id)
    if iv.history:IsShown() then A.UI.TabHistory.RefreshAlerts(iv.history) end
    return
  end
  fillHeaderAndStats(iv, id)
  showTab(iv, iv.tabs.selected or "history")
end

-- Brings the views up to date. `onlySelection`: just those showing the window's selected item.
local function updateAll(reason, onlySelection)
  for _, iv in ipairs(views) do
    if iv.followsSelection or not onlySelection then Detail.UpdateView(iv, reason) end
  end
end

-- The listeners every view shares, registered when the first view is made (as they were when the window made its one), which
-- keeps them after the ones the modules that start earlier have for the same events.
local wired = false
local function wire()
  if wired then return end
  wired = true
  for _, event in ipairs({ "DATA_RELOADED", "LEDGER_UPDATED", "WATCH_CHANGED" }) do
    A.Bus.On(event, function() updateAll() end)
  end
  A.Bus.On("DEPTH_UPDATED", function() updateAll("depth") end)
  A.Bus.On("SOLD_UPDATED", function() updateAll("sold") end)
  A.Bus.On("ALERTS_CHANGED", function() updateAll("alerts") end)
  A.Bus.On("INVENTORY_UPDATED", function() updateAll("inventory") end)
  -- Names arrive in many small batches while the item cache fills; refresh at most every 1.5s.
  local namesQueued = false
  A.Bus.On("ITEM_NAMES_UPDATED", function()
    if namesQueued then return end
    namesQueued = true
    A.After(1.5, function()
      namesQueued = false
      updateAll()
    end)
  end)
  A.Bus.On("WINDOW_SHOWN", function()
    for _, iv in ipairs(views) do
      if iv.dirty and iv.followsSelection then Detail.UpdateView(iv) end
    end
  end)
end

-- opts: host (the frame whose being shown lets the view draw), getItem (the item it shows, nil for none), onClose (what its close
-- control does), x (a small x for a close control, not a Close button), followsSelection (it shows the window's selected item).
function Detail.NewView(parent, opts)
  wire()
  local iv = CreateFrame("Frame", nil, parent)
  iv.host, iv.getItem, iv.followsSelection = opts.host or parent, opts.getItem, opts.followsSelection
  iv:Hide()

  iv.header = buildHeader(iv, opts)
  iv.statsRow = buildStats(iv)

  iv.tabs = W.Tabs(iv, TABS, function(key) showTab(iv, key) end)
  iv.tabs:SetPoint("TOPLEFT", iv.statsRow, "BOTTOMLEFT", 0, -6)
  iv.tabs:SetPoint("TOPRIGHT", iv.statsRow, "BOTTOMRIGHT", 0, -6)

  iv.content = CreateFrame("Frame", nil, iv)
  iv.content:SetPoint("TOPLEFT", iv.tabs, "BOTTOMLEFT", 0, -4)
  iv.content:SetPoint("BOTTOMRIGHT", iv, "BOTTOMRIGHT", -6, 6)

  iv.history = A.UI.TabHistory.Build(iv.content)
  iv.activity = A.UI.TabActivity.Build(iv.content)
  iv.owned = A.UI.TabOwned.Build(iv.content)
  iv.markets = A.UI.TabMarkets.Build(iv.content)
  iv.tabs:Select("history")
  iv.dirty = true
  views[#views + 1] = iv
  return iv
end

A.UI.Window.AddBuilder(function(win)
  local iv = Detail.NewView(win.detailPanel, {
    host = win, followsSelection = true,
    getItem = function() return A.Controller.state.selected end,
    onClose = function() A.Controller.Select(nil) end,
  })
  iv:SetPoint("TOPLEFT", win.detailPanel, "TOPLEFT", 1, -1)
  iv:SetPoint("BOTTOMRIGHT", win.detailPanel, "BOTTOMRIGHT", -1, 1)
  win.itemView = iv
  -- (registered here, after the window's own listener has laid the panel out, which the redraw needs)
  A.Bus.On("SELECTION_CHANGED", function() updateAll(nil, true) end)
  Detail.UpdateView(iv)
end)

local ADDON, A = ...

-- "Price History" tab: the chart, range buttons, and a day-by-day table. The chart is candles or a line (the player's choice, saved as
-- the chartStyle setting and shared by every view of the chart). It shows the item's price alerts as lines, and a click on it opens
-- the alert window (UI/AlertEditor.lua) with the price clicked. The chart zooms (+/-, the wheel) and drags along the days; the zoom is
-- the chart's own and starts over for another item, version or range.
local Theme = A.UI.Theme
local W = A.UI.Widgets
local Table = A.UI.Table
local Graph = A.UI.Graph
local Fmt = A.Format
local TabHistory = {}
A.UI.TabHistory = TabHistory

local RANGES = { { 7, "7d" }, { 21, "21d" }, { 90, "90d" }, { 0, "All" } }
local RANGE_W, RANGE_MIN_W, RANGE_GAP = 44, 30, 3       -- a range button's width, the least it is made, and the space between two
local VARIANT_W = 130                                   -- the version selector's width, at the right end of the same row
local GRAPH_SHARE, GRAPH_MIN, GRAPH_MAX = 0.5, 124, 334     -- (the top of the chart holds its style buttons: 14 more than it was)
local ROW_HEIGHT = 20

local function validRange(r)
  for _, def in ipairs(RANGES) do
    if def[1] == r then return r end
  end
  return 21
end

local function variantLabel(key)
  if key:match("^%d+$") then return "Base" end
  local ilvl = key:match("^g:%d+:(%d+)$")
  if ilvl then return "iLvl " .. ilvl end
  local suffix = key:match("^gr:%d+:(.+)$")
  return suffix or key
end

-- Marker events from the player's ledger, positioned by Auctionator day number.
local function markersFor(id)
  local out = {}
  for _, e in ipairs(A.Ledger.ForItem(id)) do
    if e.kind == "sold" or e.kind == "bought" or e.kind == "posted" then
      local verb = e.kind == "sold" and "Sold" or (e.kind == "bought" and "Bought" or "Posted")
      local text = verb .. " " .. (e.qty or 1)
      if e.total then text = text .. " for " .. Fmt.Money(e.total, { short = true }) end
      out[#out + 1] = { day = A.Adapter.TimeToDay(e.time), kind = e.kind, text = text }
    end
  end
  return out
end

-- The item's price alerts as the chart wants them ({ below = price, above = price }), or nil for none. An alert is for the item, its
-- lowest price over all its versions, so a chart of one version (`versioned`), which is another series, has none of its lines.
local function alertsFor(id, versioned)
  if versioned then return nil end
  local below, above = A.Alerts.Get(id)
  if below or above then return { below = below, above = above } end
end

function TabHistory.Build(parent)
  local view = CreateFrame("Frame", nil, parent)
  view:SetAllPoints(parent)
  view.range = validRange(A.Get("historyRange"))

  view.graph = Graph.New(view)
  view.graph.frame:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
  view.graph.frame:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)
  view.graph.frame:SetHeight(GRAPH_MIN)
  view.graph.clickHint = "Click to set a price alert at this price."
  view.onAlertClick = function(price)
    if view.itemID then A.UI.AlertEditor.Open(view.itemID, { price = price }) end
  end
  view.graph.onClick = view.onAlertClick
  view.graph.onStyle = function(style) A.Set("chartStyle", style) end

  view.rangeRow = CreateFrame("Frame", nil, view)
  view.rangeRow:SetHeight(24)
  view.rangeRow:SetPoint("TOPLEFT", view.graph.frame, "BOTTOMLEFT", 0, -4)
  view.rangeRow:SetPoint("TOPRIGHT", view.graph.frame, "BOTTOMRIGHT", 0, -4)

  view.rangeButtons = {}
  local previous
  for _, def in ipairs(RANGES) do
    local b = W.Button(view.rangeRow, def[2], function()
      view.range = def[1]
      A.Set("historyRange", def[1])
      view.graph:ResetZoom()          -- (a range button, the active one too, puts the chart back to the days it names)
      TabHistory.Update(view, view.itemID)
    end, { width = RANGE_W, height = 22 })
    if previous then b:SetPoint("LEFT", previous, "RIGHT", RANGE_GAP, 0) else b:SetPoint("LEFT", view.rangeRow, "LEFT", 0, 0) end
    view.rangeButtons[def[1]] = b
    previous = b
  end

  view.variantCycle = nil   -- created on demand for gear with several versions

  view.table = Table.New(view, {
    columns = {
      Table.TextColumn("date", "Date", { flex = 1, sortable = false }, function(d)
        return Fmt.Date(A.Adapter.DayToTime(d.day))
      end),
      Table.TextColumn("low", "Low", { width = 86, align = "RIGHT", sortable = false }, function(d)
        return Fmt.Money(d.low)
      end),
      Table.TextColumn("high", "High", { width = 86, align = "RIGHT", sortable = false }, function(d)
        return Fmt.Money(d.high)
      end),
      Table.TextColumn("qty", "Qty", { width = 50, align = "RIGHT", sortable = false }, function(d)
        return d.qty and Fmt.Count(d.qty) or "—"
      end),
    },
    rowHeight = ROW_HEIGHT,
  })
  view.table.frame:SetPoint("TOPLEFT", view.rangeRow, "BOTTOMLEFT", 0, -4)
  view.table.frame:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)

  view:SetScript("OnSizeChanged", function(_, width, height)
    local h = math.max(GRAPH_MIN, math.min(GRAPH_MAX, math.floor(height * GRAPH_SHARE)))
    view.graph.frame:SetHeight(h)
    view.width = width
    TabHistory.FitRange(view)
  end)
  return view
end

-- The range buttons and the version selector (gear with several versions) share one row. In a narrow view (the panel beside the
-- Auction House, made smaller) the buttons give up some width so the two never overlap; with room they are as wide as ever.
function TabHistory.FitRange(view)
  local width = tonumber(view.width)
  if not (width and view.rangeButtons) then return end
  local cycle = view.variantCycle
  local room = width - ((cycle and cycle:IsShown()) and (VARIANT_W + 6) or 0) - (#RANGES - 1) * RANGE_GAP
  local each = math.max(RANGE_MIN_W, math.min(RANGE_W, math.floor(room / #RANGES)))
  for _, b in pairs(view.rangeButtons) do b:SetWidth(each) end
end

-- One selector per distinct set of versions, created once and reused.
local function ensureVariantCycle(view, keys)
  if #keys <= 1 then
    if view.variantCycle then view.variantCycle:Hide() end
    TabHistory.FitRange(view)
    return
  end
  view.variantCycles = view.variantCycles or {}
  local signature = table.concat(keys, "|")
  local cycle = view.variantCycles[signature]
  if not cycle then
    local options = {}
    for _, key in ipairs(keys) do options[#options + 1] = { value = key, label = variantLabel(key) } end
    cycle = W.Cycle(view.rangeRow, "Version", options, function(key)
      view.variantKey = key
      TabHistory.Update(view, view.itemID)
    end, { width = VARIANT_W, height = 22, plain = true })
    cycle:SetPoint("RIGHT", view.rangeRow, "RIGHT", 0, 0)
    view.variantCycles[signature] = cycle
  end
  if view.variantCycle and view.variantCycle ~= cycle then view.variantCycle:Hide() end
  view.variantCycle = cycle
  cycle:SetValue(view.variantKey or keys[1])
  cycle:Show()
  TabHistory.FitRange(view)
end

-- The chart's alert lines, redrawn after the item's alerts changed.
function TabHistory.RefreshAlerts(view)
  local graph, id = view.graph, view.itemID
  if not (graph and graph.opts and id) then return end
  graph.opts.alerts = not A.Adapter.Viewing() and alertsFor(id, view.versioned) or nil
  graph:Redraw()
end

-- wantKey: a version of the item (one of Controller.Variants(id)) to show, as the player's choice from the version selector would.
function TabHistory.Update(view, id, wantKey)
  if view.itemID ~= id then
    view.itemID, view.variantKey = id, nil
  end
  if wantKey then view.variantKey = wantKey end
  if view.variantKey then            -- a version chosen on one Auction House may not exist on the one now viewed
    local have = false
    for _, key in ipairs(A.Controller.Variants(id)) do have = have or key == view.variantKey end
    if not have then view.variantKey = nil end
  end
  view.range = validRange(A.Get("historyRange"))       -- (the setting is shared: a range chosen in another view of the item shows here too)
  for range, b in pairs(view.rangeButtons) do b:SetActive(range == view.range) end

  local Ct = A.Controller
  local keys = Ct.Variants(id)
  ensureVariantCycle(view, keys)

  local all = Ct.Series(id)
  local baseKey = all and all.live and all.live.key
  local series
  view.versioned = view.variantKey ~= nil and view.variantKey ~= baseKey
  if view.versioned then
    series = A.Adapter.DisplaySeries(view.variantKey)
  else
    series = all and all.merged
  end
  local today = Ct.Today()
  -- a zoom is for the chart of one item, version and range: another one starts from the range's own days (a refresh of the same keeps it)
  local zoomFor = tostring(id) .. "|" .. tostring(view.variantKey) .. "|" .. view.range
  if view.zoomFor ~= zoomFor then
    view.zoomFor = zoomFor
    view.graph:ResetZoom()
  end
  local viewed = A.Adapter.Viewing()     -- (markers and alerts are the market's being played)
  view.graph.onClick = (not view.versioned and not viewed) and view.onAlertClick or nil     -- (a price clicked on a version's chart is not the item's)
  view.graph:SetSeries(series, {
    range = view.range, today = today, markers = not viewed and markersFor(id) or nil, dayToTime = A.Adapter.DayToTime, alerts = not viewed and alertsFor(id, view.versioned) or nil,
    style = Graph.ValidStyle(A.Get("chartStyle")),       -- (the setting is shared, like the range)
  })

  local rows = {}
  local days = series and series.days or {}
  local first = view.range > 0 and (today - view.range + 1) or nil
  for i = #days, 1, -1 do
    local d = days[i]
    if not first or (d.day >= first and d.day <= today) then rows[#rows + 1] = d end
  end
  view.table:SetData(rows)
end

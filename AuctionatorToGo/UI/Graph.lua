local ADDON, A = ...

-- Price history chart, in one of two styles. Both have quantity as bars along the bottom, your sales, purchases and postings as markers
-- and the player's price alerts as lines.
--   * "candles": a candle for each day. Auctionator keeps for a day only its lowest and highest price and how many were listed (not
--     every scan), so a candle is made of those: it CLOSES at the day's lowest price (the price the line style shows), OPENS at the
--     lowest price of the day recorded before it, and its thin line runs from the day's lowest to its highest price (out to the open,
--     when that is beyond them). The body is green when the price rose from the day before, red when it fell, and grey when it did not move.
--   * "line": the daily lowest price as a gold line, with the day's low-to-high as a shaded band.
-- The price scale is fitted to the prices the chart is drawn from (the days' lowest prices), not to the highest high there is: a few
-- very high or very low prices are cut off at the edge of the chart (the candle or the point says so) so that the usual ones stay readable.
-- The chart zooms in time (the + and - buttons, the mouse wheel over it) and pans (drag it), and the price scale is fitted again to the
-- days that are in view.
-- `Graph.Layout` is pure geometry (unit tested); `Graph.New` draws it with pooled lines and textures and handles hover, a click, zoom and drag.
local Theme = A.UI.Theme
local C = Theme.color
local Graph = {}
A.UI.Graph = Graph

Graph.PAD = 6               -- horizontal inset inside the plot
Graph.BAR_FRACTION = 0.2    -- the tallest quantity bar fills this share of the plot height
Graph.CANDLE_MAX = 12       -- the widest a candle's body is, in pixels: half of it fits in PAD, so the first and last candles stay in the plot
Graph.MARGIN = { left = 58, right = 10, top = 28, bottom = 24 }   -- (the top holds the caption and the buttons)
Graph.ZOOM_STEP = 1.5       -- what a notch of the wheel or a press of + or - zooms by
Graph.MIN_DAYS = 3          -- the fewest days the chart can be zoomed in to
Graph.DRAG_PIXELS = 4       -- how far a press has to move before it is a drag and not a click
Graph.FENCE_IQR = 1.5       -- the usual prices: the middle half of them, and this much of their width again on each side...
Graph.FENCE_FLOOR = 0.5     -- ...and at least this share of the upper quarter's price (a price that hardly moves still has room)
Graph.FENCE_MIN_DAYS = 5    -- with fewer days than this in view there is no telling what is usual: nothing is cut off (zoom in to see an odd one)

local floor, max, min = math.floor, math.max, math.min

local MARKER_COLOR = {
  sold = { 0.37, 0.83, 0.37, 1 },
  bought = { 0.30, 0.72, 1, 1 },
  posted = { 0.85, 0.70, 0.30, 1 },
}
Graph.MARKER_COLOR = MARKER_COLOR

local function money(v)
  return A.Format.Money(v, { plain = true, short = true })
end

local function trendOf(open, close)
  if close > open then return "up" end
  if close < open then return "down" end
  return "flat"
end

-- ---------------------------------------------------------------------------
-- Scale, zoom and pan (pure)
-- ---------------------------------------------------------------------------
-- The value a share q (0..1) of the way up a sorted list, between the two neighbours when it falls between them.
local function quantile(sorted, q)
  local pos = (#sorted - 1) * q + 1
  local at = floor(pos)
  local a, b = sorted[at], sorted[min(at + 1, #sorted)]
  return a + (b - a) * (pos - at)
end

-- The lowest and highest price that count as usual among `values`: the middle half of them, stretched by FENCE_IQR times its width
-- (or FENCE_FLOOR of the upper quarter's price, when that is more) on each side. A price outside them is an odd one out, which the
-- chart cuts off at its edge instead of stretching itself to hold. At least one value is always inside.
function Graph.Fences(values)
  local sorted = {}
  for i, v in ipairs(values) do sorted[i] = v end
  if #sorted == 0 then return 0, 0 end
  table.sort(sorted)
  local q1, q3 = quantile(sorted, 0.25), quantile(sorted, 0.75)
  local reach = max(Graph.FENCE_IQR * (q3 - q1), Graph.FENCE_FLOOR * q3)
  return max(0, q1 - reach), q3 + reach
end

-- Prices for the chart's grid: whole coppers, 1, 2 or 5 times a power of ten apart, inside lo..hi, about `want` of them (never more than
-- want + 1, and at least two when there is room for two).
function Graph.NiceTicks(lo, hi, want)
  local span = hi - lo
  if not (span > 0) then return { lo } end
  local raw = span / max(1, want or 4)
  local step = 1
  if raw > 1 then
    local magnitude = 1
    while magnitude * 10 <= raw do magnitude = magnitude * 10 end
    for _, k in ipairs({ 1, 2, 5, 10 }) do
      step = k * magnitude
      if step >= raw then break end
    end
  end
  local ticks = {}
  local v = math.ceil(lo / step - 1e-9) * step
  while v <= hi + 1e-9 do
    ticks[#ticks + 1] = v
    v = v + step
  end
  if #ticks < 2 then ticks = { lo, hi } end
  return ticks
end

-- The days the range buttons show: { first, last } (the days from the day `range` ago to today; all there are for 0). nil with no days.
function Graph.BaseWindow(days, opts)
  if type(days) ~= "table" or #days == 0 then return nil end
  opts = opts or {}
  local range = opts.range or 0
  if range > 0 then
    local last = opts.today or days[#days].day
    return { first = last - range + 1, last = last }
  end
  return { first = days[1].day, last = days[#days].day }
end

-- The days the chart can show at all: from the first day there is a price for to today (or the last price, if that is later).
function Graph.Bounds(days, opts)
  if type(days) ~= "table" or #days == 0 then return nil end
  opts = opts or {}
  return { first = days[1].day, last = max(opts.today or 0, days[#days].day) }
end

-- A window of `len` days starting at `first`, moved to lie inside bounds (it is the bounds, when it is as long as them or longer).
local function fit(first, len, bounds)
  if len >= bounds.last - bounds.first + 1 then return { first = bounds.first, last = bounds.last } end
  first = max(bounds.first, min(first, bounds.last - len + 1))
  return { first = first, last = first + len - 1 }
end

-- A window held inside the bounds (the same length, moved; the bounds themselves when it is as long as they are).
function Graph.Fit(win, bounds)
  return fit(win.first, win.last - win.first + 1, bounds)
end

-- The window after a zoom by `factor` (over 1 zooms in, under 1 out; Graph.ZOOM_STEP is one notch), keeping the day at `anchor` (0 the
-- window's left edge, 1 its right) where it is on the screen. Whole days, never fewer than MIN_DAYS or more than the bounds; the same
-- window when it cannot change.
function Graph.Zoom(win, bounds, factor, anchor)
  local len = win.last - win.first + 1
  local room = bounds.last - bounds.first + 1
  local newLen
  if factor > 1 then
    newLen = max(Graph.MIN_DAYS, min(len - 1, floor(len / factor + 0.5)))
    if len > room then newLen = min(newLen, room) end
  else
    newLen = min(room, max(len + 1, floor(len * (1 / factor) + 0.5)))
    if len >= room then return win end
  end
  if (factor > 1 and newLen >= len) or (factor <= 1 and newLen <= len) then return win end
  anchor = max(0, min(1, anchor or 0.5))
  local at = win.first + anchor * (len - 1)
  return fit(floor(at - anchor * (newLen - 1) + 0.5), newLen, bounds)
end

-- The window moved `days` along (negative: earlier), held inside the bounds.
function Graph.Pan(win, bounds, days)
  return fit(win.first + days, win.last - win.first + 1, bounds)
end

-- ---------------------------------------------------------------------------
-- Geometry
-- ---------------------------------------------------------------------------
-- days: ascending { {day, low, high, qty} }. opts: { range = 7|21|90|0 (all), today = day, style = "candles" | "line" (the default),
-- window = { first, last } (the days to show, instead of the range's: what a zoom or a drag has made of it),
-- markers = { {day, kind, text} }, dayToTime = function(day), alerts = { below = price, above = price } }.
-- Returns nil when nothing falls in the range's window; a window that was asked for and holds no prices is a chart with its dates and no
-- points (`empty`). Coordinates are plot-local with the origin at the bottom left. Every point says what its candle is (open, close,
-- trend...) in either style; only the "candles" style is scaled to show every candle whole.
-- The prices are scaled to the days' lowest prices (and where a candle opened), plus any high that is not an odd one out: see Graph.Fences.
-- What is beyond the top or the bottom is drawn up to the edge and no further, and the point says it (`clipTop`, `clipBottom`).
function Graph.Layout(days, opts, W, H)
  if type(days) ~= "table" or #days == 0 then return nil end
  opts = opts or {}
  W, H = max(W or 0, 1), max(H or 0, 1)
  local range = opts.range or 0

  local candles = opts.style == "candles"
  local window = opts.window
  local selected, before, firstDay, lastDay = {}, {}, nil, nil     -- before[i]: the lowest price of the day recorded before selected[i]
  if window then
    firstDay, lastDay = window.first, window.last
  elseif range > 0 then
    lastDay = opts.today or days[#days].day
    firstDay = lastDay - range + 1
  end
  for i, d in ipairs(days) do
    if not firstDay or (d.day >= firstDay and d.day <= lastDay) then
      selected[#selected + 1] = d
      before[#selected] = days[i - 1] and days[i - 1].low or nil
    end
  end
  if #selected == 0 and not window then return nil end
  if not firstDay then firstDay, lastDay = days[1].day, days[#days].day end

  local pad = Graph.PAD
  local function xOf(day)
    if lastDay == firstDay then return W / 2 end
    return pad + (day - firstDay) / (lastDay - firstDay) * (W - 2 * pad)
  end

  local values, maxQty = {}, nil
  for i, d in ipairs(selected) do
    values[#values + 1] = d.low
    if candles then values[#values + 1] = before[i] or d.low end        -- (a candle starts where the day before closed)
    if d.qty and (not maxQty or d.qty > maxQty) then maxQty = d.qty end
  end
  local fenceLow, fenceHigh = 0, math.huge
  if #selected >= Graph.FENCE_MIN_DAYS then fenceLow, fenceHigh = Graph.Fences(values) end
  local lo, hi
  for _, v in ipairs(values) do
    if v >= fenceLow and v <= fenceHigh then
      if not lo or v < lo then lo = v end
      if not hi or v > hi then hi = v end
    end
  end
  lo, hi = lo or 0, hi or 0
  for _, d in ipairs(selected) do                                         -- (a high stretches the chart only when it is a usual one)
    local top = d.high or d.low
    if top <= fenceHigh and top > hi then hi = top end
  end
  local span = hi - lo
  local margin = span == 0 and max(1, hi * 0.1) or span * 0.08
  local yMin, yMax = max(0, lo - margin), hi + margin
  if yMax <= yMin then yMax = yMin + 1 end
  local function yOf(v) return max(0, min(H, (v - yMin) / (yMax - yMin) * H)) end

  local layout = {
    firstDay = firstDay, lastDay = lastDay, yMin = yMin, yMax = yMax, points = {}, yTicks = {}, xTicks = {}, markers = {}, W = W, H = H,
    style = candles and "candles" or "line", empty = (#selected == 0) or nil,
  }
  -- A candle is as wide as most of the room between two days, up to a largest; always a whole number of pixels, and with a pixel
  -- between it and the next when the days are at least two apart.
  local pitch = (W - 2 * pad) / max(1, lastDay - firstDay)
  local candleWidth = max(1, min(Graph.CANDLE_MAX, floor(pitch * 0.7 + 0.5), floor(pitch) - 1))
  layout.candleWidth = candleWidth
  for i, d in ipairs(selected) do
    local qty, high, prev = d.qty, d.high or d.low, before[i]
    local x = xOf(d.day)
    local open, close = prev or d.low, d.low
    local wickLow, wickHigh = min(open, close, d.low), max(open, close, high)
    local bodyTop, bodyBottom = candles and max(open, close) or d.low, candles and min(open, close) or d.low
    layout.points[i] = {
      x = x, day = d.day, low = d.low, high = high, qty = qty,
      clipTop = bodyTop > yMax or nil, clipBottom = bodyBottom < yMin or nil,
      yLow = yOf(d.low), yHigh = yOf(high),
      yQty = (qty and maxQty and maxQty > 0) and (qty / maxQty * Graph.BAR_FRACTION * H) or 0,
      open = open, close = close, prev = prev, trend = trendOf(open, close),
      change = prev and (close - prev) or nil,
      changePct = (prev and prev > 0) and ((close - prev) / prev * 100) or nil,
      yBodyLow = yOf(min(open, close)), yBodyHigh = yOf(max(open, close)), yWickLow = yOf(wickLow), yWickHigh = yOf(wickHigh),
      bodyLeft = max(0, min(floor(W) - candleWidth, floor(x - candleWidth / 2 + 0.5))),
      wickLeft = floor(x),
    }
  end
  local slots = lastDay - firstDay + 1
  layout.barWidth = max(2, min(24, (W - 2 * pad) / slots * 0.7))

  if #selected > 0 then
    for _, value in ipairs(Graph.NiceTicks(yMin, yMax, 4)) do
      layout.yTicks[#layout.yTicks + 1] = { y = (value - yMin) / (yMax - yMin) * H, value = value, label = money(value) }
    end
  end

  local dayToTime = opts.dayToTime or (A.Adapter and A.Adapter.DayToTime)
  local function dayLabel(day)
    if dayToTime then return A.Format.Date(dayToTime(day)) end
    return tostring(day)
  end
  if firstDay == lastDay then
    layout.xTicks[1] = { x = xOf(firstDay), day = firstDay, label = dayLabel(firstDay) }
  else
    local count = min(5, lastDay - firstDay + 1)
    for i = 0, count - 1 do
      local day = floor(firstDay + (lastDay - firstDay) * i / (count - 1) + 0.5)
      layout.xTicks[#layout.xTicks + 1] = { x = xOf(day), day = day, label = dayLabel(day) }
    end
  end

  local grouped, order = {}, {}
  for _, m in ipairs(opts.markers or {}) do
    if m.day >= firstDay and m.day <= lastDay then
      local key = m.day .. ":" .. m.kind
      local g = grouped[key]
      if not g then
        g = { x = xOf(m.day), day = m.day, kind = m.kind, count = 0, events = {} }
        grouped[key] = g
        order[#order + 1] = g
      end
      g.count = g.count + 1
      g.events[#g.events + 1] = m
    end
  end
  table.sort(order, function(a, b)
    if a.x ~= b.x then return a.x < b.x end
    return a.kind < b.kind
  end)
  layout.markers = order

  -- a price alert is drawn only where it falls within what the chart shows: the chart is scaled to the prices, not to the alerts
  if type(opts.alerts) == "table" then
    for _, side in ipairs({ "below", "above" }) do
      local value = opts.alerts[side]
      if type(value) == "number" and value == value and value >= yMin and value <= yMax then
        layout.alerts = layout.alerts or {}
        layout.alerts[side] = { value = value, y = yOf(value) }
      end
    end
  end
  return layout
end

-- The price at a height in the plot (0 at the bottom, layout.H at the top), held to what the chart shows; nil when there is no chart.
function Graph.PriceAt(layout, y)
  if not layout or type(y) ~= "number" or y ~= y then return nil end
  return layout.yMin + max(0, min(1, y / layout.H)) * (layout.yMax - layout.yMin)
end

function Graph.NearestPoint(layout, x)
  if not layout or #layout.points == 0 then return nil end
  local best, bestDistance
  for i, p in ipairs(layout.points) do
    local d = math.abs(p.x - x)
    if not bestDistance or d < bestDistance then best, bestDistance = i, d end
  end
  return best
end

-- ---------------------------------------------------------------------------
-- Drawing
-- ---------------------------------------------------------------------------
local function pool(owner, kind, create)
  local items = { used = 0 }
  function items.next()
    items.used = items.used + 1
    local item = items[items.used]
    if not item then
      item = create(owner)
      items[items.used] = item
    end
    item:Show()
    return item
  end
  function items.reset()
    for i = 1, #items do items[i]:Hide() end
    items.used = 0
  end
  return items
end

-- A rectangle's bottom edge and height for the heights from `bottom` up to `top`: at least a pixel tall and inside the plot (0..H).
local function vspan(bottom, top, H)
  local h = max(1, top - bottom)
  return max(0, min(bottom, H - h)), h
end

local function setColor(region, c, alpha)
  region:SetColorTexture(c[1], c[2], c[3], alpha or c[4] or 1)
end

-- "candles" or "line": a style that is neither (a saved value that was edited, say) is candles, which is what the chart is.
function Graph.ValidStyle(style)
  return style == "line" and "line" or "candles"
end

Graph.ZOOM_HINT = "Scroll to zoom, drag to move along the days."
local CAPTION = { candles = "One candle a day", line = "Lowest price a day" }
local CAPTION_MIN = 70         -- a caption in less room than this is left out, rather than cut to half a word
-- what the strip's buttons take from the right, from the margin to the caption: Line, Candles, - and + and the gaps between them
local STRIP_W = 44 + 3 + 58 + 8 + 20 + 3 + 20 + 6

function Graph.New(parent)
  local g = { }
  local frame = CreateFrame("Frame", nil, parent)
  g.frame = frame
  local m = Graph.MARGIN

  local plot = CreateFrame("Frame", nil, frame)
  plot:SetPoint("TOPLEFT", frame, "TOPLEFT", m.left, -m.top)
  plot:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -m.right, m.bottom)
  Theme.Fill(plot, C.input)
  Theme.Border(plot, C.borderDim, 1)
  plot:EnableMouse(true)
  g.plot = plot

  g.empty = Theme.Text(plot, "dim", "CENTER")
  g.empty:SetPoint("CENTER", plot, "CENTER", 0, 0)
  g.empty:SetText("No price history recorded for this item yet.")
  g.empty:Hide()

  local function rect(layer) return function(owner)
    local t = owner:CreateTexture(nil, layer)
    return t
  end end
  local function line(layer) return function(owner)
    local l = owner:CreateLine(nil, layer)
    return l
  end end
  local function label(owner)
    return Theme.Text(frame, "dim", "RIGHT")
  end

  g.grid = pool(plot, "line", line("BACKGROUND"))
  g.bars = pool(plot, "rect", rect("BACKGROUND"))
  g.bands = pool(plot, "rect", rect("BORDER"))
  g.wicks = pool(plot, "rect", function(owner) local t = owner:CreateTexture(nil, "ARTWORK"); t:SetDrawLayer("ARTWORK", -2); return t end)
  g.bodies = pool(plot, "rect", function(owner) local t = owner:CreateTexture(nil, "ARTWORK"); t:SetDrawLayer("ARTWORK", -1); return t end)
  g.markerLines = pool(plot, "rect", rect("ARTWORK"))
  g.markerDiamonds = pool(plot, "rect", rect("ARTWORK"))
  g.segments = pool(plot, "line", line("ARTWORK"))
  g.alertLines = pool(plot, "line", line("OVERLAY"))
  g.dots = pool(plot, "rect", rect("OVERLAY"))
  g.caps = pool(plot, "rect", rect("OVERLAY"))
  g.labels = pool(plot, "label", label)

  g.cross = plot:CreateTexture(nil, "OVERLAY")
  setColor(g.cross, C.bright, 0.5)
  g.cross:SetWidth(1)
  g.cross:Hide()
  g.hit = plot:CreateTexture(nil, "OVERLAY")
  setColor(g.hit, C.bright, 1)
  g.hit:SetSize(9, 9)
  g.hit:Hide()

  -- The strip above the plot: what the chart is made of, and the buttons that pick its style.
  g.style = "candles"
  g.caption = Theme.Text(frame, "dim", "LEFT")
  g.styleButtons = {}
  local previous
  for _, def in ipairs({ { "line", "Line", 44 }, { "candles", "Candles", 58 } }) do
    local style = def[1]
    local b = A.UI.Widgets.Button(frame, def[2], function()
      g:ApplyStyle(style)
      g:Redraw()
      if g.onStyle then g.onStyle(style) end
    end, { width = def[3], height = 18 })
    if previous then b:SetPoint("RIGHT", previous, "LEFT", -3, 0) else b:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -m.right, -4) end
    g.styleButtons[style] = b
    previous = b
  end
  -- Zoom: + and - to the left of the style buttons (the wheel over the chart does the same, around the day under the cursor).
  g.zoomButtons = {}
  local function zoomButton(key, text, tip, factor)
    local b = A.UI.Widgets.Button(frame, text, function() g:ZoomBy(factor, 0.5) end, { width = 20, height = 18 })
    b:HookScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine(tip, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() GameTooltip:Hide() end)
    g.zoomButtons[key] = b
    return b
  end
  local zoomOut = zoomButton("zoomOut", "-", "Zoom out: more days. The mouse wheel over the chart does the same.", 1 / Graph.ZOOM_STEP)
  zoomOut:SetPoint("RIGHT", previous, "LEFT", -8, 0)
  local zoomIn = zoomButton("zoomIn", "+", "Zoom in: fewer days, and the prices are fitted to them. The mouse wheel over the chart does the same; drag the chart to move along the days.", Graph.ZOOM_STEP)
  zoomIn:SetPoint("RIGHT", zoomOut, "LEFT", -3, 0)
  g.caption:SetPoint("LEFT", frame, "TOPLEFT", m.left, -13)
  g.caption:SetPoint("RIGHT", zoomIn, "LEFT", -6, 0)
  g.caption:SetWordWrap(false)

  -- Takes a style (one that is not a style is candles), shows which it is on the buttons and the caption. Draws nothing.
  function g:ApplyStyle(style)
    self.style = Graph.ValidStyle(style)
    for name, b in pairs(self.styleButtons) do b:SetActive(name == self.style) end
    self.caption:SetText(CAPTION[self.style])
  end
  g:ApplyStyle(g.style)

  -- -------------------------------------------------------------------------
  -- opts.style: "candles" or "line"; left out, it is as it was. The player's zoom (g.zoom) is kept across a new series for the same
  -- item (the view calls ResetZoom when it is another item, version or range).
  function g:SetSeries(series, opts)
    self.days = series and series.days or nil
    self.opts = opts or {}
    self:ApplyStyle(self.opts.style or self.style)
    self:Redraw()
  end

  -- The days the chart shows now: { first, last }. The player's zoom, held inside the days there are, or else the range's own window.
  function g:Window()
    local bounds = Graph.Bounds(self.days, self.opts)
    if not bounds then return nil end
    if self.zoom then return Graph.Fit(self.zoom, bounds) end
    return Graph.BaseWindow(self.days, self.opts)
  end

  function g:ResetZoom() self.zoom = nil end

  -- Shows these days (a window the player chose) and redraws; nil goes back to the range's own.
  function g:SetWindow(win)
    self.zoom = win and { first = win.first, last = win.last } or nil
    self:Redraw()
  end

  -- Zooms by `factor` (Graph.ZOOM_STEP in, 1 / Graph.ZOOM_STEP out) keeping the day at `anchor` (0 = the left edge, 1 = the right) in
  -- its place. Returns whether the window changed.
  function g:ZoomBy(factor, anchor)
    local win, bounds = self:Window(), Graph.Bounds(self.days, self.opts)
    if not (win and bounds) then return false end
    local new = Graph.Zoom(win, bounds, factor, anchor)
    if new.first == win.first and new.last == win.last then return false end
    self:SetWindow(new)
    return true
  end

  -- Moves along the days (negative: earlier), stopping at the first day there is and at today. Returns whether the window changed.
  function g:PanBy(days)
    local win, bounds = self:Window(), Graph.Bounds(self.days, self.opts)
    if not (win and bounds) then return false end
    local new = Graph.Pan(win, bounds, days)
    if new.first == win.first then return false end
    self:SetWindow(new)
    return true
  end

  -- + can go on while the window is over the fewest days, and - while there are days beyond it.
  function g:UpdateZoomButtons()
    local win, bounds = self:Window(), Graph.Bounds(self.days, self.opts)
    local len = win and (win.last - win.first + 1)
    self.zoomButtons.zoomIn:SetEnabled(len ~= nil and len > Graph.MIN_DAYS)
    self.zoomButtons.zoomOut:SetEnabled(len ~= nil and len < bounds.last - bounds.first + 1)
  end

  -- W, H: the plot's size. The resize handler passes it from the event's own numbers,
  -- because child frames may not have been re-laid-out yet when it fires.
  function g:Redraw(W, H)
    W, H = W or plot:GetWidth(), H or plot:GetHeight()
    for _, p in ipairs({ self.grid, self.bars, self.bands, self.wicks, self.bodies, self.markerLines, self.markerDiamonds, self.segments, self.alertLines, self.dots, self.caps, self.labels }) do
      p.reset()
    end
    self.cross:Hide(); self.hit:Hide()
    self.hoverIndex = nil
    local layout = Graph.Layout(self.days, setmetatable({ style = self.style, window = self.zoom and self:Window() or nil }, { __index = self.opts }), W, H)
    self.layout = layout
    Graph.last = self
    self:UpdateZoomButtons()
    if not layout then
      self.empty:SetText("No price history recorded for this item yet.")
      self.empty:Show()
      return
    end
    if layout.empty then
      self.empty:SetText("No prices were recorded on these days.")
      self.empty:Show()
    else
      self.empty:Hide()
    end

    for _, tick in ipairs(layout.yTicks) do
      local l = self.grid.next()
      l:SetThickness(1)
      setColor(l, C.borderDim, 0.5)
      l:SetStartPoint("BOTTOMLEFT", plot, 0, tick.y)
      l:SetEndPoint("BOTTOMLEFT", plot, W, tick.y)
      local fs = self.labels.next()
      fs:ClearAllPoints()
      fs:SetPoint("RIGHT", plot, "BOTTOMLEFT", -6, tick.y)
      fs:SetText(tick.label)
    end
    for _, tick in ipairs(layout.xTicks) do
      local fs = self.labels.next()
      fs:ClearAllPoints()
      fs:SetPoint("TOP", plot, "BOTTOMLEFT", tick.x, -5)
      fs:SetText(tick.label)
    end

    local candles = layout.style == "candles"
    local bw = layout.barWidth
    for _, p in ipairs(layout.points) do
      if p.yQty >= 1 then
        local bar = self.bars.next()
        bar:ClearAllPoints()
        if candles then
          setColor(bar, C[p.trend], 0.35)
          bar:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", p.bodyLeft, 0)
          bar:SetSize(layout.candleWidth, p.yQty)
        else
          setColor(bar, C.graphBars)
          bar:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", p.x - bw / 2, 0)
          bar:SetSize(bw, p.yQty)
        end
      end
      if candles then
        local colour = C[p.trend]
        local wick = self.wicks.next()
        setColor(wick, colour, 0.9)
        wick:ClearAllPoints()
        local wickY, wickH = vspan(p.yWickLow, p.yWickHigh, H)
        wick:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", p.wickLeft, wickY)
        wick:SetSize(1, wickH)
        local body = self.bodies.next()
        setColor(body, colour)
        body:ClearAllPoints()
        local bodyY, bodyH = vspan(p.yBodyLow, p.yBodyHigh, H)
        body:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", p.bodyLeft, bodyY)
        body:SetSize(layout.candleWidth, bodyH)
      elseif p.yHigh - p.yLow >= 1 then
        local band = self.bands.next()
        setColor(band, C.graphBand)
        band:ClearAllPoints()
        band:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", p.x - bw / 2, p.yLow)
        band:SetSize(bw, p.yHigh - p.yLow)
      end
      -- a price beyond the top or the bottom of the chart: a short bar across the edge where it was cut off
      for _, edge in ipairs({ { p.clipTop, "TOPLEFT", 0 }, { p.clipBottom, "BOTTOMLEFT", 0 } }) do
        if edge[1] then
          local cap = self.caps.next()
          setColor(cap, candles and C[p.trend] or C.graphLine, 1)
          cap:ClearAllPoints()
          cap:SetPoint(edge[2], plot, edge[2], max(0, floor(candles and p.wickLeft or p.x) - 3), edge[3])
          cap:SetSize(7, 2)
        end
      end
    end

    for _, mk in ipairs(layout.markers) do
      local c = MARKER_COLOR[mk.kind] or C.dim
      local vline = self.markerLines.next()
      setColor(vline, c, 0.35)
      vline:ClearAllPoints()
      vline:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", mk.x - 1, 0)
      vline:SetSize(2, H)
      local d = self.markerDiamonds.next()
      setColor(d, c, 1)
      d:ClearAllPoints()
      d:SetSize(8, 8)
      d:SetRotation(math.rad(45))
      d:SetPoint("CENTER", plot, "BOTTOMLEFT", mk.x, H - 6)
    end

    local pts = layout.points
    for i = 1, (candles and 0 or #pts - 1) do
      local seg = self.segments.next()
      seg:SetThickness(2)
      setColor(seg, C.graphLine)
      seg:SetStartPoint("BOTTOMLEFT", plot, pts[i].x, pts[i].yLow)
      seg:SetEndPoint("BOTTOMLEFT", plot, pts[i + 1].x, pts[i + 1].yLow)
    end
    if not candles and #pts <= 60 then
      for _, p in ipairs(pts) do
        local dot = self.dots.next()
        setColor(dot, C.graphLine)
        dot:ClearAllPoints()
        dot:SetSize(5, 5)
        dot:SetPoint("CENTER", plot, "BOTTOMLEFT", p.x, p.yLow)
      end
    end

    for side, alert in pairs(layout.alerts or {}) do
      local colour = side == "below" and C.good or C.amber
      local l = self.alertLines.next()
      l:SetThickness(1)
      setColor(l, colour, 0.9)
      l:SetStartPoint("BOTTOMLEFT", plot, 0, alert.y)
      l:SetEndPoint("BOTTOMLEFT", plot, W, alert.y)
      local fs = self.labels.next()
      fs:ClearAllPoints()
      fs:SetPoint("BOTTOMRIGHT", plot, "BOTTOMLEFT", W - 4, alert.y + 2)
      fs:SetText((side == "below" and "alert: at or below " or "alert: at or above ") .. money(alert.value))
      fs:SetTextColor(colour[1], colour[2], colour[3], 1)
    end
  end

  -- -------------------------------------------------------------------------
  -- Hover: crosshair plus a tooltip for the nearest day
  function g:HoverAt(x)
    local layout = self.layout
    local index = Graph.NearestPoint(layout, x)
    if not index then
      self:ClearHover()
      return
    end
    if index == self.hoverIndex then return end
    self.hoverIndex = index
    local p = layout.points[index]
    self.cross:ClearAllPoints()
    self.cross:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", p.x, 0)
    self.cross:SetHeight(layout.H)
    self.cross:Show()
    self.hit:ClearAllPoints()
    self.hit:SetPoint("CENTER", plot, "BOTTOMLEFT", p.x, p.yLow)
    self.hit:Show()

    local dayToTime = self.opts.dayToTime or (A.Adapter and A.Adapter.DayToTime)
    GameTooltip:SetOwner(plot, "ANCHOR_CURSOR")
    GameTooltip:AddLine(dayToTime and A.Format.Date(dayToTime(p.day)) or tostring(p.day), 1, 0.82, 0)
    GameTooltip:AddDoubleLine("Lowest", A.Format.Money(p.low), 0.8, 0.8, 0.8, 1, 1, 1)
    if p.high ~= p.low then GameTooltip:AddDoubleLine("Highest", A.Format.Money(p.high), 0.8, 0.8, 0.8, 1, 1, 1) end
    if layout.style == "candles" and p.prev then
      GameTooltip:AddDoubleLine("Previous low", A.Format.Money(p.prev), 0.8, 0.8, 0.8, 1, 1, 1)
      if p.changePct then GameTooltip:AddDoubleLine("Change", A.Format.Change(p.changePct / 100), 0.8, 0.8, 0.8, 1, 1, 1) end
    end
    if p.qty then GameTooltip:AddDoubleLine("Quantity", A.Format.Count(p.qty), 0.8, 0.8, 0.8, 1, 1, 1) end
    for _, mk in ipairs(layout.markers) do
      if mk.day == p.day then
        local c = MARKER_COLOR[mk.kind] or C.text
        for _, ev in ipairs(mk.events) do GameTooltip:AddLine(ev.text, c[1], c[2], c[3], true) end
      end
    end
    if self.onClick and self.clickHint then GameTooltip:AddLine(self.clickHint, C.dim[1], C.dim[2], C.dim[3]) end
    GameTooltip:AddLine(Graph.ZOOM_HINT, C.dim[1], C.dim[2], C.dim[3])
    GameTooltip:Show()
  end

  function g:ClearHover()
    self.hoverIndex = nil
    self.cross:Hide()
    self.hit:Hide()
    GameTooltip:Hide()
  end

  local function cursorX()
    local scale = plot:GetEffectiveScale()
    local x = GetCursorPosition()
    return x / scale - plot:GetLeft()
  end

  -- A click on the chart reports the price at the height clicked: g.onClick(price). The chart does not do anything with it itself.
  local function cursorY()
    local scale = plot:GetEffectiveScale()
    local _, y = GetCursorPosition()
    return y / scale - plot:GetBottom()
  end

  -- Dragging the chart moves it along the days (the days under the cursor stay under it); a press that moves less than DRAG_PIXELS is
  -- a click. Released outside the chart, the drag still ends (the next frame sees the button up).
  local function endPress()
    g.press = nil
    if not plot:IsMouseOver() then plot:SetScript("OnUpdate", nil) end
  end

  function g:Tick()
    local press = self.press
    if not press then
      self:HoverAt(cursorX())
      return
    end
    if not IsMouseButtonDown("LeftButton") then
      endPress()
      return
    end
    local dx = cursorX() - press.x
    if not press.moved then
      if math.abs(dx) < Graph.DRAG_PIXELS then return end
      press.moved = true
      self:ClearHover()
    end
    local len = press.win.last - press.win.first + 1
    local bounds = Graph.Bounds(self.days, self.opts)
    if len < 2 or not bounds or not self.layout then return end
    local pitch = (self.layout.W - 2 * Graph.PAD) / (len - 1)
    local moved = Graph.Pan(press.win, bounds, -floor(dx / pitch + 0.5))
    local now = self:Window()
    if now and moved.first ~= now.first then self:SetWindow(moved) end
  end

  plot:SetScript("OnMouseDown", function(_, button)
    if button ~= "LeftButton" or not g.layout then return end
    g.press = { x = cursorX(), win = g:Window(), moved = false }
    plot:SetScript("OnUpdate", function() g:Tick() end)
  end)

  -- A click on the chart (not a drag) reports the price at the height clicked.
  plot:SetScript("OnMouseUp", function(_, button)
    local press = g.press
    if button == "LeftButton" then g.press = nil end
    if button ~= "LeftButton" or (press and press.moved) or not g.onClick or not g.layout then return end
    local price = Graph.PriceAt(g.layout, cursorY())
    if price then g.onClick(price) end
  end)

  plot:EnableMouseWheel(true)
  plot:SetScript("OnMouseWheel", function(_, delta)
    if not g.layout or not delta or delta == 0 then return end
    local anchor = (cursorX() - Graph.PAD) / max(1, g.layout.W - 2 * Graph.PAD)
    g:ZoomBy(delta > 0 and Graph.ZOOM_STEP or 1 / Graph.ZOOM_STEP, anchor)
  end)

  plot:SetScript("OnEnter", function()
    plot:SetScript("OnUpdate", function() g:Tick() end)
  end)
  plot:SetScript("OnLeave", function()
    if not g.press then plot:SetScript("OnUpdate", nil) end
    g:ClearHover()
  end)
  frame:SetScript("OnSizeChanged", function(_, width, height)
    g.caption:SetShown(width - m.left - m.right - STRIP_W >= CAPTION_MIN)
    g:Redraw(width - m.left - m.right, height - m.top - m.bottom)
  end)
  return g
end

-- The line for /atg debug about the chart drawn last: what it shows, whether the player zoomed it, and what it cut off.
function Graph.DebugLines()
  local g = Graph.last
  if not g then return { "Price chart: not drawn yet" } end
  local L = g.layout
  if not L then return { "Price chart: nothing to draw (no prices recorded in the range)" } end
  local days = L.lastDay - L.firstDay + 1
  local line = string.format("Price chart: %s, %d days in view (%d to %d), %s", L.style, days, L.firstDay, L.lastDay,
    g.zoom and "zoomed" or "not zoomed")
  if L.empty then return { line .. ", no prices on these days" } end
  local cut = 0
  for _, p in ipairs(L.points) do if p.clipTop or p.clipBottom then cut = cut + 1 end end
  line = string.format("%s, %d points, prices %s to %s", line, #L.points, money(L.yMin), money(L.yMax))
  if cut > 0 then line = line .. string.format(", %d cut off at the edge", cut) end
  return { line }
end

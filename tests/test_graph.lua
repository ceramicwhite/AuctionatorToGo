local H = require("harness")
local test = H.test

local function load()
  local A = H.newA({ "Core/Init.lua", "Core/Format.lua" }, { date = function(fmt, t) return os.date("!" .. fmt, t) end })
  -- Graph.lua needs the UI namespace; its pure Layout does not touch widgets.
  A.UI = { Theme = { color = setmetatable({}, { __index = function() return { 1, 1, 1, 1 } end }), hex = {} } }
  local f = assert(loadfile(H.addonDir .. "/UI/Graph.lua"))
  H.graphLoader = f
  local ok, err = pcall(f, "AuctionatorToGo", A)
  if not ok then error(err) end
  return A.UI.Graph, A
end

local function day(d, low, high, qty) return { day = d, low = low, high = high or low, qty = qty } end
local THREE = { day(1000, 100, 120, 10), day(1001, 90, 90, 40), day(1002, 110, 130, 20) }

test("Layout places points across the width and scales prices to the height", function()
  local G = load()
  local L = G.Layout(THREE, { range = 0 }, 300, 100)
  H.eq(#L.points, 3)
  H.near(L.points[1].x, G.PAD)
  H.near(L.points[2].x, 150)
  H.near(L.points[3].x, 300 - G.PAD)
  H.truthy(L.yMin <= 90 and L.yMax >= 130)
  H.truthy(L.points[2].yLow < L.points[1].yLow and L.points[1].yLow < L.points[3].yLow, "lower price, lower point")
  for _, p in ipairs(L.points) do
    H.truthy(p.yLow >= 0 and p.yHigh <= 100 and p.yLow <= p.yHigh, "inside the plot")
  end
  H.eq({ L.points[1].low, L.points[1].high, L.points[1].qty, L.points[1].day }, { 100, 120, 10, 1000 })
end)

test("Layout scales quantity bars to the busiest day and gives missing quantities no bar", function()
  local G = load()
  local L = G.Layout({ day(1, 10, 10, 50), day(2, 10, 10, 25), day(3, 10, 10, nil) }, { range = 0 }, 300, 100)
  H.near(L.points[1].yQty, G.BAR_FRACTION * 100)
  H.near(L.points[2].yQty, G.BAR_FRACTION * 100 / 2)
  H.eq(L.points[3].yQty, 0)
  H.truthy(L.barWidth > 0)
end)

test("a single day is centered and flat prices do not divide by zero", function()
  local G = load()
  local L = G.Layout({ day(1005, 1500000, 1500000, 2) }, { range = 0 }, 300, 100)
  H.near(L.points[1].x, 150)
  H.truthy(L.yMax > L.yMin)
  H.truthy(L.points[1].yLow > 0 and L.points[1].yLow < 100)
  local flat = G.Layout({ day(1, 5, 5), day(2, 5, 5) }, { range = 0 }, 300, 100)
  H.truthy(flat.yMax > flat.yMin)
  for _, t in ipairs(flat.yTicks) do H.truthy(t.y >= 0 and t.y <= 100) end
end)

test("a fixed range spans its whole window even when data covers part of it", function()
  local G = load()
  local days = { day(990, 1, 1), day(1000, 100, 100), day(1004, 110, 110) }
  local L = G.Layout(days, { range = 7, today = 1005 }, 300, 100)
  H.eq(#L.points, 2, "days 1000 and 1004 are inside (999..1005); 990 is not")
  H.eq({ L.points[1].day, L.points[2].day }, { 1000, 1004 })
  H.eq({ L.firstDay, L.lastDay }, { 999, 1005 })
  H.near(L.points[2].x, G.PAD + (1004 - 999) / (1005 - 999) * (300 - 2 * G.PAD))
end)

test("range 0 spans the data and nothing in range gives nil", function()
  local G = load()
  local L = G.Layout({ day(10, 1, 1), day(20, 2, 2) }, { range = 0, today = 100 }, 300, 100)
  H.eq({ L.firstDay, L.lastDay }, { 10, 20 })
  H.eq(G.Layout({ day(10, 1, 1) }, { range = 7, today = 100 }, 300, 100), nil)
  H.eq(G.Layout({}, { range = 0 }, 300, 100), nil)
  H.eq(G.Layout(nil, { range = 0 }, 300, 100), nil)
end)

test("ticks are ascending, labelled, and bounded", function()
  local G = load()
  local L = G.Layout(THREE, { range = 0 }, 300, 100)
  H.truthy(#L.yTicks >= 2 and #L.yTicks <= 5, "a few lines: " .. #L.yTicks)
  for i = 2, #L.yTicks do
    H.truthy(L.yTicks[i].y > L.yTicks[i - 1].y)
    H.truthy(L.yTicks[i].value > L.yTicks[i - 1].value)
  end
  H.truthy(L.yTicks[1].label:find("c") or L.yTicks[1].label:find("s") or L.yTicks[1].label:find("g"))
  H.truthy(#L.xTicks >= 2 and #L.xTicks <= 5)
  H.near(L.xTicks[1].x, G.PAD)
  H.near(L.xTicks[#L.xTicks].x, 300 - G.PAD)
end)

test("markers are placed at their day, grouped, and clipped to the window", function()
  local G = load()
  local markers = {
    { day = 1001, kind = "sold", text = "Sold 20" },
    { day = 1001, kind = "sold", text = "Sold 5" },
    { day = 1001, kind = "bought", text = "Bought 1" },
    { day = 900, kind = "sold", text = "too old" },
  }
  local L = G.Layout(THREE, { range = 0, markers = markers }, 300, 100)
  H.eq(#L.markers, 2)
  local sold
  for _, m in ipairs(L.markers) do if m.kind == "sold" then sold = m end end
  H.eq(sold.count, 2)
  H.near(sold.x, 150)
  H.eq(#sold.events, 2)
end)

test("NearestPoint finds the closest day to the cursor", function()
  local G = load()
  local L = G.Layout(THREE, { range = 0 }, 300, 100)
  H.eq(G.NearestPoint(L, 0), 1)
  H.eq(G.NearestPoint(L, 140), 2)
  H.eq(G.NearestPoint(L, 290), 3)
  H.eq(G.NearestPoint(L, 9999), 3)
  H.eq(G.NearestPoint(nil, 10), nil)
end)

test("Layout copes with very small plots", function()
  local G = load()
  H.nothrows(function() G.Layout(THREE, { range = 0 }, 20, 10) end)
  H.nothrows(function() G.Layout(THREE, { range = 0 }, 0, 0) end)
end)

-- ---------------------------------------------------------------------------
-- Price alerts on the chart
-- ---------------------------------------------------------------------------
test("Layout puts a price alert's line at its price when that is within the chart", function()
  local G = load()
  local L = G.Layout(THREE, { range = 0, alerts = { below = 100, above = 125 } }, 300, 100)
  H.truthy(L.alerts, "the lines are there")
  H.near(L.alerts.below.y, (100 - L.yMin) / (L.yMax - L.yMin) * 100)
  H.near(L.alerts.above.y, (125 - L.yMin) / (L.yMax - L.yMin) * 100)
  H.eq(L.alerts.below.value, 100)
  H.eq(L.alerts.above.value, 125)
  H.truthy(L.alerts.below.y < L.alerts.above.y, "the lower price is lower down")
end)

test("a price alert outside what the chart shows has no line, and the chart is not stretched to fit it", function()
  local G = load()
  local plain = G.Layout(THREE, { range = 0 }, 300, 100)
  local L = G.Layout(THREE, { range = 0, alerts = { below = 5, above = 100000 } }, 300, 100)
  H.eq(L.alerts, nil, "neither is in range, so there are no lines at all")
  H.eq({ L.yMin, L.yMax }, { plain.yMin, plain.yMax })
  L = G.Layout(THREE, { range = 0, alerts = { below = plain.yMin, above = plain.yMax } }, 300, 100)
  H.truthy(L.alerts.below and L.alerts.above, "the edges are within")
  L = G.Layout(THREE, { range = 0, alerts = { below = 100 } }, 300, 100)
  H.truthy(L.alerts.below)
  H.eq(L.alerts.above, nil, "only the ones set")
  H.eq(G.Layout(THREE, { range = 0 }, 300, 100).alerts, nil, "no alerts, no lines")
  for _, bad in ipairs({ "x", 0 / 0, -5, math.huge }) do
    L = G.Layout(THREE, { range = 0, alerts = { below = bad, above = bad } }, 300, 100)
    H.eq(L.alerts and (L.alerts.below or L.alerts.above), nil, "not a price: " .. tostring(bad))
  end
end)

test("PriceAt gives the price at a height in the chart, the other way round from where a price is drawn", function()
  local G = load()
  local L = G.Layout(THREE, { range = 0 }, 300, 100)
  H.near(G.PriceAt(L, 0), L.yMin)
  H.near(G.PriceAt(L, 100), L.yMax)
  H.near(G.PriceAt(L, 50), (L.yMin + L.yMax) / 2)
  H.near(G.PriceAt(L, -20), L.yMin, 1e-9, "below the chart is its bottom")
  H.near(G.PriceAt(L, 500), L.yMax, 1e-9, "above it is its top")
  H.near(G.PriceAt(L, L.points[2].yLow), 90, 1e-6, "a point's own height gives its price")
  H.eq(G.PriceAt(nil, 10), nil, "no chart")
  H.eq(G.PriceAt(L, "x"), nil)
  H.eq(G.PriceAt(L, 0 / 0), nil)
end)

-- ---------------------------------------------------------------------------
-- Candles
-- ---------------------------------------------------------------------------
-- A day's candle: it closes at the day's lowest price (the price the line shows), opens where the day before closed, and its thin
-- line runs from the day's lowest to its highest price (and out to the open, when that is outside them).
test("a candle opens at the day before's lowest price and closes at the day's own", function()
  local G = load()
  local L = G.Layout(THREE, { range = 0, style = "candles" }, 300, 100)
  H.eq({ L.points[1].open, L.points[1].close, L.points[1].prev, L.points[1].trend }, { 100, 100, nil, "flat" }, "the first day there is has nothing before it")
  H.eq({ L.points[2].open, L.points[2].close, L.points[2].prev, L.points[2].trend }, { 100, 90, 100, "down" })
  H.eq({ L.points[3].open, L.points[3].close, L.points[3].prev, L.points[3].trend }, { 90, 110, 90, "up" })
  H.near(L.points[2].change, -10)
  H.near(L.points[2].changePct, -10)
  H.near(L.points[3].changePct, 20 / 90 * 100)
  H.eq(L.points[1].changePct, nil, "no change from nothing")
end)

test("the first candle of a window opens where the day before the window closed", function()
  local G = load()
  local days = { day(990, 70, 80), day(1000, 100, 100), day(1004, 110, 110) }
  local L = G.Layout(days, { range = 7, today = 1005, style = "candles" }, 300, 100)
  H.eq(#L.points, 2)
  H.eq({ L.points[1].open, L.points[1].prev, L.points[1].trend }, { 70, 70, "up" }, "day 990 is out of the window but it is what 1000 opened at")
  H.eq({ L.points[2].open, L.points[2].prev }, { 100, 100 }, "days with nothing recorded between are skipped over")
end)

test("a day at the same price as the day before is flat", function()
  local G = load()
  local L = G.Layout({ day(1, 50, 50), day(2, 50, 60) }, { range = 0, style = "candles" }, 300, 100)
  H.eq(L.points[2].trend, "flat")
  H.near(L.points[2].change, 0)
  H.near(L.points[2].changePct, 0)
end)

test("a candle's line covers the day's lowest to highest, and the open when it is beyond them", function()
  local G = load()
  local L = G.Layout(THREE, { range = 0, style = "candles" }, 300, 100)
  local p1, p2, p3 = L.points[1], L.points[2], L.points[3]
  H.near(p1.yWickLow, p1.yBodyLow, 1e-9, "closes at its low: nothing below the body")
  H.truthy(p1.yWickHigh > p1.yBodyHigh, "its high is above the body")
  H.near(p2.yWickHigh, p2.yBodyHigh, 1e-9, "opened at 100, its high is 90: the line runs up to the open")
  H.near(p3.yWickHigh, (130 - L.yMin) / (L.yMax - L.yMin) * 100)
  H.near(p3.yBodyLow, (90 - L.yMin) / (L.yMax - L.yMin) * 100)
  H.near(p3.yBodyHigh, (110 - L.yMin) / (L.yMax - L.yMin) * 100)
  for _, p in ipairs(L.points) do
    H.truthy(p.yWickLow <= p.yBodyLow and p.yBodyLow <= p.yBodyHigh and p.yBodyHigh <= p.yWickHigh, "line over body, body ordered")
    H.truthy(p.yWickLow >= 0 and p.yWickHigh <= 100, "inside the plot")
  end
end)

test("the candle chart is scaled to show every open, and the line chart is as it was", function()
  local G = load()
  local days = { day(1, 500, 500), day(2, 100, 120) }          -- opens at 500, far over its own prices
  local line = G.Layout(days, { range = 0 }, 300, 100)
  local plainStyle = G.Layout(days, { range = 0, style = "line" }, 300, 100)
  local candles = G.Layout(days, { range = 0, style = "candles" }, 300, 100)
  H.eq({ plainStyle.yMin, plainStyle.yMax }, { line.yMin, line.yMax }, "no style, and the line style, are the same")
  H.eq(line.style, "line")
  H.eq(candles.style, "candles")
  H.truthy(candles.yMin <= 100 and candles.yMax >= 500)
  H.truthy(candles.points[2].yWickHigh <= 100 and candles.points[2].yBodyHigh <= 100)
  H.truthy(line.points[2].yHigh <= 100)
  H.eq(G.Layout(days, { range = 0, style = "nonsense" }, 300, 100).style, "line", "a style that is not one is the line")
end)

test("a candle is a whole number of pixels wide, inside the plot, and leaves a gap to the next one when there is room", function()
  local G = load()
  local function days(n)
    local out = {}
    for i = 1, n do out[i] = day(1000 + i, 100 + (i % 7), 110 + (i % 5)) end
    return out
  end
  for _, case in ipairs({ { 7, 270 }, { 21, 270 }, { 90, 270 }, { 90, 700 }, { 300, 700 }, { 1, 270 }, { 2, 120 }, { 40, 60 } }) do
    local n, width = case[1], case[2]
    local L = G.Layout(days(n), { range = 0, style = "candles" }, width, 100)
    local label = n .. " days in " .. width
    H.truthy(L.candleWidth >= 1 and L.candleWidth <= G.CANDLE_MAX and L.candleWidth == math.floor(L.candleWidth), "whole pixels, " .. label)
    local previous
    for _, p in ipairs(L.points) do
      H.truthy(p.bodyLeft >= 0 and p.bodyLeft + L.candleWidth <= width, "body inside the plot, " .. label)
      H.truthy(p.wickLeft >= 0 and p.wickLeft + 1 <= width, "line inside the plot, " .. label)
      H.truthy(p.wickLeft >= p.bodyLeft and p.wickLeft < p.bodyLeft + L.candleWidth, "line within the body's width, " .. label)
      if previous and (p.x - previous.x) >= 2 then
        H.truthy(p.bodyLeft >= previous.bodyLeft + L.candleWidth + 1, "a gap between candles, " .. label)
      end
      previous = p
    end
  end
end)

test("candles stay inside a plot whose width is not a whole number of pixels", function()
  local G = load()
  for _, width in ipairs({ 270.6, 333.3, 120.9, 61.5 }) do
    for _, n in ipairs({ 2, 5 }) do
      local days = {}
      for i = 1, n do days[i] = day(1000 + i, 100 + i, 120) end
      local L = G.Layout(days, { range = 0, style = "candles" }, width, 100)
      H.eq(#L.points, n)
      for _, p in ipairs(L.points) do
        H.truthy(p.bodyLeft >= 0 and p.bodyLeft + L.candleWidth <= width, "body inside " .. width .. " with " .. n .. " days: " .. p.bodyLeft .. "+" .. L.candleWidth)
      end
    end
  end
end)

test("a candle is as wide as the room allows, up to the largest", function()
  local G = load()
  local few = G.Layout({ day(1, 10, 10), day(2, 12, 12) }, { range = 0, style = "candles" }, 300, 100)
  H.eq(few.candleWidth, G.CANDLE_MAX)
  local many = {}
  for i = 1, 100 do many[i] = day(i, 10 + i % 3, 20) end
  local L = G.Layout(many, { range = 0, style = "candles" }, 300, 100)
  H.truthy(L.candleWidth < few.candleWidth and L.candleWidth >= 1)
end)

test("a single day is one centred candle that does not divide by zero", function()
  local G = load()
  local L = G.Layout({ day(1005, 1500000, 1500000, 2) }, { range = 0, style = "candles" }, 300, 100)
  H.eq({ L.points[1].open, L.points[1].close, L.points[1].trend }, { 1500000, 1500000, "flat" })
  H.truthy(L.yMax > L.yMin)
  H.truthy(L.points[1].yBodyLow >= 0 and L.points[1].yBodyHigh <= 100)
  H.near(L.points[1].x, 150)
  H.nothrows(function() G.Layout(THREE, { range = 0, style = "candles" }, 20, 10) end)
  H.nothrows(function() G.Layout(THREE, { range = 0, style = "candles" }, 0, 0) end)
end)

test("the line chart's points still carry what a candle needs", function()
  local G = load()
  local L = G.Layout(THREE, { range = 0 }, 300, 100)
  H.eq({ L.points[2].open, L.points[2].close, L.points[2].trend }, { 100, 90, "down" })
end)

-- ---------------------------------------------------------------------------
-- A price scale fitted to the prices
-- ---------------------------------------------------------------------------
-- Empty Vial as a player saw it: a day's lowest price of 4c-9c with one day at 35c, and highs now and then of 2s 15c, which made the
-- chart run from 0c to 2s 15c and every candle a speck at the bottom of it.
local function vial()
  local lows = { 5, 6, 5, 9, 8, 7, 5, 6, 35, 5, 9, 7, 6, 5, 8, 9, 7, 6, 5, 4, 5 }
  local days = {}
  for i, low in ipairs(lows) do days[i] = day(1000 + i, low, (i % 5 == 0) and 215 or low + 2, 100 * i) end
  return days
end

test("a few very high prices do not flatten the rest: the chart is fitted to the days' lowest prices", function()
  local G = load()
  for _, style in ipairs({ "candles", "line" }) do
    local L = G.Layout(vial(), { range = 0, style = style }, 300, 100)
    H.truthy(L.yMax < 20, style .. ": the top is near the usual prices, not the 2s highs: " .. L.yMax)
    H.truthy(L.yMin >= 0 and L.yMin <= 4, style .. ": the bottom is near them too: " .. L.yMin)
  end
  local L = G.Layout(vial(), { range = 0, style = "candles" }, 300, 100)
  local p = L.points[4]                                       -- from 5c to 9c
  H.truthy(p.yBodyHigh - p.yBodyLow >= 20, "a normal day's candle is a fifth of the chart or more: " .. (p.yBodyHigh - p.yBodyLow))
end)

test("a price beyond the top is cut off at the edge of the chart, and the candle says so", function()
  local G = load()
  local L = G.Layout(vial(), { range = 0, style = "candles" }, 300, 100)
  local spike, odd = L.points[5], L.points[9]                 -- a 215c high over normal prices; a day whose lowest price was 35c
  H.eq(spike.yWickHigh, 100, "its line runs to the top and stops")
  H.falsy(spike.clipTop, "its prices are all in view: only the high is not")
  H.truthy(odd.clipTop, "the day's own price is beyond the top")
  H.eq({ odd.yBodyHigh, odd.yLow }, { 100, 100 })
  H.eq(odd.low, 35, "what it was is still there, for the tooltip")
  for _, q in ipairs(L.points) do
    H.truthy(q.yLow >= 0 and q.yLow <= 100 and q.yHigh <= 100 and q.yBodyLow >= 0 and q.yBodyHigh <= 100 and q.yWickLow >= 0 and q.yWickHigh <= 100,
      "every drawn height is inside the plot")
    H.truthy(q.yBodyHigh - q.yBodyLow >= 0 and q.yWickHigh >= q.yWickLow)
  end
  local line = G.Layout(vial(), { range = 0, style = "line" }, 300, 100)
  H.eq(line.points[5].yHigh, 100, "the line chart's band is cut off too")
  H.truthy(line.points[9].clipTop)
end)

test("a price far below the rest is cut off at the bottom", function()
  local G = load()
  local days = {}
  for i, low in ipairs({ 100, 102, 98, 101, 100, 99, 100, 5 }) do days[i] = day(1000 + i, low, low + 3) end
  local L = G.Layout(days, { range = 0, style = "candles" }, 300, 100)
  H.truthy(L.yMin > 50, "the bottom is near the usual prices: " .. L.yMin)
  H.truthy(L.points[8].clipBottom)
  H.eq(L.points[8].yLow, 0)
  H.eq(L.points[8].low, 5)
  H.falsy(L.points[8].clipTop)
end)

test("prices in the same neighbourhood are never cut off, however they move", function()
  local G = load()
  for _, style in ipairs({ "candles", "line" }) do
    local L = G.Layout(THREE, { range = 0, style = style }, 300, 100)
    H.truthy(L.yMin <= 90 and L.yMax >= 130, style .. ": everything is in view")
    for _, p in ipairs(L.points) do H.falsy(p.clipTop or p.clipBottom, style .. ": nothing cut") end
  end
  -- a price that doubled and stayed there is a second level, not an odd one out
  local days = {}
  for i = 1, 20 do days[i] = day(1000 + i, i <= 10 and 100 or 200, i <= 10 and 110 or 210) end
  local L = G.Layout(days, { range = 0, style = "candles" }, 300, 100)
  for _, p in ipairs(L.points) do H.falsy(p.clipTop or p.clipBottom, "both levels are in view") end
  -- a single day, and two days that are far apart in price, have nothing to be odd against
  H.falsy(G.Layout({ day(1, 5, 5) }, { range = 0 }, 300, 100).points[1].clipTop)
  L = G.Layout({ day(1, 5, 5), day(2, 500, 500) }, { range = 0 }, 300, 100)
  H.falsy(L.points[1].clipBottom or L.points[2].clipTop)
end)

test("with fewer than five days in view nothing is cut off, so zooming in on an odd day shows it", function()
  local G = load()
  local few = G.Layout({ day(1, 5, 7), day(2, 6, 215), day(3, 5, 7), day(4, 35, 36) }, { range = 0, style = "candles" }, 300, 100)
  H.truthy(few.yMax >= 215, "four days say nothing about what is usual: " .. few.yMax)
  for _, p in ipairs(few.points) do H.falsy(p.clipTop or p.clipBottom) end
  local zoomed = G.Layout(vial(), { range = 0, style = "candles", window = { first = 1008, last = 1010 } }, 300, 100)
  H.eq(#zoomed.points, 3)
  H.truthy(zoomed.yMax >= 35, "the 35c day is in view when the window is three days: " .. zoomed.yMax)
  for _, p in ipairs(zoomed.points) do H.falsy(p.clipTop or p.clipBottom) end
  local five = G.Layout(vial(), { range = 0, style = "candles", window = { first = 1005, last = 1009 } }, 300, 100)
  H.eq(#five.points, 5)
  H.truthy(five.points[5].clipTop, "five days is enough to tell")
end)

test("Fences gives the prices that count as usual, and holds for any list of prices", function()
  local G = load()
  local lo, hi = G.Fences({ 5, 5, 6, 5, 7, 5, 35 })
  H.truthy(lo <= 5 and hi >= 7 and hi < 35, lo .. " .. " .. hi)
  lo, hi = G.Fences({ 100 })
  H.truthy(lo <= 100 and hi >= 100)
  lo, hi = G.Fences({ 0, 0, 0 })
  H.eq({ lo, hi }, { 0, 0 })
  for _, values in ipairs({ { 1, 2 }, { 3, 3, 3, 3 }, { 1, 1000000 }, { 10, 20, 30, 40, 50, 60, 70, 80, 90, 100 } }) do
    lo, hi = G.Fences(values)
    H.truthy(lo >= 0 and lo <= hi)
    local inside = 0
    for _, v in ipairs(values) do if v >= lo and v <= hi then inside = inside + 1 end end
    H.truthy(inside >= 1, "at least one price is inside")
  end
end)

test("NiceTicks puts the grid at round whole prices inside the chart", function()
  local G = load()
  local function check(lo, hi)
    local ticks = G.NiceTicks(lo, hi, 4)
    H.truthy(#ticks >= 2 and #ticks <= 6, lo .. ".." .. hi .. " gives " .. #ticks .. " ticks")
    for i, v in ipairs(ticks) do
      H.truthy(v >= lo and v <= hi, "inside " .. lo .. ".." .. hi .. ": " .. v)
      H.eq(v, math.floor(v), "a whole number of copper")
      if i > 1 then H.truthy(v > ticks[i - 1]) end
    end
    return ticks
  end
  H.eq(check(3, 9), { 4, 6, 8 })
  H.eq(check(4, 5), { 4, 5 }, "one copper apart is the least")
  check(0, 215)
  check(2.5, 9.5)
  check(11200000, 11800000)
  check(0, 1)
  check(86.8, 133.2)
  H.eq(check(0, 100), { 0, 50, 100 })
  H.eq(#G.NiceTicks(5, 5, 4) >= 1, true, "a chart that is one price still has a line")
end)

test("the chart's grid is made of round prices, with the labels of them", function()
  local G = load()
  local L = G.Layout(vial(), { range = 0, style = "candles" }, 300, 100)
  H.truthy(#L.yTicks >= 2 and #L.yTicks <= 6)
  for i, t in ipairs(L.yTicks) do
    H.truthy(t.value >= L.yMin and t.value <= L.yMax and t.y >= 0 and t.y <= 100)
    H.near(t.y, (t.value - L.yMin) / (L.yMax - L.yMin) * 100, 1e-9)
    H.eq(t.value, math.floor(t.value))
    H.truthy(t.label:find("c", 1, true), t.label)
    if i > 1 then H.truthy(t.y > L.yTicks[i - 1].y) end
  end
  local labels = {}
  for _, t in ipairs(L.yTicks) do labels[t.label] = (labels[t.label] or 0) + 1 end
  for label, n in pairs(labels) do H.eq(n, 1, "no two lines with one label: " .. label) end
end)

-- ---------------------------------------------------------------------------
-- Zoom and pan
-- ---------------------------------------------------------------------------
local BOUNDS = { first = 1000, last = 1099 }

test("zooming in shrinks the window around the day under the cursor", function()
  local G = load()
  local win = { first = 1070, last = 1099 }
  local function zoom(anchor) local z = G.Zoom(win, BOUNDS, G.ZOOM_STEP, anchor); return { z.first, z.last } end
  H.eq(zoom(1), { 1080, 1099 }, "the right edge stays")
  H.eq(zoom(0), { 1070, 1089 }, "the left edge stays")
  H.eq(zoom(0.5), { 1075, 1094 }, "the middle stays")
  for _, anchor in ipairs({ 0, 0.25, 0.5, 0.8, 1 }) do
    local z = G.Zoom(win, BOUNDS, G.ZOOM_STEP, anchor)
    local before = win.first + anchor * (win.last - win.first)
    local after = z.first + anchor * (z.last - z.first)
    H.truthy(math.abs(before - after) <= 1, "the day under the cursor stays under it: " .. before .. " vs " .. after)
    H.truthy(z.last - z.first < win.last - win.first, "smaller")
  end
end)

test("zooming out grows the window, within the days there are", function()
  local G = load()
  local z = G.Zoom({ first = 1080, last = 1099 }, BOUNDS, 1 / G.ZOOM_STEP, 1)
  H.eq({ z.first, z.last }, { 1070, 1099 })
  z = G.Zoom({ first = 1000, last = 1019 }, BOUNDS, 1 / G.ZOOM_STEP, 1)
  H.eq({ z.first, z.last }, { 1000, 1029 }, "pushed back inside the days there are")
  z = G.Zoom({ first = 1080, last = 1099 }, BOUNDS, 1 / G.ZOOM_STEP, 0)
  H.eq({ z.first, z.last }, { 1070, 1099 }, "cannot go past today: it slides back")
  z = G.Zoom({ first = 1000, last = 1099 }, BOUNDS, 1 / G.ZOOM_STEP, 0.5)
  H.eq({ z.first, z.last }, { 1000, 1099 }, "all of it already")
end)

test("zooming stops at the fewest days and at all of them, and a step always changes the window when it can", function()
  local G = load()
  local win = { first = 1000, last = 1099 }
  local seen = 0
  while seen < 40 do
    local z = G.Zoom(win, BOUNDS, G.ZOOM_STEP, 0.5)
    if z.first == win.first and z.last == win.last then break end
    H.truthy(z.last - z.first < win.last - win.first, "each step is smaller")
    win = z
    seen = seen + 1
  end
  H.eq(win.last - win.first + 1, G.MIN_DAYS, "stops at the fewest days")
  H.truthy(seen < 40)
  seen = 0
  while seen < 40 do
    local z = G.Zoom(win, BOUNDS, 1 / G.ZOOM_STEP, 0.5)
    if z.first == win.first and z.last == win.last then break end
    H.truthy(z.last - z.first > win.last - win.first, "each step is bigger")
    win = z
    seen = seen + 1
  end
  H.eq({ win.first, win.last }, { 1000, 1099 }, "back to all of them")
  -- a window wider than the days there are (a 90 day range on an item with 20 days) zooms to the days
  local z = G.Zoom({ first = 940, last = 1029 }, { first = 1010, last = 1029 }, G.ZOOM_STEP, 1)
  H.eq({ z.first, z.last }, { 1010, 1029 })
end)

test("panning moves the window along the days and stops at the first day and at today", function()
  local G = load()
  local win = { first = 1070, last = 1089 }
  local p = G.Pan(win, BOUNDS, -5)
  H.eq({ p.first, p.last }, { 1065, 1084 })
  p = G.Pan(win, BOUNDS, 3)
  H.eq({ p.first, p.last }, { 1073, 1092 })
  p = G.Pan(win, BOUNDS, -500)
  H.eq({ p.first, p.last }, { 1000, 1019 })
  p = G.Pan(win, BOUNDS, 500)
  H.eq({ p.first, p.last }, { 1080, 1099 })
  p = G.Pan({ first = 1000, last = 1099 }, BOUNDS, 7)
  H.eq({ p.first, p.last }, { 1000, 1099 }, "nothing to move when it shows all of them")
end)

test("the range's own window and the days there are come from the series", function()
  local G = load()
  local days = {}
  for i = 1, 30 do days[i] = day(1000 + i, 100, 120) end
  H.eq(G.BaseWindow(days, { range = 7, today = 1030 }), { first = 1024, last = 1030 })
  H.eq(G.BaseWindow(days, { range = 0, today = 1035 }), { first = 1001, last = 1030 })
  H.eq(G.Bounds(days, { today = 1035 }), { first = 1001, last = 1035 })
  H.eq(G.Bounds(days, {}), { first = 1001, last = 1030 })
  H.eq(G.Bounds(days, { today = 1010 }), { first = 1001, last = 1030 }, "never short of the last day there is")
  H.eq(G.BaseWindow({}, { range = 7 }), nil)
  H.eq(G.Bounds(nil, {}), nil)
end)

test("Layout draws the window it is given, fitted to the prices in it", function()
  local G = load()
  local days = {}
  for i = 1, 30 do days[i] = day(1000 + i, 100 + i * 10, 110 + i * 10) end
  local all = G.Layout(days, { range = 0, style = "candles" }, 300, 100)
  local L = G.Layout(days, { range = 21, today = 1030, window = { first = 1010, last = 1014 }, style = "candles" }, 300, 100)
  H.eq({ L.firstDay, L.lastDay }, { 1010, 1014 })
  H.eq(#L.points, 5)
  H.near(L.points[1].x, G.PAD)
  H.near(L.points[5].x, 300 - G.PAD)
  H.truthy(L.yMax < all.yMax and L.yMin > all.yMin, "the prices of those days fill the chart: " .. L.yMin .. ".." .. L.yMax)
  H.truthy(L.points[1].open <= 100 + 10 * 10 and L.points[1].open == days[9].low, "the first candle opens where the day before closed")
end)

test("a window with no prices in it is a chart with a date axis and nothing drawn, not no chart", function()
  local G = load()
  local days = {}
  for i = 1, 5 do days[i] = day(1000 + i, 100, 110) end
  days[6] = day(1100, 100, 110)
  local L = G.Layout(days, { range = 0, window = { first = 1030, last = 1040 } }, 300, 100)
  H.truthy(L, "a chart")
  H.eq(#L.points, 0)
  H.truthy(L.empty)
  H.truthy(#L.xTicks >= 2, "the dates are there")
  H.eq(L.xTicks[1].day, 1030)
  H.eq(G.NearestPoint(L, 10), nil)
  H.eq(G.Layout(days, { range = 0 }, 300, 100).empty, nil)
end)

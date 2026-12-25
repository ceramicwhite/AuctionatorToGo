local ADDON, A = ...

-- The deal finder: items whose lowest price now is under what they are worth, as the profit to be made by buying at the lowest price
-- and selling again. Three kinds of deal:
--   flip    buy at the lowest price and sell again on the Auction House at the usual price (the median of the item's daily lows),
--           which keeps its cut (Data/Fees.lua). Needs MIN_DAYS of prices behind it.
--   vendor  buy and sell to a vendor, which pays the vendor price and keeps nothing. Needs no history.
--   rare    a flip of an item that is seldom listed (3 or fewer on the market, typically), worth RARE_WORTH or more, found at its
--           cheapest yet and RARE_RATIO or less of the usual price. Such an item is listed on few days, so it needs only RARE_MIN_DAYS.
-- Every deal needs a price from today or yesterday (MAX_AGE), and pays at least MIN_PROFIT copper and MIN_MARGIN of what is paid. When
-- both a flip and a vendor sale would pay, the one that pays more is the deal (a tie goes to the vendor, which cannot fall through).
-- How many are for sale at that price is the count Data/Depth.lua kept from the scan; with it the deal's `total` is the profit on all
-- of them, and without it one is counted. Nothing here touches a widget: the Overview lists the deals (Core/Overview.lua) and
-- UI/DealToast.lua tells of the new ones after a scan.
--
-- deal = { id, s (the item's summary), kind, price (copper each), worth (copper each: what it sells for before the cut),
--          profit (copper each, after the cut), margin (profit / price), units (at the lowest price; nil when not known),
--          total (profit on all of them), rate (units sold a day; nil when not known) }
local Deals = {}
A.Deals = Deals

Deals.KINDS = { "flip", "vendor", "rare" }
Deals.MIN_DAYS = 5               -- days of prices a flip needs
Deals.RARE_MIN_DAYS = 3          -- and a rare
Deals.MAX_AGE = 1                -- days old the price may be
Deals.MIN_PROFIT = 100           -- copper each
Deals.MIN_MARGIN = 0.05
Deals.RARE_QTY = 3               -- listed at a time, typically
Deals.RARE_WORTH = 500000        -- 50 gold
Deals.RARE_RATIO = 0.8
Deals.ALERT_TOTAL = 50000        -- the message after a scan: at least 5 gold of profit in all...
Deals.ALERT_MARGIN = 0.10        -- ...and at least 10% on what is paid

local CHUNK = 1500               -- most items looked at in one frame...
local BUDGET_MS = 6              -- ...and no more than this much time per frame

local floor = math.floor

local function isPrice(v) return type(v) == "number" and v >= 1 and v < math.huge end
local function isCount(v) return type(v) == "number" and v == floor(v) and v >= 1 and v < math.huge end

-- The deal for buying at `price` and selling for `net` (what the sale pays), or nil when it does not pay enough.
local function deal(kind, price, worth, net)
  local profit = net - price
  if profit < Deals.MIN_PROFIT then return nil end
  local margin = profit / price
  if margin < Deals.MIN_MARGIN then return nil end
  return { kind = kind, price = price, worth = worth, profit = profit, margin = margin }
end

-- Adds what is known of the market for the item: how many are at the lowest price and how many sell a day.
local function fill(d, units, rate)
  d.units = isCount(units) and units or nil
  d.rate = (type(rate) == "number" and rate >= 0 and rate < math.huge) and rate or nil
  d.total = d.profit * (d.units or 1)
  return d
end

-- Whether an item is a rare at this price: seldom listed, worth a lot, at its cheapest and well under the usual price.
local function isRare(s, price, worth)
  return s.nDays >= Deals.RARE_MIN_DAYS and type(s.qtyMed) == "number" and s.qtyMed <= Deals.RARE_QTY
    and worth >= Deals.RARE_WORTH and price / worth <= Deals.RARE_RATIO and type(s.low) == "number" and price <= s.low
end

-- The deal an item is, or nil. `s` is its summary (Data/Stats.lua, with its price in `last`); extra: vendor (copper a vendor
-- pays), units (how many are at the lowest price), rate (how many sell a day).
function Deals.Evaluate(s, extra)
  if type(s) ~= "table" or s.communityPrice then return nil end      -- (a price that is the community file's is not one this player saw)
  extra = type(extra) == "table" and extra or {}
  local price = s.last
  if not isPrice(price) then return nil end
  if type(s.ageDays) ~= "number" or not (s.ageDays <= Deals.MAX_AGE) then return nil end

  local best
  local vendor = extra.vendor
  if isPrice(vendor) then best = deal("vendor", price, vendor, vendor) end

  if isPrice(s.med) and type(s.nDays) == "number" then
    local worth = floor(s.med)
    local kind = isRare(s, price, worth) and "rare" or (s.nDays >= Deals.MIN_DAYS and "flip")
    local net = kind and A.Fees.Net(worth)
    local flip = net and deal(kind, price, worth, net)
    if flip and (not best or flip.profit > best.profit) then best = flip end
  end
  return best and fill(best, extra.units, extra.rate)
end

-- ---------------------------------------------------------------------------
-- Every item
-- ---------------------------------------------------------------------------
-- What is looked up of an item: { ids = the items, summary(id), depth(id) (the Controller's), vendor(id), rate(id) }. The Controller's own
-- by default.
local function context()
  local Controller = A.Controller
  return {
    ids = Controller.ids, summary = Controller.Summary, depth = Controller.Depth, vendor = Controller.VendorOf,
    rate = A.Sold and A.Sold.ForItem,
  }
end

-- The item's deal, with its id and summary, or nil. Only what is a deal is asked about the market.
local function look(ctx, id)
  local s = ctx.summary(id)
  if not s then return nil end
  local d = Deals.Evaluate(s, { vendor = ctx.vendor and ctx.vendor(id) })
  if not d then return nil end
  local _, atLow, fromScan
  if ctx.depth then _, atLow, fromScan = ctx.depth(id) end
  fill(d, fromScan and atLow or nil, ctx.rate and ctx.rate(id))
  d.id, d.s = id, s
  return d
end

-- All the deals, in the order of the items, at once. An item whose lookups fail is left out, not the rest.
function Deals.Rows(ctx)
  ctx = ctx or context()
  local rows = {}
  for _, id in ipairs(ctx.ids) do
    local ok, d = pcall(look, ctx, id)
    if ok and d then rows[#rows + 1] = d end
  end
  return rows
end

local generation = 0

-- A look under way says nothing: what it was looking at has changed (Controller.Reload).
function Deals.Cancel() generation = generation + 1 end

-- All the deals, a slice of a frame at a time, handed to done(rows). A newer Find gives way to the older one: the older says nothing.
function Deals.Find(ctx, done)
  ctx = ctx or context()
  generation = generation + 1
  local mine = generation
  local ids, rows, i = ctx.ids, {}, 1
  local function step()
    if mine ~= generation then return end
    i = A.RunBudgeted(i, #ids, CHUNK, BUDGET_MS, function(k)
      local ok, d = pcall(look, ctx, ids[k])
      if ok and d then rows[#rows + 1] = d end
    end)
    if i <= #ids then
      A.After(0, step)
    else
      done(rows)
    end
  end
  step()
end

-- ---------------------------------------------------------------------------
-- After a scan
-- ---------------------------------------------------------------------------
-- When the prices are read again and a scan has been made since they were last read (the time of the last scan has moved), the deals
-- that are worth a message and were not on the last look are told in DEALS_FOUND, as a list of deals, the most profitable first. The
-- first read after the game opens tells nothing: what was found is not news. A read with no new scan (a reset, a copy of Zygor's
-- prices that changed nothing) tells nothing either, but is remembered, so that what it found is not told as new by the next scan.
-- A deal that stops being worth a message is forgotten, and told again if it comes back. The option `dealAlerts` turns the telling off.
Deals.primed, Deals.stamp = false, nil
local seen = {}                  -- [item id] = true: the deals worth a message on the last look

local function worthTelling(d) return d.total >= Deals.ALERT_TOTAL and d.margin >= Deals.ALERT_MARGIN end

local function byProfit(a, b)
  if a.total ~= b.total then return a.total > b.total end
  return a.id < b.id
end

function Deals.OnReloaded(ctx)
  if A.Adapter.Viewing() then return end       -- another Auction House's deals are nothing to announce
  local stamp = A.Adapter.LastScan().time
  Deals.Find(ctx, function(rows)
    local now, fresh = {}, {}
    for _, d in ipairs(rows) do
      if worthTelling(d) then
        now[d.id] = true
        if not seen[d.id] then fresh[#fresh + 1] = d end
      end
    end
    -- the time is kept only now: a look that a newer one replaced must not have used up the scan's news
    local news = Deals.primed and stamp ~= Deals.stamp
    Deals.primed, Deals.stamp, seen = true, stamp, now
    if news and #fresh > 0 and A.Get("dealAlerts") ~= false then
      table.sort(fresh, byProfit)
      A.Bus.Fire("DEALS_FOUND", fresh)
    end
  end)
end

A.Bus.On("DATA_RELOADED", function() Deals.OnReloaded() end)

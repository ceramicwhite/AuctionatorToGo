local ADDON, A = ...

-- Zygor Guides (Forever) scans the Auction House too and keeps what it saw. When it is installed, Auctionator To Go reads that scan as
-- a second source of prices beside Auctionator's, and the prices go into the saved file for the website as well. Zygor is
-- optional: nothing here does anything unless its database exists, and Auctionator stays the one required addon.
--
-- This is the only file that knows how Zygor stores a scan (the same rule Data/Adapter.lua keeps for Auctionator), and it only
-- reads: Zygor's tables are never written. Zygor keeps ONE snapshot of its last full scan and no history:
--   ZGV.db.factionrealm.LastScan                         the unix time the scan started arriving
--   ZGV.db.factionrealm.gold_scan_data[today][itemId]    { [unit buyout price in copper] = quantity at that price }
-- (`today` is always 1.) ZGV.db is Zygor's AceDB, which has already picked this character's faction and ruleset, so no key is
-- built here. Zygor leaves out your own auctions and auctions with no buyout.
--
-- Each new scan is copied into Auctionator To Go's own saved data, one price day per item, so the history Zygor does not keep builds
-- up here one day at a time, up to Auctionator's history window. The Adapter then reads Auctionator's days and these as one
-- series. Zygor stores a bare item id, with no item level or random suffix, so a weapon or armor has one price here: its
-- lowest over all its versions. That is exactly what Auctionator keeps under such an item's plain key ("123": every scan adds
-- each version's auctions to it, and a version also gets a key of its own, "g:123:200", only from item level 168), so the plain
-- key is updated from Zygor's scan like any other item's, and the keys of single versions are left to Auctionator. (Before 2.6.1
-- they were left out, and a piece of gear kept the price of Auctionator's last scan beside a status that said the newest scan
-- was Zygor's.)
--
-- LastScan is not proof that the table holds a whole new scan. Zygor moves it when a scan starts arriving but empties and
-- refills the table only once analysis starts, so a scan that times out or fails leaves the new time over the old table, and one
-- cut short by a reload or a closed window leaves it half full. Sync therefore also refuses Zygor's error state, treats the very
-- same prices under a newer time as no scan at all, and leaves a table far emptier than the last one alone.
local Zygor = {}
A.Zygor = Zygor
Zygor.name = "zygor"          -- what Adapter.LastScan calls it

-- The website's limits (docs/export-contract.md): a listing beyond them could not be uploaded.
local MAX_ID, MAX_PRICE, MAX_QTY, MAX_DAY = 99999999, 100000000000, 10000000, 7305
local FUTURE_SLACK = 3600            -- seconds a scan time may be ahead of the clock
local CHUNK, BUDGET_MS = 500, 6      -- items handled per frame at most, and the milliseconds one frame may spend on it
local WEAPON, ARMOR = 2, 4           -- item classes
-- Zygor's scan states (Zygor Code-Forever/GoldUI/Scan.lua) while it is still receiving or analyzing a scan: its table is
-- being emptied and refilled, so reading it now would copy half a scan.
local BUSY = { SS_QUERYING = true, SS_RECEIVING = true, SS_SCANNING = true, SS_ANALYZING = true, SS_SCANSINGLE = true }

local generation = 0     -- bumped when a copy starts or is erased, so one that was taken over stops quietly
local inflight           -- { time } of the scan a copy is working through now
Zygor.last = nil         -- what the latest copy did: { time, items, gear, unknown, empty }

local function zgv()
  local z = A.env.ZGV
  if type(z) == "table" then return z end
end

local function now() return A.env.time and A.env.time() or 0 end

-- Zygor is loaded and has made its database (it does so as it loads, before the player logs in).
function Zygor.Installed()
  local z = zgv()
  return z ~= nil and type(z.db) == "table" and type(z.db.factionrealm) == "table"
end

function Zygor.Enabled()
  return A.Get("zygor") ~= false
end

-- ---------------------------------------------------------------------------
-- Reading Zygor's scan
-- ---------------------------------------------------------------------------
-- { time, day, items = { [itemId] = { [price] = quantity } } } for this character's faction and ruleset, or nil. Nil too when
-- the time cannot be this player's scan: Zygor's "hourly" import (a scan Zygor made elsewhere, which replaces its table and
-- LastScan), a time ahead of the clock, or a day the website would refuse.
function Zygor.Read()
  if not Zygor.Installed() then return nil end
  local record = zgv().db.factionrealm
  local time = tonumber(record.LastScan)
  local data = record.gold_scan_data
  if not time or time <= 0 or type(data) ~= "table" then return nil end
  if tonumber(A.env.ZGV_IMPORT_HOURLY_TIME) == time then return nil end
  local now = A.env.time and A.env.time()
  if now and time > now + FUTURE_SLACK then return nil end
  local day = A.Adapter.TimeToDay(time)
  if day < 0 or day > MAX_DAY then return nil end
  local items = data[tonumber(data.today) or 1]
  if type(items) ~= "table" or next(items) == nil then return nil end
  return { time = time, day = day, items = items }
end

-- lowest unit price, how many sit at it, how many are listed in all, from one item's { [price] = quantity }; nil when
-- nothing in it is a usable listing. A price over the website's limit (someone's joke listing) is not a price.
function Zygor.Summarize(prices)
  if type(prices) ~= "table" then return nil end
  local low, atLow, total = nil, 0, 0
  for price, count in pairs(prices) do
    if type(price) == "number" and type(count) == "number"
      and price >= 1 and price <= MAX_PRICE and price % 1 == 0 and count >= 1 and count % 1 == 0 then
      total = total + count
      if not low or price < low then low, atLow = price, count end
    end
  end
  if not low then return nil end
  return low, atLow, math.min(total, MAX_QTY)
end

-- true: an item with one price; false: a weapon or armor (counted, and copied under its plain key); nil: the client has no such
-- item (the same test Data/Items.lua uses).
local function plain(id)
  local _, _, _, _, icon, class = A.env.C_Item.GetItemInfoInstant(id)
  if class == nil and icon == nil then return nil end
  return class ~= WEAPON and class ~= ARMOR
end

-- ---------------------------------------------------------------------------
-- Auctionator To Go's copy: ATG_DB.zygor = {
--   realms = { [faction - realm] = { [item key] = "last|day,low,high,qty;..." } },   the website export's own packed text
--   scans  = { [faction - realm] = when the newest copied scan was made },
--   seen   = { [faction - realm] = { time, count, sig, gear } },   the newest scan looked at, copied or not (see Sync); `gear`
--            says the copy took weapons and armor (2.6.1), which a copy made before did not
-- }
-- One bucket per faction and realm, as Zygor keeps them.
-- ---------------------------------------------------------------------------
local function store()
  local db = A.db
  if not db then return nil end
  if type(db.zygor) ~= "table" then db.zygor = {} end
  for _, field in ipairs({ "realms", "scans", "seen" }) do
    if type(db.zygor[field]) ~= "table" then db.zygor[field] = {} end
  end
  return db.zygor
end

local function bucketKey()
  local faction = A.env.UnitFactionGroup and A.env.UnitFactionGroup("player")
  return tostring(faction or "?") .. " - " .. tostring(A.Adapter.Realm() or "?")
end

-- This bucket's { [key] = text }, or nil when the copy is switched off (or, without `create`, when there is none).
local function bucket(create)
  if not Zygor.Enabled() then return nil end
  local s = store()
  if not s then return nil end
  local key = bucketKey()
  local t = s.realms[key]
  if type(t) ~= "table" then
    t = nil
    if create then
      t = {}
      s.realms[key] = t
    end
  end
  return t, s, key
end

function Zygor.Series(key)
  local t = bucket()
  local series = t and t[key] and A.Export.Unpack(t[key])
  if not series then return nil end
  series.key = key
  return series
end

-- The price keys Zygor's scan has given this faction and realm: plain item ids ("123").
function Zygor.Keys()
  local out = {}
  local t = bucket()
  if t then
    for key in pairs(t) do out[#out + 1] = key end
  end
  return out
end

-- When the newest scan Auctionator To Go has copied was made.
function Zygor.LastScan()
  if not Zygor.Enabled() then return nil end
  local s = store()
  return s and s.scans[bucketKey()] or nil
end

-- ---------------------------------------------------------------------------
-- Copying a scan
-- ---------------------------------------------------------------------------
-- Copies Zygor's newest scan, if it is newer than the one already looked at. Returns:
--   "off" (switched off) | "absent" (no Zygor, no scan of this player's in it, or Auctionator's prices not loaded yet) |
--   "unsupported" (the client cannot say what an item is) | "unchanged" (nothing new: this scan was looked at, or its table is
--   the same as the last copy's) | "incomplete" (its table is far emptier than the last one's) | "busy" (a copy of it is under
--   way) | "scanning" (Zygor is mid-scan or has just failed one: try again) | "done" (copied before returning) |
--   "started" (copying a slice a frame; opts.onDone(stats) runs at the end).
-- The last two also return the counts so far: { time, items copied, gear, unknown, empty }.
-- opts.now copies everything before returning, taking over any copy under way (for logout, which has no later frames).
-- Seeing a scan twice, or half of it twice, is harmless: see `Export.AddDay`.
local function sync(opts)
  opts = opts or {}
  if not Zygor.Enabled() then return "off" end
  if not A.Adapter.IsReady() then return "absent" end
  local scan = Zygor.Read()
  if not scan then return "absent" end
  local t, s, key = bucket(true)
  if not t then return "absent" end
  local seen = s.seen[key]
  local looked = math.max(s.scans[key] or 0, seen and seen.time or 0)       -- the newest scan copied or looked at before
  if looked > scan.time then return "unchanged" end                         -- an older one is never copied
  -- a scan copied before weapons and armor were taken (no `gear` mark on its record) is copied once more, with them
  local current = seen and seen.gear
  if current and looked >= scan.time then return "unchanged" end
  if inflight and inflight.time >= scan.time and not opts.now then return "busy" end
  local C = A.env.C_Item
  if not (C and C.GetItemInfoInstant) then return "unsupported" end
  local gold = zgv().Gold
  local scanner = type(gold) == "table" and gold.Scan
  if type(scanner) == "table" then
    local state, message = scanner.state, scanner.message_data
    if BUSY[state] then return "scanning" end
    if state == "SS_MESSAGE" and type(message) == "table" and message.kind == "error" then return "scanning" end
  end

  -- what is in the table: which items, and a fingerprint (price points, units and total value) to tell one scan from another.
  -- A small scan is fingerprinted whole; a big one by an even sample of about a thousand items, which any real new scan changes.
  local ids = {}
  for id in pairs(scan.items) do
    if type(id) == "number" and id >= 1 and id <= MAX_ID and id % 1 == 0 then ids[#ids + 1] = id end
  end
  local count = #ids
  local step = math.max(1, math.floor(count / 1000))
  local points, units, value = 0, 0, 0
  for _, id in ipairs(ids) do
    local prices = scan.items[id]
    if id % step == 0 and type(prices) == "table" then
      for price, quantity in pairs(prices) do
        if type(price) == "number" and type(quantity) == "number" then
          points, units, value = points + 1, units + quantity, value + price * quantity
        end
      end
    end
  end
  local sig = string.format("%d:%.0f:%.0f:%.0f", count, points, units, value)
  if current and seen.sig == sig then
    seen.time = scan.time                        -- a newer time over the very same table: Zygor did not refill it
    return "unchanged"
  end
  -- The same table again, from a record that is not marked (a copy from before gear was taken, which noted a newer time over
  -- the very same table as unchanged and moved only `seen.time`): what is copied now is that table's weapons and armor, so it
  -- is copied as the scan it came from, not as a new one made at the newer time.
  local copiedAt = s.scans[key]
  if seen and seen.sig == sig and copiedAt and copiedAt > 0 and copiedAt < scan.time then
    scan.time, scan.day = copiedAt, A.Adapter.TimeToDay(copiedAt)
  end
  -- Far emptier than the last scan: Zygor was cut short. Not remembered as dealt with, since it may yet be refilled.
  if seen and count * 2 < seen.count then return "incomplete" end

  generation = generation + 1
  local mine = generation
  inflight = { time = scan.time }

  local day = scan.day
  local cutoff = A.Adapter.Today() - A.Adapter.HistoryDays()
  local newer = scan.time > (A.Adapter.OwnScanTime() or 0)       -- Zygor's scan is later than Auctionator's newest
  local stats = { time = scan.time, items = 0, gear = 0, unknown = 0, empty = 0 }
  local touched = {}
  local finished = false

  local function copyOne(id)
    local low, atLow, listed = Zygor.Summarize(scan.items[id])
    if not low then
      stats.empty = stats.empty + 1
      return
    end
    local kind = plain(id)
    if kind == nil then
      stats.unknown = stats.unknown + 1
      return
    elseif kind == false then
      stats.gear = stats.gear + 1          -- (copied all the same: see the top of this file)
    end
    local itemKey = tostring(id)
    local series = A.Export.Unpack(t[itemKey]) or { days = {} }
    A.Export.AddDay(series, day, low, listed)
    A.Export.TrimDays(series, cutoff)
    touched[itemKey] = true
    if #series.days == 0 then
      t[itemKey] = nil
      return
    end
    t[itemKey] = A.Export.Pack(series)
    -- a count from a day before Auctionator's newest for this item could pass for the current one (Controller.Depth shows
    -- a count whose price is the price shown)
    local own = A.Adapter.OwnLastDay(itemKey)
    if not own or own <= day then A.Depth.Record(itemKey, low, atLow, listed, day, newer) end
    stats.items = stats.items + 1
  end

  -- afterwards: everything the scan did not touch is aged out of every bucket, a slice at a time like the copy
  local sweepTables, sweepKeys, sweepAt
  local function startSweep()
    s.scans[key] = scan.time
    s.seen[key] = { time = scan.time, count = count, sig = sig, gear = true }
    sweepTables, sweepKeys, sweepAt = {}, {}, 1
    for name, tb in pairs(s.realms) do
      if type(tb) ~= "table" then
        s.realms[name], s.scans[name], s.seen[name] = nil, nil, nil
      else
        for k in pairs(tb) do
          if not (tb == t and touched[k]) then
            sweepTables[#sweepTables + 1] = tb
            sweepKeys[#sweepKeys + 1] = k
          end
        end
      end
    end
  end

  local function finish()
    for name, tb in pairs(s.realms) do
      if name ~= key and type(tb) == "table" and next(tb) == nil then
        s.realms[name], s.scans[name], s.seen[name] = nil, nil, nil
      end
    end
    Zygor.last = stats
    Zygor.check = { status = "done", at = now() }
    inflight = nil
    finished = true
    if opts.onDone then opts.onDone(stats) end
  end

  local i = 1
  local step
  local function slice()
    local cap, budget = CHUNK, BUDGET_MS
    if opts.now then cap, budget = math.huge, math.huge end
    if not sweepKeys then
      i = A.RunBudgeted(i, #ids, cap, budget, function(k) copyOne(ids[k]) end)
      if i <= #ids then
        A.After(0, step)
        return
      end
      startSweep()
      i = 1
    end
    i = A.RunBudgeted(i, #sweepKeys, cap, budget, function(k) A.Export.AgeEntry(sweepTables[k], sweepKeys[k], cutoff) end)
    if i <= #sweepKeys then
      A.After(0, step)
      return
    end
    finish()
  end

  -- an error in a slice must not leave this copy marked as under way (it would turn every later one away as "busy")
  step = function()
    if mine ~= generation then return end
    local ok, err = pcall(slice)
    if not ok then
      if mine == generation then inflight = nil end
      error(err, 0)
    end
  end

  step()
  return finished and "done" or "started", stats
end

-- The public entry: the same, and what it answered is kept for /atg debug.
function Zygor.Sync(opts)
  local status, stats = sync(opts)
  Zygor.check = { status = status, at = now() }
  return status, stats
end

-- Erase what was copied; the next Sync copies the scan Zygor holds now again.
function Zygor.Reset()
  generation = generation + 1
  inflight, Zygor.last = nil, nil
  local s = store()
  if s then s.realms, s.scans, s.seen = {}, {}, {} end
end

-- One line for /atg debug.
function Zygor.DebugLine()
  if not Zygor.Installed() then return "Zygor Guides: not installed (optional)" end
  if not Zygor.Enabled() then return "Zygor Guides: installed, switched off in the options" end
  local last, at = Zygor.last, Zygor.LastScan()
  if last then
    return string.format("Zygor Guides: copied %d items from the scan of %s (%d of them weapons and armor; left out %d the game does not know)",
      last.items, A.Format.DateTime(last.time), last.gear, last.unknown)
  end
  if at then return "Zygor Guides: using the scan of " .. A.Format.DateTime(at) end
  return "Zygor Guides: installed, no Auction House scan of its own found yet"
end

-- The report for /atg debug: the line above, and what is behind it, so a report says why Zygor's scan was or was not used.
function Zygor.DebugLines()
  local lines = { Zygor.DebugLine() }
  if not Zygor.Installed() then return lines end
  local record = zgv().db.factionrealm
  local data = record.gold_scan_data
  local items = type(data) == "table" and data[tonumber(data.today) or 1]
  local count = 0
  if type(items) == "table" then
    for _ in pairs(items) do count = count + 1 end
  end
  local gold = zgv().Gold
  local scanner = type(gold) == "table" and gold.Scan
  local state = type(scanner) == "table" and tostring(scanner.state) or "unknown"
  local scanTime = tonumber(record.LastScan)
  local hourly = tonumber(A.env.ZGV_IMPORT_HOURLY_TIME)
  lines[#lines + 1] = string.format("  Zygor's own table: scan time %s, %d items, scan state %s%s",
    scanTime and A.Format.DateTime(scanTime) or "none", count, state,
    hourly and (", hourly import " .. A.Format.DateTime(hourly)) or "")
  local check = Zygor.check
  lines[#lines + 1] = "  Last check: " .. (check and (check.status .. " at " .. A.Format.DateTime(check.at)) or "none yet this session")
  lines[#lines + 1] = string.format("  Auctionator To Go's copy for %s: %d items", bucketKey(), #Zygor.Keys())
  return lines
end

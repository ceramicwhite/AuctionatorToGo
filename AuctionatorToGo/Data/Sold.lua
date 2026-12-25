local ADDON, A = ...

-- Units sold per day. The game does not show what sold, so this counts what leaves the Auction House between two looks at an item:
-- if 1,000 of it were listed and an hour later 900 are, about 100 went. Some of those were cancelled or have expired, and new
-- postings in between hide some sales, so it is an estimate, and it is worded as one wherever it is shown.
--
-- A "look" is one scan seeing the item with a count of how many are listed in all. Two looks are compared only when they are no more
-- than 12 hours apart (MAX_GAP): further apart, the drop says nothing about when things sold or what was posted meanwhile. The rate
-- is the units that went divided by the time actually looked over (the sum of those gaps), not by the days that passed, so
-- gaps do not pull it down, and it needs three hours of looking before it says anything (MIN_WATCHED). It is over the last seven
-- days (WINDOW_DAYS), and a day's numbers are kept no longer than that (KEEP_DAYS): they are the bulk of what is saved.
--
-- Where looks come from:
--   * Auctionator's scans: Data/Depth.lua hears Database:ProcessScan before Auctionator runs it and hands the scan to OnScan, which
--     looks at each item's total a slice of a frame at a time. ProcessScan is also what a search at the Auction House ends in, so a
--     scan's items are not all there is: an item missing from one is not sold out. Only Auctionator's whole scans (its scan events,
--     heard by Core/AutoScan.lua: FullScanStarted / FullScanCompleted / FullScanFailed) end in a sweep: every item that was listed
--     at its last look, and that no look since the scan started has seen, has sold out (a look at 0). Those events say a whole scan
--     is under way, not that a scan is it: a search made meanwhile comes through ProcessScan too, so IsWhole also asks that the scan
--     cover a fair share of the market.
--   * Its own scan: Data/ScanStore.lua looks at every item it saves, and sweeps when the scan is saved. A scan it saves is whole.
--   A sweep is not trusted when the scan saw fewer than half of the items that were listed (MIN_SEEN): that is a scan that did not
--   finish, or the wrong market, and calling everything else sold out would be a flood of invented sales.
--
-- An item is followed by its id ("123"), all its versions together: Auctionator and this addon's own scan add every item level and
-- suffix of a piece of gear to its plain id as well. The separate entries for one item level ("g:123:200") or suffix ("gr:123:of the
-- Bear") and pets are not followed: each is one more value in the saved file, which the game limits, with few units apiece. A
-- search at the Auction House shows a page of what is listed, so for gear its total for the id is not what is listed: that is not
-- looked at when a scan names a version of the item, and not for any gear (a version has its own key only from item level 168)
-- unless the scan is a whole one, which sees every version. One short string per item:
--   ATG_DB.sold.realms[faction - realm][key] = "last look,listed then|day,sold,seconds looked over;day,sold,seconds looked over"
-- Everything here is read back from those strings when asked: nothing is held in memory but the work in hand.
local Sold = {}
A.Sold = Sold

Sold.MAX_GAP = 12 * 3600       -- seconds: looks further apart than this are not compared
Sold.MIN_WATCHED = 3 * 3600    -- seconds of looking behind a rate before it is shown
Sold.WINDOW_DAYS = 7           -- the rate is over this many days, today included
Sold.KEEP_DAYS = 7             -- a day's numbers are kept this long (the window needs no more)
Sold.WHOLE_SHARE = 0.25        -- a scan is taken for a whole one when it has at least this share of the keys the market is known to have
Sold.MIN_SEEN = 0.5            -- a sweep needs a scan that saw at least this share of what was listed
Sold.CHUNK = 1500              -- items handled in one frame at most...
Sold.BUDGET_MS = 6             -- ...and no more than this much time per frame

Sold.fullStart = nil           -- when the whole scan that is under way began (Auctionator's)
Sold.lastSweep = nil           -- how the last whole-scan check went: { seen, live, gone } or { skipped = true, seen, live }
Sold.lastError = nil           -- the last fault met while looking at a scan, for /atg debug (it is never raised)

local DAY = 86400
local MAX_TOTAL = 10000000     -- as many as one item can be listed (Data/ScanStore.lua's limit)
local floor = math.floor

local root                     -- ATG_DB.sold
local jobs, running = {}, false

local function now()
  local f = A.env.time
  return f and f() or 0
end

local function market() return A.ScanStore.Bucket() end
local function dayOf(t) return A.Adapter.TimeToDay(t) end

local function number(n) return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge end

local function itemKey(id)
  if type(id) == "number" then return string.format("%d", id) end
  return tostring(id)
end

-- ---------------------------------------------------------------------------
-- One item's record
-- ---------------------------------------------------------------------------
local function parse(text)
  if type(text) ~= "string" then return nil end
  local at, total, rest = text:match("^(%d+),(%d+)|(.*)$")
  at, total = tonumber(at), tonumber(total)
  if not at or not total then return nil end
  local days = {}
  for day, sold, watched in rest:gmatch("(%d+),(%d+),(%d+)") do
    days[#days + 1] = { tonumber(day), tonumber(sold), tonumber(watched) }
  end
  return { t = at, total = total, days = days }
end

local function int(n) return string.format("%d", floor(n)) end

local function pack(record)
  local parts = {}
  for i, d in ipairs(record.days) do parts[i] = int(d[1]) .. "," .. int(d[2]) .. "," .. int(d[3]) end
  return int(record.t) .. "," .. int(record.total) .. "|" .. table.concat(parts, ";")
end

-- Adds to a day's numbers, keeping the days in order.
local function addDay(days, day, sold, watched)
  for i = #days, 1, -1 do
    local d = days[i]
    if d[1] == day then
      d[2], d[3] = d[2] + sold, d[3] + watched
      return
    end
    if d[1] < day then
      table.insert(days, i + 1, { day, sold, watched })
      return
    end
  end
  table.insert(days, 1, { day, sold, watched })
end

local function trim(days, cutoffDay)
  while days[1] and days[1][1] < cutoffDay do table.remove(days, 1) end
end

-- One look: `total` listed at time `t`, in market `mk`. Returns the units counted as sold since the last look (0 when there is
-- nothing to compare with), or nil when the look is of no use.
local function observeIn(mk, key, total, t)
  local m = root.realms[mk]
  if type(m) ~= "table" then
    if total <= 0 then return nil end
    m = {}
    root.realms[mk] = m
  end
  local record = parse(m[key])
  if not record then
    if total <= 0 then return nil end                -- never listed: nothing to follow
    m[key] = pack({ t = t, total = total, days = {} })
    return 0
  end
  if t <= record.t then return nil end                -- the same look again, or an older one
  local sold, gap = 0, t - record.t
  if gap <= Sold.MAX_GAP then
    if record.total > total then sold = record.total - total end
    addDay(record.days, dayOf(t), sold, gap)
  end
  record.t, record.total = t, total
  trim(record.days, dayOf(t) - Sold.KEEP_DAYS)
  m[key] = pack(record)
  return sold
end

-- ---------------------------------------------------------------------------
-- The work done a slice of a frame at a time
-- ---------------------------------------------------------------------------
-- A job is a table with `kind`, its own position, and an optional onDone; step(job, immediate) does some of it and returns true when it is
-- finished. Jobs run in the order they were queued, so a sweep that Auctionator's completion queues comes after the scan's own looks.
local function fault(err) Sold.lastError = tostring(err) end

local function listedOf(entries)
  if type(entries) ~= "table" then return 0 end
  local total = 0
  for _, entry in ipairs(entries) do
    local n = type(entry) == "table" and tonumber(entry.available)
    if n and n > 0 then total = total + n end
  end
  return total
end

local function lookAt(job, key)
  if not job.whole and A.Depth.IsGear(tonumber(key)) then return end      -- a page of a search holds only some of a piece of gear
  local total = listedOf(job.scan[key])
  if total > 0 then observeIn(job.mk, key, math.min(floor(total), MAX_TOTAL), job.t) end
end

local function limits(immediate)
  if immediate then return math.huge, math.huge end
  return Sold.CHUNK, Sold.BUDGET_MS
end

-- The plain item ids in a scan to look at. When the scan is not a whole one, an id that has an entry for one of its versions in
-- the scan is left out: the scan may show only some of them.
local function collectKeys(scan, whole)
  local versions = whole and {} or A.Depth.VersionedIds(scan)
  local keys = {}
  for key in pairs(scan) do
    if type(key) == "string" and key:match("^%d+$") and not versions[key] then keys[#keys + 1] = key end
  end
  return keys
end

local function stepScan(job, immediate)
  if not job.keys then job.keys, job.i = collectKeys(job.scan, job.whole), 1 end
  local cap, budget = limits(immediate)
  job.i = A.RunBudgeted(job.i, #job.keys, cap, budget, function(k)
    local ok, err = pcall(lookAt, job, job.keys[k])
    if not ok then fault(err) end
  end)
  return job.i > #job.keys
end

local function stepSweep(job, immediate)
  local m = root.realms[job.mk]
  if type(m) ~= "table" then return true end
  local cap, budget = limits(immediate)
  if not job.keys then
    job.keys, job.i, job.seen, job.gone = {}, 1, 0, {}
    for key in pairs(m) do job.keys[#job.keys + 1] = key end
  end
  if not job.applying then
    job.i = A.RunBudgeted(job.i, #job.keys, cap, budget, function(k)
      local key = job.keys[k]
      local text = m[key]
      local at, total
      if type(text) == "string" then at, total = text:match("^(%d+),(%d+)|") end
      at, total = tonumber(at), tonumber(total)
      if at and total and total > 0 then
        if at >= job.since then
          job.seen = job.seen + 1
        else
          job.gone[#job.gone + 1] = key
        end
      end
    end)
    if job.i <= #job.keys then return false end
    local live = job.seen + #job.gone
    if live > 0 and job.seen < live * Sold.MIN_SEEN then
      Sold.lastSweep = { skipped = true, seen = job.seen, live = live }
      return true
    end
    job.applying, job.j, job.live = true, 1, live
  end
  job.j = A.RunBudgeted(job.j, #job.gone, cap, budget, function(k)
    local ok, err = pcall(observeIn, job.mk, job.gone[k], 0, job.t)
    if not ok then fault(err) end
  end)
  if job.j <= #job.gone then return false end
  Sold.lastSweep = { seen = job.seen, live = job.live, gone = #job.gone }
  job.result = Sold.lastSweep
  return true
end

local function stepPrune(job, immediate)
  local cap, budget = limits(immediate)
  if not job.items then
    job.items, job.i = {}, 1
    for mk, m in pairs(root.realms) do
      if type(m) ~= "table" then
        root.realms[mk] = nil
      else
        for key in pairs(m) do job.items[#job.items + 1] = { mk, key } end
      end
    end
  end
  job.i = A.RunBudgeted(job.i, #job.items, cap, budget, function(k)
    local mk, key = job.items[k][1], job.items[k][2]
    local m = root.realms[mk]
    if type(m) ~= "table" then return end
    local record = parse(m[key])
    if not record or dayOf(record.t) < job.cutoff then
      m[key] = nil
      return
    end
    local before = #record.days
    trim(record.days, job.cutoff)
    if #record.days ~= before then m[key] = pack(record) end
  end)
  if job.i <= #job.items then return false end
  for mk, m in pairs(root.realms) do
    if type(m) ~= "table" or next(m) == nil then root.realms[mk] = nil end
  end
  return true
end

local STEPS = { scan = stepScan, sweep = stepSweep, prune = stepPrune }

local function finished(job)
  if job.kind ~= "prune" then A.Bus.Fire("SOLD_UPDATED") end
end

local function pump()
  local job = jobs[1]
  if not job then
    running = false
    return
  end
  local ok, done = pcall(STEPS[job.kind], job, false)
  if not ok then
    fault(done)
    done = true
  end
  if done then
    table.remove(jobs, 1)
    pcall(finished, job)
  end
  if jobs[1] then A.After(0, pump) else running = false end
end

local function enqueue(job)
  jobs[#jobs + 1] = job
  if not running then
    running = true
    A.After(0, pump)
  end
end

-- Everything queued, now, in order.
local function drain()
  while jobs[1] do
    local job = jobs[1]
    local ok, done = pcall(STEPS[job.kind], job, true)
    if not ok then
      fault(done)
      done = true
    end
    if done then
      table.remove(jobs, 1)
      pcall(finished, job)
    end
  end
end

-- ---------------------------------------------------------------------------
-- The saved data
-- ---------------------------------------------------------------------------
function Sold.Init(db)
  if type(db.sold) ~= "table" then db.sold = {} end
  if type(db.sold.realms) ~= "table" then db.sold.realms = {} end
  root = db.sold
  jobs, running = {}, false
  Sold.fullStart, Sold.lastSweep, Sold.lastError = nil, nil, nil
end

-- One look at an item: `total` listed in all, at time `t`. Returns the units counted as sold since the last look, or nil when this
-- is not a plain item, or the numbers cannot be right, or it is the same look again.
function Sold.Observe(key, total, t)
  if not root or type(key) ~= "string" or not key:match("^%d+$") then return nil end
  if not number(total) or total < 0 or total > MAX_TOTAL then return nil end
  if not number(t) or t < 0 then return nil end
  return observeIn(market(), key, floor(total), floor(t))
end

-- What an item's record holds (a copy), for tests and /atg debug: { t, total, days = { { day, sold, seconds looked over } } }.
function Sold.Record(key)
  local m = root and root.realms[market()]
  return type(m) == "table" and parse(m[key]) or nil
end

-- How many items are followed on this market.
function Sold.Count()
  local n = 0
  local m = root and root.realms[market()]
  if type(m) == "table" then
    for _ in pairs(m) do n = n + 1 end
  end
  return n
end

-- The units sold per day over the last week, or nil when there are not three hours of looking behind it. The second value is
-- { sold, watched } for the same week (nil when the item is not followed at all).
function Sold.Rate(key, at)
  local m = root and type(key) == "string" and root.realms[market()]
  local record = type(m) == "table" and parse(m[key])
  if not record then return nil end
  local today = dayOf(at or now())
  local sold, watched = 0, 0
  for _, d in ipairs(record.days) do
    if d[1] > today - Sold.WINDOW_DAYS and d[1] <= today then
      sold, watched = sold + d[2], watched + d[3]
    end
  end
  local info = { sold = sold, watched = watched }
  if watched < Sold.MIN_WATCHED then return nil, info end
  return sold / (watched / DAY), info
end

function Sold.ForItem(id, at)
  if A.Adapter.Viewing() then return nil end      -- the counts are the market's being played
  return Sold.Rate(itemKey(id), at)
end

function Sold.Pending() return jobs[1] ~= nil end

-- Everything waiting, now: for the game closing, which has no later frames.
function Sold.Flush() drain() end

-- ---------------------------------------------------------------------------
-- Looks from Auctionator's scans
-- ---------------------------------------------------------------------------
-- `scan` is what Auctionator is about to save: { [key] = { {price, available}, ... } }; `whole`: it is one of Auctionator's whole
-- scans (IsWhole; Data/Depth.lua works that out once for everything that looks at the scan). Looked at a slice of a frame at a time.
function Sold.OnScan(scan, whole)
  if not root or type(scan) ~= "table" or next(scan) == nil then return end
  -- (which keys are looked at is worked out in the first frame, not inside Auctionator's own call)
  enqueue({ kind = "scan", mk = market(), t = floor(now()), scan = scan, whole = whole })
end

-- Whether `scan` is one of Auctionator's whole scans, which has seen every version of every item: one is under way (its events say
-- so) and the scan covers a fair share of the market. Searches made at the Auction House while it runs come through the same call,
-- and the time alone cannot tell them from it. What the market is is how many keys have a count on this realm; with none yet, there
-- is no telling a search from the scan and the time decides.
function Sold.IsWhole(scan)
  if Sold.fullStart == nil or type(scan) ~= "table" then return false end
  local n = 0
  for _ in pairs(scan) do n = n + 1 end
  return n >= Sold.WHOLE_SHARE * A.Depth.Count()
end

function Sold.FullScanStarted(t)
  Sold.fullStart = number(t) and floor(t) or floor(now())
end

function Sold.FullScanFailed()
  Sold.fullStart = nil
end

-- Auctionator's whole scan is saved. Its sweep is queued behind the looks at the scan, which may still be going.
function Sold.FullScanCompleted(t)
  local since = Sold.fullStart
  Sold.fullStart = nil
  if not since then return end
  Sold.Sweep(since, number(t) and t or now())
end

-- A whole scan that began at `since` ended at `t`: every item that was listed at its last look and has not been looked at since
-- `since` has sold out, which is a look at 0 at `t`. Not done for a scan that saw fewer than half of what was listed. With
-- opts.now it is done at once and gives { seen, live, gone }, or nil when the scan was not used; otherwise it is queued.
function Sold.Sweep(since, t, opts)
  if not root or not number(since) or not number(t) then return nil end
  local job = { kind = "sweep", mk = market(), since = floor(since), t = floor(t) }
  if opts and opts.now then
    drain()
    Sold.lastSweep = nil
    local ok, err = pcall(STEPS.sweep, job, true)
    if not ok then fault(err) end
    pcall(finished, job)
    return job.result
  end
  enqueue(job)
end

-- ---------------------------------------------------------------------------
-- Housekeeping
-- ---------------------------------------------------------------------------
-- Forget days past KEEP_DAYS and items not looked at since, on every market. Queued, or at once with opts.now.
function Sold.Prune(opts)
  if not root then return end
  local job = { kind = "prune", cutoff = dayOf(now()) - Sold.KEEP_DAYS }
  if opts and opts.now then
    drain()
    local ok, err = pcall(STEPS.prune, job, true)
    if not ok then fault(err) end
    return
  end
  for _, queued in ipairs(jobs) do
    if queued.kind == "prune" and not queued.items then return end     -- one waiting that has not begun already does this
  end
  enqueue(job)
end

function Sold.Reset()
  if root then root.realms = {} end
  jobs = {}
  Sold.fullStart, Sold.lastSweep, Sold.lastError = nil, nil, nil
end

-- Lines for /atg debug.
function Sold.DebugLines()
  local lines = {}
  local n = Sold.Count()
  lines[1] = n == 0 and "Sold per day: nothing followed yet on this market"
    or ("Sold per day: " .. A.Format.Count(n) .. (n == 1 and " item" or " items") .. " followed on this market")
  local s = Sold.lastSweep
  if s and s.skipped then
    lines[#lines + 1] = "Sold per day: last whole scan not used: saw " .. A.Format.Count(s.seen) .. " of " .. A.Format.Count(s.live)
      .. " listed items, so no item was marked sold out"
  elseif s and s.live == 0 then
    lines[#lines + 1] = "Sold per day: last whole scan: no listed items to check"
  elseif s then
    lines[#lines + 1] = "Sold per day: last whole scan: saw " .. A.Format.Count(s.seen) .. " of " .. A.Format.Count(s.live)
      .. " listed items, " .. A.Format.Count(s.gone) .. " sold out"
  end
  if Sold.lastError then lines[#lines + 1] = "Sold per day: the last error was " .. Sold.lastError end
  return lines
end

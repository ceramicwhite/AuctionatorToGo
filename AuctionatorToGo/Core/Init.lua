local ADDON, A = ...

A.name = ADDON
A.env = A.env or _G
A.DB_VERSION = 3

-- What the game's clock and memory read when the first file ran: the community price file loads a few files later and Data/Community.lua
-- subtracts these, so /atg debug can say what loading it cost in the game itself (no stand-in can tell that).
A.loadClock = { ms = A.env.debugprofilestop and A.env.debugprofilestop(), kb = collectgarbage and collectgarbage("count") }

-- ---------------------------------------------------------------------------
-- Internal pub/sub. Listeners are isolated: one failing listener never stops
-- the others, and the error is surfaced through the game's error handler.
-- ---------------------------------------------------------------------------
A.Bus = { listeners = {} }

function A.Bus.On(name, fn)
  local list = A.Bus.listeners[name]
  if not list then
    list = {}
    A.Bus.listeners[name] = list
  end
  list[#list + 1] = fn
end

-- Errors the addon caught itself (a listener, a hook, a part of a window), kept in memory for /atg debug: where, what it said, how many
-- times and when last. The same error again is counted; only the latest few distinct ones are kept, and none is kept whole.
A.errorLog = {}
local ERROR_LOG_MAX, ERROR_TEXT_MAX = 10, 300
function A.LogError(where, err)
  local text = tostring(err)
  if #text > ERROR_TEXT_MAX then text = text:sub(1, ERROR_TEXT_MAX) .. "..." end
  where = tostring(where)
  local now = A.env.time and A.env.time() or nil
  for _, e in ipairs(A.errorLog) do
    if e.where == where and e.text == text then
      e.count, e.time = e.count + 1, now
      return
    end
  end
  if #A.errorLog >= ERROR_LOG_MAX then table.remove(A.errorLog, 1) end
  A.errorLog[#A.errorLog + 1] = { where = where, text = text, count = 1, time = now }
end

function A.Bus.Fire(name, ...)
  local list = A.Bus.listeners[name]
  if not list then return end
  local copy = {}
  for i = 1, #list do copy[i] = list[i] end
  for i = 1, #copy do
    local ok, err = pcall(copy[i], ...)
    if not ok then
      A.Bus.lastError = err
      A.LogError("event bus: " .. tostring(name), err)
      local getHandler = A.env.geterrorhandler
      local handler = getHandler and getHandler()
      if handler then handler(err) end
    end
  end
end

-- ---------------------------------------------------------------------------
-- Saved variables
-- ---------------------------------------------------------------------------
function A.NewDB()
  return {
    version = A.DB_VERSION,
    settings = {
      minimap = true,
      fadeWhileMoving = true,  -- the window fades while the player moves (UI/Fade.lua)
      fadeOpacity = 0.4,       -- how opaque it is while they move
      tooltips = false,        -- lines on item tooltips (Core/Tooltip.lua): opt-in...
      tooltipPrice = true,     -- ...the lowest price, when they are on
      tooltipCashOut = true,   -- ...what selling it would pay: the Auction House after its cut, or a vendor
      tooltipOwned = true,     -- ...where you own it
      ahCut = 5,               -- percent the Auction House keeps of a sale: 5 (faction houses) or 15 (neutral ones) (Data/Fees.lua)
      autoScan = true,         -- scan when the Auction House opens (Auctionator's scan, or this addon's own without Auctionator)
      scanTab = true,          -- a tab on the Auction House with the scan button and the scan's details (UI/ScanTab.lua)
      ahPanel = true,          -- a panel beside the Auction House with the price history of the item clicked there (UI/AHPanel.lua)
      ahPanelAttached = true,  -- ...held on the Auction House's edge; off: a window of its own, moved and resized by the player
      keepBagsClosed = false,  -- close the bags the game's Auction House opens when it opens (Core/AHBags.lua)
      alertChat = true,        -- a price alert that goes off says so in chat (Data/Alerts.lua, UI/AlertToast.lua)...
      alertToast = true,       -- ...in a message on the screen...
      alertSound = true,       -- ...and with a sound
      dealAlerts = true,       -- a scan that finds new deals says so in a message on the screen (Data/Deals.lua, UI/DealToast.lua)
      scanReminder = false,    -- ask for a scan when this realm's prices are more than a day old (Core/AutoScan.lua): opt-in
      scanMethod = "browse",   -- this addon's own scan: "browse" (as Auctionator's default scan) or "full" (the game's whole list at once)
      scanInterval = 15,       -- minutes: this addon's own auto-scan waits at least this long after the last scan
      scanKeepDays = 21,       -- days of price history this addon's own scans keep (Auctionator keeps its own window)
      siteExport = true,       -- write Auctionator's prices into the saved file at logout, for the website
      zygor = true,            -- also use the Auction House scan Zygor Guides saves, when it is installed (Data/Zygor.lua)
      historyRange = 21,       -- default graph range in days (0 = everything available)
      chartStyle = "candles",  -- the price chart: "candles" or "line" (UI/Graph.lua)
      ledgerKeepDays = 730,
      historyKeepDays = 365,
    },
    siteNoticeSeen = false,     -- the notice that asks for the saved file was put on the screen (UI/SiteNotice.lua): once
    window = {},                -- saved geometry
    sidePanel = {},             -- where the Auction House panel was left when it is not attached, and how big: point, relPoint, x, y, w, h (UI/AHPanel.lua)
    ui = {},                    -- last selection and filters
    minimap = { angle = 215 },
    items = {},                 -- item cache: [itemID] = {name, quality, icon, class, sub, invType, sell, minLevel, ilvl}
    ledger = { entries = {}, seq = 0 },
    chars = {},                 -- inventory snapshots per character
    guilds = {},                -- guild bank snapshots
    warband = nil,              -- account bank snapshot, when the client has one
    history = { items = {}, viewed = {}, watched = {} },
    -- ledger, chars, guilds, warband, history.items, history.watched and discovery are those of ONE market, named in `market`; the
    -- account's other markets wait whole in `others[market]`, in the same shape, and `unplaced` holds old data of characters not known
    -- to be on the market that is on (Tracker/Market.lua)
    others = {},
    community = {},             -- the community price file (Data/Community.lua, Tracker/CommunityMerge.lua): merged = when the newest file whose own-data part was merged was made
    discovery = { first = {} },   -- [itemID] = the first scan day Auctionator To Go saw it; floor = first day of data
    recents = { entries = {}, seq = 0, head = "" },   -- searches made here and in Auctionator, newest first by seq (see Data/Recents.lua)
    depth = { realms = {} },    -- [realm][Auctionator key] = "lowest unit price,count at it,count in all,day" (Data/Depth.lua)
    sold = { realms = {} },     -- [faction - realm][item id] = "last look,listed then|day,sold,seconds looked over;..." (Data/Sold.lua)
    alerts = { realms = {} },   -- [faction - realm][item id] = { below = copper, above = copper, hit = "below"|"above" } (Data/Alerts.lua)
    zygor = { realms = {}, scans = {}, seen = {} },   -- copied from Zygor's scan (Data/Zygor.lua): realms[faction - realm][item key] =
                                                      -- "last|day,low,high,qty;...", scans[...] = when the newest copied scan was
                                                      -- made, seen[...] = the newest scan looked at (to tell scans apart)
  }
end

-- Fill in anything missing or wrongly typed from the defaults without
-- discarding valid data. Tables the defaults leave empty (items, chars, ...)
-- keep whatever the player has.
local function fill(saved, defaults)
  for key, default in pairs(defaults) do
    local have = saved[key]
    if type(default) == "table" then
      if type(have) ~= "table" then
        saved[key] = default
      else
        fill(have, default)
      end
    elseif have == nil or type(have) ~= type(default) then
      saved[key] = default
    end
  end
end

-- migrations[n] upgrades a database at version n-1 to version n.
A.migrations = {}

-- 2: tooltip lines became opt-in. Version 1 wrote its default (on) into every saved file, so an
-- "on" there cannot be told from a choice; it is reset once, and the player's choice sticks after.
A.migrations[2] = function(db)
  if type(db.settings) == "table" then db.settings.tooltips = false end
end

-- 3: the scan reminder became opt-in. Builds from before this wrote its default (on) into the saved file, so an "on" there cannot be
-- told from a choice; it is reset once, and the player's choice sticks after.
A.migrations[3] = function(db)
  if type(db.settings) == "table" then db.settings.scanReminder = false end
end

function A.InitDB(saved)
  local db = type(saved) == "table" and saved or {}
  fill(db, A.NewDB())
  local from = tonumber(db.version) or 0
  for v = from + 1, A.DB_VERSION do
    local migrate = A.migrations[v]
    if migrate then migrate(db) end
  end
  db.version = A.DB_VERSION
  return db
end

function A.Get(key)
  local settings = A.db and A.db.settings
  if settings then return settings[key] end
end

function A.Set(key, value)
  if not A.db then return end
  A.db.settings[key] = value
  A.Bus.Fire("SETTINGS_CHANGED", key, value)
end

-- ---------------------------------------------------------------------------
-- Small environment helpers
-- ---------------------------------------------------------------------------
function A.Print(msg)
  local out = A.env.print
  if out then out("|cffffd100Auctionator To Go:|r " .. tostring(msg)) end
end

-- Milliseconds from a high-resolution clock; 0 where there is none (plain test
-- environments), in which case chunked work falls back to its fixed size cap.
function A.Clock()
  local f = A.env.debugprofilestop
  return f and f() or 0
end

-- Work through `count` items without hogging a frame: call work(k) for k = from..count
-- until `budgetMs` has passed (checked every few items) or `cap` items are done.
-- Returns the next index to resume from.
function A.RunBudgeted(from, count, cap, budgetMs, work)
  local started = A.Clock()
  local stop = math.min(count, from + cap - 1)
  local k = from
  while k <= stop do
    work(k)
    k = k + 1
    if k % 16 == 0 and A.Clock() - started > budgetMs then break end
  end
  return k
end

-- Run fn after `sec` seconds; without a timer (tests) it runs immediately.
function A.After(sec, fn)
  local timer = A.env.C_Timer
  if timer and timer.After then
    timer.After(sec, fn)
  else
    fn()
  end
end

A.eventHandlers = {}

function A.FireEvent(event, ...)
  local list = A.eventHandlers[event]
  if not list then return end
  for i = 1, #list do
    local ok, err = pcall(list[i], event, ...)
    if not ok then
      A.LogError("game event " .. tostring(event), err)
      local getHandler = A.env.geterrorhandler
      local handler = getHandler and getHandler()
      if handler then handler(err) end
    end
  end
end

-- Registers a handler; returns false if the client does not know the event
-- (RegisterEvent raises an error for unknown names).
function A.RegisterEvent(event, fn)
  local list = A.eventHandlers[event]
  if not list then
    list = {}
    A.eventHandlers[event] = list
  end
  list[#list + 1] = fn

  local create = A.env.CreateFrame
  if not create then return true end
  if not A.eventFrame then
    A.eventFrame = create("Frame")
    A.eventFrame:SetScript("OnEvent", function(_, e, ...) A.FireEvent(e, ...) end)
  end
  local ok = pcall(A.eventFrame.RegisterEvent, A.eventFrame, event)
  return ok
end

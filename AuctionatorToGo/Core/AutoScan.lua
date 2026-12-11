local ADDON, A = ...

-- Starts a scan for you when the Auction House opens, so you do not have to click Full Scan.
--
-- Which scanner: Auctionator's when Auctionator is installed, and Auctionator To Go's own (Core/Scanner.lua) when it is not.
-- Everything below that says "Auctionator's scan" is about the first; with no Auctionator the same checks (an open Auction House,
-- the reminder, Scan Now) use the second, and its own interval setting.
--
-- Auctionator's: it presses the same internal button the Full Scan button does (Auctionator's own scan frame,
-- with its progress bar, throttling and saving), and only when Auctionator itself says a scan is
-- due: Auctionator's autoscan interval (15 minutes by default) and the server's own limit on
-- full scans both still apply. Nothing of Auctionator's is changed: its settings are never
-- written, so Auctionator's own "autoscan" option keeps meaning what the player set it to.
--
-- When no scan started (auto-scan off, or Auctionator would not) and the newest prices are more than a day old, it asks
-- instead: a window with Scan Now, which presses the Full Scan button, and Dismiss, which quiets it until the next login.
local AutoScan = {}
A.AutoScan = AutoScan

AutoScan.DELAY = 3         -- seconds after opening. Auctionator builds its frames as the window shows and
                           -- its own autoscan (if the player turned it on) fires at 2s; this comes after.
AutoScan.RETRY = 1         -- Auctionator may not have built its frames yet: look again this often...
AutoScan.ATTEMPTS = 8      -- ...this many times, then give up for this visit
AutoScan.last = nil        -- what the most recent check found, for /atg debug
AutoScan.STALE = 24 * 3600 -- prices older than this (seconds) are worth a reminder to scan
AutoScan.dismissed = false -- the player dismissed the reminder this session

local generation = 0
local openedAt = 0         -- when the Auction House last opened
local reminder             -- the reminder's options while it is on screen

local function now()
  local t = A.env.time
  return t and t() or 0
end

-- "auctionator" when Auctionator is installed (its scan does the scanning), else "own" (Core/Scanner.lua).
function AutoScan.Backend()
  return A.Adapter.Installed() and "auctionator" or "own"
end

local function inCombat()
  local f = A.env.InCombatLockdown
  return f and f() and true or false
end

-- How old this realm's prices are, in seconds, or nil when it has none. Auctionator keeps one time per kind of scan for
-- the whole account, so a scan on another realm would make this one look fresh: this realm's newest price day caps it.
-- That day's prices may be from as late as its end, so the end is used, and a scan yesterday evening is not a day old.
local function priceAge()
  local C = A.Controller
  if C.NoPrices() then return nil end
  local t = C.LastScan().time
  if C.newestDay then
    local dayEnd = A.Adapter.DayToTime(C.newestDay + 1)
    if not t or t > dayEnd then t = dayEnd end
  end
  return t and now() - t
end

-- The scan frame Auctionator's Full Scan button would use: the full (replicate) scan frame when
-- Auctionator is set to that, otherwise the browse scan frame. Returns frame|nil, "full"|"browse"|nil.
function AutoScan.Frame()
  local auctionator = A.env.Auctionator
  local state = type(auctionator) == "table" and auctionator.State
  if type(state) ~= "table" then return nil, nil end
  local replicate = false
  local config = auctionator.Config
  if type(config) == "table" and type(config.Get) == "function"
    and type(config.Options) == "table" and config.Options.REPLICATE_SCAN then
    local ok, value = pcall(config.Get, config.Options.REPLICATE_SCAN)
    replicate = ok and value and true or false
  end
  return replicate and state.FullScanFrameRef or state.IncrementalScanFrameRef, replicate and "full" or "browse"
end

-- state: "ok" | "not built" (Auctionator makes the frame when the Auction House first opens) |
--        "unsupported" (a version of Auctionator without the functions used, or a client with no scan of its own to use) |
--        "no auctionator". mode is "own" for Auctionator To Go's own scanner.
function AutoScan.Status()
  if AutoScan.Backend() == "own" then
    return { state = A.Scanner.Supported() and "ok" or "unsupported", mode = "own" }
  end
  local frame, mode = AutoScan.Frame()
  if mode == nil then return { state = "no auctionator" } end
  if type(frame) ~= "table" then return { state = "not built", mode = mode } end
  if type(frame.IsAutoscanReady) ~= "function" or type(frame.InitiateScan) ~= "function" then
    return { state = "unsupported", mode = mode }
  end
  return { state = "ok", mode = mode }
end

-- One attempt. Returns "started", "not ready" (a scan is not due), "waiting" (Auctionator has not
-- built its frames yet), "unsupported" or "failed".
function AutoScan.TryStart()
  if AutoScan.Backend() == "own" then
    if not A.Scanner.Supported() then return "unsupported" end
    if not A.Scanner.AutoReady() then return "not ready" end
    return A.Scanner.Start() == "started" and "started" or "failed"
  end
  local status = AutoScan.Status()
  if status.state == "no auctionator" or status.state == "not built" then return "waiting" end
  if status.state == "unsupported" then return "unsupported" end
  local frame = AutoScan.Frame()
  local ok, ready = pcall(frame.IsAutoscanReady, frame)
  if not ok then return "unsupported" end
  if not ready then return "not ready" end
  if not pcall(frame.InitiateScan, frame) then return "failed" end
  return "started"
end

-- What the Full Scan button does, on request (Scan Now): it does not wait for Auctionator's auto-scan interval, which
-- only the automatic scan keeps to. Auctionator still turns down a full scan the server would (once per 15 minutes),
-- and says so. Returns "started", or why not: "no auctionator", "not built", "unsupported" or "failed"; for Auctionator To
-- Go's own scanner also "closed" (the Auction House is not open), "busy" and "cooldown" (and the seconds left).
function AutoScan.ScanNow()
  if AutoScan.Backend() == "own" then return A.Scanner.Start() end
  local status = AutoScan.Status()
  if status.state ~= "ok" then return status.state end
  local frame = AutoScan.Frame()
  if not pcall(frame.InitiateScan, frame) then return "failed" end
  return "started"
end

-- What to tell the player when ScanNow did not start a scan (`left`: the seconds a cooldown has left).
function AutoScan.Explain(result, left)
  if result == "closed" then return "Open the Auction House first: a scan needs an auctioneer's window." end
  if result == "busy" then return "A scan is already running." end
  if result == "cooldown" then
    left = math.max(0, math.ceil(tonumber(left) or 0))
    return string.format("The game allows one full scan every 15 minutes. The next can start in %d:%02d.", math.floor(left / 60), left % 60)
  end
  if AutoScan.Backend() == "own" then
    return "This version of the game has no scan that Auctionator To Go can use."
  end
  return "Auctionator's scan could not be started from here. Press Full Scan on Auctionator's tab of the Auction House."
end

-- After the auto-scan has had its turn (`result`): unless a scan started, offer one when this realm's prices are more
-- than a day old, or there are none.
function AutoScan.Remind(result)
  if result == "started" or AutoScan.dismissed or not A.Controller.ready then return end
  if A.Get("scanReminder") ~= true then return end             -- (opt-in)
  if inCombat() then return end                            -- not a window to answer mid-fight
  local dlg = A.UI.Widgets.confirmFrame
  if dlg and dlg:IsShown() then return end                 -- never replace a question already on screen
  local scan = A.Controller.LastScan().time
  if scan and scan >= openedAt then return end             -- a scan started this visit (Auctionator's own auto-scan too)
  local age = priceAge()
  if age and age < AutoScan.STALE then return end
  reminder = {
    title = "Scan the Auction House",
    message = age and ("The prices in Auctionator To Go are from a scan " .. A.Format.Ago(age) .. " ago. "
        .. "Scan now to bring them up to date.")
      or ((A.Adapter.Installed() and "Auctionator has not scanned the Auction House on this realm yet, so Auctionator To Go has no prices to show. "
        or "The Auction House has not been scanned on this realm yet, so Auctionator To Go has no prices to show. ")
        .. "Scan now to get them."),
    confirmLabel = "Scan Now",
    cancelLabel = "Dismiss",
    danger = false,
    onConfirm = function()
      local started, left = AutoScan.ScanNow()
      if started ~= "started" then A.Print(AutoScan.Explain(started, left)) end
    end,
    onCancel = function() AutoScan.dismissed = true end,   -- Dismiss, or Escape
  }
  A.UI.Widgets.Confirm(reminder)
end

local function auctionHouseOpen()
  local frame = A.env.AuctionHouseFrame
  if frame == nil then return true end
  local ok, shown = pcall(frame.IsShown, frame)
  return ok and shown and true or false
end

-- The Auction House has just opened. Several events announce this, so each call replaces the
-- last: only the newest pending check runs, which keeps it to one scan (or one reminder) per visit.
function AutoScan.OnOpened()
  AutoScan.ListenToAuctionator()                    -- (in case Auctionator made its event bus after this addon looked)
  generation = generation + 1
  openedAt = now()
  local mine = generation
  local function attempt(n)
    if mine ~= generation then return end
    if not auctionHouseOpen() then return end          -- closed again, nothing to scan
    local result = "off"
    if A.Get("autoScan") ~= false then                 -- read each time: it may be switched off while waiting
      result = AutoScan.TryStart()
      AutoScan.last = result
      if result == "waiting" and n < AutoScan.ATTEMPTS then
        A.After(AutoScan.RETRY, function() attempt(n + 1) end)
        return
      end
    end
    AutoScan.Remind(result)
  end
  A.After(AutoScan.DELAY, function() attempt(1) end)
end

function AutoScan.OnClosed()
  generation = generation + 1      -- cancels any check still waiting
  -- no Scan Now for an Auction House that is gone; this is not a Dismiss, so the next visit asks again
  local dlg = A.UI.Widgets.confirmFrame
  if reminder and dlg and dlg.pending == reminder then
    dlg.pending = nil
    dlg:Hide()
  end
  reminder = nil
end

-- ---------------------------------------------------------------------------
-- How far a scan has got
-- ---------------------------------------------------------------------------
-- Auctionator fires events on its own event bus as a scan goes (Source/Utilities/EventBusMixin.lua): for the full (replicate) scan
-- and for the browse (incremental) scan, a start, a progress with a fraction from 0 to 1, a completion and a failure, which is
-- what its own tab's percentage is drawn from. Auctionator To Go registers a listener on the same bus and keeps the last of them,
-- so its tab and the window's status strip can show the same progress. The listener runs inside Auctionator's own call, so
-- nothing it does may ever raise an error there: all of it is guarded, and it only ever reads what it is given.
AutoScan.STALL = 120        -- seconds with no word from a scan that is running, after which it is no longer shown as running
AutoScan.listening = false

local mirror = { state = "idle", fraction = 0, at = 0 }     -- state: idle | running | done | failed
local listener = {}
local roleOf = {}                                          -- [Auctionator's event name] = "start" | "progress" | "complete" | "failed"

function listener:ReceiveEvent(event, data)
  pcall(function()
    local role = roleOf[event]
    if not role then return end
    -- a scan of the whole Auction House (these events fire for no other) is what tells Data/Sold.lua that an item missing from it has sold out
    local sold = A.Sold
    if sold then
      local call = role == "start" and sold.FullScanStarted or role == "complete" and sold.FullScanCompleted
        or role == "failed" and sold.FullScanFailed or nil
      if call then
        local ok, err = pcall(call, now())
        if not ok then
          sold.lastError = tostring(err)
          A.LogError("sold per day: a scan's start or end", err)
        end
      end
    end
    if role == "start" then
      mirror.state, mirror.fraction = "running", 0
    elseif role == "progress" then
      local fraction = tonumber(data)
      if not fraction or fraction ~= fraction then return end        -- not a number: nothing to show
      mirror.state, mirror.fraction = "running", math.min(1, math.max(0, fraction))
    elseif role == "complete" then
      mirror.state, mirror.fraction = "done", 1
    else
      mirror.state = "failed"
    end
    mirror.at = now()
    A.Bus.Fire("SCAN_STATE")
    if role == "complete" then
      -- the prices are saved: the window reads them, a moment later and outside Auctionator's own call
      A.After(0.5, function()
        if A.Controller and A.Controller.CheckForNewData then A.Controller.CheckForNewData(true) end
      end)
    end
  end)
end

-- Registers the listener on Auctionator's event bus. Safe to call any number of times. Returns whether it is listening: false when
-- this Auctionator has no such bus (or not the events), which only means no progress is shown.
function AutoScan.ListenToAuctionator()
  if AutoScan.listening then return true end
  local auctionator = A.env.Auctionator
  local bus = type(auctionator) == "table" and auctionator.EventBus
  if type(bus) ~= "table" or type(bus.Register) ~= "function" then return false end
  local names, roles = {}, {}
  for _, group in ipairs({ "FullScan", "IncrementalScan" }) do
    local events = type(auctionator[group]) == "table" and auctionator[group].Events
    if type(events) == "table" then
      for field, role in pairs({ ScanStart = "start", ScanProgress = "progress", ScanComplete = "complete", ScanFailed = "failed" }) do
        local name = events[field]
        if type(name) == "string" then
          names[#names + 1] = name
          roles[name] = role
        end
      end
    end
  end
  if #names == 0 then return false end
  if not pcall(bus.Register, bus, listener, names) then return false end
  for name, role in pairs(roles) do roleOf[name] = role end
  AutoScan.listening = true
  return true
end

-- { state, fraction (0 to 1), text } for the scan under way or the last one: Auctionator's, or Auctionator To Go's own.
-- state: "idle" | "running" | "done" | "failed" for Auctionator's (the own scanner's states are in Scanner.Progress).
function AutoScan.Progress()
  if AutoScan.Backend() == "own" then return A.Scanner.Progress() end
  local state = mirror.state
  if state == "running" and now() - mirror.at > AutoScan.STALL then state = "idle" end
  if state == "running" then
    return { state = state, fraction = mirror.fraction,
      text = string.format("Auctionator is scanning: %d%%", math.floor(mirror.fraction * 100 + 1e-6)) }
  elseif state == "done" then
    return { state = state, fraction = 1, text = "Done." }
  elseif state == "failed" then
    return { state = state, fraction = mirror.fraction, text = "Auctionator's scan did not finish." }
  end
  return { state = "idle", fraction = 0, text = "" }
end

function AutoScan.Busy()
  if AutoScan.Backend() == "own" then return A.Scanner.Busy() end
  return AutoScan.Progress().state == "running"
end

-- The end of the last scan (done, or why it failed) has been seen: back to ready. A scan still running is left as it is.
function AutoScan.Acknowledge()
  if AutoScan.Backend() == "own" then return A.Scanner.Acknowledge() end
  local state = AutoScan.Progress().state
  if state == "done" or state == "failed" or (state == "idle" and mirror.state ~= "idle") then
    mirror.state, mirror.fraction = "idle", 0
    A.Bus.Fire("SCAN_STATE")
  end
end

function AutoScan.Start()
  AutoScan.ListenToAuctionator()
  A.RegisterEvent("AUCTION_HOUSE_SHOW", function() AutoScan.OnOpened() end)
  -- the newer way the game announces it; also what Auctionator itself listens to
  A.RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(_, paneType)
    local enum = A.env.Enum
    local kinds = enum and enum.PlayerInteractionType
    if kinds and paneType ~= nil and paneType == kinds.Auctioneer then AutoScan.OnOpened() end
  end)
  A.RegisterEvent("AUCTION_HOUSE_CLOSED", function() AutoScan.OnClosed() end)
end

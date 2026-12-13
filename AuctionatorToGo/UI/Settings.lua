local ADDON, A = ...

-- The options dialog (also reachable from the game's addon settings list).
local Theme = A.UI.Theme
local W = A.UI.Widgets
local C = Theme.color
local Settings_ = {}
A.UI.Settings = Settings_

local WIDTH = 440
local PAD = 16

local STYLE = { { value = "candles", label = "Candles" }, { value = "line", label = "Line" } }
local RANGE = { { value = 7, label = "7 days" }, { value = 21, label = "21 days" }, { value = 90, label = "90 days" }, { value = 0, label = "Everything" } }
local LEDGER_KEEP = { { value = 730, label = "2 years" }, { value = 365, label = "1 year" }, { value = 180, label = "6 months" }, { value = 0, label = "Forever" } }
local HISTORY_KEEP = { { value = 365, label = "1 year" }, { value = 180, label = "6 months" }, { value = 90, label = "3 months" } }

-- What the automatic scan option says, which depends on who does the scanning.
local NOTE_AUCTIONATOR = "Uses Auctionator's own scan, no more often than its auto-scan interval (15 minutes by default). "
  .. "Replaces clicking Full Scan."
local NOTE_OWN = "Auctionator is not installed, so Auctionator To Go scans by itself, at most once in 15 minutes. "
  .. "Its interval is on the ATG tab."

local function scanNote() return A.Adapter.Installed() and NOTE_AUCTIONATOR or NOTE_OWN end

local function section(parent, y, text)
  local fs = Theme.Text(parent, "goldSmall", "LEFT")
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD, y)
  fs:SetText(text)
  local rule = parent:CreateTexture(nil, "BORDER")
  rule:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD, y - 16)
  rule:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -PAD, y - 16)
  rule:SetHeight(1)
  Theme.SetColor(rule, C.borderDim)
  return y - 22
end

local function count(t)
  local n = 0
  for _ in pairs(t or {}) do n = n + 1 end
  return n
end

local function plural(n, word) return A.Format.Count(n) .. " " .. word .. (n == 1 and "" or "s") end

-- Each erase asks first, in a window of its own, and says exactly what would be lost.
-- `what` is built when the question is asked so the numbers are current.
local ERASE = {
  ledger = {
    label = "Erase sales and purchases", title = "Erase sales and purchases?",
    what = function()
      local n, other = #A.db.ledger.entries, A.Market.Count("ledger")
      return "all " .. A.Format.Count(n) .. (n == 1 and " recorded entry" or " recorded entries")
        .. " (sales, purchases, postings, expired and cancelled auctions)"
        .. (other > 0 and (", and " .. A.Format.Count(other) .. " more kept for your other Auction Houses") or "")
    end,
  },
  inventory = {
    label = "Erase inventory snapshots", title = "Erase inventory snapshots?",
    what = function()
      local other = A.Market.Count("inventory")
      return "what Auctionator To Go knows about the bags, bank, mail and auctions of " .. plural(count(A.db.chars) + other, "character")
        .. (other > 0 and (" (" .. A.Format.Count(other) .. " of them on your other Auction Houses)") or "")
        .. ". Each fills in again the next time that character logs in"
    end,
  },
  history = {
    label = "Erase long-term history", title = "Erase long-term history?",
    what = function()
      local other = A.Market.Count("history")
      return "the long-term price history of " .. plural(count(A.db.history.items), "item")
        .. (other > 0 and (" here and " .. plural(other, "item") .. " on your other Auction Houses") or "")
        .. ", plus your watch list (" .. A.Format.Count(count(A.db.history.watched)) .. ") and recently viewed items"
    end,
  },
  items = {
    label = "Erase item name cache", title = "Erase the item name cache?",
    what = function()
      return "the cached names and icons of " .. plural(count(A.db.items), "item")
        .. ". They reload by themselves, which takes about half a minute"
    end,
  },
  discovery = {
    label = "Erase new-find memory", title = "Erase the new-find memory?",
    what = function()
      return "what Auctionator To Go remembers about when " .. plural(A.Discovery.Count(), "item")
        .. " were first seen. The New finds list starts over from today"
    end,
  },
  searches = {
    label = "Erase search history", title = "Erase search history?",
    what = function()
      local n = A.Recents.Count()
      return "the " .. A.Format.Count(n) .. (n == 1 and " search" or " searches") .. " Auctionator To Go remembers for the search box. "
        .. "Auctionator's own recent searches are not touched"
    end,
  },
}

local function eraseButton(parent, key)
  local def = ERASE[key]
  return W.Button(parent, def.label, function()
    W.Confirm({
      title = def.title,
      message = "This will permanently erase " .. def.what() .. ".\n\n"
        .. Theme.Colorize("This cannot be undone.", Theme.hex.bad),
      confirmLabel = "Erase",
      onConfirm = function() A.Main.Reset(key) end,
    })
  end, { width = (WIDTH - 2 * PAD - 8) / 2, height = 24 })
end

local function create()
  local f = CreateFrame("Frame", "AuctionatorToGoOptions", UIParent)
  Settings_.frame = f
  f:SetFrameStrata("DIALOG")
  f:SetMovable(true)
  f:SetClampedToScreen(false)            -- like the main window, it can be dragged part way off the screen
  f:EnableMouse(true)
  f:SetSize(WIDTH, 712)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  Theme.Fill(f, C.window)
  Theme.Border(f, C.border, 2)

  local bar = CreateFrame("Frame", nil, f)
  bar:SetHeight(28)
  bar:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
  bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
  Theme.Fill(bar, C.title)
  bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function() f:StartMoving() end)
  bar:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
  local title = Theme.Text(bar, "title", "LEFT")
  title:SetPoint("LEFT", bar, "LEFT", 12, 0)
  title:SetText("Auctionator To Go Options")
  local close = W.Button(bar, "x", function() f:Hide() end, { width = 24, height = 20, plainText = true })
  close:SetPoint("RIGHT", bar, "RIGHT", -6, 0)

  local inner = WIDTH - 2 * PAD
  local y = -40
  y = section(f, y, "Auction House")
  Settings_.autoScanCheck = W.Checkbox(f, "Scan automatically when the Auction House opens",
    function() return A.Get("autoScan") ~= false end, function(v) A.Set("autoScan", v) end, { width = inner })
  Settings_.autoScanCheck:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
  y = y - 24
  Settings_.autoScanNote = Theme.Text(f, "dim", "LEFT")
  Settings_.autoScanNote:SetWordWrap(true)
  Settings_.autoScanNote:SetJustifyV("TOP")
  Settings_.autoScanNote:SetHeight(30)
  Settings_.autoScanNote:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 20, y)
  Settings_.autoScanNote:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, y)
  Settings_.autoScanNote:SetText(scanNote())
  y = y - 36

  Settings_.scanReminderCheck = W.Checkbox(f, "Ask me to scan when the prices are more than a day old",
    function() return A.Get("scanReminder") == true end, function(v) A.Set("scanReminder", v) end, { width = inner })
  Settings_.scanReminderCheck:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
  y = y - 24
  Settings_.scanTabCheck = W.Checkbox(f, "Show the ATG tab on the Auction House",
    function() return A.Get("scanTab") ~= false end, function(v) A.Set("scanTab", v) end, { width = inner })
  Settings_.scanTabCheck:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
  y = y - 24
  Settings_.ahPanelCheck = W.Checkbox(f, "Show a price history panel beside the Auction House",
    function() return A.Get("ahPanel") ~= false end, function(v) A.Set("ahPanel", v) end, { width = inner })
  Settings_.ahPanelCheck:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
  y = y - 24
  -- (the panel's own choice, indented under the box it belongs to, with the button that puts it back beside the box)
  Settings_.ahPanelAttachedCheck = W.Checkbox(f, "Keep it attached to the Auction House",
    function() return A.Get("ahPanelAttached") ~= false end, function(v) A.Set("ahPanelAttached", v) end,
    { width = inner - 20 - 128 })
  Settings_.ahPanelAttachedCheck:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 20, y)
  Settings_.panelResetButton = W.Button(f, "Reset position", function()
    A.UI.AHPanel.ResetGeometry()
    A.Print("Panel position and size reset.")
  end, { width = 120, height = 20 })
  Settings_.panelResetButton:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, y - 2)
  y = y - 24
  Settings_.keepBagsCheck = W.Checkbox(f, "Keep my bags closed when the Auction House opens",
    function() return A.Get("keepBagsClosed") == true end, function(v) A.Set("keepBagsClosed", v) end, { width = inner })
  Settings_.keepBagsCheck:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
  y = y - 32

  Settings_.zygorCheck = W.Checkbox(f, "Also use Zygor Guides' scan, if it is installed",
    function() return A.Get("zygor") ~= false end,
    function(v)
      A.Set("zygor", v)
      A.Main.SyncZygor()
      A.Controller.CheckForNewData(true)
    end, { width = inner })
  Settings_.zygorCheck:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
  y = y - 24
  Settings_.zygorNote = Theme.Text(f, "dim", "LEFT")
  Settings_.zygorNote:SetWordWrap(true)
  Settings_.zygorNote:SetJustifyV("TOP")
  Settings_.zygorNote:SetHeight(44)
  Settings_.zygorNote:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 20, y)
  Settings_.zygorNote:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, y)
  Settings_.zygorNote:SetText("Optional. Zygor's scan is added to your prices, and Auctionator To Go keeps its own copy of it "
    .. "(/atg reset zygor erases it). Weapons and armor are included.")
  y = y - 50

  y = section(f, y, "Saved file")
  Settings_.siteExportCheck = W.Checkbox(f, "Include a copy of the prices in the saved file",
    function() return A.Get("siteExport") ~= false end, function(v) A.Set("siteExport", v) end, { width = inner })
  Settings_.siteExportCheck:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
  y = y - 24
  Settings_.siteExportNote = Theme.Text(f, "dim", "LEFT")
  Settings_.siteExportNote:SetWordWrap(true)
  Settings_.siteExportNote:SetJustifyV("TOP")
  Settings_.siteExportNote:SetHeight(30)
  Settings_.siteExportNote:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 20, y)
  Settings_.siteExportNote:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, y)
  Settings_.siteExportNote:SetText("When you log out or /reload, Auctionator To Go copies the prices it shows into its saved file. "
    .. "Turn it off to leave the prices out of the file.")
  y = y - 34
  -- the way the addon asks for the file: a click shows the notice (UI/SiteNotice.lua), which has the address to copy and where the file is
  Settings_.siteButton = W.Button(f, A.UI.SiteNotice.OPTIONS_LABEL,
    function() A.UI.SiteNotice.Show() end, { width = inner, height = 24 })
  Settings_.siteButton:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
  y = y - 30

  y = section(f, y, "Display")
  Settings_.minimapCheck = W.Checkbox(f, "Show the minimap button", function() return A.Get("minimap") ~= false end,
    function(v) A.Set("minimap", v) end, { width = inner })
  Settings_.minimapCheck:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
  y = y - 24
  Settings_.tooltipCheck = W.Checkbox(f, "Add lines to item tooltips", function() return A.Get("tooltips") == true end,
    function(v) A.Set("tooltips", v) end, { width = inner })
  Settings_.tooltipCheck:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
  y = y - 24
  -- which lines, side by side to save the room a row each would take
  local third = math.floor((inner - 20) / 3)
  local function lineCheck(slot, label, key)
    local check = W.Checkbox(f, label, function() return A.Get(key) ~= false end, function(v) A.Set(key, v) end, { width = third })
    check:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 20 + slot * third, y)
    return check
  end
  Settings_.tooltipPriceCheck = lineCheck(0, "Lowest price", "tooltipPrice")
  Settings_.tooltipCashOutCheck = lineCheck(1, "Selling value", "tooltipCashOut")
  Settings_.tooltipOwnedCheck = lineCheck(2, "Where I own it", "tooltipOwned")
  y = y - 26
  Settings_.cutCycle = W.Cycle(f, "Auction House cut", {
    { value = 5, label = "5%" }, { value = 15, label = "15% (neutral house)" },
  }, function(v) A.Set("ahCut", v) end, { width = inner, height = 24, plain = true })
  Settings_.cutCycle:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
  Settings_.cutCycle:SetValue(A.Fees.Percent())
  y = y - 30
  Settings_.fadeCheck = W.Checkbox(f, "Fade the window while you are moving",
    function() return A.Get("fadeWhileMoving") ~= false end,
    function(v)
      A.Set("fadeWhileMoving", v)
      Settings_.fadeSlider:SetShown(v)
    end, { width = inner })
  Settings_.fadeCheck:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
  y = y - 26
  Settings_.fadeSlider = W.Slider(f, "Opacity while moving", {
    min = A.UI.Fade.MIN, max = 1, step = 0.05, width = inner - 20,
    get = function() return A.UI.Fade.Opacity() end,
    set = function(v) A.Set("fadeOpacity", v) end,
    format = function(v) return math.floor(v * 100 + 0.5) .. "%" end,
  })
  Settings_.fadeSlider:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 20, y)
  Settings_.fadeSlider:SetShown(A.Get("fadeWhileMoving") ~= false)
  y = y - 44

  y = section(f, y, "Price alerts and deals")
  Settings_.alertNote = Theme.Text(f, "dim", "LEFT")
  Settings_.alertNote:SetWordWrap(true)
  Settings_.alertNote:SetJustifyV("TOP")
  Settings_.alertNote:SetHeight(30)
  Settings_.alertNote:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
  Settings_.alertNote:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, y)
  Settings_.alertNote:SetText("Set an alert with the Alert button on an item. When a scan finds an item at its price, tell me:")
  y = y - 34
  Settings_.alertChatCheck = lineCheck(0, "In chat", "alertChat")
  Settings_.alertToastCheck = lineCheck(1, "On the screen", "alertToast")
  Settings_.alertSoundCheck = lineCheck(2, "With a sound", "alertSound")
  y = y - 28
  -- the Deal finder (Data/Deals.lua): the Overview lists every deal; a message is for those worth this much in all
  Settings_.dealAlertsCheck = W.Checkbox(f, "Tell me on the screen when a scan finds new deals worth "
    .. A.Format.Money(A.Deals.ALERT_TOTAL, { plain = true }) .. " or more",
    function() return A.Get("dealAlerts") ~= false end, function(v) A.Set("dealAlerts", v) end, { width = inner })
  Settings_.dealAlertsCheck:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
  y = y - 34

  y = section(f, y, "History")
  local function cycle(title_, options, key)
    local c = W.Cycle(f, title_, options, function(v) A.Set(key, v) end, { width = inner, height = 24, plain = true })
    c:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
    c:SetValue(A.Get(key))
    y = y - 30
    return c
  end
  Settings_.styleCycle = cycle("Price graph", STYLE, "chartStyle")
  Settings_.rangeCycle = cycle("Default graph range", RANGE, "historyRange")
  Settings_.ledgerCycle = cycle("Keep sales and purchases for", LEDGER_KEEP, "ledgerKeepDays")
  Settings_.historyCycle = cycle("Keep long-term price history for", HISTORY_KEEP, "historyKeepDays")
  y = y - 4

  y = section(f, y, "Data")
  local half = (inner - 8) / 2
  Settings_.resetButtons = {}
  local defs = {
    { "ledger", 0, 0 }, { "inventory", 1, 0 },
    { "history", 0, 1 }, { "items", 1, 1 },
    { "discovery", 0, 2 }, { "searches", 1, 2 },
  }
  for _, d in ipairs(defs) do
    local b = eraseButton(f, d[1])
    b:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + d[2] * (half + 8), y - d[3] * 30)
    Settings_.resetButtons[d[1]] = b
  end
  y = y - 96
  Settings_.diagnosticsButton = W.Button(f, "Show diagnostics (a window to copy from)", function() A.Debug.Show() end,
    { width = inner, height = 24 })
  Settings_.diagnosticsButton:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
  f:SetHeight(math.ceil(-y) + 24 + 18)           -- as tall as what is in it, and a margin under the last button

  table.insert(UISpecialFrames, "AuctionatorToGoOptions")
  f:Hide()      -- new frames start visible; Toggle decides when to show it
  return f
end

-- A screen too short for the dialog shrinks it to fit, so that its last buttons can be reached.
local function fitToScreen(f)
  local screen = UIParent and UIParent:GetHeight()
  local height = f:GetHeight()
  local scale = 1
  if type(screen) == "number" and screen > 0 and type(height) == "number" and height > screen - 20 then
    scale = math.max(0.5, (screen - 20) / height)
  end
  f:SetScale(scale)
end

-- The panel's lock changes ahPanelAttached from outside this dialog: the box follows it while the dialog is open.
A.Bus.On("SETTINGS_CHANGED", function(key)
  if key == "ahPanelAttached" and Settings_.ahPanelAttachedCheck then Settings_.ahPanelAttachedCheck:Refresh() end
end)

function Settings_.Toggle()
  local f = Settings_.frame or create()
  if f:IsShown() then
    f:Hide()
  else
    fitToScreen(f)
    Settings_.autoScanCheck:Refresh()
    Settings_.autoScanNote:SetText(scanNote())
    Settings_.scanReminderCheck:Refresh()
    Settings_.scanTabCheck:Refresh()
    Settings_.ahPanelCheck:Refresh()
    Settings_.ahPanelAttachedCheck:Refresh()
    Settings_.keepBagsCheck:Refresh()
    Settings_.zygorCheck:Refresh()
    Settings_.siteExportCheck:Refresh()
    Settings_.minimapCheck:Refresh()
    Settings_.tooltipCheck:Refresh()
    Settings_.tooltipPriceCheck:Refresh()
    Settings_.tooltipCashOutCheck:Refresh()
    Settings_.tooltipOwnedCheck:Refresh()
    Settings_.alertChatCheck:Refresh()
    Settings_.alertToastCheck:Refresh()
    Settings_.alertSoundCheck:Refresh()
    Settings_.dealAlertsCheck:Refresh()
    Settings_.cutCycle:SetValue(A.Fees.Percent())
    Settings_.fadeCheck:Refresh()
    Settings_.fadeSlider:Refresh()
    Settings_.fadeSlider:SetShown(A.Get("fadeWhileMoving") ~= false)
    Settings_.styleCycle:SetValue(A.Get("chartStyle"))
    Settings_.rangeCycle:SetValue(A.Get("historyRange"))
    Settings_.ledgerCycle:SetValue(A.Get("ledgerKeepDays"))
    Settings_.historyCycle:SetValue(A.Get("historyKeepDays"))
    f:Show()
  end
end

-- Adds a small page to the game's own settings list that opens this dialog.
-- Returns true when the client accepted it.
function Settings_.RegisterWithGame()
  local api = Settings
  if not (api and api.RegisterCanvasLayoutCategory and api.RegisterAddOnCategory) then return false end
  local ok = pcall(function()
    local panel = CreateFrame("Frame", nil)
    local text = Theme.Text(panel, "normal", "LEFT")
    text:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -16)
    text:SetText("Auctionator To Go browses your Auction House prices anywhere.")
    local open = W.Button(panel, "Open Auctionator To Go", function() A.UI.Window.Show() end, { width = 200, height = 24 })
    open:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -14)
    local options = W.Button(panel, "Options", function() Settings_.Toggle() end, { width = 100, height = 24 })
    options:SetPoint("LEFT", open, "RIGHT", 8, 0)
    local category = api.RegisterCanvasLayoutCategory(panel, "Auctionator To Go")
    api.RegisterAddOnCategory(category)
  end)
  return ok
end

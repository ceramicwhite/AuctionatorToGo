local ADDON, A = ...

-- The strip under the title bar: how fresh Auctionator's data is, how much of it
-- there is, which realm it is for, and how far the item-name cache has got.
local Theme = A.UI.Theme
local W = A.UI.Widgets
local Fmt = A.Format
local Status = {}
A.UI.Status = Status

local DOT = "   |cff6b5420·|r   "
local REFRESH_SECONDS = 15

local KIND_LABEL = { ahtg = "own scan", kept = "saved scan" }          -- what the strip calls a kind of scan, where its name is not the word to show

local AGE_COLOR = {
  fresh = Theme.hex.good, ok = Theme.hex.bright, stale = Theme.hex.amber, old = Theme.hex.bad,
}

local function nowSeconds()
  return (time and time()) or 0
end

function Status.Text()
  local C = A.Controller
  if not C.ready then
    return Theme.Colorize("Waiting for Auctionator's saved prices...", Theme.hex.amber)
  end
  local parts = {}
  local scan = C.LastScan()
  local viewed = A.Adapter.Viewing()
  if viewed then
    parts[#parts + 1] = Theme.Colorize("Viewing " .. viewed .. "'s saved prices", Theme.hex.amber)
  elseif scan.time then
    local age = nowSeconds() - scan.time
    local label = Theme.Colorize(Fmt.Ago(age), AGE_COLOR[Fmt.Freshness(age)]) .. " ago"
    if scan.kind and scan.kind ~= "data" then label = label .. " (" .. (KIND_LABEL[scan.kind] or scan.kind) .. ")" end
    if scan.kind == "data" then label = label .. " (newest price data)" end
    parts[#parts + 1] = "Last scan  " .. label
  else
    parts[#parts + 1] = Theme.Colorize("No scan recorded yet", Theme.hex.amber)
  end
  parts[#parts + 1] = Fmt.Count(C.pricedCount) .. " items priced"
  local realm = not viewed and C.Realm()
  if realm then parts[#parts + 1] = realm end
  parts[#parts + 1] = "History " .. A.Adapter.HistoryDays() .. " days"
  return table.concat(parts, DOT)
end

function Status.RightText()
  -- a scan under way (Auctionator's, or this addon's own) shows how far it has got
  if A.AutoScan.Busy() then
    local progress = A.AutoScan.Progress()
    return Theme.Colorize("Scanning " .. math.floor(progress.fraction * 100 + 1e-6) .. "%", Theme.hex.gold)
  end
  local have, total = A.Items.Progress()
  if total > 0 and have < total then
    return Theme.Colorize("Item names " .. Fmt.Count(have) .. " / " .. Fmt.Count(total), Theme.hex.dim)
  end
  return ""
end

local function showTooltip(owner)
  GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
  GameTooltip:AddLine(A.Adapter.Installed() and "Auctionator price data" or "Price data", 1, 0.82, 0)
  local viewed = A.Adapter.Viewing()
  if viewed then GameTooltip:AddLine("Viewing " .. viewed .. ". Your scan times are not shown.", 1, 1, 1, true) end
  local scan = viewed and {} or A.Controller.LastScan()
  if scan.full then GameTooltip:AddDoubleLine("Last full scan", Fmt.DateTime(scan.full), 0.8, 0.8, 0.8, 1, 1, 1) end
  if scan.browse then GameTooltip:AddDoubleLine("Last browse scan", Fmt.DateTime(scan.browse), 0.8, 0.8, 0.8, 1, 1, 1) end
  if scan.zygor then GameTooltip:AddDoubleLine("Last Zygor Guides scan", Fmt.DateTime(scan.zygor), 0.8, 0.8, 0.8, 1, 1, 1) end
  if scan.ahtg then GameTooltip:AddDoubleLine("Last Auctionator To Go scan", Fmt.DateTime(scan.ahtg), 0.8, 0.8, 0.8, 1, 1, 1) end
  if scan.kept then GameTooltip:AddDoubleLine("Last scan, from the saved market", Fmt.DateTime(scan.kept), 0.8, 0.8, 0.8, 1, 1, 1) end
  if A.Controller.newestDay then
    GameTooltip:AddDoubleLine("Newest price day", Fmt.Date(A.Adapter.DayToTime(A.Controller.newestDay)), 0.8, 0.8, 0.8, 1, 1, 1)
  end
  GameTooltip:AddLine("Prices update when you scan at the Auction House.", 0.6, 0.6, 0.6, true)
  GameTooltip:Show()
end

A.UI.Window.AddBuilder(function(win)
  local bar = win.statusBar
  win.statusText = Theme.Text(bar, "small", "LEFT")
  win.statusText:SetPoint("LEFT", bar, "LEFT", 12, 0)
  win.statusRight = Theme.Text(bar, "small", "RIGHT")
  win.statusRight:SetPoint("RIGHT", bar, "RIGHT", -12, 0)
  win.statusText:SetPoint("RIGHT", win.statusRight, "LEFT", -12, 0)

  local hover = CreateFrame("Button", nil, bar)
  hover:SetAllPoints(bar)
  hover:SetScript("OnEnter", showTooltip)
  hover:SetScript("OnLeave", function() GameTooltip:Hide() end)

  -- Switch AH: the lists and prices show another Auction House's saved prices. There only once one is on file.
  win.marketButton = W.Button(bar, "Switch AH", function()
    if win.marketList:IsOpen() then return win.marketList:Close() end
    local ah = A.env.AuctionHouseFrame
    if ah and ah:IsShown() then return A.Print("Close the Auction House to view another one's prices.") end
    local home = A.Adapter.SettledRealm()
    local names = A.Adapter.Markets()
    table.insert(names, 1, home)
    win.marketList:Open(names, function(name) A.Controller.View(name ~= home and name or nil) end)
  end, { width = 96, height = 18 })
  win.marketButton:SetPoint("RIGHT", bar, "RIGHT", -8, 0)
  win.marketButton:SetFrameLevel(hover:GetFrameLevel() + 1)
  win.marketList = W.PopupList(win.marketButton, { width = 180 })
  A.Bus.On("WINDOW_HIDDEN", function()
    win.marketList:Close()
    A.Controller.View(nil)
  end)
  local function home()                                 -- prices at the Auction House are its own
    win.marketList:Close()
    A.Controller.View(nil)
  end
  A.RegisterEvent("AUCTION_HOUSE_SHOW", home)
  -- the newer way the game announces it
  A.RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(_, paneType)
    local enum = A.env.Enum
    local kinds = enum and enum.PlayerInteractionType
    if kinds and paneType ~= nil and paneType == kinds.Auctioneer then home() end
  end)

  local function update()
    local others = #A.Adapter.Markets() > 0
    win.marketButton:SetShown(others)
    win.statusRight:ClearAllPoints()
    win.statusRight:SetPoint("RIGHT", bar, "RIGHT", others and -112 or -12, 0)
    win.statusText:SetText(Status.Text())
    win.statusRight:SetText(Status.RightText())
  end
  Status.Update = update

  local ticker = CreateFrame("Frame", nil, win)
  local elapsedTotal = 0
  ticker:SetScript("OnUpdate", function(_, elapsed)
    elapsedTotal = elapsedTotal + elapsed
    if elapsedTotal >= REFRESH_SECONDS then
      elapsedTotal = 0
      update()
    end
  end)

  for _, event in ipairs({ "WINDOW_SHOWN", "DATA_UPDATED", "DATA_RELOADED", "ITEM_NAMES_UPDATED", "SCAN_STATE" }) do
    A.Bus.On(event, update)
  end
  update()
end)

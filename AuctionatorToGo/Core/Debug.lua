local ADDON, A = ...

-- /atg debug: which client APIs this build of the game provides, what
-- Auctionator exposed, and how much Auctionator To Go has stored. The Forever client is
-- young and its API set is still moving, so this is the first thing to look at
-- when something does not show up.
local Debug = {}
A.Debug = Debug

-- Each entry is a label and the alternatives that satisfy it ("A or B").
local APIS = {
  { "C_Item.GetItemInfo", { "C_Item.GetItemInfo" } },
  { "C_Item.GetItemInfoInstant", { "C_Item.GetItemInfoInstant" } },
  { "C_Item.RequestLoadItemDataByID", { "C_Item.RequestLoadItemDataByID" } },
  { "C_Item.GetItemClassInfo", { "C_Item.GetItemClassInfo", "GetItemClassInfo" } },
  { "C_Item.GetItemSubClassInfo", { "C_Item.GetItemSubClassInfo", "GetItemSubClassInfo" } },
  { "C_Container.GetContainerNumSlots", { "C_Container.GetContainerNumSlots" } },
  { "C_Container.GetContainerItemInfo", { "C_Container.GetContainerItemInfo" } },
  { "GetInventoryItemID", { "GetInventoryItemID" } },
  { "Mail: inbox count", { "C_Mail.GetInboxNumItems", "GetInboxNumItems" } },
  { "Mail: header info", { "C_Mail.GetInboxHeaderInfo", "GetInboxHeaderInfo" } },
  { "Mail: invoice info", { "C_Mail.GetInboxInvoiceInfo", "GetInboxInvoiceInfo" } },
  { "Mail: attachments", { "C_Mail.GetInboxItem", "GetInboxItem" } },
  { "C_AuctionHouse.GetNumOwnedAuctions", { "C_AuctionHouse.GetNumOwnedAuctions" } },
  { "C_AuctionHouse.GetOwnedAuctionInfo", { "C_AuctionHouse.GetOwnedAuctionInfo" } },
  { "C_AuctionHouse.GetAuctionInfoByID", { "C_AuctionHouse.GetAuctionInfoByID" } },
  { "C_AuctionHouse.StartCommoditiesPurchase", { "C_AuctionHouse.StartCommoditiesPurchase" } },
  { "C_AuctionHouse.PlaceBid", { "C_AuctionHouse.PlaceBid" } },
  { "hooksecurefunc", { "hooksecurefunc" } },
  { "TooltipDataProcessor.AddTooltipPostCall", { "TooltipDataProcessor.AddTooltipPostCall" } },
  { "Enum.BagIndex", { "Enum.BagIndex" } },
  { "Enum.BagIndex.AccountBankTab_1 (warband bank)", { "Enum.BagIndex.AccountBankTab_1" } },
  { "Guild bank", { "GetGuildBankItemLink" } },
  { "Settings.RegisterCanvasLayoutCategory", { "Settings.RegisterCanvasLayoutCategory" } },
  { "C_Timer.After", { "C_Timer.After" } },
}

local function resolve(path)
  local value = A.env
  for part in path:gmatch("[^.]+") do
    if type(value) ~= "table" then return nil end
    value = value[part]
  end
  return value
end

-- How long ago, in the words a person reads: "just now", "5 min ago", "3 h ago".
local function ago(seconds)
  if seconds < 60 then return "just now" end
  if seconds < 3600 then return math.floor(seconds / 60) .. " min ago" end
  return math.floor(seconds / 3600) .. " h ago"
end

-- The addons that are loaded, with their versions: another addon hanging its own frames on the Auction House's edge, or hooking the
-- same functions, is what a report about the panel, the tab or the tooltip most needs to know.
local MAX_ADDONS = 150
local function addonsLine()
  local api = A.env.C_AddOns
  local count = (api and api.GetNumAddOns) or A.env.GetNumAddOns
  local info = (api and api.GetAddOnInfo) or A.env.GetAddOnInfo
  local isLoaded = (api and api.IsAddOnLoaded) or A.env.IsAddOnLoaded
  local meta = (api and api.GetAddOnMetadata) or A.env.GetAddOnMetadata
  if not (count and info and isLoaded) then return "Addons loaded: unknown (this client has no addon list)" end
  local names = {}
  local ok = pcall(function()
    for i = 1, math.min(count(), 400) do
      local first = info(i)
      local name = type(first) == "table" and first.name or first
      if name and isLoaded(name) then
        local version = meta and meta(name, "Version")
        names[#names + 1] = (version and version ~= "") and (name .. " " .. tostring(version)) or tostring(name)
      end
    end
  end)
  if not ok then return "Addons loaded: unknown (reading the addon list failed)" end
  local shown = #names > MAX_ADDONS and (#names - MAX_ADDONS) or 0
  for _ = 1, shown do names[#names] = nil end
  return "Addons loaded (" .. (#names + shown) .. "): " .. table.concat(names, ", ") .. (shown > 0 and (", and " .. shown .. " more") or "")
end

-- What the player changed: an option still at its default is what the code assumes, so only the others are worth a line.
local function optionsLine()
  local defaults = A.NewDB().settings
  local keys = {}
  for key, value in pairs(A.db.settings or {}) do
    local kind = type(value)
    if (kind == "boolean" or kind == "number" or kind == "string") and value ~= defaults[key] then keys[#keys + 1] = key end
  end
  if #keys == 0 then return "Options: all at their defaults" end
  table.sort(keys)
  local parts = {}
  for _, key in ipairs(keys) do parts[#parts + 1] = key .. "=" .. tostring(A.db.settings[key]) end
  return "Options changed from the defaults: " .. table.concat(parts, ", ")
end

-- Errors this addon caught in itself since the game started (A.LogError); the game's own error window shows the rest.
local function errorLines()
  local log = A.errorLog or {}
  if #log == 0 then return { "Errors caught: none" } end
  local now = A.env.time and A.env.time() or nil
  local out = { "Errors caught (" .. #log .. "), newest last:" }
  for _, e in ipairs(log) do
    out[#out + 1] = "  " .. ((now and e.time) and ("[" .. ago(now - e.time) .. "] ") or "") .. e.where .. ": " .. e.text
      .. (e.count > 1 and (" (" .. e.count .. " times)") or "")
  end
  return out
end

function Debug.Lines()
  local lines = {}
  local function add(text) lines[#lines + 1] = text end

  local getMeta = (A.env.C_AddOns and A.env.C_AddOns.GetAddOnMetadata) or A.env.GetAddOnMetadata
  local version = getMeta and getMeta(ADDON, "Version") or "?"
  add("Auctionator To Go " .. tostring(version))
  if A.env.GetBuildInfo then
    local gameVersion, build, _, toc = A.env.GetBuildInfo()
    add("Game " .. tostring(gameVersion) .. " build " .. tostring(build) .. " interface " .. tostring(toc))
  end
  local now = A.env.time and A.env.time() or nil
  if now then
    local dateOk, text = pcall(function() return A.env.date and A.env.date("%Y-%m-%d %H:%M", now) or A.Format.DateTime(now) end)
    add("Report made: " .. (dateOk and text or tostring(now)))
  end
  if A.env.GetLocale then add("Locale: " .. tostring(A.env.GetLocale())) end
  local screenOk, width, height = false, nil, nil
  if A.env.GetPhysicalScreenSize then screenOk, width, height = pcall(A.env.GetPhysicalScreenSize) end
  local parent = A.env.UIParent
  local scale = parent and parent.GetEffectiveScale and parent:GetEffectiveScale()
  if (screenOk and width) or scale then
    add("Screen: " .. ((screenOk and width) and (width .. "x" .. height .. " pixels") or "size unknown")
      .. (scale and (string.format(", UI scale %.2f", scale)) or ""))
  end
  add(optionsLine())
  for _, line in ipairs(errorLines()) do add(line) end
  add(addonsLine())

  add("— Client APIs —")
  for _, def in ipairs(APIS) do
    local ok = false
    for _, path in ipairs(def[2]) do
      if resolve(path) ~= nil then ok = true; break end
    end
    add(def[1] .. ": " .. (ok and "ok" or "MISSING"))
  end

  add("— Prices —")
  if A.Adapter.Installed() then
    add("Auctionator: " .. (A.Adapter.IsReady() and "ready" or "NOT ready"))
  else
    add("Auctionator: not installed (optional: Auctionator To Go makes its own scan)")
  end
  add("Realm: " .. tostring(A.Adapter.Realm()))
  add("  the game's own names: realm " .. tostring(A.env.GetRealmName and A.env.GetRealmName()) .. ", faction "
    .. tostring(A.env.UnitFactionGroup and A.env.UnitFactionGroup("player")))
  local regional = A.env.RegionalUniqueNamesEnabled
  local rules = A.env.C_GameRules
  add("  unique names: " .. (regional and tostring(regional()) or "no such function")
    .. ", normalized realm " .. tostring(A.env.GetNormalizedRealmName and A.env.GetNormalizedRealmName())
    .. ", game rules " .. (rules and rules.IsGameRuleActive and A.env.Enum and A.env.Enum.GameRule and "found" or "not found")
    .. ", project " .. tostring(A.env.WOW_PROJECT_ID))
  -- Forever characters have a surname beside the first name, which is what tells two of one first name apart (no names in the report)
  local who = A.Tracker and A.Tracker.Identity and A.Tracker.Identity()
  add("Character: " .. (who == nil and "not known yet" or who.surname and "has a surname (kept with the first name)"
    or "no surname given by the game (named by its realm)"))
  add("Items priced: " .. A.Controller.pricedCount)
  add("History window: " .. A.Adapter.HistoryDays() .. " days")
  if A.Adapter.Viewing() then add("Viewing another Auction House: " .. A.Adapter.Viewing()) end
  local scan = A.Adapter.LastScan(A.Controller.newestDay)
  add("Last scan: " .. (scan.time and (A.Format.DateTime(scan.time) .. " (" .. tostring(scan.kind) .. ")") or "none"))
  add("Auto-scan: " .. (A.Get("autoScan") == false and "off" or "on")
    .. (A.AutoScan.last and (" (last check: " .. A.AutoScan.last .. ")") or ""))
  add(A.Export.DebugLine())
  for _, line in ipairs(A.Zygor.DebugLines()) do add(line) end
  add(A.ScanStore.DebugLine())
  add(A.Kept.DebugLine())
  for _, line in ipairs(A.Scanner.DebugLines()) do add(line) end
  for _, line in ipairs(A.UI.ScanTab.DebugLines()) do add(line) end
  for _, line in ipairs(A.UI.AHPanel.DebugLines()) do add(line) end
  for _, line in ipairs(A.UI.Graph.DebugLines()) do add(line) end
  for _, line in ipairs(A.AHBags.DebugLines()) do add(line) end
  for _, line in ipairs(A.UI.SiteNotice.DebugLines()) do add(line) end
  add(A.Community.DebugLine())
  add(A.CommunityMerge.DebugLine())
  add("Other Auction Houses kept by Auctionator or scanned here: " .. A.Adapter.OtherMarketCount())
  local scanFrame = A.AutoScan.Status()
  local scanName = scanFrame.mode == "full" and "full scan" or "browse scan"
  if scanFrame.state == "ok" and scanFrame.mode == "own" then
    add("Scanner: Auctionator To Go's own (no Auctionator)")
  elseif scanFrame.state == "ok" then
    add("Auctionator scan frame: ok (" .. scanName .. ")")
  elseif scanFrame.state == "not built" then
    add("Auctionator scan frame: not built yet (Auctionator makes it when the Auction House first opens)")
  elseif scanFrame.state == "unsupported" and scanFrame.mode == "own" then
    add("Scanner: MISSING (this client has no C_AuctionHouse.ReplicateItems; Auctionator To Go cannot scan)")
  elseif scanFrame.state == "unsupported" then
    add("Auctionator scan frame: MISSING the functions Auctionator To Go uses (" .. scanName .. ")")
  else
    add("Auctionator scan frame: MISSING (Auctionator not found)")
  end
  local depth = A.Depth.Status()
  if not A.Adapter.Installed() then
    add("Count at lowest price: ok (counted from the scans Auctionator To Go makes)")
  elseif depth == "ok" then
    add("Count at lowest price: ok (Auctionator To Go reads each scan Auctionator saves)")
  elseif depth == "waiting" then
    add("Count at lowest price: waiting for Auctionator to load its price database")
  else
    add("Count at lowest price: MISSING (no Auctionator.Database:ProcessScan to listen to; the At lowest column stays empty)")
  end

  add("— Auctionator To Go data —")
  local have, total = A.Items.Progress()
  add("Item names cached: " .. have .. " / " .. total)
  add("Ledger entries: " .. #A.db.ledger.entries)
  local chars = 0
  for _ in pairs(A.db.chars) do chars = chars + 1 end
  add("Characters tracked: " .. chars)
  local ext = 0
  for _ in pairs(A.db.history.items) do ext = ext + 1 end
  add("Items with long-term history: " .. ext)
  for _, line in ipairs(A.Market.DebugLines()) do add(line) end
  add("Items remembered for New finds: " .. A.Discovery.Count())
  add("Items with a count at their lowest price: " .. A.Depth.Count())
  for _, line in ipairs(A.Sold.DebugLines()) do add(line) end
  for _, line in ipairs(A.Alerts.DebugLines()) do add(line) end
  return lines
end

function Debug.Print()
  for _, line in ipairs(Debug.Lines()) do A.Print(line) end
end

-- The report in a window the player can copy from (see UI/DebugWindow.lua). If the window cannot be made, it goes to chat.
function Debug.Show()
  local window = A.UI and A.UI.DebugWindow
  -- In a code fence, so that a GitHub issue keeps the lines and their indentation; what is inside cannot end the fence early.
  local body = table.concat(Debug.Lines(), "\n"):gsub("```", "'''")
  local ok = window and pcall(window.Show, "Auctionator To Go diagnostics", "```\n" .. body .. "\n```")
  if not ok then Debug.Print() end
end

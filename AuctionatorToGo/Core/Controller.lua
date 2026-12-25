local ADDON, A = ...

-- The state and data layer behind the window: which items exist, their price
-- summaries, the current search / category / filters / sort, the selection.
-- It owns no widgets; the UI listens to its Bus events:
--   DATA_UPDATED, DATA_RELOADED, RESULTS_UPDATED, SELECTION_CHANGED
local Controller = {}
A.Controller = Controller

local CHUNK = 1500      -- most items summarised in one frame...
local BUDGET_MS = 6      -- ...and no more than this much time per frame
local SEARCH_DEBOUNCE = 0.12

local function defaults()
  return {
    text = "", category = nil, quality = nil, ownedOnly = false, recent = nil,
    minPrice = nil, maxPrice = nil, priceKey = nil, moved = nil,
    sortKey = "name", asc = true, selected = nil,
  }
end

Controller.state = defaults()
Controller.ready = false
Controller.ids, Controller.results, Controller.summaries = {}, {}, {}
Controller.newestDay, Controller.oldestDay = nil, nil
Controller.pricedCount = 0      -- items the player's own prices cover
Controller.communityCount = 0   -- items only the community price file covers (Data/Community.lua): shown, never kept

local index
local homeIndex           -- the player's own market's, kept while another one is viewed
local tree
local generation = 0
local scanStamp
local refreshQueued = false
local orderCache = {}     -- [sortKey .. direction] = all ids in that order

-- ---------------------------------------------------------------------------
-- Accessors
-- ---------------------------------------------------------------------------
-- The prices loaded but there are none for this realm: the Auction House has not been scanned here yet.
function Controller.NoPrices() return Controller.ready and #Controller.ids == 0 end
function Controller.NoPricesMessage()
  local viewed = A.Adapter.Viewing()
  if viewed then return "No saved prices for " .. viewed .. " could be read." end
  if A.Adapter.Installed() then
    return "Auctionator has not scanned the Auction House on this realm yet, so there are no prices to show. "
      .. "Visit an auctioneer to run its first scan."
  end
  return "The Auction House has not been scanned on this realm yet, so there are no prices to show. "
    .. "Open the Auction House and scan it: press Scan on the ATG tab, or type /atg scan there."
end

function Controller.Info(id) return A.Items.Get(id) end
function Controller.Summary(id) return Controller.summaries[id] end
function Controller.Owned(id) return A.Inventory.Totals()[id] or 0 end
function Controller.PriceOf(id)
  local s = Controller.summaries[id]
  return s and s.last or nil
end
function Controller.VendorOf(id)
  local info = A.Items.Get(id)
  return info and info.sell or nil
end
function Controller.LastScan() return A.Adapter.LastScan(Controller.newestDay) end
function Controller.Realm() return A.Adapter.Realm() end
function Controller.Today() return A.Adapter.Today() end
function Controller.Variants(id)
  local item = index and index.items[id]
  return item and item.keys or {}
end

-- onAH, atLowest, fromScan: how many were listed, how many of those at the lowest price (nil when unknown), and
-- whether both come from the scan that set the item's price. Auctionator To Go's record of that scan (Data/Depth.lua) is used
-- while its price is still the price shown for the item (the summaries are rebuilt after a scan only when the data
-- reloads). Otherwise only the listed count is known: Auctionator's count for its newest day, which is the most it saw
-- listed that day rather than at the last scan, so fromScan is false and the window shows it as approximate.
function Controller.Depth(id)
  local s = Controller.summaries[id]
  if not s then return nil, nil, false end
  local item = index and index.items[id]
  local key = item and (item.main or item.base or item.keys[1])
  if key and not A.Adapter.Viewing() then       -- (Depth holds the counts of the market being played)
    local price, atLow, total = A.Depth.Get(key)
    if price and price == s.last then return total, atLow, true end
  end
  return s.qty, nil, false
end

function Controller.CategoryTree()
  if not tree then tree = A.Categories.Build(A.env) end
  return tree
end

local function context()
  return { info = Controller.Info, summary = Controller.Summary, owned = Controller.Owned, depth = Controller.Depth }
end

-- The series shown for an item, the player's own series alone (nil when there is none) and whether the last price shown is the
-- community price file's: Adapter.DisplaySeries, which adds that file's days to the player's.
local function displaySeries(id)
  local item = index and index.items[id]
  if not item then return nil end
  return A.Adapter.DisplaySeries(item.main or item.base or item.keys[1])
end

-- The price of the player's own scans for an item, whatever the community price file says (nil when the player has none): for what is
-- saved about the item, like the price on the watch list.
function Controller.OwnPriceOf(id)
  local s = Controller.summaries[id]
  if not A.Adapter.Viewing() then
    if not s then return nil end
    if not s.community then return s.last end
  end
  -- while another market is viewed the index is that one's: the player's own key comes from their own index
  local from = index
  if A.Adapter.Viewing() then from = homeIndex end
  local item = from and from.items[id]
  local key = item and (item.main or item.base or item.keys[1])
  local own = key and A.Adapter.GetSeries(key)
  local newest = own and own.days[#own.days]
  return own and (own.last or (newest and newest.low)) or nil
end

-- An item only the community price file has is named for the list but not kept in the saved item facts (Data/Items.lua).
local viewedOnly = {}          -- ids met while viewing another market: their names may still arrive after switching back
A.Items.Volatile = function(id)
  local item = index and index.items[id]
  if A.Adapter.Viewing() then
    viewedOnly[id] = true
    return true
  end
  if item then return not item.own end
  return viewedOnly[id] == true
end

-- { live, ext, merged }: Auctionator's current window, Auctionator To Go's longer history, and both combined.
function Controller.Series(id)
  local live = displaySeries(id)
  local ext = not A.Adapter.Viewing() and A.History.Series(id) or nil
  if not live and not ext then return nil end
  return { live = live, ext = ext, merged = A.Stats.Merge(ext, live) }
end

-- ---------------------------------------------------------------------------
-- Searching
-- ---------------------------------------------------------------------------
-- All items in the current sort order, computed once per key/direction and then
-- reused: filtering preserves order, so typing never re-sorts 15,000 items.
local function masterOrder()
  local st = Controller.state
  local key = st.sortKey .. (st.asc and "+" or "-")
  local order = orderCache[key]
  if not order then
    order = {}
    for i, id in ipairs(Controller.ids) do order[i] = id end
    A.Search.Sort(order, st.sortKey, st.asc, context())
    orderCache[key] = order
  end
  return order
end

function Controller.InvalidateOrder() orderCache = {} end

function Controller.Refresh()
  local st = Controller.state
  local params = {
    text = st.text, category = st.category, quality = st.quality, ownedOnly = st.ownedOnly, recent = st.recent,
    minPrice = st.minPrice, maxPrice = st.maxPrice, moved = st.moved,
  }
  Controller.results = A.Search.Run(masterOrder(), params, context())
  A.Bus.Fire("RESULTS_UPDATED")
end

local function queueRefresh()
  if refreshQueued then return end
  refreshQueued = true
  A.After(SEARCH_DEBOUNCE, function()
    refreshQueued = false
    Controller.Refresh()
  end)
end

function Controller.SetSearchText(text)
  Controller.state.text = text or ""
  queueRefresh()
end

function Controller.SetCategory(node)
  Controller.state.category = node
  Controller.Refresh()
end

function Controller.SetQuality(quality)
  Controller.state.quality = quality
  Controller.Refresh()
end

function Controller.SetOwnedOnly(on)
  Controller.state.ownedOnly = on and true or false
  Controller.Refresh()
end

function Controller.SetRecent(days)
  Controller.state.recent = days
  Controller.Refresh()
end

A.Bus.On("INVENTORY_UPDATED", function()
  if Controller.state.sortKey == "owned" or Controller.state.ownedOnly then
    Controller.InvalidateOrder()
    queueRefresh()
  end
end)

-- A scan Auctionator To Go recorded can change the market counts, which matter when the list is sorted by them.
A.Bus.On("DEPTH_UPDATED", function()
  local key = Controller.state.sortKey
  if key == "onah" or key == "atmin" then
    Controller.InvalidateOrder()
    queueRefresh()
  end
end)

-- Names arrive in batches while the item cache fills. Re-sorting by name is the
-- expensive part, so it happens at most every few seconds, and only when the
-- names can change what is on screen.
local namesQueued = false
A.Bus.On("ITEM_NAMES_UPDATED", function()
  if namesQueued then return end
  namesQueued = true
  A.After(2, function()
    namesQueued = false
    local st = Controller.state
    if st.text ~= "" or st.sortKey == "name" then
      Controller.InvalidateOrder()
      Controller.Refresh()
    end
  end)
end)

-- key names the choice in the UI so the widget can be put back in step with the state.
function Controller.SetPriceRange(minCopper, maxCopper, key)
  local st = Controller.state
  st.minPrice, st.maxPrice, st.priceKey = minCopper, maxCopper, key
  Controller.Refresh()
end

function Controller.SetMoved(direction)
  Controller.state.moved = direction
  Controller.Refresh()
end

function Controller.SetSort(key, ascending)
  Controller.state.sortKey, Controller.state.asc = key, ascending and true or false
  Controller.Refresh()
end

function Controller.ClearFilters()
  local st = Controller.state
  st.text, st.category, st.quality, st.ownedOnly, st.recent = "", nil, nil, false, nil
  st.minPrice, st.maxPrice, st.priceKey, st.moved = nil, nil, nil, nil
  Controller.Refresh()
end

function Controller.Select(id)
  Controller.state.selected = id
  if id then A.History.MarkViewed(id) end
  A.Bus.Fire("SELECTION_CHANGED", id)
end

-- ---------------------------------------------------------------------------
-- Loading
-- ---------------------------------------------------------------------------
local function sortedIDs(items)
  local ids = {}
  for id in pairs(items) do ids[#ids + 1] = id end
  table.sort(ids)
  return ids
end

function Controller.Reload()
  generation = generation + 1
  local gen = generation
  if A.Deals then A.Deals.Cancel() end
  Controller.summaries, Controller.newestDay, Controller.oldestDay, Controller.pricedCount = {}, nil, nil, 0
  Controller.communityCount = 0
  Controller.InvalidateOrder()

  if not A.Adapter.IsReady() then
    Controller.ready = false
    Controller.ids, Controller.results, index = {}, {}, nil
    A.Bus.Fire("DATA_UPDATED")
    A.Bus.Fire("RESULTS_UPDATED")
    return
  end

  index = A.Adapter.BuildIndex()
  if not A.Adapter.Viewing() then homeIndex = index end
  Controller.ids = sortedIDs(index.items)
  Controller.ready = true
  scanStamp = A.Adapter.LastScan().time

  local ids = Controller.ids
  A.Items.EnsureAll(ids, function(done, total)
    if gen ~= generation or done ~= total then return end
    A.Categories.Count(Controller.CategoryTree(), ids, Controller.Info)
    A.Bus.Fire("DATA_UPDATED")
  end)

  local today = A.Adapter.Today()
  local i = 1
  local function step()
    if gen ~= generation then return end
    local first = (i == 1)
    i = A.RunBudgeted(i, #ids, CHUNK, BUDGET_MS, function(k)
      local id = ids[k]
      local series, own, tookLast = displaySeries(id)
      local s = A.Stats.Summarize(series, today)
      if s then
        if series ~= own then          -- the community price file added to it, or is all there is
          s.community, s.communityPrice = true, tookLast or nil
          local days = own and own.days
          if days and #days > 0 then s.ownFirst, s.ownLast = days[1].day, days[#days].day end
        end
        if own then
          Controller.pricedCount = Controller.pricedCount + 1
        else
          Controller.communityCount = Controller.communityCount + 1
        end
        Controller.summaries[id] = s
        -- the newest and oldest day are the player's own: they say what the player's scans cover (the status, the first-seen days)
        local first, last = A.Stats.OwnDays(s)
        if last and (not Controller.newestDay or last > Controller.newestDay) then Controller.newestDay = last end
        if first and (not Controller.oldestDay or first < Controller.oldestDay) then Controller.oldestDay = first end
      end
    end)
    if i <= #ids then
      if first then Controller.Refresh() end    -- show the list as soon as the first chunk is in
      A.After(0, step)
    else
      Controller.InvalidateOrder()
      Controller.Refresh()
      A.Bus.Fire("DATA_UPDATED")
      A.Bus.Fire("DATA_RELOADED")
    end
  end
  if #ids == 0 then
    Controller.Refresh()
    A.Bus.Fire("DATA_UPDATED")
    A.Bus.Fire("DATA_RELOADED")
  else
    step()
  end
end

-- Show another Auction House's saved prices (nil: the one being played again).
function Controller.View(market)
  local before = A.Adapter.Viewing()
  A.Adapter.View(market)
  if A.Adapter.Viewing() ~= before then Controller.Reload() end
end

-- Reload when Auctionator has scanned since we last looked (or we never loaded).
function Controller.CheckForNewData(force)
  if force or not Controller.ready or A.Adapter.LastScan().time ~= scanStamp then
    Controller.Reload()
  end
end

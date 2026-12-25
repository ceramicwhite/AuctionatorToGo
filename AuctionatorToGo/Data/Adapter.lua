local ADDON, A = ...

-- The only file that knows how Auctionator stores its data. Everything here is
-- read-only: Auctionator To Go never writes into Auctionator's tables. Only
-- Auctionator.API.v1 is a promised-stable interface and it exposes just the
-- last price, so the saved tables are read directly and this module is the one
-- place to fix if Auctionator changes its format.
--
-- Auctionator is optional. Prices come from Auctionator's database when it is installed, and from the extra sources (the
-- optional Zygor scan, Data/Zygor.lua, and this addon's own scan, Data/ScanStore.lua) either way: each has Keys(),
-- Series(key) and LastScan(), and is merged into Auctionator's series day by day. With no Auctionator at all the extra sources
-- are all there is, and there is nothing to wait for.
local Adapter = {}
A.Adapter = Adapter

local floor = math.floor

local function E() return A.env end

local function auctionator()
  local a = E().Auctionator
  if type(a) == "table" then return a end
end

-- ---------------------------------------------------------------------------
-- Readiness and access
-- ---------------------------------------------------------------------------
function Adapter.RealmData()
  local a = auctionator()
  if a and type(a.Database) == "table" and type(a.Database.db) == "table" then
    return a.Database.db
  end
  local all = E().AUCTIONATOR_PRICE_DATABASE
  local realm = a and a.State and a.State.CurrentRealm
  if type(all) == "table" and realm and type(all[realm]) == "table" then
    return all[realm]
  end
  return nil
end

-- Auctionator is installed (and enabled: its table exists by the time this addon loads, which it does after Auctionator).
function Adapter.Installed()
  return auctionator() ~= nil
end

-- The extra sources of prices, in the order they are merged: each { name, Keys, Series, LastScan }.
local SOURCES = { "Zygor", "ScanStore", "Kept" }
function Adapter.Sources()
  local out = {}
  for _, name in ipairs(SOURCES) do
    if A[name] then out[#out + 1] = A[name] end
  end
  return out
end

-- With Auctionator installed, ready once its database has loaded. Without it there is nothing to wait for.
function Adapter.IsReady()
  local a = auctionator()
  if not a then return true end
  if not (type(a.State) == "table" and a.State.Loaded) then return false end
  return Adapter.RealmData() ~= nil
end

local GAME_RULES = { { "PvPRuleset", "PvP" }, { "RPRuleset", "RP" }, { "HardcoreRuleset", "HC" } }

-- The realm as Auctionator names it, for a game with no Auctionator, so that prices stay in the same market whether or not Auctionator
-- is installed, and the saved-file copy names the same one. What is known of the names comes from the player's own client:
--  * WoW: Forever: a debug report from it reads "realm , faction Horde" (GetRealmName() is EMPTY there) next to Auctionator's own "Realm:
--    PvP Horde". Where character names are unique the Auction House is shared by ruleset, so the market is named for the ruleset
--    (PvP, RP, HC or PvE, as Auctionator's GetRegionalRulesetName finds it) and the faction. Where the game does have a realm name,
--    that name and the faction are used instead (Source_LegacyAH's formula, which the Classic clients use).
--  * Retail (Source_ModernAH's): the ruleset where character names are unique, otherwise the first of the connected realms in sorted
--    order (a realm that is not connected is its own).
-- Returns the name, and whether it can be trusted: early in the load the game has no faction (or no normalized realm name), and
-- until it has, this is the name without it and is not remembered. nil when the game gives nothing to name it by.

-- PvP, RP, HC or PvE, or nil where the game has no rulesets to ask about.
local function ruleset()
  local env = E()
  local rules = env.C_GameRules
  local enum = env.Enum and env.Enum.GameRule
  if not (rules and rules.IsGameRuleActive and enum) then return nil end
  for _, rule in ipairs(GAME_RULES) do
    if enum[rule[1]] ~= nil and rules.IsGameRuleActive(enum[rule[1]]) then return rule[2] end
  end
  return "PvE"
end

local function regionalNames()
  local env = E()
  return env.RegionalUniqueNamesEnabled ~= nil and env.RegionalUniqueNamesEnabled() and true or false
end

local function retailRealm()
  local env = E()
  if regionalNames() then
    local name = ruleset()
    if name then return name, true end
  end
  local normalized = env.GetNormalizedRealmName and env.GetNormalizedRealmName()
  if normalized == "" then normalized = nil end
  if not normalized then
    local plain = env.GetRealmName and env.GetRealmName()
    if plain == "" then plain = nil end
    return plain, false
  end
  local connected = env.GetAutoCompleteRealms and env.GetAutoCompleteRealms()
  if type(connected) == "table" and #connected > 0 then
    local sorted = {}
    for i, name in ipairs(connected) do sorted[i] = name end
    table.sort(sorted)
    return sorted[1], true
  end
  return normalized, true
end

local function gameRealm()
  local env = E()
  if env.WOW_PROJECT_ID ~= nil and env.WOW_PROJECT_ID == env.WOW_PROJECT_MAINLINE then return retailRealm() end
  local name = regionalNames() and ruleset() or nil
  if not name then
    name = env.GetRealmName and env.GetRealmName()
    if name == "" then name = nil end
  end
  local faction = env.UnitFactionGroup and env.UnitFactionGroup("player")
  if name and faction then return name .. " " .. faction, true end
  return name, false
end

local realmName          -- gameRealm's answer once it can be trusted: it is asked for once per item otherwise

function Adapter.Realm()
  local a = auctionator()
  local realm = a and a.State and a.State.CurrentRealm
  if realm then return realm end
  if realmName then return realmName end
  local name, trusted = gameRealm()
  if trusted then realmName = name end
  return name
end

-- The market's name, only once it is settled: Auctionator's own, or the one the game gave in full (Realm() also answers early in the load
-- with a name that has no faction yet, which is not the market). nil until then. For what is filed under the market and would be lost
-- to the real one if it went under the early name (Tracker/History.lua).
function Adapter.SettledRealm()
  local a = auctionator()
  local realm = a and a.State and a.State.CurrentRealm
  if realm then return realm end
  if not realmName then Adapter.Realm() end         -- asks the game again, and remembers a full answer
  return realmName
end

function Adapter.HistoryDays()
  local a = auctionator()
  if not a then return tonumber(A.Get("scanKeepDays")) or 21 end      -- no Auctionator: the player's own setting
  local config = a.Config
  if config and config.Get and config.Options and config.Options.PRICE_HISTORY_DAYS then
    local ok, value = pcall(config.Get, config.Options.PRICE_HISTORY_DAYS)
    if ok and tonumber(value) then return tonumber(value) end
  end
  return 21
end

-- ---------------------------------------------------------------------------
-- Keys
-- ---------------------------------------------------------------------------
-- "123" plain, "g:123:200" gear at item level 200, "gr:123:of Bear" legacy
-- suffix gear. Pet keys ("p:...") and anything else are not items we index.
function Adapter.ParseKey(key)
  if type(key) ~= "string" then return nil end
  local plain = key:match("^(%d+)$")
  if plain then return tonumber(plain), nil end
  local gid, ilvl = key:match("^g:(%d+):(%d+)$")
  if gid then return tonumber(gid), "g:" .. ilvl end
  local rid, suffix = key:match("^gr:(%d+):(.+)$")
  if rid then return tonumber(rid), "gr:" .. suffix end
  return nil
end

-- Every price key there is data for, once each, in no order: Auctionator's, and any the extra sources have added (the optional
-- Zygor scan and this addon's own scan). Nothing while Auctionator is installed but its database is not loaded yet. These are the
-- player's OWN prices: what is saved or sent (Core/Export.lua, Tracker/History.lua, the scan counts) reads these and GetSeries,
-- never the display-only ones below.
function Adapter.Keys()
  local out, seen = {}, {}
  local realm = Adapter.RealmData()
  if not realm and Adapter.Installed() then return out end
  for key, value in pairs(realm or {}) do
    if type(value) == "table" and Adapter.ParseKey(key) then
      out[#out + 1] = key
      seen[key] = true
    end
  end
  for _, source in ipairs(Adapter.Sources()) do
    for _, key in ipairs(source.Keys()) do
      if not seen[key] and Adapter.ParseKey(key) then
        out[#out + 1] = key
        seen[key] = true
      end
    end
  end
  return out
end

-- The keys to SHOW: the player's own and, after them, the ones only the community price file has (Data/Community.lua), once each.
-- Also how many of them are the player's own (the first ones). Only what is displayed asks this, never what is saved.
function Adapter.DisplayKeys()
  if Adapter.Viewing() then
    local out = Adapter.ViewKeys()
    return out, #out
  end
  local out = Adapter.Keys()
  local ownCount = #out
  local community = A.Community
  if community then
    local seen = {}
    for _, key in ipairs(out) do seen[key] = true end
    for _, key in ipairs(community.Keys()) do
      if not seen[key] and Adapter.ParseKey(key) then
        out[#out + 1] = key
        seen[key] = true
      end
    end
  end
  return out, ownCount
end

-- index.items[itemID] = { keys = {base first, then variants sorted}, base = "123"|nil, main = the player's own representative key|nil, own = true when the player's own prices have
-- one of its keys (an item with none is one only the community price file knows) }. For the item list, so it is the display keys.
function Adapter.BuildIndex()
  local index = { items = {}, count = 0 }
  local keys, ownCount = Adapter.DisplayKeys()
  for i, key in ipairs(keys) do
    local id, variant = Adapter.ParseKey(key)
    local item = index.items[id]
    if not item then
      item = { keys = {}, base = nil }
      index.items[id] = item
      index.count = index.count + 1
    end
    if i <= ownCount then
      item.own = true
      if not variant then item.ownBase = key
      elseif not item.ownVariant or key < item.ownVariant then item.ownVariant = key end
    end
    item.keys[#item.keys + 1] = key
    if not variant then item.base = key end
  end
  for _, item in pairs(index.items) do
    -- the key the item is shown and judged by: the player's own where there is one, so that a plain item only the community has
    -- never takes the place of a version the player has seen
    item.main = item.ownBase or item.ownVariant
    if #item.keys > 1 then
      local base = item.base
      table.sort(item.keys, function(a, b)
        if a == base then return b ~= base end
        if b == base then return false end
        return a < b
      end)
    end
  end
  return index
end

-- ---------------------------------------------------------------------------
-- Price series
-- ---------------------------------------------------------------------------
local function dayValue(t, day)
  if type(t) ~= "table" then return nil end
  local v = t[tostring(day)]
  if v == nil then v = t[day] end
  return v
end

-- { key, last, days = { {day, low, high, qty}... ascending } } from Auctionator's own tables.
-- Auctionator only stores "l" on days where the low differs from "h", so the
-- daily low is l[day] or h[day]. "a" is missing in databases from before
-- December 2020.
local function auctionatorSeries(key, data)
  local realm = data or Adapter.RealmData()
  local entry = realm and realm[key]
  if type(entry) ~= "table" then return nil end

  local seen, days = {}, {}
  for _, source in ipairs({ entry.h, entry.l }) do
    if type(source) == "table" then
      for dayKey in pairs(source) do
        local day = tonumber(dayKey)
        if day and not seen[day] then
          seen[day] = true
          days[#days + 1] = day
        end
      end
    end
  end
  table.sort(days)

  if #days == 0 and entry.m == nil then return nil end

  local out = {}
  for i, day in ipairs(days) do
    local high = dayValue(entry.h, day)
    local low = dayValue(entry.l, day) or high
    out[i] = { day = day, low = low, high = high or low, qty = dayValue(entry.a, day) }
  end
  return { key = key, last = entry.m, days = out }
end

local function lastDayOf(series)
  if series.lastDay then return series.lastDay end          -- (the community price file says the day of its last price)
  local d = series.days[#series.days]
  return d and d.day or -1
end

-- When Auctionator's newest scan (browse or full) was made, or nil.
function Adapter.OwnScanTime()
  local a = auctionator()
  local state = E().AUCTIONATOR_SAVEDVARS or (a and a.SavedState)
  if type(state) ~= "table" then return nil end
  local newest = math.max(tonumber(state.TimeOfLastBrowseScan) or 0, tonumber(state.TimeOfLastReplicateScan) or 0,
    tonumber(state.TimeOfLastGetAllScan) or 0)
  return newest > 0 and newest or nil
end

-- Two series of one key as one: what has been merged so far and one more source's. A day both have takes the lowest low, the
-- highest high and the larger quantity, which is what a second scan on a day does to Auctionator's own record. The last price is
-- the one with the later day; on the same day, the one from the scan that was made last (`extraNewer`: the source's scan was
-- made after the newest of the scans behind `own`), and the second thing returned says whether it was the source's. Auctionator keeps no time per item, only for its scans as a whole, so a
-- browse scan that did not cover this item still counts as later than Zygor's scan of it: the tie can then go to the older
-- price of the two. That needs a same-day tie and a partial scan, and costs hours, not days.
local function merge(own, extra, extraNewer)
  local byDay, order = {}, {}
  for _, source in ipairs({ own, extra }) do
    for _, d in ipairs(source.days) do
      local m = byDay[d.day]
      if not m then
        byDay[d.day] = { day = d.day, low = d.low, high = d.high, qty = d.qty }
        order[#order + 1] = d.day
      else
        m.low, m.high = math.min(m.low, d.low), math.max(m.high, d.high)
        if d.qty and (not m.qty or d.qty > m.qty) then m.qty = d.qty end
      end
    end
  end
  table.sort(order)
  local days = {}
  for i, day in ipairs(order) do days[i] = byDay[day] end
  local last, took = own.last, false
  local ownDay, extraDay = lastDayOf(own), lastDayOf(extra)
  if last == nil or extraDay > ownDay or (extraDay == ownDay and extraNewer) then    -- (the same day: whichever scan was made last)
    if extra.last ~= nil or last == nil then last, took = extra.last, extra.last ~= nil end
  end
  return { key = own.key, last = last, days = days }, took
end

-- The newest day Auctionator itself has a price for the key (Zygor's days not counted), or nil.
function Adapter.OwnLastDay(key)
  local realm = Adapter.RealmData()
  local entry = realm and realm[key]
  if type(entry) ~= "table" or type(entry.h) ~= "table" then return nil end
  local newest
  for dayKey in pairs(entry.h) do
    local day = tonumber(dayKey)
    if day and (not newest or day > newest) then newest = day end
  end
  return newest
end

-- Auctionator's series for the key, with the days of each extra source (Zygor's, this addon's own scan) merged in where it has any, and
-- when the newest scan behind it was made.
local function ownSeries(key)
  local series = auctionatorSeries(key)
  local when = series and (Adapter.OwnScanTime() or 0) or 0    -- when the newest scan behind `series` was made
  for _, name in ipairs(SOURCES) do               -- (not Adapter.Sources(): this runs once per item, tens of thousands of times)
    local source = A[name]
    local extra = source and source.Series(key)
    if extra then
      local at = source.LastScan() or 0
      series = series and (merge(series, extra, at > when)) or extra
      when = math.max(when, at)
    end
  end
  return series, when
end

-- The player's OWN series for the key (see Keys): what the saved-file copy and the long-term history are made of.
function Adapter.GetSeries(key)
  return (ownSeries(key))
end

-- A series whose last price is missing has its newest day's low as its price (as Data/Stats.lua reads it); made explicit so that
-- merging can tell whose price is newer.
local function priced(series)
  local newest = series.days[#series.days]
  if series.last ~= nil or not newest then return series end
  return { key = series.key, last = newest.low, lastDay = series.lastDay, days = series.days }
end

-- The series to SHOW for the key: the player's own with the community price file's days merged in (the same day-by-day rule as the
-- extra sources: the lowest low, the highest high, the larger quantity), and the last price of whichever is of a later day.
-- Returns it, the player's own series alone (nil when the player has none) and whether the last price shown is the community's.
-- Nothing that is saved or sent may call this: tests/test_community_display.lua fences who does.
function Adapter.DisplaySeries(key)
  if Adapter.Viewing() then
    local series = Adapter.ViewSeries(key)
    return series, series, false
  end
  local own, when = ownSeries(key)
  local community = A.Community
  local extra = community and community.Series(key)
  if not extra then return own, own, false end
  if not own then return extra, nil, true end
  local mine, theirs = priced(own), priced(extra)
  local merged, took = merge(mine, theirs, (community.LastScan() or 0) > when)
  merged.lastDay = lastDayOf(took and theirs or mine)    -- the day the price shown was seen
  return merged, own, took
end

-- ---------------------------------------------------------------------------
-- The other Auction Houses
-- ---------------------------------------------------------------------------
local unpacked = {}          -- [market] = { raw = the string it came from, data = table|false }: kept for the session, never saved

-- Auctionator keeps every market in one saved table, the ones not being played packed as CBOR strings. They are unpacked into a
-- table of our own: Auctionator's is never written to. Unpacking a big market takes the game a noticeable moment, so only one is
-- unpacked per call (`budget.left`); the second thing returned says this one has to wait for the next.
local function marketData(market, raw, budget)
  if type(raw) ~= "string" then return type(raw) == "table" and raw or nil end
  local hit = unpacked[market]
  if not hit or hit.raw ~= raw then
    if budget.left <= 0 then return nil, true end
    budget.left = budget.left - 1
    local env, ok, data = E(), false, nil
    if env.C_EncodingUtil then
      ok, data = pcall(env.C_EncodingUtil.DeserializeCBOR, raw)
    elseif env.LibStub then
      ok, data = pcall(function() return env.LibStub("LibCBOR-1.0"):Deserialize(raw) end)
    end
    if not (ok and type(data) == "table") and A.LogError then
      A.LogError("Adapter.OtherMarkets", market .. ": " .. tostring(data or "no CBOR reader"))
    end
    hit = { raw = raw, data = ok and type(data) == "table" and data or false }
    unpacked[market] = hit
  end
  return hit.data or nil
end

-- The markets on file but the one being played, by name (nothing is unpacked).
function Adapter.Markets()
  local here, seen, out = Adapter.SettledRealm(), {}, {}
  if not here then return out end
  local function add(market)
    if market and market ~= here and market ~= "__dbversion" and not seen[market] then
      seen[market] = true
      out[#out + 1] = market
    end
  end
  for market in pairs(E().AUCTIONATOR_PRICE_DATABASE or {}) do add(market) end
  local scan = A.db and A.db.scan
  for bucket in pairs(type(scan) == "table" and type(scan.realms) == "table" and scan.realms or {}) do
    add(type(bucket) == "string" and bucket:match("^.- %- (.+)$") or nil)
  end
  table.sort(out)
  return out
end

-- How many of them there are (for /atg debug).
function Adapter.OtherMarketCount() return #Adapter.Markets() end

-- ---------------------------------------------------------------------------
-- Viewing another Auction House
-- ---------------------------------------------------------------------------
-- DisplayKeys and DisplaySeries answer for this market while it is set. Only what is shown: Keys and GetSeries stay the player's
-- own market's. Kept for the session only.
local viewing

function Adapter.View(market)
  if market == Adapter.SettledRealm() then market = nil end
  viewing = market
end

function Adapter.Viewing() return viewing end

local function viewData()
  local data = marketData(viewing, (E().AUCTIONATOR_PRICE_DATABASE or {})[viewing], { left = 1 })
  return data
end

-- The own scan's saved items for the viewed market, one table per faction bucket that names it.
local function viewScans()
  local out, scan = {}, A.db and A.db.scan
  for bucket, items in pairs(type(scan) == "table" and type(scan.realms) == "table" and scan.realms or {}) do
    if type(bucket) == "string" and bucket:match("^.- %- (.+)$") == viewing and type(items) == "table" then out[#out + 1] = items end
  end
  return out
end

function Adapter.ViewKeys()
  local out, seen = {}, {}
  local function add(key)
    if not seen[key] and Adapter.ParseKey(key) then
      seen[key] = true
      out[#out + 1] = key
    end
  end
  for key, value in pairs(viewData() or {}) do
    if type(value) == "table" then add(key) end
  end
  for _, items in ipairs(viewScans()) do
    for key in pairs(items) do add(key) end
  end
  return out
end

function Adapter.ViewSeries(key)
  local data = viewData()
  local series = data and auctionatorSeries(key, data)
  for _, items in ipairs(viewScans()) do
    local extra = items[key] and A.Export.Unpack(items[key])
    if extra then
      extra.key = key
      series = series and (merge(priced(series), priced(extra))) or extra
    end
  end
  return series
end

-- What the key cost on every market but the one being played, cheapest first: { { market, price, qty, age (days), day } }, from
-- Auctionator's database and this addon's own scans (the later day where both have a market; on the same day Auctionator's, since
-- its table is only loaded while it is installed, and the own scanner does not run then). `day` is -1 and `age` nil where only a
-- last price is kept. The second thing returned is true while packed markets are still waiting: ask again next frame.
function Adapter.OtherMarkets(key)
  local home, today, found = Adapter.SettledRealm(), Adapter.Today(), {}
  local here = viewing or home
  local budget, pending = { left = 1 }, false
  if not home then return {} end
  local function add(market, series)
    local s = series and A.Stats.Summarize(series, today)
    if not s then return end
    local day = s.lastDay or -1
    if not found[market] or day > found[market].day then
      found[market] = { market = market, price = s.last, qty = s.qty, age = s.ageDays, day = day }
    end
  end
  if viewing then add(home, (ownSeries(key))) end      -- the market being played is one of the others now
  for market, raw in pairs(E().AUCTIONATOR_PRICE_DATABASE or {}) do
    if market ~= here and not (viewing and market == home) and market ~= "__dbversion" then
      local data, later = marketData(market, raw, budget)
      pending = pending or later or false
      if data then add(market, auctionatorSeries(key, data)) end
    end
  end
  local scan = A.db and A.db.scan
  for bucket, items in pairs(type(scan) == "table" and type(scan.realms) == "table" and scan.realms or {}) do
    local market = type(bucket) == "string" and bucket:match("^.- %- (.+)$")
    if market and market ~= here and not (viewing and market == home) and type(items) == "table" and items[key] then add(market, A.Export.Unpack(items[key])) end
  end
  local out = {}
  for _, row in pairs(found) do out[#out + 1] = row end
  table.sort(out, function(a, b) if a.price ~= b.price then return a.price < b.price end return a.market < b.market end)
  return out, pending
end

-- ---------------------------------------------------------------------------
-- Time
-- ---------------------------------------------------------------------------
local function day0()
  local a = auctionator()
  local constants = a and a.Constants
  if constants and constants.SCAN_DAY_0 then return constants.SCAN_DAY_0 end
  local timeFn = E().time or os.time
  return timeFn({ year = 2020, month = 1, day = 1, hour = 0 })
end

function Adapter.DayToTime(day) return day0() + day * 86400 end
function Adapter.TimeToDay(t) return floor((t - day0()) / 86400) end

function Adapter.Today()
  local timeFn = E().time or os.time
  return Adapter.TimeToDay(timeFn())
end

-- Newest scan Auctionator recorded. `newestDay` (optional) is the newest day
-- present in the price data, used when no scan timestamp survives.
function Adapter.LastScan(newestDay)
  local a = auctionator()
  local state = E().AUCTIONATOR_SAVEDVARS or (a and a.SavedState)
  local browse, full
  if type(state) == "table" then
    browse = tonumber(state.TimeOfLastBrowseScan)
    local replicate = tonumber(state.TimeOfLastReplicateScan)
    local getAll = tonumber(state.TimeOfLastGetAllScan)
    full = math.max(replicate or 0, getAll or 0)
    if full == 0 then full = nil end
  end
  local result = { browse = browse, full = full }
  if browse or full then
    if (full or 0) >= (browse or 0) then
      result.time, result.kind = full, "full"
    else
      result.time, result.kind = browse, "browse"
    end
  elseif newestDay then
    result.time, result.kind = Adapter.DayToTime(newestDay), "data"
  end
  -- the extra sources' scans (Zygor's, this addon's own) count when one of them is the newest
  for _, source in ipairs(Adapter.Sources()) do
    local at = source.LastScan()
    if at then
      result[source.name] = at
      if not result.time or at > result.time then result.time, result.kind = at, source.name end
    end
  end
  return result
end

-- ---------------------------------------------------------------------------
-- Other Auctionator data
-- ---------------------------------------------------------------------------
-- Auctions the player posted (not sales): { {time, price, quantity, bidPrice} } oldest first.
function Adapter.PostingHistory(itemID)
  local history = E().AUCTIONATOR_POSTING_HISTORY
  local out = {}
  if type(history) ~= "table" then return out end
  for key, rows in pairs(history) do
    if type(rows) == "table" and Adapter.ParseKey(key) == itemID then
      for _, row in ipairs(rows) do
        if type(row) == "table" and row.time then
          out[#out + 1] = { time = row.time, price = row.price, quantity = row.quantity, bidPrice = row.bidPrice }
        end
      end
    end
  end
  table.sort(out, function(x, y) return x.time < y.time end)
  return out
end

-- Every posting for every item: { {itemID, time, price, quantity, bidPrice} } oldest first.
function Adapter.AllPostings()
  local history = E().AUCTIONATOR_POSTING_HISTORY
  local out = {}
  if type(history) ~= "table" then return out end
  for key, rows in pairs(history) do
    local itemID = type(rows) == "table" and Adapter.ParseKey(key)
    if itemID then
      for _, row in ipairs(rows) do
        if type(row) == "table" and row.time and row.price then
          out[#out + 1] = {
            itemID = itemID, time = row.time, price = row.price,
            quantity = row.quantity or 1, bidPrice = row.bidPrice,
          }
        end
      end
    end
  end
  table.sort(out, function(x, y)
    if x.time ~= y.time then return x.time < y.time end
    return x.itemID < y.itemID
  end)
  return out
end

function Adapter.ShoppingLists()
  local lists = E().AUCTIONATOR_SHOPPING_LISTS
  local out = {}
  if type(lists) ~= "table" then return out end
  for _, list in ipairs(lists) do
    if type(list) == "table" and type(list.name) == "string" then
      local items = {}
      for _, term in ipairs(type(list.items) == "table" and list.items or {}) do
        if type(term) == "string" then items[#items + 1] = term end
      end
      out[#out + 1] = { name = list.name, items = items }
    end
  end
  return out
end

-- Shopping list entries are Auctionator advanced-search strings:
-- `"Exact Name";category;minilvl;...` (fields separated by ';').
function Adapter.ParseSearchTerm(term)
  local query = (tostring(term or ""):match("^([^;]*)")) or ""
  local quoted = query:match('^"(.*)"$')
  if quoted then return { query = quoted, exact = true } end
  return { query = query, exact = false }
end

-- Auctionator's saved recent searches (its Shopping tab and its item-link search write them), newest first, as plain search text:
-- quotes and advanced-search filters are dropped, and a search that is only filters (a category, a price) has no text and is
-- left out.
function Adapter.RecentSearches()
  local saved = E().AUCTIONATOR_RECENT_SEARCHES
  local out = {}
  if type(saved) ~= "table" then return out end
  for _, term in ipairs(saved) do
    if type(term) == "string" then
      local query = Adapter.ParseSearchTerm(term).query
      if query ~= "" then out[#out + 1] = query end
    end
  end
  return out
end

-- The plain search text of every term in the Auctionator shopping lists, in list order.
function Adapter.ShoppingTerms()
  local out = {}
  for _, list in ipairs(Adapter.ShoppingLists()) do
    for _, term in ipairs(list.items) do
      local query = Adapter.ParseSearchTerm(term).query
      if query ~= "" then out[#out + 1] = query end
    end
  end
  return out
end

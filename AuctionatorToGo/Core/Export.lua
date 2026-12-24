local ADDON, A = ...

-- A copy of Auctionator's prices for the website. When the game saves (logging out or /reload) the
-- whole market is written into this addon's own saved file as a compact block, so one file is all a player
-- uploads. The block is made at PLAYER_LOGOUT and replaced each time; if Auctionator's data is not loaded at
-- that moment the previous block is kept, never wiped.
--
-- ATG_DB.export = {
--   format = 1, generatedAt = <unix>, addon = "2.10.0", realm = "...", faction = "Horde"|"Alliance"|nil,
--   character = "Name-Realm", house = nil (reserved: "faction" | "neutral"), today = <Auctionator day>, lastScan = <unix>,
--   market = { ["19019"] = "last|day,low,high,qty;day,low,high,qty", ["g:123:200"] = "..." },
-- }
-- A price list is one string, not nested tables: far smaller in the file and quick for the game to load.
local Export = {}
A.Export = Export

Export.FORMAT = 1
Export.MAX_PRICE, Export.MAX_QTY, Export.MAX_DAY = 100000000000, 10000000, 7305   -- the website's limits (docs/export-contract.md)
Export.last = nil   -- what the most recent build found: { items, skipped, at } or { error }

local function whole(v)
  return string.format("%.0f", v)
end

-- series = { last, days = { {day, low, high, qty} ... } } (see Adapter.GetSeries) -> "last|day,low,high,qty;..."
function Export.Pack(series)
  local parts = {}
  for i, d in ipairs(series.days or {}) do
    parts[i] = whole(d.day) .. "," .. whole(d.low) .. "," .. whole(d.high or d.low) .. "," .. (d.qty and whole(d.qty) or "")
  end
  return (series.last and whole(series.last) or "") .. "|" .. table.concat(parts, ";")
end

-- The inverse of Pack: "last|day,low,high,qty;..." -> { last, days }, or nil when the text is not one. Data/Zygor.lua keeps
-- what it copied in this form.
-- Text the website would refuse is refused here too (docs/export-contract.md: days ascending, low <= high, and the limits), so
-- a damaged copy cannot reach the file.
function Export.Unpack(text)
  if type(text) ~= "string" then return nil end
  local last, rest = text:match("^([^|]*)|(.*)$")
  if not last then return nil end
  last = tonumber(last)
  if last and last > Export.MAX_PRICE then return nil end
  local days, previous = {}, -1
  for part in rest:gmatch("[^;]+") do
    local day, low, high, qty = part:match("^(%d+),(%d+),(%d+),(%d*)$")
    if not day then return nil end
    day, low, high, qty = tonumber(day), tonumber(low), tonumber(high), tonumber(qty)
    if day <= previous or day > Export.MAX_DAY or low > high or high > Export.MAX_PRICE or (qty and qty > Export.MAX_QTY) then
      return nil
    end
    previous = day
    days[#days + 1] = { day = day, low = low, high = high, qty = qty }
  end
  return { last = last, days = days }
end

-- ---------------------------------------------------------------------------
-- Keeping price lists as text (Data/Zygor.lua and Data/ScanStore.lua keep what they copy this way)
-- ---------------------------------------------------------------------------
-- One more scan on `day`: that day's low is the lowest price seen, its high the highest of the scans' lowest prices, its
-- quantity the most listed at once (what Auctionator's own record of two scans on one day comes to); the last price follows
-- the newest day. Seeing the same scan again changes nothing.
function Export.AddDay(series, day, low, qty)
  local days, found = series.days, nil
  local at = #days + 1
  for i = #days, 1, -1 do
    local d = days[i]
    if d.day == day then found = d break end
    if d.day < day then break end
    at = i
  end
  if found then
    found.low = math.min(found.low, low)
    found.high = math.max(found.high, low)
    found.qty = math.max(found.qty or 0, qty)
  else
    table.insert(days, at, { day = day, low = low, high = low, qty = qty })
  end
  if day >= days[#days].day then series.last = low end
end

-- Drop the days up to `cutoff` (Auctionator's history window), in place.
function Export.TrimDays(series, cutoff)
  local days = series.days
  if not (days[1] and days[1].day <= cutoff) then return end
  local keep = {}
  for _, d in ipairs(days) do
    if d.day > cutoff then keep[#keep + 1] = d end
  end
  series.days = keep
end

-- Age out one stored entry that a copy did not just rewrite: drop it when nothing in it is inside the window, rewrite it when
-- some days are. The first and last day are read from the text, so an entry still in the window costs almost nothing.
function Export.AgeEntry(tb, key, cutoff)
  local text = tb[key]
  if type(text) ~= "string" then tb[key] = nil return end
  local newest = tonumber(text:match(";(%d+),[^;]*$") or text:match("|(%d+),[^;]*$"))
  if not newest or newest <= cutoff then tb[key] = nil return end
  local oldest = tonumber(text:match("|(%d+),"))
  if oldest and oldest <= cutoff then
    local series = Export.Unpack(text)
    if not series then tb[key] = nil return end
    Export.TrimDays(series, cutoff)
    tb[key] = #series.days > 0 and Export.Pack(series) or nil
  end
end

local function addonVersion()
  local env = A.env
  local get = (env.C_AddOns and env.C_AddOns.GetAddOnMetadata) or env.GetAddOnMetadata
  if not get then return nil end
  local ok, version = pcall(get, ADDON, "Version")
  return ok and version or nil
end

local function now()
  local f = A.env.time
  return f and f() or 0
end

-- Returns the block, or nil and a reason. Never changes saved data.
function Export.Build()
  if not A.Adapter.IsReady() then          -- (with no Auctionator installed the Adapter is always ready: the extra sources are all there is)
    return nil, "Auctionator's saved prices are not loaded"
  end

  local market, items, skipped = {}, 0, 0
  for _, key in ipairs(A.Adapter.Keys()) do      -- Auctionator's, and the extra sources' (Zygor's scan, this addon's own scan)
    local ok, series = pcall(A.Adapter.GetSeries, key)
    if ok then
      if series then
        local packedOk, packed = pcall(Export.Pack, series)
        if packedOk then
          market[key] = packed
          items = items + 1
        else
          skipped = skipped + 1
        end
      end
    else
      skipped = skipped + 1
    end
  end

  local identity = A.Tracker and A.Tracker.Identity and A.Tracker.Identity() or nil
  local at = now()
  Export.last = { items = items, skipped = skipped, at = at }
  return {
    format = Export.FORMAT,
    generatedAt = at,
    addon = addonVersion(),
    realm = A.Adapter.Realm(),
    faction = identity and identity.faction or nil,
    character = identity and (identity.name .. "-" .. (identity.surname or identity.realm)) or nil,
    house = nil,
    today = A.Adapter.Today(),
    lastScan = A.Adapter.LastScan().time,      -- the newest scan behind the prices (Data/Kept.lua reads it back without Auctionator)
    market = market,
  }
end

-- "written" | "kept" (nothing new could be built, the old block stays) | "off"
function Export.Write()
  if not A.db then return "kept" end
  if A.Get("siteExport") == false then
    A.db.export = nil
    return "off"
  end
  local ok, block, reason = pcall(Export.Build)
  if not ok then
    Export.last = { error = tostring(block) }
    return "kept"
  end
  if not block then
    Export.lastReason = reason
    return "kept"
  end
  A.db.export = block
  return "written"
end

local function when(t)
  return t and A.Format.DateTime(t) or "an unknown time"
end

-- One line for /atg debug.
function Export.DebugLine()
  if A.Get("siteExport") == false then return "Saved-file copy: off" end
  local saved = A.db and A.db.export
  local last = Export.last
  if last and last.items then
    return string.format("Saved-file copy: on (%d items built this session%s)", last.items,
      last.skipped > 0 and (", " .. last.skipped .. " skipped") or "")
  end
  if last and last.error then return "Saved-file copy: on, but the last build failed: " .. last.error end
  if saved then return "Saved-file copy: on (the saved file has one from " .. when(saved.generatedAt) .. ")" end
  return "Saved-file copy: on (nothing built yet; it is written when you log out or /reload)"
end

-- Lines for /atg export: what the next save will contain.
function Export.Describe()
  if A.Get("siteExport") == false then
    return { "The saved-file copy is off. Turn it on in Options to include prices in the saved file." }
  end
  local lines = {}
  local ok, block, reason = pcall(Export.Build)
  if ok and block then
    lines[1] = string.format("The next save (log out or /reload) will include %d items from %s%s.", Export.last.items,
      tostring(block.realm), block.faction and (" (" .. block.faction .. ")") or "")
    lines[2] = "The file is WTF\\Account\\<your account>\\SavedVariables\\AuctionatorToGo.lua."
  else
    local why = ok and reason or tostring(block)
    local saved = A.db and A.db.export
    lines[1] = tostring(why) .. ", so the saved file keeps "
      .. (saved and ("the export from " .. when(saved.generatedAt)) or "no export yet") .. "."
  end
  return lines
end

-- The file is written as the game closes, with no later frames: the newest scan the optional Zygor scan (Data/Zygor.lua) has made is
-- copied first, all at once, so the file carries it. An error there must not stop the file being written.
A.RegisterEvent("PLAYER_LOGOUT", function()
  if A.Scanner then pcall(A.Scanner.Flush) end                  -- and a scan of this addon's own that is still being saved
  if A.Sold then pcall(A.Sold.Flush) end                        -- and the looks at scans that were waiting for a frame
  if A.Zygor and A.Get("siteExport") ~= false then pcall(A.Zygor.Sync, { now = true }) end
  Export.Write()
end)

local ADDON, A = ...

-- The personal part of the community price file (docs/community-file.md, "Your own data"): for a player who was signed in to the price
-- site when they downloaded it, the sales, characters, watch list and first-seen days the site holds for them, so that none of it is
-- lost (a new computer, a deleted saved file). It is MERGED into the addon's own saved data, never put in place of it:
--   * a sale or purchase (ledger entry) the player does not have is added, by its number, character and surname; one it has stays exactly as it is
--   * a character's, a guild bank's and the warband bank's look at each place is taken when it is newer than the player's, and the
--     places only one side has are kept
--   * the watch list and the price alerts are a union, the player's own record kept where both have one
--   * the first day an item was seen, and the floor of those days, are the earlier of the two
--   * settings, window and every other thing in the saved file are not touched, and prices are not part of it at all (those are display
--     only, Data/Community.lua)
-- It does nothing twice: `ATG_DB.community.merged` is the time the last merged file was made (its `generated`), and a file that is not
-- newer is skipped; merging the same data again would change nothing anyway, since every rule above is a union or a newer-wins.
-- Run from Core/Main.lua whenever the data is read, so it also waits until the market this character is on has a settled name
-- (the stores it writes to are those of ONE market, Tracker/Market.lua).
local Merge = {}
A.CommunityMerge = Merge
Merge.FORMAT = 1
Merge.last = nil            -- what the latest merge did: { entries, characters, guilds, watched, alerts, first, skipped, markets }
Merge.attempts = 0

local KINDS = { sold = true, bought = true, posted = true, expired = true, cancelled = true }
local floor = math.floor

-- ---------------------------------------------------------------------------
-- Reading the text
-- ---------------------------------------------------------------------------
local function unescape(s)
  return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

local function text(s)
  if s == nil or s == "" then return nil end
  return unescape(s)
end

local function num(s)
  if s == nil or s == "" then return nil end
  local n = tonumber(s)
  if n and n == n and n > -math.huge and n < math.huge then return n end
  return nil
end

local function whole(s, min)
  local n = num(s)
  return n and n == floor(n) and n >= (min or 0) and n or nil
end

local function fields(line)
  local out = {}
  for f in (line .. "\t"):gmatch("([^\t]*)\t") do out[#out + 1] = f end
  return out
end

local function each(block, name)
  local t = type(block) == "table" and block[name]
  if type(t) ~= "string" or t == "" then return function() end end
  return t:gmatch("[^\n]+")
end

local function counts(s)
  local out = {}
  for idText, nText in (s or ""):gmatch("(%d+):(%d+)") do
    local n = tonumber(nText)
    if n > 0 then out[tonumber(idText)] = n end
  end
  return out
end

-- One market's personal block (strings, see the contract) as tables in the shape the addon keeps them in, with how many lines could
-- not be read. Never raises.
function Merge.Parse(p)
  local out = { ledger = { entries = {} }, chars = {}, guilds = {}, history = { watched = {} }, discovery = { first = {} }, alerts = {}, skipped = 0 }
  if type(p) ~= "table" then return out end

  for line in each(p, "ledger") do
    local f = fields(line)
    local id, kind, time = whole(f[1], 1), text(f[2]), whole(f[3])
    if id and kind and KINDS[kind] and time then
      local flags = f[16] or ""
      out.ledger.entries[#out.ledger.entries + 1] = {
        id = id, kind = kind, time = time, itemID = whole(f[4], 1), itemName = text(f[5]), qty = num(f[6]), total = num(f[7]), unit = num(f[8]),
        fee = num(f[9]), deposit = num(f[10]), char = text(f[11]), surname = text(f[12]), realm = text(f[13]), party = text(f[14]),
        source = text(f[15]), confirmed = flags:find("c", 1, true) and true or nil, approx = flags:find("a", 1, true) and true or nil,
        mailTime = num(f[17]), mailSig = text(f[18]), postKey = text(f[19]),
      }
    else
      out.skipped = out.skipped + 1
    end
  end

  for line in each(p, "chars") do
    local f = fields(line)
    local kind, key = f[1], text(f[2])
    if kind == "c" and key and text(f[3]) then
      out.chars[key] = { key = key, name = text(f[3]), surname = text(f[4]), realm = text(f[5]), class = text(f[6]), faction = text(f[7]),
        lastSeen = num(f[8]) or 0, loc = {}, stamps = {} }
    elseif kind == "g" and key then
      out.guilds[key] = { name = text(f[3]), tabs = {}, stamps = {} }
    elseif kind == "w" then
      out.warband = { items = {} }
    else
      out.skipped = out.skipped + 1
    end
  end

  for line in each(p, "holdings") do
    local f = fields(line)
    local holder, place, stamp = f[1] or "", text(f[2]), whole(f[3])
    local kind, key = holder:match("^(%a):(.+)$")
    key = key and unescape(key)
    if holder == "w" and out.warband and place then
      out.warband.items, out.warband.stamp = counts(f[4]), stamp
    elseif kind == "c" and out.chars[key] and place then
      out.chars[key].loc[place], out.chars[key].stamps[place] = counts(f[4]), stamp
    elseif kind == "g" and out.guilds[key] and place then
      local tab = tonumber(place) or place
      out.guilds[key].tabs[tab], out.guilds[key].stamps[tab] = counts(f[4]), stamp
    else
      out.skipped = out.skipped + 1
    end
  end

  for line in each(p, "watched") do
    local f = fields(line)
    local id = whole(f[1], 1)
    if id then
      out.history.watched[id] = { price = num(f[2]), day = num(f[3]), time = num(f[4]) }
    else
      out.skipped = out.skipped + 1
    end
  end

  for line in each(p, "alerts") do
    local f = fields(line)
    local id, below, above = whole(f[1], 1), whole(f[2], 1), whole(f[3], 1)
    local hit = text(f[4])
    if id and (below or above) and not (below and above and below >= above) then
      out.alerts[id] = { below = below, above = above, hit = (hit == "below" or hit == "above") and hit or nil }
    else
      out.skipped = out.skipped + 1
    end
  end

  if type(p.first) == "string" then
    for id, day in p.first:gmatch("(%d+):(%d+)") do out.discovery.first[tonumber(id)] = tonumber(day) end
  end
  out.discovery.floor = num(p.floor ~= nil and tostring(p.floor) or nil)
  return out
end

-- ---------------------------------------------------------------------------
-- Merging it in
-- ---------------------------------------------------------------------------
local function empty(parsed)
  return #parsed.ledger.entries == 0 and next(parsed.chars) == nil and next(parsed.guilds) == nil and parsed.warband == nil
    and next(parsed.history.watched) == nil and next(parsed.discovery.first) == nil and parsed.discovery.floor == nil
    and next(parsed.alerts) == nil
end

-- The stores of a market, as tables to write to: those of the market that is on live at the top of the saved data, every other
-- market's in `others` (made when it has none yet).
local function target(db, name)
  if name == db.market then
    return { ledger = db.ledger, chars = db.chars, guilds = db.guilds, holder = db, history = db.history, discovery = db.discovery }
  end
  db.others = type(db.others) == "table" and db.others or {}
  local b = db.others[name]
  if type(b) ~= "table" then b = {} db.others[name] = b end
  b.ledger = type(b.ledger) == "table" and b.ledger or {}
  b.ledger.entries = b.ledger.entries or {}
  b.chars, b.guilds = b.chars or {}, b.guilds or {}
  b.history = type(b.history) == "table" and b.history or {}
  b.history.items, b.history.watched = b.history.items or {}, b.history.watched or {}
  b.discovery = type(b.discovery) == "table" and b.discovery or {}
  b.discovery.first = b.discovery.first or {}
  return { ledger = b.ledger, chars = b.chars, guilds = b.guilds, holder = b, history = b.history, discovery = b.discovery }
end

local function entryKey(e)
  return tostring(e.id) .. "\t" .. tostring(e.char or "") .. "\t" .. tostring(e.surname or "")
end

-- Every entry the player has, in any market or waiting for its character, by key.
local function haveEntries(db)
  local have = {}
  local function add(list)
    for _, e in ipairs(type(list) == "table" and list or {}) do
      if type(e) == "table" and e.id then have[entryKey(e)] = true end
    end
  end
  add(db.ledger.entries)
  for _, b in pairs(type(db.others) == "table" and db.others or {}) do add(type(b.ledger) == "table" and b.ledger.entries) end
  add(type(db.unplaced) == "table" and db.unplaced.entries)
  return have
end

local function newer(a, b) return (a or 0) > (b or 0) end

local function mergePlaces(mine, theirs, places)
  local added = false
  mine[places], mine.stamps = mine[places] or {}, mine.stamps or {}
  for place, contents in pairs(theirs[places]) do
    if mine[places][place] == nil or newer(theirs.stamps[place], mine.stamps[place]) then
      if mine[places][place] ~= contents then added = true end
      mine[places][place], mine.stamps[place] = contents, theirs.stamps[place]
    end
  end
  return added
end

local function market(db, name, parsed, have, tally)
  local t = target(db, name)
  local entries, current = t.ledger.entries, name == db.market
  local added = 0
  for _, e in ipairs(parsed.ledger.entries) do
    local key = entryKey(e)
    if not have[key] then
      have[key] = true
      entries[#entries + 1] = e
      added = added + 1
    end
  end
  if added > 0 then
    table.sort(entries, function(a, b)
      if a.time ~= b.time then return a.time < b.time end
      return (a.id or 0) < (b.id or 0)
    end)
  end
  tally.entries = tally.entries + added

  for key, rec in pairs(parsed.chars) do
    local mine = t.chars[key]
    if not mine then
      t.chars[key] = rec
      tally.characters = tally.characters + 1
    else
      mergePlaces(mine, rec, "loc")
      mine.lastSeen = math.max(mine.lastSeen or 0, rec.lastSeen or 0)
      mine.name, mine.surname, mine.realm = mine.name or rec.name, mine.surname or rec.surname, mine.realm or rec.realm
      mine.class, mine.faction = mine.class or rec.class, mine.faction or rec.faction
    end
  end
  for key, rec in pairs(parsed.guilds) do
    local mine = t.guilds[key]
    if not mine then
      t.guilds[key] = rec
      tally.guilds = tally.guilds + 1
    else
      mergePlaces(mine, rec, "tabs")
      mine.name = mine.name or rec.name
    end
  end
  if parsed.warband and (t.holder.warband == nil or newer(parsed.warband.stamp, t.holder.warband.stamp)) then
    t.holder.warband = parsed.warband
  end

  local watched = {}
  for id, w in pairs(parsed.history.watched) do
    if t.history.watched[id] == nil then
      t.history.watched[id] = w
      watched[#watched + 1] = id
    end
  end
  tally.watched = tally.watched + #watched

  local first = t.discovery.first
  for id, day in pairs(parsed.discovery.first) do
    if first[id] == nil or day < first[id] then
      first[id] = day
      tally.first = tally.first + 1
    end
  end
  local floorDay = parsed.discovery.floor
  if floorDay and (t.discovery.floor == nil or floorDay < t.discovery.floor) then t.discovery.floor = floorDay end

  -- price alerts are filed by faction and market name, like the scans (Data/ScanStore.lua): "Horde - PvP Horde"
  local faction = name:match("(%a+)$")
  if next(parsed.alerts) and (faction == "Horde" or faction == "Alliance") then
    db.alerts = type(db.alerts) == "table" and db.alerts or {}
    db.alerts.realms = type(db.alerts.realms) == "table" and db.alerts.realms or {}
    local bucket = faction .. " - " .. name
    local records = db.alerts.realms[bucket] or {}
    for id, a in pairs(parsed.alerts) do
      if records[id] == nil then
        records[id] = a
        tally.alerts = tally.alerts + 1
      end
    end
    if next(records) then db.alerts.realms[bucket] = records end
  elseif next(parsed.alerts) then
    tally.skipped = tally.skipped + 1
  end
  return current, watched
end

local function sayWhat(t)
  local parts = {}
  local function add(n, one, many) if n > 0 then parts[#parts + 1] = n .. " " .. (n == 1 and one or many) end end
  add(t.entries, "sale or purchase", "sales and purchases")
  add(t.characters, "character", "characters")
  add(t.guilds, "guild bank", "guild banks")
  add(t.watched, "watched item", "watched items")
  add(t.alerts, "price alert", "price alerts")
  return table.concat(parts, ", ")
end

-- Merge the file's personal data. Returns: "none" (the file has no personal data, or no file), "current" (this file was merged already),
-- "waiting" (the market this character is on has no settled name yet: try again at the next read), "done", or "failed".
function Merge.Run()
  local db = A.db
  local d = A.CommunityData
  if not db or type(d) ~= "table" or d.format ~= Merge.FORMAT or type(d.personal) ~= "table" or next(d.personal) == nil then return "none" end
  local generated = tonumber(d.generated)
  if not generated or generated <= 0 then return "none" end
  db.community = type(db.community) == "table" and db.community or {}
  if generated <= (tonumber(db.community.merged) or 0) then return "current" end
  if Merge.attempts >= 3 then return "failed" end

  if A.Market then A.Market.Sync() end
  local settled = A.Adapter and A.Adapter.SettledRealm and A.Adapter.SettledRealm()
  if type(settled) ~= "string" or settled == "" or db.market ~= settled then return "waiting" end

  local names = {}
  for name, p in pairs(d.personal) do
    if type(name) == "string" and type(p) == "table" then names[#names + 1] = name end
  end
  table.sort(names)

  local tally = { entries = 0, characters = 0, guilds = 0, watched = 0, alerts = 0, first = 0, skipped = 0, markets = #names }
  local ok, err = pcall(function()
    local have, maxId = haveEntries(db), 0
    local watchedNow, currentChanged = {}, false
    for _, name in ipairs(names) do
      local parsed = Merge.Parse(d.personal[name])
      tally.skipped = tally.skipped + parsed.skipped
      for _, e in ipairs(parsed.ledger.entries) do if e.id > maxId then maxId = e.id end end
      if not empty(parsed) then
        local current, watched = market(db, name, parsed, have, tally)
        if current then
          currentChanged = true
          for _, id in ipairs(watched) do watchedNow[#watchedNow + 1] = id end
        end
      end
    end
    -- the numbers of entries are the account's: new ones must never take one the file's entries have
    if maxId > (tonumber(db.ledger.seq) or 0) then db.ledger.seq = maxId end
    if currentChanged then
      if A.Ledger and A.Ledger.Rebuild then A.Ledger.Rebuild() end
      if A.Inventory and A.Inventory.Invalidate then A.Inventory.Invalidate() end
      if A.Bus then
        A.Bus.Fire("LEDGER_UPDATED")
        A.Bus.Fire("INVENTORY_UPDATED")
        table.sort(watchedNow)
        for _, id in ipairs(watchedNow) do A.Bus.Fire("WATCH_CHANGED", id, true) end
        if tally.alerts > 0 then A.Bus.Fire("ALERTS_CHANGED") end
      end
    end
  end)
  Merge.last = tally
  if not ok then
    Merge.attempts = Merge.attempts + 1
    tally.error = tostring(err)
    if A.LogError then A.LogError("CommunityMerge.Run", err) end
    return "failed"
  end
  db.community.merged = generated
  local said = sayWhat(tally)
  if said ~= "" then A.Print("Added from the community price file: " .. said .. ".") end
  return "done"
end

-- One line for /atg debug.
function Merge.DebugLine()
  local d = A.CommunityData
  local has = type(d) == "table" and d.format == Merge.FORMAT and type(d.personal) == "table" and next(d.personal) ~= nil
  local merged = A.db and A.db.community and tonumber(A.db.community.merged)
  local when = merged and merged > 0 and A.Format and A.Format.DateTime(merged) or nil
  if not has then
    return "Community file, your own data: none in the file" .. (when and (" (last merged " .. when .. ")") or "")
  end
  local last = Merge.last
  return "Community file, your own data: in the file" .. (when and (", merged " .. when) or ", not merged yet")
    .. (last and string.format(" (this session: %d sales, %d characters, %d watched, %d lines skipped)", last.entries, last.characters, last.watched, last.skipped) or "")
end

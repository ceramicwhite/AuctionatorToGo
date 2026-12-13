local ADDON, A = ...

-- One account, several Auction Houses. On the Forever client a character on another ruleset or faction (a PvE character beside a PvP
-- one, an Alliance one beside a Horde one) trades in another market, with other prices, so what the addon keeps about a character
-- has to stay with the market it belongs to: its sales and purchases, what it owns, the items watched, the first day each item was
-- seen and the long-term price history. (Price alerts, the "sold a day" counts, the scans and the copy of Zygor's scan are already
-- kept per market, by their own keys.)
--
-- The saved data holds ONE market's share in the places it always did (so whatever reads the file for one market keeps working),
-- and says which in `db.market`. Every other market of the account waits whole in `db.others[market]`, in the same shape as the top
-- level (`ledger.entries`, `chars`, `guilds`, `warband`, `history.items`, `history.watched`, `discovery.first`, `discovery.floor`),
-- and is swapped in when a character of that market logs in. A market's name is the one the prices are filed under (`export.realm`).
--
-- Data from before markets were told apart is the first market's, except what is known to be another character's: the characters
-- other than the one that is on, and the sales they made, wait in `db.unplaced` and go to the market of each character as it logs in
-- (an alt of this market gets its own back right here). Nothing is lost, and nothing is shown on a market it may not belong to.
local Market = {}
A.Market = Market

local db
local checked      -- the old data waiting for the character that is on was looked at once this session (a session is one character)

function Market.Init(saved)
  db = saved
  checked = false
end

local function isEmpty(t) return next(t) == nil end

-- What belongs to a market, taken as one table and put back as one.
local function take()
  return {
    ledger = { entries = db.ledger.entries, imported = db.ledger.imported },
    chars = db.chars, guilds = db.guilds, warband = db.warband,
    history = { items = db.history.items, watched = db.history.watched },
    discovery = { first = db.discovery.first, floor = db.discovery.floor },
  }
end

local function isBlank(b)
  local ledger, history, discovery = b.ledger or {}, b.history or {}, b.discovery or {}
  return #(ledger.entries or {}) == 0 and isEmpty(b.chars or {}) and isEmpty(b.guilds or {}) and b.warband == nil
    and isEmpty(history.items or {}) and isEmpty(history.watched or {}) and isEmpty(discovery.first or {}) and discovery.floor == nil
end

local function put(b)
  b = b or {}
  local ledger, history, discovery = b.ledger or {}, b.history or {}, b.discovery or {}
  db.ledger.entries, db.ledger.imported = ledger.entries or {}, ledger.imported
  db.chars, db.guilds, db.warband = b.chars or {}, b.guilds or {}, b.warband
  db.history.items, db.history.watched = history.items or {}, history.watched or {}
  db.discovery.first, db.discovery.floor = discovery.first or {}, discovery.floor
end

local function identity()
  local tracker = A.Tracker
  return tracker and tracker.Identity and tracker.Identity() or nil
end

local function charKey(who)
  return A.Inventory and A.Inventory.CharKey(who.name, who.realm, who.surname) or (who.name .. "-" .. (who.surname or who.realm))
end

-- Whether an old record or sale (its first name, surname and realm as it was saved) is `who`'s. Versions before 2.8.0 saved the first
-- name only, and the Forever client has surnames, so one saved without a surname goes to whichever character of that first name
-- logs in first (nothing tells them apart any more); one that has a surname goes to that character alone. Where the game gives no
-- surname the realm tells characters of one first name apart as it always did (an empty realm is "not known", as on Forever).
local function theirs(name, surname, realm, who)
  if name ~= who.name then return false end
  if who.surname then return surname == nil or surname == who.surname end
  if surname ~= nil then return false end
  return realm == nil or realm == "" or who.realm == "" or realm == who.realm
end

-- `b` is the same character as `a`, kept under another key by an older version (a realm name an earlier client gave, or none):
-- the newer look at each place wins, and a place only one of them knew is kept.
local function mergeChar(a, b)
  a.loc, a.stamps, b.stamps = a.loc or {}, a.stamps or {}, b.stamps or {}
  for place, contents in pairs(b.loc or {}) do
    if a.loc[place] == nil or (b.stamps[place] or 0) > (a.stamps[place] or 0) then
      a.loc[place], a.stamps[place] = contents, b.stamps[place]
    end
  end
  a.lastSeen = math.max(a.lastSeen or 0, b.lastSeen or 0)
  a.class, a.faction = a.class or b.class, a.faction or b.faction
end

-- Takes `who`'s records out of `from` (a table of characters) into the market's, under the character's full key.
local function pullChars(from, who)
  local moving = {}
  for key, rec in pairs(from) do
    if theirs(rec.name, rec.surname, rec.realm, who) then moving[#moving + 1] = key end
  end
  if #moving == 0 then return false end
  table.sort(moving)
  local key = charKey(who)
  local into = db.chars[key]
  for _, k in ipairs(moving) do
    local rec = from[k]
    if rec ~= into then
      from[k] = nil
      if into then mergeChar(into, rec) else into = rec end
    end
  end
  into.key, into.name, into.realm, into.surname = key, who.name, who.realm, who.surname or into.surname
  db.chars[key] = into
  return true
end

-- The stores were rebuilt: whatever a window or an index holds of them is out of date.
local function changed()
  if A.Ledger and A.Ledger.Rebuild then A.Ledger.Rebuild() end
  if A.Inventory and A.Inventory.Invalidate then A.Inventory.Invalidate() end
  if A.Bus then
    A.Bus.Fire("LEDGER_UPDATED")
    A.Bus.Fire("INVENTORY_UPDATED")
    A.Bus.Fire("MARKET_CHANGED", db.market)
  end
end

-- Old data of every character but `who`, set aside until each of them logs in.
local function park(who)
  local waiting = { chars = {}, entries = {} }
  local others = {}
  for key, rec in pairs(db.chars) do
    if not theirs(rec.name, rec.surname, rec.realm, who) then others[#others + 1] = key end
  end
  for _, key in ipairs(others) do
    waiting.chars[key] = db.chars[key]
    db.chars[key] = nil
  end
  pullChars(db.chars, who)
  local mine = {}
  for _, e in ipairs(db.ledger.entries) do
    if e.char == nil or theirs(e.char, e.surname, e.realm, who) then mine[#mine + 1] = e else waiting.entries[#waiting.entries + 1] = e end
  end
  db.ledger.entries = mine
  if not (isEmpty(waiting.chars) and #waiting.entries == 0) then db.unplaced = waiting end
end

-- Brings `who`'s own old data (if any waits) into the stores of the market that is on. True when anything moved.
local function claim(who)
  local waiting = db.unplaced
  if not (waiting and who) then return false end
  local moved = pullChars(waiting.chars, who)
  local rest, entries = {}, db.ledger.entries
  for _, e in ipairs(waiting.entries) do
    if theirs(e.char, e.surname, e.realm, who) then
      entries[#entries + 1] = e
      moved = true
    else
      rest[#rest + 1] = e
    end
  end
  waiting.entries = rest
  if moved then
    table.sort(entries, function(a, b)
      if a.time ~= b.time then return a.time < b.time end
      return (a.id or 0) < (b.id or 0)
    end)
  end
  if isEmpty(waiting.chars) and #waiting.entries == 0 then db.unplaced = nil end
  return moved
end

-- claim() can fail on a hand-edited entry: that must not take every read of these stores down with it.
local function tryClaim(who)
  local ok, moved = pcall(claim, who)
  if not ok then
    if A.LogError then A.LogError("Market.claim", moved) end
    return false
  end
  return moved
end

-- Whether what is written to these stores now goes to the market that is on: false while a character of another market has no
-- settled name for it yet (a bag or mail look then would be filed under the market of the last one). The writers that come from
-- the game's events (Tracker/Events.lua) wait and look again, the game sends the event again.
function Market.Ready(adapter)
  if not db or db.market == nil then return true end
  adapter = adapter or A.Adapter
  local realm = adapter and adapter.SettledRealm and adapter.SettledRealm()
  return type(realm) == "string" and realm ~= ""
end

-- Makes the stores those of the market this character is on. Does nothing while the market has no settled name (what is filed under a
-- name that later turns out to be another would be lost to the real one), so it is asked before every read and write of these stores
-- and again when the data loads. `adapter` is the one that names the market (the addon's own by default). Old data waiting for the
-- character is looked at once per session (it is a login that brings a new character), or when `fresh` says a login has just begun.
function Market.Sync(adapter, fresh)
  if not db then return end
  adapter = adapter or A.Adapter
  local realm = adapter and adapter.SettledRealm and adapter.SettledRealm()
  if type(realm) ~= "string" or realm == "" then return end
  if db.market == realm then
    if db.unplaced and (fresh or not checked) then
      local who = identity()
      if who then
        checked = true
        if tryClaim(who) then changed() end
      end
    end
    return
  end
  local who = identity()
  -- the stores hold what was saved before markets were told apart: which of it is this character's is not known without one
  if db.market == nil and not who then return end
  db.others = db.others or {}
  if db.market == nil then
    -- the stores hold what was saved before markets were told apart (or nothing, on a new account)
    if who then park(who) end
    -- Auctionator's postings are in the ledger already: from now on only a session's own are taken (Ledger.ImportPosting)
    if #db.ledger.entries > 0 and db.ledger.imported == nil then db.ledger.imported = true end
  else
    local mine = take()
    if not isBlank(mine) then db.others[db.market] = mine end
    local there = db.others[realm]
    db.others[realm] = nil
    put(there)
    -- a market seen for the first time has no old postings of its own: Auctionator's history is the whole account's
    if not there then db.ledger.imported = true end
  end
  db.market = realm
  if who then
    checked = true
    tryClaim(who)
  end
  changed()
end

-- ---------------------------------------------------------------------------
-- The other markets
-- ---------------------------------------------------------------------------
-- Whether the account has been on another market, with something kept for it.
function Market.HasOthers() return db ~= nil and db.others ~= nil and next(db.others) ~= nil end

-- How many entries ("ledger"), characters ("inventory") or items with a price history ("history") the account's other markets
-- hold, with what waits for its characters.
function Market.Count(part)
  local n = 0
  for _, b in pairs(db.others or {}) do
    if part == "ledger" then
      n = n + #((b.ledger or {}).entries or {})
    elseif part == "inventory" then
      for _ in pairs(b.chars or {}) do n = n + 1 end
    elseif part == "history" then
      for _ in pairs((b.history or {}).items or {}) do n = n + 1 end
    end
  end
  local waiting = db.unplaced
  if waiting then
    if part == "ledger" then
      n = n + #waiting.entries
    elseif part == "inventory" then
      for _ in pairs(waiting.chars) do n = n + 1 end
    end
  end
  return n
end

-- Erases a store on every market but the one in use (its own module has just done that one): "ledger", "inventory" (characters,
-- guild banks, warband), "history" (items and watch list) or "discovery". What waits for its characters goes with it.
function Market.Erase(part)
  if not db then return end
  for realm, b in pairs(db.others or {}) do
    if part == "ledger" then
      b.ledger = { entries = {}, imported = (b.ledger or {}).imported }
    elseif part == "inventory" then
      b.chars, b.guilds, b.warband = nil, nil, nil
    elseif part == "history" then
      b.history = nil
    elseif part == "discovery" then
      b.discovery = nil
    end
    if isBlank(b) then
      db.others[realm] = nil
    end
  end
  local waiting = db.unplaced
  if waiting then
    if part == "ledger" then waiting.entries = {} elseif part == "inventory" then waiting.chars = {} end
    if isEmpty(waiting.chars) and #waiting.entries == 0 then db.unplaced = nil end
  end
end

-- For /atg debug: the market the stores are of, and what is kept for the others. No character names.
function Market.DebugLines()
  local lines = { "Market of the saved sales, inventory, watch list and price history: " .. tostring(db and db.market or "not settled yet") }
  local names = {}
  for realm in pairs(db and db.others or {}) do names[#names + 1] = realm end
  table.sort(names)
  for _, realm in ipairs(names) do
    local b = db.others[realm]
    local chars, items = 0, 0
    for _ in pairs(b.chars or {}) do chars = chars + 1 end
    for _ in pairs((b.history or {}).items or {}) do items = items + 1 end
    lines[#lines + 1] = "Also kept for the market " .. realm .. ": " .. #((b.ledger or {}).entries or {}) .. " ledger entries, "
      .. chars .. " characters, " .. items .. " items with a price history"
  end
  local waiting = db and db.unplaced
  if waiting then
    local chars = 0
    for _ in pairs(waiting.chars) do chars = chars + 1 end
    lines[#lines + 1] = "Waiting for their characters to log in: " .. chars .. " characters, " .. #waiting.entries .. " ledger entries"
  end
  return lines
end

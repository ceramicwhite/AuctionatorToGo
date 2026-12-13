local H = require("harness")
local test = H.test

-- One account, several Auction Houses. A character on another ruleset or faction is on another market, so what the addon knows
-- about it (its sales, what it owns, what it watches, the price history of the items) must not sit among the first one's. The
-- stores always hold ONE market (db.market) and the others wait whole in db.others[market] (Tracker/Market.lua).

local NOW = 1800000000
local TOM = { name = "Tom", realm = "", faction = "Horde" }
local ANN = { name = "Ann", realm = "", faction = "Alliance" }
local BOB = { name = "Bob", realm = "", faction = "Horde" }
local ELROY_J = { name = "Elroy", realm = "", surname = "Jenkins", faction = "Horde" }
local ELROY_S = { name = "Elroy", realm = "", surname = "Smith", faction = "Horde" }

local function load()
  local env = { date = function(fmt, t) return os.date("!" .. fmt, t) end }
  local A = H.newA({
    "Core/Init.lua", "Data/Stats.lua", "Data/Discovery.lua", "Tracker/Ledger.lua", "Tracker/Inventory.lua", "Tracker/History.lua",
    "Tracker/Market.lua",
  }, env)
  A.db = A.InitDB(nil)
  A.Ledger.Init(A.db); A.Inventory.Init(A.db); A.History.Init(A.db); A.Discovery.Init(A.db); A.Market.Init(A.db)
  A.who, A.market = nil, nil
  A.Adapter = { SettledRealm = function() return A.market end }
  A.Tracker = { Identity = function() return A.who end }
  return A
end

-- The game says this character is on this market.
local function login(A, who, market)
  A.who, A.market = who, market
  A.Market.Sync(nil, true)                  -- a login
end

local function sold(A, who, item, total)
  return A.Ledger.Add({ kind = "sold", itemID = item, qty = 1, total = total, time = NOW + total, source = "mail", char = who.name })
end

local function ids(list)
  local out = {}
  for _, e in ipairs(list) do out[#out + 1] = e.total end
  table.sort(out)
  return out
end

test("the first market a character is on is the one the stores belong to", function()
  local A = load()
  login(A, TOM, "PvP Horde")
  H.eq(A.db.market, "PvP Horde")
  H.eq(A.db.others, {})
end)

test("a market that has no settled name yet changes nothing", function()
  local A = load()
  login(A, TOM, nil)
  H.eq(A.db.market, nil)
  A.Inventory.EnsureChar(TOM)
  login(A, TOM, "PvP Horde")
  H.truthy(A.db.chars["Tom-"], "what was written meanwhile is the first market's")
end)

test("two markets keep their sales apart, and each comes back whole", function()
  local A = load()
  login(A, TOM, "PvP Horde")
  sold(A, TOM, 1, 100); sold(A, TOM, 1, 110)
  login(A, ANN, "PvE Alliance")
  H.eq(#A.Ledger.ForItem(1), 0, "the other market's sales are not here")
  sold(A, ANN, 1, 7)
  H.eq(ids(A.Ledger.ForItem(1)), { 7 })
  H.eq(#A.db.others["PvP Horde"].ledger.entries, 2, "the first market's wait in the file, in the same shape as the top level")
  login(A, TOM, "PvP Horde")
  H.eq(ids(A.Ledger.ForItem(1)), { 100, 110 })
  H.eq(#A.db.others["PvE Alliance"].ledger.entries, 1)
  H.eq(A.db.others["PvP Horde"], nil, "the market in use is never kept twice")
end)

test("an entry's number is never used twice on the account, whatever the market", function()
  local A = load()
  login(A, TOM, "PvP Horde")
  local first = sold(A, TOM, 1, 100)
  login(A, ANN, "PvE Alliance")
  local second = sold(A, ANN, 1, 7)
  login(A, TOM, "PvP Horde")
  local third = sold(A, TOM, 1, 120)
  H.truthy(first.id ~= second.id and second.id ~= third.id and first.id ~= third.id)
end)

test("what a character owns is only shown on its own market", function()
  local A = load()
  login(A, TOM, "PvP Horde")
  A.Inventory.SetLocation(A.Inventory.EnsureChar(TOM).key, "bags", { [12359] = 5 }, NOW)
  H.eq(A.Inventory.Totals()[12359], 5)
  login(A, ANN, "PvE Alliance")
  H.eq(A.Inventory.Totals()[12359], nil, "not counted on the other market")
  H.eq(#A.Inventory.Characters(), 0)
  A.Inventory.SetLocation(A.Inventory.EnsureChar(ANN).key, "bags", { [12359] = 2 }, NOW)
  H.eq(A.Inventory.Owned(12359).total, 2)
  login(A, TOM, "PvP Horde")
  H.eq(A.Inventory.Owned(12359).total, 5)
  H.eq(#A.Inventory.Characters(), 1)
end)

test("the watch list, the first-seen days and the price history follow the market too", function()
  local A = load()
  login(A, TOM, "PvP Horde")
  A.History.Watch(7, true, { price = 100, day = 1000 })
  A.Discovery.Observe({ [7] = { firstDay = 1000 } }, 1000)
  login(A, ANN, "PvE Alliance")
  H.falsy(A.History.IsWatched(7))
  H.eq(A.Discovery.FirstSeen(7), nil)
  H.eq(A.Discovery.Floor(), nil, "a market's floor is its own first day of data")
  A.History.MarkViewed(8)
  login(A, TOM, "PvP Horde")
  H.truthy(A.History.IsWatched(7))
  H.eq(A.Discovery.FirstSeen(7), 1000)
  H.eq(A.History.Viewed()[1], 8, "the recently viewed list is a convenience, shared")
end)

test("the price history of two markets stays apart", function()
  local A = load()
  local function ad(name, low) return {
    SettledRealm = function() return name end,
    GetSeries = function() return { key = "1", last = 1, days = { { day = 1000, low = low, high = low } } } end,
  } end
  A.who = TOM
  A.History.Snapshot(ad("PvP Horde", 100), { [1] = true }, 1001, 365)
  A.History.Snapshot(ad("PvE Alliance", 7), { [1] = true }, 1001, 365)
  H.eq(A.History.Series(1).days[1].low, 7)
  H.eq(A.db.history.items[1].h[1000], 7, "history.items is what the website reads: this market's")
  H.eq(A.db.others["PvP Horde"].history.items[1].h[1000], 100)
end)

-- ---------------------------------------------------------------------------
-- Data from before markets were told apart
-- ---------------------------------------------------------------------------
local function legacy()
  local A = load()
  A.db.chars["Tom-"] = { key = "Tom-", name = "Tom", realm = "", lastSeen = 5, loc = { bags = { [1] = 1 } }, stamps = {} }
  A.db.chars["Ann-"] = { key = "Ann-", name = "Ann", realm = "", lastSeen = 5, loc = { bags = { [2] = 2 } }, stamps = {} }
  A.db.chars["Bob-"] = { key = "Bob-", name = "Bob", realm = "", lastSeen = 5, loc = { bags = { [3] = 3 } }, stamps = {} }
  A.db.ledger.entries = {
    { id = 1, kind = "sold", itemID = 1, qty = 1, total = 10, time = NOW + 1, char = "Tom", source = "mail" },
    { id = 2, kind = "sold", itemID = 1, qty = 1, total = 20, time = NOW + 2, char = "Ann", source = "mail" },
    { id = 3, kind = "posted", itemID = 1, qty = 1, total = 30, time = NOW + 3, source = "auctionator", postKey = "1|30|x" },
    { id = 4, kind = "sold", itemID = 1, qty = 1, total = 40, time = NOW + 4, char = "Bob", source = "mail" },
  }
  A.db.ledger.seq = 4
  A.History.Watch(9, true, {})
  A.Ledger.Init(A.db)
  return A
end

test("old data goes to the character that is on, the market of its first login, and the rest waits for its own characters", function()
  local A = legacy()
  login(A, TOM, "PvP Horde")
  H.eq(A.db.market, "PvP Horde")
  H.truthy(A.db.chars["Tom-"])
  H.eq(A.db.chars["Ann-"], nil, "another character: not known to be on this market")
  H.eq(ids(A.Ledger.ForItem(1)), { 10, 30 }, "its own sales, and the postings Auctionator kept (which no market owns)")
  H.truthy(A.db.unplaced.chars["Ann-"] and A.db.unplaced.chars["Bob-"])
  H.eq(#A.db.unplaced.entries, 2)
  H.truthy(A.History.IsWatched(9), "the watch list went with the first market")
  H.eq(A.db.ledger.imported, true, "and Auctionator's old postings are already in")
end)

test("a character of old data claims its things when it logs in, on whichever market it is on", function()
  local A = legacy()
  login(A, TOM, "PvP Horde")
  login(A, ANN, "PvE Alliance")
  H.truthy(A.db.chars["Ann-"], "Ann's bags are back, on Ann's market")
  H.eq(ids(A.Ledger.ForItem(1)), { 20 })
  H.eq(A.db.chars["Tom-"], nil)
  H.eq(#A.db.unplaced.entries, 1, "Bob's sale still waits")
  login(A, BOB, "PvP Horde")
  H.truthy(A.db.chars["Bob-"], "an alt on the first market gets its old data back there")
  H.eq(ids(A.Ledger.ForItem(1)), { 10, 30, 40 })
  H.eq(A.db.unplaced, nil, "nothing is left waiting")
  H.truthy(A.db.chars["Tom-"] and A.db.chars["Bob-"] and not A.db.chars["Ann-"])
end)

test("claimed entries are put back in time order", function()
  local A = legacy()
  login(A, TOM, "PvP Horde")
  login(A, ANN, "PvP Horde")                -- Ann's sale is older than the posting Tom's market already holds
  local times = {}
  for _, e in ipairs(A.db.ledger.entries) do times[#times + 1] = e.time end
  H.eq(times, { NOW + 1, NOW + 2, NOW + 3 })
end)

test("reading while old data still waits does not ask the game who is playing every time", function()
  local A = legacy()
  login(A, TOM, "PvP Horde")
  H.truthy(A.db.unplaced, "other characters' data waits")
  local asked = 0
  A.Tracker = { Identity = function() asked = asked + 1 return A.who end }
  for _ = 1, 500 do
    A.Inventory.Totals()
    A.Ledger.ForItem(1)
    A.History.IsWatched(9)
  end
  H.truthy(asked <= 1, "asked " .. asked .. " times")
end)

test("a character that logs in later, on the same market, still claims its old data", function()
  local A = legacy()
  login(A, TOM, "PvP Horde")
  A.Tracker = { Identity = function() return A.who end }
  A.who = BOB
  A.Market.Sync(nil, true)                  -- a new login: the check is made again
  H.truthy(A.db.chars["Bob-"])
end)

test("old data is not adopted before the game says who is playing", function()
  local A = legacy()
  login(A, nil, "PvP Horde")
  H.eq(A.db.market, nil, "waits for a character: it cannot park the others' data without one")
  H.truthy(A.db.chars["Ann-"] and A.db.chars["Bob-"], "nothing moved")
  login(A, TOM, "PvP Horde")
  H.eq(A.db.market, "PvP Horde")
  H.eq(A.db.chars["Ann-"], nil)
  H.truthy(A.db.unplaced.chars["Ann-"])
end)

test("a market that has a name but lost it is not ready to be written to", function()
  local A = load()
  H.truthy(A.Market.Ready(), "nothing is filed yet")
  login(A, TOM, "PvP Horde")
  H.truthy(A.Market.Ready())
  A.market = nil                            -- another character's market has no settled name yet
  H.falsy(A.Market.Ready(), "what is written now would be filed under the first market")
  A.market = "PvE Alliance"
  H.truthy(A.Market.Ready())
end)

-- ---------------------------------------------------------------------------
-- Auctionator's posting history belongs to the whole account
-- ---------------------------------------------------------------------------
local function postings(rows)
  return { AllPostings = function() return rows end }
end

test("the first market imports all of Auctionator's postings, any other only what is posted in its own sessions", function()
  local A = load()
  local rows = { { itemID = 1, time = NOW - 500, price = 10, quantity = 1 }, { itemID = 1, time = NOW + 50, price = 20, quantity = 1 } }
  login(A, TOM, "PvP Horde")
  H.eq(A.Ledger.ImportPosting(postings(rows), NOW), 2, "a fresh account: everything Auctionator has")
  login(A, ANN, "PvE Alliance")
  H.eq(A.db.ledger.imported, true)
  H.eq(A.Ledger.ImportPosting(postings(rows), NOW), 1, "only the post made since this session began")
  login(A, TOM, "PvP Horde")
  H.eq(A.Ledger.ImportPosting(postings(rows), NOW + 100), 0, "and not the other market's, when back")
  H.eq(#A.Ledger.ForItem(1), 2)
end)

test("while the account has one market every posting is taken, as it always was", function()
  local A = load()
  login(A, TOM, "PvP Horde")
  local rows = { { itemID = 1, time = NOW - 500, price = 10, quantity = 1 } }
  H.eq(A.Ledger.ImportPosting(postings(rows), NOW), 1, "a first import")
  rows[2] = { itemID = 1, time = NOW - 400, price = 11, quantity = 1 }          -- posted while the addon was off, say
  H.eq(A.Ledger.ImportPosting(postings(rows), NOW), 1)
end)

test("a posting row Auctionator merged across two markets gives each market only its own part", function()
  local A = load()
  -- Auctionator adds same-day, same-price posts of an item into one row for the whole account: the quantity grows and the time moves
  local rows = { { itemID = 1, time = NOW - 500, price = 10, quantity = 20 } }
  login(A, TOM, "PvP Horde")
  H.eq(A.Ledger.ImportPosting(postings(rows), NOW - 100), 1, "the first market takes the row")
  login(A, ANN, "PvE Alliance")
  A.Ledger.SnapshotPostings(postings(rows))                       -- what Auctionator held when she logged in
  rows[1].time, rows[1].quantity = NOW + 60, 25                   -- she posts 5 more at the same price the same day
  A.Ledger.ImportPosting(postings(rows), NOW + 10)
  local mine = A.Ledger.ForItem(1)
  H.eq(#mine, 1)
  H.eq(mine[1].qty, 5, "5, not the account's 25")
  A.Ledger.ImportPosting(postings(rows), NOW + 10)
  H.eq(A.Ledger.ForItem(1)[1].qty, 5, "and looking again changes nothing")
  login(A, TOM, "PvP Horde")
  A.Ledger.SnapshotPostings(postings(rows))
  rows[1].time, rows[1].quantity = NOW + 120, 28                  -- Tom posts 3 more
  A.Ledger.ImportPosting(postings(rows), NOW + 100)
  A.Ledger.ImportPosting(postings(rows), NOW + 100)
  local tom = A.Ledger.ForItem(1)
  H.eq(#tom, 1)
  H.eq(tom[1].qty, 23, "his 20 and his 3, none of hers")
  H.eq(tom[1].total, 230)
end)

test("without a session start the whole history is imported, as before", function()
  local A = load()
  local rows = { { itemID = 1, time = NOW - 500, price = 10, quantity = 1 } }
  H.eq(A.Ledger.ImportPosting(postings(rows)), 1)
end)

-- ---------------------------------------------------------------------------
-- Erasing, counting, reporting
-- ---------------------------------------------------------------------------
test("erasing a store erases it on every market, and what waits for its characters", function()
  local A = legacy()
  login(A, TOM, "PvP Horde")
  login(A, ANN, "PvE Alliance")
  A.Ledger.Reset()
  H.eq(#A.Ledger.ForItem(1), 0)
  H.eq(A.Market.Count("ledger"), 0, "none on the other markets either")
  A.Inventory.Reset()
  H.eq(A.Market.Count("inventory"), 0)
  H.eq(A.db.unplaced, nil)
end)

test("the other markets' items are counted, for the erase confirmations", function()
  local A = load()
  login(A, TOM, "PvP Horde")
  sold(A, TOM, 1, 100); sold(A, TOM, 1, 110)
  A.Inventory.EnsureChar(TOM)
  A.History.Watch(4, true, {})
  login(A, ANN, "PvE Alliance")
  H.eq(A.Market.Count("ledger"), 2)
  H.eq(A.Market.Count("inventory"), 1)
  H.eq(A.Market.Count("history"), 0, "no price history there yet")
end)

test("a change of market tells the windows to look again", function()
  local A = load()
  login(A, TOM, "PvP Horde")
  local heard = {}
  A.Bus.On("LEDGER_UPDATED", function() heard.ledger = true end)
  A.Bus.On("INVENTORY_UPDATED", function() heard.inventory = true end)
  login(A, ANN, "PvE Alliance")
  H.truthy(heard.ledger and heard.inventory)
end)

test("the debug report says which market the stores are of and what waits", function()
  local A = legacy()
  login(A, TOM, "PvP Horde")
  login(A, ANN, "PvE Alliance")
  local text = table.concat(A.Market.DebugLines(), "\n")
  H.truthy(text:find("PvE Alliance", 1, true), text)
  H.truthy(text:find("PvP Horde", 1, true), text)
  H.truthy(text:find("Waiting", 1, true), text)
  H.falsy(text:find("Ann", 1, true), "no character name in a report")
end)

-- ---------------------------------------------------------------------------
-- Every read asks for the right market itself: nothing may count on a Sync having happened before it
-- ---------------------------------------------------------------------------
local READS = {
  { "Inventory.Totals", function(A) return next(A.Inventory.Totals()) == nil end },
  { "Inventory.Characters", function(A) return #A.Inventory.Characters() == 0 end },
  { "Inventory.Owned", function(A) return A.Inventory.Owned(12359).total == 0 end },
  { "Ledger.ForItem", function(A) return #A.Ledger.ForItem(1) == 0 end },
  { "Ledger.Recent", function(A) return #A.Ledger.Recent(10) == 0 end },
  { "Ledger.ItemSet", function(A) return next(A.Ledger.ItemSet()) == nil end },
  { "History.IsWatched", function(A) return not A.History.IsWatched(7) end },
  { "History.Watched", function(A) return #A.History.Watched() == 0 end },
  { "History.TrackedIDs", function(A) return A.History.TrackedIDs({})[7] == nil end },
  { "Discovery.FirstSeen", function(A) return A.Discovery.FirstSeen(7) == nil end },
  { "Discovery.Count", function(A) return A.Discovery.Count() == 0 end },
  { "Discovery.NewFinds", function(A) return A.Discovery.NewFinds({ [7] = { firstDay = 1005, lastDay = 1005 } }, 1005, {}).needsHistory == true end },
  { "History.WatchInfo", function(A) return A.History.WatchInfo(7) == nil end },
  { "History.Series", function(A) return A.History.Series(7) == nil end },
}

for _, read in ipairs(READS) do
  test(read[1] .. " is of the market the game says this is, with no Sync before it", function()
    local A = load()
    login(A, TOM, "PvP Horde")
    sold(A, TOM, 1, 100)
    A.Inventory.SetLocation(A.Inventory.EnsureChar(TOM).key, "bags", { [12359] = 5 }, NOW)
    A.History.Watch(7, true, {})
    A.Discovery.Observe({ [7] = { firstDay = 1000 } }, 1000)
    A.who, A.market = ANN, "PvE Alliance"             -- another character logs in; nothing else is called
    H.truthy(read[2](A), read[1] .. " still showed the first market")
  end)
end

-- ---------------------------------------------------------------------------
-- Old data knows only a first name; the Forever client has surnames
-- ---------------------------------------------------------------------------
local function elroys()
  local A = load()
  -- an older version kept the same character under two keys (a realm name an earlier client gave, and none), and a first name only
  A.db.chars["Elroy-"] = { key = "Elroy-", name = "Elroy", realm = "", lastSeen = 5, loc = { bags = { [1] = 1 } }, stamps = { bags = 5 } }
  A.db.chars["Elroy-CAMWOW"] = { key = "Elroy-CAMWOW", name = "Elroy", realm = "CAMWOW", lastSeen = 9,
    loc = { bags = { [1] = 9 }, bank = { [2] = 4 } }, stamps = { bags = 9, bank = 3 } }
  A.db.ledger.entries = {
    { id = 1, kind = "sold", itemID = 1, qty = 1, total = 10, time = NOW + 1, char = "Elroy", source = "mail" },
    { id = 2, kind = "sold", itemID = 1, qty = 1, total = 20, time = NOW + 2, char = "Elroy", surname = "Smith", source = "mail" },
  }
  A.db.ledger.seq = 2
  A.Ledger.Init(A.db)
  return A
end

test("the old records of a first name become the character that logs in with it, under its full name", function()
  local A = elroys()
  login(A, ELROY_J, "PvP Horde")
  H.eq(A.db.chars["Elroy-"], nil)
  H.eq(A.db.chars["Elroy-CAMWOW"], nil)
  local rec = A.db.chars["Elroy-Jenkins"]
  H.truthy(rec)
  H.eq(rec.key, "Elroy-Jenkins")
  H.eq(rec.surname, "Jenkins")
  H.eq(rec.loc.bags[1], 9, "the newer bags win")
  H.eq(rec.loc.bank[2], 4, "and what only the older record had is kept")
  H.eq(rec.lastSeen, 9)
end)

test("another character of that first name does not take the old data of the first", function()
  local A = elroys()
  login(A, ELROY_J, "PvP Horde")
  login(A, ELROY_S, "PvP Horde")
  H.truthy(A.db.chars["Elroy-Jenkins"])
  H.eq(A.db.chars["Elroy-Smith"], nil, "nothing of Smith's was ever recorded")
  local mine = ids(A.Ledger.ForItem(1))
  H.eq(mine, { 10, 20 }, "Jenkins has the old sale of a first name, and Smith's own, which carried the surname, is in this market")
end)

test("an entry that carries another surname is not taken by a character of the same first name", function()
  local A = elroys()
  login(A, TOM, "PvP Horde")                 -- the old data waits for its characters
  login(A, ELROY_J, "PvE Alliance")
  H.eq(ids(A.Ledger.ForItem(1)), { 10 }, "the sale with no surname, not the one that is Smith's")
  H.eq(#A.db.unplaced.entries, 1)
  login(A, ELROY_S, "PvE Alliance")
  H.eq(ids(A.Ledger.ForItem(1)), { 10, 20 })
  H.eq(A.db.unplaced, nil)
end)

test("where the game gives no surname, two characters of one first name on two realms are still two", function()
  local A = load()
  A.db.chars["Elroy-Stormrage"] = { key = "Elroy-Stormrage", name = "Elroy", realm = "Stormrage", lastSeen = 5, loc = { bags = { [1] = 1 } }, stamps = { bags = 5 } }
  A.db.chars["Elroy-Whitemane"] = { key = "Elroy-Whitemane", name = "Elroy", realm = "Whitemane", lastSeen = 9, loc = { bags = { [1] = 9 } }, stamps = { bags = 9 } }
  A.db.ledger.entries = {
    { id = 1, kind = "sold", itemID = 1, qty = 1, total = 10, time = NOW + 1, char = "Elroy", realm = "Stormrage", source = "mail" },
    { id = 2, kind = "sold", itemID = 1, qty = 1, total = 20, time = NOW + 2, char = "Elroy", realm = "Whitemane", source = "mail" },
  }
  A.db.ledger.seq = 2
  A.Ledger.Init(A.db)
  login(A, { name = "Elroy", realm = "Stormrage", faction = "Alliance" }, "PvE Alliance")
  H.truthy(A.db.chars["Elroy-Stormrage"])
  H.eq(A.db.chars["Elroy-Stormrage"].loc.bags[1], 1, "its own record, untouched")
  H.eq(A.db.chars["Elroy-Whitemane"], nil, "the other realm's character waits")
  H.truthy(A.db.unplaced.chars["Elroy-Whitemane"])
  H.eq(ids(A.Ledger.ForItem(1)), { 10 })
  login(A, { name = "Elroy", realm = "Whitemane", faction = "Alliance" }, "PvE Alliance")
  H.eq(A.db.chars["Elroy-Whitemane"].loc.bags[1], 9)
  H.eq(ids(A.Ledger.ForItem(1)), { 10, 20 })
end)

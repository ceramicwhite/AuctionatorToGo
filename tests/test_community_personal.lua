local H = require("harness")
local test = H.test

-- The personal part of the community file (docs/community-file.md, "Your own data"): a logged-in player's sales, characters, watch
-- list and first-seen days, as the price site holds them, MERGED into the addon's own saved data (Tracker/CommunityMerge.lua). Never a
-- replace: what the player has stays, what the file has and the player lost is added, and doing it twice changes nothing.
-- Checked against the stand-ins only: no game has loaded one of these files.

local Enc = dofile(H.root .. "/scripts/community_encode.lua")

local NOW = 1800000000
local MARKET, OTHER = "PvP Horde", "PvE Alliance"

local function world()
  local env = { date = function(fmt, t) return os.date("!" .. fmt, t) end, time = function() return NOW end }
  local A = H.newA({
    "Core/Init.lua", "Data/Stats.lua", "Data/Discovery.lua", "Tracker/Ledger.lua", "Tracker/Inventory.lua", "Tracker/History.lua",
    "Tracker/Market.lua", "Tracker/CommunityMerge.lua",
  }, env)
  A.db = A.InitDB(nil)
  A.Ledger.Init(A.db); A.Inventory.Init(A.db); A.History.Init(A.db); A.Discovery.Init(A.db); A.Market.Init(A.db)
  A.market = MARKET
  A.who = { name = "Tom", realm = "", surname = "Lee", faction = "Horde" }
  A.Adapter = { SettledRealm = function() return A.market end }
  A.Tracker = { Identity = function() return A.who end }
  A.Market.Sync(nil, true)
  A.printed = {}
  env.print = function(msg) A.printed[#A.printed + 1] = msg end
  return A
end

local function entry(id, over)
  local e = { id = id, kind = "sold", time = NOW - 1000 * (100 - id), itemID = 100 + id, itemName = "Item " .. id, qty = 2, total = 1000 * id,
    unit = 500 * id, char = "Tom", surname = "Lee", party = "Buyer", source = "mail", confirmed = true }
  for k, v in pairs(over or {}) do e[k] = v end
  return e
end

-- A market's personal block as the file holds it, from what the addon would keep.
local function block(b) return Enc.personal(b) end
local function data(personal, generated)
  return { format = 1, generated = generated or NOW - 100, markets = {}, personal = personal }
end

local function copy(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do out[k] = copy(v) end
  return out
end

local function ids(entries)
  local out = {}
  for _, e in ipairs(entries) do out[#out + 1] = e.id end
  table.sort(out)
  return out
end

test("a market's personal block is text that reads back as exactly what was written, whatever is in the names", function()
  local A = world()
  local bundle = {
    ledger = { entries = { entry(1, { itemName = "Tab\tand\nline and % and ] bracket", party = "Ann|Bob", approx = true, confirmed = nil,
      mailTime = NOW - 5, mailSig = "sold|105|2|3000|Buyer", postKey = "k1" }), entry(2, { source = "ah", surname = nil, fee = 12, deposit = 3 }) } },
    chars = { ["Tom-Lee"] = { key = "Tom-Lee", name = "Tom", surname = "Lee", class = "MAGE", faction = "Horde", lastSeen = NOW - 50,
      loc = { bags = { [101] = 4, [102] = 1 }, bank = {} }, stamps = { bags = NOW - 60, bank = NOW - 70 } } },
    guilds = { ["Guild-1"] = { name = "The Crew", tabs = { [1] = { [200] = 3 } }, stamps = { [1] = NOW - 9 } } },
    warband = { items = { [300] = 7 }, stamp = NOW - 8 },
    history = { watched = { [101] = { price = 900, day = 1000, time = NOW - 3 }, [102] = {} } },
    discovery = { first = { [101] = 900, [102] = 905 }, floor = 880 },
    alerts = { [101] = { below = 500, above = 1500, hit = "below" }, [102] = { above = 70 } },
  }
  local parsed = A.CommunityMerge.Parse(block(bundle))
  H.eq(parsed.skipped, 0)
  H.eq(parsed.ledger.entries, bundle.ledger.entries)
  H.eq(parsed.chars, bundle.chars)
  H.eq(parsed.guilds, bundle.guilds)
  H.eq(parsed.warband, bundle.warband)
  H.eq(parsed.history.watched, bundle.history.watched)
  H.eq(parsed.discovery, bundle.discovery)
  H.eq(parsed.alerts, bundle.alerts)
end)

test("it reads the same through the file itself, a Lua file the game would load", function()
  local A = world()
  local bundle = { ledger = { entries = { entry(1, { itemName = "Odd ]=] name\n" }) } }, history = { watched = { [5] = { price = 1 } } } }
  local text = Enc.file({ generated = NOW, markets = {}, personal = { [MARKET] = block(bundle) } })
  local chunk = assert(load(text, "=Community.lua"))
  local B = {}
  chunk("AuctionatorToGo", B)
  local parsed = A.CommunityMerge.Parse(B.CommunityData.personal[MARKET])
  H.eq(parsed.ledger.entries[1].itemName, "Odd ]=] name\n")
  H.eq(parsed.history.watched[5].price, 1)
end)

test("sales and purchases the player does not have are added; the ones it has are left exactly as they are", function()
  local A = world()
  local mine = entry(2, { confirmed = true, total = 2222 })
  A.db.ledger.entries = { entry(1), mine }
  A.db.ledger.seq = 2
  A.Ledger.Rebuild()
  A.CommunityData = data({ [MARKET] = block({ ledger = { entries = { entry(1), entry(2, { confirmed = false, total = 9 }), entry(3), entry(40, { time = NOW - 5 }) } } }) })
  H.eq(A.CommunityMerge.Run(), "done")
  H.eq(ids(A.db.ledger.entries), { 1, 2, 3, 40 })
  H.eq(mine.total, 2222, "the player's own entry is untouched")
  H.eq(A.db.ledger.seq, 40, "new entries never take a number the file's entries have")
  H.eq(#A.Ledger.ForItem(103), 1, "the sales index sees the added entry")
  local n = A.Ledger.Add({ kind = "sold", itemID = 5, qty = 1, total = 1, time = NOW, source = "mail", char = "Tom" })
  H.eq(n.id, 41)
end)

test("doing it twice, or on a file that was merged already, changes nothing", function()
  local A = world()
  A.db.ledger.entries = { entry(1) }
  A.db.ledger.seq = 1
  local file = data({ [MARKET] = block({ ledger = { entries = { entry(1), entry(5) } }, history = { watched = { [7] = { price = 1 } } },
    discovery = { first = { [7] = 100 }, floor = 90 } }) }, NOW - 50)
  A.CommunityData = file
  H.eq(A.CommunityMerge.Run(), "done")
  local after = copy(A.db)
  H.eq(A.CommunityMerge.Run(), "current", "the same file again: already merged")
  H.eq(A.db, after)
  A.db.community.merged = nil
  H.eq(A.CommunityMerge.Run(), "done", "forced again")
  after.community = nil
  local again = copy(A.db)
  again.community = nil
  H.eq(again, after, "merging the same data twice is the same as once")
  file.generated = NOW - 10
  file.personal[MARKET] = block({ ledger = { entries = { entry(1), entry(5), entry(6) } } })
  H.eq(A.CommunityMerge.Run(), "done", "a newer file is merged")
  H.eq(ids(A.db.ledger.entries), { 1, 5, 6 })
end)

test("a character's places: the newer look wins per place, and nothing local is lost", function()
  local A = world()
  A.db.chars["Tom-Lee"] = { key = "Tom-Lee", name = "Tom", surname = "Lee", realm = "", class = "MAGE", lastSeen = 500,
    loc = { bags = { [1] = 2 }, mail = { [3] = 1 }, auctions = { [9] = 9 } }, stamps = { bags = 100, mail = 150, auctions = 40 } }
  A.CommunityData = data({ [MARKET] = block({ chars = { ["Tom-Lee"] = { key = "Tom-Lee", name = "Tom", surname = "Lee", realm = "", class = "WARLOCK",
    faction = "Horde", lastSeen = 900, loc = { bags = { [1] = 9 }, bank = { [5] = 5 }, mail = { [3] = 7 } },
    stamps = { bags = 90, bank = 80, mail = 200 } },
    ["Ann-Poe"] = { key = "Ann-Poe", name = "Ann", surname = "Poe", realm = "", loc = { bags = { [2] = 2 } }, stamps = { bags = 5 } } } }) })
  H.eq(A.CommunityMerge.Run(), "done")
  local rec = A.db.chars["Tom-Lee"]
  H.eq(rec.loc.bags, { [1] = 2 }, "the player's bags are newer than the file's")
  H.eq(rec.stamps.bags, 100)
  H.eq(rec.loc.bank, { [5] = 5 }, "a place the player never saw is added")
  H.eq(rec.loc.mail, { [3] = 7 }, "the file's mail is newer than the player's")
  H.eq(rec.stamps.mail, 200)
  H.eq(rec.loc.auctions, { [9] = 9 }, "a place only the player has stays")
  H.eq(rec.lastSeen, 900)
  H.eq(rec.class, "MAGE", "a value the player has is not overwritten")
  H.eq(rec.faction, "Horde", "one it lacked is filled in")
  H.truthy(A.db.chars["Ann-Poe"], "a character the player's data has lost")
  H.eq(A.db.chars["Ann-Poe"].loc.bags, { [2] = 2 })
end)

test("guild banks and the warband bank follow the same rule", function()
  local A = world()
  A.db.guilds["G"] = { name = "Crew", tabs = { [1] = { [1] = 1 } }, stamps = { [1] = 50 } }
  A.db.warband = { items = { [4] = 4 }, stamp = 300 }
  A.CommunityData = data({ [MARKET] = block({
    guilds = { G = { name = "Crew", tabs = { [1] = { [1] = 9 }, [2] = { [2] = 2 } }, stamps = { [1] = 60, [2] = 10 } }, H = { name = "Other", tabs = { [1] = {} }, stamps = { [1] = 1 } } },
    warband = { items = { [4] = 9 }, stamp = 200 } }) })
  A.CommunityMerge.Run()
  H.eq(A.db.guilds.G.tabs[1], { [1] = 9 }, "the newer tab")
  H.eq(A.db.guilds.G.tabs[2], { [2] = 2 }, "a tab the player has not seen")
  H.truthy(A.db.guilds.H)
  H.eq(A.db.warband, { items = { [4] = 4 }, stamp = 300 }, "the player's own warband look is newer")
  local B = world()
  B.CommunityData = A.CommunityData
  B.CommunityMerge.Run()
  H.eq(B.db.warband, { items = { [4] = 9 }, stamp = 200 }, "and with none of its own, the file's")
end)

test("the watch list is a union, the first-seen days the earlier of the two, and the alerts the player's own where it has them", function()
  local A = world()
  A.db.history.watched[1] = { price = 10, day = 5, time = 6 }
  A.db.discovery.first = { [1] = 500, [2] = 400 }
  A.db.discovery.floor = 450
  A.db.alerts = { realms = { ["Horde - PvP Horde"] = { [1] = { below = 5 } } } }
  A.CommunityData = data({ [MARKET] = block({ history = { watched = { [1] = { price = 99 }, [2] = { price = 20, day = 7 } } },
    discovery = { first = { [1] = 600, [2] = 300, [3] = 350 }, floor = 420 },
    alerts = { [1] = { below = 9 }, [2] = { above = 800 } } }) })
  A.CommunityMerge.Run()
  H.eq(A.db.history.watched[1], { price = 10, day = 5, time = 6 }, "the player's own watch record stays")
  H.eq(A.db.history.watched[2].price, 20)
  H.eq(A.db.discovery.first, { [1] = 500, [2] = 300, [3] = 350 })
  H.eq(A.db.discovery.floor, 420)
  H.eq(A.db.alerts.realms["Horde - PvP Horde"], { [1] = { below = 5 }, [2] = { above = 800 } })
end)

test("another market's data goes to that market, and the market that is on gets its own", function()
  local A = world()
  A.CommunityData = data({ [MARKET] = block({ ledger = { entries = { entry(1) } } }), [OTHER] = block({ ledger = { entries = { entry(2) } },
    history = { watched = { [9] = { price = 1 } } }, chars = { ["Ann-Poe"] = { key = "Ann-Poe", name = "Ann", surname = "Poe", realm = "", loc = {}, stamps = {} } } }) })
  A.CommunityMerge.Run()
  H.eq(ids(A.db.ledger.entries), { 1 })
  H.eq(ids(A.db.others[OTHER].ledger.entries), { 2 })
  H.truthy(A.db.others[OTHER].history.watched[9])
  H.truthy(A.db.others[OTHER].chars["Ann-Poe"])
  H.eq(A.db.ledger.seq, 2, "the numbers are the account's")
  -- the character moves to the other market: its data is swapped in whole, and what the file added is there
  A.market, A.who = OTHER, { name = "Ann", realm = "", surname = "Poe", faction = "Alliance" }
  A.Market.Sync(nil, true)
  H.eq(ids(A.db.ledger.entries), { 2 })
  H.eq(ids(A.db.others[MARKET].ledger.entries), { 1 })
end)

test("an entry the player has under another market is not added a second time", function()
  local A = world()
  A.db.others = { [OTHER] = { ledger = { entries = { entry(1) } } } }
  A.CommunityData = data({ [MARKET] = block({ ledger = { entries = { entry(1), entry(2) } } }) })
  A.CommunityMerge.Run()
  H.eq(ids(A.db.ledger.entries), { 2 }, "1 is the other market's already")
end)

test("it waits for the market to be named, and does not use the file up while it waits", function()
  local A = world()
  A.market = nil
  A.CommunityData = data({ [MARKET] = block({ ledger = { entries = { entry(1) } } }) })
  H.eq(A.CommunityMerge.Run(), "waiting")
  H.eq(#A.db.ledger.entries, 0)
  H.falsy(A.db.community.merged)
  A.market = MARKET
  H.eq(A.CommunityMerge.Run(), "done")
  H.eq(#A.db.ledger.entries, 1)
end)

test("the player's settings and everything that is not personal data are never touched", function()
  local A = world()
  A.db.settings.ahCut = 15
  A.db.ui.last = "x"
  A.db.window.point = "CENTER"
  A.db.items[5] = { "Name" }
  A.db.history.viewed = { 5, 6 }
  A.db.depth.realms.r = { ["5"] = "1,2,3,4" }
  A.db.export = { format = 1, market = { ["5"] = "1|1,1,1," } }
  local before = {}
  for _, key in ipairs({ "settings", "ui", "window", "items", "depth", "export", "recents", "sold", "zygor", "scan", "siteNoticeSeen", "minimap" }) do
    before[key] = copy(A.db[key])
  end
  local viewed = copy(A.db.history.viewed)
  A.CommunityData = data({ [MARKET] = block({ ledger = { entries = { entry(1) } }, history = { watched = { [5] = {} } } }) })
  A.CommunityMerge.Run()
  for key, value in pairs(before) do H.eq(A.db[key], value, key) end
  H.eq(A.db.history.viewed, viewed)
end)

test("lines it cannot read are skipped and counted, the rest is merged, and a damaged file never raises", function()
  local A = world()
  local good = block({ ledger = { entries = { entry(1), entry(2) } } })
  good.ledger = good.ledger .. "\nnot a line\nx\tsold\t1\n\t\t\n" .. "9\tgift\t5\t1\n" .. "10\tsold\tsoon\t1"
  good.watched = "7\t5\n8"
  A.CommunityData = data({ [MARKET] = good })
  H.nothrows(function() H.eq(A.CommunityMerge.Run(), "done") end)
  H.eq(ids(A.db.ledger.entries), { 1, 2 })
  H.truthy(A.db.history.watched[7])
  H.truthy(A.CommunityMerge.last.skipped >= 4, "the lines it could not use are counted")
  for i, bad in ipairs({ { format = 2, generated = NOW, personal = { [MARKET] = good } }, { format = 1, generated = NOW, personal = "x" },
    { format = 1, generated = NOW, personal = { [MARKET] = 5 } }, { format = 1, generated = "x", personal = {} }, "text", false,
    { format = 1, generated = NOW, personal = { [MARKET] = { ledger = 5, chars = {}, watched = true, first = 7 } } } }) do
    local B = world()
    B.CommunityData = bad
    H.nothrows(function() B.CommunityMerge.Run() end, "damage " .. i)
    H.eq(#B.db.ledger.entries, 0, "damage " .. i)
  end
end)

test("a file with no personal part, or an empty one, merges nothing and says so", function()
  local A = world()
  A.CommunityData = { format = 1, generated = NOW, markets = {} }
  H.eq(A.CommunityMerge.Run(), "none")
  A.CommunityData = nil
  H.eq(A.CommunityMerge.Run(), "none")
  H.falsy(A.db.community.merged)
end)

test("the player is told once what was added, in plain words", function()
  local A = world()
  A.CommunityData = data({ [MARKET] = block({ ledger = { entries = { entry(1), entry(2) } }, history = { watched = { [7] = {} } } }) })
  A.CommunityMerge.Run()
  H.eq(#A.printed, 1)
  H.truthy(A.printed[1]:find("2 sales", 1, true) or A.printed[1]:find("2 ", 1, true), A.printed[1])
  A.CommunityMerge.Run()
  H.eq(#A.printed, 1, "not again")
end)

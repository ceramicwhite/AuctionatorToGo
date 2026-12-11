local H = require("harness")
local Boot = require("boot_ui")
local test = H.test

-- The addon was Auction House To Go (folder AuctionHouseToGo, saved global AHTG_DB) before it was Auctionator To Go (folder
-- AuctionatorToGo, saved global ATG_DB). For a while a small stub folder with the old name shipped beside the addon so the game
-- read the old saved file and the addon could carry it over; that folder is gone, and so is the carrying over. The addon works in
-- ATG_DB alone and never touches AHTG_DB. These tests stand in for the game, which hands the saved globals over before it fires
-- ADDON_LOADED. The one thing still said about the old name: the old addon's own code, left installed, is told about.

local NAME = "AuctionatorToGo"

local function readAll(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local data = f:read("a")
  f:close()
  return data
end

test("the saved table the game hands over is the one the addon works in, and the one the game saves", function()
  local A, env = Boot.boot({ raw = true })
  local saved = { version = A.DB_VERSION, settings = { historyRange = 90 } }
  env.ATG_DB = saved
  A.FireEvent("ADDON_LOADED", NAME)
  H.eq(A.Get("historyRange"), 90)
  H.truthy(rawequal(env.ATG_DB, A.db), "the global the game saves into AuctionatorToGo.lua is the table the addon works in")
end)

test("a first run with no saved table starts a new one", function()
  local A, env = Boot.boot({ raw = true })
  H.eq(env.ATG_DB, nil)
  A.FireEvent("ADDON_LOADED", NAME)
  H.truthy(type(A.db) == "table" and rawequal(env.ATG_DB, A.db))
  H.eq(#A.db.ledger.entries, 0)
end)

test("a saved value that is not a table is replaced by a new table", function()
  local A, env = Boot.boot({ raw = true })
  env.ATG_DB = "damaged"
  A.FireEvent("ADDON_LOADED", NAME)
  H.truthy(type(A.db) == "table" and rawequal(env.ATG_DB, A.db))
end)

test("an old AHTG_DB is neither taken nor let go: the addon no longer knows the old name's saved file", function()
  local A, env = Boot.boot({ raw = true })
  local old = { version = A.DB_VERSION, settings = { historyRange = 90 }, ledger = { entries = { { id = 1, kind = "sold", itemID = 5, qty = 1, time = 1, source = "mail" } }, seq = 1 } }
  env.AHTG_DB = old
  A.FireEvent("ADDON_LOADED", NAME)
  H.eq(#A.db.ledger.entries, 0, "nothing from the old table")
  H.eq(A.Get("historyRange"), 21, "and none of its settings")
  H.falsy(A.db.carriedOver, "no marker of a carrying over")
  H.truthy(rawequal(env.AHTG_DB, old), "the old table is left where it was")
end)

test("another addon's load event changes nothing", function()
  local A, env = Boot.boot({ raw = true })
  A.FireEvent("ADDON_LOADED", "SomeOtherAddon")
  H.eq(A.db, nil)
  H.eq(env.ATG_DB, nil)
end)

-- Copying only the new folder over an old installation leaves the old addon's own files in place, loading and using AHTG_DB.
-- Two addons running side by side is told about, with what to do.
test("with the old addon still running, the player is told to delete its folder, whichever addon the game loaded first", function()
  local A, env = Boot.boot({ raw = true })
  A.FireEvent("ADDON_LOADED", NAME)                  -- (the old folder may sort after this one, so its code is not there yet)
  H.falsy(A.Main.oldAddonRuns)
  env.AuctionHouseToGo_Toggle = function() end       -- only the old addon's own code defines it; every addon has loaded by PLAYER_LOGIN
  local said = {}
  env.print = function(msg) said[#said + 1] = tostring(msg) end
  A.FireEvent("PLAYER_LOGIN")
  H.truthy(A.Main.oldAddonRuns)
  local text = table.concat(said, "\n")
  H.truthy(text:find("Auction House To Go", 1, true) and text:find("delete the AuctionHouseToGo folder", 1, true), text)
  H.falsy(text:find("carried over", 1, true), "there is no carrying over to promise")
end)

test("without the old addon's code there is nothing to say about it", function()
  local A, env = Boot.boot({ raw = true })
  A.FireEvent("ADDON_LOADED", NAME)
  H.falsy(A.Main.oldAddonRuns)
  local said = {}
  env.print = function(msg) said[#said + 1] = tostring(msg) end
  A.FireEvent("PLAYER_LOGIN")
  H.falsy(table.concat(said, "\n"):find("Auction House To Go", 1, true))
end)

test("the TOC asks for ATG_DB alone, and does not name the old folder", function()
  local text = readAll(H.addonDir .. "/" .. NAME .. ".toc")
  H.truthy(text, "the TOC")
  local fields = {}
  for raw in text:gmatch("[^\n]+") do
    local key, value = raw:gsub("\r", ""):match("^## ([%w%-]+): *(.-) *$")
    if key then fields[key] = value end
  end
  H.eq(fields.SavedVariables, "ATG_DB")
  H.falsy(fields.OptionalDeps:find("AuctionHouseToGo", 1, true), "nothing is loaded before the addon for the old name's sake")
  H.truthy(fields.OptionalDeps:find("Auctionator", 1, true) and fields.OptionalDeps:find("ZygorGuidesViewerForever", 1, true), "the other two are still there")
  H.falsy(fields.Dependencies, "nothing is required")
end)

-- 2.5.x saved a `carriedOver` marker and a `setAside` table into ATG_DB when it carried the old file over. Nothing reads them now and
-- nothing erases them: a player who had them loads without an error and keeps their prices, and the keys are still in the file.
test("a saved file that still holds the 2.5.x carriedOver marker and setAside table loads, and both are left as they were", function()
  local A, env = Boot.boot({ raw = true })
  local setAside = { ledger = { entries = { { id = 1 } } }, savedAt = 1 }
  local saved = { version = A.DB_VERSION, settings = { historyRange = 30 }, carriedOver = { from = "AHTG_DB", at = 1700000000 }, setAside = setAside }
  env.ATG_DB = saved
  A.FireEvent("ADDON_LOADED", NAME)
  A.FireEvent("PLAYER_LOGIN")
  H.eq(A.Get("historyRange"), 30, "their settings are in use")
  H.truthy(rawequal(A.db, saved), "the same table")
  H.eq(A.db.carriedOver, { from = "AHTG_DB", at = 1700000000 })
  H.truthy(rawequal(A.db.setAside, setAside), "the set-aside copy is still there, untouched")
end)

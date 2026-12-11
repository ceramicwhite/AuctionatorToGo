local H = require("harness")
local Boot = require("boot_ui")
local test = H.test

-- The addon's name is spelled in many places that only agree by being typed the same way: the folder, the TOC, the saved
-- variable, texture paths, the key binding, the release workflow. The game finds none of them by looking: a wrong one is
-- a silent no-op (an addon that does not load, a binding that does nothing, a texture that is a green square). These
-- tests make the places check each other.

local NAME = "AuctionatorToGo"

local function readAll(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local data = f:read("a")
  f:close()
  return data
end

local function exists(path)
  local f = io.open(path, "rb")
  if f then f:close() return true end
  return false
end

local function list(cmd)
  local out = {}
  local p = io.popen(cmd)
  for line in p:lines() do out[#out + 1] = line end
  p:close()
  return out
end

test("the folder, the TOC and the saved variable are named for each other", function()
  H.eq(H.addonDir:match("([^/]+)$"), NAME, "the addon folder")
  local toc = readAll(H.addonDir .. "/" .. NAME .. ".toc")
  H.truthy(toc, "the TOC has the folder's name, which is how the game finds it")
  H.truthy(toc:find("## Title: Auctionator To Go", 1, true))
  H.eq(toc:match("\n## SavedVariables: ([^\r\n]+)"), "ATG_DB", "the saved variable, whole")
  H.falsy(toc:find("## Dependencies:", 1, true), "no addon is required: Auctionator To Go scans by itself without Auctionator")
  H.truthy(toc:match("\n## OptionalDeps:[^\r\n]*Auctionator"), "and it loads after Auctionator when it is there")
end)

-- The game fills the TOC's saved variable just before it tells the addon it loaded, and saves whatever that global holds
-- at logout. The test harness skips that event, so no other test would notice the addon reading or writing a global
-- the TOC does not name: every player's data would quietly start over.
test("loading hands the game's saved table to the addon, and gives the addon's table back to be saved", function()
  local A, env = Boot.boot({ raw = true })
  env.ATG_DB = { version = A.DB_VERSION, settings = { historyRange = 90 } }
  A.FireEvent("ADDON_LOADED", "SomeOtherAddon")
  H.eq(A.db, nil, "another addon's load event is not ours")
  A.FireEvent("ADDON_LOADED", NAME)
  H.eq(A.Get("historyRange"), 90, "what the game had saved is what the addon starts from")
  H.truthy(rawequal(env.ATG_DB, A.db), "the global the game saves is the table the addon works in")
end)

-- The first run ever: the game has no saved file, so the global is nil and the addon makes the table. Unless it puts that
-- table into the global, the game has nothing to save, and nothing the player does is ever kept.
test("on a first run the addon's new table is put where the game will save it", function()
  local A, env = Boot.boot({ raw = true })
  H.eq(env.ATG_DB, nil, "no saved file yet")
  A.FireEvent("ADDON_LOADED", NAME)
  H.truthy(type(A.db) == "table" and rawequal(env.ATG_DB, A.db), "the new table is the global")
end)

-- The addon was renamed from Auction House To Go to Auctionator To Go: the new commands come first, and the old ones
-- stay, because macros and habits use them. All four are one handler.
test("the new chat commands and the ones from before the rename reach the same handler", function()
  local _, env = Boot.boot()
  H.eq({ env.SLASH_ATG1, env.SLASH_ATG2, env.SLASH_ATG3, env.SLASH_ATG4 },
       { "/atg", "/auctionatortogo", "/ahtg", "/auctionhousetogo" })
  H.eq(env.SLASH_ATG5, nil, "no more than these")
  H.eq(type(env.SlashCmdList.ATG), "function")
  H.eq(env.SlashCmdList.AHTG, nil, "the handler is filed under one name")
end)

test("the key binding has a label, a header and a function to call", function()
  local _, env = Boot.boot()
  local xml = readAll(H.addonDir .. "/Bindings.xml")
  local binding, header = xml:match('<Binding name="([%w_]+)" header="([%w_]+)"')
  H.eq(binding, "AHTG_TOGGLE")
  H.eq(type(env["BINDING_NAME_" .. binding]), "string")
  H.eq(type(env["BINDING_HEADER_" .. header]), "string")
  H.eq(type(env[xml:match("([%w_]+)%(%)")]), "function", "the function the binding calls")
end)

-- A player's saved key binding is filed under its name, so the name is the one it had before the rename; only the label
-- the game shows is the new name. Renaming the binding would unbind every player's key.
test("the key binding keeps the name saved bindings are filed under, and shows the new name", function()
  local _, env = Boot.boot()
  H.eq(env.BINDING_NAME_AHTG_TOGGLE, "Toggle the Auctionator To Go window")
  H.eq(env.BINDING_HEADER_AUCTIONATORTOGO, "Auctionator To Go")
  H.eq(env.BINDING_HEADER_AUCTIONHOUSETOGO, nil, "no header left under the old name")
end)

-- Saved scans carry the kind of scan that made them. "ahtg" is written into players' files, so it is not renamed with the addon.
test("the scan kind written into saved scans is still the old one", function()
  local A = Boot.boot()
  H.eq(A.ScanStore.name, "ahtg")
end)

test("every texture the addon names is a file in its folder, under the name the game passes in", function()
  -- the TOC icon is the one literal path; the Lua files build theirs from the addon name the game hands them
  local toc = readAll(H.addonDir .. "/" .. NAME .. ".toc")
  local folder, rel = toc:match("## IconTexture: Interface\\AddOns\\([%w_]+)\\([%w_%-%.\\]+)")
  H.eq(folder, NAME, "the TOC icon path")
  H.truthy(exists(H.addonDir .. "/" .. rel:gsub("\\", "/")), "no file for " .. tostring(rel))

  local seen = 0
  for _, path in ipairs(list('find "' .. H.addonDir .. '" -name "*.lua"')) do
    for file in readAll(path):gmatch('"\\\\Media\\\\([%w_%-%.]+)"') do
      seen = seen + 1
      H.truthy(exists(H.addonDir .. "/Media/" .. file), path .. " names Media/" .. file .. ", which is not there")
    end
  end
  H.truthy(seen >= 3, "found the star and minimap paths (" .. seen .. ")")

  local A = Boot.boot()
  H.eq(A.UI.Widgets.STAR_ON, "Interface\\AddOns\\" .. NAME .. "\\Media\\star.tga")
end)

test("the release workflow and the package script look for the folder that exists", function()
  for _, rel in ipairs({ ".github/workflows/release.yml", "scripts/package.sh" }) do
    local text = readAll(H.root .. "/" .. rel)
    H.truthy(text, rel)
    H.truthy(text:find(NAME .. "/" .. NAME .. ".toc", 1, true), rel .. " names the TOC by its path")
  end
  H.truthy(exists(H.root .. "/" .. NAME .. "/" .. NAME .. ".toc"))
  -- the zip holds the addon alone (the stub folder that carried the old saved data across the rename is gone), and the workflow checks that
  local workflow = readAll(H.root .. "/.github/workflows/release.yml")
  H.truthy(workflow:find('"AuctionatorToGo "', 1, true), "the workflow expects exactly that folder in the zip")
  H.falsy(workflow:find("AuctionHouseToGo/AuctionHouseToGo.toc", 1, true), "and no stub's TOC in it")
  H.falsy(exists(H.root .. "/AuctionHouseToGo/AuctionHouseToGo.toc"), "the stub folder is not in the repository")
end)

local H = require("harness")
local test = H.test

-- WoW: Forever gives every character a first name and a surname, and only the pair is unique in the region: UnitName returns
-- (first name, surname) there, where other clients return (name, realm). Two characters of one player may share a first name.

local function tracker(env)
  local A = H.newA({ "Core/Init.lua", "Tracker/Inventory.lua", "Tracker/Events.lua" }, env)
  A.db = A.InitDB(nil)
  A.Inventory.Init(A.db)
  return A
end

local function forever(first, surname, extra)
  local env = {
    WOW_PROJECT_ID = 18, WOW_PROJECT_MAINLINE = 1,
    UnitFullName = function() return first, surname end,
    UnitName = function() return first, surname end,
    GetRealmName = function() return "" end,
    UnitFactionGroup = function() return "Horde" end,
  }
  for k, v in pairs(extra or {}) do env[k] = v end
  return env
end

test("on the Forever client the identity has the surname the game gives", function()
  local who = tracker(forever("Elroy", "Jenkins")).Tracker.Identity()
  H.eq(who.name, "Elroy")
  H.eq(who.surname, "Jenkins")
  H.eq(who.realm, "", "there is no realm there")
end)

test("elsewhere the second name the game gives is the realm, never a surname", function()
  local env = forever("Leeroy", "MoonGuard", { WOW_PROJECT_ID = 2, GetRealmName = function() return "Moon Guard" end })
  local who = tracker(env).Tracker.Identity()
  H.eq(who.surname, nil)
  H.eq(who.realm, "Moon Guard")
end)

test("a Forever character the game gave no surname for has none", function()
  H.eq(tracker(forever("Elroy", nil)).Tracker.Identity().surname, nil)
  H.eq(tracker(forever("Elroy", "")).Tracker.Identity().surname, nil)
end)

test("UnitName is asked when there is no UnitFullName", function()
  local env = forever("Elroy", "Jenkins", { UnitFullName = false })
  env.UnitFullName = nil
  H.eq(tracker(env).Tracker.Identity().surname, "Jenkins")
end)

test("two characters with one first name are two characters", function()
  local A = tracker(forever("Elroy", "Jenkins"))
  local a = A.Inventory.EnsureChar({ name = "Elroy", realm = "", surname = "Jenkins" })
  local b = A.Inventory.EnsureChar({ name = "Elroy", realm = "", surname = "Smith" })
  H.truthy(a ~= b)
  H.eq(a.key, "Elroy-Jenkins")
  H.eq(b.key, "Elroy-Smith")
  H.eq(a.surname, "Jenkins")
  A.Inventory.SetLocation(a.key, "bags", { [1] = 1 }, 10)
  A.Inventory.SetLocation(b.key, "bags", { [1] = 2 }, 10)
  H.eq(A.Inventory.Owned(1).total, 3, "each keeps its own bags")
  H.eq(#A.Inventory.Characters(), 2)
end)

test("a character with no surname is keyed as before", function()
  local A = tracker({})
  H.eq(A.Inventory.EnsureChar({ name = "Thornwick", realm = "Whitemane" }).key, "Thornwick-Whitemane")
  H.eq(A.Inventory.CharKey("Thornwick", "Whitemane"), "Thornwick-Whitemane")
end)

test("a sale or purchase records the surname of the character that made it", function()
  local A = H.newA({ "Core/Init.lua", "Tracker/Ledger.lua" }, { date = function(f, t) return os.date("!" .. f, t) end })
  A.db = A.InitDB(nil)
  A.Ledger.Init(A.db)
  local e = A.Ledger.FromMail({
    subject = "Auction successful: Thorium Bar",
    invoice = { type = "seller", itemName = "Thorium Bar", party = "Buyer", bid = 11000, buyout = 12000, deposit = 200, consignment = 550, count = 20 },
    attachments = {}, daysLeft = 29.5, now = 1800000000, char = "Elroy", realm = "", surname = "Jenkins",
    resolveName = function() return 12359 end,
  })
  H.eq(e.char, "Elroy")
  H.eq(e.surname, "Jenkins")
end)

test("a character is named to the player as the game names it", function()
  local A = tracker({})
  H.eq(A.Inventory.DisplayName("Elroy", "", "Jenkins"), "Elroy Jenkins", "first name and surname on the Forever client")
  H.eq(A.Inventory.DisplayName("Thornwick", "Whitemane"), "Thornwick-Whitemane")
  H.eq(A.Inventory.DisplayName("Thornwick", ""), "Thornwick", "an empty realm is left out")
  H.eq(A.Inventory.DisplayName("Thornwick", nil), "Thornwick")
end)

test("the characters of one first name are listed one after the other, in the same order every time", function()
  local A = tracker(forever("Elroy", "Jenkins"))
  local a = A.Inventory.EnsureChar({ name = "Elroy", realm = "", surname = "Jenkins" })
  local b = A.Inventory.EnsureChar({ name = "Elroy", realm = "", surname = "Smith" })
  for _, loc in ipairs({ "bags", "bank", "mail" }) do
    A.Inventory.SetLocation(a.key, loc, { [1] = 1 }, 10)
    A.Inventory.SetLocation(b.key, loc, { [1] = 2 }, 10)
  end
  local who = {}
  for _, row in ipairs(A.Inventory.Owned(1).rows) do who[#who + 1] = row.charKey end
  H.eq(who, { "Elroy-Jenkins", "Elroy-Jenkins", "Elroy-Jenkins", "Elroy-Smith", "Elroy-Smith", "Elroy-Smith" })
end)

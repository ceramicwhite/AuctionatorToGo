local H = require("harness")
local Boot = require("boot_ui")
local test = H.test

-- /atg debug is what a player pastes into a GitHub issue, and what whoever reads the issue (a person, or an agent that is handed it)
-- has to work from without the game: the version, the client, the screen, the other addons, the options the player changed, and
-- the errors the addon itself caught.

local function report(A) return table.concat(A.Debug.Lines(), "\n") end

local function boot(env)
  local A, e = Boot.boot({ env = env })
  return A, e
end

test("the report says when it was made, the game's locale, and the screen and its scale", function()
  local A = boot({
    time = function() return 1700000000 end,
    GetLocale = function() return "deDE" end,
    GetPhysicalScreenSize = function() return 2560, 1440 end,
  })
  local text = report(A)
  H.truthy(text:find("Report made: ", 1, true), "when")
  H.truthy(text:find("Locale: deDE", 1, true), "locale")
  H.truthy(text:find("Screen: 2560x1440", 1, true), "screen")
  H.truthy(text:find("UI scale", 1, true), "and the scale the UI is drawn at")
end)

test("a client with none of those functions still makes a report, and says so", function()
  local A = boot({ GetLocale = false, GetPhysicalScreenSize = false })
  local text = report(A)
  H.truthy(text:find("Auctionator To Go", 1, true))
  H.truthy(text:find("Client APIs", 1, true))
end)

test("the report lists the addons that are loaded, with their versions, and none that are not", function()
  local names = { "Auctionator", "SomeTabAddon", "NotLoadedAddon" }
  local loaded = { Auctionator = true, SomeTabAddon = true }
  local versions = { Auctionator = "1.2.3" }
  local A = boot({
    C_AddOns = {
      GetNumAddOns = function() return #names end,
      GetAddOnInfo = function(i) return names[i] end,
      IsAddOnLoaded = function(name) return loaded[name] == true end,
      GetAddOnMetadata = function(name, field) return field == "Version" and versions[name] or nil end,
    },
  })
  local text = report(A)
  H.truthy(text:find("Addons loaded (2): Auctionator 1.2.3, SomeTabAddon", 1, true), text:match("Addons[^\n]*") or "no addons line")
  H.falsy(text:find("NotLoadedAddon", 1, true))
end)

test("with no way to list addons, the report says that instead of leaving the line out", function()
  local A = boot({ C_AddOns = false, GetNumAddOns = false })
  H.truthy(report(A):find("Addons loaded: unknown", 1, true))
end)

test("the report names the options that are not at their defaults, and says when none are", function()
  local A = boot()
  H.truthy(report(A):find("Options: all at their defaults", 1, true), report(A):match("Options[^\n]*") or "no options line")
  A.Set("ahPanelAttached", false)
  A.Set("scanMethod", "full")
  local line = report(A):match("Options changed from the defaults:[^\n]*")
  H.truthy(line, "a line for the changes")
  H.truthy(line:find("ahPanelAttached=false", 1, true), line)
  H.truthy(line:find("scanMethod=full", 1, true), line)
end)

test("the report holds no character name", function()
  local A = boot({ UnitName = function() return "Secretname" end, GetUnitName = function() return "Secretname-Realm" end })
  A.Set("ahPanelAttached", false)
  H.falsy(report(A):find("Secretname", 1, true))
end)

test("the report says whether the game gave the character a surname, and still holds no name", function()
  local A = boot({ UnitName = function() return "Secretname", "Hiddensurname" end, GetRealmName = function() return "" end,
    WOW_PROJECT_ID = 18, WOW_PROJECT_CAMELOT = 18 })
  local text = report(A)
  H.truthy(text:find("Character: has a surname", 1, true), "the surname is there")
  H.falsy(text:find("Hiddensurname", 1, true))
  H.falsy(text:find("Secretname", 1, true))
  local B = boot({ UnitName = function() return "Secretname" end, GetRealmName = function() return "Whitemane" end })
  H.truthy(report(B):find("Character: no surname", 1, true), "none given")
end)

-- Errors the addon caught itself, kept for the report.
test("an error in an event listener, a game event handler or the window's parts is kept, with where it happened", function()
  local A = boot({ geterrorhandler = function() return function() end end })
  H.truthy(report(A):find("Errors caught: none", 1, true), "none to begin with")
  A.Bus.On("TEST_EVENT", function() error("listener boom") end)
  A.Bus.Fire("TEST_EVENT")
  A.RegisterEvent("PLAYER_ENTERING_WORLD", function() error("event boom") end)
  A.FireEvent("PLAYER_ENTERING_WORLD")
  local text = report(A)
  H.truthy(text:find("Errors caught (2)", 1, true), text:match("Errors[^\n]*") or "no errors line")
  H.truthy(text:find("event bus: TEST_EVENT", 1, true))
  H.truthy(text:find("listener boom", 1, true))
  H.truthy(text:find("game event PLAYER_ENTERING_WORLD", 1, true))
  H.truthy(text:find("event boom", 1, true))
end)

test("the same error again is counted, not listed again, and only the latest few distinct ones are kept", function()
  local A = boot()
  for _ = 1, 3 do A.LogError("somewhere", "same message") end
  local text = report(A)
  H.truthy(text:find("Errors caught (1)", 1, true), text:match("Errors[^\n]*") or "")
  H.truthy(text:find("same message (3 times)", 1, true), "counted")
  for i = 1, 25 do A.LogError("loop", "message " .. i) end
  H.eq(#A.errorLog, 10, "a bounded list")
  H.truthy(report(A):find("message 25", 1, true), "the newest is there")
  H.falsy(report(A):find("message 1\n", 1, true), "the oldest is gone")
end)

test("a very long error is cut, and what is not text is still reported", function()
  local A = boot()
  local before = #report(A)
  A.LogError("x", string.rep("y", 5000))
  H.truthy(#report(A) - before < 400, "one error cannot fill the report: it added " .. (#report(A) - before))
  A.LogError("x", { 1, 2 })
  A.LogError("x", nil)
  H.truthy(report(A):find("Errors caught (3)", 1, true), "a table and nil are errors too")
end)

test("an error an Auction House hook caught is in the report as well as in the panel's own line", function()
  local A = boot()
  A.LogError("Auction House panel", "hook boom")
  H.truthy(report(A):find("Auction House panel: hook boom", 1, true))
end)

test("the report says what the price chart shows: the days in view, whether it was zoomed, what was cut off", function()
  local Stub = require("ui_stub")
  local A, env = Boot.boot()
  H.truthy(report(A):find("Price chart: not drawn yet", 1, true), "before any chart")
  local win = Boot.open(A, env)
  A.Controller.Select(12359)
  env.C_Timer.flush()
  Stub.settle(env)
  local text = report(A)
  local line = text:match("Price chart: [^\n]*")
  H.truthy(line, "a chart line")
  H.truthy(line:find("candles", 1, true), line)
  H.truthy(line:find("5 points", 1, true) or line:find("5 candles", 1, true), line)
  H.truthy(line:find("not zoomed", 1, true), line)
  local g = win.itemView.history.graph
  g.zoomButtons.zoomIn:Click()
  line = report(A):match("Price chart: [^\n]*")
  H.truthy(line:find("zoomed", 1, true) and not line:find("not zoomed", 1, true), line)
  local days = {}
  for i, low in ipairs({ 5, 6, 5, 9, 8, 7, 5, 6, 35, 5 }) do days[i] = { day = 1000 + i, low = low, high = low } end
  g:ResetZoom()
  g:SetSeries({ days = days }, { range = 0, style = "candles" })
  H.truthy(report(A):match("Price chart: [^\n]*"):find("cut off", 1, true), "what was cut off is counted")
  days = { { day = 1001, low = 5, high = 5 }, { day = 1002, low = 6, high = 6 }, { day = 1050, low = 7, high = 7 } }
  g:SetSeries({ days = days }, { range = 0, style = "candles" })
  g:SetWindow({ first = 1010, last = 1020 })
  H.truthy(report(A):match("Price chart: [^\n]*"):find("no prices", 1, true))
end)

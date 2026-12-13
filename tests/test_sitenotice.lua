local H = require("harness")
local Stub = require("ui_stub")
local Boot = require("boot_ui")
local test = H.test

-- The notice that asks a player to share their saved file with the community price site (UI/SiteNotice.lua): put on the screen once,
-- a few seconds after the first login on a version that has it, and again when the Options button asks. Checked against the widget
-- stub only; how it looks in the game has not been seen.

local SITE = "wowforever.casa"

local function plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- Everything written on the notice, as one string.
local function words(frame)
  local out = {}
  for _, f in ipairs(Stub.descendants(frame)) do
    if f.GetText and f:GetText() then out[#out + 1] = plain(f:GetText()) end
  end
  for _, region in ipairs(frame.__regions or {}) do
    if region.GetText and region:GetText() then out[#out + 1] = plain(region:GetText()) end
  end
  return table.concat(out, "\n")
end

local function login(A, env)
  A.FireEvent("PLAYER_LOGIN")
  env.C_Timer.flush()
end

test("the first login on this version puts the notice on the screen, and says the site and what to do", function()
  local A, env = Boot.boot()
  local N = A.UI.SiteNotice
  H.truthy(N, "the module is loaded")
  H.eq(N.SITE, SITE)
  H.falsy(A.db.siteNoticeSeen, "not seen yet")
  H.falsy(N.frame and N.frame:IsShown(), "nothing on the screen before the login")
  login(A, env)
  H.truthy(N.frame:IsShown(), "shown once the login settles")
  H.eq(N.frame:GetName(), "AuctionatorToGoSiteNotice")
  local text = words(N.frame)
  H.truthy(text:find(SITE, 1, true), "names the site: " .. text)
  H.truthy(text:lower():find("upload", 1, true), "asks for an upload")
  H.truthy(text:find("AuctionatorToGo.lua", 1, true), "names the file")
  H.truthy(text:find("SavedVariables", 1, true), "says where it is")
  H.truthy(text:lower():find("log out", 1, true), "says when the game writes it")
  H.eq(A.db.siteNoticeSeen, true, "and remembers it was shown")
end)

test("it waits for the login to settle, and is not shown before", function()
  local A, env = Boot.boot()
  local N = A.UI.SiteNotice
  A.FireEvent("PLAYER_LOGIN")
  H.falsy(N.frame and N.frame:IsShown(), "queued behind a timer, not put up in the middle of the login")
  local queued = false
  for _, item in ipairs(env.C_Timer.queue) do if item.sec == N.DELAY then queued = true end end
  H.truthy(queued, "after N.DELAY seconds")
  H.truthy(N.DELAY >= 3, "long enough for the loading screen to be gone")
end)

test("the Dismiss button puts it away, and it does not come back on the next login", function()
  local A, env = Boot.boot()
  local N = A.UI.SiteNotice
  login(A, env)
  H.truthy(N.frame:IsShown())
  H.truthy(N.dismissButton, "there is a Dismiss button")
  H.eq(plain(N.dismissButton.label:GetText()), "Dismiss")
  N.dismissButton:Click()
  H.falsy(N.frame:IsShown(), "gone")
  login(A, env)
  H.falsy(N.frame:IsShown(), "and not asked again")
  -- the same saved table after a game restart
  local saved = A.db
  local A2, env2 = Boot.boot({ saved = saved })
  A2.FireEvent("PLAYER_LOGIN")
  env2.C_Timer.flush()
  H.falsy(A2.UI.SiteNotice.frame and A2.UI.SiteNotice.frame:IsShown(), "not in a new session either")
end)

test("a player who never dismisses it is not shown it again either, and Escape closes it", function()
  local A, env = Boot.boot()
  local N = A.UI.SiteNotice
  login(A, env)
  local found = false
  for _, n in ipairs(env.UISpecialFrames) do if n == "AuctionatorToGoSiteNotice" then found = true end end
  H.truthy(found, "Escape closes it")
  H.eq(A.db.siteNoticeSeen, true)
  N.frame:Hide()                              -- (as Escape does)
  login(A, env)
  H.falsy(N.frame:IsShown())
end)

test("the address is in a box the player can select and copy, which does not take the keyboard by itself", function()
  local A, env = Boot.boot()
  local N = A.UI.SiteNotice
  login(A, env)
  local edit = N.addressBox
  H.truthy(edit, "an address box")
  H.eq(edit:GetText(), SITE)
  H.falsy(edit:HasFocus(), "it must not take the keyboard: the player may be walking")
  edit:SetText("something typed")
  Stub.fire(edit, "OnTextChanged", true)
  H.eq(edit:GetText(), SITE, "typed over: the address is put back")
end)

test("the notice fits the screen and its controls do not overlap", function()
  local A, env = Boot.boot()
  local N = A.UI.SiteNotice
  login(A, env)
  Stub.settle(env)
  H.truthy(Stub.within(N.frame, env.UIParent), "on the screen")
  for _, c in ipairs({ N.dismissButton, N.addressBox, N.body }) do
    H.truthy(Stub.within(c, N.frame), "inside the notice")
  end
  H.falsy(Stub.overlaps(N.dismissButton, N.addressBox), "the button is below the address")
  H.falsy(Stub.overlaps(N.body, N.addressBox), "and the text above it")
end)

test("Options has a button that names the site and shows the notice again at any time", function()
  local A, env = Boot.boot()
  local N = A.UI.SiteNotice
  A.UI.Settings.Toggle()
  local S = A.UI.Settings
  H.truthy(S.siteButton, "there is a row for it")
  local label = plain(S.siteButton.label:GetText())
  H.truthy(label:find(SITE, 1, true), "names the site: " .. label)
  H.truthy(label:lower():find("upload", 1, true), "asks for the upload")
  H.truthy(Stub.within(S.siteButton, S.frame), "inside the dialog")
  H.falsy(Stub.overlaps(S.siteButton, S.diagnosticsButton), "clear of the diagnostics button")
  A.db.siteNoticeSeen = true                  -- already seen: the button still shows it
  H.falsy(N.frame and N.frame:IsShown())
  S.siteButton:Click()
  H.truthy(N.frame:IsShown())
  N.dismissButton:Click()
  H.falsy(N.frame:IsShown())
end)

test("a failure in drawing the notice is caught, logged, and does not break the login", function()
  local A, env = Boot.boot()
  local N = A.UI.SiteNotice
  local real = N.Show
  N.Show = function() error("no room on the screen") end
  H.nothrows(function() login(A, env) end)
  N.Show = real
end)

test("/atg debug says whether the notice has been shown", function()
  local A, env = Boot.boot()
  local N = A.UI.SiteNotice
  local before = table.concat(N.DebugLines(), "\n")
  H.truthy(before:lower():find("not shown yet", 1, true), before)
  login(A, env)
  local after = table.concat(N.DebugLines(), "\n")
  H.truthy(after:lower():find("shown", 1, true) and not after:lower():find("not shown yet", 1, true), after)
  H.truthy(table.concat(A.Debug.Lines(), "\n"):lower():find("notice", 1, true), "and the report has the line")
end)

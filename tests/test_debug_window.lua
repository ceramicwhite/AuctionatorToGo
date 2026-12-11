local H = require("harness")
local Stub = require("ui_stub")
local Boot = require("boot_ui")
local Fx = require("fixtures")
local test = H.test

-- /atg debug opens a window with the whole report in a box the player can select and copy (Ctrl+C): the game has no
-- way to put text on the clipboard, and chat cannot be selected.
local function plain(s)
  s = s:gsub("|c%x%x%x%x%x%x%x%x", "")
  s = s:gsub("|r", "")
  return s
end

test("the diagnostics window is not locked to the screen either", function()
  local A = Boot.boot()
  A.UI.DebugWindow.Show("t", "text")
  H.falsy(A.UI.DebugWindow.frame:IsClampedToScreen())
end)

local function boot(extra)
  local out = {}
  local env = { print = function(m) out[#out + 1] = plain(tostring(m)) end }
  for k, v in pairs(extra or {}) do env[k] = v end
  local A, e = Boot.boot({ env = env })
  return A, e, out
end

test("/atg debug opens a window holding every line of the report, selected and ready to copy", function()
  local A, env, out = boot()
  A.Slash.Handle("debug")
  local D = A.UI.DebugWindow
  H.truthy(D.frame and D.frame:IsShown(), "the window is open")
  H.eq(D.frame:GetName(), "AuctionatorToGoDebug")
  -- (in a code fence, so that a GitHub issue keeps its lines and their indentation when it is pasted there)
  H.eq(D.edit:GetText(), "```\n" .. table.concat(A.Debug.Lines(), "\n") .. "\n```", "the box holds the report, one line per line")
  H.truthy(D.edit:GetText():find("Auctionator: ready", 1, true))
  H.truthy(D.edit.__focused, "the box has the keyboard, so Ctrl+C copies at once")
  H.truthy(D.edit.__highlight, "and everything in it is selected")
  H.eq(out, {}, "nothing is sent to chat")
end)

test("the window says how to copy, and has a Select all and a Close button", function()
  local A, env = boot()
  A.Slash.Handle("debug")
  local D = A.UI.DebugWindow
  H.truthy(plain(D.hint:GetText()):find("Ctrl+C", 1, true), plain(D.hint:GetText()))
  D.edit.__highlight = nil
  D.selectButton:Click()
  H.truthy(D.edit.__highlight, "Select all selects the text again")
  D.closeButton:Click()
  H.falsy(D.frame:IsShown(), "Close closes it")
end)

test("the window says where to post the report: the issues page of the addon's repository, with what the player was doing", function()
  local A = boot()
  A.Slash.Handle("debug")
  local hint = plain(A.UI.DebugWindow.hint:GetText())
  H.truthy(hint:find("github.com/ceramicwhite/AuctionatorToGo/issues", 1, true), hint)
  H.truthy(hint:find("what you were doing", 1, true), hint)
end)

test("the copied report starts and ends with a code fence, and the lines between are the report", function()
  local A = boot()
  A.LogError("somewhere", "an error whose text has ``` in it")          -- (what an error says is not ours to trust)
  A.Slash.Handle("debug")
  local text = A.UI.DebugWindow.edit:GetText()
  H.truthy(text:sub(1, 4) == "```\n" and text:sub(-4) == "\n```", "fenced")
  H.falsy(text:sub(5, -5):find("```", 1, true), "and nothing inside could end the fence early")
end)

test("Escape closes it, from the window and from the box", function()
  local A, env = boot()
  A.Slash.Handle("debug")
  local D = A.UI.DebugWindow
  local found = false
  for _, n in ipairs(env.UISpecialFrames) do if n == "AuctionatorToGoDebug" then found = true end end
  H.truthy(found, "the game closes it on Escape")
  Stub.fire(D.edit, "OnEscapePressed")
  H.falsy(D.frame:IsShown(), "and so does Escape typed in the box, in one press")
end)

test("typing in the box does not change the report", function()
  local A, env = boot()
  A.Slash.Handle("debug")
  local D = A.UI.DebugWindow
  local text = D.edit:GetText()
  D.edit:SetText("something typed")
  Stub.fire(D.edit, "OnTextChanged", true)
  H.eq(D.edit:GetText(), text, "what was typed is put back")
end)

test("asking again shows the report as it is now, and keeps the window open", function()
  local A, env = boot()
  A.Slash.Handle("debug")
  local D = A.UI.DebugWindow
  local first = D.edit:GetText()
  A.db.settings.autoScan = false
  A.Slash.Handle("debug")
  H.truthy(D.frame:IsShown(), "it is not toggled shut")
  H.truthy(D.edit:GetText():find("Auto-scan: off", 1, true), "it has the new state")
  H.truthy(D.edit:GetText() ~= first)
end)

test("the Options button opens the same window", function()
  local A, env, out = boot()
  A.UI.Settings.Toggle()
  A.UI.Settings.diagnosticsButton:Click()
  H.truthy(A.UI.DebugWindow.frame:IsShown())
  H.truthy(A.UI.DebugWindow.edit:GetText():find("Auctionator: ready", 1, true))
  H.eq(out, {})
end)

test("if the window cannot be made, the report goes to chat instead", function()
  local A, env, out = boot()
  A.UI.DebugWindow.Show = function() error("no window today") end
  A.Slash.Handle("debug")
  H.truthy(table.concat(out, "\n"):find("Auctionator: ready", 1, true), "the report is still there to read")
end)

test("the window fits on screen, and its controls do not overlap", function()
  local A, env = boot()
  A.Slash.Handle("debug")
  local D = A.UI.DebugWindow
  Stub.settle(env)
  H.truthy(Stub.within(D.frame, env.UIParent))
  local controls = { D.hint, D.scroll, D.selectButton, D.closeButton }
  for i, c in ipairs(controls) do
    H.truthy(Stub.within(c, D.frame), "control " .. i .. " inside the window")
    for j = i + 1, #controls do
      H.falsy(Stub.overlaps(c, controls[j]), "controls " .. i .. " and " .. j .. " overlap")
    end
  end
end)

test("the box takes the whole report, not the first 256 letters an edit box would keep", function()
  local A, env = boot()
  A.Slash.Handle("debug")
  local D = A.UI.DebugWindow
  H.truthy(#D.edit:GetText() > 256)
  H.eq(D.edit.__maxLetters, 0, "no limit set on the box")
end)

test("the report shows the addon version, and what Zygor is doing when it is installed", function()
  local A, env = boot({ GetAddOnMetadata = function(_, field) if field == "Version" then return "9.9.9" end end })
  H.truthy(table.concat(A.Debug.Lines(), "\n"):find("Auctionator To Go 9.9.9", 1, true))
  H.truthy(table.concat(A.Debug.Lines(), "\n"):find("Zygor Guides: not installed", 1, true))
end)

test("the box is tall enough for every line of the report, so the scroll bar reaches the end", function()
  local A, env = boot()
  A.Slash.Handle("debug")
  local D = A.UI.DebugWindow
  local lines = select(2, D.edit:GetText():gsub("\n", "")) + 1
  H.truthy(lines > 30, "a real report is long")
  H.truthy(D.edit:GetHeight() >= lines * 15, "room for " .. lines .. " lines, got " .. tostring(D.edit:GetHeight()))
  A.db.settings.autoScan = false
  local before = D.edit:GetHeight()
  A.Slash.Handle("debug")
  H.eq(D.edit:GetHeight(), before, "the same report, the same height")
end)

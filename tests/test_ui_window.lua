local H = require("harness")
local Stub = require("ui_stub")
local test = H.test

local FILES = { "Core/Init.lua", "Core/Format.lua", "UI/Theme.lua", "UI/Widgets.lua", "UI/VirtualList.lua", "UI/Table.lua", "UI/Window.lua" }

local function boot(savedWindow)
  local env = Stub.new()
  env.C_Timer = H.fakeTimer()
  local A, leaks = H.newUI(FILES, env)
  A.db = A.InitDB(savedWindow and { version = 1, window = savedWindow } or nil)
  -- the one piece of the controller the window reads: which item is selected
  A.Controller = { state = {} }
  function A.Controller.Select(id)
    A.Controller.state.selected = id
    A.Bus.Fire("SELECTION_CHANGED", id)
  end
  return A, env, leaks
end

-- Open the window on the Search page with an item selected, so the detail panel and its divider are there.
local function withDetail(A, env, mode)
  local win = A.UI.Window.Get()
  win:Show()
  A.UI.Window.SetMode(mode or "search")
  A.Controller.Select(12359)
  Stub.settle(env)
  return win
end

test("window defines no stray globals", function()
  local _, _, leaks = boot()
  H.eq(leaks, {})
end)

test("Get creates one named frame that Escape closes, hidden at first", function()
  local A, env = boot()
  local win = A.UI.Window.Get()
  H.eq(win:GetName(), "AuctionatorToGoFrame")
  H.eq(A.UI.Window.Get(), win, "created once")
  H.falsy(win:IsShown())
  local found = false
  for _, name in ipairs(env.UISpecialFrames) do if name == "AuctionatorToGoFrame" then found = true end end
  H.truthy(found, "registered for Escape")
end)

test("Toggle shows and hides, and announces when shown", function()
  local A, env = boot()
  local shown = 0
  A.Bus.On("WINDOW_SHOWN", function() shown = shown + 1 end)
  A.UI.Window.Toggle()
  H.truthy(A.UI.Window.Get():IsShown())
  H.eq(shown, 1)
  A.UI.Window.Toggle()
  H.falsy(A.UI.Window.Get():IsShown())
end)

test("default size is 1000x620 with 960x540 minimum, resizable from the corner", function()
  local A, env = boot()
  local win = A.UI.Window.Get()
  Stub.settle(env)
  H.eq({ win:GetWidth(), win:GetHeight() }, { 1000, 620 })
  H.eq(win.__bounds[1], 960)
  H.eq(win.__bounds[2], 540)
  H.truthy(win.__bounds[3] <= 1920 and win.__bounds[4] <= 1080, "max is on screen")
  H.truthy(win.grip)
  local gl, gt, gw, gh = Stub.rect(win.grip)
  local wl, wt, ww, wh = Stub.rect(win)
  H.truthy(gl + gw <= wl + ww + 0.5 and gt + gh <= wt + wh + 0.5, "grip is inside the bottom-right corner")
  H.truthy(gl > wl + ww / 2 and gt > wt + wh / 2)
end)

test("dragging the grip starts and stops sizing, and saves the new size", function()
  local A, env = boot()
  local win = A.UI.Window.Get()
  Stub.settle(env)
  Stub.fire(win.grip, "OnMouseDown", "LeftButton")
  H.eq(win.__sizing, "BOTTOMRIGHT")
  Stub.resize(env, win, 1200, 700)
  Stub.fire(win.grip, "OnMouseUp", "LeftButton")
  H.eq(win.__sizing, nil)
  H.eq({ A.db.window.w, A.db.window.h }, { 1200, 700 })
end)

test("dragging the title bar moves the window and saves its position", function()
  local A, env = boot()
  local win = A.UI.Window.Get()
  Stub.fire(win.titleBar, "OnDragStart")
  H.truthy(win.__moving)
  win:ClearAllPoints()
  win:SetPoint("TOPLEFT", env.UIParent, "TOPLEFT", 120, -80)
  Stub.fire(win.titleBar, "OnDragStop")
  H.falsy(win.__moving)
  H.eq({ A.db.window.point, A.db.window.x, A.db.window.y }, { "TOPLEFT", 120, -80 })
  H.eq(A.db.window.relPoint, "TOPLEFT")
end)

test("a saved position keeps its relative anchor point", function()
  local A, env = boot({ w = 1000, h = 620, point = "BOTTOMLEFT", relPoint = "TOPLEFT", x = 40, y = -700 })
  local win = A.UI.Window.Get()
  local point, _, relPoint, x, y = win:GetPoint(1)
  H.eq({ point, relPoint, x, y }, { "BOTTOMLEFT", "TOPLEFT", 40, -700 })
end)

test("the window is not locked to the screen: it can be dragged half off it", function()
  local A, env = boot()
  H.falsy(A.UI.Window.Get():IsClampedToScreen())
end)

test("a saved position that is partly off the screen is kept as it was left", function()
  local A, env = boot({ point = "TOPLEFT", relPoint = "TOPLEFT", x = -500, y = 300 })     -- 500 off the left edge, 300 over the top
  local win = A.UI.Window.Get()
  local point, _, relPoint, x, y = win:GetPoint(1)
  H.eq({ point, relPoint, x, y }, { "TOPLEFT", "TOPLEFT", -500, 300 })
  local B, env2 = boot({ point = "CENTER", relPoint = "CENTER", x = 900, y = -400 })      -- most of it off to the lower right
  local _, _, _, bx, by = B.UI.Window.Get():GetPoint(1)
  H.eq({ bx, by }, { 900, -400 })
end)

test("a saved position a whole screen or more away is not kept: the window could not be found to be dragged back", function()
  for _, bad in ipairs({ { x = 5000, y = -60 }, { x = 50, y = -4000 }, { x = -3000, y = 20 }, { x = 1920, y = 0 } }) do
    local A, env = boot({ point = "TOPLEFT", relPoint = "TOPLEFT", x = bad.x, y = bad.y, w = 1100, h = 700 })
    local win = A.UI.Window.Get()
    local point, _, _, x, y = win:GetPoint(1)
    H.eq({ point, x, y }, { "CENTER", 0, 0 }, "x " .. bad.x .. ", y " .. bad.y)
    H.eq({ win:GetWidth(), win:GetHeight() }, { 1100, 700 }, "its size is kept")
  end
end)

test("a saved position is kept while enough of the window can be seen, for whatever point it is anchored by", function()
  local function placed(g)
    local A, env = boot(g)
    local win = A.UI.Window.Get()
    local point, _, _, x, y = win:GetPoint(1)
    return point, x, y
  end
  -- 80 pixels across and 40 down are enough to find the window and drag it back
  H.eq({ placed({ point = "TOPLEFT", relPoint = "TOPLEFT", x = -900, y = -60, w = 1000, h = 620 }) }, { "TOPLEFT", -900, -60 },
    "100 pixels of it show on the left")
  H.eq({ placed({ point = "TOPLEFT", relPoint = "TOPLEFT", x = 1800, y = -60, w = 1000, h = 620 }) }, { "TOPLEFT", 1800, -60 },
    "120 pixels of it show on the right")
  H.eq({ placed({ point = "CENTER", relPoint = "CENTER", x = 1300, y = 0, w = 1000, h = 620 }) }, { "CENTER", 1300, 0 },
    "centred 1300 to the right: its left edge is at 960 + 1300 - 500 = 1760, so 160 show")
end)

test("a saved position from which none of the window could be seen is not kept, whatever point it is anchored by", function()
  local function placed(g)
    local A, env = boot(g)
    local win = A.UI.Window.Get()
    local point, _, _, x, y = win:GetPoint(1)
    return point, x, y
  end
  local CENTER_GONE = { "CENTER", 0, 0 }
  -- a CENTER offset below a screen's width is still off the screen when the window is wide: 960 + 1500 - 500 is past 1920
  H.eq({ placed({ point = "CENTER", relPoint = "CENTER", x = 1500, y = 0, w = 1000, h = 620 }) }, CENTER_GONE)
  H.eq({ placed({ point = "CENTER", relPoint = "CENTER", x = -1500, y = 0, w = 1000, h = 620 }) }, CENTER_GONE)
  H.eq({ placed({ point = "CENTER", relPoint = "CENTER", x = 0, y = -1000, w = 1000, h = 620 }) }, CENTER_GONE, "below the screen")
  H.eq({ placed({ point = "CENTER", relPoint = "CENTER", x = 0, y = 1000, w = 1000, h = 620 }) }, CENTER_GONE, "above it")
  H.eq({ placed({ point = "TOPLEFT", relPoint = "TOPLEFT", x = -1500, y = -60, w = 1000, h = 620 }) }, CENTER_GONE, "off the left")
  H.eq({ placed({ point = "TOPLEFT", relPoint = "TOPLEFT", x = 1850, y = -60, w = 1000, h = 620 }) }, CENTER_GONE, "only 70 pixels show")
  H.eq({ placed({ point = "BOTTOMRIGHT", relPoint = "BOTTOMRIGHT", x = 1700, y = 20, w = 1000, h = 620 }) }, CENTER_GONE, "off the right")
  H.eq({ placed({ point = "TOPLEFT", relPoint = "TOPLEFT", x = 50, y = -1060, w = 1000, h = 620 }) }, CENTER_GONE, "only 20 pixels show at the bottom")
end)

test("saved geometry is restored and clamped to sane bounds", function()
  local A, env = boot({ w = 1100, h = 700, point = "TOPLEFT", x = 50, y = -60 })
  local win = A.UI.Window.Get()
  Stub.settle(env)
  H.eq({ win:GetWidth(), win:GetHeight() }, { 1100, 700 })
  H.eq({ win:GetLeft(), win:GetTop() }, { 50, env.UIParent:GetTop() - 60 }, "60 below the top of the screen")

  local B, env2 = boot({ w = 100, h = 100 })
  local small = B.UI.Window.Get()
  Stub.settle(env2)
  H.eq({ small:GetWidth(), small:GetHeight() }, { 960, 540 })

  local C, env3 = boot({ w = 99999, h = 99999 })
  local big = C.UI.Window.Get()
  Stub.settle(env3)
  H.truthy(big:GetWidth() <= 1920 and big:GetHeight() <= 1080)
end)

local SIZES = { { 960, 540 }, { 1000, 620 }, { 1400, 900 }, { 1800, 1000 } }

test("every region stays inside the window and never overlaps at any size", function()
  local A, env = boot()
  local win = withDetail(A, env)
  for _, size in ipairs(SIZES) do
    Stub.resize(env, win, size[1], size[2])
    local label = size[1] .. "x" .. size[2]
    local regions = { win.titleBar, win.statusBar, win.searchRow, win.body, win.catPanel, win.resultsPanel, win.detailPanel }
    for _, r in ipairs(regions) do
      H.truthy(r:GetWidth() > 0 and r:GetHeight() > 0, "region has size at " .. label)
      H.truthy(Stub.within(r, win), "region inside the window at " .. label)
    end
    H.eq(win.catPanel:GetWidth(), 150)
    local detail = win.detailPanel:GetWidth()
    H.truthy(detail >= 330 and detail <= 560, "detail width " .. detail .. " at " .. label)
    H.truthy(win.resultsPanel:GetWidth() >= 360, "results get room at " .. label .. ": " .. win.resultsPanel:GetWidth())
    H.falsy(Stub.overlaps(win.catPanel, win.resultsPanel), "cats/results at " .. label)
    H.falsy(Stub.overlaps(win.resultsPanel, win.detailPanel), "results/detail at " .. label)
    H.falsy(Stub.overlaps(win.titleBar, win.statusBar))
    H.falsy(Stub.overlaps(win.statusBar, win.searchRow))
    H.falsy(Stub.overlaps(win.searchRow, win.body))
    H.falsy(Stub.overlaps(win.grip, win.body), "the grip sits in the margin at " .. label)
  end
end)

test("the detail panel grows with the window but is capped", function()
  local A, env = boot()
  local win = withDetail(A, env)
  Stub.resize(env, win, 960, 540)
  local small = win.detailPanel:GetWidth()
  Stub.resize(env, win, 1500, 800)
  local large = win.detailPanel:GetWidth()
  Stub.resize(env, win, 1900, 1000)
  local huge = win.detailPanel:GetWidth()
  H.truthy(large > small)
  H.eq(huge, 560)
end)

test("builders registered by other modules run once when the window is created", function()
  local A, env = boot()
  local calls = 0
  A.UI.Window.AddBuilder(function(win) calls = calls + 1; win.custom = true end)
  local win = A.UI.Window.Get()
  A.UI.Window.Get()
  H.eq(calls, 1)
  H.truthy(win.custom)
end)

test("the close button hides the window", function()
  local A, env = boot()
  local win = A.UI.Window.Get()
  win:Show()
  win.closeButton:Click()
  H.falsy(win:IsShown())
end)

-- ---------------------------------------------------------------------------
-- Hiding the item list, and dragging the divider
-- ---------------------------------------------------------------------------
local function bodyRight(win) return win.body:GetRight() end

test("a button on the divider hides the item list and gives its room to the detail panel", function()
  local A, env = boot()
  local win = withDetail(A, env)
  Stub.resize(env, win, 1200, 700)
  H.truthy(win.resultsPanel:IsShown())
  H.truthy(win.collapseButton:IsShown())
  local before = win.detailPanel:GetWidth()
  win.collapseButton:Click()
  Stub.settle(env)
  H.truthy(A.UI.Window.IsCollapsed())
  H.falsy(win.resultsPanel:IsShown())
  H.truthy(win.detailPanel:GetWidth() > before + 300, "the detail panel took over the list's room")
  H.eq(win.catPanel:GetWidth(), 150, "categories keep their width")
  H.truthy(Stub.within(win.detailPanel, win.body))
  H.falsy(Stub.overlaps(win.catPanel, win.detailPanel))
  H.near(win.detailPanel:GetLeft() - win.catPanel:GetRight(), 6, 0.5, "same gap as before")
  H.near(win.detailPanel:GetRight(), bodyRight(win), 0.5)
  win.collapseButton:Click()
  Stub.settle(env)
  H.falsy(A.UI.Window.IsCollapsed())
  H.truthy(win.resultsPanel:IsShown())
  H.near(win.detailPanel:GetWidth(), before, 0.5, "back to the width it had")
end)

test("the divider button says what it will do", function()
  local A, env = boot()
  local win = withDetail(A, env)
  local open = win.collapseButton.label:GetText()
  win.collapseButton:Click()
  local closed = win.collapseButton.label:GetText()
  H.truthy(open ~= closed, "the arrow flips")
  H.truthy(win.collapseButton.tip and win.collapseButton.tip:lower():find("show", 1, true), win.collapseButton.tip)
  win.collapseButton:Click()
  H.truthy(win.collapseButton.tip:lower():find("hide", 1, true), win.collapseButton.tip)
end)

test("the divider button stays in the gap and inside the window in both states", function()
  local A, env = boot()
  local win = withDetail(A, env)
  for _, size in ipairs(SIZES) do
    Stub.resize(env, win, size[1], size[2])
    for _, collapsed in ipairs({ false, true }) do
      A.UI.Window.SetCollapsed(collapsed)
      Stub.settle(env)
      local label = size[1] .. "x" .. size[2] .. (collapsed and " collapsed" or "")
      H.truthy(Stub.within(win.collapseButton, win.body), "button inside the body at " .. label)
      H.truthy(Stub.within(win.splitter, win.body), "splitter inside the body at " .. label)
      H.truthy(Stub.within(win.detailPanel, win.body), "detail inside at " .. label)
      H.falsy(Stub.overlaps(win.catPanel, win.detailPanel), "categories and detail at " .. label)
      if collapsed then
        H.falsy(win.resultsPanel:IsShown())
        H.near(win.detailPanel:GetWidth(), win.body:GetWidth() - 150 - 6, 0.5, "fills the rest at " .. label)
      else
        H.falsy(Stub.overlaps(win.resultsPanel, win.detailPanel), "results and detail at " .. label)
      end
    end
  end
end)

test("hiding the list is remembered, and survives a new window", function()
  local A, env = boot()
  local win = withDetail(A, env)
  win.collapseButton:Click()
  H.eq(A.db.window.collapsed, true)
  local A2, env2 = boot({ collapsed = true })
  local win2 = withDetail(A2, env2)
  H.truthy(A2.UI.Window.IsCollapsed())
  H.falsy(win2.resultsPanel:IsShown())
  H.truthy(win2.detailPanel:GetWidth() > 600)
end)

test("ExpandResults brings the list back only when it was hidden", function()
  local A, env = boot()
  local win = withDetail(A, env)
  local shown = 0
  A.Bus.On("LAYOUT_CHANGED", function() shown = shown + 1 end)
  A.UI.Window.ExpandResults()
  H.eq(shown, 0, "nothing to do when it is already showing")
  A.UI.Window.SetCollapsed(true)
  H.eq(shown, 1)
  A.UI.Window.ExpandResults()
  H.falsy(A.UI.Window.IsCollapsed())
  H.truthy(win.resultsPanel:IsShown())
  H.eq(shown, 2)
end)

test("dragging the divider resizes the detail panel and remembers the width", function()
  local A, env = boot()
  local win = withDetail(A, env)
  Stub.resize(env, win, 1400, 800)
  local divider = win.splitter
  H.truthy(divider)
  local right = bodyRight(win)
  Stub.fire(divider, "OnDragStart")
  H.truthy(divider:GetScript("OnUpdate"), "follows the mouse while dragging")
  env.GetCursorPosition = function() return right - 700, 300 end
  divider:GetScript("OnUpdate")(divider, 0.016)
  Stub.settle(env)
  H.near(win.detailPanel:GetWidth(), 700 - 3, 1, "the divider sits under the cursor")
  Stub.fire(divider, "OnDragStop")
  H.falsy(divider:GetScript("OnUpdate"))
  H.near(A.db.window.detailW, win.detailPanel:GetWidth(), 1)
  H.truthy(win.resultsPanel:GetWidth() >= 300)
  H.falsy(Stub.overlaps(win.resultsPanel, win.detailPanel))
end)

test("the divider cannot squeeze either side below a usable size", function()
  local A, env = boot()
  local win = withDetail(A, env)
  Stub.resize(env, win, 1400, 800)
  local right = bodyRight(win)
  Stub.fire(win.splitter, "OnDragStart")
  env.GetCursorPosition = function() return right - 10, 0 end
  win.splitter:GetScript("OnUpdate")(win.splitter, 0.016)
  Stub.settle(env)
  H.eq(win.detailPanel:GetWidth(), 330, "no narrower than the detail minimum")
  env.GetCursorPosition = function() return right - 5000, 0 end
  win.splitter:GetScript("OnUpdate")(win.splitter, 0.016)
  Stub.settle(env)
  H.truthy(win.resultsPanel:GetWidth() >= 359.5, "the list keeps at least 360: " .. win.resultsPanel:GetWidth())
  Stub.fire(win.splitter, "OnDragStop")
end)

test("a dragged width is kept inside the limits when the window is made smaller", function()
  local A, env = boot()
  local win = withDetail(A, env)
  Stub.resize(env, win, 1800, 900)
  A.UI.Window.SetDetailWidth(1000)
  Stub.settle(env)
  H.truthy(win.detailPanel:GetWidth() > 600, "wider than the automatic cap of 560")
  Stub.resize(env, win, 960, 540)
  H.truthy(win.resultsPanel:GetWidth() >= 359.5, "list still usable: " .. win.resultsPanel:GetWidth())
  H.truthy(Stub.within(win.detailPanel, win.body))
  H.falsy(Stub.overlaps(win.resultsPanel, win.detailPanel))
end)

test("a saved divider position is restored, within what the window leaves room for", function()
  local A, env = boot({ detailW = 440 })
  local win = withDetail(A, env)
  H.near(win.detailPanel:GetWidth(), 440, 0.5)
  local B, env2 = boot({ detailW = 900 })
  local win2 = withDetail(B, env2)
  H.near(win2.resultsPanel:GetWidth(), 360, 0.5, "too wide for this window: the list keeps its minimum")
end)

test("resetting the window puts the list and divider back", function()
  local A, env = boot({ collapsed = true, detailW = 520 })
  local win = withDetail(A, env)
  A.UI.Window.ResetGeometry()
  Stub.settle(env)
  H.falsy(A.UI.Window.IsCollapsed())
  H.eq(A.db.window.detailW, nil)
  H.truthy(win.resultsPanel:IsShown())
  H.truthy(win.detailPanel:GetWidth() <= 560)
end)

-- ---------------------------------------------------------------------------
-- The Overview and Search pages
-- ---------------------------------------------------------------------------
test("the title bar has an Overview | Search | Deal Finder | Top 500 switch in its middle, clear of the title and buttons", function()
  local A, env = boot()
  local win = A.UI.Window.Get()
  win:Show()
  for _, size in ipairs(SIZES) do
    Stub.resize(env, win, size[1], size[2])
    local label = size[1] .. "x" .. size[2]
    local o, sb, d, top = win.overviewButton, win.searchButton, win.finderButton, win.topButton
    H.eq({ o.label:GetText(), sb.label:GetText(), d.label:GetText(), top.label:GetText() },
      { "Overview", "Search", "Deal Finder", "Top 500" })
    for _, b in ipairs({ o, sb, d, top }) do H.truthy(Stub.within(b, win.titleBar), "inside the bar at " .. label) end
    H.near((o:GetLeft() + top:GetRight()) / 2, win.titleBar:GetLeft() + win.titleBar:GetWidth() / 2, 0.5,
      "the four of them in the middle at " .. label)
    H.truthy(o:GetRight() < sb:GetLeft() and sb:GetRight() < d:GetLeft() and d:GetRight() < top:GetLeft(),
      "in that order, left to right, at " .. label)
    H.near(sb:GetLeft() - o:GetRight(), d:GetLeft() - sb:GetRight(), 0.5, "evenly spaced")
    H.near(d:GetLeft() - sb:GetRight(), top:GetLeft() - d:GetRight(), 0.5, "evenly spaced")
    H.falsy(Stub.overlaps(top, win.optionsButton), "clear of Options at " .. label)
    H.falsy(Stub.overlaps(win.title, o), "clear of the title at " .. label)
    H.truthy(d.label:GetStringWidth() <= d:GetWidth() - 8, "Deal Finder fits its button at " .. label)
  end
end)

test("the Top 500 page is its list across the whole body, with no search row or categories", function()
  local A, env = boot()
  local win = A.UI.Window.Get()
  win:Show()
  win.topButton:Click()
  H.eq(A.UI.Window.mode, "top")
  H.truthy(win.topButton.active)
  H.falsy(win.overviewButton.active or win.searchButton.active)
  for _, size in ipairs(SIZES) do
    Stub.resize(env, win, size[1], size[2])
    local label = size[1] .. "x" .. size[2]
    H.falsy(win.searchRow:IsShown() or win.catPanel:IsShown() or win.resultsPanel:IsShown(), label)
    H.falsy(win.overviewPanel:IsShown(), "not the overview at " .. label)
    H.truthy(win.topPanel:IsShown())
    H.near(win.topPanel:GetWidth(), win.body:GetWidth(), 0.5, "full width at " .. label)
    H.near(win.topPanel:GetHeight(), win.body:GetHeight(), 0.5)
    H.falsy(Stub.overlaps(win.statusBar, win.body), "under the status strip at " .. label)
  end
  A.UI.Window.Show("top")
  H.eq(A.UI.Window.mode, "top", "Show can ask for it by name")
end)

test("the Deal Finder page is its list across the whole body, with no search row or categories", function()
  local A, env = boot()
  local win = A.UI.Window.Get()
  win:Show()
  win.finderButton:Click()
  H.eq(A.UI.Window.mode, "finder")
  H.truthy(win.finderButton.active)
  H.falsy(win.overviewButton.active or win.searchButton.active or win.topButton.active, "only Deal Finder is lit")
  for _, size in ipairs(SIZES) do
    Stub.resize(env, win, size[1], size[2])
    local label = size[1] .. "x" .. size[2]
    H.falsy(win.searchRow:IsShown() or win.catPanel:IsShown() or win.resultsPanel:IsShown(), label)
    H.falsy(win.overviewPanel:IsShown() or win.topPanel:IsShown(), "not another page at " .. label)
    H.truthy(win.finderPanel:IsShown())
    H.near(win.finderPanel:GetWidth(), win.body:GetWidth(), 0.5, "full width at " .. label)
    H.near(win.finderPanel:GetHeight(), win.body:GetHeight(), 0.5)
    H.falsy(Stub.overlaps(win.statusBar, win.body), "under the status strip at " .. label)
  end
  A.UI.Window.SetMode("top")
  H.falsy(win.finderPanel:IsShown(), "left when another page is shown")
  H.truthy(win.topPanel:IsShown())
  A.UI.Window.Show("finder")
  H.eq(A.UI.Window.mode, "finder", "Show can ask for it by name")
  win:Hide()
  A.UI.Window.Show("finder")
  H.eq(A.UI.Window.mode, "finder", "and opens the window on it")
end)

test("the window opens on the Overview, every time", function()
  local A, env = boot()
  local win = A.UI.Window.Get()
  win:Show()
  Stub.settle(env)
  H.eq(A.UI.Window.mode, "overview")
  H.truthy(win.overviewButton.active, "Overview is lit")
  H.falsy(win.searchButton.active)
  win.searchButton:Click()
  H.eq(A.UI.Window.mode, "search")
  H.truthy(win.searchButton.active)
  H.falsy(win.overviewButton.active)
  win:Hide()
  A.UI.Window.Toggle()
  H.eq(A.UI.Window.mode, "overview", "opening again starts on the Overview")
end)

test("Show can open straight onto the Search page, and switches an open window to it", function()
  local A, env = boot()
  local pages = {}
  A.Bus.On("MODE_CHANGED", function(mode) pages[#pages + 1] = mode end)
  A.UI.Window.Show("search")
  H.eq(A.UI.Window.mode, "search")
  A.UI.Window.SetMode("overview")
  A.UI.Window.Show("search")
  H.eq(A.UI.Window.mode, "search", "already open: switched")
  A.UI.Window.Show()
  H.eq(A.UI.Window.mode, "search", "already open with no page asked for: left alone")
  H.eq(pages, { "search", "overview", "search" })
end)

test("the Overview page is the overview across the whole body, with no search row or item list", function()
  local A, env = boot()
  local win = A.UI.Window.Get()
  win:Show()
  for _, size in ipairs(SIZES) do
    Stub.resize(env, win, size[1], size[2])
    local label = size[1] .. "x" .. size[2]
    H.falsy(win.searchRow:IsShown(), "no search row at " .. label)
    H.falsy(win.catPanel:IsShown())
    H.falsy(win.resultsPanel:IsShown())
    H.falsy(win.detailPanel:IsShown(), "no detail panel until an item is picked")
    H.falsy(win.splitter:IsShown())
    H.falsy(win.collapseButton:IsShown())
    H.truthy(win.overviewPanel:IsShown())
    H.near(win.overviewPanel:GetWidth(), win.body:GetWidth(), 0.5, "full width at " .. label)
    H.near(win.overviewPanel:GetHeight(), win.body:GetHeight(), 0.5)
    H.truthy(Stub.within(win.body, win), "body inside at " .. label)
    H.falsy(Stub.overlaps(win.statusBar, win.body), "the page starts under the status strip at " .. label)
    local left, right = win.body:GetLeft(), win.body:GetRight()
    A.UI.Window.SetMode("search")
    Stub.settle(env)
    H.near(left, win.body:GetLeft(), 0.5, "same side margins as the Search page at " .. label)
    H.near(right, win.body:GetRight(), 0.5)
    A.UI.Window.SetMode("overview")
    Stub.settle(env)
  end
end)

test("the Search page is the search row, categories and the item list, which reaches the edge with nothing picked", function()
  local A, env = boot()
  local win = A.UI.Window.Get()
  win:Show()
  A.UI.Window.SetMode("search")
  for _, size in ipairs(SIZES) do
    Stub.resize(env, win, size[1], size[2])
    local label = size[1] .. "x" .. size[2]
    H.truthy(win.searchRow:IsShown())
    H.truthy(win.catPanel:IsShown())
    H.truthy(win.resultsPanel:IsShown())
    H.falsy(win.overviewPanel:IsShown())
    H.falsy(win.detailPanel:IsShown(), "no detail panel at " .. label)
    H.near(win.resultsPanel:GetRight(), win.body:GetRight(), 0.5, "the list takes the room at " .. label)
    H.near(win.resultsPanel:GetLeft() - win.catPanel:GetRight(), 6, 0.5)
    H.falsy(Stub.overlaps(win.searchRow, win.body))
  end
end)

test("picking an item opens the detail panel beside the list on either page, and closing it gives the room back", function()
  local A, env = boot()
  local win = A.UI.Window.Get()
  win:Show()
  Stub.resize(env, win, 1200, 700)
  local lists = { overview = win.overviewPanel, top = win.topPanel, search = win.resultsPanel, finder = win.finderPanel }
  for _, mode in ipairs({ "overview", "top", "search", "finder" }) do
    A.UI.Window.SetMode(mode)
    local list = lists[mode]
    A.Controller.Select(12359)
    Stub.settle(env)
    H.truthy(win.detailPanel:IsShown(), mode)
    H.truthy(win.splitter:IsShown() and win.collapseButton:IsShown(), "the divider comes with it on " .. mode)
    H.truthy(list:IsShown())
    H.falsy(Stub.overlaps(list, win.detailPanel), mode)
    H.near(win.detailPanel:GetLeft() - list:GetRight(), 6, 0.5, "the usual gap on " .. mode)
    H.near(win.detailPanel:GetRight(), win.body:GetRight(), 0.5)
    H.truthy(list:GetWidth() >= 360, mode .. " list keeps its room: " .. list:GetWidth())
    A.Controller.Select(nil)
    Stub.settle(env)
    H.falsy(win.detailPanel:IsShown())
    H.near(list:GetRight(), win.body:GetRight(), 0.5, "the list has the room back on " .. mode)
  end
end)

test("hiding the overview gives the detail panel the whole page", function()
  local A, env = boot()
  local win = withDetail(A, env, "overview")
  Stub.resize(env, win, 1200, 700)
  H.truthy(win.collapseButton.tip:find("overview", 1, true), win.collapseButton.tip)
  win.collapseButton:Click()
  Stub.settle(env)
  H.falsy(win.overviewPanel:IsShown())
  H.near(win.detailPanel:GetWidth(), win.body:GetWidth(), 0.5)
  H.truthy(win.collapseButton.tip:find("Show the overview", 1, true))
  A.Controller.Select(nil)
  Stub.settle(env)
  H.truthy(win.overviewPanel:IsShown(), "closing the item brings the overview back")
end)

test("each page remembers the item that was open on it", function()
  local A, env = boot()
  local win = A.UI.Window.Get()
  win:Show()
  A.Controller.Select(111)                   -- on the Overview
  A.UI.Window.SetMode("search")
  H.eq(A.Controller.state.selected, nil, "the Search page has nothing open yet")
  H.falsy(win.detailPanel:IsShown())
  A.Controller.Select(222)
  A.UI.Window.SetMode("overview")
  H.eq(A.Controller.state.selected, 111)
  H.truthy(win.detailPanel:IsShown())
  A.UI.Window.SetMode("search")
  H.eq(A.Controller.state.selected, 222)
  A.UI.Window.SetMode("finder")
  H.eq(A.Controller.state.selected, nil, "nor has the Deal Finder")
  A.Controller.Select(333)
  A.UI.Window.SetMode("top")
  H.eq(A.Controller.state.selected, nil)
  A.UI.Window.SetMode("finder")
  H.eq(A.Controller.state.selected, 333)
  A.UI.Window.SetMode("overview")
  H.eq(A.Controller.state.selected, 111)
end)

test("the divider's button names the list it hides on the Deal Finder page", function()
  local A, env = boot()
  local win = withDetail(A, env, "finder")
  H.truthy(win.collapseButton.tip:find("the deal finder", 1, true), win.collapseButton.tip)
  win.collapseButton:Click()
  Stub.settle(env)
  H.falsy(win.finderPanel:IsShown())
  H.truthy(win.collapseButton.tip:find("Show the deal finder", 1, true), win.collapseButton.tip)
end)

test("ExpandResults shows the Search page", function()
  local A, env = boot()
  A.UI.Window.Get():Show()
  H.eq(A.UI.Window.mode, "overview")
  A.UI.Window.ExpandResults()
  H.eq(A.UI.Window.mode, "search")
end)

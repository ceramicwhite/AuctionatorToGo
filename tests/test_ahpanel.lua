local H = require("harness")
local Boot = require("boot_ui")
local Stub = require("ui_stub")
local test = H.test

-- The price history panel beside the Auction House (UI/AHPanel.lua): the item view the window has, attached to the right edge of the
-- game's Auction House while an item is clicked there. The Auction House here is a stub frame with the methods the real one
-- calls when an item is picked (AuctionHouseFrame:SelectBrowseResult, :SetPostItem, AuctionsFrame:SelectItemKey).

local function plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

local function itemKey(id, level)
  return { itemID = id, itemLevel = level or 0, itemSuffix = 0, battlePetSpeciesID = 0 }
end

-- Auctionator's event bus (Source/Utilities/EventBusMixin.lua).
local function newBus()
  local bus = { registered = {} }
  function bus:Register(listener, names)
    if listener.ReceiveEvent == nil then error("Attempted to register an invalid listener!") end
    for _, name in ipairs(names) do
      self.registered[name] = self.registered[name] or {}
      table.insert(self.registered[name], listener)
    end
    return self
  end
  function bus.fire(name, ...)
    for _, listener in ipairs(bus.registered[name] or {}) do listener:ReceiveEvent(name, ...) end
  end
  return bus
end

-- o.late: the Auction House frame is made by the test (s.make) after the opening. o.noHook: a client with no hooksecurefunc.
-- o.bus: Auctionator has an event bus with its Selling tab's events. o.off: the option is switched off before anything happens.
local function setup(o)
  o = o or {}
  local s = { lines = {}, browse = 0, posted = 0, keys = 0 }
  local hook = function(obj, name, fn)
    local original = obj[name]
    obj[name] = function(...)
      local result = original(...)
      fn(...)
      return result
    end
  end
  local env = {
    C_AuctionHouse = { GetItemKeyFromItem = function(location) return location.key end },
    Enum = { PlayerInteractionType = { Auctioneer = 21 } },
    print = function(m) s.lines[#s.lines + 1] = plain(tostring(m)) end,
  }
  if not o.noHook then env.hooksecurefunc = hook end
  local A, e = Boot.boot({ env = env })
  s.A, s.env = A, e
  A.Set("autoScan", false)          -- (the opening of the Auction House starts no scan here, and makes no tab)
  A.Set("scanTab", false)
  if o.off then A.Set("ahPanel", false) end
  if o.bus then
    s.bus = newBus()
    e.Auctionator.EventBus = s.bus
    e.Auctionator.Selling = { Events = { SellSearchStart = "sell_search_start", BagItemClicked = "bag_item_clicked" } }
    e.Auctionator.Buying = { Events = { ShowItemBuy = "buy show item", ShowCommodityBuy = "buy show commodity" } }
  end

  function s.make()
    local ahf = e.CreateFrame("Frame", "AuctionHouseFrame", e.UIParent)
    ahf:SetSize(800, 538)           -- the real Auction House's size
    ahf:SetPoint("CENTER", e.UIParent, "CENTER", 0, 0)
    function ahf:SelectBrowseResult() s.browse = s.browse + 1 end
    function ahf:SetPostItem() s.posted = s.posted + 1 end
    ahf.AuctionsFrame = e.CreateFrame("Frame", nil, ahf)
    function ahf.AuctionsFrame:SelectItemKey() s.keys = s.keys + 1 end
    s.ahf = ahf
    return ahf
  end
  if not o.late then s.make() end

  -- timers a frame or a few seconds away
  function s.flush()
    local queue, again = e.C_Timer.queue, true
    while again do
      again = false
      for i, item in ipairs(queue) do
        if item.sec < 5 then
          table.remove(queue, i)
          item.fn()
          again = true
          break
        end
      end
    end
  end
  function s.settle() s.flush(); Stub.settle(e) end
  function s.open() A.FireEvent("AUCTION_HOUSE_SHOW"); s.flush() end
  function s.click(id, level)
    s.ahf:SelectBrowseResult({ itemKey = itemKey(id, level), minPrice = 100 })
    s.settle()
  end
  function s.panel() return e.AuctionatorToGoSidePanel end
  function s.view() return A.UI.AHPanel.view end
  function s.text() return table.concat(s.lines, "\n") end
  return s
end

-- ---------------------------------------------------------------------------
-- Opening on a click
-- ---------------------------------------------------------------------------
test("clicking an item in the Auction House opens a panel on its right edge, with that item's header, prices and history", function()
  local s = setup()
  s.open()
  H.eq(s.panel(), nil, "nothing is made until an item is clicked")
  s.click(12359)
  local p, v = s.panel(), s.view()
  H.truthy(p:IsShown())
  H.eq(p:GetParent(), s.ahf, "it belongs to the Auction House: it moves and hides with it")
  H.eq(plain(v.name:GetText()), "Thorium Bar")
  H.eq(plain(v.stat.lowest.value:GetText()), "1g 12s 40c")
  H.eq(#v.history.graph.layout.points, 5, "the price graph is drawn")
  H.truthy(p:GetLeft() >= s.ahf:GetRight(), "beside the Auction House, not over it")
  H.near(p:GetTop(), s.ahf:GetTop(), 0.5, "as tall as it")
  H.near(p:GetBottom(), s.ahf:GetBottom(), 0.5)
  H.eq(p:GetWidth(), s.A.UI.AHPanel.WIDTH)
  H.truthy(p:IsMouseEnabled(), "clicks on it do not reach the world behind")
  H.eq(s.browse, 1, "the game's own call went through")
end)

test("it has tabs for the history, your activity and where you own the item, as the window's panel does", function()
  local s = setup()
  s.open()
  s.click(12359)
  local v = s.view()
  for _, key in ipairs({ "history", "activity", "owned" }) do H.truthy(v.tabs.buttons[key], key) end
  v.tabs:Select("activity")
  s.settle()
  H.truthy(v.activity:IsShown())
  H.falsy(v.history:IsShown())
  H.truthy(Stub.within(v.content, s.panel()))
end)

test("clicking another item shows that one in the same panel", function()
  local s = setup()
  s.open()
  s.click(12359)
  local first, frame = s.view(), s.panel()
  s.click(10620)
  local v = s.view()
  H.truthy(v == first and s.panel() == frame, "the same panel, not a new one")
  H.eq(plain(v.name:GetText()), "Thorium Ore")
  H.eq(plain(v.stat.lowest.value:GetText()), "48s 10c")
  H.eq(#v.history.table.list.data, 2)
end)

test("an item picked to sell, and one picked in My Auctions, open it too", function()
  local s = setup()
  s.open()
  s.ahf:SetPostItem({ key = itemKey(10620) })
  s.settle()
  H.eq(plain(s.view().name:GetText()), "Thorium Ore")
  s.ahf.AuctionsFrame:SelectItemKey(itemKey(12363))
  s.settle()
  H.eq(plain(s.view().name:GetText()), "Arcane Crystal")
  H.eq({ s.posted, s.keys }, { 1, 1 }, "the game's own calls went through")
end)

-- what Auctionator sends for an item picked on its Selling tab: a posting item (Source/Groups/Utilities.lua ToPostingItem)
local function posting(id, level)
  return { itemID = id, itemLevel = level or 0, itemLink = "|cffffffff|Hitem:" .. id .. "::::::::60:::::::::|h[Item]|h|r" }
end

test("an item picked on Auctionator's Selling tab opens it, at the level it has", function()
  local s = setup({ bus = true })
  s.open()
  s.bus.fire("bag_item_clicked", posting(12363))
  s.settle()
  H.eq(plain(s.view().name:GetText()), "Arcane Crystal")
  s.bus.fire("bag_item_clicked", posting(19019, 60))
  s.settle()
  H.eq(s.view().history.variantKey, "g:19019:60")
end)

test("a row clicked in Auctionator's Shopping results opens its item, for an item and for a commodity", function()
  local s = setup({ bus = true })
  s.open()
  s.bus.fire("buy show item", { itemKey = itemKey(19019, 60) }, {})
  s.settle()
  H.eq(plain(s.view().name:GetText()), "Thunderfury")
  H.eq(s.view().history.variantKey, "g:19019:60")
  s.bus.fire("buy show commodity", { itemKey = itemKey(10620) }, { isCommodity = true })
  s.settle()
  H.eq(plain(s.view().name:GetText()), "Thorium Ore")
end)

test("listening to Auctionator is done once, however often the Auction House opens", function()
  local s = setup({ bus = true })
  s.open(); s.open(); s.open()
  for _, name in ipairs({ "bag_item_clicked", "buy show item", "buy show commodity" }) do
    H.eq(#s.bus.registered[name], 1, name)
  end
end)

test("what Auctionator sends that is not a pick is not heard: its search refreshes, junk, and a pet in a cage", function()
  local s = setup({ bus = true })
  s.open()
  H.eq(s.bus.registered["sell_search_start"], nil, "a refresh of its search is not a pick")
  H.nothrows(function()
    s.bus.fire("bag_item_clicked", nil)
    s.bus.fire("bag_item_clicked", "junk")
    s.bus.fire("bag_item_clicked", {})
    s.bus.fire("bag_item_clicked", { itemID = 82800, itemLevel = 0, itemLink = "|Hbattlepet:7:1:2:3:4:5:6|h[Pet]|h" })
    s.bus.fire("buy show item", nil)
    s.bus.fire("buy show item", {})
    s.bus.fire("buy show commodity", { itemKey = "junk" })
  end)
  H.eq(s.panel(), nil)
end)

test("an Auctionator whose selling events are not what they were is simply not listened to", function()
  local s = setup({ bus = true })
  s.env.Auctionator.Selling = nil
  H.nothrows(function() s.open() end)
  local t = setup({ bus = true })
  t.env.Auctionator.EventBus.Register = function() error("a different bus") end
  H.nothrows(function() t.open() end)
  t.click(12359)
  H.eq(plain(t.view().name:GetText()), "Thorium Bar", "the game's own hooks still work")
end)

test("things that are not an item the addon knows are ignored: pets, empty keys, nothing", function()
  local s = setup()
  s.open()
  H.nothrows(function()
    s.ahf:SelectBrowseResult({ itemKey = { itemID = 82800, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 7 } })
    s.ahf:SelectBrowseResult({ itemKey = {} })
    s.ahf:SelectBrowseResult({ itemKey = { itemID = 0 } })
    s.ahf:SelectBrowseResult({ itemKey = "junk" })
    s.ahf:SelectBrowseResult({})
    s.ahf:SelectBrowseResult(nil)
    s.ahf:SetPostItem({})
    s.ahf:SetPostItem({ key = false })
    s.ahf.AuctionsFrame:SelectItemKey(nil)
    s.settle()
  end)
  H.eq(s.panel(), nil, "no panel for any of them")
end)

test("a click on something the addon has no prices for still opens the panel, with dashes", function()
  local s = setup()
  s.open()
  s.click(99999)
  local v = s.view()
  H.truthy(s.panel():IsShown())
  H.eq(plain(v.stat.lowest.value:GetText()), "—")
end)

-- ---------------------------------------------------------------------------
-- Gear: the version that was clicked
-- ---------------------------------------------------------------------------
test("gear opens on the version with the level that was clicked, and a click without one goes back to the base", function()
  local s = setup()
  s.open()
  s.click(19019, 60)
  local v = s.view()
  H.eq(v.history.variantKey, "g:19019:60")
  H.eq(v.history.graph.layout.points[1].low, 5200000, "that version's own prices are drawn")
  s.click(19019, 0)
  H.eq(v.history.variantKey, "19019", "the base again")
  s.click(19019, 99)
  H.eq(v.history.variantKey, "19019", "a level with no prices of its own leaves it as it was")
  s.click(19019, 60)
  s.click(12359)
  H.falsy(v.history.variantCycle:IsShown(), "an item with one version has no selector")
  s.click(19019, 60)
  H.eq(v.history.variantKey, "g:19019:60", "and it opens on the clicked version again")
end)

-- ---------------------------------------------------------------------------
-- Closing, and the option
-- ---------------------------------------------------------------------------
test("the X is at the panel's top right and closes it until the next click", function()
  local s = setup()
  s.open()
  s.click(12359)
  local p, v = s.panel(), s.view()
  H.eq(v.backButton.label:GetText(), "x")
  H.truthy(Stub.within(v.backButton, p))
  H.truthy(v.backButton:GetRight() > p:GetRight() - 20, "at its right edge")
  H.truthy(v.backButton:GetTop() < p:GetTop() + 20, "at its top")
  v.backButton:Click()
  H.falsy(p:IsShown())
  s.A.Bus.Fire("DATA_RELOADED")
  s.A.Bus.Fire("WATCH_CHANGED")
  s.settle()
  H.falsy(p:IsShown(), "new prices do not bring it back")
  s.click(10620)
  H.truthy(p:IsShown())
  H.eq(plain(v.name:GetText()), "Thorium Ore")
end)

test("a panel the player closed stays closed until they pick an item again, in the Auction House or on Auctionator's tabs", function()
  local s = setup({ bus = true })
  s.open()
  s.bus.fire("bag_item_clicked", posting(12359))
  s.settle()
  s.view().backButton:Click()
  s.bus.fire("sell_search_start", itemKey(12359))        -- (Auctionator searches again after a post, and when it refreshes)
  s.A.Bus.Fire("DATA_RELOADED")
  s.settle()
  H.falsy(s.panel():IsShown(), "the x was meant")
  s.bus.fire("bag_item_clicked", posting(12359))
  s.settle()
  H.truthy(s.panel():IsShown(), "picking the item on the Selling tab again opens it")
  s.view().backButton:Click()
  s.bus.fire("buy show item", { itemKey = itemKey(12359) }, {})
  s.settle()
  H.truthy(s.panel():IsShown(), "so does a Shopping row")
  s.view().backButton:Click()
  s.click(12359)
  H.truthy(s.panel():IsShown(), "and a click in the Buy tab")
end)

test("it is on by default, and the option turns it off and on", function()
  local s = setup()
  H.eq(s.A.Get("ahPanel"), true)
  s.open()
  s.click(12359)
  local p = s.panel()
  H.truthy(p:IsShown())
  s.A.Set("ahPanel", false)
  H.falsy(p:IsShown(), "switching it off while it shows closes it")
  s.click(10620)
  H.falsy(p:IsShown(), "and a click opens nothing")
  s.A.Set("ahPanel", true)
  s.click(10620)
  H.truthy(p:IsShown())
  H.eq(plain(s.view().name:GetText()), "Thorium Ore")
end)

test("with the option off from the start, no panel is even made", function()
  local s = setup({ off = true })
  s.open()
  s.click(12359)
  s.ahf:SetPostItem({ key = itemKey(10620) })
  H.eq(s.panel(), nil)
  H.eq(s.A.UI.AHPanel.DebugLines()[1], "Auction House panel: switched off in the options")
end)

test("closing the Auction House hides the panel, and it stays hidden when the Auction House is opened again", function()
  local s = setup()
  s.open()
  s.click(12359)
  s.A.FireEvent("AUCTION_HOUSE_CLOSED")
  H.falsy(s.panel():IsShown())
  s.open()
  H.falsy(s.panel():IsShown(), "no item has been clicked in this visit")
  s.click(12359)
  H.truthy(s.panel():IsShown())
end)

-- ---------------------------------------------------------------------------
-- Where it goes
-- ---------------------------------------------------------------------------
test("with no room on the right of the Auction House the panel goes on its left, and back when there is room again", function()
  local s = setup()
  s.open()
  s.ahf:ClearAllPoints()
  s.ahf:SetPoint("TOPRIGHT", s.env.UIParent, "TOPRIGHT", -10, -100)
  s.click(12359)
  local p = s.panel()
  H.truthy(p:GetRight() <= s.ahf:GetLeft() + 0.5, "on the left")
  H.truthy(p:GetLeft() >= 0, "and on the screen")
  s.ahf:ClearAllPoints()
  s.ahf:SetPoint("CENTER", s.env.UIParent, "CENTER", 0, 0)
  s.click(12359)
  H.truthy(p:GetLeft() >= s.ahf:GetRight() - 0.5, "on the right again")
end)

test("with room on neither side it stays on the right", function()
  local s = setup()
  s.open()
  s.ahf:SetSize(1800, 538)
  s.click(12359)
  H.truthy(s.panel():GetLeft() >= s.ahf:GetRight() - 0.5)
end)

-- ---------------------------------------------------------------------------
-- Its own item, beside the window's
-- ---------------------------------------------------------------------------
test("the panel and the window show different items at once, and clicking in the Auction House does not move the window's", function()
  local s = setup()
  local win = Boot.open(s.A, s.env)
  s.A.Controller.Select(10620)
  s.settle()
  s.open()
  s.click(12359)
  H.eq(s.A.Controller.state.selected, 10620, "the window keeps its own item")
  H.eq(plain(win.itemView.name:GetText()), "Thorium Ore")
  H.eq(plain(s.view().name:GetText()), "Thorium Bar")
  s.A.Controller.Select(12363)
  s.settle()
  H.eq(plain(win.itemView.name:GetText()), "Arcane Crystal")
  H.eq(plain(s.view().name:GetText()), "Thorium Bar", "and the window's choice does not move the panel's")
end)

test("the panel is not redrawn for the window's choices, nor while it is closed", function()
  local s = setup()
  local win = Boot.open(s.A, s.env)
  s.open()
  s.click(12359)
  local history = s.view().history
  local real, drawn = s.A.UI.TabHistory.Update, 0
  s.A.UI.TabHistory.Update = function(view, ...)
    if view == history then drawn = drawn + 1 end
    return real(view, ...)
  end
  s.A.Controller.Select(10620)
  s.settle()
  H.eq(drawn, 0, "the window's selection is not the panel's")
  s.A.Bus.Fire("DATA_RELOADED")
  H.eq(drawn, 1, "new data is")
  s.view().backButton:Click()
  s.A.Bus.Fire("DATA_RELOADED")
  s.A.Bus.Fire("LEDGER_UPDATED")
  H.eq(drawn, 1, "but not while the panel is closed: it is drawn when it opens again")
  s.click(12359)
  H.eq(drawn, 2)
end)

test("the Watch button on the panel watches its own item, and the window's button follows when it shows the same one", function()
  local s = setup()
  local win = Boot.open(s.A, s.env)
  s.A.Controller.Select(12359)
  s.settle()
  s.open()
  s.click(12359)
  local v = s.view()
  H.falsy(s.A.History.IsWatched(12359))
  v.watchButton:Click()
  H.truthy(s.A.History.IsWatched(12359))
  H.eq(v.watchButton.label:GetText(), "Watching")
  H.eq(win.itemView.watchButton.label:GetText(), "Watching", "the window's too")
  s.A.Controller.Select(nil)
  s.settle()
  v.watchButton:Click()
  H.falsy(s.A.History.IsWatched(12359), "with nothing selected in the window it still works")
end)

test("the Link button on the panel links its own item", function()
  local linked = {}
  local s = setup()
  s.env.ChatEdit_InsertLink = function(l) linked[#linked + 1] = l; return true end
  s.open()
  s.click(12359)
  s.view().linkButton:Click()
  H.truthy(linked[1] and linked[1]:find("Hitem:12359", 1, true))
end)

test("new prices from a scan reach the panel while it shows", function()
  local s = setup()
  s.open()
  s.click(12359)
  local v = s.view()
  H.eq(plain(v.stat.quantity.value:GetText()), "44 / —")
  Boot.scan(s.A, s.env, { ["12359"] = { { price = 11240, available = 5 }, { price = 11900, available = 35 } } })
  s.flush()
  H.eq(plain(v.stat.quantity.value:GetText()), "40 / 5")
end)

-- ---------------------------------------------------------------------------
-- Never in the game's way
-- ---------------------------------------------------------------------------
test("the hooks are made once, however often the Auction House opens", function()
  local s = setup()
  local detail = s.A.UI.Detail
  local real, drawn = detail.UpdateView, 0
  detail.UpdateView = function(iv, ...)
    if iv == s.A.UI.AHPanel.view then drawn = drawn + 1 end
    return real(iv, ...)
  end
  s.open(); s.open(); s.open()
  s.click(12359)
  H.eq(drawn, 1, "one click, one draw")
  H.eq(s.browse, 1)
end)

test("an error while the panel draws never reaches the Auction House's own call", function()
  local s = setup()
  s.open()
  s.A.UI.Detail.UpdateView = function() error("a panel that cannot draw") end
  H.nothrows(function() s.ahf:SelectBrowseResult({ itemKey = itemKey(12359) }) end)
  H.nothrows(function() s.ahf:SetPostItem({ key = itemKey(12359) }) end)
  H.nothrows(function() s.ahf.AuctionsFrame:SelectItemKey(itemKey(12359)) end)
  H.eq({ s.browse, s.posted, s.keys }, { 1, 1, 1 })
  H.truthy(s.A.UI.AHPanel.lastError, "kept for /atg debug")
end)

test("an Auction House that is made after the first try gets its hooks when it appears", function()
  local s = setup({ late = true })
  s.A.FireEvent("AUCTION_HOUSE_SHOW")          -- (no frame yet: it tries again a moment later)
  H.nothrows(function() s.A.UI.AHPanel.DebugLines() end)
  s.make()
  s.flush()
  s.click(12359)
  H.truthy(s.panel():IsShown())
end)

test("the newer opening event installs the hooks too", function()
  local s = setup()
  s.A.FireEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 21)
  s.flush()
  s.click(12359)
  H.truthy(s.panel():IsShown())
end)

test("a client with no hooksecurefunc gets no panel, and says why in the diagnostics", function()
  local s = setup({ noHook = true })
  H.nothrows(function() s.open() end)
  s.ahf:SelectBrowseResult({ itemKey = itemKey(12359) })
  H.eq(s.panel(), nil)
  local text = table.concat(s.A.Debug.Lines(), "\n")
  H.truthy(text:find("Auction House panel: not hooked", 1, true), text)
  H.truthy(text:find("this client has no hooksecurefunc", 1, true), text)
end)

test("the diagnostics say the panel is hooked once it is", function()
  local s = setup()
  s.open()
  local text = table.concat(s.A.Debug.Lines(), "\n")
  H.truthy(text:find("Auction House panel: ok", 1, true), text)
end)

test("a game with no Auction House frame at all does nothing and breaks nothing", function()
  local s = setup({ late = true })
  H.nothrows(function() s.open() end)
  H.eq(s.panel(), nil)
  local text = table.concat(s.A.UI.AHPanel.DebugLines(), "\n")
  H.truthy(text:find("not hooked", 1, true), text)
end)

test("the room on each side is measured in screen pixels, whatever the Auction House's scale", function()
  local s = setup()
  s.open()
  s.ahf.GetEffectiveScale = function() return 1.5 end          -- the Auction House is drawn half as big again as the screen's own scale
  s.ahf:ClearAllPoints()
  s.ahf:SetPoint("TOPLEFT", s.env.UIParent, "TOPLEFT", 100, -100)
  s.ahf:SetSize(1000, 538)       -- (1500 pixels wide on the screen: right edge at 1650 of 1920, and 342 * 1.5 = 513 would not fit)
  s.click(12359)
  H.truthy(s.panel():GetLeft() >= s.ahf:GetRight() - 0.5, "no room on the left either (150 pixels): it stays on the right")
  s.ahf:ClearAllPoints()
  s.ahf:SetPoint("TOPLEFT", s.env.UIParent, "TOPLEFT", 500, -100)     -- right edge at 750 * ... = 1500 + 750 = 2250: off the screen; 500 * 1.5 = 750 free on the left
  s.click(12359)
  H.truthy(s.panel():GetRight() <= s.ahf:GetLeft() + 0.5, "750 pixels free on the left: it goes there")
end)

test("a panel that failed to build is built again at the next click, not left dead", function()
  local s = setup()
  s.open()
  local real = s.A.UI.Detail.NewView
  local fail = true
  s.A.UI.Detail.NewView = function(...)
    if fail then error("a view that cannot be made") end
    return real(...)
  end
  H.nothrows(function() s.ahf:SelectBrowseResult({ itemKey = itemKey(12359) }) end)
  H.eq(s.view(), nil)
  fail = false
  local frame = s.panel()
  s.click(12359)
  H.truthy(s.view() and s.panel():IsShown())
  H.eq(s.panel(), frame, "into the frame that was already made, not a second")
  H.eq(plain(s.view().name:GetText()), "Thorium Bar")
end)

test("the graph's range is the setting, shared by the panel and the window", function()
  local s = setup()
  local win = Boot.open(s.A, s.env)
  s.A.Controller.Select(12359)
  s.settle()
  s.open()
  s.click(12359)
  H.eq(s.view().history.range, 21)
  s.view().history.rangeButtons[90]:Click()
  H.eq(s.A.Get("historyRange"), 90)
  s.A.Bus.Fire("DATA_RELOADED")
  s.settle()
  H.eq(win.itemView.history.range, 90, "the window follows the next time it draws")
  H.truthy(win.itemView.history.rangeButtons[90].active)
end)

test("the chart in the panel is candles, with its style buttons and caption inside the panel's narrow width, and the style is shared", function()
  local s = setup()
  local win = Boot.open(s.A, s.env)
  s.A.Controller.Select(12359)
  s.settle()
  s.open()
  s.click(12359)
  local p, g = s.panel(), s.view().history.graph
  H.eq(g.layout.style, "candles")
  H.eq(g.bodies.used, 5)
  for name, b in pairs(g.styleButtons) do
    H.truthy(Stub.within(b, p), name .. " button is inside the panel")
    H.falsy(Stub.overlaps(b, g.plot), name .. " button is clear of the plot")
  end
  H.falsy(Stub.overlaps(g.styleButtons.candles, g.styleButtons.line))
  H.truthy(Stub.within(g.caption, p))
  H.falsy(Stub.overlaps(g.caption, g.styleButtons.candles))
  for name, b in pairs(g.zoomButtons) do
    H.truthy(Stub.within(b, p), name .. " is inside the panel")
    H.falsy(Stub.overlaps(b, g.plot) or Stub.overlaps(b, g.caption) or Stub.overlaps(b, g.styleButtons.candles), name .. " is clear of the rest")
  end
  H.truthy(g.caption:IsShown() and g.caption:GetWidth() >= 70, "the caption has room at the panel's usual width: " .. g.caption:GetWidth())
  H.falsy(Stub.overlaps(g.styleButtons.candles, s.view().history.rangeRow), "nor over the range buttons")
  H.truthy(g.plot:GetWidth() > 150 and g.plot:GetHeight() >= 60, "a plot worth drawing in")
  g.styleButtons.line:Click()
  H.eq(s.A.Get("chartStyle"), "line")
  s.A.Bus.Fire("DATA_RELOADED")
  s.settle()
  H.eq(win.itemView.history.graph.layout.style, "line", "the window follows the next time it draws")
  H.truthy(win.itemView.history.graph.styleButtons.line.active)
end)

test("the option is in the options dialog, and its box turns the panel off", function()
  local s = setup()
  s.A.UI.Settings.Toggle()
  local S = s.A.UI.Settings
  H.truthy(S.ahPanelCheck.check:IsShown(), "on")
  S.ahPanelCheck:Click()
  H.eq(s.A.Get("ahPanel"), false)
  H.falsy(S.ahPanelCheck.check:IsShown())
  S.ahPanelCheck:Click()
  H.eq(s.A.Get("ahPanel"), true)
end)

-- ---------------------------------------------------------------------------
-- Not attached to the Auction House: moved, resized, and remembered
-- ---------------------------------------------------------------------------
-- With "Keep it attached to the Auction House" off (ahPanelAttached) the panel is a window of its own on the screen: it is dragged
-- by anything in it that is not a control, resized by a grip at its bottom-right corner, and comes back where it was left, at the size
-- it was left, whenever an item is clicked. The game moves and sizes the frame while the mouse is down (StartMoving, StartSizing),
-- which the stub only notes; a test stands in for it by placing the frame, then fires the script that ends the drag.
local function detach(s) s.A.Set("ahPanelAttached", false) end

-- (the game counts GetTop up from the bottom of the screen: a panel anchored 60 below its top is at the screen's height less 60)
local function fromTop(s, distance) return s.env.UIParent:GetTop() - distance end

local function dragTo(s, point, x, y)
  local p = s.panel()
  -- the game sends OnDragStart only to a frame registered for the button, and raises an error from StartMoving on a frame that is not movable
  H.truthy(p:IsMovable(), "made movable")
  H.eq(p.__dragButtons and p.__dragButtons[1], "LeftButton", "registered for the left button's drag")
  Stub.fire(p, "OnDragStart")
  H.truthy(p.__moving, "the game was asked to move it")
  p:ClearAllPoints()
  p:SetPoint(point, s.env.UIParent, point, x, y)
  Stub.fire(p, "OnDragStop")
  H.falsy(p.__moving, "and told to stop")
end

local function resizeTo(s, w, h)
  local p, grip = s.panel(), s.A.UI.AHPanel.grip
  H.truthy(p:IsResizable(), "made resizable")
  Stub.fire(grip, "OnMouseDown", "LeftButton")
  H.eq(p.__sizing, "BOTTOMRIGHT", "the game was asked to resize it from its bottom-right corner")
  p:SetSize(w, h)
  Stub.fire(grip, "OnMouseUp", "LeftButton")
  H.falsy(p.__sizing)
  s.settle()
end

test("it is attached by default, and there it can be neither dragged nor resized", function()
  local s = setup()
  H.eq(s.A.Get("ahPanelAttached"), true)
  s.open()
  s.click(12359)
  local p = s.panel()
  Stub.fire(p, "OnDragStart")
  H.falsy(p.__moving, "a drag does not pull it off the Auction House")
  H.falsy(s.A.UI.AHPanel.grip:IsShown(), "no resize grip")
  H.eq(p:GetNumPoints(), 2, "held by two anchors on the Auction House")
  H.falsy(p:IsClampedToScreen())
end)

test("detached, it is a frame of its own on the screen: beside the Auction House to begin with, with a grip and a strata above it", function()
  local s = setup()
  detach(s)
  s.open()
  s.click(12359)
  local p, AHPanel = s.panel(), s.A.UI.AHPanel
  H.eq(p:GetParent(), s.env.UIParent, "not the Auction House's child: it does not move with it, and its own scale is the screen's")
  H.eq(p:GetNumPoints(), 1, "one anchor, so it can be moved")
  H.eq(p:GetWidth(), AHPanel.WIDTH)
  H.near(p:GetHeight(), s.ahf:GetHeight(), 0.5, "as tall as the Auction House to begin with")
  H.truthy(p:GetLeft() >= s.ahf:GetRight(), "beside it, not over it")
  H.truthy(p:IsClampedToScreen(), "it cannot be lost off the screen")
  H.eq(p:GetFrameStrata(), "HIGH", "above the Auction House and the other addons' panels")
  H.truthy(AHPanel.grip:IsShown())
  H.truthy(Stub.within(AHPanel.grip, p), "in the panel's corner")
  H.truthy(AHPanel.grip:GetRight() > p:GetRight() - 20 and AHPanel.grip:GetBottom() > p:GetBottom() - 20, "the bottom right one")
  H.eq(plain(s.view().name:GetText()), "Thorium Bar")
end)

test("detached, a drag moves it and the place is saved; it comes back there for every item clicked, even if the Auction House has moved", function()
  local s = setup()
  detach(s)
  s.open()
  s.click(12359)
  dragTo(s, "TOPLEFT", 40, -60)
  local g = s.A.db.sidePanel
  H.eq({ g.point, g.relPoint, g.x, g.y }, { "TOPLEFT", "TOPLEFT", 40, -60 }, "saved with the player's data")
  s.ahf:ClearAllPoints()
  s.ahf:SetPoint("TOPLEFT", s.env.UIParent, "TOPLEFT", 300, -50)
  s.click(10620)
  local p = s.panel()
  H.eq({ p:GetLeft(), p:GetTop() }, { 40, fromTop(s, 60) }, "not beside the Auction House any more: where the player left it")
  H.eq(plain(s.view().name:GetText()), "Thorium Ore")
  s.A.FireEvent("AUCTION_HOUSE_CLOSED")
  s.open()
  s.click(12363)
  H.eq({ p:GetLeft(), p:GetTop() }, { 40, fromTop(s, 60) }, "and on the next visit")
end)

test("detached, a position and size saved in an earlier session are used the first time it opens", function()
  local s = setup()
  detach(s)
  s.A.db.sidePanel = { point = "TOPLEFT", relPoint = "TOPLEFT", x = 100, y = -80, w = 420, h = 600 }
  s.open()
  s.click(12359)
  local p = s.panel()
  H.eq({ p:GetLeft(), p:GetTop(), p:GetWidth(), p:GetHeight() }, { 100, fromTop(s, 80), 420, 600 })
end)

test("detached, the grip resizes it from its bottom-right corner, what is in it follows, and the size is saved", function()
  local s = setup()
  detach(s)
  s.open()
  s.click(12359)
  local p, v = s.panel(), s.view()
  local plot = v.history.graph.plot
  local was = plot:GetWidth()
  resizeTo(s, 520, 700)
  H.eq({ p:GetWidth(), p:GetHeight() }, { 520, 700 })
  H.truthy(plot:GetWidth() > was + 150, "the graph is wider: " .. was .. " -> " .. plot:GetWidth())
  H.truthy(Stub.within(v.history.rangeRow, p) and Stub.within(v.backButton, p), "and the controls are still inside")
  local g = s.A.db.sidePanel
  H.eq({ g.w, g.h }, { 520, 700 })
  s.view().backButton:Click()
  s.click(10620)
  H.eq({ p:GetWidth(), p:GetHeight() }, { 520, 700 }, "the same size when it opens again")
end)

test("detached, its size stays between what it can be drawn in and the screen, whatever was saved", function()
  local s = setup()
  detach(s)
  local AHPanel = s.A.UI.AHPanel
  s.A.db.sidePanel = { w = 10, h = 10 }
  s.open()
  s.click(12359)
  local p = s.panel()
  H.eq({ p:GetWidth(), p:GetHeight() }, { AHPanel.MIN_W, AHPanel.MIN_H }, "no smaller than it can be drawn")
  local maxW, maxH = p.__bounds[3], p.__bounds[4]
  H.eq({ p.__bounds[1], p.__bounds[2] }, { AHPanel.MIN_W, AHPanel.MIN_H }, "the game is told the same limits for a drag")
  H.truthy(maxW <= s.env.UIParent:GetWidth() and maxH <= s.env.UIParent:GetHeight() and maxW > 1000 and maxH > 700, "up to most of the screen")
  s.A.db.sidePanel = { w = 99999, h = 99999 }
  s.click(12359)
  H.eq({ p:GetWidth(), p:GetHeight() }, { maxW, maxH })
end)

test("at its smallest everything in it still fits and nothing overlaps", function()
  local s = setup()
  detach(s)
  s.open()
  s.click(12359)
  local AHPanel = s.A.UI.AHPanel
  resizeTo(s, 10, 10)               -- (the game stops a drag at its limits; the stub does not, the next opening does)
  s.click(12359)
  local p, v = s.panel(), s.view()
  H.eq({ p:GetWidth(), p:GetHeight() }, { AHPanel.MIN_W, AHPanel.MIN_H })
  local g = v.history.graph
  for name, b in pairs(g.styleButtons) do
    H.truthy(Stub.within(b, p), name .. " button is inside")
    H.falsy(Stub.overlaps(b, g.plot), name .. " button is clear of the plot")
  end
  H.falsy(Stub.overlaps(g.styleButtons.candles, g.styleButtons.line))
  H.truthy(Stub.within(g.caption, p))
  H.falsy(Stub.overlaps(g.caption, g.styleButtons.candles))
  for name, b in pairs(g.zoomButtons) do
    H.truthy(Stub.within(b, p), name .. " is inside")
    H.falsy(Stub.overlaps(b, g.plot) or Stub.overlaps(b, g.caption) or Stub.overlaps(b, g.styleButtons.candles), name .. " is clear of the rest")
  end
  H.falsy(g.caption:IsShown(), "the caption is left out when it would be cut to half a word (it has " .. g.caption:GetWidth() .. " pixels)")
  H.truthy(g.zoomButtons.zoomIn:IsShown() and g.zoomButtons.zoomOut:IsShown(), "the zoom buttons stay")
  for _, b in ipairs({ v.backButton, v.linkButton, v.watchButton, v.alertButton }) do H.truthy(Stub.within(b, p)) end
  H.falsy(Stub.overlaps(v.alertButton, v.name), "the item's name is not under the buttons")
  H.truthy(g.plot:GetWidth() > 150 and g.plot:GetHeight() >= 60, "a plot worth drawing in")
end)

test("damaged saved geometry is ignored, not an error: the panel opens beside the Auction House at its usual size", function()
  local s = setup()
  detach(s)
  local AHPanel = s.A.UI.AHPanel
  for _, bad in ipairs({ { point = "NOWHERE", relPoint = "TOPLEFT", x = 5, y = 5 }, { point = "TOPLEFT", x = "left", y = {} },
                         { w = "wide", h = false }, "junk" }) do
    s.A.db.sidePanel = bad
    s.open()
    H.nothrows(function() s.click(12359) end)
    local p = s.panel()
    H.truthy(p:IsShown(), tostring(bad))
    H.eq(p:GetNumPoints(), 1)
    H.eq(p:GetWidth(), AHPanel.WIDTH)
    H.truthy(p:GetLeft() >= s.ahf:GetRight(), "beside the Auction House")
    s.A.FireEvent("AUCTION_HOUSE_CLOSED")
  end
end)

test("detached, with no room on the right of the Auction House it starts on its left", function()
  local s = setup()
  detach(s)
  s.open()
  s.ahf:ClearAllPoints()
  s.ahf:SetPoint("TOPRIGHT", s.env.UIParent, "TOPRIGHT", -10, -100)
  s.click(12359)
  local p = s.panel()
  H.eq(p:GetParent(), s.env.UIParent, "detached")
  H.truthy(p:GetRight() <= s.ahf:GetLeft() + 0.5, "on the left")
  H.truthy(p:GetLeft() >= 0, "and on the screen")
end)

test("the option can be changed while the panel shows: it goes between the Auction House and the screen, and keeps its item", function()
  local s = setup()
  s.open()
  s.click(12359)
  local p, AHPanel = s.panel(), s.A.UI.AHPanel
  detach(s)
  H.truthy(p:IsShown(), "still up")
  H.eq(p:GetParent(), s.env.UIParent)
  H.eq(p:GetNumPoints(), 1)
  H.truthy(AHPanel.grip:IsShown())
  dragTo(s, "TOPLEFT", 40, -60)
  resizeTo(s, 500, 650)
  s.A.Set("ahPanelAttached", true)
  H.truthy(p:IsShown())
  H.eq(p:GetParent(), s.ahf, "back on the Auction House")
  H.eq(p:GetNumPoints(), 2)
  H.eq(p:GetWidth(), AHPanel.WIDTH)
  H.near(p:GetHeight(), s.ahf:GetHeight(), 0.5)
  H.truthy(p:GetLeft() >= s.ahf:GetRight(), "on its right edge again")
  H.falsy(AHPanel.grip:IsShown())
  H.falsy(p:IsClampedToScreen())
  H.eq(plain(s.view().name:GetText()), "Thorium Bar")
  detach(s)
  H.eq({ p:GetLeft(), p:GetTop(), p:GetWidth(), p:GetHeight() }, { 40, fromTop(s, 60), 500, 650 }, "and detached again it is where it was left")
end)

test("detached, the x closes it, an item click opens it again where it was, and closing the Auction House takes it down", function()
  local s = setup()
  detach(s)
  s.open()
  s.click(12359)
  dragTo(s, "TOPLEFT", 200, -120)
  local p = s.panel()
  s.view().backButton:Click()
  H.falsy(p:IsShown())
  s.click(10620)
  H.truthy(p:IsShown(), "it pops up on a click in the Auction House")
  H.eq({ p:GetLeft(), p:GetTop() }, { 200, fromTop(s, 120) })
  s.A.FireEvent("AUCTION_HOUSE_CLOSED")
  H.falsy(p:IsShown(), "it is not the Auction House's child any more, so closing it hides the panel by hand")
  s.open()
  H.falsy(p:IsShown(), "and it stays down until an item is clicked")
  s.click(12359)
  H.truthy(p:IsShown())
end)

test("the position and size can be put back: the panel goes beside the Auction House at its usual size, and /atg reset panel does it", function()
  local s = setup()
  detach(s)
  s.open()
  s.click(12359)
  dragTo(s, "TOPLEFT", 40, -60)
  resizeTo(s, 500, 650)
  local p, AHPanel = s.panel(), s.A.UI.AHPanel
  s.A.Slash.Handle("reset panel")
  H.eq(next(s.A.db.sidePanel), nil, "nothing is remembered")
  H.truthy(p:IsShown(), "still up, now in its usual place")
  H.eq(p:GetWidth(), AHPanel.WIDTH)
  H.truthy(p:GetLeft() >= s.ahf:GetRight())
  H.truthy(s.text():find("Panel position and size reset", 1, true), s.text())
  H.nothrows(function() s.A.UI.AHPanel.ResetGeometry() end)
end)

test("a drag or a resize is only saved when the panel is detached", function()
  local s = setup()
  s.open()
  s.click(12359)
  local p = s.panel()
  Stub.fire(p, "OnDragStop")
  Stub.fire(s.A.UI.AHPanel.grip, "OnMouseUp", "LeftButton")
  H.eq(next(s.A.db.sidePanel), nil, "attached, it has no place of its own to save")
end)

test("a new saved file has the setting and the place for the geometry, and an old one gets them", function()
  local s = setup()
  H.eq(s.A.NewDB().settings.ahPanelAttached, true)
  H.eq(type(s.A.NewDB().sidePanel), "table")
  local old = s.A.NewDB()
  old.settings.ahPanelAttached, old.sidePanel = nil, nil
  local filled = s.A.InitDB(old)
  H.eq(filled.settings.ahPanelAttached, true)
  H.eq(type(filled.sidePanel), "table")
end)

test("the options dialog has the box and a button that puts the panel back", function()
  local s = setup()
  s.A.UI.Settings.Toggle()
  local S = s.A.UI.Settings
  H.truthy(S.ahPanelAttachedCheck.check:IsShown(), "on")
  S.ahPanelAttachedCheck:Click()
  H.eq(s.A.Get("ahPanelAttached"), false)
  H.falsy(S.ahPanelAttachedCheck.check:IsShown())
  s.open()
  s.click(12359)
  dragTo(s, "TOPLEFT", 40, -60)
  S.panelResetButton:Click()
  H.eq(next(s.A.db.sidePanel), nil)
  S.ahPanelAttachedCheck:Click()
  H.eq(s.A.Get("ahPanelAttached"), true)
  H.truthy(Stub.within(S.panelResetButton, S.frame), "inside the dialog")
  H.falsy(Stub.overlaps(S.panelResetButton, S.ahPanelAttachedCheck), "and clear of the box")
  H.falsy(Stub.overlaps(S.panelResetButton, S.keepBagsCheck))
end)

test("the diagnostics say which way the panel is placed", function()
  local s = setup()
  s.open()
  H.truthy(table.concat(s.A.Debug.Lines(), "\n"):find("attached to the Auction House", 1, true))
  detach(s)
  H.truthy(table.concat(s.A.Debug.Lines(), "\n"):find("on the screen", 1, true))
end)

test("hovering the grip says how the panel is resized and moved", function()
  local s = setup()
  detach(s)
  s.open()
  s.click(12359)
  local grip = s.A.UI.AHPanel.grip
  local tip = s.env.GameTooltip
  local said = {}
  local add = tip.AddLine
  tip.AddLine = function(self, text, ...) said[#said + 1] = tostring(text); return add(self, text, ...) end
  Stub.fire(grip, "OnEnter")
  H.truthy(tip:IsShown(), "the tooltip is up")
  H.truthy(said[1] and said[1]:find("resize", 1, true), "it says the grip resizes: " .. tostring(said[1]))
  H.truthy(said[2] and said[2]:find("move", 1, true), "and that a bare part of the panel moves it: " .. tostring(said[2]))
  Stub.fire(grip, "OnLeave")
  H.falsy(tip:IsShown(), "and goes")
end)

test("detached, the panel goes down whenever the Auction House frame itself is hidden, with or without the closing event", function()
  local s = setup()
  detach(s)
  s.open(); s.open(); s.open()
  s.click(12359)
  local p = s.panel()
  H.truthy(p:IsShown())
  s.ahf:Hide()
  H.falsy(p:IsShown(), "it is not the Auction House's child, so it has to be told")
  H.eq(#s.ahf.__hooks.OnHide, 1, "heard through one hook, however often the Auction House opened")
  s.ahf:Show()
  s.click(10620)
  H.truthy(p:IsShown(), "and an item click brings it back")
end)

-- Only frames that are movable and resizable can be dragged and sized in the game, which raises an error otherwise: the stub does too.
test("the drag and the grip are not just noted: without being made movable, resizable and registered for the drag they would fail", function()
  local s = setup()
  detach(s)
  s.open()
  s.click(12359)
  local p = s.panel()
  H.truthy(p:IsMovable() and p:IsResizable())
  p:SetMovable(false)
  H.throws(function() Stub.fire(p, "OnDragStart") end, "not movable")
  p:SetMovable(true)
  p:SetResizable(false)
  H.throws(function() Stub.fire(s.A.UI.AHPanel.grip, "OnMouseDown", "LeftButton") end, "not resizable")
end)

test("the grip is above everything the panel's view draws, so a click in the corner is the grip's", function()
  local s = setup()
  detach(s)
  s.open()
  s.click(12359)
  local grip, level = s.A.UI.AHPanel.grip, 0
  local function walk(f)
    level = math.max(level, f:GetFrameLevel())
    for _, child in ipairs(f.__children) do walk(child) end        -- (GetChildren is unpack'd, which Lua 5.4 does not have)
  end
  walk(s.view())
  H.truthy(grip:GetFrameLevel() > level, "grip " .. grip:GetFrameLevel() .. " against the highest in the view, " .. level)
end)

-- A toplevel frame raises itself above the rest of its strata whenever it is clicked or shown: right for a window of its own, but not for
-- a panel that is only the Auction House's neighbour (it would jump over other addons' panels at every click, as it never did).
test("only a detached panel is a toplevel frame", function()
  local s = setup()
  s.open()
  s.click(12359)
  local p = s.panel()
  H.falsy(p:IsToplevel(), "attached: as it always was")
  detach(s)
  H.truthy(p:IsToplevel(), "detached: a click brings it above the other panels")
  s.A.Set("ahPanelAttached", true)
  H.falsy(p:IsToplevel())
end)

-- The first time it is detached the panel is put where the attached one was: the same top as the Auction House, whatever the screen,
-- and not the middle of the screen. (The real Auction House sits at the top left of the screen.)
test("detached with nothing saved, it starts level with the Auction House's top and bottom wherever that is", function()
  local s = setup()
  detach(s)
  s.open()
  s.ahf:ClearAllPoints()
  s.ahf:SetPoint("TOPLEFT", s.env.UIParent, "TOPLEFT", 16, -116)
  s.click(12359)
  local p = s.panel()
  H.near(p:GetTop(), s.ahf:GetTop(), 0.5, "the same top")
  H.near(p:GetBottom(), s.ahf:GetBottom(), 0.5, "and the same bottom")
  H.near(p:GetLeft(), s.ahf:GetRight() + s.A.UI.AHPanel.GAP, 0.5, "against its right edge")
  s.ahf:ClearAllPoints()
  s.ahf:SetPoint("BOTTOMRIGHT", s.env.UIParent, "BOTTOMRIGHT", -10, 40)
  s.click(12359)
  H.near(p:GetTop(), s.ahf:GetTop(), 0.5, "the same top again, with the Auction House low on the screen and no room on its right")
  H.near(p:GetRight(), s.ahf:GetLeft() - s.A.UI.AHPanel.GAP, 0.5, "against its left edge")
end)

test("detached with nothing saved, the Auction House's scale is taken into account", function()
  local s = setup()
  detach(s)
  s.open()
  s.ahf.GetEffectiveScale = function() return 1.5 end
  s.ahf:ClearAllPoints()
  s.ahf:SetPoint("TOPLEFT", s.env.UIParent, "TOPLEFT", 100, -50)
  s.ahf:SetSize(600, 400)
  s.click(12359)
  local p = s.panel()
  H.near(p:GetHeight(), 400 * 1.5, 0.5, "as tall as the Auction House is on the screen")
  H.near(p:GetTop(), s.ahf:GetTop() * 1.5, 0.5, "and level with its top")
end)

-- ---------------------------------------------------------------------------
-- The lock on the panel's left edge
-- ---------------------------------------------------------------------------
-- A padlock on the panel's left edge, halfway down: closed while the panel is attached to the Auction House, open while it is on its own.
-- Clicking it is the Options box, from the panel itself: the quick way out when another addon's tab is hanging over the panel.
test("the panel has a lock on its left edge, halfway down, closed while the panel is attached", function()
  local s = setup()
  s.open()
  s.click(12359)
  local p, lock = s.panel(), s.A.UI.AHPanel.lock
  H.truthy(lock and lock:IsShown(), "there is a lock")
  H.eq(lock:GetParent(), p)
  -- (not across the edge: the Auction House's own border is drawn over whatever hangs across it, and a panel on its own draws over it)
  H.truthy(lock:GetLeft() >= p:GetLeft() and lock:GetLeft() - p:GetLeft() <= 3, "it is on the panel's left edge, inside it")
  H.truthy(lock:GetRight() <= p:GetRight() and lock:GetTop() <= p:GetTop() and lock:GetBottom() >= p:GetBottom(), "and entirely inside the panel")
  local lockMiddle, panelMiddle = (lock:GetTop() + lock:GetBottom()) / 2, (p:GetTop() + p:GetBottom()) / 2
  H.near(lockMiddle, panelMiddle, 1, "halfway down")
  H.eq(lock.locked, true)
  H.truthy(lock.shackleRight:IsShown() and lock.shackleLeft:IsShown() and lock.shackleTop:IsShown(), "the shackle is closed")
  H.truthy(lock.body:IsShown())
  H.truthy(lock:GetFrameLevel() > p:GetFrameLevel(), "above the panel's own edge")
end)

test("the lock is clear of every control and every number in the panel, at any size it can be", function()
  local s = setup()
  detach(s)
  s.open()
  s.click(12359)
  local lock = s.A.UI.AHPanel.lock
  local function clear(label)
    local v = s.view()
    local g = v.history.graph
    local things = { v.backButton, v.linkButton, v.watchButton, v.alertButton, v.name, v.icon, v.statsRow, v.tabs, g.plot, g.caption,
      g.styleButtons.candles, g.styleButtons.line, v.history.rangeRow }
    for i, thing in ipairs(things) do H.falsy(Stub.overlaps(lock, thing), label .. ": the lock is over control " .. i) end
  end
  clear("usual size")
  resizeTo(s, s.A.UI.AHPanel.MIN_W, s.A.UI.AHPanel.MIN_H)
  clear("smallest")
  resizeTo(s, 900, 900)
  clear("large")
end)

test("clicking the lock unlocks the panel, and clicking it again locks it to the Auction House", function()
  local s = setup()
  s.open()
  s.click(12359)
  local p, lock = s.panel(), s.A.UI.AHPanel.lock
  lock:Click()
  H.eq(s.A.Get("ahPanelAttached"), false)
  H.eq(p:GetParent(), s.env.UIParent, "on its own")
  H.truthy(p:IsShown(), "still up, with its item")
  H.eq(plain(s.view().name:GetText()), "Thorium Bar")
  H.eq(lock.locked, false)
  H.falsy(lock.shackleRight:IsShown(), "the shackle is open")
  H.truthy(lock.shackleLeft:IsShown() and lock.shackleTop:IsShown() and lock.body:IsShown())
  H.truthy(lock:IsShown(), "and the lock is still there to lock it again")
  dragTo(s, "TOPLEFT", 40, -60)
  lock:Click()
  H.eq(s.A.Get("ahPanelAttached"), true)
  H.eq(p:GetParent(), s.ahf)
  H.eq(lock.locked, true)
  H.truthy(lock.shackleRight:IsShown())
  lock:Click()
  H.eq({ p:GetLeft(), p:GetTop() }, { 40, fromTop(s, 60) }, "unlocked again, it is where it was left")
end)

test("the lock and the option are one setting: Options changes the lock, and the lock changes Options", function()
  local s = setup()
  s.open()
  s.click(12359)
  local lock = s.A.UI.AHPanel.lock
  s.A.UI.Settings.Toggle()
  local box = s.A.UI.Settings.ahPanelAttachedCheck
  H.truthy(box.check:IsShown())
  box:Click()
  H.eq(lock.locked, false, "the box unlocks it")
  H.falsy(lock.shackleRight:IsShown())
  lock:Click()
  H.truthy(box.check:IsShown(), "the lock locks it, and the box, open all the while, says so")
  lock:Click()
  H.falsy(box.check:IsShown(), "and unlocks it")
end)

test("hovering the lock says what it is and what a click does", function()
  local s = setup()
  s.open()
  s.click(12359)
  local lock, tip = s.A.UI.AHPanel.lock, s.env.GameTooltip
  Stub.fire(lock, "OnEnter")
  H.truthy(tip:IsShown())
  Stub.fire(lock, "OnLeave")
  H.falsy(tip:IsShown())
  local said = {}
  local add = tip.AddLine
  tip.AddLine = function(self, text, ...) said[#said + 1] = tostring(text); return add(self, text, ...) end
  Stub.fire(lock, "OnEnter")
  H.truthy(said[1]:find("Locked to the Auction House", 1, true), said[1])
  H.truthy(table.concat(said, " "):find("unlock", 1, true))
  lock:Click()
  said = {}
  Stub.fire(lock, "OnEnter")
  H.truthy(said[1]:find("Not locked", 1, true), said[1])
  H.truthy(table.concat(said, " "):find("lock it", 1, true) and table.concat(said, " "):find("resize", 1, true))
end)

test("the lock is there when the panel is detached from the start, and goes with the panel", function()
  local s = setup()
  detach(s)
  s.open()
  s.click(12359)
  local lock = s.A.UI.AHPanel.lock
  H.eq(lock.locked, false)
  H.truthy(lock:IsShown())
  s.view().backButton:Click()
  H.falsy(lock:IsVisible(), "it is the panel's child: down with it")
end)

-- Re-parenting and re-stratifying a frame re-levels everything under it in the game, so a click that changes nothing leaves them alone.
test("an item click that changes nothing does not re-parent or re-stratify the panel", function()
  local s = setup()
  s.open()
  s.click(12359)
  local p = s.panel()
  local calls = { parent = 0, strata = 0 }
  local setParent, setStrata = p.SetParent, p.SetFrameStrata
  p.SetParent = function(self, ...) calls.parent = calls.parent + 1; return setParent(self, ...) end
  p.SetFrameStrata = function(self, ...) calls.strata = calls.strata + 1; return setStrata(self, ...) end
  s.click(10620); s.click(12359)
  H.eq(calls.parent, 0, "attached: already the Auction House's child")
  H.eq(calls.strata, 0, "and already in its strata")
  detach(s)
  H.eq(calls.parent, 1, "going to the screen is one change")
  H.eq(calls.strata, 1)
  s.click(10620); s.click(12359)
  H.eq(calls.parent, 1, "detached: already the screen's child")
  H.eq(calls.strata, 1)
  H.eq(p:GetParent(), s.env.UIParent)
  H.eq(p:GetFrameStrata(), "HIGH")
  s.A.Set("ahPanelAttached", true)
  H.eq(calls.parent, 2)
  H.eq(calls.strata, 2)
  H.eq(p:GetParent(), s.ahf)
  H.eq(p:GetFrameStrata(), s.ahf:GetFrameStrata(), "back in the Auction House's strata")
end)

-- A client without SetResizeBounds (before 10.0) has SetMinResize and SetMaxResize, as Window.lua also allows for.
test("a client with only SetMinResize and SetMaxResize gets the same bounds", function()
  local s = setup()
  s.open()
  s.click(12359)
  local p = s.panel()
  local got = {}
  p.SetResizeBounds = false       -- (nil would show the stub's own through its metatable)
  p.SetMinResize = function(_, w, h) got.min = { w, h } end
  p.SetMaxResize = function(_, w, h) got.max = { w, h } end
  detach(s)
  local A = s.A.UI.AHPanel
  H.eq(got.min, { A.MIN_W, A.MIN_H }, "the smallest")
  H.truthy(got.max and got.max[1] >= A.MIN_W and got.max[2] >= A.MIN_H, "and a largest that is not smaller")
  H.truthy(got.max[1] <= s.env.UIParent:GetWidth() and got.max[2] <= s.env.UIParent:GetHeight(), "within the screen")
end)

-- A button of the addon's also answers a right click, which the padlock must not: a right click at the Auction House's edge is not it.
test("only a left click on the lock flips it", function()
  local s = setup()
  s.open()
  s.click(12359)
  local lock = s.A.UI.AHPanel.lock
  lock:Click("RightButton")
  H.eq(s.A.Get("ahPanelAttached"), true, "a right click leaves it locked")
  lock:Click("LeftButton")
  H.eq(s.A.Get("ahPanelAttached"), false)
  lock:Click("RightButton")
  H.eq(s.A.Get("ahPanelAttached"), false, "and unlocked")
  lock:Click("MiddleButton")
  H.eq(s.A.Get("ahPanelAttached"), false)
end)

-- At the least size the history tab's own rows have to be in the panel too, not only the chart: the range buttons and the day table
-- under it, and, for gear with several versions, the version selector that shares the range buttons' row.
local function historyFits(s, label)
  local p, h = s.panel(), s.view().history
  H.truthy(Stub.within(h.rangeRow, p), label .. ": the range row is inside the panel")
  for range, b in pairs(h.rangeButtons) do H.truthy(Stub.within(b, p), label .. ": the " .. range .. " button is inside the panel") end
  H.truthy(h.table.frame:GetHeight() >= 22 + 3 * 20, label .. ": the day table has room for its header and three days, it is " .. h.table.frame:GetHeight() .. " tall")
  H.truthy(Stub.within(h.table.frame, p), label .. ": the day table is inside the panel")
  local cycle = h.variantCycle
  if cycle and cycle:IsShown() then
    H.truthy(Stub.within(cycle, p), label .. ": the version selector is inside the panel")
    for range, b in pairs(h.rangeButtons) do
      H.falsy(Stub.overlaps(cycle, b), label .. ": the version selector is clear of the " .. range .. " button")
    end
  end
end

test("at its smallest the history tab's range buttons, day table and version selector are inside the panel and clear of each other", function()
  local s = setup()
  detach(s)
  s.open()
  s.click(12359)
  resizeTo(s, 10, 10)
  s.click(12359)
  H.eq({ s.panel():GetWidth(), s.panel():GetHeight() }, { s.A.UI.AHPanel.MIN_W, s.A.UI.AHPanel.MIN_H })
  historyFits(s, "one version")
  s.click(19019, 60)
  H.truthy(s.view().history.variantCycle:IsShown(), "(an item with several versions has the selector)")
  historyFits(s, "several versions")
end)

-- The range buttons give way to the version selector only when the row is too narrow for both: at the usual width they are as big as ever.
test("the range buttons keep their full width when there is room for them and the version selector, and shrink only when there is not", function()
  local s = setup()
  s.open()
  s.click(19019, 60)
  local h = s.view().history
  H.truthy(h.variantCycle:IsShown())
  for range, b in pairs(h.rangeButtons) do H.eq(b:GetWidth(), 44, "attached at the usual width: the " .. range .. " button") end
  detach(s)
  resizeTo(s, 10, 10)
  s.click(19019, 60)
  for range, b in pairs(h.rangeButtons) do
    H.truthy(b:GetWidth() < 44 and b:GetWidth() >= 30, "at the least width the " .. range .. " button is smaller, but still wide enough to read: " .. b:GetWidth())
  end
  s.click(12359)
  for range, b in pairs(h.rangeButtons) do H.eq(b:GetWidth(), 44, "with no selector they are full size again (" .. range .. ")") end
end)

-- A frame is drawn over every frame in a lower strata whatever the frame levels, so a lock left in a lower strata than its panel is
-- under the panel's own fill (seen in the game: a detached panel in HIGH over a lock stuck in MEDIUM). The lock is in the panel's strata
-- whatever it is: the Auction House's while attached, the screen's own while detached, and whenever it changes.
test("the lock is always in its panel's strata", function()
  for _, strata in ipairs({ "MEDIUM", "HIGH", "DIALOG" }) do
    local s = setup()
    s.ahf:SetFrameStrata(strata)
    s.open()
    s.click(12359)
    local p, lock = s.panel(), s.A.UI.AHPanel.lock
    H.eq(lock:GetFrameStrata(), p:GetFrameStrata(), "attached to a " .. strata .. " Auction House")
    detach(s)
    H.eq(p:GetFrameStrata(), "HIGH")
    H.eq(lock:GetFrameStrata(), "HIGH", "detached")
    dragTo(s, "TOPLEFT", 40, -60)
    s.click(10620)
    H.eq(lock:GetFrameStrata(), "HIGH", "and after another click")
    s.A.Set("ahPanelAttached", true)
    H.eq(lock:GetFrameStrata(), p:GetFrameStrata(), "locked again")
  end
end)

-- A game that does not honour a strata set on the lock (it never follows a change of the panel's) is what the diagnostics are for.
test("the diagnostics give the lock's strata beside the panel's, so one left behind shows", function()
  local s = setup()
  detach(s)
  s.open()
  s.click(12359)
  local text = table.concat(s.A.UI.AHPanel.DebugLines(), "\n")
  H.truthy(text:find("strata HIGH", 1, true) and text:find("lock strata HIGH", 1, true), text)
end)

-- What a bug report about where the panel is drawn needs: both frames' parent, strata, level, size and place, the lock's strata and, once
-- the panel is on its own, where it was left.
test("the diagnostics describe the panel's frame, the lock, the Auction House's frame and the saved place", function()
  local s = setup()
  s.ahf:SetFrameStrata("HIGH")
  s.open()
  H.truthy(table.concat(s.A.UI.AHPanel.DebugLines(), "\n"):find("not hooked", 1, true) == nil, "(hooked at the opening)")
  s.click(12359)
  local text = table.concat(s.A.UI.AHPanel.DebugLines(), "\n")
  H.truthy(text:find("Auction House panel frame: parent ", 1, true), text)
  H.truthy(text:find("strata HIGH, level ", 1, true), text)
  H.truthy(text:find("lock strata " .. s.A.UI.AHPanel.lock:GetFrameStrata(), 1, true), text)
  H.truthy(text:find("Auction House frame: strata HIGH, level ", 1, true), text)
  H.truthy(text:find("Auction House panel saved place: none", 1, true), "nothing saved yet: " .. text)
  detach(s)
  dragTo(s, "TOPLEFT", 40, -60)
  text = table.concat(s.A.UI.AHPanel.DebugLines(), "\n")
  H.truthy(text:find("parent UIParent", 1, true), text)
  H.truthy(text:find("saved place: TOPLEFT/TOPLEFT 40,-60", 1, true), text)
end)

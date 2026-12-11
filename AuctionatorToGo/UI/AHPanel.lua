local ADDON, A = ...

-- The panel beside the game's Auction House: the item view the window has on its right (UI/Detail.lua: the item's name, its prices,
-- and the Price History, My Activity and Where I Own It tabs), attached to the Auction House's right edge while an item is
-- clicked there. It has an x at its top right, and an option turns it off.
--
-- It is held on the Auction House's right edge (on its left when there is no room on the right), or, with the "attached" option
-- off (ahPanelAttached), it is a window of its own on the screen, for when other addons hang their panels on the Auction House
-- too: any bare part of it drags it, a grip at its bottom-right corner resizes it, and where it was left and how big it was left
-- are saved (A.db.sidePanel) and used every time an item is clicked.
--
-- Nothing in the game's Auction House is replaced or called: the game's own functions for picking an item are hooked with
-- hooksecurefunc, which runs after the game's own call and cannot change it (the same way Auctionator's own tabs sit on the
-- Auction House). Everything a hook does is guarded, so a fault here is never an error in the Auction House.
--   AuctionHouseFrame:SelectBrowseResult(browseResult)   a row of the Buy tab's list, and of Auctionator's Shopping tab
--   AuctionHouseFrame:SetPostItem(itemLocation)          an item picked to sell on the game's Sell tab
--   AuctionHouseFrame.AuctionsFrame:SelectItemKey(key)   an item picked in the Auctions tab's list
-- and, on Auctionator's event bus, the picks Auctionator makes without the game's functions: a row of its Shopping tab's results
-- ("buy show item" and "buy show commodity") and an item picked on its Selling tab ("bag_item_clicked").
-- The panel has its own item: it never moves the window's selection, and the window's never moves it. Attached, it belongs to the
-- Auction House frame, so it moves with it and goes when it closes; detached, it belongs to the screen and is hidden when the Auction
-- House closes (AUCTION_HOUSE_CLOSED) or its frame is hidden by anything (an OnHide hook).
local Theme = A.UI.Theme
local C = Theme.color
local AHPanel = {}
A.UI.AHPanel = AHPanel

AHPanel.NAME = "AuctionatorToGoSidePanel"
AHPanel.WIDTH, AHPanel.GAP = 340, 2              -- the panel's width, and the space between it and the Auction House
AHPanel.MIN_W, AHPanel.MIN_H = 300, 470          -- the least it can be resized to: the header, the stats, the chart (124 tall at the least), the range row and
                                                 -- a day table with its header and three days (the game has no minimum of its own to lean on)
AHPanel.SCREEN_W, AHPanel.SCREEN_H = 0.96, 0.94  -- the most it can be resized to, as a share of the screen (as the window's)
AHPanel.GRIP = 16                                -- the resize grip's size
AHPanel.LOCK = 18                                -- the lock's size
AHPanel.LOCK_EDGE = 2                            -- how far in from the panel's left edge the lock sits (the border's width): all of it is inside the panel
AHPanel.RETRY, AHPanel.ATTEMPTS = 0.5, 10        -- seconds between tries at finding the Auction House's frame; how many tries

AHPanel.frame, AHPanel.view, AHPanel.grip, AHPanel.lock = nil, nil, nil, nil
AHPanel.itemID = nil          -- the item the panel shows
AHPanel.hooked = nil          -- once hooked: { browse, post, auctions } (whether each of the game's functions was found)
AHPanel.listening = false     -- on Auctionator's event bus
AHPanel.problem = nil         -- why the hooks could not be made, for /atg debug
AHPanel.lastError = nil       -- the last error a hook caught, for /atg debug

local generation = 0          -- bumped on each opening and closing, so only the newest wait for the frame goes on
local done = {}               -- [frame][method name] = true once hooked: a hook cannot be taken away, so it is made once

-- Runs fn; an error in it is kept for /atg debug and goes no further (this runs inside the game's own calls).
local function guarded(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then
    AHPanel.lastError = tostring(err)
    A.LogError("Auction House panel", err)
  end
  return ok
end

-- ---------------------------------------------------------------------------
-- What was clicked
-- ---------------------------------------------------------------------------
-- The item and the version of it a game's item key names: itemID, and for gear itemLevel (its version here is "g:id:level"; the
-- base, with no level, is the id itself). The version is nil when the addon has no prices of that version of its own. Nothing for
-- what the addon does not track (pets, or anything that is not an item).
local function readKey(key)
  if type(key) ~= "table" then return nil end
  local id = tonumber(key.itemID)
  if not id or id <= 0 or id ~= math.floor(id) then return nil end
  if (tonumber(key.battlePetSpeciesID) or 0) > 0 then return nil end
  local level = tonumber(key.itemLevel) or 0
  local want = level > 0 and ("g:" .. id .. ":" .. level) or tostring(id)
  for _, version in ipairs(A.Controller.Variants(id)) do
    if version == want then return id, want end
  end
  return id, nil
end

-- ---------------------------------------------------------------------------
-- The panel
-- ---------------------------------------------------------------------------
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

local ANCHORS = {}
for name in ("TOPLEFT TOP TOPRIGHT LEFT CENTER RIGHT BOTTOMLEFT BOTTOM BOTTOMRIGHT"):gmatch("%S+") do ANCHORS[name] = true end

local function attached() return A.Get("ahPanelAttached") ~= false end

-- Where the player left it, in A.db.sidePanel: point, relPoint, x, y (an anchor on the screen) and w, h. Any of it may be missing
-- or damaged; what is not a usable value is not used.
local function saved()
  local g = A.db and A.db.sidePanel
  return type(g) == "table" and g or {}
end

-- Called when a drag or a resize ends: what the game made of the frame is what is kept.
function AHPanel.SaveGeometry()
  local f = AHPanel.frame
  if not (f and A.db and not attached()) then return end
  if type(A.db.sidePanel) ~= "table" then A.db.sidePanel = {} end
  local g = A.db.sidePanel
  g.w, g.h = f:GetWidth(), f:GetHeight()
  local point, _, relPoint, x, y = f:GetPoint(1)
  if point then g.point, g.relPoint, g.x, g.y = point, relPoint, x, y end
end

-- The padlock on the panel's left edge, halfway down: closed while the panel is held by the Auction House, open while it is on its
-- own. A click is the Options box, from the panel itself. It is drawn from colour textures (a body, and a shackle that is open on
-- its right side when unlocked), so it needs nothing from the game's art. It sits wholly inside the panel, on its left edge: hung across
-- the edge it was half under the Auction House's own border (attached) and half under the panel's own fill (on its own).
local function buildLock(f)
  local b = A.UI.Widgets.Button(f, "", function(_, button)
    if button == "LeftButton" then A.Set("ahPanelAttached", not attached()) end      -- (a Button answers the right one too: not this)
  end, { width = AHPanel.LOCK, height = AHPanel.LOCK })
  b:SetPoint("LEFT", f, "LEFT", AHPanel.LOCK_EDGE, 0)
  b:SetFrameLevel(f:GetFrameLevel() + 50)           -- above the panel's edge, and above whatever the Auction House has there
  local function bar(w, h)
    local t = b:CreateTexture(nil, "OVERLAY")
    t:SetSize(w, h)
    return t
  end
  b.body = bar(10, 7)
  b.body:SetPoint("BOTTOM", b, "BOTTOM", 0, 3)
  b.shackleLeft, b.shackleRight, b.shackleTop = bar(2, 4), bar(2, 4), bar(2, 2)
  b.shackleLeft:SetPoint("BOTTOMLEFT", b.body, "TOPLEFT", 1, 0)
  b.shackleRight:SetPoint("BOTTOMRIGHT", b.body, "TOPRIGHT", -1, 0)
  b.shackleTop:SetPoint("BOTTOMLEFT", b.shackleLeft, "TOPLEFT", 0, 0)
  b.shackleTop:SetPoint("BOTTOMRIGHT", b.shackleRight, "TOPRIGHT", 0, 0)
  b:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    if self.locked then
      GameTooltip:AddLine("Locked to the Auction House", 1, 1, 1)
      GameTooltip:AddLine("Click to unlock it: then drag it anywhere and resize it from its bottom-right corner.", 0.7, 0.7, 0.7, true)
    else
      GameTooltip:AddLine("Not locked to the Auction House", 1, 1, 1)
      GameTooltip:AddLine("Drag it by any bare part, resize it from its bottom-right corner. Click to lock it to the Auction House again.",
        0.7, 0.7, 0.7, true)
    end
    GameTooltip:Show()
  end)
  b:HookScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end

local function paintLock(held)
  local b = AHPanel.lock
  if not b then return end
  -- A frame is drawn over every frame in a lower strata whatever the frame levels, so a lock left in a lower strata than its panel is
  -- under the panel's own fill (seen in the game: a detached panel in HIGH over a lock left in MEDIUM). It is always in the panel's.
  local strata = AHPanel.frame and AHPanel.frame:GetFrameStrata()
  if strata and b:GetFrameStrata() ~= strata then b:SetFrameStrata(strata) end
  b.locked = held
  local c = held and C.gold or C.good
  for _, t in ipairs({ b.body, b.shackleLeft, b.shackleRight, b.shackleTop }) do Theme.SetColor(t, c) end
  b.shackleRight:SetShown(held)
end

local function build(ahf)
  local f = AHPanel.frame
  if not f then
    f = CreateFrame("Frame", AHPanel.NAME, ahf)
    f:SetWidth(AHPanel.WIDTH)
    f:EnableMouse(true)                  -- a click on it is not a click on the world behind
    f:SetMovable(true)
    f:SetResizable(true)
    f:RegisterForDrag("LeftButton")      -- (anything in it that is not a control lets the drag through to the panel itself)
    f:SetScript("OnDragStart", function(self)
      if not attached() then self:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(self)
      self:StopMovingOrSizing()
      AHPanel.SaveGeometry()
    end)
    Theme.Fill(f, C.window)
    Theme.Border(f, C.border, 1)
    f:Hide()
    AHPanel.frame = f                    -- (kept if the view below fails, so the next try does not make a second frame)
  end
  local view = A.UI.Detail.NewView(f, {
    host = f, x = true,
    getItem = function() return AHPanel.itemID end,
    onClose = function() AHPanel.Hide() end,
  })
  view:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
  view:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
  AHPanel.view = view
  if not AHPanel.grip then
    local grip = A.UI.Widgets.ResizeGrip(f, { size = AHPanel.GRIP, inset = 3, onDone = AHPanel.SaveGeometry })
    grip:SetFrameLevel(f:GetFrameLevel() + 50)       -- above everything the view draws in that corner
    grip:Hide()                                      -- (Place shows it while the panel is detached)
    grip:HookScript("OnEnter", function(self)        -- the one place that says how the panel is moved, with it detached
      GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
      GameTooltip:AddLine("Drag to resize", 1, 1, 1)
      GameTooltip:AddLine("Drag any bare part of the panel to move it", 0.7, 0.7, 0.7)
      GameTooltip:Show()
    end)
    grip:HookScript("OnLeave", function() GameTooltip:Hide() end)
    AHPanel.grip = grip
  end
  if not AHPanel.lock then AHPanel.lock = buildLock(f) end
end

-- Whether the screen has no room for the panel on the Auction House's right and has on its left. The room is measured in screen
-- pixels, whatever the scale of the Auction House or of the screen.
local function onTheLeft(ahf)
  local scale = tonumber(ahf:GetEffectiveScale()) or 1
  local screen = A.env.UIParent
  local screenScale = tonumber(screen:GetEffectiveScale()) or 1
  local left, right = tonumber(ahf:GetLeft()), tonumber(ahf:GetRight())
  local screenLeft, screenRight = tonumber(screen:GetLeft()), tonumber(screen:GetRight())
  if not (left and right and screenLeft and screenRight) then return false end
  local need = (AHPanel.WIDTH + AHPanel.GAP) * scale
  return screenRight * screenScale - right * scale < need and left * scale - screenLeft * screenScale >= need
end

-- Held by the Auction House: on its right edge, as tall as it; on its left when the screen has no room on the right and has on the left.
local function attach(f, ahf)
  if f:GetParent() ~= ahf then f:SetParent(ahf) end     -- (setting what is already set re-levels everything under it in the game)
  if ahf.GetFrameStrata and f:GetFrameStrata() ~= ahf:GetFrameStrata() then f:SetFrameStrata(ahf:GetFrameStrata()) end
  f:SetClampedToScreen(false)
  f:SetWidth(AHPanel.WIDTH)
  f:ClearAllPoints()
  if onTheLeft(ahf) then
    f:SetPoint("TOPRIGHT", ahf, "TOPLEFT", -AHPanel.GAP, 0)
    f:SetPoint("BOTTOMRIGHT", ahf, "BOTTOMLEFT", -AHPanel.GAP, 0)
  else
    f:SetPoint("TOPLEFT", ahf, "TOPRIGHT", AHPanel.GAP, 0)
    f:SetPoint("BOTTOMLEFT", ahf, "BOTTOMRIGHT", AHPanel.GAP, 0)
  end
end

-- A window of its own on the screen, where the player left it and as big as they left it; with nothing saved, beside the Auction
-- House (the side attach would choose) at the usual width and as tall as it is, level with its top. That is worked out from the
-- Auction House at every Place until the player moves or resizes the panel, which is when there is something to save.
local function float(f, ahf)
  local screen = A.env.UIParent
  local g = saved()
  local maxW, maxH = math.floor(screen:GetWidth() * AHPanel.SCREEN_W), math.floor(screen:GetHeight() * AHPanel.SCREEN_H)
  if f:GetParent() ~= screen then f:SetParent(screen) end
  if f:GetFrameStrata() ~= "HIGH" then f:SetFrameStrata("HIGH") end
  f:SetClampedToScreen(true)                       -- it cannot be lost off the screen
  if f.SetResizeBounds then
    f:SetResizeBounds(AHPanel.MIN_W, AHPanel.MIN_H, maxW, maxH)
  else
    f:SetMinResize(AHPanel.MIN_W, AHPanel.MIN_H)
    f:SetMaxResize(maxW, maxH)
  end

  local scale = (tonumber(ahf:GetEffectiveScale()) or 1) / (tonumber(screen:GetEffectiveScale()) or 1)   -- Auction House units -> screen's
  local width = clamp(tonumber(g.w) or AHPanel.WIDTH, AHPanel.MIN_W, maxW)
  local height = clamp(tonumber(g.h) or (tonumber(ahf:GetHeight()) or AHPanel.MIN_H) * scale, AHPanel.MIN_H, maxH)
  f:SetSize(width, height)
  f:ClearAllPoints()
  local x, y = tonumber(g.x), tonumber(g.y)
  if ANCHORS[g.point] and x and y then
    f:SetPoint(g.point, screen, ANCHORS[g.relPoint] and g.relPoint or g.point, x, y)
    return
  end
  -- Level with the Auction House's top, against its right edge (its left when the screen has room only there). One anchor on the
  -- screen's own corner, in the screen's units, so that a drag leaves the same kind of anchor behind as every later one.
  local left, right, top = tonumber(ahf:GetLeft()), tonumber(ahf:GetRight()), tonumber(ahf:GetTop())
  if left and right and top then
    local edge = onTheLeft(ahf) and (left * scale - AHPanel.GAP - width) or (right * scale + AHPanel.GAP)
    f:SetPoint("TOPLEFT", screen, "BOTTOMLEFT", edge, top * scale)
  else
    f:SetPoint("CENTER", screen, "CENTER", 0, 0)       -- (the Auction House has no place on the screen yet)
  end
end

-- Put the panel where it goes now: held by the Auction House, or on the screen where the player left it.
function AHPanel.Place()
  local f, ahf = AHPanel.frame, A.env.AuctionHouseFrame
  if not (f and type(ahf) == "table") then return end
  local held = attached()
  if held then attach(f, ahf) else float(f, ahf) end
  f:SetToplevel(not held)               -- a window of its own comes above the other panels when it is clicked; a neighbour does not jump
  if AHPanel.grip then AHPanel.grip:SetShown(not held) end
  paintLock(held)
end

-- Show an item in the panel (a version of it, for gear, as the version selector would). Nothing when the option is off.
function AHPanel.Show(id, version)
  if A.Get("ahPanel") == false then return end
  local ahf = A.env.AuctionHouseFrame
  if type(ahf) ~= "table" then return end
  if not (AHPanel.frame and AHPanel.view) then build(ahf) end
  AHPanel.itemID = id
  AHPanel.view.versionHint = version
  AHPanel.Place()
  AHPanel.frame:Show()
  A.UI.Detail.UpdateView(AHPanel.view)
end

function AHPanel.Hide()
  if AHPanel.frame then AHPanel.frame:Hide() end
end

-- Forget where it was left and how big: with it detached it is put beside the Auction House at the usual size again.
function AHPanel.ResetGeometry()
  if A.db then A.db.sidePanel = {} end
  AHPanel.Place()
end

-- An item key of the game's was picked.
function AHPanel.OnKey(key)
  local id, version = readKey(key)
  if id then AHPanel.Show(id, version) end
end

-- ---------------------------------------------------------------------------
-- Hearing the picks
-- ---------------------------------------------------------------------------
-- hooksecurefunc(obj, name, ...) once per function. Returns whether the function is hooked.
local function hookMethod(obj, name, fn)
  if type(obj) ~= "table" or type(obj[name]) ~= "function" then return false end
  done[obj] = done[obj] or {}
  if done[obj][name] then return true end
  if not pcall(A.env.hooksecurefunc, obj, name, function(...) guarded(fn, ...) end) then return false end
  done[obj][name] = true
  return true
end

local function keyOfItem(location)
  local api = A.env.C_AuctionHouse
  if type(location) ~= "table" or type(api) ~= "table" or type(api.GetItemKeyFromItem) ~= "function" then return nil end
  local ok, key = pcall(api.GetItemKeyFromItem, location)
  return ok and key or nil
end

-- One try at hooking the Auction House. Returns "done", "waiting" (its frame is not there yet) or "failed".
function AHPanel.TryInstall()
  local ahf = A.env.AuctionHouseFrame
  if ahf == nil then
    AHPanel.problem = "the Auction House frame is not there yet"
    return "waiting"
  end
  if type(ahf) ~= "table" or type(ahf.GetObjectType) ~= "function" then
    AHPanel.problem = "the Auction House frame is not a frame"
    return "failed"
  end
  if type(A.env.hooksecurefunc) ~= "function" then
    AHPanel.problem = "this client has no hooksecurefunc"
    return "failed"
  end
  local hooked = {
    browse = hookMethod(ahf, "SelectBrowseResult", function(_, result)
      AHPanel.OnKey(type(result) == "table" and result.itemKey or nil)
    end),
    post = hookMethod(ahf, "SetPostItem", function(_, location) AHPanel.OnKey(keyOfItem(location)) end),
    auctions = hookMethod(ahf.AuctionsFrame, "SelectItemKey", function(_, key) AHPanel.OnKey(key) end),
  }
  if not (hooked.browse or hooked.post or hooked.auctions) then
    AHPanel.problem = "the Auction House has none of the functions that pick an item"
    return "failed"
  end
  -- Detached, the panel is the screen's and not the Auction House's child, so the Auction House hiding does not hide it by itself.
  done[ahf] = done[ahf] or {}
  if not done[ahf].OnHide and type(ahf.HookScript) == "function" then
    done[ahf].OnHide = pcall(ahf.HookScript, ahf, "OnHide", function()
      if not attached() then guarded(AHPanel.Hide) end
    end)
  end
  AHPanel.hooked, AHPanel.problem = hooked, nil
  return "done"
end

-- Auctionator's event bus. What it announces for a pick, and what the pick is made of (Auctionator's own source):
--   "buy show item" and "buy show commodity": a click on a row of its Shopping tab's results, with (rowData, itemKeyInfo);
--       the game's item key is rowData.itemKey
--   "bag_item_clicked": an item picked on its Selling tab (the bag list, or a click in the bags), with a posting item that has
--       itemID, itemLevel and itemLink
-- Its "sell_search_start" is not used: it is also sent when Auctionator refreshes its search or moves to the next item, which
-- are not picks, and a panel the player has closed must stay closed.
local listener = {}
local roleOf = {}          -- [Auctionator's event name] = "row" | "bag"

local function keyOfPosting(info)
  if type(info) ~= "table" then return nil end
  if type(info.itemLink) == "string" and info.itemLink:find("battlepet:", 1, true) then return nil end    -- (a pet in a cage)
  return { itemID = info.itemID, itemLevel = info.itemLevel }
end

function listener:ReceiveEvent(event, data)
  guarded(function()
    local role = roleOf[event]
    if role == "row" then
      AHPanel.OnKey(type(data) == "table" and data.itemKey or nil)
    elseif role == "bag" then
      AHPanel.OnKey(keyOfPosting(data))
    end
  end)
end

-- Registers the listener on Auctionator's event bus for the events this Auctionator has. Safe to call any number of times.
-- Returns whether it is listening: false when this Auctionator has no such bus (or none of the events), which only means its Shopping
-- and Selling tabs do not open the panel.
function AHPanel.ListenToAuctionator()
  if AHPanel.listening then return true end
  local auctionator = A.env.Auctionator
  if type(auctionator) ~= "table" then return false end
  local bus = auctionator.EventBus
  if type(bus) ~= "table" or type(bus.Register) ~= "function" then return false end
  local names, roles = {}, {}
  local function add(group, field, role)
    local events = type(auctionator[group]) == "table" and auctionator[group].Events
    local name = type(events) == "table" and events[field]
    if type(name) == "string" then
      names[#names + 1] = name
      roles[name] = role
    end
  end
  add("Buying", "ShowItemBuy", "row")
  add("Buying", "ShowCommodityBuy", "row")
  add("Selling", "BagItemClicked", "bag")
  if #names == 0 then return false end
  if not pcall(bus.Register, bus, listener, names) then return false end
  roleOf, AHPanel.listening = roles, true
  return true
end

-- ---------------------------------------------------------------------------
-- Start
-- ---------------------------------------------------------------------------
-- The Auction House has opened. The hooks are made at once, so nothing clicked is missed; if its frame is not there yet the try
-- is repeated for a few seconds.
function AHPanel.OnOpened()
  generation = generation + 1
  local mine = generation
  local function attempt(n)
    if mine ~= generation then return end
    AHPanel.ListenToAuctionator()                      -- (in case Auctionator made its event bus after this addon looked)
    if AHPanel.TryInstall() == "waiting" and n < AHPanel.ATTEMPTS then
      A.After(AHPanel.RETRY, function() attempt(n + 1) end)
    end
  end
  attempt(1)
end

-- Closed: the panel goes, and is not there when the Auction House opens again until an item is clicked.
function AHPanel.OnClosed()
  generation = generation + 1
  AHPanel.Hide()
end

function AHPanel.Start()
  A.RegisterEvent("AUCTION_HOUSE_SHOW", function() AHPanel.OnOpened() end)
  -- the newer way the game announces it
  A.RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(_, paneType)
    local enum = A.env.Enum
    local kinds = enum and enum.PlayerInteractionType
    if kinds and paneType ~= nil and paneType == kinds.Auctioneer then AHPanel.OnOpened() end
  end)
  A.RegisterEvent("AUCTION_HOUSE_CLOSED", function() AHPanel.OnClosed() end)
  A.Bus.On("SETTINGS_CHANGED", function(key, value)
    if key == "ahPanel" and value == false then
      AHPanel.Hide()
    elseif key == "ahPanelAttached" then
      guarded(AHPanel.Place)                   -- (a panel that shows goes to its other home at once; a hidden one when it next opens)
    end
  end)
end

-- Lines for /atg debug.
function AHPanel.DebugLines()
  if A.Get("ahPanel") == false then return { "Auction House panel: switched off in the options" } end
  local hooked = AHPanel.hooked
  local line
  if hooked then
    local heard = {}
    if hooked.browse then heard[#heard + 1] = "the Buy tab" end
    if hooked.post then heard[#heard + 1] = "the Sell tab" end
    if hooked.auctions then heard[#heard + 1] = "the Auctions tab" end
    if AHPanel.listening then heard[#heard + 1] = "Auctionator's Shopping and Selling tabs" end
    line = "Auction House panel: ok (it hears " .. table.concat(heard, ", ") .. "), "
      .. (attached() and "attached to the Auction House" or "on the screen, where the player put it")
  else
    line = "Auction House panel: not hooked yet" .. (AHPanel.problem and (" (" .. AHPanel.problem .. ")")
      or " (it is when the Auction House opens)")
  end
  local out = { line }
  if AHPanel.lastError then out[#out + 1] = "Auction House panel: the last error was " .. AHPanel.lastError end
  for _, extra in ipairs(AHPanel.GeometryLines()) do out[#out + 1] = extra end
  return out
end

-- Where the two frames are and what they are drawn in, for a report about the panel or its lock being covered or out of place.
local function describe(f)
  local left, bottom = tonumber(f:GetLeft()) or 0, tonumber(f:GetBottom()) or 0
  return string.format("strata %s, level %d, %.0fx%.0f at %.0f,%.0f, scale %.2f", tostring(f:GetFrameStrata()),
    tonumber(f:GetFrameLevel()) or 0, tonumber(f:GetWidth()) or 0, tonumber(f:GetHeight()) or 0, left, bottom,
    tonumber(f:GetEffectiveScale()) or 1)
end

function AHPanel.GeometryLines()
  local lines = {}
  local ok = pcall(function()
    local f, ahf = AHPanel.frame, A.env.AuctionHouseFrame
    if f then
      local parent = f:GetParent()
      local parentName = parent == A.env.UIParent and "UIParent" or (parent and parent.GetName and parent:GetName()) or "an unnamed frame"
      lines[#lines + 1] = "Auction House panel frame: parent " .. parentName .. ", " .. describe(f) .. ", " .. (f:IsShown() and "shown" or "hidden")
        .. (AHPanel.lock and (", lock strata " .. tostring(AHPanel.lock:GetFrameStrata()) .. ", lock level " .. tostring(AHPanel.lock:GetFrameLevel())) or "")
    end
    if type(ahf) == "table" and ahf.GetFrameStrata then lines[#lines + 1] = "Auction House frame: " .. describe(ahf) end
    local g = A.db and A.db.sidePanel
    if type(g) == "table" and g.point and g.x and g.y then
      lines[#lines + 1] = string.format("Auction House panel saved place: %s/%s %s,%s, %sx%s", tostring(g.point), tostring(g.relPoint),
        tostring(g.x), tostring(g.y), tostring(g.w), tostring(g.h))
    else
      lines[#lines + 1] = "Auction House panel saved place: none"
    end
  end)
  if not ok then lines[#lines + 1] = "Auction House panel: its frames could not be read" end
  return lines
end

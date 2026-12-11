local ADDON, A = ...

-- Telling the player that a price alert has gone off. Data/Alerts.lua fires ALERT_FIRED when a scan has found items at the prices they
-- asked about, and this says so three ways, each of which the options can turn off: a line in chat for each item, a message on the screen
-- (a click on an item in it opens that item; it goes away by itself, or on a right click), and a sound.
-- A burst of alerts is kept short: chat lines for the first few and a count of the rest, the same on screen.
-- The message on the screen is made by Toast.Panel, which UI/DealToast.lua uses for the message about new deals too.
local Theme = A.UI.Theme
local W = A.UI.Widgets
local C = Theme.color
local Fmt = A.Format
local Toast = {}
A.UI.AlertToast = Toast

Toast.NAME = "AuctionatorToGoAlertToast"
Toast.MAX_CHAT = 5          -- chat lines for one burst of alerts, then one line counting the rest
Toast.MAX_ROWS = 4          -- items in the message on the screen, then a line counting the rest
Toast.DURATION = 12         -- seconds the message stays
Toast.WIDTH = 320
Toast.frame = nil

local HEAD_H, ROW_H, MORE_H, MARGIN = 26, 36, 18, 6

local function report(err)
  A.LogError("alerts: telling the player", err)
  local getHandler = A.env.geterrorhandler
  local handler = getHandler and getHandler()
  if handler then handler(err) end
end

-- ---------------------------------------------------------------------------
-- Chat
-- ---------------------------------------------------------------------------
local function sideWords(side) return side == "below" and "at or below" or "at or above" end

-- One chat line for each of the first MAX_CHAT alerts of `list` ({ {id, side, price, limit}, ... }), and one more for the rest.
function Toast.Lines(list)
  local lines = {}
  for i = 1, math.min(#list, Toast.MAX_CHAT) do
    local alert = list[i]
    lines[#lines + 1] = "Price alert: " .. A.UI.Results.ItemLink(alert.id) .. " is " .. Fmt.Money(alert.price) .. ", "
      .. sideWords(alert.side) .. " your " .. Fmt.Money(alert.limit) .. " alert."
  end
  local more = #list - Toast.MAX_CHAT
  if more > 0 then
    lines[#lines + 1] = "and " .. more .. " more price alert" .. (more == 1 and "" or "s") .. ", listed on the Overview."
  end
  return lines
end

-- ---------------------------------------------------------------------------
-- Sound
-- ---------------------------------------------------------------------------
-- The game's toast sound, or its raid warning when a client has no such sound. A client with neither plays nothing.
function Toast.Sound()
  local env = A.env
  local play, kit = env.PlaySound, env.SOUNDKIT
  if type(play) ~= "function" or type(kit) ~= "table" then return end
  local sound = kit.UI_BNET_TOAST or kit.RAID_WARNING
  if sound then pcall(play, sound) end
end

-- ---------------------------------------------------------------------------
-- The message on the screen
-- ---------------------------------------------------------------------------
-- Opens an item: in the Auction House panel while the game's Auction House is open (it is where the player is, and the panel is the
-- price history right beside it), otherwise in this addon's window, on `page` (a page of the window; none: the page it is on).
function Toast.Open(id, page)
  if not id then return end
  local ahf = A.env.AuctionHouseFrame
  if A.Get("ahPanel") ~= false and type(ahf) == "table" and ahf.IsShown and ahf:IsShown() then
    A.UI.AHPanel.Show(id)
    return
  end
  A.UI.Window.Show(page)
  A.Controller.Select(id)
end

-- Makes `target` a message on the screen for a list: target.Show(list) puts it up (the first target.MAX_ROWS entries, and a count of
-- the rest), target.Hide() takes it down, and target.frame is the window once there is one. It goes by itself after target.DURATION
-- seconds, and on a right click. The target names the window (NAME), its WIDTH, MAX_ROWS and DURATION; spec says what is in it:
--   title(count)       the heading
--   fill(row, entry)   the price (row.price) and the line under the item's name (row.phrase) for an entry of the list ({ id = ..., ... })
--   place(frame)       where the window goes each time it is put up
--   page               the page of the main window that a click on an entry opens the item on (none: the page it is on)
function Toast.Panel(target, spec)
  local shown = 0           -- counts the messages put up, so a message's timer takes down only that message, not a newer one

  function target.Hide()
    if target.frame then target.frame:Hide() end
  end

  local function buildRow(f, index)
    local row = CreateFrame("Button", nil, f)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -(HEAD_H + 1 + (index - 1) * ROW_H))
    row:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -(HEAD_H + 1 + (index - 1) * ROW_H))
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.highlight = Theme.Fill(row, C.hover)
    row.highlight:Hide()

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(28, 28)
    row.icon:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.price = Theme.Text(row, "normal", "RIGHT")
    row.price:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -5)
    row.name = Theme.Text(row, "normal", "LEFT")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 0)
    row.name:SetPoint("RIGHT", row.price, "LEFT", -6, 0)
    row.phrase = Theme.Text(row, "dim", "LEFT")
    row.phrase:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    row.phrase:SetPoint("RIGHT", row, "RIGHT", -8, 0)

    row:SetScript("OnClick", function(self, button)
      if button == "RightButton" then
        target.Hide()
      elseif self.itemID then
        Toast.Open(self.itemID, spec.page)
      end
    end)
    row:SetScript("OnEnter", function(self)
      self.highlight:Show()
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine("Click to open this item. Right-click to put the message away.", 1, 1, 1, true)
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function(self)
      self.highlight:Hide()
      GameTooltip:Hide()
    end)
    return row
  end

  local function build()
    local f = CreateFrame("Frame", target.NAME, UIParent)
    target.frame = f
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetSize(target.WIDTH, HEAD_H + MARGIN)
    Theme.Fill(f, C.window)
    Theme.Border(f, C.gold, 1)

    local bar = CreateFrame("Frame", nil, f)
    bar:SetHeight(HEAD_H)
    bar:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    Theme.Fill(bar, C.title)
    f.title = Theme.Text(bar, "gold", "LEFT")
    f.title:SetPoint("LEFT", bar, "LEFT", 10, 0)
    f.close = W.Button(bar, "x", function() target.Hide() end, { width = 22, height = 18, plainText = true })
    f.close:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
    f.title:SetPoint("RIGHT", f.close, "LEFT", -6, 0)

    f.rows = {}
    for i = 1, target.MAX_ROWS do f.rows[i] = buildRow(f, i) end
    f.more = Theme.Text(f, "dim", "LEFT")

    f:SetScript("OnMouseUp", function(_, button)
      if button == "RightButton" then target.Hide() end
    end)
    f:Hide()
    return f
  end

  local function paintRow(row, entry)
    local id = entry.id
    local info = A.Items.Ensure(id) or {}
    row.itemID = id
    row.icon:SetTexture(info.icon or 134400)
    row.name:SetText(info.name and Fmt.ColorName(info.name, info.quality) or Theme.Colorize("Item " .. id, Theme.hex.dim))
    spec.fill(row, entry)
    row:Show()
  end

  -- Puts up the message for `list`: the items, the first few of them, and the count of the rest.
  function target.Show(list)
    if type(list) ~= "table" or #list == 0 then return end
    local f = target.frame or build()
    local count = #list
    f.title:SetText(spec.title(count))

    local rows = math.min(count, target.MAX_ROWS)
    for i = 1, target.MAX_ROWS do
      if i <= rows then paintRow(f.rows[i], list[i]) else f.rows[i]:Hide() end
    end
    local height = HEAD_H + 1 + rows * ROW_H + MARGIN
    if count > rows then
      f.more:ClearAllPoints()
      f.more:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -(HEAD_H + 1 + rows * ROW_H + 2))
      f.more:SetText("and " .. (count - rows) .. " more")
      f.more:Show()
      height = height + MORE_H
    else
      f.more:Hide()
    end
    f:SetHeight(height)
    spec.place(f)
    f:Show()

    shown = shown + 1
    local mine = shown
    A.After(target.DURATION, function()
      if mine == shown then f:Hide() end
    end)
  end
end

-- The price alerts' message: the price found and the line it crossed. It is the top one.
Toast.Panel(Toast, {
  title = function(count) return count == 1 and "Price alert" or (count .. " price alerts") end,
  fill = function(row, alert)
    row.price:SetText(Fmt.Money(alert.price))
    row.phrase:SetText(A.Alerts.Phrase(alert.side, alert.limit))
  end,
  place = function(f)
    f:ClearAllPoints()
    f:SetPoint("TOP", UIParent, "TOP", 0, -140)
  end,
})

-- ---------------------------------------------------------------------------
-- Hearing the alerts
-- ---------------------------------------------------------------------------
-- Each way of telling is its own step: one that fails (and is reported) does not stop the others.
local function step(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then report(err) end
end

function Toast.OnFired(list)
  if type(list) ~= "table" or #list == 0 then return end
  if A.Get("alertChat") ~= false then
    step(function()
      for _, line in ipairs(Toast.Lines(list)) do A.Print(line) end
    end)
  end
  if A.Get("alertToast") ~= false then step(Toast.Show, list) end
  if A.Get("alertSound") ~= false then step(Toast.Sound) end
end

A.Bus.On("ALERT_FIRED", function(list) Toast.OnFired(list) end)

local ADDON, A = ...

-- The small window where a price alert is set: a price to be at or below and/or one to be at or above, typed as gold, silver and copper
-- ("12g 50s"). It opens from the Alert button on an item and from a click on the item's price chart, which brings the price clicked.
-- Nothing is saved until Save, and what cannot be saved is explained in the window.
local Theme = A.UI.Theme
local W = A.UI.Widgets
local C = Theme.color
local Fmt = A.Format
local Editor = {}
A.UI.AlertEditor = Editor

Editor.NAME = "AuctionatorToGoAlertEditor"
Editor.frame, Editor.itemID = nil, nil

local WIDTH, HEIGHT, PAD = 320, 232, 16
local EXAMPLE = "12g 50s"
local ORDER_TEXT = "The price to be at or below has to be under the price to be at or above."

local function money(copper) return Fmt.Money(copper, { plain = true }) end

-- A price from a click on the chart, held to three significant digits ("11,237" is "11,200"), so what is offered is a price someone
-- would type; never less than a copper and never more than there can be. nil when it is not a number.
function Editor.RoundPrice(price)
  if type(price) ~= "number" or price ~= price then return nil end
  if price >= A.Alerts.MAX_PRICE then return A.Alerts.MAX_PRICE end
  local step = 1
  while price / step >= 1000 do step = step * 10 end
  local rounded = math.floor(price / step + 0.5) * step
  return math.max(1, math.min(A.Alerts.MAX_PRICE, rounded))
end

local function setError(text)
  Editor.error:SetText(text or "")
end

-- ---------------------------------------------------------------------------
-- Saving
-- ---------------------------------------------------------------------------
-- A box's price: its copper, or nil for an empty box, or false and the box's text when the text is not a price.
local function read(box)
  local text = (box:GetText() or ""):match("^%s*(.-)%s*$")
  if text == "" then return nil end
  local copper = Fmt.ParseMoney(text)
  if not copper then return false, text end
  return copper
end

function Editor.Close()
  if Editor.frame then Editor.frame:Hide() end
end

-- Sets the alert from the two boxes, says so in chat and closes; or says in the window what is wrong with them.
function Editor.Save()
  local id = Editor.itemID
  if not id then return end
  setError("")
  local below, belowText = read(Editor.belowBox)
  local above, aboveText = read(Editor.aboveBox)
  local bad = (below == false and belowText) or (above == false and aboveText)
  if bad then
    setError('Could not read "' .. bad .. '" as a price. Try gold, silver and copper, like ' .. EXAMPLE .. '.')
    return
  end
  if not below and not above then
    setError("Enter a price in one or both boxes.")
    return
  end
  if below and above and below >= above then
    setError(ORDER_TEXT)
    return
  end
  local ok, why = A.Alerts.Set(id, below, above)
  if not ok then
    setError(why == "order" and ORDER_TEXT or "That alert could not be set.")
    return
  end
  Editor.Close()
  local text = "Price alert set for " .. A.UI.Results.ItemLink(id) .. ": " .. A.Alerts.Describe(below, above) .. "."
  local now = A.Controller.OwnPriceOf(id)
  if now and ((below and now <= below) or (above and now >= above)) then
    text = text .. " It is " .. money(now) .. " now, so a scan will tell you."
  end
  A.Print(text)
end

function Editor.Remove()
  local id = Editor.itemID
  if not id then return end
  A.Alerts.Clear(id)
  Editor.Close()
  A.Print("Price alert removed for " .. A.UI.Results.ItemLink(id) .. ".")
end

-- ---------------------------------------------------------------------------
-- The window
-- ---------------------------------------------------------------------------
local function labelledBox(f, text, color, column)
  local x = PAD + column * ((WIDTH - 2 * PAD - 8) / 2 + 8)
  local width = (WIDTH - 2 * PAD - 8) / 2
  local label = Theme.Text(f, "small", "LEFT")
  label:SetPoint("TOPLEFT", f, "TOPLEFT", x, -76)
  label:SetText(text)
  label:SetTextColor(color[1], color[2], color[3], 1)
  local box = W.EditBox(f, "none", function(_, typed) if typed then setError("") end end, {
    height = 26, maxLetters = 24, reserveRight = 0, commitEmpty = true, onCommit = function() Editor.Save() end,
  })
  box:SetWidth(width)
  box:SetPoint("TOPLEFT", f, "TOPLEFT", x, -92)
  return box
end

local function build()
  local f = CreateFrame("Frame", Editor.NAME, UIParent)
  Editor.frame = f
  f:SetFrameStrata("DIALOG")
  f:SetToplevel(true)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetSize(WIDTH, HEIGHT)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
  Theme.Fill(f, C.window)
  Theme.Border(f, C.border, 2)

  local bar = CreateFrame("Frame", nil, f)
  bar:SetHeight(28)
  bar:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
  bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
  Theme.Fill(bar, C.title)
  bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function() f:StartMoving() end)
  bar:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
  local close = W.Button(bar, "x", function() Editor.Close() end, { width = 24, height = 20, plainText = true })
  close:SetPoint("RIGHT", bar, "RIGHT", -6, 0)
  Editor.title = Theme.Text(bar, "gold", "LEFT")
  Editor.title:SetPoint("LEFT", bar, "LEFT", 12, 0)
  Editor.title:SetPoint("RIGHT", close, "LEFT", -6, 0)

  Editor.now = Theme.Text(f, "normal", "LEFT")
  Editor.now:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -42)
  Editor.now:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -42)
  local intro = Theme.Text(f, "dim", "LEFT")
  intro:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -58)
  intro:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -58)
  intro:SetText("Tell me when a scan finds its lowest price:")

  Editor.belowBox = labelledBox(f, "At or below", C.good, 0)
  Editor.aboveBox = labelledBox(f, "At or above", C.amber, 1)

  local help = Theme.Text(f, "dim", "LEFT")
  help:SetWordWrap(true)
  help:SetJustifyV("TOP")
  help:SetHeight(28)
  help:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -126)
  help:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -126)
  help:SetText("Type gold, silver and copper, like " .. EXAMPLE .. ". Leave a box empty to watch for the other price only.")

  Editor.error = Theme.Text(f, "normal", "LEFT")
  Editor.error:SetWordWrap(true)
  Editor.error:SetJustifyV("TOP")
  Editor.error:SetHeight(28)
  Editor.error:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -158)
  Editor.error:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -158)
  Editor.error:SetTextColor(C.bad[1], C.bad[2], C.bad[3], 1)

  local buttonWidth = (WIDTH - 2 * PAD - 16) / 3
  Editor.saveButton = W.Button(f, "Save", function() Editor.Save() end, { width = buttonWidth, height = 26, fill = C.active })
  Editor.saveButton:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PAD, 14)
  Editor.removeButton = W.Button(f, "Remove", function() Editor.Remove() end, { width = buttonWidth, height = 26 })
  Editor.removeButton:SetPoint("LEFT", Editor.saveButton, "RIGHT", 8, 0)
  Editor.cancelButton = W.Button(f, "Cancel", function() Editor.Close() end, { width = buttonWidth, height = 26 })
  Editor.cancelButton:SetPoint("LEFT", Editor.removeButton, "RIGHT", 8, 0)

  table.insert(UISpecialFrames, Editor.NAME)
  f:Hide()
  return f
end

-- Opens the window for an item, with its alert if it has one. opts.price: a price clicked on the item's chart. It is offered on the side
-- of the price now that it falls on (at or above when it is over it, at or below otherwise), and the other side stays as it was.
function Editor.Open(id, opts)
  if type(id) ~= "number" then return end
  local f = Editor.frame or build()
  opts = opts or {}
  Editor.itemID = id

  local info = A.Items.Ensure(id) or {}
  local name = info.name and Fmt.ColorName(info.name, info.quality) or Theme.Colorize("Item " .. id, Theme.hex.dim)
  Editor.title:SetText("Price alert: " .. name)
  local now = A.Controller.OwnPriceOf(id)
  Editor.now:SetText("Lowest now: " .. Fmt.Money(now))

  local below, above = A.Alerts.Get(id)
  local clicked = Editor.RoundPrice(opts.price)
  if clicked then
    if now and clicked > now then above = clicked else below = clicked end
  end
  Editor.belowBox:SetText(below and money(below) or "")
  Editor.aboveBox:SetText(above and money(above) or "")
  Editor.removeButton:SetEnabled(A.Alerts.Has(id))
  setError("")
  f:Show()
end

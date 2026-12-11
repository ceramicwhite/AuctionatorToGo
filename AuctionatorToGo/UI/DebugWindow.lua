local ADDON, A = ...

-- A window with text in a box the player can select and copy (Ctrl+C), for /atg debug: the game has no way to put text on
-- the clipboard, and chat cannot be selected. The text is selected and the box has the keyboard when it opens, so Ctrl+C copies
-- it at once. The box is the player's to read and copy, not to edit: typing in it puts the text back.
local Theme = A.UI.Theme
local W = A.UI.Widgets
local C = Theme.color
local DebugWindow = {}
A.UI.DebugWindow = DebugWindow

local WIDTH, HEIGHT, PAD = 660, 460, 16
local SCROLLBAR = 28                -- room to the right of the text for the scroll bar
local CHARS_PER_LINE, LINE_HEIGHT = 80, 15

-- The box grows with its text inside the scroll frame, so it is given room for every line and for the ones that wrap.
local function heightFor(text)
  local lines = 0
  for line in (text .. "\n"):gmatch("(.-)\n") do lines = lines + math.max(1, math.ceil(#line / CHARS_PER_LINE)) end
  return lines * LINE_HEIGHT + 24
end

local function create()
  local f = CreateFrame("Frame", "AuctionatorToGoDebug", UIParent)
  DebugWindow.frame = f
  f:SetFrameStrata("DIALOG")
  f:SetMovable(true)
  f:SetClampedToScreen(false)          -- like the main window, it can be dragged part way off the screen
  f:EnableMouse(true)
  f:SetSize(WIDTH, HEIGHT)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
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
  f.title = Theme.Text(bar, "title", "LEFT")
  f.title:SetPoint("LEFT", bar, "LEFT", 12, 0)
  local x = W.Button(bar, "x", function() f:Hide() end, { width = 24, height = 20, plainText = true })
  x:SetPoint("RIGHT", bar, "RIGHT", -6, 0)

  DebugWindow.hint = Theme.Text(f, "dim", "LEFT")
  DebugWindow.hint:SetWordWrap(true)
  DebugWindow.hint:SetJustifyV("TOP")
  DebugWindow.hint:SetHeight(30)
  DebugWindow.hint:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -38)
  DebugWindow.hint:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -38)
  DebugWindow.hint:SetText("Press Ctrl+C to copy all of this, then paste it into a new issue at github.com/ceramicwhite/AuctionatorToGo/issues "
    .. "and say what you were doing. Esc closes the window.")

  local scroll = CreateFrame("ScrollFrame", "AuctionatorToGoDebugScroll", f, "UIPanelScrollFrameTemplate")
  DebugWindow.scroll = scroll
  scroll:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -74)
  scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD - SCROLLBAR, 56)

  local edit = CreateFrame("EditBox", nil, scroll)
  DebugWindow.edit = edit
  edit:SetMultiLine(true)
  edit:SetAutoFocus(false)
  edit:SetMaxLetters(0)                       -- an edit box keeps only 256 letters unless told otherwise
  if ChatFontNormal then edit:SetFontObject(ChatFontNormal) end
  edit:SetWidth(WIDTH - 2 * PAD - SCROLLBAR - 4)
  scroll:SetScrollChild(edit)
  edit:SetScript("OnEscapePressed", function() f:Hide() end)
  edit:SetScript("OnTextChanged", function(self, userInput)
    if userInput and f.text then
      self:SetText(f.text)                    -- typed over: put the text back (this change is not the player's)
      self:HighlightText()
    end
  end)

  DebugWindow.selectButton = W.Button(f, "Select all", function()
    edit:SetFocus()
    edit:HighlightText()
  end, { width = 110, height = 24 })
  DebugWindow.selectButton:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PAD, 16)
  DebugWindow.closeButton = W.Button(f, "Close", function() f:Hide() end, { width = 110, height = 24 })
  DebugWindow.closeButton:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 16)

  table.insert(UISpecialFrames, "AuctionatorToGoDebug")
  f:Hide()
  return f
end

-- Open the window with `text` (replacing what it held) selected and ready to copy.
function DebugWindow.Show(title, text)
  local f = DebugWindow.frame or create()
  text = text or ""
  f.text = text
  f.title:SetText(title or "Auctionator To Go diagnostics")
  local edit = DebugWindow.edit
  edit:SetText(text)
  edit:SetHeight(heightFor(text))
  DebugWindow.scroll:SetVerticalScroll(0)
  f:Show()
  edit:SetFocus()
  edit:HighlightText()
  return f
end

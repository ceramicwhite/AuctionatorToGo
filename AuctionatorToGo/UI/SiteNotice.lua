local ADDON, A = ...

-- A short notice that asks the player to share their saved file with the community price site, so that the site has their auction
-- history. It is put on the screen once: a few seconds after the first login on a version that has it (Core/Main.lua calls Maybe;
-- `siteNoticeSeen` in the saved table is set when it goes up, so a player who logs out with it open, or never looks, is not asked
-- again), and whenever the button in Options asks for it. It is a small window of its own with the address in a box that can be
-- selected and copied (an addon cannot open a web page), where the file is and when the game writes it, and one Dismiss button.
-- Nothing in it takes the keyboard: the player may be walking when it appears.
-- This is the only place, with the Options button that opens it, where the addon names the site. Only checked against the widget
-- stub: say so.
local Theme = A.UI.Theme
local W = A.UI.Widgets
local C = Theme.color
local Notice = {}
A.UI.SiteNotice = Notice

Notice.SITE = "wowforever.casa"
Notice.NAME = "AuctionatorToGoSiteNotice"
Notice.DELAY = 6            -- seconds after the login before it appears: the loading screen and the other addons' messages are over

Notice.OPTIONS_LABEL = "Please visit " .. Notice.SITE .. " and upload your auction history"    -- the Options button that shows the notice

local WIDTH, HEIGHT, PAD = 380, 266, 16

local BODY = "Please visit the site below and upload your Auctionator To Go saved file, to add your auction history to it."
local FILE = "The file is AuctionatorToGo.lua, in the SavedVariables folder of your account (WTF\\Account\\<your account>). "
  .. "The game writes it when you log out or type /reload, so upload it after you have played."

local function create()
  local f = CreateFrame("Frame", Notice.NAME, UIParent)
  Notice.frame = f
  f:SetFrameStrata("DIALOG")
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
  local title = Theme.Text(bar, "title", "LEFT")
  title:SetPoint("LEFT", bar, "LEFT", 12, 0)
  title:SetText("Auctionator To Go")
  local close = W.Button(bar, "x", function() f:Hide() end, { width = 24, height = 20, plainText = true })
  close:SetPoint("RIGHT", bar, "RIGHT", -6, 0)

  local body = Theme.Text(f, "normal", "LEFT")
  Notice.body = body
  body:SetWordWrap(true)
  body:SetJustifyV("TOP")
  body:SetHeight(44)
  body:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -44)
  body:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -44)
  body:SetText(BODY)

  local file = Theme.Text(f, "dim", "LEFT")
  Notice.fileNote = file
  file:SetWordWrap(true)
  file:SetJustifyV("TOP")
  file:SetHeight(58)
  file:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -96)
  file:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -96)
  file:SetText(FILE)

  local label = Theme.Text(f, "dim", "LEFT")
  label:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -162)
  label:SetText("The address (click it, then press Ctrl+C to copy):")

  -- The address, in a box to copy from. Clicking the box selects it; the box never takes the keyboard by itself, and what is typed in
  -- it is put back.
  local box = CreateFrame("Frame", nil, f)
  box:SetHeight(26)
  box:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -180)
  box:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -180)
  Theme.Fill(box, C.input)
  Theme.Border(box, C.border, 1)
  local edit = CreateFrame("EditBox", nil, f)
  Notice.addressBox = edit
  edit:SetPoint("TOPLEFT", box, "TOPLEFT", 8, -2)
  edit:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -8, 2)
  edit:SetFontObject("GameFontHighlight")
  edit:SetAutoFocus(false)
  edit:SetMaxLetters(64)
  edit:SetText(Notice.SITE)
  edit:SetScript("OnTextChanged", function(self, userInput)
    if userInput then
      self:SetText(Notice.SITE)
      self:HighlightText()
    end
  end)
  edit:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
  edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  edit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)

  Notice.dismissButton = W.Button(f, "Dismiss", function() f:Hide() end, { width = 120, height = 24 })
  Notice.dismissButton:SetPoint("BOTTOM", f, "BOTTOM", 0, 16)

  table.insert(UISpecialFrames, Notice.NAME)
  f:Hide()
  return f
end

-- Put the notice on the screen.
function Notice.Show()
  local f = Notice.frame or create()
  f:Show()
  return f
end

-- The first-login notice: shown if it has not been, and then never again. An error in drawing it is logged and does not reach the
-- login; the notice is tried again at the next one.
function Notice.Maybe()
  if not A.db or A.db.siteNoticeSeen then return end
  local ok, err = pcall(Notice.Show)
  if ok then
    A.db.siteNoticeSeen = true
  elseif A.LogError then
    A.LogError("SiteNotice.Show", err)
  end
end

function Notice.DebugLines()
  local seen = A.db and A.db.siteNoticeSeen
  return { "Site notice: " .. (seen and "shown (once, on the first login after it came)" or "not shown yet") }
end

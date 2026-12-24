local ADDON, A = ...

-- "Other AHs" tab: what the item cost on the player's other Auction Houses the last time each was scanned (Adapter.OtherMarkets).
-- Read only: the rest of the addon keeps working on the Auction House being played.
local Theme = A.UI.Theme
local Table = A.UI.Table
local Fmt = A.Format
local TabMarkets = {}
A.UI.TabMarkets = TabMarkets

local ROW_HEIGHT = 20
local EMPTY = "No price for this item on another Auction House yet. Log in on a character there and scan it once; "
  .. "its prices then show here on every character."

local READING = "Reading your other Auction Houses..."

local function seen(row)
  if not row.age then return "—" end
  return row.age <= 0 and "today" or (row.age .. "d ago")
end

function TabMarkets.Build(parent)
  local view = CreateFrame("Frame", nil, parent)
  view:SetAllPoints(parent)

  view.table = Table.New(view, {
    columns = {
      Table.TextColumn("market", "Auction House", { flex = 1, sortable = false }, function(row) return row.market end),
      Table.TextColumn("price", "Lowest", { width = 84, align = "RIGHT", sortable = false }, function(row) return Fmt.Money(row.price) end),
      Table.TextColumn("qty", "Listed", { width = 46, align = "RIGHT", sortable = false },
        function(row) return row.qty and Fmt.Count(row.qty) or "—" end),
      Table.TextColumn("seen", "Seen", { width = 56, align = "RIGHT", sortable = false }, seen),
    },
    rowHeight = ROW_HEIGHT,
  })
  view.table.frame:SetPoint("TOPLEFT", view, "TOPLEFT", 0, -2)
  view.table.frame:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)

  view.empty = Theme.Text(view, "dim", "CENTER")
  view.empty:SetWordWrap(true)
  view.empty:SetPoint("LEFT", view.table.frame, "LEFT", 20, 0)
  view.empty:SetPoint("RIGHT", view.table.frame, "RIGHT", -30, 0)
  view.empty:SetPoint("TOP", view.table.frame, "TOP", 0, -50)
  view.empty:SetText(EMPTY)
  view.empty:Hide()
  return view
end

-- The item's plain key holds every version's auctions, so it is the one looked up: the lowest over all item levels and suffixes.
function TabMarkets.Update(view, id)
  view.itemID = id
  local rows, pending = A.Adapter.OtherMarkets(tostring(id))
  view.table:SetData(rows)
  view.empty:SetText(pending and READING or EMPTY)
  view.empty:SetShown(#rows == 0)
  if pending and not view.waiting then          -- one more market each frame, for whatever item is shown by then
    view.waiting = true
    A.After(0, function()
      view.waiting = false
      TabMarkets.Update(view, view.itemID)
    end)
  end
end

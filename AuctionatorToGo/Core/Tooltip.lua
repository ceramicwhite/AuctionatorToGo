local ADDON, A = ...

-- Adds to item tooltips: the lowest known price, what selling the item would pay (the Auction House's lowest price less its cut
-- against what a vendor pays, the better one in green) and your ownership across characters. Each kind of line has its own
-- option. Uses the modern tooltip data hook, never touches secret values, and swallows its own errors so a tooltip can never break.
local Fmt = A.Format
local Tooltip = {}
A.Tooltip = Tooltip

local MAX_CHARACTERS = 5
local MAX_STACK = 1000                 -- more than any stack in the game: a count above it is not one
local GOOD = { 0.37, 0.83, 0.37 }      -- green, as Format.Change draws a rise

local function secret(v) return issecretvalue and issecretvalue(v) end

-- What a vendor pays for one, or nil when none buys it: the item's cached facts, else what the game says now (asking
-- never saves anything, so hovering an item this addon has not met costs nothing). The game's own function is C_Item's; the plain
-- global is what older clients have, and the newest have none.
local function vendorPrice(id)
  local sell = A.Controller.VendorOf(id)
  if sell == nil then
    local items = A.env.C_Item
    local getInfo = (items and items.GetItemInfo) or A.env.GetItemInfo
    if type(getInfo) == "function" then
      local got = { pcall(getInfo, id) }
      sell = got[1] and got[12] or nil          -- (the pcall's own flag comes first, then the 11th thing GetItemInfo returns)
    end
  end
  if type(sell) ~= "number" or secret(sell) or sell ~= sell or sell < 1 or sell == math.huge then return nil end
  return sell
end

-- How many are in the stack the tooltip is for, when it is for a bag slot; 1 anywhere else, and for a count that cannot be a stack.
-- The slot's button is asked in the two ways the game's bag buttons have offered it.
local function stackOf(tooltip)
  local owner = tooltip.GetOwner and tooltip:GetOwner()
  if owner == nil then return 1 end
  local count = owner.count
  if count == nil and owner.GetBagID and owner.GetID and C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(owner:GetBagID(), owner:GetID())
    count = info and info.stackCount
  end
  if type(count) ~= "number" or secret(count) or count ~= count or count < 2 or count > MAX_STACK or count % 1 ~= 0 then return 1 end
  return count
end

function Tooltip.StackCount(tooltip)
  local ok, count = pcall(stackOf, tooltip)
  return ok and count or 1
end

-- The rows for what selling `count` of the item would pay. `price` is the Auction House's lowest price for one (nil when it has
-- none). The game takes its cut from the whole auction, so the cut comes off the stack's price, not off each one's. The way that
-- pays more is marked good, and its amount is written without the coin colours, which would override the green; with only one
-- way, or a tie, nothing is marked.
local function cashOut(lines, id, price, count)
  local ah = price and A.Fees.Net(price * count)
  if ah and ah < 1 then ah = nil end
  local each = vendorPrice(id)
  local vendor = each and each * count
  if not ah and not vendor then return end
  local suffix = count > 1 and ("  x" .. Fmt.Count(count)) or ""
  local better = ah and vendor and ah ~= vendor and (ah > vendor and "ah" or "vendor") or nil
  if ah then
    lines[#lines + 1] = { left = "Auction House, after the " .. A.Fees.Percent() .. "% cut" .. suffix,
      right = Fmt.Money(ah, { plain = better == "ah" }), good = better == "ah" }
  end
  if vendor then
    lines[#lines + 1] = { left = "Vendor" .. suffix, right = Fmt.Money(vendor, { plain = better == "vendor" }), good = better == "vendor" }
  end
end

-- { {left, right, dim, good} } for an item id (and the number in the stack under the cursor); empty when there is nothing to say.
function Tooltip.LinesFor(id, count)
  if type(count) ~= "number" or count < 1 then count = 1 end
  local lines = {}
  local Ct = A.Controller
  local s = Ct.Summary(id)
  if s and A.Get("tooltipPrice") ~= false then
    local when = ""
    if s.ageDays then when = s.ageDays <= 0 and "  (today)" or ("  (" .. s.ageDays .. "d ago)") end
    local viewed = A.Adapter.Viewing()
    lines[#lines + 1] = { left = "Auctionator To Go · lowest price" .. (viewed and (" (" .. viewed .. ")") or ""), right = Fmt.Money(s.last) .. when }
  end

  if A.Get("tooltipCashOut") ~= false then cashOut(lines, id, s and s.last, count) end

  local owned = A.Get("tooltipOwned") ~= false and A.Inventory.Owned(id)
  if owned and owned.total > 0 then
    local order, perChar = {}, {}
    for _, row in ipairs(owned.rows) do
      if not row.shared then
        local key = row.charKey or "warband"
        if not perChar[key] then
          perChar[key] = { name = row.name and (row.surname and (row.name .. " " .. row.surname) or row.name) or "Warband", count = 0 }
          order[#order + 1] = key
        end
        perChar[key].count = perChar[key].count + row.count
      end
    end
    local parts = {}
    for i = 1, math.min(#order, MAX_CHARACTERS) do
      local c = perChar[order[i]]
      parts[#parts + 1] = c.name .. " " .. Fmt.Count(c.count)
    end
    if #order > MAX_CHARACTERS then parts[#parts + 1] = "+" .. (#order - MAX_CHARACTERS) .. " more" end
    lines[#lines + 1] = { left = "Auctionator To Go · you own " .. Fmt.Count(owned.total), right = nil }
    lines[#lines + 1] = { left = table.concat(parts, " · "), right = nil, dim = true }
  end
  return lines
end

function Tooltip.Decorate(tooltip, data)
  if not A.Get("tooltips") then return end
  if type(data) ~= "table" then return end
  local id = data.id
  if issecretvalue and issecretvalue(id) then return end
  if type(id) ~= "number" then return end
  for _, line in ipairs(Tooltip.LinesFor(id, Tooltip.StackCount(tooltip))) do
    if line.right and line.good then
      tooltip:AddDoubleLine(line.left, line.right, GOOD[1], GOOD[2], GOOD[3], GOOD[1], GOOD[2], GOOD[3])
    elseif line.right then
      tooltip:AddDoubleLine(line.left, line.right, 1, 0.82, 0, 1, 1, 1)
    elseif line.dim then
      tooltip:AddLine(line.left, 0.7, 0.7, 0.7)
    else
      tooltip:AddLine(line.left, 1, 0.82, 0)
    end
  end
end

-- Returns true when the hook was installed.
function Tooltip.Install()
  local processor = TooltipDataProcessor
  local itemType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
  if not (processor and processor.AddTooltipPostCall and itemType) then return false end
  processor.AddTooltipPostCall(itemType, function(tooltip, data)
    pcall(Tooltip.Decorate, tooltip, data)
  end)
  return true
end

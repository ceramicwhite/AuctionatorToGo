-- Reference ENCODER for the community price file (docs/community-file.md). The addon only reads that file (Data/Community.lua);
-- whoever writes it (the site today, a desktop app one day) has its own encoder. This one is what the tests, the size spike and
-- scripts/make-community-fixture.lua use, and it is the byte-for-byte oracle an independent encoder can be compared with.
-- Plain Lua 5.1 (no integer division, no bit operators): `local Enc = dofile("scripts/community_encode.lua")`.
local Enc = {}

-- Digits: a number is written in 64-symbol text. Fixed-width numbers (the index) are big-endian base 64; a varint is little-endian
-- groups of 5 bits, one symbol each: symbols 0-31 end the number, symbols 32-63 mean "more follows" (the symbol minus 32 is the group).
Enc.DIGITS = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_"
Enc.REC = 13                    -- characters of one index record: key number (8) + offset into data (5)
local CH = {}
for i = 0, 63 do CH[i] = Enc.DIGITS:sub(i + 1, i + 1) end

local floor = math.floor

local function whole(n, what)
  if type(n) ~= "number" or n ~= floor(n) or n < 0 or n >= 2 ^ 53 then
    error("community_encode: " .. what .. " must be a whole number from 0 to 2^53, got " .. tostring(n), 3)
  end
end

function Enc.var(n)
  whole(n, "a varint")
  local out = {}
  repeat
    local d = n % 32
    n = (n - d) / 32
    out[#out + 1] = CH[n > 0 and d + 32 or d]
  until n == 0
  return table.concat(out)
end

function Enc.fixed(n, width)
  whole(n, "an index number")
  local out = {}
  for i = width, 1, -1 do
    local d = n % 64
    out[i] = CH[d]
    n = (n - d) / 64
  end
  if n ~= 0 then error("community_encode: number does not fit in " .. width .. " digits", 2) end
  return table.concat(out)
end

local function zig(n) return n >= 0 and n * 2 or -n * 2 - 1 end
Enc.zig = zig

-- %XX for '%', control characters, DEL and ']' (which could end a long string): used for names in text blocks.
function Enc.escape(s)
  return (tostring(s):gsub("[%%%c%]\127]", function(c) return string.format("%%%02X", c:byte()) end))
end

-- "123" -> id, 0, 0 ; "g:123:200" -> id, 1, 200 ; "gr:123:of Bear" -> id, 2, "of Bear"
local function parseKey(key)
  local plain = key:match("^(%d+)$")
  if plain then return tonumber(plain), 0, 0, plain end
  local gid, ilvl = key:match("^g:(%d+):(%d+)$")
  if gid then return tonumber(gid), 1, tonumber(ilvl), gid end
  local rid, suffix = key:match("^gr:(%d+):(.+)$")
  if rid then return tonumber(rid), 2, suffix, rid end
  error("community_encode: not an item key: " .. tostring(key), 3)
end

-- One series: { key, last = price|nil, lastDay = day|nil (default: the last row's), days = { {day, low, high, qty|nil}, ... } }
-- -> the text of its span in `data`. `base` is the market's first day.
--   header: first day - base ; lastCode (0 = no last price, else 1 + zigzag(last - the last row's low)) ; and only with a last
--   price, zigzag(the last row's day - lastDay)
--   per row: (gap in days - 1) * 2 + (1 when high > low) ; zigzag(low - the previous row's low) ; high - low (only when high > low) ;
--   zigzag(qtyCode - the previous qtyCode), where qtyCode is 0 for "no quantity" and quantity + 1 otherwise
function Enc.series(s, base)
  local days = s.days
  if type(days) ~= "table" or #days == 0 then error("community_encode: series " .. tostring(s.key) .. " has no days", 2) end
  local out = { Enc.var(days[1].day - base) }
  local lastRow = days[#days]
  if s.last == nil then
    out[#out + 1] = Enc.var(0)
  else
    out[#out + 1] = Enc.var(zig(s.last - lastRow.low) + 1)
    out[#out + 1] = Enc.var(zig(lastRow.day - (s.lastDay or lastRow.day)))
  end
  local prevDay, prevLow, prevCode = nil, 0, 0
  for _, d in ipairs(days) do
    local high = d.high or d.low
    if d.low < 0 or high < d.low then error("community_encode: " .. tostring(s.key) .. " has low > high on day " .. d.day, 2) end
    if prevDay and d.day <= prevDay then error("community_encode: " .. tostring(s.key) .. " days are not ascending", 2) end
    local flag = high > d.low and 1 or 0
    out[#out + 1] = Enc.var((prevDay and (d.day - prevDay - 1) or 0) * 2 + flag)
    out[#out + 1] = Enc.var(zig(d.low - prevLow))
    if flag == 1 then out[#out + 1] = Enc.var(high - d.low) end
    local code = d.qty == nil and 0 or d.qty + 1
    out[#out + 1] = Enc.var(zig(code - prevCode))
    prevDay, prevLow, prevCode = d.day, d.low, code
  end
  return table.concat(out)
end

-- A list of series -> one market's block: { count, base, first, last, suffixes, index, data }.
-- The records of `index` are sorted by key number = id * 262144 + class * 65536 + sub (class 0 plain, 1 "g:" with sub = item level,
-- 2 "gr:" with sub = the position of the suffix in `suffixes`, which lists them sorted, one per line, % escaped).
function Enc.market(list)
  local base, first, last = math.huge, math.huge, -math.huge
  local suffixSet = {}
  for _, s in ipairs(list) do
    local _, class, sub = parseKey(s.key)
    if class == 2 then suffixSet[sub] = true end
    base = math.min(base, s.days[1].day)
    first = math.min(first, s.days[1].day)
    last = math.max(last, s.days[#s.days].day)
  end
  if #list == 0 then base, first, last = 0, 0, 0 end
  local names = {}
  for name in pairs(suffixSet) do names[#names + 1] = name end
  table.sort(names)
  local at = {}
  for i, name in ipairs(names) do at[name] = i - 1 end

  local recs = {}
  for _, s in ipairs(list) do
    local id, class, sub = parseKey(s.key)
    if class == 2 then sub = at[sub] end
    if sub >= 65536 then error("community_encode: item level or suffix too large in " .. s.key, 2) end
    if id >= 2 ^ 30 then error("community_encode: item id too large in " .. s.key, 2) end
    recs[#recs + 1] = { num = id * 262144 + class * 65536 + sub, s = s }
  end
  table.sort(recs, function(a, b) return a.num < b.num end)
  for i = 2, #recs do
    if recs[i].num == recs[i - 1].num then error("community_encode: key twice: " .. recs[i].s.key, 2) end
  end

  local index, data, offset = {}, {}, 0
  for i, r in ipairs(recs) do
    local text = Enc.series(r.s, base)
    index[i] = Enc.fixed(r.num, 8) .. Enc.fixed(offset, 5)
    data[i] = text
    offset = offset + #text
  end
  local escaped = {}
  for i, name in ipairs(names) do escaped[i] = Enc.escape(name) end
  return {
    count = #recs, base = base, first = first, last = last,
    suffixes = table.concat(escaped, "\n"), index = table.concat(index), data = table.concat(data),
  }
end

-- ---------------------------------------------------------------------------
-- A player's own data (the `personal` part: logged-in downloads only)
-- ---------------------------------------------------------------------------
-- One market's personal data, in the shape the addon keeps it in ATG_DB, as text: records on lines, fields between tabs, every
-- field % escaped (Enc.escape), an empty field is "not there". Unknown extra fields at the end of a line are ignored by the reader.
local function num(v)
  if v == nil then return "" end
  if type(v) == "number" and v == floor(v) then return string.format("%.0f", v) end
  return tostring(v)
end
local function txt(v) return v == nil and "" or Enc.escape(tostring(v)) end

local function sortedKeys(t)
  local keys = {}
  for k in pairs(t or {}) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b)
    if type(a) == type(b) then return a < b end
    return type(a) < type(b)
  end)
  return keys
end

local function counts(t)
  local out = {}
  for _, id in ipairs(sortedKeys(t)) do out[#out + 1] = num(id) .. ":" .. num(t[id]) end
  return table.concat(out, " ")
end

-- bundle = { ledger = { entries = {...} }, chars = {[key] = rec}, guilds = {[key] = rec}, warband = { items, stamp }|nil,
--            history = { watched = {[id] = {price, day, time}} }, discovery = { first = {[id] = day}, floor = day|nil },
--            alerts = {[id] = {below, above, hit}} }  -> { ledger =, chars =, holdings =, watched =, alerts =, first =, floor = }
--   ledger:   id, kind, time, itemID, itemName, qty, total, unit, fee, deposit, char, surname, realm, party, source,
--             flags ("c" confirmed, "a" approx), mailTime, mailSig, postKey
--   chars:    kind ("c" a character, "g" a guild bank, "w" the warband bank), key, name, surname, realm, class, faction, lastSeen
--   holdings: kind:key ("w" alone for the warband), place (a place of a character, a tab of a guild, "items" for the warband), stamp,
--             then "id:count id:count ..."
--   watched:  id, price, day, time        alerts: id, below, above, hit        first: "id:day id:day ..."
function Enc.personal(b)
  local out = {}
  local entries = {}
  for _, e in ipairs((b.ledger or {}).entries or {}) do entries[#entries + 1] = e end
  table.sort(entries, function(x, y)
    if x.time ~= y.time then return x.time < y.time end
    return x.id < y.id
  end)
  local lines = {}
  for _, e in ipairs(entries) do
    lines[#lines + 1] = table.concat({ num(e.id), txt(e.kind), num(e.time), num(e.itemID), txt(e.itemName), num(e.qty), num(e.total),
      num(e.unit), num(e.fee), num(e.deposit), txt(e.char), txt(e.surname), txt(e.realm), txt(e.party), txt(e.source),
      (e.confirmed and "c" or "") .. (e.approx and "a" or ""), num(e.mailTime), txt(e.mailSig), txt(e.postKey) }, "\t")
  end
  out.ledger = table.concat(lines, "\n")

  local holders, holdings = {}, {}
  for _, key in ipairs(sortedKeys(b.chars)) do
    local r = b.chars[key]
    holders[#holders + 1] = table.concat({ "c", txt(key), txt(r.name), txt(r.surname), txt(r.realm), txt(r.class), txt(r.faction), num(r.lastSeen) }, "\t")
    for _, place in ipairs(sortedKeys(r.loc)) do
      holdings[#holdings + 1] = table.concat({ "c:" .. txt(key), txt(place), num((r.stamps or {})[place]), counts(r.loc[place]) }, "\t")
    end
  end
  for _, key in ipairs(sortedKeys(b.guilds)) do
    local r = b.guilds[key]
    holders[#holders + 1] = table.concat({ "g", txt(key), txt(r.name) }, "\t")
    for _, tab in ipairs(sortedKeys(r.tabs)) do
      holdings[#holdings + 1] = table.concat({ "g:" .. txt(key), txt(tab), num((r.stamps or {})[tab]), counts(r.tabs[tab]) }, "\t")
    end
  end
  if b.warband then
    holders[#holders + 1] = "w"
    holdings[#holdings + 1] = table.concat({ "w", "items", num(b.warband.stamp), counts(b.warband.items) }, "\t")
  end
  out.chars, out.holdings = table.concat(holders, "\n"), table.concat(holdings, "\n")

  local watched = {}
  for _, id in ipairs(sortedKeys((b.history or {}).watched)) do
    local w = b.history.watched[id]
    w = type(w) == "table" and w or {}
    watched[#watched + 1] = table.concat({ num(id), num(w.price), num(w.day), num(w.time) }, "\t")
  end
  out.watched = table.concat(watched, "\n")
  local alerts = {}
  for _, id in ipairs(sortedKeys(b.alerts)) do
    local a = b.alerts[id]
    alerts[#alerts + 1] = table.concat({ num(id), num(a.below), num(a.above), txt(a.hit) }, "\t")
  end
  out.alerts = table.concat(alerts, "\n")
  local first = {}
  for _, id in ipairs(sortedKeys((b.discovery or {}).first)) do first[#first + 1] = num(id) .. ":" .. num(b.discovery.first[id]) end
  out.first = table.concat(first, " ")
  out.floor = (b.discovery or {}).floor               -- a number, not text
  return out
end

-- ---------------------------------------------------------------------------
-- The file
-- ---------------------------------------------------------------------------
-- A long string that cannot be ended by its own text: the digits and the escaped names hold no ']'.
local function long(s)
  if s:find("]", 1, true) then error("community_encode: a long string holds ']'", 2) end
  return "[=[" .. s .. "]=]"
end
Enc.long = long

-- spec = { generated = unix seconds, today = day|nil, markets = { [name] = market block from Enc.market },
--          personal = { [name] = { ledger = text, ... } } | nil } -> the Lua source of the file.
function Enc.file(spec)
  local out = { "local _, A = ...", "A.CommunityData = {", "  format = 1,", "  generated = " .. string.format("%.0f", spec.generated or 0) .. "," }
  if spec.today then out[#out + 1] = "  today = " .. spec.today .. "," end
  out[#out + 1] = "  markets = {"
  local names = {}
  for name in pairs(spec.markets or {}) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    local m = spec.markets[name]
    out[#out + 1] = string.format("    [%q] = {", name)
    out[#out + 1] = string.format("      count = %d, base = %d, first = %d, last = %d,", m.count, m.base, m.first, m.last)
    out[#out + 1] = "      suffixes = " .. long(m.suffixes) .. ","
    out[#out + 1] = "      index = " .. long(m.index) .. ","
    out[#out + 1] = "      data = " .. long(m.data) .. ","
    out[#out + 1] = "    },"
  end
  out[#out + 1] = "  },"
  if spec.personal then
    out[#out + 1] = "  personal = {"
    local pnames = {}
    for name in pairs(spec.personal) do pnames[#pnames + 1] = name end
    table.sort(pnames)
    for _, name in ipairs(pnames) do
      out[#out + 1] = string.format("    [%q] = {", name)
      local p = spec.personal[name]
      local fields = {}
      for field in pairs(p) do fields[#fields + 1] = field end
      table.sort(fields)
      for _, field in ipairs(fields) do
        local v = p[field]
        out[#out + 1] = "      " .. field .. " = " .. (type(v) == "string" and long(v) or tostring(v)) .. ","
      end
      out[#out + 1] = "    },"
    end
    out[#out + 1] = "  },"
  end
  out[#out + 1] = "}"
  out[#out + 1] = ""
  return table.concat(out, "\n")
end

return Enc

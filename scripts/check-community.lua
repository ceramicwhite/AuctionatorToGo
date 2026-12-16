-- Conformance: runs the addon's REAL decoder (AuctionatorToGo/Data/Community.lua and Tracker/CommunityMerge.lua) over community price files
-- that the price site generated, and checks what comes out against a sidecar of expected values the site wrote from its own database.
-- If the two ever disagree about a byte of the format, this is where it shows.
--
--   lua scripts/check-community.lua <directory | file.lua ...>
--
-- For `name.lua` it reads `name.json` beside it (the sidecar; docs/community-file.md, "Conformance" says what is in it) and exits 1 if
-- anything differs. Plain Lua 5.1 or newer, no libraries.
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "scripts"
local root = here .. "/.."

-- ---------------------------------------------------------------------------
-- A small JSON reader (the sidecar is JSON.stringify's output)
-- ---------------------------------------------------------------------------
local json = { null = setmetatable({}, { __tostring = function() return "null" end }) }

local function utf8char(cp)
  if cp < 0x80 then return string.char(cp) end
  if cp < 0x800 then return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64) end
  if cp < 0x10000 then return string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64) end
  return string.char(0xF0 + math.floor(cp / 262144), 0x80 + math.floor(cp / 4096) % 64, 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
end

local ESC = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

local function skip(s, i) return s:find("[^ \t\r\n]", i) or #s + 1 end

local value
local function str(s, i)
  local out, j = {}, i + 1
  while true do
    local c = s:sub(j, j)
    if c == "" then error("sidecar: unterminated string") end
    if c == '"' then return table.concat(out), j + 1 end
    if c == "\\" then
      local e = s:sub(j + 1, j + 1)
      if e == "u" then
        local cp = tonumber(s:sub(j + 2, j + 5), 16)
        j = j + 6
        if cp >= 0xD800 and cp < 0xDC00 and s:sub(j, j + 1) == "\\u" then
          local low = tonumber(s:sub(j + 2, j + 5), 16)
          cp = 0x10000 + (cp - 0xD800) * 1024 + (low - 0xDC00)
          j = j + 6
        end
        out[#out + 1] = utf8char(cp)
      else
        out[#out + 1] = assert(ESC[e], "sidecar: bad escape \\" .. e)
        j = j + 2
      end
    else
      out[#out + 1] = c
      j = j + 1
    end
  end
end

function value(s, i)
  i = skip(s, i)
  local c = s:sub(i, i)
  if c == "{" then
    local t = {}
    i = skip(s, i + 1)
    if s:sub(i, i) == "}" then return t, i + 1 end
    while true do
      i = skip(s, i)
      local k
      k, i = str(s, i)
      i = skip(s, i)
      assert(s:sub(i, i) == ":", "sidecar: expected ':'")
      t[k], i = value(s, i + 1)
      i = skip(s, i)
      local d = s:sub(i, i)
      i = i + 1
      if d == "}" then return t, i end
      assert(d == ",", "sidecar: expected ',' or '}'")
    end
  elseif c == "[" then
    local t, n = {}, 0
    i = skip(s, i + 1)
    if s:sub(i, i) == "]" then return t, i + 1 end
    while true do
      local v
      v, i = value(s, i)
      n = n + 1
      t[n] = v
      i = skip(s, i)
      local d = s:sub(i, i)
      i = i + 1
      if d == "]" then return t, i end
      assert(d == ",", "sidecar: expected ',' or ']'")
    end
  elseif c == '"' then
    return str(s, i)
  elseif s:sub(i, i + 3) == "true" then return true, i + 4
  elseif s:sub(i, i + 4) == "false" then return false, i + 5
  elseif s:sub(i, i + 3) == "null" then return json.null, i + 4
  end
  local num = s:match("^-?%d+%.?%d*[eE]?[+-]?%d*", i)
  assert(num and num ~= "", "sidecar: cannot read a value at " .. i)
  return tonumber(num), i + #num
end

function json.decode(text)
  local v, i = value(text, 1)
  assert(skip(text, i) > #text, "sidecar: text after the value")
  return v
end

-- ---------------------------------------------------------------------------
-- The addon's real code
-- ---------------------------------------------------------------------------
local function loadAddon()
  local A = { env = {} }
  for _, rel in ipairs({ "Data/Community.lua", "Tracker/CommunityMerge.lua" }) do
    local f = assert(loadfile(root .. "/AuctionatorToGo/" .. rel))
    f("AuctionatorToGo", A)
  end
  return A
end

local function readFile(path)
  local f, err = io.open(path, "rb")
  if not f then return nil, err end
  local text = f:read("*a")
  f:close()
  return text
end

-- ---------------------------------------------------------------------------
-- Canonical form of the personal part: what the sidecar holds, sorted so that two writers agree
-- ---------------------------------------------------------------------------
local function sortedKeys(t, less)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys, less)
  return keys
end

local function items(counts)
  local out = {}
  for _, id in ipairs(sortedKeys(counts)) do out[#out + 1] = { id, counts[id] } end
  return out
end

local function places(map, stamps)
  local out = {}
  for _, place in ipairs(sortedKeys(map, function(a, b) return tostring(a) < tostring(b) end)) do
    out[#out + 1] = { place = tostring(place), stamp = stamps[place], items = items(map[place]) }
  end
  return out
end

local ENTRY_FIELDS = { "id", "kind", "time", "itemID", "itemName", "qty", "total", "unit", "fee", "deposit", "char", "surname", "realm",
  "party", "source", "confirmed", "approx", "mailTime", "mailSig", "postKey" }

local function canonical(p)
  local out = { ledger = {}, chars = {}, guilds = {}, watched = {}, alerts = {}, first = {}, floor = p.discovery.floor }
  local entries = {}
  for _, e in ipairs(p.ledger.entries) do entries[#entries + 1] = e end
  table.sort(entries, function(a, b)
    if a.id ~= b.id then return a.id < b.id end
    if (a.char or "") ~= (b.char or "") then return (a.char or "") < (b.char or "") end
    return (a.surname or "") < (b.surname or "")
  end)
  for _, e in ipairs(entries) do
    local row = {}
    for _, f in ipairs(ENTRY_FIELDS) do row[f] = e[f] end
    out.ledger[#out.ledger + 1] = row
  end
  for _, key in ipairs(sortedKeys(p.chars)) do
    local c = p.chars[key]
    out.chars[#out.chars + 1] = { key = key, name = c.name, surname = c.surname, realm = c.realm, class = c.class, faction = c.faction,
      lastSeen = c.lastSeen, places = places(c.loc, c.stamps) }
  end
  for _, key in ipairs(sortedKeys(p.guilds)) do
    local g = p.guilds[key]
    out.guilds[#out.guilds + 1] = { key = key, name = g.name, places = places(g.tabs, g.stamps) }
  end
  if p.warband then out.warband = { stamp = p.warband.stamp, items = items(p.warband.items) } end
  for _, id in ipairs(sortedKeys(p.history.watched)) do
    local w = p.history.watched[id]
    out.watched[#out.watched + 1] = { id, w.price, w.day, w.time }
  end
  for _, id in ipairs(sortedKeys(p.alerts)) do
    local a = p.alerts[id]
    out.alerts[#out.alerts + 1] = { id, a.below, a.above, a.hit }
  end
  for _, id in ipairs(sortedKeys(p.discovery.first)) do out.first[#out.first + 1] = { id, p.discovery.first[id] } end
  return out
end

-- ---------------------------------------------------------------------------
-- Comparing
-- ---------------------------------------------------------------------------
-- `want` comes from the sidecar (null = nothing there), `got` from the decoder. Arrays are compared place by place; an array row may be
-- shorter than the other (trailing nulls), and an object's missing key is the same as null.
local function same(want, got, path, problems)
  if want == json.null then want = nil end
  if type(want) ~= type(got) then
    problems[#problems + 1] = path .. ": expected " .. tostring(want) .. ", got " .. tostring(got)
  elseif type(want) ~= "table" then
    if want ~= got then problems[#problems + 1] = path .. ": expected " .. tostring(want) .. ", got " .. tostring(got) end
  else
    local keys = {}
    for k in pairs(want) do keys[k] = true end
    for k in pairs(got) do keys[k] = true end
    for _, k in ipairs(sortedKeys(keys, function(a, b) return tostring(a) < tostring(b) end)) do
      same(want[k], got[k], path .. "." .. tostring(k), problems)
    end
  end
end

local function seriesRows(series)
  local days = {}
  for i, d in ipairs(series.days) do days[i] = { d.day, d.low, d.high, d.qty } end
  return days
end

-- Returns a list of problems (empty when the file and its sidecar agree).
local function check(luaPath, jsonPath)
  local problems = {}
  local function problem(msg) problems[#problems + 1] = msg end
  local sidecarText, err = readFile(jsonPath)
  if not sidecarText then return { "cannot read the sidecar: " .. tostring(err) } end
  local okJson, expected = pcall(json.decode, sidecarText)
  if not okJson then return { tostring(expected) } end

  local A = loadAddon()
  local chunk, loadErr = loadfile(luaPath)
  if not chunk then return { "the file does not load: " .. tostring(loadErr) } end
  local okRun, runErr = pcall(chunk, "AuctionatorToGo", A)
  if not okRun then return { "the file does not run: " .. tostring(runErr) } end
  local data = A.CommunityData
  if type(data) ~= "table" then return { "the file did not set A.CommunityData" } end

  same(expected.format, data.format, "format", problems)
  same(expected.generated, data.generated, "generated", problems)
  if expected.format ~= 1 then return problems end

  local C = A.Community
  for name, want in pairs(expected.markets or {}) do
    local block = data.markets and data.markets[name]
    if not block then
      problem("markets." .. name .. ": not in the file")
    else
      same(want.count, block.count, "markets." .. name .. ".count", problems)
      local keys = C.KeysIn(block)
      same(want.count, #keys, "markets." .. name .. " keys the index lists", problems)
      for key, s in pairs(want.series or {}) do
        local got = C.SeriesIn(block, key)
        if not got then
          problem("markets." .. name .. ".series[" .. key .. "]: not found")
        else
          same(s.last, got.last, "markets." .. name .. "." .. key .. ".last", problems)
          same(s.lastDay, got.lastDay, "markets." .. name .. "." .. key .. ".lastDay", problems)
          same(s.days, seriesRows(got), "markets." .. name .. "." .. key .. ".days", problems)
        end
      end
      for _, key in ipairs(want.absent or {}) do
        if C.SeriesIn(block, key) then problem("markets." .. name .. ".series[" .. key .. "]: found, but it should not be there") end
      end
    end
  end
  for name, want in pairs(expected.personal or {}) do
    local block = data.personal and data.personal[name]
    if not block then
      problem("personal." .. name .. ": not in the file")
    else
      local parsed = A.CommunityMerge.Parse(block)
      same(0, parsed.skipped, "personal." .. name .. " lines it could not read", problems)
      same(want, canonical(parsed), "personal." .. name, problems)
    end
  end
  return problems
end

-- ---------------------------------------------------------------------------
-- Command line
-- ---------------------------------------------------------------------------
local M = { check = check, canonical = canonical, json = json }

local function main(args)
  local files = {}
  for _, a in ipairs(args) do
    if a:match("%.lua$") then
      files[#files + 1] = a
    else
      local p = io.popen('ls "' .. a .. '"/*.lua 2>/dev/null')
      for path in p:lines() do files[#files + 1] = path end
      p:close()
    end
  end
  if #files == 0 then
    io.stderr:write("usage: lua scripts/check-community.lua <directory | file.lua ...>\n")
    return 2
  end
  local failed = 0
  for _, path in ipairs(files) do
    local sidecar = path:gsub("%.lua$", ".json")
    local problems = check(path, sidecar)
    if #problems == 0 then
      print("ok    " .. path)
    else
      failed = failed + 1
      print("FAIL  " .. path)
      for i, msg in ipairs(problems) do
        if i > 20 then print("      ... and " .. (#problems - 20) .. " more") break end
        print("      " .. msg)
      end
    end
  end
  print(string.format("%d file(s), %d failed", #files, failed))
  return failed == 0 and 0 or 1
end

if arg and arg[0] and arg[0]:find("check%-community") then os.exit(main(arg)) end
return M

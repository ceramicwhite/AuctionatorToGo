local H = require("harness")
local test = H.test

-- scripts/check-community.lua runs the addon's real decoder over a community price file and compares it with a sidecar of expected
-- values (docs/community-file.md, "Conformance"). The price site writes both from its database; here the pair is the one the reference
-- encoder makes (scripts/make-community-fixture.lua), so the checker itself is tested: it must pass what is right and name what is not.

local Check = dofile(H.root .. "/scripts/check-community.lua")
local DIR = H.root .. "/tests/fixtures/community"

local function read(path)
  local f = assert(io.open(path, "rb"))
  local text = f:read("*a")
  f:close()
  return text
end

local function write(path, text)
  local f = assert(io.open(path, "wb"))
  f:write(text)
  f:close()
end

-- The example pair with `fn` applied to the text of one file: returns the checker's problems.
local function problemsAfter(which, fn)
  local lua, json = DIR .. "/example.lua", DIR .. "/example.json"
  local scratch = os.tmpname()
  local copyLua, copyJson = scratch .. ".lua", scratch .. ".json"
  write(copyLua, which == "lua" and fn(read(lua)) or read(lua))
  write(copyJson, which == "json" and fn(read(json)) or read(json))
  local problems = Check.check(copyLua, copyJson)
  os.remove(scratch); os.remove(copyLua); os.remove(copyJson)
  return problems
end

local function swap(from, to)
  return function(text)
    local at = text:find(from, 1, true)
    assert(at, "the example no longer holds: " .. from)
    return text:sub(1, at - 1) .. to .. text:sub(at + #from)
  end
end

local function mentions(problems, needle)
  for _, p in ipairs(problems) do
    if p:find(needle, 1, true) then return true end
  end
  return false
end

test("the example file and its sidecar agree, prices and the player's own data both", function()
  H.eq(Check.check(DIR .. "/example.lua", DIR .. "/example.json"), {})
end)

test("the example on disk is exactly what the generator writes, so it cannot drift from the encoder", function()
  local scratch = os.tmpname()
  os.remove(scratch)
  local saved, say = _G.arg, _G.print
  _G.arg, _G.print = { [0] = H.root .. "/scripts/make-community-fixture.lua", scratch }, function() end
  local ok, err = pcall(dofile, H.root .. "/scripts/make-community-fixture.lua")
  _G.arg, _G.print = saved, say
  H.truthy(ok, tostring(err))
  H.eq(read(scratch .. "/example.lua"), read(DIR .. "/example.lua"))
  H.eq(read(scratch .. "/example.json"), read(DIR .. "/example.json"))
  os.execute('rm -rf "' .. scratch .. '"')
end)

test("a wrong price, a quantity of none turned into zero, or a wrong count is named", function()
  local wrongPrice = problemsAfter("json", swap("[2181, 100, 100, 5]", "[2181, 100, 100, 6]"))
  H.truthy(mentions(wrongPrice, "markets.PvP Horde.19019.days"), "the quantity of one day: " .. table.concat(wrongPrice, " | "))

  local noneVsZero = problemsAfter("json", swap("[2182, 90, 120, null]", "[2182, 90, 120, 0]"))
  H.truthy(#noneVsZero > 0, "no quantity and a quantity of zero are different")

  local count = problemsAfter("json", swap('"count": 5', '"count": 6'))
  H.truthy(mentions(count, "count"), table.concat(count, " | "))

  local lastDay = problemsAfter("json", swap('"lastDay": 2185', '"lastDay": 2184'))
  H.truthy(mentions(lastDay, "lastDay"), table.concat(lastDay, " | "))
end)

test("a series the sidecar lists that the file does not hold, or one it says is absent that is there, is named", function()
  local missing = problemsAfter("json", swap('"6948": {', '"6949": {'))
  H.truthy(mentions(missing, "[6949]: not found"), table.concat(missing, " | "))
  local present = problemsAfter("json", swap('"absent": ["19020", "gr:15001:of the Bear"],\n      "count": 5', '"absent": ["19019"],\n      "count": 5'))
  H.truthy(mentions(present, "should not be there"), table.concat(present, " | "))
end)

test("a change in the player's own data is named", function()
  local item = problemsAfter("json", swap('"itemName": "Linen Cloth"', '"itemName": "Linen Cloth!"'))
  H.truthy(mentions(item, "itemName"), table.concat(item, " | "))
  local alert = problemsAfter("json", swap("6000000", "6000001"))
  H.truthy(mentions(alert, "alerts"), table.concat(alert, " | "))
end)

test("a damaged file is reported, not run past: a cut data string fails on its series", function()
  local cut = problemsAfter("lua", swap("0f11Y11200156V12000EU", "0f11Y11200156V12000E"))
  H.truthy(#cut > 0, "the cut data string")
end)

test("the sidecar reader takes what JSON.stringify writes: escapes, surrogate pairs, exponents", function()
  local v = Check.json.decode('{"a": [1, -2.5, 3e2, true, false, null], "b": "t\\u00e9\\n\\ud83d\\ude00", "c": {}}')
  H.eq(v.a[1], 1)
  H.eq(v.a[2], -2.5)
  H.eq(v.a[3], 300)
  H.eq(v.a[4], true)
  H.eq(v.a[5], false)
  H.eq(v.a[6], Check.json.null)
  H.eq(v.b, "t\195\169\n\240\159\152\128")
  H.eq(v.c, {})
end)

local H = require("harness")
local test = H.test

-- The export for the author's website is for the author's own use. Nothing a player reads, in the game or in the pages
-- that describe the addon, mentions it, with one exception: the notice that asks a player to share their saved file with the
-- community price site, and the Options button that shows it, name the site and ask for the upload. All of that text is in
-- UI/SiteNotice.lua (Options reads its label from there), so that file is the one the first test leaves out and the second
-- test pins. Comments in the code are the developers' and are not checked.
local NEEDLES = { "website", "upload", "wowforever" }
local SITE_NOTICE = "UI/SiteNotice.lua"

local function readAll(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local data = f:read("a")
  f:close()
  return data
end

-- The source with its comments taken out and everything else kept, so that only text the game can show is left.
local function withoutComments(src)
  local out, i, n = {}, 1, #src
  while i <= n do
    local c = src:sub(i, i)
    if c == '"' or c == "'" then
      local j = i + 1
      while j <= n do
        local d = src:sub(j, j)
        if d == "\\" then j = j + 2 elseif d == c or d == "\n" then break else j = j + 1 end
      end
      out[#out + 1] = src:sub(i, j)
      i = j + 1
    elseif src:sub(i, i + 1) == "--" then
      local eq = src:match("^%-%-%[(=*)%[", i)
      if eq then
        local close = src:find("]" .. eq .. "]", i, true)
        local stop = close and (close + #eq + 2) or (n + 1)
        out[#out + 1] = (src:sub(i, stop - 1):gsub("[^\n]", ""))     -- keep the line breaks, so line numbers hold
        i = stop
      else
        i = src:find("\n", i, true) or (n + 1)
      end
    else
      out[#out + 1] = c
      i = i + 1
    end
  end
  return table.concat(out)
end

local function words(text, where, found, needles)
  needles = needles or { "website", "upload" }
  local line = 1
  for row in (text .. "\n"):gmatch("([^\n]*)\n") do
    local low = row:lower()
    local hit = false
    for _, needle in ipairs(needles) do hit = hit or low:find(needle, 1, true) ~= nil end
    if hit then
      found[#found + 1] = where .. ":" .. line .. ": " .. row:gsub("^%s+", ""):sub(1, 110)
    end
    line = line + 1
  end
end

test("no text a player can read in the game mentions the website", function()
  local found = {}
  local p = io.popen('find "' .. H.addonDir .. '" -name "*.lua" | sort')
  local files = {}
  for path in p:lines() do files[#files + 1] = path end
  p:close()
  H.truthy(#files > 30, "found the addon's files")
  for _, path in ipairs(files) do
    local rel = path:sub(#H.addonDir + 2)
    if rel ~= SITE_NOTICE then words(withoutComments(readAll(path)), rel, found, NEEDLES) end
  end
  H.eq(table.concat(found, "\n"), "", "text a player can read that names the website")
end)

test("the one place in the game that names the site is the notice, with its address", function()
  local src = withoutComments(readAll(H.addonDir .. "/" .. SITE_NOTICE))
  H.truthy(src:find("wowforever.casa", 1, true), "the notice names the site")
  H.truthy(src:lower():find("upload", 1, true), "and asks for the upload")
end)

test("the pages that describe the addon do not mention the website", function()
  local found = {}
  for _, rel in ipairs({ "README.md", "description.md", "AuctionatorToGo/README.md", "AuctionatorToGo/CHANGELOG.md" }) do
    words(readAll(H.root .. "/" .. rel), rel, found, NEEDLES)
  end
  H.eq(table.concat(found, "\n"), "", "page text that names the website")
end)

-- The release workflow writes the notes every release page starts with. "upload" is GitHub's own word there.
test("the release notes the workflow writes do not mention the website", function()
  local found = {}
  words(readAll(H.root .. "/.github/workflows/release.yml"), ".github/workflows/release.yml", found, { "website" })
  H.eq(table.concat(found, "\n"), "", "workflow text that names the website")
end)

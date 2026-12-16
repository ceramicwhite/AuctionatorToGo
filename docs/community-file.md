# The community price file: what the site writes and the addon loads

A file the price site builds from what many players' scans saw, which the player downloads and drops into the addon's folder so the addon can **show** the community's price history in the game, beside the player's own. Nothing travels back: this is the other direction from [`export-contract.md`](export-contract.md) (the addon's saved file, which the site ingests), and the two must never mix (see "Display only").

Status: **format 1**, written from the addon's side. The addon's decoder and the reference encoder are in this repository; the site's encoder has to produce the same bytes (see "Conformance"). Nothing here has been loaded by the game itself: every statement about in-game behaviour is marked *unverified* until someone has run a file in the client.

## 1. File name, place, and how it loads

| | |
|---|---|
| Name | `Community.lua` (exactly; a browser may rename a second download to `Community (1).lua`, which the game would never load) |
| Place | the addon's own folder, next to `AuctionatorToGo.toc`: `World of Warcraft\<flavor>\Interface\AddOns\AuctionatorToGo\Community.lua` |
| Loaded by | the addon's `.toc`, as a normal file (`Community.lua`, right before `Data\Community.lua` which reads it). No SavedVariables, no second addon folder, no companion app |
| Shipped as | an **empty placeholder** in the addon's zip: `A.CommunityData = { format = 1, generated = 0, markets = {} }`. The game always has a file to load; the player's download replaces it |
| After an addon update | the update puts the empty placeholder back, so the player has to download and save the file again. The addon does not tell them (it cannot know the file was replaced); the site's download page should say so |
| Needs a `/reload`? | The game reads the file at login and at `/reload`; a file saved while the game runs is picked up at the next one |

Why not a SavedVariables file: the game re-serialises those on logout (a multi-megabyte table of prices would be written back out each time, and a player would lose the file's contents to their own logout). Why not a second addon folder: that is a companion addon, ruled out. A plain file in a folder the player already has is the least that works.

*Unverified:* that an error or a very large file in one `.toc` entry does not stop later entries from loading. (The addon wraps nothing around the load itself: the file is data, with no code in it besides the assignment.)

## 2. Display only (the guarantee)

The community's prices are **other players' observations**. If they reached the addon's saved file (`ATG_DB`, which the site ingests) they would come back to the site as if this player had seen them, and the site would feed them to everyone again: a feedback loop that makes old prices look fresh forever.

- `Adapter.Keys()` and `Adapter.GetSeries(key)` are the player's **own** data (Auctionator, Zygor, the addon's own scan, and the saved file read back by `Data/Kept.lua`). Export (`Core/Export.lua`), the long-term history (`Tracker/History.lua`), the scanner, depth, sold, alerts and the scan counts read **only** these. The community file is not in `Adapter.Sources()` and does not move `Adapter.LastScan()`.
- `Adapter.DisplayKeys()` and `Adapter.DisplaySeries(key)` add the community file. Only the code that draws prices calls them: `Adapter.BuildIndex`, `Core/Controller.lua` and `UI/TabHistory.lua`.
- Other places a community price could have leaked, each closed and tested: the discovery list (it counts only the player's own days, `Stats.OwnDays`), the watch list (it saves the player's own price, `Controller.OwnPriceOf`), the item-name cache `ATG_DB.items` (it skips items only the community prices), the deal finder (it skips a price that is the community's), and `Data/Kept.lua` (it reads back only what the addon itself wrote, which by the above holds no community price).
- `Data/Community.lua` never mentions the saved data at all.

**Enforced by**, in `tests/test_community_display.lua`:

- **`no price from the community file ever reaches the saved data`**: loads a file with sentinel prices (7,700,000 and up), picks the community's items, watches them, reloads the data, takes a history snapshot, runs discovery, logs out (which writes the saved-file copy), and walks the whole of `ATG_DB` for any sentinel, as a number, a key or inside a string.
- `the saved copy read back without Auctionator holds nothing of the community's`: the way `Kept` could launder it.
- `only the code that shows prices can reach the community's: the fence around what saves them`: a source scan that fails when a module other than the three above calls `DisplayKeys`/`DisplaySeries` or reads `A.Community`, and when any saving module names the community at all.
- `the module that reads the file never touches the saved data`, `the personal part of the file and its prices are read by different code`.

The tests were checked by mutation: making `Core/Export.lua` read `DisplaySeries` makes three of them fail.

A community price shown in the window is marked as such (a summary carries `community = true`, and `communityPrice = true` when the *last price shown* is the community's); the player's own counts ("N items priced", newest and oldest scan) stay the player's.

## 3. The file

A Lua source file, no code besides one assignment, so it loads on any Lua 5.1:

```lua
local _, A = ...
A.CommunityData = {
  format = 1,                 -- number; the addon ignores a file whose format it does not know (below)
  generated = 1800000000,     -- unix seconds the file was built: the "freshness" of the data, and the key of the personal merge
  today = 2182,               -- optional: the site's current day number; this version of the addon does not use it
  markets = {
    ["PvP Horde"] = { count = 3, base = 2180, first = 2180, last = 2182, suffixes = [=[...]=], index = [=[...]=], data = [=[...]=] },
    ["PvE Alliance"] = { ... },
  },
  personal = {                -- only in a logged-in player's file
    ["PvP Horde"] = { ledger = [=[...]=], chars = [=[...]=], holdings = [=[...]=], watched = [=[...]=], alerts = [=[...]=], first = [=[...]=], floor = 2050 },
  },
}
```

- **`format`**: 1. **Unknown format or damage: ignored cleanly.** A file whose `format` is not 1, whose `markets` is not a table, or a market block that fails the sanity checks (`count`/`base` not whole numbers, `index` not `count * 13` characters, strings missing) is treated as absent: no error is raised, the window shows the player's own data as before, `/atg debug` says `Community prices: the file is format N, which this version cannot read` or `... is damaged and is not used`, and the addon counts the series it could not read (`Community.errors`, `lastError`). A **series** that fails to decode is skipped the same way and only that series. The addon never guesses at a newer format.
- **Market names** are exactly the strings the addon writes to `export.realm` and `Adapter.SettledRealm()`: `PvP Horde`, `PvP Alliance`, `PvE Horde`, `PvE Alliance`, `RP-PvP Horde`, `RP Alliance` (the faction is the auction house's faction; see [`export-contract.md`](export-contract.md), "Several markets in one file"). A market the player is not on is ignored by the price code.
- **Long strings** are written `[=[ ... ]=]` and hold only characters that cannot end one: the 64 digits below, `%XX` escapes, tabs and newlines. No other newline appears inside the digits strings. A string that begins with a newline would lose it to Lua, so none does.
- Every text field that can hold free text (item names, suffix names, parties) is `%XX`-escaped for `%`, control characters, `]` and DEL, so the long strings never contain `]` and never a carriage return.
- The whole file is read and held by the game (every market in it, even the ones the player is not on). **A download should hold the markets the player asked for**, one by default, not all six: see "Size".

## 4. Prices: one market's block

One market's prices are **three strings and four numbers**, so the game's limit on constants per file (a table constructor holds one constant per key) is spent on six markets × ten keys, not on 60,000 series.

| Key | |
|---|---|
| `count` | number of series (records in `index`) |
| `base` | day number (days since 2020-01-01) all rows are counted from: the earliest day in the block |
| `first`, `last` | earliest and latest day in the block (informational) |
| `suffixes` | the `gr:` suffix names, **sorted** by raw name, one per line, `%XX`-escaped |
| `index` | `count` records of exactly 13 characters each |
| `data` | the series, one after the other |

**Digits.** 64 symbols: `0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_` (value 0 to 63, in that order).

- *Fixed-width number*: big-endian base 64 (`003Gpw00` is 3·64⁵ + 42·64⁴ + 25·64³ + 32·64²).
- *Varint*: little-endian groups of 5 bits, one symbol each. A symbol 0 to 31 **ends** the number (it is its last group); a symbol 32 to 63 means its low 5 bits (value − 32) are a group and **more follows**. At most 11 symbols.
- *zigzag(n)*: 0, −1, 1, −2, 2, … ↦ 0, 1, 2, 3, 4, … (`n ≥ 0 → 2n`; `n < 0 → −2n − 1`).

**Keys.** The three kinds of key the addon uses are the same strings Auctionator and the saved file use: a plain item id `19019`, an item of a level `g:19019:60` (`g:<id>:<item level>`), and a suffix variant `gr:15001:of the Eagle` (`gr:<id>:<suffix name>`). Each is filed under a **key number**:

`id × 262144 + class × 65536 + sub`, with `class` 0 (plain, `sub` 0), 1 (`g:`, `sub` = item level, 0 to 65535), 2 (`gr:`, `sub` = the suffix's position, from 0, in `suffixes`). Item ids must be **canonical** (no leading zeros) and below 2³⁰. A key that is written any other way (`019019`, a negative level) is not in the file for the addon's purposes.

**Index.** Record *i* (0-based) is `key number` (8 digits) + `offset` (5 digits): where series *i* starts in `data`. Records are sorted by key number ascending, one per series, no gaps; the addon binary-searches them. A series ends where the next record's offset begins (the last, at the end of `data`). The addon decodes **a series only when it is asked for**; listing every key (the item list) reads the index alone.

**Series span in `data`.** In order, varints:

1. `first − base`: the day of the first row.
2. `lastCode`: **0** if the series has no last price, else `1 + zigzag(last − low of the last row)`.
3. if `lastCode ≠ 0`: `zigzag(day of the last row − lastDay)`: the day that last price was seen (0 when it is the last row's day).
4. one **row** per day, ascending, until the span ends:
   - `(gap − 1) × 2 + h`, where `gap` is days since the previous row (the first row has no gap: its value is `h` alone) and `h` is 1 when the day's high is above its low, else 0;
   - `zigzag(low − previous row's low)` (the previous low starts at 0);
   - `high − low`, **only when `h` is 1**;
   - `zigzag(qtyCode − previous qtyCode)`, where `qtyCode` is **0 for "no quantity" and `qty + 1` otherwise** (so a quantity of 0 and no quantity stay different; the previous code starts at 0).

A series has at least one row. `high ≥ low ≥ 0`. Days are ascending and distinct.

The addon shows the player a price per day (the day's low is the price, as in Auctionator's history), the day's high, and the quantity; `last` is the price "now" and `lastDay` is when it was seen.

### The worked example, character by character

This is the block the addon's test `the worked example in the contract decodes to the values the contract gives` loads (`tests/test_community.lua`, `TINY`). Anyone can decode it by hand:

```lua
{ count = 3, base = 2180, first = 2180, last = 2182,
  suffixes = [=[of the Eagle]=],
  index = [=[003Gpw0000000004Fb0000000d004Fbg0Y0000o]=],
  data  = [=[000EU183A3O101b00E6c1jub2100wEIZ92]=] }
```

`index` is 39 characters: three records of 13.

| record | key digits | key number | key | offset digits | offset |
|---|---|---|---|---|---|
| `003Gpw0000000` | `003Gpw00` | 3,932,553,216 = 15001 × 262144 + 2 × 65536 + 0 | `gr:15001:of the Eagle` (suffix position 0) | `00000` | 0 |
| `004Fb0000000d` | `004Fb000` | 4,985,716,736 = 19019 × 262144 | `19019` | `0000d` | 13 |
| `004Fbg0Y0000o` | `004Fbg0Y` | 4,985,782,332 = 19019 × 262144 + 1 × 65536 + 60 | `g:19019:60` | `0000o` | 24 |

(Sorted by key number, so the `gr:` of the smaller id 15001 comes first.) `data` is 34 characters, cut at offsets 13 and 24:

**`000EU183A3O10`** (`gr:15001:of the Eagle`; no last price)

| symbols | meaning |
|---|---|
| `0` | first day = base + 0 = **2180** |
| `0` | lastCode 0: no last price (lastDay is the last row's day, 2182) |
| row 1: `0` | gap code 0: first row, high = low |
| `EU1` | `E` = 40 ≥ 32 so more follows (8), `U` = 56 (24 × 32 = 768, more follows), `1` ends (1 × 1024): 8 + 768 + 1024 = 1800; unzigzag 900 → **low 900**, high 900 |
| `8` | qtyCode change zigzag 8 → +4 → qtyCode 4 → **qty 3** |
| row 2: `3` | 3 = (gap − 1) × 2 + 1 → gap 2, high above low → day **2182** |
| `A3` | `A` = 36 → 4, then `3` × 32 = 96: 100 → +50 → **low 950** |
| `O1` | `O` = 50 → 18, `1` × 32 → 50 → high = low + 50 = **1000** |
| `0` | qtyCode unchanged: **qty 3** |

**`1b00E6c1jub`** (`19019`)

| symbols | meaning |
|---|---|
| `1` | first day = 2180 + 1 = **2181** |
| `b` | lastCode 11 → last = (last row's low) + unzigzag(10) = low + 5 |
| `0` | last seen on the last row's day |
| row 1: `0` | high = low |
| `E6` | 8 + 6 × 32 = 200 → +100 → **low 100** |
| `c` | 12 → +6 → qtyCode 6 → **qty 5** |
| row 2: `1` | gap 1 (next day), high above low → **2182** |
| `j` | 19 → −10 → **low 90** |
| `u` | **high** = 90 + 30 = 120 |
| `b` | 11 → −6 → qtyCode 0 → **no quantity** (not 0) |

So the last price is 90 + 5 = **95** (lastDay 2182).

**`2100wEIZ92`** (`g:19019:60`)

| symbols | meaning |
|---|---|
| `2` | first day **2182** |
| `1` | lastCode 1 → last = low + unzigzag(0) = low |
| `0` | last seen on the last row's day |
| row: `0` | high = low |
| `wEIZ9` | `w` = 32 (0, more), `E` (8 × 32 = 256), `I` (12 × 1024 = 12288), `Z` (29 × 32768 = 950272), `9` ends (9 × 1048576): 10,400,000 → +5,200,000 → **low = high = 5,200,000** |
| `2` | 2 → +1 → qtyCode 1 → **qty 0** |

A larger example, with every kind of series the format allows (a last price on a later day than the last row, a quantity going 0 → none → 0, a price over 2³², a suffix with `%`, `]` and a newline in it), is `tests/fixtures/community/example.lua` with its sidecar (section 8).

## 5. The player's own data (the `personal` part)

Present only in a **logged-in** player's file; a guest file has `personal = nil` or `{}`. It is **text**, per market: seven keys, all optional. Records are on lines (`\n`), fields on tabs (`\t`), **every field `%XX`-escaped** (so a tab or newline in a name cannot break a record); an **empty field means absent** (the addon cannot tell `""` from nothing, and does not need to); **extra fields at the end of a line are ignored** (so a later format 1 file may add fields). A line the addon cannot read is skipped and counted (`/atg debug` says how many); the rest is used.

| Key | One line | Fields (tab-separated, in order) |
|---|---|---|
| `ledger` | a sale, purchase, posting, expiry or cancellation | `id`, `kind`, `time`, `itemID`, `itemName`, `qty`, `total`, `unit`, `fee`, `deposit`, `char`, `surname`, `realm`, `party`, `source`, `flags`, `mailTime`, `mailSig`, `postKey` |
| `chars` | a holder | `c`, `key`, `name`, `surname`, `realm`, `class`, `faction`, `lastSeen` (a character); `g`, `key`, `name` (a guild bank); `w` (the warband bank) |
| `holdings` | one place of a holder | `c:<key>` or `g:<key>` or `w`, `place`, `stamp`, `id:count id:count ...` |
| `watched` | a watched item | `id`, `price`, `day`, `time` |
| `alerts` | a price alert | `id`, `below`, `above`, `hit` (`below` or `above` or empty) |
| `first` | *(one string, not lines)* | `id:day id:day ...`: the day each item was first seen |
| `floor` | *(a number, not a string)* | the earliest day the player's first-seen list is complete from |

- **`ledger`**: required: `id` (a whole number ≥ 1, **the addon's own entry number**), `kind` (`sold`, `bought`, `posted`, `expired` or `cancelled`) and `time` (unix seconds). `flags` is `c` (confirmed), `a` (approximate) or both, or empty. `mailTime`, `mailSig`, `postKey` are the addon's own bookkeeping that stops one sale being recorded twice (a mail seen again, an auction posted again); they are not shown to the player.
- **`chars`** and **`holdings`**: a character's places are `bags`, `bank`, `mail` and any other the addon records (free text, so the reader accepts any); a guild bank's places are tab numbers; the warband's single place is `items`. A place with **no items** is a line with an empty last field (it says "looked at, empty", which is not the same as "never looked").
- **`alerts`**: `below` and `above` whole copper prices, at least one, `below < above` when both.

### Merging it (never replacing)

The personal part is **merged into** the addon's own saved data, never put in place of it, and settings and window state are never touched.

1. **When.** From `Core/Main.lua`'s `OnDataReloaded`, right after `Market.Sync()`, i.e. at login and after any data reload, only once the market this character is on has a settled name (`Adapter.SettledRealm()` is set and `ATG_DB.market` matches it). Until then it returns "waiting" and tries again at the next read, so the file is **not used up** by a premature look. At most three failed attempts per session, then "failed" (and `/atg debug` says why).
2. **"Already merged".** `ATG_DB.community.merged` holds the file's `generated` of the last merge that **succeeded**. A file whose `generated` is not newer than it is skipped ("current"). It is written only after a merge completes, so a failed one is retried. A newer download (a bigger `generated`) merges again, which is safe because every rule below is idempotent.
3. **Ledger.** The union of entries by key `id|char|surname`, checked against the current market's store, every other market's store (`ATG_DB.others`) and the entries waiting for a character (`ATG_DB.unplaced`), so nothing already present is added a second time. **A local entry is never changed** (the file's copy of an entry the player has is dropped even if it differs). New entries go to the market they are named for (the current market's top-level store, or `others[market]`). `ledger.seq`, which is the account's, becomes `max(seq, highest id in the file)` so a new sale never takes an id the file used. Entries are kept sorted by (time, id).
4. **Characters.** Per place, the **newer stamp wins**; places only one side has are kept; `lastSeen` is the larger; `name`, `surname`, `realm`, `class`, `faction` are filled in only where the local record lacks them. **Guild banks**: the same, per tab. **Warband**: the file's replaces the local only when it is newer (or the local has none).
5. **Watch list**: a union; the player's own entry wins. **First-seen days** (`discovery.first`): the earlier day wins; `floor` takes the smaller. **Alerts**: a union into the market's alert table (`<Horde|Alliance> - <market>`), the player's own winning; skipped for a market name that does not end in `Horde` or `Alliance`.
6. **Never touched**: settings, UI and window state, `items`, `depth`, `export`, recents, `sold`, Zygor and scan stores, `siteNoticeSeen`, `minimap`, `history.viewed`.
7. It says one line in chat when it added something (`Added from the community price file: 3 sales and purchases, 1 character, ...`), and nothing when it added nothing.

A file belongs to one site account. Copying it to another player mixes their histories in (the merge cannot tell); the addon cannot guard against that. `Ledger.Reset` followed by a download restores the entries the file has.

Tested in `tests/test_community_personal.lua` (14 tests: the round trip including every escape, additive merge and the `seq` bump, idempotency and the `merged` gate, the per-place newer rule, guilds and warband, the other tables, other markets, no cross-market duplicates, waiting for the market, nothing else touched, damaged lines, no personal part, the one chat line). *Only against the stand-ins; no game has run it.*

## 6. What the site must give, and what to leave out

For a **lossless** personal merge the site must round-trip these, exactly:

- the ledger entry's **`id`**, the addon's own integer entry number. The site's `entry_key` is built from id + character + surname; it has to be reversible, or the `id` stored beside it. Without the true id a re-merged entry gets a new number and the addon cannot tell it is the one it already has.
- `surname` (a Forever character is first name + surname; the pair is the identity), `realm` where there is one, and the `confirmed` / `approx` flags.
- `mailTime`, `mailSig`, `postKey`. Without them an old entry the player later re-merges could be recorded a second time from a mail still in the mailbox (bounded by the mail's 30-day life; the addon's own entry-matching still catches most of it).
- characters, guild banks and the warband bank, **with the stamp of every place** (and places that are empty: `holding_locations` rows with no items), and the `lastSeen` of each character.
- watch list prices, alerts (including `hit`), the first-seen days and the floor.

**Leave out**: all personal data in a **guest** file; any **price** inside the personal part (the personal part carries no market prices: a price there would bypass the display-only rule); anything the addon does not list above (extra tables are fine to add at the end of a line or as a new key; a **new key** in a block is ignored by this addon, a new line type is not).

Also for the site: **canonical item keys** (no leading zeros; ids below 2³⁰; `g:` levels below 65536); suffix names escaped; **market names exactly as in section 3**; days counted from 2020-01-01; `qty` of NULL kept distinct from 0 (the `qtyCode`). Series may not be empty, and `high < low` is invalid (the encoder refuses it; clamp or drop it before encoding).

## 7. Size and the game's limits

The limits the game puts on a file are on **constants** and on **memory**; neither is a byte limit that was found. The format spends constants only on six markets × ten keys (and, with the personal part, seven more per market). The prices are strings.

| Block | Size |
|---|---|
| index | 13 bytes per series: 60,511 series (PvP Horde) = 0.79 MB |
| data | about 6 bytes per row (the site's measurement: ~36.5 bits per row); 1.0 M rows (41 days) is about 6 MB |
| PvP Horde, 41 days, all variants | about 6.8 MB |
| PvP Horde, 14 days, all variants | about 3.9 MB (the site's own estimate) |

Recommendations, which are the product owner's to decide:

- **One market per download by default** (the player picks their market on the download page); all six in one file is valid but the game holds all six in memory. A file with six markets of this size would be 15 to 25 MB.
- **Two depths**: "recent" (14 days, all variants, about 4 MB per big market) and "full" (everything the site has), with the recent one as the default until the in-game numbers below say otherwise.
- Put the market with the most series first? It makes no difference to the addon; the order of `markets` is not significant.

### Spike results (plain Lua, **not the game**)

The game cannot be run from here, so the spike is two **synthetic** files read in plain Lua on a Mac (Lua 5.5.1 and LuaJIT 2.1; the game uses Lua 5.1), made by `scripts/make-community-file.lua`. The prices are random walks shaped like the site's measurements; 4.6 bytes per row came out, below the site's 6 for real data, so **the byte counts are not evidence about real data**, only the *shape* of the cost is.

| Target | File | Series | Parse | List every key | Decode one series | Decode every series |
|---|---|---|---|---|---|---|
| ~4 MB (14 days) | 3.13 MB | 40,926 | 14 ms | 29 ms | 18.8 µs | 0.78 s |
| ~10 MB (14 days) | 7.81 MB (index 1.27 MB, data 6.54 MB) | 102,331 | 36 ms | 77 ms | 20 µs | 1.95 s |
| ~10 MB, LuaJIT | the same | | 20 ms | | 6.6 µs | |

Memory is about the size of the file itself (the strings stay as they are; nothing is expanded). Decoding is lazy: only the series a window asks for (a page of the list, one item's history) is decoded, so a screenful costs a fraction of a millisecond.

**Not run: 4 MB and 10 MB in the real client.** Unverified: how long the game takes to read the file, how much memory the game shows for it, whether the game imposes a limit on a file or a string this size, and what it does with a file it cannot parse. To measure it, drop a synthetic file over `Community.lua` and log in:

```sh
lua scripts/make-community-file.lua /path/to/AddOns/AuctionatorToGo/Community.lua --mb 10
```

`/atg debug` then prints `Community prices: N items for <market>, file made ..., N KB, loaded in N ms, memory up N MB (display only, never saved)` (the game's own clock and memory counter, taken when the addon's first file ran and when `Data/Community.lua` ran, so it is nearly the cost of the file). **The synthetic file must never be shipped or uploaded.**

## 8. Conformance: checking the site's encoder against the addon's decoder

`scripts/community_encode.lua` is the **reference encoder**: the oracle for the bytes. The site's own encoder (TypeScript) must produce the same bytes for the same input; `scripts/check-community.lua` is how that is checked, in the way `scripts/make-top500.lua` ties the two repositories together but in the other direction: the **site generates sample files** and the addon's **real decoder** reads them.

```sh
lua scripts/check-community.lua ../AuctionatorAlmanacWeb/tests/fixtures/community      # every *.lua beside a *.json
lua scripts/check-community.lua path/to/sample.lua                                      # one file (reads sample.json)
```

It loads `AuctionatorToGo/Data/Community.lua` and `Tracker/CommunityMerge.lua` unchanged, runs the file the way the game does (`local _, A = ...`), decodes every series and every personal line, compares with the sidecar, prints `ok` or `FAIL` and what differed (`markets.PvP Horde.19019.days.1.3: expected 5, got 6`), and exits 1 on any difference. Plain Lua 5.1 or newer, no libraries.

**The sidecar** is `name.json` beside `name.lua`, written by the site **from its database, not from its encoder's output** (otherwise an encoder bug agrees with itself):

```json
{
  "format": 1,
  "generated": 1800000000,
  "markets": {
    "PvP Horde": {
      "count": 3,
      "series": {
        "19019":      { "last": 95, "lastDay": 2182, "days": [[2181, 100, 100, 5], [2182, 90, 120, null]] },
        "g:19019:60": { "last": 5200000, "lastDay": 2182, "days": [[2182, 5200000, 5200000, 0]] },
        "gr:15001:of the Eagle": { "last": null, "lastDay": 2182, "days": [[2180, 900, 900, 3], [2182, 950, 1000, 3]] }
      },
      "absent": ["19020", "gr:15001:of the Bear"]
    }
  },
  "personal": { "PvP Horde": { "ledger": [...], "chars": [...], "guilds": [...], "warband": {...}, "watched": [...], "alerts": [...], "first": [...], "floor": 2050 } }
}
```

- `format`, `generated`: must equal the file's. If `format` is not 1 the checker stops after those two (the addon would ignore the file; that is what is being checked).
- `markets.<name>.count` must equal the block's `count` and the number of keys its index lists. `series` holds **expected** series: `days` is `[day, low, high, qty]` per row with `qty` `null` where there is none (**null is not 0**), `last` is `null` where there is no last price, `lastDay` is the day of the last price **or the last row's day where there is none**. It need not list every series (a sample of the awkward ones is enough: every kind of key, the first and last record, a series with one row, a gap of many days, a quantity going to zero and to none, a price over 2³², a suffix with `%`, `]`, a tab or a newline in it). `absent` lists keys that must **not** be found (a key that is not in the file, one with a leading zero).
- `personal.<name>` is compared against what `CommunityMerge.Parse` reads, in this canonical shape: `ledger` (objects with the 20 fields of section 5's table, by name: `id`, `kind`, `time`, `itemID`, `itemName`, `qty`, `total`, `unit`, `fee`, `deposit`, `char`, `surname`, `realm`, `party`, `source`, `confirmed`, `approx`, `mailTime`, `mailSig`, `postKey`; absent fields omitted or `null`), sorted by `id`, `char`, `surname`; `chars` (objects: `key`, `name`, `surname`, `realm`, `class`, `faction`, `lastSeen`, and `places`: `[{ "place": "bags", "stamp": 1799999880, "items": [[2589, 40], [6948, 1]] }]`) sorted by `key`, places sorted by name, items by id; `guilds` (`key`, `name`, `places` the same way, the place being the tab number as a string); `warband` (`{ "stamp": n, "items": [[id, count]] }` or omitted); `watched` `[[id, price, day, time]]`; `alerts` `[[id, below, above, hit]]`; `first` `[[id, day]]`; `floor` a number or omitted. The checker also requires that **no personal line was skipped**.

`tests/fixtures/community/example.lua` and `example.json` are a worked pair, made by `lua scripts/make-community-fixture.lua tests/fixtures/community` from the reference encoder (a test fails if they stop being what the generator writes); the site's can start from them. `tests/test_community_conformance.lua` tests the checker itself: it passes the example and names a wrong price, a quantity of none turned into zero, a wrong count, a missing or unexpectedly present key, a changed personal field and a cut data string.

## 9. Not verified

Everything about the game: that the file loads and how fast, its memory, any limit on a file or a long string in the Forever client, what the game does with a file of the wrong shape, that a `/reload` picks up a replaced file, how the window looks with community-only items (the Controller's list now includes them, so the "scan the Auction House first" prompt does not appear once a file is loaded), and the merge's chat line. All of it has only been run against the plain-Lua harness (`lua tests/run.lua`, CI's Lua 5.4) and the widget stub. The first person to run a file in the game should paste `/atg debug` into an issue: its `Community prices` and `Community file, your own data` lines are the evidence.

# The saved file: what the addon writes and the website reads

The addon and the website are two repositories with one thing in common: the player's saved file. This page is the contract between them. **The addon writes it, so the addon repository owns this page.** The website's half (what it accepts, what it does when it does not) is `docs/addon-contract.md` in the website repository (checked out beside this one as `../AuctionatorAlmanacWeb`).

If you are a session working on either repository and you are about to change anything described here, read "Changing it" first.

## What travels

A player uploads one file, as it is, from `WTF\Account\<account>\SavedVariables\AuctionatorToGo.lua`. It holds one global, `ATG_DB`, written by the game in its usual saved-variables shape. (Versions of the addon from before it was renamed wrote the same data under older globals and file names: `ALMANAC_DB` in `AuctionatorAlmanac.lua` before 2.0.0, and `AHTG_DB` in `AuctionHouseToGo.lua` from 2.0.0 to 2.4.0. The website must still accept those uploads; the addon never writes them.) **The global and the file's name changed in 2.5.0, so by "Changing it" below the website goes first: it has to accept `ATG_DB` before 2.5.0 is released.** Nothing inside the table changed. Players who updated through 2.5.0 lost nothing: that release carried their data over from the old file the first time it ran, so the first file a player uploaded from 2.5.0 held everything the last old one did. (From 2.6.0 the addon no longer does this and no longer reads the old file: a player who skips 2.5.0 starts a new `ATG_DB` with nothing in it from before.) The website never runs the Lua: it reads the file with its own table parser, so only plain data counts (strings, numbers, booleans, tables).

| Key in `ATG_DB` | What it is | Written by | Used by the website for |
|---|---|---|---|
| `export` | The prices block, below | `AuctionatorToGo/Core/Export.lua` (at logout and `/reload`) | The market: price history per item |
| `items` | Item facts the game told us, one positional row per item: name, quality, icon, class, subclass, inventory type, vendor price, minimum level, item level | `Data/Items.lua` | Names, types and levels on item pages and lists |
| `ledger.entries` | Sales, purchases, postings, expiries and cancellations | `Tracker/Ledger.lua` | The uploader's own sales and activity |
| `chars`, `guilds`, `warband` | Where the player's items are, by place, with the time each place was last seen | `Tracker/Inventory.lua` | Inventory and "where do I keep it" |
| `history.items`, `history.watched` | Auctionator To Go's own long-term daily copies of prices, and the watch list | `Tracker/History.lua` | Fills days the export no longer has; the watchlist |
| `zygor` | Auctionator To Go's own copy of the optional Zygor Guides addon's last Auction House scan: per faction and realm, one packed price list per item (the same text as `export.market`), up to 21 days. A weapon or armor is in it once, under its plain id, with its lowest price over all its versions (from 2.6.1; before that they were left out) | `Data/Zygor.lua` | Nothing: the website ignores it. Its prices reach the website through `export.market`, merged with Auctionator's. About 3 MB for 7,000 items, in the saved file on top of `export` |
| `scan` | Auctionator To Go's own copy of the prices from the full scans it makes itself (`Core/Scanner.lua`), used when Auctionator is not installed: per faction and realm, one packed price list per item (the same text as `export.market`), up to the history days the player chose (7, 14, 21 or 30), plus the time of the newest scan, a summary of it and the time a scan was last asked of the game. It exists only once the addon has scanned | `Data/ScanStore.lua` | Nothing: the website ignores it. Its prices reach the website through `export.market`, merged with Auctionator's and Zygor's, so the saved file holds them twice (about 6 MB for 10,000 items at 21 days) |
| `sold` | Auctionator To Go's own count of what left the Auction House between scans, for "Est. sold / day": per faction and realm, per plain item id (the same id as Auctionator's plain key, so a piece of gear's versions are together; never the `g:`, `gr:` or `p:` keys), one short text (`last look,listed then\|day,sold,seconds looked over;...`), a week of days | `Data/Sold.lua` | "Sells a day (estimate)" on the deal finder and on an item's page. The website keeps each uploader's days apart and reads, for each item and day, the better watched record (never the sum, since two people watching one house see the same sales); the rate is over 7 days and needs 3 hours of watching, as in the addon. A market the website has no prices for is not kept. About 1 MB for 7,500 items, in the saved file on top of `export` |
| `alerts` | The player's price alerts: per faction and realm, per item id, the price to be at or below and/or at or above (copper) and which side has gone off (`hit`) | `Data/Alerts.lua` | The uploader's own alerts, shown to them beside the market's lowest price now (the website tells nobody: the game does). A file with an `alerts` block replaces the alerts of the market its prices went into (a block with none in it clears them) and of any other market it names; a file with no block leaves them alone. A market the website has no prices for is not kept. A few bytes per alert |
| `discovery.first`, `discovery.floor` | The day each item was first seen, and the earliest day that can be trusted | `Data/Discovery.lua` | "New finds" |

**The time of the alerts (a gap, and a request).** The `alerts` block has no time of its own, so the website tells a newer file's alerts from an older one's by `export.generatedAt`. When the addon cannot build a new export (`Export.Write` answers "kept") the old block stays with its old `generatedAt` while the alerts go on changing, and the website does not take alerts from a file that is not newer than the one it has. A time in the block itself (for instance `alerts.savedAt`, set whenever an alert is set, changed, fired or cleared) would close that: the website would read it before `generatedAt`. It only adds a key, so by "Changing it" nothing needs doing on the website first. Not done yet.

Everything else in `ATG_DB` (settings, search history, UI state) is the addon's own business. It may change freely. The website ignores keys it does not know.

## The prices block, `ATG_DB.export`

```lua
ATG_DB.export = {
  format = 1,                    -- integer; see "Versions"
  generatedAt = <unix seconds>,
  addon = "1.4.0",               -- informational
  realm = "...",
  faction = "Horde" | "Alliance" | nil,
  character = "Name-Realm",
  house = nil,                   -- reserved: "faction" | "neutral"
  today = <Auctionator day>,
  lastScan = <unix seconds>,     -- the newest scan behind the prices (additive: added in addon 2.1.0)
  market = { ["19019"] = "last|day,low,high,qty;day,low,high,qty", ["g:123:200"] = "..." },
}
```

- **Price list**: one string per item, `last|day,low,high,qty;...`, days ascending. Prices are whole copper. `qty` may be empty. A day is Auctionator's day number, which counts days from 2020-01-01. One string and not nested tables is deliberate: the file is far smaller and loads fast in the game.
- **Keys** are Auctionator's: `"123"` (plain item), `"g:123:200"` (gear at item level 200), `"gr:123:suffix"` (legacy suffix gear). Any other key is rejected by the site.
- **Bounds the site enforces**: item id 1 to 99,999,999; price up to 100,000,000,000 copper; quantity up to 10,000,000; day 0 to 7305; `low <= high`; days ascending. A row outside them is dropped and counted, and never stored.
- **Market naming**: WoW: Forever has no realms to pick from, so the website groups uploads by `realm` and `faction`. `realm` is the market's name as Auctionator keeps it, which on Forever is the realm name and the faction ("PvP Horde"), and the addon writes the same string whether or not Auctionator is installed (`Adapter.Realm`).
- **Where a price comes from is not recorded.** Auctionator To Go reads Auctionator's saved prices (Auctionator is optional: with none installed the prices are those of the scan Auctionator To Go makes itself, `Data/ScanStore.lua`, which uses the same keys and the same text) and, when the optional Zygor Guides addon is installed, the Auction House scan it saves (`Data/Zygor.lua`), merged day by day with Auctionator's the way two scans on one day merge in Auctionator itself (lowest low, highest high, larger quantity). Items only Zygor has seen are written under plain keys (`"123"`). Zygor stores no item level or suffix, so a weapon or armor is taken from it only under its plain key, at its lowest price over all its versions (which is what Auctionator keeps under that key too); the keys of single versions (`g:`/`gr:`) are never written from it. All of it is the uploader's own scan, in the same `format = 1`; the website needs nothing new and cannot tell the sources apart.
- `lastScan` is when the newest scan behind `market` was made (Auctionator's, Zygor's or the addon's own, whichever was newest). The addon reads its own saved block back without Auctionator installed (`Data/Kept.lua`: a disabled addon's saved data is not loaded), so the market and its last scan survive Auctionator being disabled. The website does not need it.
- A file from before addon 1.3.0 has no `export`. The website still takes the rest of it (sales, inventory, watch list) and stores no prices.

The code is the final word on field shapes. The addon side is `AuctionatorToGo/Core/Export.lua` and the modules in the table. The website side is `src/lib/export/` (`normalize.ts`, `pack.ts`, `types.ts`) in the website repository.

## Versions

- `format` is an integer and the website **refuses any value it does not know**, with the message "This file has export format N, which this site does not understand yet." So bumping `format` makes every upload from the new addon fail until the website has been deployed with support for it. Do not bump it for a change that only adds.
- **Adding** a key or a section is not a format change: the website ignores what it does not know, and an old addon simply does not write it. Add to the addon first, release it, then teach the website to read it.
- **Never** rename, remove or change the meaning of a key the website reads without a format bump. Players keep old addon versions for months, so the website reads every addon version still in the wild. Old files keep arriving.
- Do not rely on `addon` for logic. It is recorded, and the website's README states the oldest addon whose files carry prices (1.3.0).

## Changing it

1. **Additive change** (a new field or section): change the addon, add or extend the test in `tests/test_export.lua` (or the module's own test), and regenerate the website's fixtures (below). Then the website can read the new field in its own repository, in its own session, with its own tests. Neither side waits for the other to merge.
2. **Breaking change** (`format` goes up, or a key the website reads changes meaning): the website goes first. Deploy a website that accepts both the old and the new format, confirm it is live, and only then release the addon that writes the new one. Drop the old format on the website only when nobody still uploads it. Say so in the website's contract page when you do.
3. **Tell the other repository's session.** Either send it a message (sessions on one machine can message each other by name) or open an issue labelled `cross-repo` in the repository that has to react. A message is gone when the session ends; an issue is not.
4. **Update this page and the website's `docs/addon-contract.md`** in the same piece of work.

## Regenerating the website's fixtures

The website's tests read saved files that the addon's own test harness writes, so the two cannot quietly drift apart. From this repository's root:

```sh
lua scripts/make-fixture.lua ../AuctionatorAlmanacWeb/tests/fixtures
```

It boots the real addon with a generated market, records sales, purchases, inventory and a watch list through the addon's own modules, lets it write its export block, and writes `AuctionatorToGo.lua` and `AuctionatorToGo.small.lua` (with `.meta.json` files holding the counts). The output is seeded and reproducible. Then run the website's tests (`npx vitest run tests/export tests/ingest tests/upload`). A failure there means the change was not additive.

## The Top 500 list goes the other way

The addon's Top 500 page shows the same items as the website's. The list lives in the website (`src/lib/top/data.ts`, with the notes in `src/lib/top/notes.ts`) and the addon carries a copy, `AuctionatorToGo/Data/Top500.lua`, written from it by:

```sh
lua scripts/make-top500.lua ../AuctionatorAlmanacWeb
```

The script reads only those two files and stops on any line it cannot read. When the website changes its list, run it here, run the tests, and release the addon; until then the addon shows the old list, which harms nothing. If the website changes how those files are written, change the script with it. Prices never travel this way: the addon prices the list from its own scans.

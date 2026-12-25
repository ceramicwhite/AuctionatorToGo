# Auctionator To Go

**Browse your Auction House prices anywhere in the world.** Search every item you have scanned, see its price history, and see what you sold, bought and own, without standing at the Auction House.

Works with the **Auctionator** addon, or on its own: without Auctionator, Auctionator To Go scans the Auction House itself. Made for **WoW Forever**.

![The Overview page: your Watchlist, price alerts, the biggest movers and the items priced below their average on the left, and the open item's price history on the right.](docs/screenshots/overview.png)

## What it does

Auctionator only shows its data when you are at the Auction House. Auctionator To Go opens a window **anywhere** (in a city, on a flight path, in a dungeon) where you can browse everything from your last scan as if you were standing at the counter. It also keeps the history Auctionator does not: what you sold, what you bought, and where every item you own is kept.

Auctionator To Go never changes Auctionator's data. It only reads it.

## Features

### Four pages: Overview, Search, Deal Finder and Top 500
The switch in the middle of the title bar flips between them. **Overview** is the page the window opens on: your Watchlist and the other tables across the whole window. **Search** is the item list with the Auction House's categories. **Deal Finder** is the list of items priced under what they sell for, with the profit from buying and selling again (below). **Top 500** is the list of the items that matter most on the auction house (below). On any page, clicking an item opens its details in a panel on the right, and **Close** gives the room back. Each page remembers the item you had open on it.

### A price history panel beside the Auction House
Click an item at the real Auction House (the Buy tab's list, an item you pick to sell, or one in your Auctions) and a panel opens on the right of its window with that item's price history graph, lowest price, average, 7-day change, how many are listed, your sales and purchases of it, and where you own it. The **x** at its top right closes it; clicking another item opens it again. If other addons' panels cover it, click the padlock on its left edge (or turn off *Keep it attached to the Auction House* in Options) and it becomes a window of its own: drag it anywhere, resize it from its bottom-right corner, and it comes back where you left it. Turn the panel off in Options.

The game's own Auction House opens all your bags when it opens. If you would rather it did not, Options has **Keep my bags closed when the Auction House opens** (off to start with).

![The price history panel on the right of the game's Auction House, showing the item picked on the Buy tab with its price, listings, estimated sales per day and candlestick history.](docs/screenshots/ah-panel.png)

### Top 500
The 500 items that matter most on the auction house: the gear people raid in, the recipes behind it, and the consumables and reagents everyone burns through. Each is priced from this house's scans, with its kind, price, how many are **At lowest** and **On AH**, the 7-day change, how many you own and how fresh the price is. **Every column header sorts**: click once for the natural order (dearest first for prices, most first for counts), again to reverse it. Search the list, show one kind at a time (consumables, reagents, BoE epics, BoE rares, recipes, pets), and hover an item for what it is and why it is on the list. The list ships with the addon; prices are only ever your own scans.

### Watch anything with one click
Every item in every list has a **star** left of its icon. Click it and the item is on your Watchlist (the star fills in); click again to take it off. The Watch button on an item's details does the same.

### Search like you are at the Auction House
- Search by name or item ID. Matches appear as you type.
- **It remembers your searches and completes them for you.** Press Enter in the search box, open a result, or pick one from the **v** menu inside the box, and the search is saved. The menu lists your newest twelve, **merged with the recent searches you made in Auctionator**, so a search from its Shopping tab turns up here too. Typing completes from that list (and from the terms in your Auctionator shopping lists), the way Auctionator's own search box does: the completion is highlighted, so keep typing to ignore it, Backspace to remove it, Enter to accept it, Escape to drop it. Options > *Erase search history* clears what Auctionator To Go saved; Auctionator's own list is never touched.
- The same category tree as the Auction House, with empty categories hidden.
- Filter by quality, how recently the price was seen, price range, whether the price moved, and "owned only".
- See how many are **On AH** (listed in the latest scan) and how many of those sit **At lowest** (at the lowest price). A big number at the lowest price means that price will hold; one or two means it is about to move. Auctionator does not save the count at the lowest price, so Auctionator To Go counts it while Auctionator saves each scan; until an item's first scan with Auctionator To Go it shows "—", and On AH shows Auctionator's count for the day, dimmed.
- Click any column header to sort. Right-click or shift-click an item to link it in chat.

### Details for every item
![An item's details: lowest price now, average, 7-day change, range, how many are listed, vendor price, and the candlestick price history with a row for each day below it.](docs/screenshots/candles.png)

- **History:** a candlestick graph, a candle for each day, with the quantity on offer under it. The body runs from the day before's lowest price to the day's own (green when the price rose, red when it fell, grey when it did not move) and the thin line runs from the day's lowest price to its highest. Hover for exact numbers. Your own sales, purchases and postings appear as markers. Ranges: 7 days, 21 days, 90 days, or everything. Zoom with the **+** and **-** buttons above the graph or the mouse wheel over it, and drag it to move along the days; the price scale is fitted to the days in view, so a quiet item's candles stay readable (a single odd day is cut off at the edge, marked, and still shown in full when you hover it). Click the graph to set a price alert at that price. The **Line** button above the graph (or **Price graph** in Options) shows the daily lowest price as a gold line with the day's low-to-high band instead.
- Lowest price now, average, 7-day change, price range, how many are listed and how many at the lowest price, vendor price, and an estimate of how many sell per day (counted between your scans).
- **Activity:** everything you posted, sold, bought, and had expire or be cancelled for that item, with totals and your net.
- **Owned:** every character and location (bags, bank, mail, equipped, active auctions, guild bank and warband bank), how old each snapshot is, and what the stack is worth at the lowest price.
- **Switch AH:** browse another ruleset's or faction's saved prices from any character on the same account.
- **Other AHs:** the item's lowest price on each of your other Auction Houses the last time you scanned there, so you can see where it is cheapest.
- **Watch** an item to follow it, and **Link** to put it in chat.
- **Alert** sets a price alert: be told, in chat, in a message on the screen and with a sound (each can be turned off), when a scan finds the item at or below a price you choose, at or above one, or either. An alert goes off once and is quiet until the price has crossed back. The graph draws your alerts as lines, and the Overview lists them.

![The Price alerts list: each item with its low and high alert price and its status, and the open item showing Alert on, with its alerts drawn as lines on the graph.](docs/screenshots/price-alert.png)

### An overview that does the looking for you
The Overview page shows eight tables, **Watchlist first**. **Click any heading to open that table on its own**, with a search box, filters, and every row. Every column header sorts. The page uses the whole window, so the tables show more: how many are **On AH** and **At lowest** for every item, plus the extra columns that used to need the full list. With an item open beside the page, the least important columns step aside first.

- **Watchlist:** the items you watch, and how they have moved since you added them.
- **Biggest movers (7 days):** items whose lowest price changed the most, with a Confidence score (below).
- **Below their average:** items priced well under their recent average, also with Confidence.
- **Price alerts:** the items you have an alert for, and whether each has gone off.
- **New finds:** items Auctionator saw for the first time on the last scan, rarest first. Handy for spotting new rare items as they reach the Auction House.
- **Recent activity:** your sales and purchases with how long ago they happened, and how each price compared with the latest scan: `+10%` means you sold it 10% above the current lowest price. Green means it went your way, whether you sold high or bought low.
- **Your inventory:** what you own across your characters, most valuable first.
- **Shopping lists:** your Auctionator shopping lists with current prices.

### Deal Finder
The **Deal Finder** page lists items priced under what they are worth, with the profit from buying at the lowest price and selling again. A **Flip** is resold at the usual price (the median of the daily lowest prices) after the Auction House's cut, a **Vendor** deal is sold to a vendor, and a **Rare** is an item seldom listed, found at its cheapest and 20% or more under its usual price. The columns give the profit on each, the margin, a **Confidence** score (below; a vendor deal has none, since a vendor's price does not depend on the market), how many are at that price, the total profit and how many sell a day, and the list can be filtered by kind, margin, sells a day and Confidence. After a scan, new deals worth 5 gold or more in all (and 10% or more on what is paid) are put up in a message on the screen, and a click opens the item on this page; Options turns it off.

![The Deal Finder page: items priced under what they sell for, with their price, kind, what they are worth, profit, margin, Confidence, how many are at that price and the total profit.](docs/screenshots/deal-finder.png)

### Confidence: telling real moves from noise
A price that jumped is only interesting if the jump is real. Auctionator To Go scores every mover from 0 to 100 on:

- **Depth:** how many listings the price rests on. One listing can set any price.
- **Signal:** the move compared with how much that item normally swings in a day.
- **History:** how many days of data it has to compare with.
- **Freshness:** whether the price was seen in the newest scan.
- **Size:** whether the move is worth real money, not a few copper.
- **Sanity:** a tenfold jump overnight is usually one odd listing, not a market.

70 and up is high, 40 to 69 is medium, below that is low. Hover a row to see why. Lists are ranked by size of move times confidence, so a clear +30% in a busy market outranks +900% on a single listing, and you can filter to 40+, 60+ or 80+.

New finds has its own confidence: if most of a whole category looks new at once, it was probably just never scanned before, and the score says so.

### It remembers what Auctionator does not
- **Sales** from your Auction House invoice mail, **purchases** from the Auction House (confirmed by the invoice), and **expired and cancelled** auctions.
- **Postings** imported from Auctionator's own posting history.
- **Inventory** for every character, recorded as you open bags, bank and mail.
- **Long-term price history** up to a year for items you own, trade or watch. Auctionator itself keeps about 21 days.

Each Auction House is kept apart: a character on another ruleset or faction (a PvE character beside a PvP one, an Alliance one beside a Horde one) has its own sales, purchases, inventory, watch list and price history, and sees only its own Auction House's. The others wait in the same saved file until a character of that Auction House logs in. Characters are told apart by first name and surname, as on Forever.

Sales and purchases from before you installed Auctionator To Go cannot be recovered.

### Scans by itself when you do not use Auctionator
Auctionator is optional. With no Auctionator installed, Auctionator To Go scans the Auction House itself and keeps the prices, so you can browse, search and track your items all the same.
- **An ATG tab** on the Auction House, to the right of Auctionator's tabs (or after the game's own tabs when Auctionator is not there). **Scan the Auction House** reads what the Auction House lists, item by item, the way Auctionator's own scan does (the "Browse" method, which you can repeat as often as you like), with a progress bar, when the last scan was, how many units it read and how many items it priced. Choose "Full list" on the tab instead and it asks the game for every auction at once, which the game allows once every 15 minutes (the tab then counts down to the next).
- The options that matter at the Auction House: scan automatically when it opens, ask when the prices are a day old, how often the automatic scan may run, and how many days of price history to keep (7, 14, 21 or 30). The first two, and whether the tab is shown at all, are in the Options window too.
- The prices are kept per faction and realm, day by day, so the price history, the biggest movers and everything else work as they do with Auctionator. (A browse scan does not say how many sit at the lowest price, so "At lowest" stays empty until a full-list scan; with Auctionator it is filled from its scans as before.) If you also use Auctionator, it does the scanning and nothing changes.
- **Progress** for any scan: the tab's bar and status line follow the scan (Auctionator To Go's own, or Auctionator's, whether you started it from the tab, from Auctionator or by auto-scan), and the strip at the top of the window says "Scanning 42%" while one runs, so you can watch it without opening the tab.
- Type `/atg scan` to start a scan from chat while you are at the Auction House.
- It keeps prices of its own scans in the addon's saved data. `/atg reset scans confirm` erases them.

### Works with Zygor Guides (optional)
If you also run Zygor Guides (Forever), Auctionator To Go reads the Auction House scan Zygor saves and uses it beside Auctionator's. Auctionator is still the one addon you need; without Zygor nothing changes.
- Zygor's prices join the same history. Where both have a day, the lowest price, the highest price and the larger count win. Items only Zygor has seen appear too.
- Zygor keeps one snapshot and no history, so each new scan is copied into the addon's own saved data, and the history builds up one day at a time.
- **At lowest** and **On AH** take their counts from Zygor's scan.
- **Weapons and armor have one price.** Zygor does not save the item level or random suffix that tell two of them apart, so what it gives for one is its lowest price over all its versions. That is the price Auctionator keeps for the item itself; the prices of single versions are only updated by Auctionator's scans, or by Auctionator To Go's own scan.
- Turn it off in Options, or erase the copy with `/atg reset zygor confirm`. Zygor's own data is only read, never written.

### Comfortable to use
- Resize from the bottom-right corner. Everything inside re-lays-out, and the size and position are remembered.
- **Not locked to the screen:** drag the window (or the options) half off the edge of the screen if you like. `/atg reset window` puts it back in the middle.
- **Fades while you move** (on by default): the window turns see-through while you run, so you can see where you are going, and comes back when you stop (it stays opaque on a flight path, where you are carried and not moving). Turn it off in Options, or choose how see-through with the slider (10% to 100% opaque, 40% to start with).
- Drag the divider beside an item's details to resize them, or hide the list beside them with the button on the divider to give the details the whole window.
- Minimap button, key binding, and optional lines on item tooltips (off until you turn them on in Options): the lowest price, what selling it would pay (the Auction House after its cut against a vendor, the better one in green, for the whole stack when you hover one in your bags) and where you own it.
- Starts a scan for you when the Auction House opens (Auctionator's, or its own without Auctionator), so there is no Full Scan button to click. On by default; turn it off in Options.
- Optional, and off until you turn it on in Options: if no scan starts and your prices are more than a day old, Auctionator To Go offers to scan when you open the Auction House, with a **Scan Now** button. Dismiss it and it waits until your next login.
- Every erase button in Options asks for confirmation and says exactly what will be lost.
- A diagnostics window you can copy from (`/atg debug`) shows which game features were found, for bug reports.
- Built to stay smooth with a full realm's worth of prices.

## Getting started
1. Install **Auctionator To Go** from the [latest release](https://github.com/ceramicwhite/AuctionHouseToGo/releases/latest): download the zip and unzip it into `World of Warcraft/_forever_/Interface/AddOns`. (Updating from Auction House To Go? Version 2.5.0 is the one that carries your saved data over the rename: install it first, log in once, then update. See the addon's README.) Install **Auctionator** too if you want it; Auctionator To Go does not need it.
2. Visit the Auction House. Auctionator To Go starts a scan for you: Auctionator's, no more often than Auctionator's auto-scan interval (15 minutes by default), or its own when Auctionator is not installed. Prefer to scan yourself? Turn this off in Options, and press **Scan the Auction House** on the ATG tab (or Full Scan on Auctionator's).
3. Type `/atg`, click the minimap button, or set a key binding (Options > Key Bindings > AddOns).

Auctionator To Go shows your last scan, and the strip at the top tells you how old it is. Until the Auction House has been scanned once on this realm there is nothing to show, and Auctionator To Go says so at login. The New finds list needs scans on two different days before it can tell what is new.

## Releasing
Pushing a tag such as `v2.0.0` (the same version as `## Version` in `AuctionatorToGo.toc`) runs `.github/workflows/release.yml`: it runs the tests, builds the zip with `scripts/package.sh` and publishes a GitHub release with `AuctionatorToGo-<version>.zip` attached. A tag with a dash in it, such as `v2.1.0-beta.1`, is published as a pre-release. Run the workflow by hand from the Actions tab to get the zip as a build artifact without publishing anything. `.github/workflows/ci.yml` runs the tests on every push to `master` and every pull request.

## Commands
- `/atg` opens or closes the window (`/auctionatortogo` works too, and so do `/ahtg` and `/auctionhousetogo`, the commands from before the addon was renamed)
- `/atg search <text>` opens it with a search
- `/atg options` opens the options
- `/atg scan` scans the Auction House (while you are at it)
- `/atg refresh` re-reads the saved prices
- `/atg alerts` lists your price alerts
- `/atg debug` opens a report of which game features were found, in a window you can copy from
- `/atg reset <ledger|inventory|history|items|discovery|searches|zygor|scans|sold|alerts> confirm` erases stored data
- `/atg reset window` puts the window back in the middle

## Questions

**Does this replace Auctionator?**
No. With Auctionator installed, Auctionator scans, posts and buys, and Auctionator To Go shows its data. Without Auctionator, Auctionator To Go can scan and show prices on its own, but it does not post or buy.

**A scan started when I opened the Auction House. Why?**
Auctionator To Go started the scan that was due: Auctionator's normal scan (the same one the Full Scan button runs), or its own scan when Auctionator is not installed. Untick "Scan automatically when the Auction House opens" in Options to stop it. Auctionator To Go never changes Auctionator's own settings.

**The scan says the game allows the next one in a few minutes.**
That is the "Full list" method: the game lets one full-list scan through every 15 minutes, for every addon, and the ATG tab counts down to the next. The default "Browse" method has no such wait.

**I scanned on another character. Will Auctionator To Go see it?**
Yes, on the same realm or connected realms and the same game account. That character has to log out or reload first, because the game only saves addon data then.

**Why is there no history from before I installed it?**
Auctionator does not record your sales or purchases, so Auctionator To Go can only record them from the day it is installed.

**Is my data sent anywhere?**
No. Everything is stored on your computer in the addon's saved variables.

**Something looks wrong or says MISSING.**
The Forever client is still changing. Auctionator To Go checks every game feature before using it and quietly does without one that is missing. Type `/atg debug` to see which, and paste the report when you report a problem.

## License
Released under the [MIT license](https://github.com/ceramicwhite/AuctionHouseToGo/blob/master/LICENSE): use it, change it and share it freely.

## Credits
Auctionator To Go reads the prices that [Auctionator](https://www.curseforge.com/wow/addons/auctionator) (by plusmouse and Borjamacare) saves. It is an independent companion addon and is not affiliated with them.

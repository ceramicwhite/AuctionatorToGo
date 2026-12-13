# Auctionator To Go

**Made by Jasper Forever** (NA PvP). Whisper me in game with ideas, comments and feedback.

**Check Auction House prices from anywhere in the world.** Search every item you have scanned, see its price history, and see what you sold, bought and own, without standing at the Auction House. It also finds deals and tells you when a price you are waiting for comes up.

Works with the **Auctionator** addon, or on its own: without Auctionator, Auctionator To Go scans the Auction House itself. Made for **WoW Forever**.

*Formerly Auction House To Go. If you are on a version older than 2.5.0, see "Updating from Auction House To Go" at the end of this page.*

![The Overview page: your Watchlist, price alerts, the biggest movers and the items priced below their average on the left, and the open item's price history on the right.](https://raw.githubusercontent.com/ceramicwhite/AuctionHouseToGo/master/docs/screenshots/overview.png)

## Search the Auction House from anywhere

Auctionator only shows its data when you are at the Auction House. Auctionator To Go opens a window **anywhere** (in a city, on a flight path, in a dungeon) where you can search everything from your last scan as if you were standing at the counter. The strip at the top of the window says how old that scan is. It never changes Auctionator's data. It only reads it.

- **Search by name or item ID.** Matches appear as you type.
- **It remembers your searches and completes them for you.** Press Enter, open a result, or pick one from the **v** menu in the search box and the search is saved. The menu lists your newest twelve, merged with the recent searches you made in Auctionator, so a search from its Shopping tab turns up here too.
- **The same category tree as the Auction House**, with empty categories hidden.
- **Filter** by quality, how recently the price was seen, price range, whether the price moved, and "owned only".
- **See the market at a glance:** how many are **On AH** (listed in the latest scan) and how many of those sit **At lowest**. A big number at the lowest price means that price will hold; one or two means it is about to move.
- **Click any column header to sort.** Right-click or shift-click an item to link it in chat.
- **Click an item for its details:** price history, lowest price now, average, 7-day change, price range, how many are listed, vendor price, how many sell a day, everything you sold, bought and posted of it, and where you own it. The star left of any item puts it on your **Watchlist**.

## New: tools for trading

Beyond looking prices up, Auctionator To Go now tells you what to do with them.

### Deal Finder

A page of items priced under what they are worth, with the profit from buying at the lowest price and selling again.

- A **Flip** is resold at the usual price (the median of the daily lowest prices) after the Auction House's 5% cut.
- A **Vendor** deal is bought to sell to a vendor.
- A **Rare** is an item seldom listed, found at its cheapest and 20% or more under its usual price.

Every deal shows the profit on each, the margin, how many are at that price, the total profit, how many sell a day and a **Confidence** score. Filter by kind, margin, sells a day and Confidence. After a scan, new deals worth 5 gold or more in all are put up in a message on the screen, and a click opens the item on the Deal Finder page.

![The Deal Finder page: items priced under what they sell for, with their price, kind, what they are worth, profit, margin, Confidence, how many are at that price and the total profit.](https://raw.githubusercontent.com/ceramicwhite/AuctionHouseToGo/master/docs/screenshots/deal-finder.png)

### Candlestick price history

The price history graph is a candle for each day, with the quantity on offer in bars under it. The body runs from the day before's lowest price to the day's own: **green** when the price rose, **red** when it fell, grey when it did not move. The thin line runs from the day's lowest price to its highest. Pick 7 days, 21 days, 90 days or everything, zoom with the **+** and **-** buttons or the mouse wheel and drag the graph to move along the days, and hover for exact numbers. The price scale fits the days in view, so a cheap item's candles are readable even when one day was priced far above the rest. Your own sales, purchases and postings appear as markers. Prefer a plain line? The **Line** button above the graph switches to it.

![An item's details: lowest price now, average, 7-day change, range, how many are listed, vendor price, and the candlestick price history with a row for each day below it.](https://raw.githubusercontent.com/ceramicwhite/AuctionHouseToGo/master/docs/screenshots/candles.png)

### How many sell a day

Every item's details show **Est. sold / day**: how many of it left the Auction House each day over the last week, worked out from your scans. It is the number that tells a price that will hold from one nobody buys at. Until it has counted some sales for an item, the number is a dash.

### Price alerts

Click **Alert** on an item, or click its price history graph at the price you want, and be told when a scan finds it **at or below** a price (a bargain), **at or above** one (time to sell), or either. You are told in chat, in a message on the screen and with a sound (each can be turned off). An alert goes off once and stays quiet until the price has crossed back. The graph draws your alerts as lines, the Overview lists them, and `/atg alerts` lists them in chat.

![The Price alerts list: each item with its low and high alert price and its status, and the open item showing Alert on, with its alerts drawn as lines on the graph.](https://raw.githubusercontent.com/ceramicwhite/AuctionHouseToGo/master/docs/screenshots/price-alert.png)

### What it pays to sell, on the tooltip

Turn on tooltip lines in Options and hovering any item shows the lowest price, what selling it would pay and where you own it. Selling shows the **Auction House, after the 5% cut** against the **Vendor** price, with the better one in green, for the whole stack when you hover one in your bags.

### Confidence: telling real moves from noise

A price that jumped is only interesting if the jump is real. Every mover and deal is scored from 0 to 100 on:

- **Depth:** how many listings the price rests on. One listing can set any price.
- **Signal:** the move compared with how much that item normally swings in a day.
- **History:** how many days of data there are to compare with.
- **Freshness:** whether the price was seen in the newest scan.
- **Size:** whether the move is worth real money, not a few copper.
- **Sanity:** a tenfold jump overnight is usually one odd listing, not a market.

70 and up is high, 40 to 69 is medium, below that is low. Hover a row to see why. Lists are ranked by size of move times confidence, so a clear +30% in a busy market outranks +900% on a single listing.

## Everything else it does

### Four pages: Overview, Search, Deal Finder and Top 500

The switch in the middle of the title bar flips between them. **Overview** is the page the window opens on: your Watchlist and the other tables across the whole window. **Search** is the item list with the Auction House's categories. **Deal Finder** and **Top 500** are described on this page. On any page, clicking an item opens its details on the right.

### A price history panel beside the Auction House

Click an item at the real Auction House (the Buy tab's list, an item you pick to sell, or one in your Auctions) and a panel opens on the right of its window with that item's price history, lowest price, average, 7-day change, how many are listed, how many sell a day, your sales and purchases of it, and where you own it. The **x** at its top right closes it. If other addons hang panels on the Auction House too and cover it, click the padlock on its left edge (or turn off *Keep it attached to the Auction House* in Options): the panel becomes a window of its own that you drag anywhere and resize from its bottom-right corner, and it opens where you left it, as big as you left it, every time you click an item. Turn the panel off in Options.

The game's own Auction House opens all your bags when it opens. If you would rather it did not, Options has **Keep my bags closed when the Auction House opens**.

![The price history panel on the right of the game's Auction House, showing the item picked on the Buy tab with its price, listings, estimated sales per day and candlestick history.](https://raw.githubusercontent.com/ceramicwhite/AuctionHouseToGo/master/docs/screenshots/ah-panel.png)

### Top 500

The 500 items that matter most on the auction house: the gear people raid in, the recipes behind it, and the consumables and reagents everyone burns through. Each is priced from your scans, with its kind, price, how many are **At lowest** and **On AH**, the 7-day change, how many you own and how fresh the price is.

### An overview that does the looking for you

The Overview shows eight tables, **Watchlist first**. Click any heading to open that table on its own, with a search box, filters and every row.

- **Watchlist:** the items you watch, and how they have moved since you added them.
- **Biggest movers (7 days):** items whose lowest price changed the most, with a Confidence score.
- **Below their average:** items priced well under their recent average, also with Confidence.
- **Price alerts:** the items you have an alert for, and whether each has gone off.
- **New finds:** items Auctionator saw for the first time on the last scan, rarest first.
- **Recent activity:** your sales and purchases and how each price compared with the latest scan. Green means it went your way, whether you sold high or bought low.
- **Your inventory:** what you own across your characters, most valuable first.
- **Shopping lists:** your Auctionator shopping lists with current prices.

### It remembers what Auctionator does not

- **Sales** from your Auction House invoice mail, **purchases** from the Auction House, and **expired and cancelled** auctions.
- **Postings** imported from Auctionator's own posting history.
- **Inventory** for every character: bags, bank, mail, equipped, active auctions, guild bank and warband bank.
- **Long-term price history** up to a year for items you own, trade or watch. Auctionator itself keeps about 21 days.

Each Auction House is kept apart: a character on another ruleset or faction (a PvE character beside a PvP one, an Alliance one beside a Horde one) has its own sales, purchases, inventory, watch list and price history, and sees only its own Auction House's. The others wait in the same saved file until a character of that Auction House logs in. Characters are told apart by first name and surname, as on Forever.

Sales and purchases from before you installed Auctionator To Go cannot be recovered.

### Scans by itself when you do not use Auctionator

Auctionator is optional. With none installed, Auctionator To Go scans the Auction House itself and keeps the prices, so you can search and track your items all the same.

- **An ATG tab** on the Auction House, to the right of Auctionator's tabs, with a **Scan the Auction House** button and a progress bar.
- Scan automatically when the Auction House opens (on by default), or be asked when the prices are a day old.
- The strip at the top of the window says "Scanning 42%" while any scan runs, whether it is Auctionator's or the addon's own.
- `/atg scan` starts a scan from chat while you are at the Auction House.
- Its own browse scan does not say how many sit at the lowest price, so **At lowest** stays empty until a full-list scan. With Auctionator it is filled from Auctionator's scans.

### Works with Zygor Guides (optional)

If you also run Zygor Guides (Forever), Auctionator To Go reads the Auction House scan Zygor saves and uses it beside Auctionator's. Zygor's prices join the same history, and its data is only read, never written. A weapon or armor gets the lowest price over all its versions, which is the price Auctionator keeps for the item itself. Turn it off in Options.

### Comfortable to use

- Resize from the bottom-right corner. The size and position are remembered, and you can drag the window half off the edge of the screen. `/atg reset window` puts it back in the middle.
- **Fades while you move** (on by default) so you can see where you are going, and comes back when you stop. It stays fully opaque on a flight path, where you are carried and not moving. Turn it off in Options, or choose how see-through it gets.
- Minimap button, key binding, and the optional tooltip lines.
- Every erase button in Options asks for confirmation and says exactly what will be lost.
- Built to stay smooth with a full realm's worth of prices.

## Chat commands

`/atg` opens the window. `/atg options` opens the options, `/atg scan` scans, `/atg alerts` lists your price alerts and `/atg debug` opens a window you can copy from for bug reports. The old `/ahtg` and `/auctionhousetogo` still work.

## Updating from Auction House To Go

Auctionator To Go is the new name of Auction House To Go. Version 2.5.0 carried your saved data across the rename with a small second folder, `AuctionHouseToGo`; that folder is no longer in the download and this version does not look in the old saved file. If you are on a version older than 2.5.0 and want your sales, purchases, watch list, alerts, settings and price history with you, install 2.5.0 first (it is on the Files tab), log in once on each WoW account, then update to this version; the small `AuctionHouseToGo` folder 2.5.0 left can be deleted afterwards. If the old Auction House To Go is still in your AddOns folder with its own files, it keeps running beside this addon; Auctionator To Go says so in chat. Delete the old folder.

## Found a bug?

Type `/atg debug` in the game. A window opens with a report about your game, the other addons you have loaded, the options you changed, any errors Auctionator To Go caught in itself and what it found at the Auction House; all of it is already selected, so press **Ctrl+C** to copy it.

Then open a new issue at https://github.com/ceramicwhite/AuctionatorToGo/issues, paste the report into it and write what you were doing, what you expected to happen and what happened instead (a screenshot helps a lot). The report has no character names, gold or item lists; it does have your realm and faction and the names of your loaded addons.

The report gives whoever reads the issue the facts they would otherwise have to ask you for, and what you were doing is the rest. Ideas and feedback are welcome there too, or whisper **Jasper Forever** in game.

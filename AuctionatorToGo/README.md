# Auctionator To Go

A companion to [Auctionator](../Auctionator) for WoW Forever, which can also scan the Auction House by itself. Auctionator only
shows its data at the Auction House; Auctionator To Go (ATG for short, and the `/atg` command) opens a window
**anywhere in the world** where you can search every item that has been priced (by Auctionator, or by Auctionator To Go's own
scan), see its price history, and see what you did with it and where you keep it.

## Install

Auctionator To Go needs no other addon: with Auctionator in the same AddOns folder it shows Auctionator's prices, and without
it it scans the Auction House itself (see "Scanning without Auctionator"). The easiest way on any system: download
`AuctionatorToGo-<version>.zip` from the [latest release](https://github.com/ceramicwhite/AuctionHouseToGo/releases/latest)
and unzip it into `Interface/AddOns`. (To build the same zip yourself, run `scripts/package.sh`; it lands in `dist/`.)

The zip holds one folder, `AuctionatorToGo`, the addon.

```sh
scripts/deploy.sh            # symlink into the Forever beta AddOns folder (edits show after /reload)
scripts/deploy.sh --copy     # or copy the files instead
scripts/deploy.sh --help
```

Or copy the `AuctionatorToGo` folder into `.../_classic_beta_/Interface/AddOns/` yourself.

**Windows:** unzip `AuctionatorToGo-<version>.zip` into the same
`Interface\AddOns` folder (the one that holds `Auctionator`, if you use it). You should end up with
`AddOns\AuctionatorToGo\AuctionatorToGo.toc`, not a doubled `AuctionatorToGo\AuctionatorToGo\` folder.

### Updating from Auction House To Go

Version 2.5.0 carried a player's saved data across the rename (from Auction House To Go to Auctionator To Go) with a small
second folder, `AuctionHouseToGo`, that came in the zip. That folder is no longer part of the download, and this version no longer
looks in the old saved file. If you are still on a version older than 2.5.0 and want your sales, purchases, watch list, alerts and
settings with you, install [2.5.0](https://github.com/ceramicwhite/AuctionHouseToGo/releases/tag/v2.5.0) first, log in once on
each WoW account, then install this version over it. The small `AuctionHouseToGo` folder 2.5.0 left in your AddOns
folder can be deleted once you have. Your key binding and the old chat commands (`/ahtg`, `/auctionhousetogo`) keep working.

If the old Auction House To Go is still in your AddOns folder with its own files, it still runs, beside this addon and with its own
data. Auctionator To Go says so in chat when you log in: close the game and delete the `AuctionHouseToGo` folder.

## Using it

Open it with `/atg`, the minimap button, or a key binding (Options > Key Bindings > AddOns).

The **Overview | Search | Deal Finder | Top 500** switch in the middle of the title bar picks the page. The window opens on **Overview** (`/atg search <text>` opens on Search). **Deal Finder** is the deal finder's list (see "The deal finder" below), with a search box, filters and a header on every column. **Top 500** is the 500 items that matter most on the WoW Forever auction house, priced from your own scans: sort it by any column, high to low or low to high, search it, or show one kind at a time. On any page, picking an item opens its detail panel on the right; **Close** takes it away again, and each page remembers the item that was open on it.

Every item row, on every page and in every full list, has a **star** left of its icon: click it to watch the item (the star fills in, and the item goes on the Watchlist), click again to stop.

- **Search** by name or item ID. Matches update as you type. Filter by quality, "owned only", and how recently the price was seen.
- **Recent searches and autofill.** Auctionator To Go remembers what you search for (press Enter, open a result, or pick from the **v** menu in the search box) and merges it with the recent searches made in Auctionator. The menu shows the newest twelve, and typing completes from the list, and from your Auctionator shopping list terms, as Auctionator's search box does: keep typing to ignore the highlighted completion, Backspace removes it, Enter accepts it, Escape drops it.
- **Categories** on the left mirror the Auction House list; empty categories are hidden.
- **On AH** is how many were listed in the latest scan and **At lowest** how many of those were at the lowest price (see "What it tracks" for where that comes from; a dimmed On AH is Auctionator's count for the day instead). Narrow lists drop Seen, Own and Change before these.
- **Click a column header** to sort. Shift-click or right-click an item to link it in chat.
- **Select an item** for its detail panel: lowest price now, average, 7-day change, range, how many are listed and how many at the lowest price, vendor price, and an estimate of how many sell each day, then three tabs:
  - **History** - a candle for each day, with the quantity on offer as bars under it. Hover for exact numbers; your sales, purchases and postings appear as markers. Ranges: 7d, 21d, 90d, All. Click the graph to set a price alert at the price you clicked. The **Line** button above the graph (or **Price graph** in Options, where the choice is kept) shows it as a gold line of the daily lowest price with the day's low to high shaded, as it used to be.
    Zoom and move: the **+** and **-** buttons above the graph, or the mouse wheel over it (wheel up zooms in around the day under the cursor), show fewer or more days, and dragging the graph left or right moves along the days, back to the first day there is and forward to today. The **7d / 21d / 90d / All** buttons (the one that is already on too) put the graph back to the days they name; picking another item or version does too, but an update of the same item's prices keeps your zoom. The price scale is fitted to the days in view, not to the highest price there is: it runs from about the lowest to the highest of the days' lowest prices, with the day's highest price stretching it only when that price is a usual one. A price far from the usual ones (one odd day among five or more) is cut off at the top or bottom edge of the graph, with a small bar across the edge where it was, so a single day at ten times the price does not squash every other candle into the bottom of the graph; hovering still gives the real price, and zooming in on that day shows it whole (with fewer than five days in view nothing is cut off). The lines across the graph are at round prices.
    How a candle is made: Auctionator keeps, for each item and day, the lowest price, the highest price and how many were listed, and not every scan, so a candle is made of those. It **closes** at the day's lowest price (the price the line shows), **opens** at the lowest price of the day recorded before it, and its thin line runs from the day's lowest to its highest price (out to the open too, when that is beyond them). The body is green when the price rose from the day before, red when it fell, and grey when it did not move; the quantity bar under it is coloured the same. Since a candle always closes at the day's lowest price, it never has a line below its body: the thin line shows how far above the lowest price the item reached that day. The first day an item has nothing before it, so it is a flat grey candle. Hovering one also shows the lowest price of the day before and the change from it. These are daily candles: Auctionator To Go does not record every scan, so there are no hourly ones.
  - **Activity** - what you posted, sold, bought, and had expire or cancel, with totals and net.
  - **Owned** - every character and location (bags, bank, mail, equipped, active auctions, warband and guild bank), when each was last seen, and the stack's value at the lowest price.
  - **Switch AH** (top right of the window, under the title bar; it shows once you have scanned a second Auction House) - browse another ruleset's or faction's saved prices: the lists, charts and prices become that Auction House's. Closing the window or opening the Auction House switches back.
  - **Other AHs** - the item's lowest price on each of your other Auction Houses (ruleset and faction) the last time it was scanned there, how many were listed and how long ago. Read only, and only where you have scanned on this computer's account.
- **The Overview page** is eight short tables across the whole window, Watchlist first. **Click any heading** (it says "View all") to open that table on its own, with a search box, filters and every row; "< Overview" takes you back. An item opened from a table shows beside it, so the table stays put. Columns appear as there is room for them (On AH and At lowest from 460 pixels, the rest from 600), in the short tables and the full lists alike.
  - **Biggest movers (7 days)** and **Below their average** have a **Confidence** column (see below).
  - **New finds** - items Auctionator saw for the first time on the last scan, rarest first. Built to spot new rare items turning up on the Auction House.
  - **Watchlist** - items you watch (a row's star, or the **Watch** button on any item), with how they have moved since you added them.
  - **Price alerts** - the items you have an alert for, with the price now, the prices you set, and **Hit low** or **Hit high** once an alert has gone off (it stays quiet until the price has crossed back).
  - **Recent activity** - your sales and purchases; the full list also has postings, expiries and cancellations, and a search.
  - **Your inventory** and your Auctionator **Shopping lists** with current prices.
  - Every column header is a button: click to sort, click again to reverse.
- **Drag the divider** beside an open detail panel to resize it, or **hide the list beside it** with the **<** button on the divider to give the panel the whole width. Searching or picking a category brings the item list back; closing the item brings either list back.
- **Resize** by dragging the grip in the bottom-right corner. Everything re-lays-out; the size is remembered.
- **Not locked to the screen.** The window, the options and the diagnostics window can be dragged part way off the edge of the screen. A saved position a whole screen or more from where it is anchored (after a change of resolution or screen) is put back in the middle when the window opens, and `/atg reset window` does it by hand.
- **Fade while you move** (Options, on by default). While the game says you are moving (`GetUnitSpeed("player")` above 0, asked ten times a second) and you are not on a flight path (`UnitOnTaxi("player")`: carried is not moving, so it stays opaque for the whole flight) the window eases down to the opacity set with the slider under the option (10% to 100%, 40% to start with), and eases back to fully opaque when you stop. A window opened while you are moving opens already faded. It only affects Auctionator To Go's own window.

Item tooltips can also get lines (off by default; turn on **Add lines to item tooltips** in Options, where each kind of line has its own box):

- **Lowest price:** the lowest price in the latest scan and how old it is.
- **Selling value:** what selling the item would pay. **Auction House, after the 5% cut** is the lowest price less the cut the Auction House keeps; **Vendor** is what a vendor pays. The one that pays more is green (nothing is green when there is only one way, or both pay the same). Over a stack in your bags, both are for the whole stack, with its size beside them (`x20`), and the cut comes off the stack's price as a whole, as the game takes it. The cut is 5% to start with, which is what the faction Auction Houses keep; the neutral ones keep 15%, and the game does not say which kind a scan came from, so choose **Auction House cut** in Options if you use a neutral one. The deposit is not counted, since it comes back when the auction sells. The stack's size is read from the bag slot under the cursor (as only a stand-in game has checked so far), and anywhere else the values are for one.
- **Where I own it:** which of your characters have it, and how many.

**Auto-scan:** when the Auction House opens, Auctionator To Go asks Auctionator to run the scan the Full Scan button would (or, with
no Auctionator, runs its own scan: see "Scanning without Auctionator"), so you do not have to click it. It only asks when Auctionator says a scan is due (its auto-scan interval, 15 minutes by default, and the
server's own limit on full scans both still apply), it goes through Auctionator's own scan so you see its normal progress, and it
never changes Auctionator's settings. On by default; switch it off in Options. `/atg debug` shows whether it found
Auctionator's scan frame.

**Scan reminder (off by default; turn on "Ask me to scan when the prices are more than a day old" in Options or on the Auctionator To Go
tab):** if no scan starts when the Auction House opens (auto-scan is off, or the scanner says not yet) and the newest prices are
more than a day old, a window offers **Scan Now**, which starts a scan for you, or **Dismiss**, which leaves you alone until your
next login. Before the first scan on a realm there are no prices at all: Auctionator To Go says so in chat at login and at the
top of the Overview, whether or not the reminder is on.

**Link** puts the item's link into chat. If no chat box is open it opens one with the link in it.
**Watch** (or a row's star) adds the item to your Watchlist (it says so in chat) and keeps its price history beyond Auctionator's 21 days; watched items wear a filled star in every list.
**Alert** sets a price alert (see the next section); it reads **Alert on** while the item has one.

## Price alerts

An alert tells you when a scan finds an item's lowest price **at or below** a price you chose (a bargain), **at or above** one (time to sell), or either. Click **Alert** in an item's details (in the window, or in the panel beside the Auction House), or click the price history graph at the price you want: that opens the same small window with the price you clicked filled in, as at or above when it is over the price now and at or below when it is not. Type prices as gold, silver and copper (`12g 50s`, `40c`, `1,250g`; a bare number is gold, so `12.5` is 12g 50s), then **Save**. Leave one box empty to watch for the other price only. **Remove** takes the alert away. The graph draws an item's alerts as lines (green for at or below, amber for at or above) when they are among the prices it shows, the Overview has a **Price alerts** table, and `/atg alerts` lists them in chat.

An alert goes off once. When a scan finds the lowest price at the line, Auctionator To Go says so in chat (a line for each item, the first five, then a count of the rest), in a message on the screen (click an item in it to open it; it goes away after 12 seconds, or on a right click) and with a sound. Options has a box for each of the three. After that the alert is quiet until a scan has found the price on the other side of the line, so a scan every few minutes does not say the same thing again. Setting an alert again makes it ready again, and an alert set while the price is already at the line says so when a scan finds it there.

What is looked at is the lowest price a scan finds for the item (for gear and anything else with several versions, the lowest of them all). With Auctionator that is each scan Auctionator makes: a search at the Auction House is one too, and an item it did not list is left as it was, since not hearing about an item is not the price going back up. A search shows only a page of what is listed, so for gear (weapons, armor and profession equipment, which come in many versions) it can say the price is low but never that it is high or went back up; a whole scan can. Without Auctionator it is Auctionator To Go's own scans. The prices copied from Zygor Guides are not looked at. Alerts are kept for each faction and realm, are saved with everything else, and `/atg reset alerts confirm` erases them all. Price alerts have so far only been checked against stand-ins for the game.

## The deal finder

The **Deal Finder** page (the title bar's third button) lists the items whose lowest price now is under what they are worth, as the profit to be made by buying at the lowest price and selling again. Every deal needs a price from today or yesterday, and pays at least a silver on each and 5% of what is paid. There are three kinds:

- **Flip** - buy at the lowest price and sell again on the Auction House at the item's **usual price**, which is the median of its daily lowest prices (so one wild day does not make a deal or hide one). The Auction House keeps its cut (5%, or 15% at a neutral house; **Auction House cut** in Options), and the profit is what is left after it. Needs five days of prices.
- **Vendor** - buy and sell to a vendor, which keeps no cut. The price must be under what a vendor pays. Needs no history.
- **Rare** - a flip of an item that is seldom listed (three or fewer at a time, typically), worth 50 gold or more, found at the cheapest it has been in the days Auctionator To Go has prices for and 20% or more under its usual price. A rare item is hardly ever listed, so it needs only three days of prices.

When a flip and a vendor sale both pay, the one that pays more is shown (a tie goes to the vendor, which cannot fall through). The columns are the price, the kind, what it is **Worth**, the **Profit** on each, the **Margin** (profit on what is paid), **Confidence** (see "How Confidence works" below: the same 0-100 score the Below their average table gives, for how far a price under the usual one can be trusted; a vendor deal shows "-", since what a vendor pays does not depend on the market), **Units** (how many are at the lowest price, from the scan that set it; "-" when that is not known, and then one is counted), **Total** (the profit on all of them) and **Sells/day** (see "Est. sold / day" above). The list starts with the most total profit and can be filtered by kind, margin, how many sell a day and Confidence (40+, 60+ or 80+); a vendor deal and a rare are not asked how many sell, a flip that has no figure for it is left out when a filter asks for some, and a vendor deal stays whatever the Confidence filter says. Hovering a row says how it was worked out and, for a flip or a rare, why the score is what it is. When the list is narrow the columns that matter least step aside first (Sells/day, then Worth and Units, then Margin and Confidence), so that the item's name keeps its room.

After a scan, when the prices have been read again, the deals that are worth **5 gold or more in all and 10% or more on what is paid** and that the last look did not have are put up on the screen in a message like the price alerts' (click one to open the item on the Deal Finder page, right-click to put the message away; it goes after 15 seconds, and hangs under a price alert's message when both are up). Opening the game says nothing, nor does a reload that no scan has made, and a deal is told once (and again if it goes away and comes back). **Tell me on the screen when a scan finds new deals** in Options turns the message off; the Deal Finder page lists every deal either way. Deals are as current as the last scan, and the profit is an estimate: it takes the usual price as what the item will sell for, which it may not by the time you sell, and it does not count the deposit. The finder has so far only been checked against stand-ins for the game.

## How Confidence works

A "big mover" is only interesting if the move is real. Auctionator To Go compares an item's lowest price now with the average of its daily lowest prices over the week before, then scores 0-100 how far that move can be trusted. Each factor is between 0 and 1 and any one serious problem drags the whole score down:

| Factor | Looks at | Example of a low score |
|---|---|---|
| Depth | listings up now and typically (the smaller of the two) | a single listing sets the price |
| Signal | the move against the item's own day-to-day wobble | +30% on an item that swings 30% daily |
| History | days of data to compare with | only two days |
| Freshness | whether it was seen in the newest scan | last priced four days ago |
| Material | the move in actual coins | 20 copper on a cheap item |
| Sanity | how extreme the jump is | x10 overnight is usually one odd listing |

70+ is high (green), 40-69 medium, below that low. Hover a row for the reasons. Lists are ranked by size of move times confidence, so a clear +30% in a deep market outranks +900% on one listing; the full list can be filtered to 40+, 60+ or 80+.

**New finds** has its own confidence: if most of an item's category is "new" at once (for example the first full scan after only scanning one category), it was probably just never scanned before, and the score says so.

## What it tracks, and what it cannot

Auctionator saves only the lowest price per item per day. Auctionator To Go reads that, so it cannot show
individual auctions. Auctionator does not record sales or purchases, so Auctionator To Go tracks them itself:

| Thing | How it is detected | Notes |
|---|---|---|
| Sales | "Auction successful" invoice mails, read when you open the mailbox | Needs the mailbox; each mail is counted once. |
| Purchases | Commodity purchases and single-item buyouts at the Auction House, confirmed by the "Auction won" invoice | A buyout is shown as unconfirmed until its invoice is read. |
| Expired / cancelled | Returned-item mails | |
| Postings | Auctionator's own posting history, imported | Auctionator keeps ~10 per item. |
| Inventory | Snapshots when bags/bank/mail/auctions change | A character's bank and mail are as of its last visit; the tab says how old each snapshot is. |
| Long price history | Daily copies of Auctionator's data for items you own, trade or watch, kept up to a year | Auctionator itself only keeps 21 days. |
| New finds | The first scan day Auctionator To Go saw each item, remembered even after Auctionator forgets it | Needs scans on two different days before it can say anything is new. |
| At lowest | Every scan hands each auction's price and size to `Auctionator.Database:ProcessScan`, which then saves each item with `SetPrice`. Auctionator To Go listens to both and, for each item saved from that scan, keeps how many were listed at the lowest price and in all, per realm | Auctionator itself saves only a total. Any other save of an item's price (a posting, a one-item search) makes its count unknown ("—") until the next scan. Before an item's first scan with Auctionator To Go 1.5, **On AH** is Auctionator's count for the day (the most it saw listed that day) and is shown dimmed. `/atg debug` says whether Auctionator To Go is listening. With the optional Zygor Guides scan (see below) the counts come from that scan instead. |
| Price alerts | The alerts you set, with whether each has gone off. Each scan's lowest price for an item with an alert is compared with its line: from Auctionator's scans (heard through the same `ProcessScan` as above) and from Auctionator To Go's own scans | An alert is only as current as the last scan, and a scan that does not list an item says nothing about it. Zygor Guides' prices are not looked at. `/atg reset alerts confirm` erases them. |
| Deals | The items priced under what they are worth: from the scan's lowest price for each item, its usual price (the median of its daily lowest prices from Auctionator's history), the vendor price the game gives, the count at the lowest price from the scan (as "At lowest") and the estimated sales per day | A deal is only as current as the last scan, and a price older than yesterday is not a deal. The usual price is what the item has sold for before, not a promise. `Tell me on the screen when a scan finds new deals` in Options turns the message off. |
| Est. sold / day | Every time a scan shows how many of an item are listed (Auctionator's scans are heard through the same `ProcessScan` as above; Auctionator To Go's own scan looks at each item it saves), that is compared with the last look. What left between two looks no more than 12 hours apart is counted, and so is an item that was listed at its last look and is in no whole scan since (Auctionator's full and browse scans, or a scan Auctionator To Go made itself: a search does not count, and a scan that saw fewer than half of what was listed is not trusted). The rate is the units gone over the last 7 days divided by the time actually looked over, and needs 3 hours of that before it shows | An estimate: cancelled and expired auctions count as sold, and new listings in between hide some sales. Items are followed by their id, so a piece of gear's levels and suffixes are counted together (a search for gear shows only some of them and is not counted, and pets are not followed), to keep the saved file small (one short line per item, a week of days). `/atg reset sold confirm` erases it, and `/atg debug` says how many items are followed and how the last whole scan went. |

Sales and purchases from before Auctionator To Go was installed cannot be recovered.

### One Auction House at a time

Characters on another ruleset or faction (a PvE character beside a PvP one, an Alliance one beside a Horde one) trade in another
Auction House, with other prices, so the sales, purchases, inventory (Activity and Owned), watch list, first-seen days
and long price history above are kept for each Auction House on its own, in the same saved file. A character sees its own
Auction House's; the others wait, whole, until a character of that Auction House logs in. The prices Auctionator keeps, price
alerts, the "sold a day" counts and the addon's own scans were always kept per Auction House. Characters are told apart by first
name and surname on the Forever client (there are no realms there). `/atg debug` says which Auction House the saved data is of
and what is kept for the others.

Data saved before this was kept apart did not say which Auction House it was of. The first character that logs in after updating
takes what it can claim: its own sales and inventory, Auctionator's posting history, the watch list and the long price history
(which cannot be split, and starts afresh on the other Auction Houses). The other characters' sales and inventory wait, and go to
the Auction House each character is on when it first logs in: log in once with each of them. Anything saved under a first name
alone goes to the first character of that first name that logs in. Auctionator's posting history is the account's, so once you
have more than one Auction House each takes only the postings made since it logged in.

## Scanning without Auctionator

(Two methods, chosen on the tab: **Browse**, the default, is what Auctionator's own default scan does and is described first; **Full list** is the game's whole-list scan, described after it.)

Auctionator is optional. With no Auctionator installed, Auctionator To Go scans the Auction House itself and keeps the prices,
with the **browse** scan (`C_AuctionHouse.SendBrowseQuery`, the scan Auctionator's own default scan makes) or, if you choose it on the
tab, the **full-list** scan (`C_AuctionHouse.ReplicateItems`, the game's "replicate" scan, which Auctionator's Full Scan button uses
when it is set to that).

- **The tab.** Auctionator To Go adds a tab, **ATG**, to the Auction House: after Auctionator's tabs when Auctionator is
  there (it uses the same tab library, LibAHTab, so it behaves as Auctionator's tabs do), or after the game's own tabs. The tab
  has the **Scan the Auction House** button, a progress bar (it glides with the scan instead of jumping, with the percentage on it,
  gold while a scan runs, green when it is done and red when it failed, and a glint that moves along it while one runs), the time left until the game allows the next full scan,
  when the last scan was, how many auctions it read, how many items it priced and how long it took, and the options that
  matter while you are there. **Stop** gives up on a scan that is waiting or being read. The tab can be switched off in Options.
- **The browse scan (the default).** It sends an empty browse query, takes the first page of results when the game says it has
  it, and asks for more pages until the game says it has sent all of them, each message only when the game's message system is
  ready (the game throttles them). Each result gives an item's lowest price and how many are listed; pets are left out, and gear at
  or above item level 168 also gets a key of its own with its item level, as in Auctionator. A browse result does not say how many
  sit at the lowest price, so that count is not recorded for it (it stays "—" until a full-list scan). There is no wait between
  browse scans. If the game says nothing for 30 seconds the scan is given up. The full-list scan was not answered by the Forever
  client when it was tried, which is why browse is the default.
- **How a full-list scan goes.** The button asks the game for the whole list of auctions. The game sends it after a few seconds, and
  Auctionator To Go reads it a slice at a time (so the game never stalls), keeping the lowest price of each item, how
  many were listed at that price and how many in all. Auctions with no buyout are skipped, and so are battle pets. A weapon
  or armor of item level 168 or more also gets a price of its own for that item level, as in Auctionator; when the game has not
  loaded a piece of gear yet and cannot say its item level, it is asked to, and given three seconds before the scan is saved
  (what it still cannot say keeps its price under the plain key only). A list in which nothing could be priced is not a scan, and
  changes nothing. Closing the Auction House before the list arrives, or while it is being read, ends the scan; closing it while
  the prices are being saved does not. Reloading or logging out during a scan loses it, and the game's 15 minutes still count.
- **One full-list scan in 15 minutes** (the full-list method only; a browse scan has no wait). The game turns away a second full scan sooner than that, so Auctionator To Go keeps the same
  15 minutes (more than 15, as Auctionator counts them, and remembered across reloads) and tells you how long is left instead of
  asking. The 15 minutes run from the request, so Stop does not give them back.
- **Auto-scan** works the same way as with Auctionator: when the Auction House opens, and only when the player's interval has
  passed since the last scan (15 minutes, 30 minutes, 1 hour or 3 hours; set on the tab). The reminder when prices are a day old
  works the same too.
- **Where the prices are kept.** In `ATG_DB.scan`: one price list per item for each faction and realm, with a day added for each
  scan (the lowest, the highest and the most listed that day, as Auctionator records two scans on one day), up to the number of
  days you choose (7, 14, 21 or 30). The realm is named as Auctionator names it (the ruleset, such as "PvP", where character
  names are unique; otherwise the first of the connected realms), so installing or removing Auctionator does not move your prices
  to another market. Everything else in the addon reads them as it reads Auctionator's prices, and they go into the saved-file
  copy the same way. After 21 days of daily scans that is up to about 6 MB for every 10,000 items, and the saved-file copy holds
  the same prices again. `/atg reset scans confirm` erases them.
- **Progress, for either scanner.** The tab's bar and status line follow a scan as it goes, and the strip at the top of the window
  says "Scanning 42%" while one runs. For Auctionator's scans (the full scan and the browse scan, started from the tab, from
  Auctionator's own button, or by auto-scan) this comes from the events Auctionator fires on its own event bus as it scans, which is
  also where its own tab's percentage comes from; Auctionator To Go only listens, and a scan it hears nothing more of for two
  minutes stops being shown as running. When Auctionator does not start the scan (its full scan runs once in 15 minutes), the
  tab says so a moment after the button is pressed.
- **Your last scan is remembered.** The saved-file copy of the prices the addon writes at every logout (Options: "Include a copy of
  the prices in the saved file") carries the time of the newest scan behind it, and with Auctionator not installed the addon reads it
  back (a disabled addon's saved data is not loaded at all, so Auctionator's own is not there to read). "Last scan" and the prices
  then come from it, labelled "saved scan", not from an older source such as Zygor's. It is used only for the realm and faction it
  was written for, only with that option on, and each logout writes it again with the days past the history window dropped. Nothing
  is stored twice for this: the addon keeps no second copy of the market.
- **With Auctionator installed, nothing changes**: Auctionator does the scanning, the tab's button starts its scan, and the
  tab shows the same last-scan details. A scan this addon made earlier, before Auctionator was installed, is still used and is
  merged with Auctionator's prices day by day.
- `/atg scan` starts a scan from chat. `/atg debug` says whether the client has the scan, whether the tab was made and how.

The game cannot be run from the development machine, so the scan and the tab follow Auctionator's own code for the same client
(`C_AuctionHouse.GetReplicateItemInfo`, LibAHTab) and have only been tested against a stand-in for the game. `/atg debug` is the
first thing to try if the tab does not appear or a scan does not start.

## The panel beside the Auction House

Click an item at the Auction House and a panel opens on the right edge of its window with that item's details, the same as the
window's own: lowest price now, average, 7-day change, range, how many are listed and how many at the lowest price, vendor
price, the estimated sales per day, and the History, Activity, Owned and Other AHs tabs, with Alert, Watch and Link. It opens for an item you click in the
Buy tab's list, a row you click in Auctionator's Shopping results, an item you pick to sell (the game's Sell tab, and Auctionator's
Selling tab), and an item you pick in the Auctions tab. For gear, it opens on the version with the level you clicked when
there are prices for it.

- The **x** at its top right closes it. Pick an item and it opens again. Auctionator searching again on its Selling tab (after a
  post, or when it refreshes) is not a pick and does not bring it back.
- It is on by default. Options > *Show a price history panel beside the Auction House* turns it off.
- It is attached to the Auction House to start with: it moves with it, goes when it closes, and is not there when you open the
  Auction House again until an item is picked. If the screen has no room on the Auction House's right it is put on its left.
- **Not attached.** Other addons hang panels or tabs on the Auction House's edge too, and they can cover this
  one. Click the **padlock** on the panel's left edge (halfway down) to unlock it, or turn off Options > *Keep it attached to the
  Auction House*: the panel becomes a window of its own, and the padlock opens. Drag it by its top or any bare part of it, and resize it with the grip at its bottom-right corner (hover the grip for a reminder). It cannot be
  lost off the screen, and it is no smaller than it can be drawn in or bigger than most of the screen. Click the padlock again to lock it back onto the Auction House. It still pops up when you
  click an item at the Auction House, still has the **x**, and still goes when the Auction House closes, but it opens where you
  left it, as big as you left it, for every item and every visit, until you move or resize it again. It starts level with the Auction House's top, beside it. *Reset position* beside
  the box (or `/atg reset panel`) puts it back beside the Auction House at its usual size. Which way it is placed is saved
  with your settings; the place and size are saved in `ATG_DB` (`sidePanel`). Switching the box while the panel shows moves it
  at once.
- It has its own item. The window's selection is never changed by a click at the Auction House, and the window's never changes it.
- Battle pets are not shown (Auctionator To Go keeps no prices for them).
- It only listens: the game's own functions for picking an item are hooked with `hooksecurefunc`, which runs after the game's call
  and cannot change it, and a fault in the panel is never an error in the Auction House. `/atg debug` says whether it is hooked
  and what it hears.

### Your bags at the Auction House

The game's own Auction House opens all your bags every time it opens, and has no setting to stop it. Auctionator To Go does not do it. If you would rather the bags stayed shut, turn on Options > *Keep my bags closed when the Auction House opens*: the bags the Auction House opened are closed again. Bags you had open yourself, or that the mailbox or a vendor opened, are left as they are. It is off to start with, and takes effect at once. `/atg debug` says whether it is hooked.

It follows the game's own Auction House code (`AuctionHouseFrame:SelectBrowseResult`, `:SetPostItem`,
`AuctionsFrame:SelectItemKey`) and Auctionator's events for its Shopping and Selling tabs, and has only been tested against a stand-in for the game.

## Zygor Guides (optional)

If you also run Zygor Guides (Forever), Auctionator To Go reads the Auction House scan Zygor saves and uses it beside
Auctionator's, or beside its own scan. Without Zygor nothing changes.

- Zygor's scan is added to the same price history: a day Auctionator also has takes the lowest price, the highest
  price and the larger count of the two, the way two Auctionator scans on one day do, and the last price is the one from
  the newer scan. Items only Zygor has seen appear too.
- Zygor keeps one snapshot and no history, so Auctionator To Go copies each new scan into its own saved data and the history
  builds up one day at a time, up to Auctionator's window. The copy happens at login, when the Auction House closes,
  and when you open Auctionator To Go.
- It only copies a scan Zygor has finished. Not copied: a scan Zygor is still analyzing or has just failed or timed out,
  a table that has not changed since the last copy (Zygor moves its scan time before it refills the table), one that is
  far emptier than the last (Zygor was interrupted), anything Zygor imported from its own servers rather than scanned
  by you, and a scan time that cannot be right.
- **At lowest** and **On AH** come straight from the scan, since Zygor records every price and how many sit at it,
  unless Auctionator saved a count for the item the same day or later.
- **Weapons and armor have one price.** Zygor saves only an item id, with no item level or random suffix, so what it
  gives for a weapon or armor is its lowest price over all its versions. That is the price Auctionator keeps for the item
  itself (its plain key: every scan adds each version's auctions to it), so a Zygor scan updates it like any other item's.
  The price of one version of a piece of gear (an item level from 168, which Auctionator gives a key of its own) is only
  updated by Auctionator's scans, or by Auctionator To Go's own scan. Items the game does not know are left out.
- Zygor leaves out your own auctions and auctions with no buyout, so its lowest price is the lowest of other people's.
- Size: Auctionator To Go's copy holds up to 21 days (Auctionator's window) of every item Zygor saw, about 3 MB for 7,000 items,
  in the saved file.
- Turn it off under Options, or erase the copy with `/atg reset zygor confirm`. Days already saved into the
  long-term history of items you own, trade or watch, and the **At lowest** counts, stay until you erase those
  (`/atg reset history confirm`). Zygor's own data is only read, never written.

## If something is missing

Run `/atg debug`. It lists every game feature Auctionator To Go relies on and says `ok` or `MISSING`, plus what
Auctionator exposed and how much Auctionator To Go has stored. The Forever client's API set is still moving; a
`MISSING` line tells you exactly which feature to look at. Everything degrades quietly rather than erroring.

## Commands

```
/atg                      open or close the window
/atg search <text>        open it with a search
/atg options              open the options
/atg scan                 scan the Auction House (while you are at it)
/atg refresh              re-read the saved prices
/atg alerts               list your price alerts
/atg debug                feature and data report, in a window you can copy from (Ctrl+C)
/atg reset <ledger|inventory|history|items|discovery|searches|zygor|scans|sold|alerts> confirm
/atg reset window         put the window back in the middle
/atg reset panel          put the Auction House panel back beside the Auction House, at its usual size
```

`/auctionatortogo` does the same as `/atg`. The commands from before the addon was renamed, `/ahtg` and `/auctionhousetogo`, still work.

The erase buttons in Options each open a confirmation window that says what will be lost.

Saved data lives in `ATG_DB`, in the file `WTF\Account\<your account>\SavedVariables\AuctionatorToGo.lua`. (Before the addon
was renamed it was `AHTG_DB` in `AuctionHouseToGo.lua`, which this version no longer reads: see "Updating from Auction House To
Go".) Auctionator's data is only ever read, never written; the prices of
Auctionator To Go's own scans are kept in `ATG_DB`, not in Auctionator's tables.

## Development

Pure logic and the UI both run headless under a plain Lua with a fake widget environment:

```sh
lua tests/run.lua            # everything
lua tests/run.lua ledger     # just files matching "ledger"
```

The in-game textures (`Media/*.tga`, the minimap icon and the AddOns-list logo) are generated from the
SVGs in `branding/` by `scripts/build-media.sh`; edit the SVG and rerun it. The game cannot load SVG/PNG
reliably, so they are uncompressed 32-bit TGAs, and the tests check that they are valid.

The UI tests lay frames out with a small anchor resolver, so resizing is asserted with real rectangles.
What they cannot show is how the real Forever client behaves, which is what `/atg debug` is for.

local _, A = ...

-- The community price file. This one is empty: it is here so the game has a file to load, and so the addon has something to read
-- before there is anything better. A file of the same name from the price site, saved over this one in this folder (the one with
-- AuctionatorToGo.toc in it), gives the addon the community's price history to show. Updating the addon puts this empty file back,
-- so save the downloaded one again after an update. The format is written down in docs/community-file.md in the addon's repository.
A.CommunityData = { format = 1, generated = 0, markets = {} }

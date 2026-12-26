## Sheets no longer freeze AniNext (0.62.99, build 254)

Everything in builds 227 to 253, plus the changes below. Not on main until it's
approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51939505800/artifacts/17911421829
(expires 2027-01-25)
UI tests: Dub filters on iPad opened and closed without freezing (one run; it froze in 253).
The iPhone player test closed the player without freezing (one run); why it froze in an
earlier run was never found, so that one stays open. Swiping back from the left edge failed
twice on iPhone for a show opened from My Library (the same swipe works from Explore); being
looked into. iPad's anime lists no longer offer 2 across; fixed for the next build.

- **Freezes**: opening Dub filters from Explore on iPad could freeze AniNext, because the
  big picture on top measured its text and drew itself again without end while the sheet
  moved. A measured height now only moves the shade and the cover, once the page is still.
  The same picture is on Home, Downloads and Explore on iPhone and iPad.

### Checklist

1. iPad, Explore, Anime, "…", Dub filters, Done: opens and closes at once, a few times.
   The same with Browse seasons, Display options and Customize Explore.
2. iPhone, a show, an episode's Go, then Done: the page answers at once.
3. The big picture on Home and Explore: swipe through the titles. The text stays readable
   over every picture and the header is clear until the page is scrolled.

---

## One Explore, and linked manga on Home from MangaBaka (0.62.98, build 253)

Everything in builds 227 to 252, plus the changes below. Not on main until it's
approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51922746408/artifacts/17903834444
(expires 2027-01-25)
UI tests: ran together with 252's. Linked manga on Home, Home's cover designs, source pages
and feeds pass. iPad: Dub filters froze (fixed in 254), and an anime list's "Covers across"
no longer offers 2 (since 252; fixed for the next build). The other failures were outdated
tests or slow Macs.

- **One Explore**: the "Explore design" choice is gone on iPhone and iPad, with its
  Discovery shelves and Mixed poster grid. Spotlight is the design. The iPhone and iPad
  page styles for Manga & Novels are still there.
- **Linked manga on Home**: the picture on top, Continue reading and New chapters show
  MangaBaka's cover as soon as a title is linked, and tapping it opens its MangaBaka page.
  Resume still opens the chapter. In Continue reading, hold a linked title for that. The
  covers are kept on the device, so they are there at launch and offline.
- **Home on iPhone, "Cover beside the text"**: the cover is larger and the picture is only
  as tall as it needs, so the empty color above the cover is gone. Anime and manga share
  one height, so swiping moves nothing else. Longer titles show in full.
- **Home's header** could keep its solid strip over the picture. It is clear again until
  the page is scrolled.

### Checklist

1. Explore, "…", and Settings, Discovery & Home, Explore settings: no "Explore design".
2. Link a Local title you have read to MangaBaka, go to Home: its cover changes.
3. Tap it in the picture, in Continue reading and in New chapters: the MangaBaka page opens.
   Resume opens the chapter. A title that isn't linked still opens its source page.
4. Close AniNext, open it again, also without internet: the MangaBaka covers are still there.
5. iPhone Home, "Cover beside the text": no empty band above the cover; swipe between anime
   and manga: both look as before and the page under them stays still.
6. The same on iPad for 1 to 4.

---

## Every source syncs, and iPad's Explore, search and source pages (0.62.97, build 252)

Everything in builds 227 to 251, plus the changes below. Not on main until it's
approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51920711421/artifacts/17902797307
(expires 2027-01-25)
UI tests: see build 253

- **All sources reach the other device**: a sync only tried three, the same three every
  time, so three that couldn't be downloaded kept the rest out. Now each one gets its turn,
  and Sync & backup names any that can't be had. When the other device's version is no
  longer published, the current one is installed. The languages kept come along too.
- **iPad, Anime**: the row with the season, Dubs, Genres and Studios is gone. They are in
  the "…" menu, and a season or dub filter that is on still shows, with a way to clear it.
- **iPad, anime search**: the page iPhone has, with one Filters page. The magnifier on
  Anime opens it directly. The "See all" pages have the same top.
- **iPad, a source's page**: starts with the new design, as on iPhone. A style chosen
  before is kept, and the earlier page is still in "…", Page style.
- **iPhone, genres**: the colorful genres from iPad, on Anime and on Manga & Novels.
- **Home on iPad**: a manga or novel cover stands just under the greeting. With the tabs at
  the bottom there was an empty band above it.

### Checklist

1. Both devices need this build. On the second one: Settings, Storage & performance, Sync &
   backup, Sync now. The sources come in one after another; any that can't be downloaded
   are named there.
2. iPad, Explore, Anime: the row of buttons is gone; "…" has Genres, Animation studios,
   Browse seasons and Dub filters.
3. iPad, Anime, magnifier: search, Filters, clear one, switch list and covers, "…" for
   covers across.
4. iPad: open a source: the new page. "…", Page style, Earlier page brings the old one back.
5. iPhone, Anime and Manga & Novels, near the end: colorful genres; each opens its titles.
6. iPad Home with a manga in the picture: no empty band above the cover.

---

## Backup and sync, redone (0.62.96, build 251)

Everything in builds 227 to 250, plus the changes below. Not on main until it's
approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51898633137/artifacts/17893925739
(expires 2027-01-25)
UI tests: running

- **Restoring a file**: the file can be tapped again. Backup still used the picker that
  had already failed for the Tachimanga import.
- **Files are no longer refused**: one entry a version doesn't know used to refuse the
  whole backup or sync file. Build 248 renamed iPad's layout setting, so files that had it
  stopped working, and sync could stop without a word. Unknown entries are now left out.
- **More is saved**: Local's categories and the titles in them, chapter bookmarks, and the
  designs chosen on this device. None of these were in a backup before.
- **Daily backups**: one a day when AniNext is opened, the last 7 kept, listed under Sync &
  backup and in the Files app. Tap one to restore it, or share it.
- **Restore**: shows what the backup has, with a switch for library, sources and settings.
  This device is backed up first.
- **Sync with GitHub**: works however the app is signed. One token, pasted on both devices.
  The library is encrypted before it is sent to a secret gist in the person's own account.
- **Sync through an iCloud Drive folder**: chosen with the same new picker. It no longer
  writes the whole library every 30 seconds. iCloud on its own is only offered when the
  app was signed with it.

### Checklist

1. Settings, Storage & performance, Sync & backup: Back up now. It shows in the list.
2. Tap it: check the numbers, switch a part off and on, Restore.
3. Restore from a file: pick a backup in Files. It can be tapped now.
4. Try an older backup too, from before build 248.
5. Files app, On My iPhone, AniNext, Backups: the same files are there.
6. Sync with GitHub: make the token, paste it, Connect. On the iPad paste the same token.
7. Read a chapter on one device, leave AniNext, open it on the other: the chapter is read.
8. The same with a new category in Local.
9. If you'd rather use iCloud Drive: turn off sync, then choose the folder on both.

---

## Source page, season tiles and Home's manga covers, each with several designs (0.62.95, build 250)

Everything in builds 227 to 249, plus the changes below. Not on main until it's
approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51895763123/artifacts/17892463403
(expires 2027-01-25)
UI tests: running with build 251, which has all of this

- **Source page**: four designs. "Source header" (the default on iPhone) has the source's
  icon, name, language and last read on its own color, with Filters, Website, Settings and
  Pin. The search bar stays on screen while scrolling, with covers per row and grid or list
  beside it. "Clean", "New and popular" and "Earlier page" (as in build 249) are the others.
  iPad starts with the earlier page and can use any of them.
- **Season tiles (iPhone, Anime)**: a Kinds / Seasons switch under "What will you watch?".
  TV shows, Movies, Online and Specials are as they were. Seasons has Winter, Spring, Summer
  and Fall in season colors, with covers, or with this season first. They can be switched off.
- **Manga on Home's picture (iPhone)**: the cover stands sharp at its own size, or beside
  the text. "Full screen" is what build 249 had. Anime still fills the screen.
- **Page designs**: all three are in Settings, Appearance & layout, "Page designs", and in
  each page's … menu.

### Checklist

1. iPhone, open a source: icon, name and four round buttons on the source's color. Scroll
   down: the search bar stops at the top and stays there. Search from there.
2. While scrolled down, change covers per row and grid or list beside the search.
3. Source's … menu, Page style: try Clean, New and popular (a row of latest updates, See
   all) and Earlier page. To leave Earlier page: gear, Page style.
4. Pin and unpin the source, turn a filter on, and clear it.
5. Explore, Anime: tap Seasons, then a season. Switch back to Kinds.
6. Explore's … menu, Season tiles: try With covers, This season first and No season tiles.
7. Home with a manga on the picture: the cover is sharp. Home's … menu, Manga on the
   picture: try the other two.
8. iPad: open a source, gear, Page style: try the new ones there too.

---

## Tabs for the lists on Manga & Novels, a page style choice, and hold to add in a source (0.62.94, build 249)

Everything in builds 227 to 248, plus the changes below. Not on main until it's
approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51891970002/artifacts/17891165873
(expires 2027-01-25)
UI tests: stopped for build 250, which has all of this and runs the same tests

- **Manga & Novels (iPhone)**: Trending, New releases, Popular, Top rated, Rising,
  Recently added and Hidden gems are tabs over one set of covers, three across, with a
  link to the whole list. Rising and Hidden gems used to be left out. In Customize a list
  can be moved away from the others to have a place of its own, or hidden.
- **Page style**: Manga & Novels shows the iPhone's or the iPad's page on either device.
  It is in the page's … menu, and in Settings, Appearance & layout, "iPhone & iPad view".
- **Hold a title in a source**: a menu with Local's categories saves it with one tap.
  It can also make a new category, change the categories of a saved title, open it, or
  remove it from Local. A title that looks like one already saved still asks first.

### Checklist

1. iPhone, Explore, Manga & Novels: scroll to Trending. Tap each tab, swipe the tabs
   sideways, and open "See all".
2. iPad, Manga & Novels: … menu, Page style, iPhone. Look around, turn the iPad, then
   choose iPad again. Only this page changes. Try the same on iPhone.
3. Open a source and hold a title: tap one of your categories. A message says it was
   added and the cover gets its bookmark. Check it in My Library, Local.
4. Hold a title and choose New category…, type a name, Add.
5. Hold a title that is saved: the category it is in has a check. Tap it to take the
   title out, then try Remove from Local.
6. Switch the source to the list and hold a title there too.

---

## iPhone or iPad view on either device, and iPad's navigation back at the top (0.62.93, build 248)

Everything in builds 227 to 247, plus the changes below. Not on main until it's
approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51885186537/artifacts/17888631061
(expires 2027-01-25)
UI tests: stopped for build 249, which has all of this and runs the same tests

- **iPad navigation**: at the top again, as it was. Settings has a choice for the left
  side. Everyone starts at the top once; side-by-side pages stay on if they were on.
- **iPhone or iPad view**: Settings, Appearance & layout, "iPhone & iPad view" shows the
  other device's pages. iPhone view on an iPad has its tabs at the bottom. Each device
  keeps its own choice.
- **My Library's layout**: shelves (iPhone) or a wall of covers (iPad), in the library's
  own options and in Settings, whichever view the rest of the app uses.
- **Manga & Novels picture (iPad view)**: the cover stands beside the title at its own
  size, instead of being stretched across the page. The same for manga in Home's picture.
- **For you and feeds (iPad)**: feeds are names beside For you, with + to make one, as on
  iPhone. Feeds made before are put there once.
- **Your sources (iPad)**: icons, the most used first. The search of all sources and
  Saved series are under them.

### Checklist

1. iPad: the tabs are at the top. Settings, Appearance & layout, iPhone & iPad view,
   Navigation: choose Left side, close Settings, then choose Top again.
2. iPad: choose the iPhone view and close Settings. Tabs at the bottom, and Explore, My
   Library and Anime search look like the iPhone's. Turn the iPad sideways too.
3. iPhone: choose the iPad view and close Settings. Look at Home, Explore and My Library,
   then go back to the iPhone view.
4. iPad, My Library, options: choose Shelves. Only My Library changes. Choose the wall of
   covers again.
5. iPad, Manga & Novels: the cover in the picture is sharp. Swipe through all of them.
6. iPad, Home: a manga in the picture on top has a sharp cover too.
7. iPad, For you: tap a feed's name, make a new feed with +, hold a name to edit or hide it.
8. iPad, Your sources: tap an icon, hold one, Manage, Search all sources, Saved series.

---

## Anime search with one Filters page, and a search for each part (0.62.92, build 247)

Everything in builds 227 to 246, plus the changes below. Not on main until it's
approved. iPad's pages look the same.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51878328217/artifacts/17885461122
(expires 2027-01-25)
UI tests: stopped partway (41 passed, 4 failed: 2 test mistakes, 2 too slow); run again on 248

- **Anime search (iPhone)**: a search field, one Filters button and plain covers, three
  across. The same page is behind every "See all" on Anime.
- **Filters (iPhone)**: order, English dub, genre, season, year, format, status, rating
  and hide completed on one page. The button at the end says how many titles match.
- **What is picked (iPhone)**: shown as chips under the search field; × takes one out.
- **"…" on that page (iPhone)**: covers across, titles below or on the cover, and Display
  options. The button beside the count switches between covers and the list.
- **Each part has its own search**: Home searches all catalogs, Anime searches anime, and
  Manga & Novels searches MangaBaka and the installed sources.
- **Switching**: tap the title of Anime search (iPhone) to move the same words to all
  catalogs, manga and novels, or your sources. The other searches keep their row of
  choices, with a new "Manga & novels".

### Checklist

1. iPhone, Explore, Anime, magnifier: Anime search with three covers across.
2. Filters button: pick an order, a genre and a season. The number on the big button
   follows. Tap it.
3. Take one out with its ×, then Clear on the Filters page.
4. Scroll the Filters page with a finger on the chips: nothing gets picked by itself.
5. Switch to the list and back. "…": change how many covers go across.
6. Type a name, tap the title "Anime search", choose All catalogs: the same words are
   searched there. Back returns to the anime results.
7. Home's magnifier starts on All catalogs. Manga & Novels' starts on Manga & novels, with
   results from your sources too.
8. "See all" on a row of Anime, and a genre: the same new page.
9. iPad: the anime search page and Explore look the same as before.

---

## Spotlight back on Anime, anime search and feed fixes (0.62.91, build 246)

Everything in builds 227 to 245, plus the changes below. Not on main until it's
approved. iPad's pages look the same.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51875268226/artifacts/17884741588
(expires 2027-01-25)
UI tests: not run yet

- **Spotlight (iPhone)**: the large picture is back on top of Anime, with Watch, Add and
  the dots. The four tiles and the rows stay under it. Manga & Novels has none.
- **Its settings (iPhone)**: "Picture on top" is back in Customize and the picture's size
  in Display options.
- **Search on Anime (iPhone)**: opens Anime search right away. "Search everything" is in
  "…" and on Home.
- **Making a feed**: the suggested name follows what you pick. It stayed "Most popular",
  and typing added to it.
- **What it finds (iPhone)**: nothing found says so instead of showing grey covers that
  look like loading. Quick taps no longer leave an old count, and an error has Try again.
- **All genres and tags, More filters (iPhone)**: scrolling the form no longer opens one
  of these pages by itself.
- **Leave out my library (iPhone)**: the covers in the form follow it.
- **Two feeds with the same suggested name**: the second one gets a number.

### Checklist

1. iPhone, Explore, Anime: swipe the Spotlight, open a show, Watch, Add. The tiles are
   right under it.
2. Magnifier on Anime opens Anime search. On Manga & Novels it opens the manga search.
3. +: pick two genres and a format, one after the other. The name, count and covers follow.
4. Pick so much that nothing matches: it says so. Take one out again.
5. "All genres and tags": pick a genre and a tag, go back. Both show in the form.
6. Type a name of your own, then Create. The feed is selected in For you with its covers.
7. Hold the feed, Edit, change something, Done.
8. "…", Customize Explore: turn "Picture on top" off and on.
9. iPad: Explore looks the same as before.

---

## Explore without the picture, and feeds inside For you (0.62.90, build 245)

Everything in builds 227 to 244, plus the changes below. Not on main until it's
approved. On iPhone it replaces build 244's Explore; iPad is unchanged.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51864604501/artifacts/17879813335
(expires Jan 24 2027)
UI tests: stopped part way for build 246. Of those that ran, iPhone 38 passed and 6
failed, iPad 21 passed and 4 failed. Two of them were the feed form opening a page while it was
scrolled, fixed in build 246. The rest run again on 246.

- **Two pages (iPhone)**: Anime, and Manga & Novels together. The All page and the
  large picture are gone.
- **Manga & Novels**: "What will you read?" with a tile for each format, then Stacks
  as a fan of three covers, your sources as a row of icons (the ones you read from
  most come first), For you, New releases, Recently added, Highest rated, Most popular
  and Trending this week, and genres.
- **Anime**: "What will you watch?" with TV shows, Movies, Online and Specials, then
  the Top 10, this season, the countdown, coming soon, top of all time, genres and
  studios. A chosen season or dub filter shows at the top while it is on.
- **Feeds**: inside For you, as one button each. Hold one to edit, copy, hide or
  delete it. The round + makes a new one.
- **Making a feed**: one page. What it finds stays on top and changes with every
  choice.
- **Customize**: rows you had hidden and widgets you had added come along. Rising,
  Hidden gems, Trending anime and Last season start hidden and can be turned on.
- **Display options (iPhone)**: the settings for the large picture are gone, because
  Explore no longer has one.
- **Add-ons**: Remove on an installed add-on no longer opens its setup page as well.

### Checklist

1. iPhone, Explore: switch between Anime and Manga & Novels. Open a few tiles on both.
2. Stacks: swipe, open one, "See all", and hold one to save it.
3. Your sources: every source is there and the ones you use most come first. Open one,
   hold one, and open "Manage".
4. For you: tap your feeds and "For you". Hold a feed: edit, copy, hide, delete.
5. +: pick genres and a format, watch the covers and the count change, then Create.
   The new feed is selected in For you. Turn on Home and choose a look.
6. "…" on Anime: pick another season and a dub filter; both show on top and clear.
7. "Customize this page" on both: hide, move and add rows, and turn on Hidden gems.
8. iPad: Explore and the feed editor look the same as before.
9. Settings, Sources & playback, Stremio add-ons: open "Details & management" on an
   add-on. Configure opens its page, and Remove only removes it.

---

## Sharp manga and novel covers on Explore (0.62.89, build 244)

Everything in builds 227 to 243, plus the changes below. Not on main until it's
approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51848611279/artifacts/17874680979
(expires Jan 24 2027)
UI tests: run 51851916569. iPhone 36 pass and 3 fail, iPad 34 pass and 6 fail. Two of
the failures are the add-on test, which found a real mistake that is fixed in build 245
(Remove also opened the setup page). The others run again on build 245's code.

- **Manga and novels on top of Explore (iPhone)**: the cover stands there whole and
  sharp, on a glow in its color. It was a small picture stretched over the screen.
  Anime keeps its large picture. Tap the cover to open the series.
- **Formats and genres (iPhone)**: formats are one row to swipe, and eight genres are
  colored tiles with a cover from the page. "All genres and tags" opens the rest.
- **End of the Manga and Novels pages (iPhone)**: "Customize this page" and "Content
  ratings" are two rows, and the credits are one line that opens the full text.
- **Home**: a manga or novel from MangaBaka uses its original cover in the large
  picture, on iPhone and iPad.

### Checklist

1. iPhone, Explore, Manga and Novels: the cover on top is sharp. Swipe through all of
   them, and tap one.
2. All: swipe from an anime to a manga; the title and buttons stay in place.
3. Manga, bottom of the page: swipe the formats, open a genre and "All genres and
   tags".
4. Open "Customize this page", "Content ratings" and "Credits".
5. iPad: Explore looks the same as before.

---

## New Explore, My Library and Sources on iPhone (0.62.88, build 243)

Everything in builds 227 to 242, plus the changes below. Not on main until it's
approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51830043952/artifacts/17865518943
(expires Jan 24 2027)
UI tests: iPhone run 51833889536 had 88 pass and 19 fail; most failures were tests written for the old pages, now updated. Those and the waiting iPad tests ran on build 244's code (see above)

- **iPhone and iPad differ now**: these three pages are new on iPhone only. iPad keeps
  the pages it had in build 242.
- **Explore on iPhone**: one page for anime, manga and novels, with All, Anime, Manga
  and Novels on top. The picture fills the width with the title and two buttons in the
  middle and dots below; the row of small covers under it is gone. Your picks from the
  sources and MangaBaka stand among the anime rows on All.
- **My Library on iPhone**: every list is a row of covers with its name, how many
  titles it has and a page of its own. Search and All, Anime, Reading, Local are on top.
  Local also has rows for Reading, Not started and Finished, and your categories.
- **Library options on iPhone** are one plain list: how it looks, the order, which row
  comes first, files, accounts and the tools for Local.
- **Sources on iPhone** are one plain list with search, pinned sources first. Adding
  extensions and managing them are pages of their own.
- **Episode and chapter search**: the field stays above the keyboard.

### Checklist

1. iPhone, Explore: try All, Anime, Manga and Novels. Swipe the picture, open a title
   and add one to your library.
2. iPhone, My Library: All, Anime, Reading and Local show rows of covers. "See all"
   opens that list; search finds a title.
3. iPhone, the button with sliders in My Library: change the look, the order and the
   first row.
4. iPhone, Local: touch and hold a cover, open a category, and try Select in a list.
5. iPhone, Sources: search, pin one, open Add and Manage, update an extension.
6. iPad: Explore, My Library and Sources look the same as before.
7. A series page: tap the episode or chapter search; you can see what you type.

---

## Torrent searches no longer get stuck (0.62.87, build 242)

Everything in builds 227 to 241, plus the change below. Not on main until it's
approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51813121089/artifacts/17859563538
(expires Jan 24 2027)
UI tests: covered by the runs of builds 243 and 244 above

- **Torrent search**: a search with a Seanime extension could stop halfway and only
  end at its 60 second limit without results. iOS can put the hidden page it runs in
  to sleep; it stays awake now until the search is over.

### Checklist

1. Watch an episode, choose Torrents in Find streams: releases appear, also when you
   try several shows one after another.

---

## Scrolling a page that slides up never presses its buttons (0.62.86, build 241)

Everything in builds 227 to 240, plus the change below. Not on main until it's
approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51803028443/artifacts/17856222484
(expires Jan 24 2027)
UI tests: the older tests ran on the new design for the first time in run
51790597710 (90 on iPhone, build 240's code): 67 passed. The 23 that failed led to
this fix or were updated for the new pages. Run 51803031668 (41 on iPhone, this
build): 30 passed, the new scrolling test among them; the other 11 led to build 242
or were updated.

- **Find streams**: a scroll that started on a row could also count as a tap, which
  played that video or closed the release you had open. Only a real tap counts now.
  This happened on iOS 18, on pages that slide up from the bottom.
- **The same fix** covers downloading for offline, installing and updating manga
  extensions, pinning a source, the feed editor, "Already in your library?", and
  choosing or undoing a move to another source.

### Checklist

1. Watch an episode so Find streams opens. Scroll with your finger starting on a
   source: nothing plays. Tap it: it plays.
2. In Find streams, open a TorBox release and scroll starting on it: it stays open.
3. Settings, Sources & playback, Reading extensions: scroll starting on an
   Install button: nothing installs. Tap it: it installs.

---

## Covers in My Library count episodes like the list (0.62.85, build 240)

Everything in builds 227 to 239, plus the change below. Not on main until it's
approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51773830152/artifacts/17843799988
(expires Jan 24 2027)
UI tests: the updated tests of the new pages ran on build 239's code with this fix
(run 51748802996): 141 passed on iPhone and iPad together. The 29 tests that failed
on either one were updated and run again in run 51775716214.

- **My Library covers**: how far behind you are now follows the original broadcast,
  the same as in the list, even when Airing Now is set to English · Dub.

### Checklist

1. My Library, Anime: a show you are behind on says the same number on its cover and
   in the list (top right button, Show as a list), also with Airing Now set to
   English · Dub.

---

## Fixes for the new design (0.62.84, build 239)

Everything in builds 227 to 238, plus the changes below. Not on main until it's
approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51738097927/artifacts/17831249170
(expires Jan 24 2027)
UI tests: the page tour passed on iPad for every page, and on iPhone for every page
but Local, stopped by the first bug below. The rest: see build 240.

- **My Library, top right button**: scrolling the sheet no longer presses the button
  under your finger. It could change the order or turn on Select. The widget gallery
  in Edit Home had the same kind of buttons and got the same fix.
- **iPad, Explore**: "Shorter picture" makes the picture shorter again.

### Checklist

1. My Library, top right button: scroll the sheet starting on a button. Nothing
   changes. A normal tap still works on every button.
2. Edit Home, See all: scroll the widgets, then tap one to open it.

---

## The new design: Home, Explore, My Library and Downloads (0.62.83, build 238)

Everything in builds 227 to 237, plus the changes below. Not on main until it's
approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51726235704/artifacts/17826931061
(expires Jan 24 2027)
UI tests: the page tour (real screenshots of every page) passed on iPhone for Home,
Edit Home, Explore and Downloads. The rest: see builds 239 and 240.

- **Home and Explore** open with one large picture that colors the page, with the
  other titles as small covers under it. Swipe the picture or tap a cover.
- **Home**: Continue watching and Continue reading share the picture. The buttons
  under it start the episode or chapter. Every widget is still there; the
  slider button opens Edit Home, a list to show, hide and arrange them.
- **Explore**: Anime and Manga & Novels are two words at the top. Filters, seasons,
  sources, feeds, Stacks and Customize Explore are in the "..." menu or on the page.
  "Explore design" there still offers the two other designs.
- **My Library** is a wall of covers in all four parts, titles and progress on the
  covers. The button at the bottom left changes the part, the words beside it the
  status. The button at the top right has everything else: covers per row, list,
  order, filters, what a cover shows, tools and settings.
- **Downloads** follows Home: the episode coming in is the picture, with its
  percentage, and finished episodes are grouped by show.
- **New**: a bell on upcoming episodes reminds you when one airs.
- Home and Explore pages that were already arranged keep their rows and order.

### Checklist

1. Home: swipe the picture, play an episode, open a chapter, tap the check mark.
2. Home, slider button: hide, move and add a widget, then Restore the default Home.
3. Explore, Anime: swipe past the last title, add one to your list, use the chips.
4. Explore, Manga & Novels: Search all sources, Create a feed, open a Stack.
5. My Library: all four parts, change status, search, open a series and go back.
6. My Library, top right button: covers per row, Show as a list, order, filters.
7. My Library, Local: continue reading, categories, Select, Import, Migrate.
8. Downloads: start, pause, resume and play one; open an MKV in another player.
9. The bell on an upcoming episode asks for notifications once and stays on.
10. Light appearance and another accent color still look right.

---

## Local without the search card (0.62.82, build 237)

Everything in builds 227 to 236, plus the change below. Not on main until it's
approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51669799890/artifacts/17802149974
UI tests: none rerun. The change only removes a card that no test uses.

- **My Library, Local**: the "Find your next story" card at the bottom is gone.
  Searching every installed source stays in Explore, Manga & Novels ("Search all
  sources") and on the Sources page.
- New designs for Explore and My Library are being drawn as mockups first, outside
  the app.

### Checklist

1. My Library, Local: no "Find your next story" card under the series, also with an
   empty category open.
2. Explore, Manga & Novels: "Search all sources" still opens the search.

---

## Temple Scan and the listed extensions (0.62.81, build 236)

Everything in builds 227 to 235, plus the changes below. Not on main until it's
approved. `main`'s extension tracker is merged in.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51650076764/artifacts/17796043960
(expires Jan 23 2027)
UI tests: all 20 passed on iPhone and iPad (runs 51655308545 and 51663631247). The
full-screen cover test needed a second run: a test helper went back too early on a
slow Mac, fixed in `NavigationTestSupport.swift`.

- **Temple Scan** opens its lists, search, series and chapters. If its website
  asks for a check, AniNext opens the website's own check page behind the app, or
  shows it with the Verify button.
- **Six more from the extension tracker's list** open lists, search and series:
  Crunchyroll Manga, Web of Comics, Rutoki, Catharsis World, Aedex and Sakura
  Mangás. The first three also open chapters.
- **Not readable**: Epsilon Scan and Soft Epsilon Scan draw their pages on a hidden
  Android screen and touch it, which an iPhone app has no equivalent for. Sakura
  Mangás' chapters need its web page kept open for the whole read, not supported
  yet. Catharsis World's and Aedex's chapters are untested.
- **Source card**: the three dots are gone and the whole card is one button. "Open
  [source] page" and "Remove link to MangaBaka" are in the sheet it opens.
- **The verifying bar names the source**: "Verifying Hiperdex and HotComics".
- Tested offline on made-up pages only, never on the real websites.

### Checklist

1. Temple Scan: Popular, search, open a series, read a chapter.
2. Search all sources with Temple Scan in it: results come in, or the bar says
   "Verifying Temple Scan" first.
3. Crunchyroll Manga, Web of Comics and Rutoki: search, open a series, read a
   chapter. Text on Rutoki's pages is drawn.
4. Catharsis World, Aedex and Sakura Mangás: search and open a series.
5. MangaFire, Comix and MangaCloud still work.
6. MangaBaka series page: no three dots. Tap the source card: "Open [source] page"
   and "Remove link to MangaBaka" are there.

---

## Websites verify by themselves (0.62.80, build 235)

Everything in builds 227 to 234, plus the changes below. Not on main until it's
approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51622721828/artifacts/17786519648
(expires Jan 23 2027)
UI tests (run 51635368783): both iPad groups and one iPhone group passed, 54 results.
The other iPhone group had 7 failures and 2 timeouts after its simulator began
stalling, and was cancelled at two hours. All nine passed on iPhone with build 236,
so it was the test machine.

- **MangaFire 1.6.45** works again. It stopped with "Missing support:
  okhttp3.Headers.getDate". Reading the date a website sends is now supported,
  and the extension's search, details, chapters and pages pass offline.
- **Website checks run by themselves**: when a source is stopped by a security
  check, AniNext opens the website behind the app, lets its check finish, keeps
  the session, closes it and asks the source again. A bar shows "Verifying
  websites · 0 of 2 done" with a button to stop. This works in Search all sources,
  a source's catalog, series pages, the reader, comparing sources and migrating.
- **Verify button as the fallback**: AniNext never taps or solves anything. If a
  check still waits after about 15 seconds, or the website asks again within 10
  minutes, the Verify button is offered as before. That page now closes by itself
  once the check is done.
- **Migrate series** lists "Websites to verify" with Verify and search-again
  buttons. Once verified, only that source is searched again, for every series.

### Checklist

1. MangaFire: Popular, search, open a series, read a chapter.
2. Search all sources with a source that asks for a check: the bar appears, and
   its results come in without a tap.
3. A website that wants a tap or a puzzle: Verify appears after about 15 seconds.
   Finish it, and the page closes by itself.
4. Migrate series: a blocked source shows under Websites to verify, and is
   searched again once verified.
5. Open a blocked source or series directly: it tries by itself first.
6. Tap the X on the bar: it stops, and Verify is there.

---

## Bar polish, linked marks and a new weekly widget (0.62.79, build 234)

Everything in builds 227 to 233, plus the changes below. Not on main until it's
approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51604824725/artifacts/17778986958
(expires Jan 23 2027)
UI tests: 80 of 87 passed on iPhone and iPad. None of the seven failures is an app
bug: two were a slow Mac, five came from three mistakes in the tests, fixed for build
235's run.

- **Series bar**: chapters read are a ring around the play symbol instead of a
  line cut off by the button's edge. Save, Link and the status each have their own
  soft capsule with room for the text ("Planned" for Plan to read), and chapters
  no longer show through or under the bar.
- **Linked or not, in a source's catalog**: a mint link circle beside the peach
  bookmark marks series linked to MangaBaka.
- **Source page of a linked series**: a mint "MangaBaka" button beside the source
  control opens the MangaBaka page.
- **Source control**: reads "Manage source" while the series has one source, and
  the source's name with a count once it has more. Tapping it opens the same sheet.
- **My Library → Saved is now Local**, and its heading "Local series".
- **Airing this week** has a new design, Day by day: tap a date to list what airs
  with times and countdowns. The earlier one is the Classic style in the widget's
  settings.

### Checklist

1. Open a series: the bar's ring, the status text and nothing showing under it.
2. Browse a source with a linked and an unlinked saved series. Only the linked
   one has the mint link mark.
3. Open the linked one and tap MangaBaka, then go back.
4. Open a series with one source: "Manage source". With several: name and count.
5. My Library shows Local.
6. Home: tap days in Airing this week. Long-press it, Change layout, Classic, and
   back to Day by day.

---

## Simpler series pages and automatic MangaBaka updates (0.62.78, build 233)

Everything in builds 227 to 232, plus the changes below. Not on main until it's
approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51594086521/artifacts/17773395693
(expires Jan 23 2027)
UI tests: see build 234, which includes this build.

- **One bar at the bottom of every series page**: read, then the bookmark. On a
  series linked to MangaBaka the bookmark shows its status and changes status,
  progress, score, automatic updates and categories. A source series that isn't
  linked gets Save and Link instead.
- **Linked series**: the checkmark button, the "Reading on" pill, the status row,
  the Status card and the second source row are gone. The "Reading from" card
  keeps its look; tapping it opens the sources sheet.
- **Source series that aren't linked**: the large Continue button, progress bar
  and "Sources & tracking" card are gone, the source is a small pill, and genres
  take one row.
- **Finishing a chapter updates MangaBaka** as soon as a series is linked. It was
  off by default for each series. Plan to read becomes Reading, and a series that
  isn't in the list is added as a private entry. Progress never goes back, and
  each series has its own off switch ("Update as I read").

### Checklist

1. Open a linked series. Nothing sits between the header and the tabs but badges
   and the story, and the bar stays in place on Chapters, More Info and Similar.
2. Tap play in the bar from More Info. The right chapter opens.
3. Tap the bookmark, change the status, and check it on MangaBaka.
4. Tap the "Reading from" card. Switch to another source and back.
5. Finish a chapter of a linked series. MangaBaka moves to it by itself.
6. Open a source series that isn't linked. Save and Link are in the bar.

---

## iPad sidebar keeps open pages (0.62.77, build 232)

Everything in builds 227 to 231, plus the change below, which only affects iPad.
Not on main until it's approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51523098316/artifacts/17742943991
(expires Jan 23 2027)
UI tests: every test that failed since 229 has now passed on iPhone and iPad.
On iPad, the account button's first tap timed out in two runs, each time as the
first test on a new simulator. It passed as the first test in a third run of the
same app code, with four more tests, so a slow simulator is likely but not proven.
`check-simulator.sh` now prints the app's state if a tap stalls again.

- **iPad sidebar.** Opening another tab and coming back keeps the page or search
  you left open. The button above it folds the sidebar to icons instead of hiding
  it, and that choice is remembered. In a narrow window (Split View, Slide Over)
  the app uses the tab bar.

### Checklist (iPad)

1. Search from Home, open My Library in the sidebar, go back to Home. The search
   and its results are still there.
2. Fold and unfold the sidebar. The icons still open each area.
3. Open the app fresh, go to Explore and tap the account button. It opens at once.
4. The lists under builds 231, 230 and 229 still apply.

---

## Reset theme and unlinking fixes (0.62.76, build 231)

Everything in builds 227 to 230, plus the fixes below. Not on main until it's
approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51506886024/artifacts/17737583483
(expires Jan 23 2027)
Replaced by build 232 on iPad; on iPhone the two are the same.
UI tests: Reset theme and unlinking a source passed on iPhone, unlinking also on
iPad. The iPad sidebar still lost open pages; fixed in 232.

- **Reset theme** (Settings, Appearance & layout) opened the "Background &
  cards" menu instead of resetting. It resets now.
- **Customize Explore.** "Customize shortcuts" and "Style and size" on a widget's
  row each act alone. They shared a row in the same way as Reset theme.
- **Unlinking a source** no longer closes the Sources sheet with a "Possible
  duplicate" alert about the series just unlinked. That alert also waits until
  any open sheet on the page is closed.
- **iPad sidebar.** Not fixed in this build: opening another tab from the sidebar
  still closes the page or search left open. The next build replaces the sidebar's
  container.

### Phone checklist

1. Settings, Appearance & layout: pick another accent and background, then tap
   Reset theme. The colors go back to the defaults and no menu opens.
2. Save a series, link another source to it, then unlink that source. The sheet
   stays open and no "Possible duplicate" alert appears.
3. The lists under builds 230 and 229 still apply.

---

## Shortcuts page fix (0.62.75, build 230)

Everything in build 229, plus the fix below. Not on main until it's approved.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51492954482/artifacts/17730884425
(expires Jan 23 2027). Replaced by build 231. Its UI tests found the bugs fixed
there; the shortcuts fix below passed on iPhone.

- **Quick access.** On "Choose and arrange shortcuts", adding, removing or
  moving a shortcut now shows right away. In 229 the change was saved, but the
  page didn't redraw until it was reopened.
- UI tests follow the new Home, Settings and Explore layouts.

### Phone checklist

1. Quick access, "Choose and arrange shortcuts": add, remove and move one. The
   page changes at once, and Home matches.
2. The list under build 229 still applies.

---

## Home redesign, edit mode and widget gallery (0.62.74, build 229)

One build with everything from 227 and 228 as well.

IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/51473521497/artifacts/17724470493
(expires Jan 23 2027). Replaced by build 230, which has the same features. Its
UI test jobs failed: one app bug, fixed in 230, and tests written for older
layouts.

- **Airing this week** keeps its layout and is still the default. Small
  touches: a day with several titles shows a card behind the first, covers
  load onto their own colour, and changes fade in.
- **Continue watching** opens with one large card for the latest show (still,
  progress, time left, Resume) and smaller cards after it. Carousel, grid and
  list are the other styles.
- **Continue reading** is a row of covers with chapter, page, progress, source
  and "3 new". It can also be featured, a grid or a condensed list.
- **Up next** is only what hasn't aired, with countdowns. **Catch up** is only
  what has, with the number waiting and a play button.
- **Headlines** and **Community** are lower and denser, with natural times.
  Community remembers This Season or My Shows.
- **Quick access** now holds what "Your companion" did: up to 12 shortcuts as
  icons, with or without names, in any order. Saved layouts carry over.
- **New widgets**, hidden until added: New chapters, and This week's activity.
- **Styles and sizes.** Most widgets have a style, Small, Medium or Large, and
  an exact number of titles. Discovery feeds gain a low cover strip.
- **Edit mode** has its own look: shorter widgets on a dotted page, with size,
  settings, drag handle and remove on each. A long press on any widget offers
  Edit, Change layout, Move and Remove.
- **Widget gallery** draws every widget with covers already on the device. Tap
  one to see it live and choose its style before adding it.
- **Header.** Greeting and date share a line, search is lower, and it moves to
  the bar once scrolled away. The top takes its color from the current series;
  that can be turned off.
- **iPad.** Smaller widgets sit side by side; each can be half or full width,
  and single column is still a setting.

### Phone checklist

1. Home opens with your old order, hidden widgets and pinned feeds intact, and
   Quick access has both your shortcuts and the old companion buttons.
2. Resume on the large watching card, and play on a smaller one, start the
   right episode. A reading cover reopens the right chapter and page.
3. Edit Home: drag two widgets, change a size, remove one, add it back from the
   gallery with another style. Close and reopen the app: all kept.
4. Long-press a widget: Edit, Change layout, Move and Remove each work.
5. Catch up and Up next don't list the same episode.
6. Scroll Home top to bottom quickly: smooth, no covers flashing.
7. Airing this week looks as it did.
8. Airplane mode, then reopen: Home still shows its saved content.
9. iPad, if you have it: widgets side by side, rotate, then Single column.

---

## Sources in one sheet, MangaBaka linking and searchable settings (0.62.73, build 228)

No IPA of its own: this is part of build 229.

- **Series header.** Genres wrap to two rows with "+N more". Other titles are
  one quiet line. Status and chapter count sit level with the bottom of the
  cover. The source is a full-width button with a line on how its linked
  sources compare.
- **One sources sheet.** Tapping the source opens it: comparison, then managing
  sources, then sharing read chapters. The highest chapter, most entries, most
  complete and newest release are separate labels. Repeated entries are
  counted. Sources that number chapters differently show counts and dates and
  say what can't be compared. Tapping a source reads from it. The preferred
  source, which the series opens with, is now a separate choice.
- **Icons.** The bookmark only means saving. Sources & tracking uses layers,
  and a pill says how the series stands with MangaBaka: not linked, linked, its
  list status, or a sync problem.
- **Titles.** Release notes ("RAW", "(Official)", chapter numbers) are left out
  of searches; the original stays an option. Other titles come out of the
  description. The same title chips are used for finding sources and for
  linking to MangaBaka, with "All titles" to search them together. On iOS 18, a
  title with no English name can be translated on the device, marked Automatic.
- **Linking to MangaBaka** ranks matches by titles, author, cover, year, type
  and status, says why, and always shows a comparison first. Linking, saving
  and adding to the reading list are separate. A source can be added beside
  the one already linked.
- **Blank page fixed.** A source's page could go blank after "Try next page",
  which the build 227 iPhone tests caught. The same layout is corrected on a
  stack's page, the MangaBaka library and My Library's All tab.
- **Settings** has seven categories and a search field that's always there. A
  result opens its page at the setting and highlights it. Reader preferences
  can be changed there too. Title placement is chosen from two sample cards,
  Below Cover and On Cover.

## Series page, chapter list, source search and card titles (0.62.72, build 227)

IPA link: https://github.com/goon-123/AnimeCompanion/actions/runs/51431131978/artifacts/17709376112

CI: the IPA compiled in run 51431131978 (commit 9f36fc0). Simulator tests are
still running.

Reader fixes first:

- **Hold to scroll reaches every speed.** Each hold stopped at 3×, or at the
  speed it started from if that was higher. It now covers 0.25× to 10×, and the
  speed shown is the speed used. "Speed up by sliding" Down or Up is in Reader
  settings.
- **Pausing auto-scroll doesn't open the controls.** A press of 0.2 seconds or
  more, or a touch that moves, only pauses. A short tap still opens them.
  Auto-scroll waits while the controls or settings are open, and goes on once
  they are put away. This changes build 226, which kept scrolling behind the
  controls.
- Closing the reader before its settings had loaded could save the defaults
  over them. It no longer saves until they have loaded.

Then the look:

- **Series page of an installed source.** The header takes its colour from the
  cover and fades into the page; colours are kept, so a page opens in its own.
  Title, other titles, credits and small genre chips sit beside the cover, with
  status, source and chapter count on one line. The main button says Start
  Reading, Continue Reading or Re-read, with the chapter as the smaller line.
  Save is the round button beside it. The synopsis is three lines with Read More.
- **Sources & tracking** is one card. Closed, it says whether the series is
  saved, linked and tracked. Open, it has linked sources, comparing, the
  MangaBaka link, list status and search. A linked source with newer chapters
  still shows while it's closed.
- **Chapter list.** One bar: total, unread, last update, search, order, sort and
  filter, bulk actions. Rows open the chapter; circles and play buttons are
  gone. A group is on the rows only when there is more than one. Touch and hold
  marks, bookmarks or starts selecting; the bar then holds the bulk actions.
- **Floating search** on installed sources, manga discovery and For You. It
  folds into an icon when scrolling down. Grid size and grid or list are in it.
- **Card titles**: Classic or Overlay, in Settings, Appearance & layout, in each
  tab's Display options and in every grid's size menu. One setting for all grids. Scores and dub badges move to the top of
  the cover in Overlay.

Not included: AniNext doesn't save manga chapters offline yet, so there is no
download action or mark in the chapter list.

Phone checks:

- [x] Hold and slide: up to 10× and back down to 0.25×, then the same with
  "Speed up by sliding" set to Up. Lift, hold again: same speed.
- [x] Auto-scroll: rest a finger on the page, lift. It pauses and goes on, and
  the controls stay hidden. A quick tap opens them and it waits.
- [x] Series pages with a bright, a dark and a black-and-white cover, in light
  and dark appearance: every line is easy to read.
- [x] A new series, a half-read one and a finished one: the button's words and
  the chapter it opens. Try one that starts at chapter 0.
- [ ] Open Sources & tracking: switch source, compare, link, check the list.
- [x] Touch and hold a chapter: each action. Select several, mark them read.
- [ ] A series with hundreds of chapters scrolls smoothly.
- [x] Browse a source: scroll, tap the search icon, search, open a title, go
  back. The search and place are kept.
- [ ] Overlay titles at 2, 3 and 5 per row in My Library, Explore, a source,
  search and Stacks. Close the app: still Overlay.

## Reader gestures and scroll speed (0.62.71, build 226)

IPA link: https://github.com/goon-123/AnimeCompanion/actions/runs/51313937706/artifacts/17656823326

CI: run 51313937706 (commit 2fc30da) passed. Later commits change only tests and
docs.

Reader UI tests ran on iPhone and iPad (runs 51293751158, 51313953773,
51314007873). Two iPad tests fail, and fail the same way on build 223 (run
51334575483): clearing the reading history, and selecting a saved series. Both
are the older iPad sidebar problem described under build 222.

What changed:

- **Swipe right anywhere to go back.** The reader only listened at the left
  edge. A clearly sideways drag from anywhere on the page now slides it away
  under the finger, and finishes on distance or a flick. A slanted drag
  scrolls. A zoomed page moves sideways instead, and its left edge still goes
  back. Sliders and buttons keep their own drags.
- **Slide while holding to change speed.** Down is faster, up is slower, and
  lifting stops. The same distance always doubles or halves the speed. A small
  label at the top shows the speed while it changes, with a tap in the hand at
  each level (Reader settings, "Haptic feedback"). The speed is remembered.
- **Auto-scroll waits instead of turning off.** A finger on the page or its
  controls, a zoom, an open menu or a sheet pauses it. It eases back to its
  speed after, once any flick has finished. A held finger during auto-scroll
  pauses; it doesn't start hold-to-scroll. Leaving the app still turns it off.
  The first 226 IPA stayed paused after a speed was picked in the menu; the IPA
  above doesn't.
- **Speeds are multiples**: 0.25× to 3×, and 4×, 6× and 10× so faster speeds
  used before are still there. 1× is 120 points a second. Hold and auto-scroll
  each have their own speed. A speed saved before keeps its exact pace and may
  show as an in-between number, such as 0.38× for the old default.

Phone checks:

- [ ] Swipe right from the middle, low and high on the page: back to the
  series. Start a swipe and pull back: the reader stays.
- [ ] Scroll fast, with your thumb at a slant: the reader never closes.
- [ ] Zoom in and drag right: the page moves.
- [ ] Hold, slide down and up: the speed follows smoothly; lift stops it.
  Close the app and check the speed was kept.
- [ ] With auto-scroll on: touch, drag to another place, let go. Open the
  speed menu and Reader settings. It carries on each time, without a jerk.
- [ ] Is 1× a comfortable pace?

---

## Choose categories when saving; publication status (0.62.70, build 225)

IPA link: https://github.com/goon-123/AnimeCompanion/actions/runs/51256600986/artifacts/17633618129

CI: run 51256600986 passed.

What changed:

- **Saving asks for categories.** "Save series" opens a sheet with every
  category, "Uncategorized", and a row to make a new one. Any number can be
  chosen; nothing is saved until Save. The series is in those categories in
  My Library as soon as it's saved. It works the same from an installed
  source, search, Explore and a MangaBaka page's chapters. Linking a source
  to MangaBaka saves it first, then asks. Keeping a possible duplicate as
  its own series asks too.
- **A saved series opens the same sheet**, with its categories chosen, to
  change them or remove it. The button used to remove the series at once.
- **Quick saving.** "Always save here without asking" on the sheet, or
  "New series" in the category editor and in Library defaults: ask or not,
  and which categories new series start in. It asks by default.
- **Source name shown twice.** Titles from an installed source used the
  source's name in place of a missing author and again in place of a
  missing status. They now show the source once with its publication status:
  "Weeb Central · Unknown", "Comix · Completed". The mistake was in the
  app's cards, not in what extensions send.
- **One publication status.** Extension numbers and MangaBaka words become
  one status with one label and colour on cards, lists, series pages,
  source comparison and filters. A missing one is "Unknown" in grey on
  source titles and series pages. MangaBaka's "Releasing" now reads
  "Ongoing". Lists of MangaBaka series still leave a missing status out,
  because it is filled in as they scroll. Your own reading status is
  separate and unchanged.

Phone checks:

- [ ] Save a new series: the sheet opens; pick two categories; it is in both
  in My Library right away.
- [ ] Make a category from the sheet; save another series as Uncategorized.
- [ ] Tap "Saved series": your categories are chosen; change one; remove one.
- [ ] Turn on "Always save here without asking", save a series, then turn
  asking back on in My Library, category Edit.
- [ ] Weeb Central's titles say "Weeb Central · Unknown" or a real status,
  never the name twice; Comix's say their status.

---

## Back returns to the page you came from; Comix and NumberFormat (0.62.69, build 224)

IPA link: https://github.com/goon-123/AnimeCompanion/actions/runs/51246368775/artifacts/17628689627

CI: run 51246368775 passed.
- Runtime, in the container: `bash scripts/test-manga-runtime.sh` passed
  (451 passed, 0 failed, 7 ignored); `cargo clippy --all-targets -D
  warnings` clean; the manga audit script tests pass.

What changed:

- **Back returns to the page you came from.** "Find a reading source",
  "Find manga / manhwa", a library title's "Continue reading" and "Change
  linked source", "Find it in your sources", genre tags, and the schedule
  buttons in News and on a dub page now open on the tab, iPad column or
  sheet they were tapped in. None of them switches tab, switches Explore
  between Anime and Manga, or clears what was open there. The cause was
  shared: these buttons emptied Explore's pages, set it to Manga and
  opened the search there, whichever page they were tapped on.
- **Every page can open every other page.** Each stack of pages knows all
  of the app's pages from one list (`App/AppRoutes.swift`), instead of each
  screen declaring some of them.
- **Pages keep their place when you come back.** A MangaBaka page opened
  from an anime's related titles was rebuilt on return, which lost its tab
  and scroll position. That page, an anime's Read section, a studio's
  anime, a discovery feed's extra pages, a manga's related anime and
  installed-source search results are now kept, and reload only when what
  they show changes or you refresh.
- **Comix.** The runtime has Java's NumberFormat: whole numbers, decimals,
  percent and currency, in the device's language, both writing and reading
  numbers. Comix 1.6.71 uses it to write a series' rating and follower
  counts. It comes from Keiyoushi's shared code: 550 of the 1,733 packages
  in the current catalog carry it, so series pages of those failed too.
  Browse, latest, search, a series in five device languages, its chapters,
  pages and a page image are tested on the real Comix package with owned
  data.
- **Runtime audit.** All 550 packages were run over six operations on
  owned test pages: no NumberFormat failures and no crashes. The other
  shared gaps found across the catalog are filled (Kotlin collections,
  math and text calls, Java buffers and checksums, Okio and OkHttp calls,
  and the WebView version check). Left out because one package each needs
  them: Crunchyroll Manga (Kotlin UUIDs), Rutoki (custom certificate
  checks) and Epsilon Scan (on-screen WebView drawing).

Not tested: the live Comix website (websites are never contacted from the
container), a real iPhone or iPad, and iOS 26.

Phone checks for this build:

1. Explore, Anime, a series, More Info, a manga under related titles, pick
   the More Info tab, "Find a reading source", then Back: the same
   MangaBaka page, tab and scroll position. Back again: the anime.
2. The same from My Library and from search, on iPhone and iPad.
3. Tap a genre tag on a series, then Back: the series.
4. Comix: browse, search, open a series, open a chapter.
5. MangaFire still opens a series and a chapter.

Still to confirm from build 223: Explore's cards on launch, "Auto" on one
line, Trending stacks without repeats, Tags in the feed editor, and
scrolling with many feeds.

## Stability and speed: cache-first Explore, MangaFire, Stacks, feed editor (0.62.68, build 223)

IPA link: https://github.com/goon-123/AnimeCompanion/actions/runs/50861416744/artifacts/17465894458

- CI on `main` (47f57d2): the IPA run 50861416744 passed (build, Core
  regressions, MangaBaka contracts, on-device runtime, startup cache,
  extension runtime and Safari), and so did the offline runtime
  regressions with pinned APKs (run 50861416839).
- CI on `claude/stability-223` (runs 50849882520, 50850828872,
  50851672678): Core regressions, MangaBaka contracts, the on-device
  runtime, startup cache and Safari jobs passed, and the app compiled
  for iPhone and iPad. The first run found one compile error, in the new
  Stacks paging tests (a test helper's page number had no default).
- Runtime, in the container: `bash scripts/test-manga-runtime.sh` 430
  passed, 0 failed, 6 ignored; `cargo clippy --all-targets -D warnings`
  clean; the manga audit script tests pass. With the new Duration code
  turned off, the new MangaFire 1.6.44 test fails with the reported
  error ("no method getInWholeSeconds-impl (J)J"), so the test reproduces
  it.
- UI tests and before/after numbers: see "UI tests" below.

How this was measured: the container has no Instruments, simulator or
Swift, so measurements are XCTest UI tests on CI simulators (iPhone 16
and 11-inch iPad Pro, iOS 18.5), run on the code before the fixes
(`claude/uitest-223-baseline`, run 50844679306) and after them
(`claude/uitest-223-after`, run 50852847320, with reruns of single tests
on `claude/uitest-223-tags`, `-tags2` and `-stacks`), on owned offline
fixtures. Simulator numbers compare only with each other, not with a
phone. The simulators report no hitch or frame-rate numbers for
scrolling (only its duration, which is the length of the swipes), so
the scroll measures are CPU time and memory over five rounds of five
fast swipes; stutter itself needs Instruments on a phone.

What changed, in the order it was built (one commit each):

- **Baseline tests and fixtures.** Ten UI tests reproduce the reports
  and measure scrolling (CPU time and memory) on pages with
  six feeds, a 400-series library and four overlapping pages of
  Trending stacks.
- **Explore opens with its cards.** The launch screen reads the saved
  catalogs, so Anime and Manga Explore draw them on the first frame,
  then refresh in the background and change only rows that came back
  different. A shelf that's still loading shows card-sized placeholders
  under its header, so nothing jumps. A failed refresh keeps what's
  shown; pull to refresh still says it failed. Saved responses are
  written in one batch, not one file rewrite per response, and the
  saved catalog is read off the main thread.
- **MangaFire.** The runtime has the rest of Kotlin's Duration functions
  (whole seconds, minutes, hours, days, conversions, arithmetic,
  infinity checks), which MangaFire 1.6.44 needs. Testing found a second
  runtime bug: an address without `?` gave an empty query instead of
  none, so MangaFire signed series and chapter requests wrong. Both are
  fixed in the shared runtime, for every source. A new offline test
  reads MangaFire 1.6.44 through browse, search, details, the encrypted
  chapter list and pages.
- **"Auto" on one line.** The titles-per-row button never wraps, on any
  page, at any text size. Stacks' count and filter labels stay on one
  line too.
- **Stacks, each once.** One pager for Featured, Trending, Top, New and
  Saved: one request at a time, each page once, each stack once, in
  MangaBaka's order. Refresh and switching lists drop late answers.
  Coming back keeps the pages you'd loaded and your place. The end comes
  from MangaBaka, not from stacks your content settings hide, and a
  server that keeps repeating itself stops after three pages. Cancelled
  requests never show an error.
- **Feed editor.** Tapping Tags no longer closes it. Every way in
  (Create a discovery feed, Save as feed, Customize Home and Explore, a
  feed's menu and page) opens the same editor through one presenter.
  Filters, genres and tags open inside the editor, and each choice goes
  straight to the draft; tags have search, select and deselect. Build
  one here and Open Discovery are separate rows. Cancel asks before
  throwing changes away, and a swipe down doesn't close an edited feed.
  A full feed list says so in the editor. New feeds show on Explore and
  Home at once.
- **Scrolling past feeds and stacks.** Details arriving for cards while
  scrolling redrew every screen that shows anything from MangaBaka; now
  only the cards that show them redraw. Each feed redraws only for its
  own results, the "leave out my library" filter is built once per
  library change instead of on every redraw of every feed, and a stack's
  cover collage draws as one layer.
- **Tests.** Three PolishedDesign tests (from build 222) were changed to
  follow today's screens; they still fail on both simulators (see UI
  tests).
- **After the IPA (tests only, no app change):** the feed editor tests
  find tags through search and look only at the editor, not the screen
  under the sheet; a runtime test flushes the batched MangaBaka cache
  before it starts a second session, as going to the background does.

Not changed: Stacks stay read-only (MangaBaka's public API has no way to
add, remove or reorder a stack's series), so feeds are the lists you
build. Still open from build 222: in the iPad sidebar layout with the
Home tab shown, Explore's floating search button does nothing and My
Library has no navigation bar.

UI tests (before: run 50844679306; after: runs 50852847320, 50869546438,
50885367206 and 50889100254; the after run stopped at its time limit,
after the scrolling tests for feeds and before the one for stacks, which
ran on its own):

| Test | iPhone before | iPhone after | iPad before | iPad after |
|---|---|---|---|---|
| Explore shelves never show a header without cards | failed (bare headers) | passed | passed | passed |
| Saved catalog on screen right after a relaunch | passed | passed | passed | passed |
| "Auto" on one line | failed (76 pt tall, two lines) | passed | passed | passed |
| Trending stacks: 65 stacks, no repeats, each page asked for once | failed (the count scrolled away with the old header) | passed | failed (same) | passed |
| Feed editor from the manager: tags search, select, deselect, save | stopped by a test bug | passed | stopped by a test bug | passed |
| Feed editor from Discovery's Save as feed | stopped by a test bug | passed | stopped by a test bug | passed |

The Swift manga runtime job passed before. On the IPA's code one test
failed: it opened a second MangaBaka client at once and expected the
saved catalog on disk, which is now written in one batch shortly after
the responses (and at once when the app goes to the background). With
the test flushing first, as the app does, all 150 pass.

Before the fix, tapping Tags did not close the editor on the
simulators either (the baseline got past Tags on both), so the reported
close is not reproduced there; the phone check below is what confirms
it. The three PolishedDesign tests from build 222 still fail on both
simulators, for test reasons listed in HANDOFF.md.

Scrolling, before → after (CPU time over five rounds of five fast
swipes, then the app's memory; averages of five rounds):

| Page | iPhone CPU | iPhone memory | iPad CPU | iPad memory |
|---|---|---|---|---|
| A feed's page | 7.94 → 7.72 s (−3%) | 136.1 → 130.2 MB (−4%) | 7.62 → 6.58 s (−14%) | 166.5 → 145.3 MB (−13%) |
| Home with six feeds | 5.30 → 5.85 s (+10%) | 63.5 → 63.7 MB (0%) | 7.04 → 7.06 s (0%) | 69.8 → 69.9 MB (0%) |
| Manga Explore with six feeds and a 400-series library | 9.93 → 10.40 s (+5%) | 142.2 → 137.3 MB (−3%) | 14.25 → 12.80 s (−10%) | 156.0 → 147.1 MB (−6%) |
| Trending stacks (65 stacks) | 9.83 → 7.47 s (−24%) | 127.4 → 128.1 MB (+1%) | 13.04 → 13.69 s (+5%) | 169.9 → 167.0 MB (−2%) |

What the numbers say: three clear drops, the iPhone's Trending stacks
(24% less CPU), and the iPad's feed page (14% less CPU, 13% less memory)
and Manga Explore (10% less CPU). The rest are small and go both ways
(iPhone Home +10%, iPad stacks +5%), about what two CI runners can
differ by; within one run the rounds vary by up to 4%. These numbers
don't show stutter itself; the phone check does.

Phone checks for this build:

1. Cold start (swipe the app away, open it): Anime Explore and Manga
   Explore show their cards on the first frame, with no headers on an
   empty page and nothing jumping when fresh results arrive. Try it in
   Airplane Mode too: the saved cards stay.
2. MangaFire: browse, search, open a series, open a chapter. No
   "Missing support" error. In Check the catalog, sources that failed
   on an earlier build are checked again (the runtime changed).
3. Stacks and every page with titles per row (Library, Discovery,
   feeds, Stacks): "Auto" is on one line, also at a large text size.
4. Stacks → Trending: scroll a long way down. No stack appears twice;
   pull to refresh and switch to Top and back: still no repeats, and
   coming back keeps your place.
5. Manga Explore → Create a discovery feed → Build one here → Genres,
   tags & status → Browse all genres & tags → Tags: search, pick two,
   remove one, go back. The editor is still open with your name and the
   tag; Save, and the feed shows on Explore without a relaunch. Do the
   same from Discovery's Save as feed. Cancel after a change asks first.
6. With several feeds pinned, scroll Manga Explore and Home quickly, and
   scroll a stack grid: no stutter.

## One design for series cards, layouts, covers and Stacks (0.62.67, build 222)

IPA link (with the fixes below, still build 222): https://github.com/goon-123/AnimeCompanion/actions/runs/50232147143/artifacts/17200030062

- CI on main for the fixes (run 50232147143, commit f38905a): every job
  passed. Core regressions 883 tests, 12 skipped, 0 failures.

First IPA: https://github.com/goon-123/AnimeCompanion/actions/runs/50110755132/artifacts/17147668837

- CI on main (run 50110755132): every job passed. Core regressions 883
  tests, 12 skipped, 0 failures (new `SeriesCollectionLayoutTests` and
  `MangaBakaStacksTests`). The Release build, the on-device runtime,
  startup cache, Safari and MangaBaka contract jobs passed too.
- CI on `claude/design-system` (run 50102493277): Core regressions,
  MangaBaka contracts, the on-device runtime, startup cache and Safari
  jobs passed, and the app compiled for iPhone and iPad. Earlier runs on
  the branch found and fixed five compile errors (a duplicate helper,
  two views whose initializer had become file-private, a CGFloat/Double
  ambiguity in the viewer and a corner radius call), a Linux import in
  the new Stacks tests and one Stacks decoding case.
- UI tests on the throwaway branch `claude/design-system-uitest`
  (runs 50104771018, 50136638438, 50157377143, 50183372492, 50198342434
  and 50208034248), iPhone 16 and 11-inch iPad Pro, iOS 18.5:
  - Passed on both: NativeVisualGallery (including swiping between
    pictures and pulling down to close), AppSmoke library layouts,
    DiscoveryFeeds, ExploreAndAddon, ExplorePresentation,
    LibraryCustomization, all four MangaBakaStacks tests,
    MangaBakaTracking, DiscoveryNavigation's Popular season test,
    PhaseTwoNavigation's rotate-then-genre test and PolishedDesign's
    three genre-tag tests (Library, Explore search, Explore grid).
  - AppSmoke's Explore at a glance passed on iPhone. IPadLayout passed
    on iPad in run 3 and failed in run 4 at My Library's "Library
    options" menu: the older iPad issue below, which shows when the Home
    tab is visible. AppSmoke's Explore at a glance fails on iPad for the
    same reason.
  - Three PolishedDesign tests fail on both devices in code build 222
    didn't change. None of the 60 dispatches back to December 15 had
    run them, so they had drifted; they need test fixes, not app fixes:
    - Featured and shelf genres: its scroll helper expects a navigation
      bar on Explore's main page, which has hidden it since November.
    - Airing details: two views are named `detail-countdown`.
    - Cinematic details: the page shows the series logo, not the text
      title the test looks for.
  - Test-only fixes along the way: tests follow build 222's screens and
    the iPad Back button; the Popular season test launches with a test
    flag so a fresh simulator doesn't open first-run setup; on iPad the
    genre page itself (only in Explore's stack) shows Explore is open.

Fixes after the first IPA (found by the UI tests):

- **Full-screen viewer, swiping between pictures.** Swiping sideways
  didn't change picture: the viewer's pull-down gesture blocked the
  page view's own swipe. The viewer now pages itself: swipe past about
  a fifth of the width, or flick; pull down to close; a zoomed picture
  pans instead.
- **Genre tags in Explore search results.** Tapping one left the search
  page on top with the genre page underneath. The genre page now opens
  on top, and Back returns to Explore.

Older iPad issue found (not from build 222, not fixed in it): in the
iPad sidebar layout with the Home tab shown, Explore's floating search
button does nothing, and My Library has no navigation bar, so its ⋯
menu (Display options, TorBox files, Account & settings) is missing.
With Home hidden both work. The sidebar layout hasn't changed since at
least December 3.

What changed, in the order it was built (one commit each):

- **Shared cards and controls.** Every page that lists series uses one
  grid, one list and one card shape:
  - Covers are 1 : 1.45. Under the cover each card reserves two title
    lines, its detail lines and a row of tags, whether or not a series
    has them, so cards in a grid line up. Long titles truncate.
  - What a card shows follows its width: cover and title when narrow
    (under 96 pt), one detail line up to 140 pt, then two lines and the
    genre or tag row. Larger text sizes raise those widths.
  - List rows share one height, thumbnail width, padding and footer row.
  - Dub marks, ratings, tracking statuses, progress, linked-source marks
    and upcoming episodes stay where they were on each card.
- **One layout control.** My Library's control is now everywhere: a
  segmented Grid / List control, and beside it, for the grid only, a
  button with the grid icon and the number per row. It's on My Library
  (All, Anime, Manga & Novels, Saved), Anime Explore's browse pages,
  Manga Discovery, discovery feeds, MangaBaka recommendations, installed
  source catalogs (new list view), Explore search results and Stacks.
- **Titles per row.** Choices run from 2 up to what fits the window
  (at most 10; covers never get narrower than 64 pt, or 150 pt at the
  largest text sizes), so landscape and iPad offer more. Pinch a grid to
  change it. Each page remembers its own layout and count, separately for
  phone-width and iPad-width windows; switching doesn't reload content.
  Older settings are copied over once. Display options list every
  page's count; the old "entries per row" and "maximum grid poster
  width" settings give way to the shared cover size used by Automatic.
- **Full-screen covers.** Tap the cover on a source's series page, a
  MangaBaka series page (saved, linked or found in Explore) or an
  AniList page. The viewer shows the copy already on screen at once,
  loads the largest version, and keeps the smaller one with a Retry if
  the large one fails. Pinch, double-tap and drag to zoom; swipe down or
  Close to leave; tap to hide the controls. A linked series swipes
  between its MangaBaka cover and each source's cover.
- **Saved series in My Library.** A Saved section joins All, Anime and
  Manga & Novels, with everything Saved series had: categories, search,
  sort, filters, grid or list, selection and bulk actions, linking,
  migration, tracking checks and backup import. Saved stays separate
  from what AniList and MangaBaka track; nothing was moved or copied, so
  no data changes.
- **Manga Explore is for discovering.** Its "Your sources" row offers
  Installed sources and Search all sources, plus a link to saved series
  in My Library. The ⋯ menus offer Search all sources and MangaBaka
  Stacks.
- **MangaBaka Stacks.** Lists of series curated by MangaBaka's readers
  and staff:
  - A Stacks row under Your sources (featured stacks, or trending ones)
    with fanned cover collages.
  - A browser with Featured, Trending, Top, New and Saved, in grid or
    list.
  - A stack page: curator, counts, description, how many of its series
    are in your MangaBaka list, a filter for those in or not in it, the
    series in the stack's order with the curator's notes, and Save, Open
    on MangaBaka and Share.
  - "In stacks" on a MangaBaka series page's Similar tab.
  - Saving keeps a stack on this device (and in backups and device
    sync): MangaBaka's sign-in doesn't allow saving stacks to the
    account. Voting and following are on the website.
- **Final audit.** Search all sources keeps its shelf per source; its
  cards now keep one size whether or not a chapter count has loaded.

Not changed on purpose: Home and Explore shelves, feed previews and
stack cards keep their own looks; global search stays a shelf per
source.

Phone checks for this build:

1. My Library, each section (All, Anime, Manga & Novels, Saved): switch
   Grid and List, change the number per row, rotate, relaunch. Each
   section keeps its own choice; cards in a row are one height whatever
   the title length or missing details.
2. Saved section: categories, search, sort, filters, selection and bulk
   actions, linking, migration, the tracking check and backup import all
   work as they did in Manga Explore; nothing is missing from your
   saved series.
3. Anime Explore browse pages, Manga Discovery, a discovery feed,
   recommendations, an installed source's catalog and Explore search:
   the same Grid/List control and per-row button; dub marks, ratings,
   statuses and progress still show.
4. Tap a cover on a source's series page and on a MangaBaka page:
   zoom, pan, double-tap, swipe down to close, and swipe between the
   MangaBaka and source covers of a linked series. Offline, the cover
   already on screen stays visible.
5. Manga Explore: the Stacks row, a stack page, Save, the Saved shelf
   after a relaunch, and "In stacks" on a series' Similar tab.
6. Search all sources: cards in each source's shelf are one size.
7. Full-screen viewer (an anime's artwork gallery and a linked series'
   covers): swipe sideways between pictures; pull down to close; when
   zoomed in, dragging pans the picture instead of changing it.
8. Explore search: search a title, tap a genre tag on a result. The
   genre page opens on top with that genre selected, and Back returns
   to Explore.

## Discovery feeds and the chapter list toolbar (0.62.66, build 221)

IPA link: https://github.com/goon-123/AnimeCompanion/actions/runs/50006937343/artifacts/17094469553

- CI on main (run 50006937343): every job passed. Core regressions 866
  tests, 12 skipped, 0 failures (new `DiscoveryFeedTests` and
  `ChapterListTests`). The Release build, the on-device runtime, startup
  cache, Safari and MangaBaka contract jobs passed too. The run before it
  (49995329916) also passed; this one adds the episode list's accessibility
  fix (see below).
- UI tests on fixtures, iPhone and iPad (throwaway branch
  `claude/discovery-feeds-uitest`):
  - Run 49986269653: `ChapterListToolbarUITests` 2 of 2 passed on both
    devices (one iPhone first try missed a count while typing and passed
    on the retry; the wait is longer now). `DiscoveryFeedsUITests` failed
    on both at a step for an Explore design picker that no longer exists;
    the test now opens Manga Explore the current way.
  - Run 49995320488: both chapter toolbar tests and the feed manager test
    passed on both devices. Two failed on both:
    - Saving a feed: the test typed after the suggested name, and didn't
      scroll to the display styles, which only load when they're near the
      screen. Test fixes.
    - The episode toolbar: its search field couldn't be found, because
      the episode section's accessibility tag replaced the field's own.
      Fixed in the app (no visible change).
  - Run 50006970595, those two: the episode toolbar test passed on
    iPhone. Saving a feed got through Explore, Home and View all, then
    looked for the drag handle as a button (it's an image). The iPad job
    hit its time limit on the slow first test, before any results.
  - Run 50024009049, those two again (Home and Explore now scrolled
    directly): on iPad the episode test passed on its retry (the first
    try waited too briefly for the search to close), and saving a feed
    went back with Show Sidebar instead of Back. The iPhone simulator
    stopped responding as its first test launched the app (no output for
    two hours) and the job was cut off; the same tests passed in the
    other runs.
  - Run 50044855913 (second throwaway branch
    `claude/discovery-feeds-uitest2`): on iPhone both passed (the feed
    test in 5½ minutes, down from 12). On iPad the episode test passed;
    saving a feed got through Explore, then switching to the Home tab
    left the iPad sidebar sliding in over Home's bar (see HANDOFF.md). The
    test now reaches Home by relaunching, which also checks the saved pin.
  - Run 50053589378, those two again: both passed on iPhone and on iPad,
    on the first try.

  So every new UI test has passed on both devices: the chapter arrow,
  filters, group priority, sticky bar and memory test, the Sort tab and
  search test, and the feed manager test in run 49995320488; the episode
  toolbar test and saving, pinning and opening a feed in run 50053589378.
  The app hasn't changed since the IPA's commit; later commits only touch
  UI tests and these notes.

- **Discovery feeds.** In Manga Discovery, pick genres, tags, exclusions,
  a format, a status and a sort, then tap Save as feed (the toolbar
  button, or the one under the filters). The editor shows a live preview
  of the feed as it will look, with:
  - a name (suggested from the filters);
  - an icon (24 choices) and an accent colour (10, named so they suit
    every theme);
  - a display style: Carousel, Grid, Featured card (a cover collage on
    a soft gradient) or Compact card (one slim row);
  - where it's pinned: Home, Manga Explore or both;
  - "Leave out my library", which hides series you've saved or have in
    your MangaBaka list.

  Genres, tags and status can be changed from the editor too.
- **On Home and Explore.** A pinned feed shows its icon, name, a few
  genre and tag chips and View all. View all opens the whole feed with
  its filters and sort applied, loading more as you scroll. A feed's
  touch-and-hold menu has View all, Edit feed, Refresh, Display (the four
  styles) and All feeds.
- **Placement.** Pinned feeds are part of the existing customization:
  - Customize Home lists them with the widgets. Each feed has a toggle
    to unpin it, a Display picker, and drag to move it between widgets.
    "Pin a discovery feed" and the widget picker's Discovery feeds
    section add one; "New discovery feed" creates one pinned to Home.
  - Customize Explore (Manga, and both mixed Explore designs) works the
    same way, with "Add a discovery feed".
- **Managing feeds.** Manga Explore has a row of feed shortcuts with
  Manage feeds at the end, and Explore's ⋯ menu has Discovery feeds in
  every Explore design. The Discovery feeds page can:
  - favourite feeds (favourites stay at the top) and drag to reorder;
  - edit, rename, duplicate and delete, with a confirmation before
    deleting;
  - pin to Home or Explore;
  - add the ready-made feeds under Try one. Hidden Gems and Recently
    Released Manhwa are always offered. Power & Progression and Dark
    Fantasy are offered when MangaBaka has their tags.

  Deleting a feed takes it off Home and Explore and leaves your library
  as it is.
- **Fresh but fast.** A feed's last results are kept on the phone and
  shown at once, covers included, while newer results load in the
  background. Results older than 30 minutes refresh when the feed is
  shown. Pull to refresh on Home, on Explore or on a feed's page reloads
  them. Offline, a feed keeps its last results and its page says what
  went wrong, with Try again. A feed with no matches says so and offers
  Edit feed.
- **Backups.** Feeds, their pins and the chapter and episode settings
  below are part of AniNext backups and device sync.
- **Chapter list toolbar.** Above every chapter list there's now a slim
  bar. On the left it shows how many chapters there are, how many
  scanlation groups (when there's more than one) and how many are shown
  when a filter or search narrows the list. On the right are three
  buttons:
  - Search the chapter list.
  - An arrow that reverses the order at once. It points up for
    ascending and down for descending, and keeps the sort you chose
    (lowest or highest chapter number, oldest or newest upload, A to Z
    or Z to A).
  - Sort and filter, with a dot when a filter is on.

  The bar sticks below the navigation bar while you scroll long lists.
- **Sort and filter sheet.** Two tabs, and every change applies at once.
  - **Filter:** unread or read, bookmarked, downloaded and scanlation
    groups. Downloaded is shown greyed out: AniNext doesn't save manga
    chapters for offline reading yet.
  - **Sort:** chapter number, source order, upload date or chapter name.
    Tapping the chosen sort again reverses it.
  - **Defaults:** Use as default for new series; Apply to all series
    (after a confirmation); and Reset.
- **Scanlation groups.** When a series has several groups, the sheet
  lists each one with its chapter count.
  - **Filter mode** hides the groups you turn off.
  - **Priority mode** lets you drag groups into your preferred order.
    Each chapter then shows once, from the highest-ranked group that has
    it, with the next group filling any gaps. A "+N" pill on the chapter
    (and Other versions in its touch-and-hold menu) opens the other
    groups' versions. Reading the next chapter follows the same order.
- **Remembered per series.** Sorting, filters and group choices are kept
  for each series. They survive restarts, going back and forth, and
  refreshing the source. Series you haven't changed use your defaults,
  and the old Newest first setting becomes the default direction.
  Reading progress, bookmarks, links and tracking aren't touched. This
  works the same on source pages, MangaBaka-linked pages and novels
  (they use the same series page).
- **Show current chapter** (⋯ above the list) still finds your chapter
  when a filter hides it. It pauses the filters, without changing them,
  and says so with a tap to turn them back on.
- **Anime episodes** get the same bar: search, an arrow that flips
  oldest or newest first (now remembered for each anime), and a sheet
  with All, Unwatched or Watched, the order, and Make default.

Phone checks

1. Explore → Manga → Discovery: pick two genres, a tag, exclude another
   tag and choose a sort. Tap Save as feed. While you change the name,
   icon, colour and style, the preview changes with them. Turn on Home
   as well as Manga Explore and Save. The feed is on Manga Explore and
   on Home. View all opens the full list with the same filters and sort
   (check the chips at the top), and more load as you scroll.
2. Touch and hold the feed → Display: try Carousel, Grid, Featured card
   and Compact card, on Home and on Explore. Check the colour in light
   and dark mode and in another theme, and on iPad.
3. Explore's feed shortcuts → Manage feeds. Under Try one, add Hidden
   Gems and Recently Released Manhwa. Star one: it moves to Favorites.
   Drag to reorder, swipe to Duplicate and Delete (it asks first), and
   touch and hold → Rename.
4. Home → ⋯ → Customize. The feed is listed with the widgets: drag it
   above a widget, change its Display, then turn it off (it's unpinned
   from Home only). Pin a discovery feed brings it back. Do the same in
   Customize Explore (Add a discovery feed).
5. Edit a feed and turn on Leave out my library: series you've saved
   disappear from it.
6. Pull to refresh on Home: pinned feeds reload. Turn on airplane mode
   and reopen the app: feeds still show their covers. A feed's page says
   it couldn't load, with Try again. Give a feed filters that match
   nothing: it says No series yet with Edit feed.
7. Open a long series (100+ chapters). The bar above the list shows the
   chapter count, and the group count when there are several groups.
   Tap the arrow: the order flips at once, with a light tap, and the
   arrow turns. Scroll down: the bar stays at the top, below the title
   bar. Try a MangaBaka-linked page and a series opened from Saved.
8. Tap the filter button. Unread only: a dot appears on the button and
   "N shown" on the left. Try Read, Bookmarked, and every sort on the
   Sort tab (tap the chosen one again to flip it). Downloaded is greyed
   out. Reset brings back your defaults.
9. A series with several scanlation groups: in Filter mode, each group
   is listed with its count, and turning one off hides its chapters.
   Switch to Priority and drag a group to the top. Each chapter shows
   once; where your top group skipped a chapter, another group's version
   shows. "+1" on a chapter opens the other versions. Read a chapter and
   go to the next one: it follows your ranking.
10. Change the sort on one series, then open another: it still uses your
    defaults. Use as default for new series and Apply to all series
    (confirm) change the others. Close the app completely and reopen:
    every series keeps its settings. Pull to refresh the series: still
    the same, and read marks and bookmarks are unchanged.
11. Filter to Unread, then ⋯ → Show current chapter on a series whose
    current chapter is read. The list jumps to it with "Filters are off
    to show your current chapter"; tap that to turn them back on.
12. Search icon: type a chapter number. "N shown" updates; tap the icon
    again to close and clear the search.
13. An anime page: Episodes has the same bar. Flip the arrow, leave, and
    come back: still flipped for that anime only. The filter sheet
    offers All, Unwatched and Watched, the order and Make default.
14. A light novel from a source has the same chapter bar.
15. On an iPad in portrait, go from Manga Explore to Home with the tab
    bar at the top: Home's ⋯ button should be there. (On the test
    simulator the sidebar slid in over Home's bar.)
16. Then build 220's checks below (1 to 9).
17. Build 219: linked versus tracked and the MangaBaka list check (1 to
    7).
18. Build 218: Explore badges, status colours and the dub filter (1 to 6).
19. Build 217: touch and hold, selection, duplicate matching (1 to 6).
20. Build 216: covers, offline covers, pull to refresh.
21. Build 215: linked sources and duplicates (1 to 8).
22. Build 214: All tab look, manga score and status, For you values,
    backup picker.
23. Build 213: import preview, re-import, Undo, installing a source, titles
    per row and pinch.
24. Build 212: Saved series grid, categories and the linked mark.
25. Build 210: the reader bugs in KNOWN_BUGS.md.

## Search all sources, series migration and the in-app browser (0.62.65, build 220)

IPA link: https://github.com/goon-123/AnimeCompanion/actions/runs/49969384616/artifacts/17080933094

- CI on main (run 49969384616): every job passed. Core regressions 853
  tests, 12 skipped, 0 failures (9 new `MangaMigrationTests`); the Release
  build, the on-device runtime, startup cache, Safari and MangaBaka
  contract jobs passed.
- UI tests on fixtures (throwaway branch `claude/series-migration-uitest`):
  `SeriesMigrationUITests` 4 of 4 passed on iPad and on iPhone (migrate
  from a series page, search all sources with compare, link and undo, the
  in-app browser, bulk migration with undo). In the same run
  `WebtoonReaderUITests` passed 7 of 10 on both devices; the other 3 failed
  because of two test-side problems (see HANDOFF.md). After the fixes those
  3 passed on both devices (run 49969312267, branch
  `claude/reader-fix-uitest`). A comparison run of the 3 on the previous
  main was cancelled to free a runner for this build.

- **Source menu on series pages.** The source's name under a series'
  title is now a button. It opens everything about sources in one place:
  Search all sources, Linked sources (when there are several), Link with a
  saved series, Migrate to another source, and a Web section with Open in
  WebView, Another source's website, Open MangaBaka page (when linked) and
  Share series. The ⋯ menu has the same items under Source; "Open source
  website" there is now called "Website check and sign-in", because
  that's what it is for.
- **Search all sources from any series page**, saved or not. It searches
  every installed source that's turned on, starting with the series'
  title; its alternative and translated titles are chips under the search
  field. Each source's closest title comes first, marked Best match or
  Possible match, with its chapter count; your own source's entry says
  This series. Tapping a result opens Compare sources instead of the
  series page.
- **Compare sources.** The series and the other source's title side by
  side: covers, titles, source and language, author, status, chapter
  count, latest chapter and how many you've read; why they look like the
  same series (same title, same author, same cover...); and what would
  come along. For a saved series: Replace [source] or Link as another
  source, each after a confirmation, and Undo right after. Open series and
  Website are always there.
- **Migrate series.** Saved series → grid menu → Migrate series…, a
  series' touch-and-hold menu, the selection bar's ⋯, or a series page's
  Source menu. Choose series one by one, Select all by source, or check
  which sources still work first (Check which sources still work loads
  each one quietly and only reports: series whose source failed, wants a
  website check, isn't installed or is turned off are listed under Needs
  attention; nothing moves by itself). Find replacements searches your
  other sources one series at a time with the title, then up to two other
  titles. A likely match whose chapters all line up is ready to move; the
  rest wait under Check these or No replacement yet. Open one to see it
  side by side, pick another match, search with another title, include
  it, and choose Replace or Link for that series. Migrate asks first,
  shows progress, then Moved, To review and Failed counts, with Undo
  migration for the whole batch.
- **What moves.** Read chapters (matched by chapter number), bookmarks,
  where you were reading, saved state, categories, the MangaBaka link and
  its automatic progress setting. Replace keeps the old source's progress
  on the phone, unsaved; Link keeps it linked and opens the new source
  first. Chapters the new source doesn't list keep their marks on the old
  source and the series is marked to review. When chapter numbers don't
  line up (one source numbers per volume), read chapters stay where they
  are. After a move from a series page, the page switches to the new
  source.
- **In-app browser.** Open in WebView opens the series' page on its
  source's website inside AniNext, signed in with the session you
  verified for that source. Open MangaBaka page opens the MangaBaka page
  the same way. A bar at the top says which it is ("[Source] website" or
  "MangaBaka page") and its address. Back, Forward, Reload, Share and Open
  in Safari are at the bottom; Done closes it and leaves the page you
  came from as it was. Only secure public pages open inside it; any other
  link offers Open in Safari.
- **MangaBaka series pages.** ⋯ → Web: Open MangaBaka page, Open [source]
  website and Another source's website; ⋯ → Reading source: Search all
  sources and Migrate to another source.
- A reading position with no page count (an imported or moved one) no
  longer reads "Page 1 of 0".

Phone checks

1. Open a saved series from a source. The source's name under the title
   has a ▾: tap it and check the menu (Search all sources, Link, Migrate,
   Open in WebView, Share series). ⋯ → Source shows the same.
2. Open a series you haven't saved, then Source → Search all sources. The
   title is filled in, other titles are chips, each source's closest
   match comes first with Best match and a chapter count, and your source
   says This series. Tap another source's match: Compare sources opens
   side by side and says to save the series to link or move it.
3. On a saved series: Source → Search all sources → a match → Link as
   another source → confirm. The page says Linked [source]; Undo puts it
   back. Then Replace [source] → confirm: "Now reading on [source]".
4. Source → Migrate to another source… on a saved series you've read a
   few chapters of. It searches by itself; Migrate 1 series → confirm →
   Done. The page now shows the new source, still saved, with the same
   read chapters, bookmarks and categories, and Continue picks up where
   you were.
5. Saved series → grid menu → Migrate series… → Check which sources still
   work. Turn on airplane mode first once: sources that can't load are
   listed under Needs attention with "may come back on its own", and
   nothing moves.
6. Select several series from one source (Select all) → Find replacements
   → open one, try another match and Search with another title →
   Migrate → confirm. Check the Moved / To review / Failed counts, then
   Undo migration: everything is back on the old source.
7. A series with automatic MangaBaka progress: migrate it (Replace), read
   a chapter on the new source, and check MangaBaka updated.
8. Source → Open in WebView: the bar says "[Source] website". Back,
   Forward, Reload, Share and Open in Safari work; Done returns to the
   same page, and Back on the series page still goes where it did. For a
   linked series try Another source's website and Open MangaBaka page
   (the bar says MangaBaka page). Try a site you verified: it's signed
   in.
9. On iPad, the browser and the migration page open as large sheets and
   Compare sources fits side by side.
10. Then the build 219 checks below (1 to 7).
11. Build 218: Explore badges, status colours and the dub filter (1 to 6).
12. Build 217: touch and hold, selection, duplicate matching (1 to 6).
13. Build 216: covers, offline covers, pull to refresh.
14. Build 215: linked sources and duplicates (1 to 8).
15. Build 214: All tab look, manga score and status, For you values,
    backup picker.
16. Build 213: import preview, re-import, Undo, installing a source, titles
    per row and pinch.
17. Build 212: Saved series grid, categories and the linked mark.
18. Build 210: the reader bugs in KNOWN_BUGS.md.

## MangaBaka: linked versus tracked, list check, source navigation (0.62.64, build 219)

[Unsigned IPA for build 219](https://github.com/goon-123/AnimeCompanion/actions/runs/49918742417/artifacts/17056777454)

- CI on main (run 49918742417): Core regressions 844 tests, 12 skipped, 0
  failures (6 new `MangaBakaTrackingTests`); on-device runtime, Safari,
  startup cache and MangaBaka contracts passed; IPA built.
- UI tests on fixtures (throwaway branch `claude/mangabaka-tracking-uitest`,
  run 49907984569): `MangaBakaTrackingUITests` 3 of 3 passed on iPhone and
  iPad (cards say linked or tracked, the filter, the check adds only the
  chosen series after confirming, Open [source] page opens on top and Back
  returns in order). The Explore list and grid test passed on iPad in the
  same run and on iPhone in run 49930838611 (the test now scrolls the
  filter chips: build 218's Dub chip pushed Airing status past the iPhone
  screen edge).
- Found by these tests and fixed: an identifier on a panel replaced the
  identifiers of everything inside it. It hid the anime Information panel's
  dub schedule link (why build 218's See all step failed: the dub data was
  right), and every control in a manga page's action block. Status rows
  with a button now keep the button as its own element for VoiceOver.

- **Linked isn't the same as tracked.** A link only says which MangaBaka
  series a saved series is. The app now keeps your MangaBaka reading list
  (checked when you open Saved series, at most every 6 hours, and kept on
  the phone) and shows the difference on every card: a mint link means
  linked only; a status symbol in the status colour (yellow Reading, green
  Completed, blue Plan to read, orange Paused, red Dropped) means it's in
  your list. Under the cover: "Reading · Ch. 12" or "Not in MangaBaka
  list". An orange mark means the last progress sync failed.
- **Check MangaBaka list.** Saved series → grid menu → Check MangaBaka
  list, or the notice above the grid ("N linked series aren't in your
  MangaBaka list"). It reads your whole list and shows how many saved
  series are in it, linked but not in it, not linked, or linked with
  another account. Pick series one by one or Select all, choose Automatic
  (Reading if you've started it here, otherwise Plan to read) or a status,
  and keep Private entries on or off. Each row says what it will be added
  as; Add asks first. Each series is read again before adding, so one
  already in your list is left exactly as it is. Only the status and the
  last whole chapter finished on the phone are sent: no ratings or notes.
  A sign-in or connection problem stops the run with the reason, Reconnect
  and Try the rest again; failures can be retried.
- **Filters.** Saved series' filter menu adds "In MangaBaka list" and
  "Linked, not in list".
- **Status card on series pages.** The source page and the MangaBaka page
  of a saved series have a Status card: one line closed ("Saved · 2
  sources · Reading · Synced"), and open: saved on this device, sources,
  MangaBaka link, reading list (status and chapter, or Add to list, or
  Check), and progress sync (automatic or manual, last chapter sent, and
  Retry when it failed).
- **Open [source] page opens the source.** From a linked series' MangaBaka
  page, Open [source] page now opens on top, and Back returns to the
  MangaBaka page, then to the list. Every series and source page in the
  app now opens the same way, from Saved, Home, history, the source lists
  and search.
- **Import wording.** The Tachimanga import says links don't add series to
  your MangaBaka list.

Phone checks

1. Saved series: series in your MangaBaka list show a coloured status
   symbol in the corner; linked series that aren't show only the mint link
   and "Not in MangaBaka list" under the cover (turn on Show source and
   unread if the line is hidden).
2. The notice above the grid counts the linked series missing from your
   list. Filter → "Linked, not in list" shows exactly those.
3. Tap the notice (or grid menu → Check MangaBaka list). Check the counts.
   Select two series, see what each will be added as, tap Add, confirm.
   They show "Added as …" and move to In your list. On MangaBaka's site
   they're there, private, with the status shown.
4. Turn on airplane mode and try to add one: the run stops and says
   MangaBaka can't be reached; nothing else changes. Turn it off and Try
   the rest again.
5. Open a linked series from Saved → ⋯ → Open [source] page: the source
   page opens on top. Back returns to the MangaBaka page, Back again to
   Saved. Try it with a series linked to two sources, and from Home's
   Continue reading and from reading history.
6. Open a series page and tap Status: the rows match the card. For a
   linked series not in your list, Add to list asks first, then shows its
   status.
7. Read a chapter of a series with automatic progress on: Status says
   Synced with the chapter. If it fails (airplane mode), the card shows the
   orange mark and Retry.
8. Then the build 218 checks below (1 to 6).
9. Build 217: touch and hold, selection, duplicate matching (1 to 6).
10. Build 216: covers, offline covers, pull to refresh.
11. Build 215: linked sources and duplicates (1 to 8).
12. Build 214: All tab look, manga score and status, For you values,
    backup picker.
13. Build 213: import preview, re-import, Undo, installing a source, titles
    per row and pinch.
14. Build 212: Saved series grid, categories and the linked mark.
15. Build 210: the reader bugs in KNOWN_BUGS.md.

## Status colours, Explore badges and the dub filter (0.62.63, build 218)

[Unsigned IPA for build 218](https://github.com/goon-123/AnimeCompanion/actions/runs/49805057312/artifacts/17007245759)

[CI on main](https://github.com/goon-123/AnimeCompanion/actions/runs/49805057312) passed. Core ran 838 tests, 12 skipped, 0 failures,
including the 5 new status tests. In the iPhone and iPad simulators the
new Explore dub filter test passes (header button, the bar that says
what's on, Clear), and so do the shelf badge and featured card tests.
Two older Explore tests no longer matched Explore's layout (no navigation
bar, the header search opening the all-catalog search, the dub count on
its own page) and were updated. The See all test passes its list checks
on both (Watching and Completed, DUB, genres, no false airing marks); its
last step, the dub count on the English dub page, is waiting for a re-run
because GitHub had no Intel Mac runner free. (Update in build 219: the
re-run couldn't find the dub schedule link because the Information panel's
identifier hid it. With that fixed, the whole test passes on iPhone and
iPad.)

- **One set of status colours.** Watching is yellow, Completed green and
  Dropped red, with Paused orange and Planning blue, everywhere a series
  appears: Explore, search, My Library and series details. Manga and
  novels use the same colours (Reading is yellow). In light mode the
  colours are a shade darker so small text stays readable.
- **My Library shows the status too.** With the All filter on, each card
  shows its status. The status filters have a coloured dot, and the All,
  Anime and Manga & Novels tabs share one filter-chip style.
- **Series details.** The status on the watchlist strip, under the hero
  and on the tracking menu uses the same colour and icon.
- **DUB and rating badges in Explore.** Explore's shelves, Top 10, See all
  lists, search, Home's trending shelves and related series show the same
  poster badges as My Library: DUB above the AniList rating at the bottom
  right, the green airing dot at the top left. Grid cards use My Library's
  grid size and list rows and shelves its list size. The line of text that
  repeated them below Explore's posters is gone.
- **Dub filter in Explore.** A filter button in Explore's header (filled
  while a filter is on), and Dub filters, Browse seasons and Display
  options in its ⋯ menu. While a filter is on, a bar above the shelves
  says which, with Clear. The filter applies to every shelf, Top 10 and
  See all list, together with each list's own filters and sort.

Phone checks

1. Explore: posters show DUB and the star rating at the bottom right, the
   same as My Library. Check a shelf, Top 10 and a See all list (List and
   Grid).
2. Set one anime to Dropped and one to Paused on AniList. In Explore and
   search their status is red and orange; Watching is yellow, Completed
   green.
3. My Library → Anime → All: each card shows its status in the same
   colours. Pick one status: the cards leave it out. The status chips have
   coloured dots. Check the All tab too.
4. Open a Watching, a Completed and a Dropped series: the status in the
   details uses the same colour.
5. Explore: tap the filter button in the header, choose Dub available,
   Done. The bar above the shelves says "Dub available"; the shelves only
   show dubbed titles. Open a See all list: it's filtered too, and its
   genre and sort still work. Tap Clear.
6. Light mode: the status colours are readable.
7. Then the build 217 checks below (1 to 6).
8. Build 216: covers, offline covers, pull to refresh.
9. Build 215: linked sources and duplicates (1 to 8).
10. Build 214: All tab look, manga score and status, For you values,
    backup picker.
11. Build 213: import preview, re-import, Undo, installing a source, titles
    per row and pinch.
12. Build 212: Saved series grid, categories and the linked mark.
13. Build 210: the reader bugs in KNOWN_BUGS.md.

## Touch and hold, selection and duplicate matching (0.62.62, build 217)

[Unsigned IPA for build 217](https://github.com/goon-123/AnimeCompanion/actions/runs/49720038970/artifacts/16965275624)

[CI on main](https://github.com/goon-123/AnimeCompanion/actions/runs/49720038970) passed. Core ran 833 tests, 12 skipped, 0 failures,
including the 14 new matching tests. The touch-and-hold crash was
reproduced on build 216's code in the simulator, and the new touch-and-hold
UI test passes on the fixed code on iPhone and iPad. Matching and the
selection bar still need checking on a phone with your library.

- **Touch and hold works again.** Touching and holding a series in Saved
  series no longer ends the app. The menu has Continue reading, Compare
  sources, Link with another series, Categories, Select series and Remove
  from saved, above a larger card with the cover, source, chapter count and
  where you read to.
- **Select from anywhere.** Select is in the navigation bar, which stays at
  the top while you scroll, and in each series' touch-and-hold menu. The
  page doesn't move when you start or finish selecting: Continue reading and
  Find your next story stay in place, dimmed.
- **A floating selection bar.** It shows how many series are selected, a
  hint such as "Link as one series with 3 sources", Select all, and Link,
  Categories and Remove. Link lights up once two or more series can be
  linked. Each tap gives a light haptic.
- **Duplicates found by cover too.** Covers already kept on the phone get a
  small fingerprint (no downloads), so the same cover on two sources is
  noticed even when the titles differ. This is combined with MangaBaka,
  AniList and MAL IDs, the title, other titles a source lists in its
  description, romanized spellings ("Shoujo" and "Shojo"), similar titles,
  and authors and artists. A matching cover alone is only a possible match,
  and different authors count against one.
- **Reviewing possible duplicates.** Saved series → filter → Possible
  duplicates groups pairs into Very likely the same, Likely the same and
  Possible matches. Each pair shows both covers side by side with title,
  source, chapter count, authors and where you read to, and chips saying
  why (Same catalog entry, Alternative title, Similar cover, Same author;
  Different authors in orange). Link as one series, Not the same, or remove
  either one. "Link all very likely" links those pairs after you confirm.
- **Same matching when saving and linking.** Saving a series that looks
  like one you have shows how sure the match is and why. Link with another
  series lists the closest matches first, with their confidence.
- Nothing is ever linked without your confirmation.

Phone checks

1. Saved series: touch and hold several series, including one with several
   sources. The app stays open and the menu and larger card show. Try each
   action: Continue reading, Compare sources, Link with another series,
   Categories, Select series, Remove from saved (then Cancel).
2. Touch and hold in All, Anime and Manga & Novels too: menus open and
   their actions work.
3. Scroll far down Saved series and tap Select in the navigation bar. The
   list doesn't jump. Select a few series: the bar counts them and the hint
   changes. Tap Done or the X: you're still at the same place.
4. Select two series of the same story and tap Link. They become one entry
   with both sources.
5. Possible duplicates: check the groups and the reasons. Tap Not the same
   on one pair: it goes and doesn't come back after a restart.
6. Save a series from a second source with a different title but the same
   cover or author: the prompt shows how sure the match is and why.
7. Then the build 216 checks below (1 to 6).
8. Build 215: linked sources and duplicates (1 to 8).
9. Build 214: All tab look, manga score and status, For you values, backup
   picker.
10. Build 213: import preview, re-import, Undo, installing a source, titles
    per row and pinch.
11. Build 212: Saved series grid, categories and the linked mark.
12. Build 210: the reader bugs in KNOWN_BUGS.md.

## Covers offline and pull to refresh (0.62.61, build 216)

[Unsigned IPA for build 216](https://github.com/goon-123/AnimeCompanion/actions/runs/49649626440/artifacts/16933338212)

[CI on main](https://github.com/goon-123/AnimeCompanion/actions/runs/49649626440) passed. Core ran
819 tests, 12 skipped, 0 failures, including the new cover record,
revalidation and list merge tests. Scrolling, offline covers and refresh
still need checking on a phone.

- **Covers show at once.** A cover already seen shows on the first frame
  when it scrolls back into view or a screen opens again, with no
  placeholder. Covers decode in parallel, so a screen of new covers fills
  in faster.
- **Covers stay on the device.** Every cover in My Library (AniList and
  MangaBaka) and in Saved series is kept on the device and shows offline
  and after a restart. They download on Wi‑Fi outside Low Data Mode, a few
  at a time. Saved-series covers load through their source, at most 60
  per launch, so a large library catches up over a few launches. A cover
  that's already kept is never downloaded again.
- **Changed covers update.** Library covers are checked with the server at
  most every three days when you pull to refresh, and weekly on Wi‑Fi. An
  unchanged cover costs a short reply with no image. A new cover replaces
  the old one in place. If the server can't be reached or sends something
  that isn't a picture, the kept cover stays. Saved-series covers update
  when the source gives the series a new cover address; until the new one
  loads, the kept cover still shows.
- **Pull to refresh everywhere.** All, Anime, Manga & Novels and Saved
  series. The list reloads in place, then the shown series' linked and
  saved sources are checked for new chapters, three at a time. A small
  capsule at the bottom shows progress and ends with a summary, such as
  "3 new chapters in 2 series" or "1 new episode". Sources that need
  website verification are listed in the summary and never opened.
- **Scroll position holds.** Manga & Novels no longer shrinks to its first
  page while it refreshes, and Anime no longer adds a progress line above
  the list. Filters, sorting and grid size are unchanged by a refresh.
- **Less network.** Switching back to Manga & Novels within five minutes
  reuses the list unless something was saved. A source checked in the last
  five minutes isn't checked again.

Phone checks

1. My Library and Saved series: scroll down a long way and back up. Covers
   are there immediately, with no placeholder or flicker.
2. Leave the app on Wi‑Fi for a minute, then turn on Airplane Mode, quit
   and reopen. My Library and Saved series covers still show.
3. Pull down in All, Anime, Manga & Novels and Saved series. After the
   spinner, a capsule at the bottom counts sources and then shows a
   summary. Scroll position, filter, sort and titles per row stay.
4. Manga & Novels, scrolled halfway down a long list: pull to refresh. The
   list doesn't jump or shrink.
5. Switch between All and Manga & Novels a few times: Manga & Novels
   doesn't reload each time.
6. With a source that needs website verification, pull in Saved series:
   the summary says so and no verification page opens.
7. Then the build 215 checks below (1 to 8).
8. Build 214: All tab look, manga score and status, For you values, backup
   picker.
9. Build 213: import preview, re-import, Undo, installing a source, titles
   per row and pinch.
10. Build 212: Saved series grid, categories and the linked mark.
11. Build 210: the reader bugs in KNOWN_BUGS.md.

## Linked sources and duplicates (0.62.60, build 215)

[Unsigned IPA for build 215](https://github.com/goon-123/AnimeCompanion/actions/runs/49644198105/artifacts/16929054966)

[CI on main](https://github.com/goon-123/AnimeCompanion/actions/runs/49644198105) passed. Core ran
812 tests, 12 skipped, 0 failures, including the new linked-source tests.
The new screens still need checking on a phone.

- **One series, several sources.** In Saved series, a series saved from
  several sources is one entry. Its corner badge shows a stack and the
  number of sources, plus a mint link when it's tracked on MangaBaka. A new
  "Several sources" filter lists them.
- **Saving a possible duplicate asks first.** Saving a series that looks
  like one you have (same or very similar title, or the same MangaBaka
  entry) shows both covers, titles, sources and chapters. You choose:
  link it as another source, add it separately, or don't save.
- **Linking by hand.** Select series and tap Link, or touch and hold a
  series and choose "Link with another series…". Possible duplicates has a
  "Link as one series" button. A series page's options menu has "Link
  another source…". Unlink from the Sources sheet.
- **Source selector.** A series page with several sources shows which
  source is open and how many are linked. Tap it to compare sources:
  latest chapter, number of chapters, last update, missing chapters,
  which is newest and how far behind the others are. Tap a source to read
  from it; the series then opens with that source. Refresh all reloads
  every source at once. When another source has newer chapters, the page
  says so and offers Switch.
- **Progress.** When chapter numbers line up, a chapter read on one source
  is marked read on the others. Sources numbered differently keep their
  own progress. You can turn sharing off per series. Bookmarks, history,
  categories and MangaBaka links are kept when linking and unlinking.
- **Import.** Series you have from another source can be linked, kept
  separate or skipped, for all of them at once or one by one in Review
  series.
- **Backups and device sync** keep linked sources. Older builds can't read
  a sync or backup that contains them.
- Anime and novels aren't affected. Anime has no local library: each show
  is one AniList entry. Novels have no reading sources in AniNext.

Phone checks

1. Save a series from one source, then open the same series in another
   source and tap Save. The duplicate sheet shows both. Choose Link: Saved
   series shows one entry with a "2" badge.
2. Open that entry. The selector under Read shows the source and "2
   sources". Tap it: both sources with latest chapter, count and update
   date. Tap Refresh all. Tap the other source: the page switches to it,
   and the series opens with it next time.
3. If one source is ahead, the page says how many chapters more and
   offers Switch.
4. Mark a chapter read on one source, then switch: the same chapter is
   read there too (when numbering lines up).
5. Unlink a source in the Sources sheet (swipe left or touch and hold). It
   shows up again as its own series, with its progress.
6. Saved series → Select two series → Link. Then Possible duplicates →
   "Link as one series".
7. Import the `.tmb` again: the duplicates card offers Link all, Keep both
   and Skip all, and Review series lets you choose per series. After
   import, Undo puts everything back.
8. A series linked to MangaBaka: the Read tab shows the source you chose,
   and finishing a chapter on another linked source still updates
   MangaBaka progress.
9. Then the build 214 checks: All tab look, manga score and status, For
   you values, backup picker.
10. Build 213: import preview, re-import, Undo, installing a source,
    titles per row and pinch.
11. Build 212: Saved series grid, categories and the linked mark.
12. Build 210: the reader bugs in KNOWN_BUGS.md.

## Library look, MangaBaka details and backup picker (0.62.59, build 214)

[Unsigned IPA for build 214](https://github.com/goon-123/AnimeCompanion/actions/runs/49604925278/artifacts/16914280441)

[CI on main](https://github.com/goon-123/AnimeCompanion/actions/runs/49604925278) passed. Core ran
800 tests, 12 skipped, 0 failures, including the new MangaBaka status and
lookup tests. The All tab, manga details and backup picker still need
checking on a phone.

- **All tab.** Anime entries look the same as in the Anime tab: the same
  row with airing countdown, progress bar, genres and DUB badge, and the
  same grid card. Manga and novels look the same as in Manga & Novels.
- **Manga & Novels.** Rows and grid cards now match the anime ones. Each
  series shows its MangaBaka score and publication status (Releasing,
  Completed, On hiatus, Cancelled). Your own score shows as "Your score".
- **For you and Explore.** Recommendations arrive without score or status,
  so AniNext now looks them up from MangaBaka's public catalog. "Unknown"
  is no longer shown while a value is missing.
- **Import backup.** Choosing a `.tmb` or `.tachibk` file now uses the
  system file picker directly. AniNext reads a copy and deletes it afterwards.

Phone checks

1. My Library → All, in list and grid: anime entries look exactly like the
   Anime tab (countdown, progress bar, genres, DUB). Manga entries look
   like the Manga & Novels tab.
2. Manga & Novels: every series shows a score and status where MangaBaka
   has them. Find one on hiatus and check that it says "On hiatus".
3. Explore → manga → For you: cards show scores and statuses instead of
   "Unknown". Open one and compare with its page.
4. Saved series → Import from Tachimanga → Choose backup file: pick the
   `.tmb`, then the `.tachibk`. Each should show the preview.
5. Then the rest of build 213's checks: preview counts, import, re-import,
   Undo, installing a source, bookmarks, titles per row and pinch.
6. From build 212: Saved series grid, categories and the linked mark.
7. From build 210: the reader bugs in KNOWN_BUGS.md.

## Tachimanga import and titles per row (0.62.58, build 213)

[Unsigned IPA for build 213](https://github.com/goon-123/AnimeCompanion/actions/runs/49579278205/artifacts/16902374695)

[CI on main](https://github.com/goon-123/AnimeCompanion/actions/runs/49579278205) passed. Core ran
798 tests, 12 skipped, 0 failures, including the new backup, import and
grid tests. The import and grid still need checking on a phone.

- **Import from Tachimanga.** Saved series → display menu → "Import from
  Tachimanga…", or Settings → Import from Tachimanga. Choose a `.tachibk` or
  `.tmb` backup. A preview shows what will be added, updated, skipped as a
  duplicate or kept for later, which sources to install, and the categories
  it brings. Nothing changes until you tap Import.
- **Nothing is overwritten.** Saved series stay as they are. Reading
  progress only moves forward, read chapters stay read, and bookmarks and
  categories are added to yours. The same backup can be imported twice
  without making duplicates. Undo on the last screen puts everything back.
- **Duplicates.** A series you already saved from another source is skipped
  unless you turn on "Import duplicates". Series that were only in
  Tachimanga's history come in as reading history, not as saved.
- **Sources.** Series whose source isn't installed are imported anyway. The
  preview offers to install the source or turn on its language.
- **Bookmarks.** Bookmarked chapters show an orange bookmark in the chapter
  list, with a Bookmarked filter. Touch and hold a chapter to add or remove one.
- **Titles per row.** All, Anime, and Manga & Novels each have a grid button
  beside the layout picker: Automatic, or 2 to 5 per row on iPhone (3 to 10 on
  iPad). Pinch the grid to change it. Each tab remembers its choice, and
  Display options lists all three. This also fixes the Anime tab's
  "per row" menu, which didn't change the grid.

A `.tmb` backup also holds your Tachimanga account sign-in. AniNext never
reads it, but be careful who you share that file with.

Phone checks

1. Import the `.tmb` backup. The preview counts should match your Tachimanga
   library and its categories. Turn options on and off and watch the counts
   change. Open "Review series", search, and
   leave one series out.
2. Import, then open a few series: chapters read in Tachimanga are read here,
   and the series that was open continues on the right page. Check that the
   series already in Saved series didn't change.
3. Import the same backup again: nothing new should be added. Then try Undo.
4. Import the `.tachibk` backup on top. It should only add what's missing.
5. Install a source from the preview, then open one of its series.
6. Bookmark a chapter, filter by Bookmarked, and remove the bookmark.
7. In All, Anime, and Manga & Novels, pick a count from the grid button and
   pinch to change it. Force-quit and reopen: each tab keeps its own count.
   Check iPhone portrait and landscape and iPad, including Split View.
8. From build 212: Saved series grid, categories and the linked mark.
9. From build 210: the reader bugs in KNOWN_BUGS.md.

## Saved series redesign and combined build (0.62.57, build 212)

[Unsigned IPA for build 212](https://github.com/goon-123/AnimeCompanion/actions/runs/49552804431/artifacts/16892315120)

This build combines the two builds numbered 211: covers kept on the phone,
the duplicate checker, unread counts and the MangaKatana fix.

- **One series page.** A linked series opens the same page from Library,
  Saved series and Explore: its MangaBaka page, with Chapters first. The
  source page links back to it with a "Series page" pill.
- **Grid size.** In Saved series, use the grid button to pick Automatic or
  2 to 5 columns on iPhone (3 to 10 on iPad). You can also pinch the grid.
  "Show source and unread" turns the text under covers on or off.
- **Categories.** Make your own categories, then rename, reorder or delete
  them from the category bar's Edit button. To add series, touch and hold a
  cover, use Select for several at once, or use the series page's options menu.
- **Linked mark.** A mint link mark on covers and a matching pill on series
  pages. The "Reading from" card on the series page has a menu to change
  the source, open the source page or remove the link.
- **Filters.** All, Linked, Not linked and Possible duplicates, plus sorting,
  are in the filter button. An active filter shows as a removable chip.

Phone checks

1. Open a linked series from Library, then from Saved series. Both open the
   same page on Chapters. On the source page, "Series page" goes back to it.
2. Change Saved series columns from the grid button and by pinching. Check
   portrait, landscape and iPad. The grid keeps the size you picked.
3. Create three categories, rename one, reorder them and delete one. Add
   series with touch and hold, with Select, and from a series page's menu.
   The counts on the category chips should update.
4. Select several series and remove them. Their reading progress stays.
5. Look at the link mark on covers and the "Reading from" card in light and
   dark mode.
6. From the build 211 checks: covers offline in Airplane Mode, possible
   duplicates, unread counts and MangaKatana "Check this source".

## Library covers and one linked-series page (0.62.56, build 211)

Two different builds were both numbered 211 on separate branches: this one
on main and the one below on `claude/0.62.6`. Build 212 combines them.

[Unsigned IPA for build 211](https://github.com/goon-123/AnimeCompanion/actions/runs/49469363679/artifacts/16845644366)

Covers for your AniList and MangaBaka libraries and for Saved series are now
kept on the phone. They show offline and are not downloaded again on each
launch. Library covers download in the background on Wi-Fi only, a few at a
time. Saved-series covers are kept as they appear. Kept covers are cleared
when the app is reset, and the oldest are removed after 400 MB.

A series linked to a reading source now opens the same page from Library,
Saved series and Explore. That page shows the Chapters tab first.

Phone checks

1. Open a linked series from Library, then the same series from Saved series.
   Both pages should match and open on Chapters.
2. On Wi-Fi, open Library and wait a minute. Turn on Airplane Mode, force-quit
   the app and reopen it. Library and Saved series covers should still show.
3. On cellular, check that opening Library downloads only the covers on screen.

## Saved series and MangaKatana (0.62.56, build 211)

[Unsigned IPA for build 211](https://github.com/goon-123/AnimeCompanion/actions/runs/49133472122/artifacts/16686980817)

[Fixture-only CI](https://github.com/goon-123/AnimeCompanion/actions/runs/49133472122) passed.
Core had 774 tests with 12 skipped and zero failures. All 150 simulator
runtime tests passed. Saved series UI and live source behavior still need
phone verification.

Saved titles open on the source page. Use the MangaBaka tab for linked
metadata and the Duplicates filter to compare copies. Unread counts use
the most recent chapter list opened on this device.

### Phone checklist

- [ ] Badge appears only on linked series
- [ ] Tap opens the source entry
- [ ] MangaBaka tab shows only on linked series
- [ ] Tabs look right in light and dark mode
- [ ] Same series from 2 sources is flagged
- [ ] English vs Spanish/romaji titles are flagged
- [ ] Sequels and spin-offs are not flagged
- [ ] "Not a duplicate" survives an app restart
- [ ] Disable a linked source and check that MangaBaka still opens
- [ ] MangaKatana → Check this source gets past the childrenSize error

## Reader recovery and Next (0.62.55, build 210)

[Unsigned IPA for build 210](https://github.com/goon-123/AnimeCompanion/actions/runs/49047842877/artifacts/16648667033)

All four reader UI tests passed on the iPhone simulator using local chapters.
They covered hold after scrubbing, auto-scroll after switching apps, Next
after a saved midpoint and scrolling across chapters in both directions.
All 150 runtime tests passed, including read-ahead after cache eviction.

The reader can keep loading pages and chapters after a scrub or a trip to the
Home Screen. Next starts at page one even if you previously read part of the
destination chapter. Reopening a title still uses its saved position.

Phone checks

1. Scrub halfway, switch apps, then return. Hold a page and release it.
   Start auto-scroll at 45 and 480 pt/s and check that it crosses a divider.
2. Read through several chapters, jump back and scroll forward again.
   Check whether images are ready as they enter view.
3. Read halfway into chapter two, tap Previous, scrub to the middle of
   chapter one and tap Next. Chapter two should open at the top of page one.

## Reader scrolling and chapter loading (0.62.54, build 209)

[Unsigned IPA for build 209](https://github.com/goon-123/AnimeCompanion/actions/runs/48888510562/artifacts/16579291452)

All three iPhone simulator checks passed with local chapters. They covered hold and release, auto-scroll at 480 pt/s into chapter two and swiping across chapters in both directions. All 150 runtime tests passed.

Hold a page to scroll and lift to stop. Try Auto-scroll at 45 and 480 pt/s, then scroll manually through the chapter divider. Leaving the app pauses scrolling.

## Shared main and webtoon reader fixes (0.62.53, build 208)

`main` includes the work through 0.62.52 and is the shared branch for future work.
The counter and slider reach the final page even when several short pages fit on
screen. Reopening the chapter restores the same scroll position. Pages load
further ahead, and the next chapter opens below the Finished and Current divider.
Auto-scroll continues through that divider while automatic loading is enabled.

[Unsigned IPA for build 208](https://github.com/goon-123/AnimeCompanion/actions/runs/48865069698/artifacts/16567958108)

Phone checklist

1. At the end of the 46-page chapter, check for 46 / 46 and a fully filled
   slider. Close and reopen that chapter and check the same spot.
2. Scrub to the middle and read to the bottom. Keep scrolling through the
   divider into the next chapter without tapping.
3. Try auto-scroll through a chapter end at both 45 pt/s and 480 pt/s.
4. Scroll normally and check that pages are already visible as they enter view.
5. Turn off Automatically load next chapter in reader settings and check that
   the reader stops at End of chapter.

## Chapter breaks and earlier source loading — 0.62.52 (207)

As soon as a source chapter starts displaying, AniNext fetches the next
chapter and prepares its opening image. A Finished and Current divider sits between the
last image and the first image of the next chapter. The reader stays in the
same scroll view. A stalled request now times out and offers Retry.

On a phone, revisit the chapter pair that stopped at the loading message.
Scroll through the divider and check that the next chapter's image follows it.
Scroll back across the divider to check that both chapters stay in place.

## Continuous source reader — 0.62.51 (206)

AniNext starts loading the next source chapter before you reach the bottom.
Its pages appear directly after the current chapter. Keep scrolling to read
on, or scroll back up across the same boundary. The page counter and saved
position follow the chapter in view. A source failure leaves a retry action.

On a phone, open a series with three consecutive chapters. Scroll from the
first into the second, back into the first, then onward into the third.
Reopen the reader and check that it resumes in the chapter you last read.

## Directional reader caching — 0.62.50 (205)

The reader gives recently displayed pages priority over speculative loads in
its existing memory budget. It prepares nearby pages at reading quality in
the direction you move and warms more distant downloads for scrubbing.

The reader gets the next chapter's page list in advance. Near the end of
the current chapter, it prioritizes the next chapter's opening images.
Image downloads already underway can continue into that chapter.

On a phone, read ahead in a long chapter, scrub back to recently viewed
pages, and then continue across the chapter boundary. Check that recent pages
stay sharp and that the opening of the next chapter appears promptly.

## Sharp reader pages and automatic list paging — 0.62.49 (204)

The reader uses the regular page image throughout scrubbing. It decodes
nearby pages ahead of time and caches original downloads for more distant
scrub targets. The selected page gets priority while the slider moves.

Explore results, source catalogs, libraries, episode lists, and discussions
request the next page as you approach the bottom. A failed request shows a
retry action.

Search shows a Verify action next to the affected source while other results
keep arriving. Complete the check in the visible source sheet. AniNext can
reuse that session while it remains valid.

On a phone, open a chapter with at least 20 pages. Scrub ahead, then return
to the first page and check that sharp pages stay sharp. Scroll through a
catalog and an episode list to confirm that the next pages load on their own.
Verify a source from search and try the same search again.

## Live reader scrubber and Explore search — 0.62.48 (203)

Dragging the reader scrubber moves the page immediately. The reader prepares
small previews near the current page and across the chapter while the screen
is idle. It upgrades the selected page to full quality using the cached bytes
when available. A swipe right from the left edge slides the reader over the chapter list
and snaps back if released early.

Anime Explore has a floating Search button and starts with All catalogs.
Manga Explore has a toolbar Search button and starts with Manga. Both open
the search screen with the keyboard focused.

Installed-source search runs up to four sources at once and streams results
as they return. Each search has a short time limit. Sources that require
verification offer an action to open the source. Active website sessions can
be reused across searches.

On a phone, scrub slowly and quickly across a long chapter. Try a short edge
swipe, then a full one. Check both Explore search buttons after scrolling and
run an installed-source search with a slow or verification-required source.

## Linked saved stories and faster episodes — 0.62.47 (202)

Linked titles in Saved Stories open the MangaBaka page with Chapters
selected. The linked source supplies the chapter rows and reading progress.
Pick a chapter to open the reader. More Info still holds the catalog details.

Anime episode titles and dates can show as soon as a provider answers.
Thumbnails and other fields fill in as they arrive. Titles opened from Explore or the
AniList library can show their known artwork while the page loads.

On a phone, open a linked saved manga and choose a chapter. Then open an anime
you have not viewed recently and check that episode information appears while
some of its artwork is still loading.

## Manga search, cover caching and reader transitions — 0.62.46 (201)

MangaCloud 1.6.2 now sends a title and page for ordinary searches. The old
request included five unused filter fields. The published extension returns
the fixture title with the corrected body in an offline replay.

Searching installed sources can run two independent cold searches together.
A source that asks for a check offers a link to open it while other results
continue to arrive. Bulk searches can use a session you completed earlier
without evicting sources you opened. Updating an unrelated extension or
changing its website session also preserves your active source.

Cover artwork has its own bounded cache so reading pages does not displace
recent covers. The reader prepares the next chapter and up to two of its
images once the current chapter is underway. The back button and swipe
dismiss immediately, with reading progress saved as you leave.

On a phone, search MangaCloud for a known title of at least three characters.
Try the same title across installed sources, open a source that asks for
verification, then search again. A site can request another check when its
session expires. Live HTTP 400 behavior and device timings need a phone check. Scroll back to
recent covers, continue to the next chapter, and close and reopen the reader
to confirm your progress was saved.

## jsoup text selectors, webcomics without search, and six more fixes — version 0.62.45 / build 200

From your 0.62.44 catalog check (500 of 714 read; 9 on AniNext's side).
Every fix was checked offline with the extension packages from Keiyoushi
and stand-in pages (no requests to the sites).

**All 9 AniNext-side failures**

- **Six webcomics' search** (Aurora, Dark Science, Darths & Droids,
  Grrl Power Comic, I Roved Out, The Property of Hate). These extensions
  have one series and no text search: their own code throws "not
  supported" when asked to search, in Mihon too. AniNext no longer reports
  that as its own gap. It reads "This source doesn't offer this", counts
  as the source's side, and the check passes the search step with "The
  source doesn't offer search". A source that says so in words ("Search
  not available for this source", "No search") passes the same way; "Log
  in to search" still fails.
- **Hentai1.io**: the page reader stopped on text that starts with a
  character wider than one byte (a curly quote, an accent, Japanese).
- **Toonsutra**: kotlinx `Pair` serializer (its search filters are a list
  of pairs).
- **Toonkotsu**: its 292 KB series page ran out of the instruction
  budget. Keiyoushi's shared reader for Next.js pages expands every shared
  row again, so it needs more work per byte than other pages. AniNext now
  grants 160 instructions per received byte instead of 12 (2.3 times what
  this page had in total). **Not confirmed against the real page**: the
  page's shape is unknown, and a page that shares rows very heavily can
  still run out.

**Misfiled as "Not AniNext's" but ours**

- **jsoup text selectors** (the big one). jsoup's `:containsOwn`,
  `:matches`, `:matchesOwn` and their "whole text" forms, plus `:eq`,
  `:lt` and `:gt`, were missing: a selector using one found nothing at
  all. 119 Keiyoushi extensions use `:containsOwn`, 49 `:matchesOwn`, 13
  `:matches`. In your results this explains at least:
  - Hentai.name and NHentai.website "For input string: """ (the page
    count; both now list their pages offline);
  - Kewn Scans, Eris Scans, Writer Scans, Nyanu Kafe "None of the first
    3 titles listed any chapters" (their chapter list skips
    "Upcoming" chapters with `:matches`);
  - Existential Comics "None of the first 1 titles listed any chapters"
    (its chapter list uses `:eq(0)`);
  - likely Art Lapsa, Kitsune Dawn, RitharScans, HentaiDad, HentaiFull,
    Niadd ("listed no titles"), Naisho (NullPointerException) and
    Rule34 ("no readable image"), which use them on the failing step.
  `Element.ownText()` also now collapses whitespace and trims, as jsoup
  does (Hentai.name reads "24 pages" and cuts at the first space).
- **J-Novel**: its own BLAKE2b `MessageDigest` (for page images) kept the
  built-in algorithm name and checks; it now runs its own code.
- **Pixiv**: filters were empty and search stopped, because its filter
  list is its own `List` class. AniNext now reads the items from it.

**Checked and left as not AniNext's**

- "Read Chainsaw Man / Jujutsu Kaisen / Sakamoto Days / Tokyo Ghoul /
  Attack on Titan Manga Online" (NullPointerException in Generated.b):
  with ordinary markup the series page reads fine offline, so the site's
  page no longer has the title where the extension looks.

Build 200 re-checks everything that failed or asked for verification on
earlier builds, so the next export reflects these fixes.

Tests: `jsoup_text_selectors_match_own_whole_and_regex_text`,
`own_text_collapses_whitespace_like_jsoup`,
`html_with_text_in_any_language_parses_as_xml`,
`an_extension_refusing_an_operation_is_not_offered`,
`pairs_round_trip_as_first_and_second`,
`a_subclass_names_its_own_algorithm_and_built_ins_still_check_theirs`,
`a_filter_list_gives_back_the_list_it_was_built_from`; 421 runtime tests
pass. Swift: `testSearchErrorsFailTheCheckButNoResultsDoNot` covers the
search step.

IPA: [AniNext-unsigned-IPA](https://github.com/goon-123/AnimeCompanion/actions/runs/48440595476/artifacts/16353437474) (run 48440595476; every job passed, Swift manga runtime tests 140 of 140).

## MangaMachina page images; faster Needs verification — version 0.62.44 / build 199

**MangaMachina** (the last AniNext-side failure in your build 198 results:
"First page image", stopped in `u1.intercept`). Fixed in the runtime and
checked offline with MangaMachina 1.6.4, a stand-in page and a stand-in
font (no requests to the site).

- **What the extension does.** MangaMachina draws an overlay onto every
  page before showing it: rounded boxes with borders and captions written
  in the site's own font. The overlay arrives as a small SVG-like drawing
  in the image address. The extension saves the font to a temporary file,
  loads it, and draws boxes and text onto the page with Android's Canvas.
- **What AniNext was missing, in the order the page reached each one.**
  1. Reading the drawing from the address (`HttpUrl.fragment()` now decodes
     it as OkHttp does).
  2. Image decoding options (`BitmapFactory.Options` with `inMutable` and
     the rest): the error you saw on build 198.
  3. Jsoup's XML parser, so the drawing keeps its own elements.
  4. Android colours, paint styles, line joins and caps, text alignment,
     font metrics and `RectF`.
  5. Drawing text from a font file, outlines and stretched text included,
     plus rounded boxes, ovals and circles through the canvas transform.
  6. Temporary files: `File.createTempFile` writes in the source's own
     cache folder, as Android uses the app's cache folder. A source can
     still read fonts only from folders it is allowed to read.
  7. Android's standard fonts (`Typeface.DEFAULT_BOLD` and the others).
     MangaMachina falls back to bold system text when the site's font
     cannot be fetched. Bold and italic are synthesized as Android does
     for a font that has no bold face.
- **Offline result.** The page came out with the red rounded box, its blue
  border, and "Hello" in black with a white outline, stretched to the width
  the drawing asks for and cut off at the overlay's edge, as Android does.
  With the font request answering 404, the same caption came out in bold
  system text.
- **Not yet confirmed on a phone.** Text in the default font (when a site
  names no font of its own) uses an iOS system font. The usual font
  locations could not be checked from here. If none can be read, that
  text is reported as an AniNext-side gap rather than drawn wrong.

**Faster Needs verification** (Check the catalog).

- **Verify websites one after another.** A button at the top of Needs
  verification opens each website in turn. A website shared by several
  sources is opened once, and your session goes to all of them.
- **It moves on by itself.** You still complete each check yourself;
  nothing is solved for you. AniNext glances at the page a few times a
  second. When a check it saw is gone and the website shows twice in a
  row, it saves your session and opens the next website. A captcha that
  sits inside an ordinary page (such as a comment form) counts as a
  check, so tap Use session there yourself.
- **Re-checks run in the background.** Sources you verified are checked
  again while you work on the next website, instead of one at a time
  after each.
- **Skip and block pages.** Skip moves to the next website. Cloudflare's
  "Sorry, you have been blocked" page is labelled as a block, which no
  check can get past here.
- **Single sources too.** Verify on a single source also moves on by
  itself, and can be used while a check is running: the source is queued.

Tests: Rust `text_is_measured_and_drawn_in_a_font_loaded_from_a_file`,
`outlined_text_draws_a_band_around_each_glyph`,
`rounded_boxes_fill_and_stroke_through_the_canvas_transform`,
`colors_parse_like_android`,
`join_and_align_constants_are_enums_and_paints_report_them`,
`system_faces_exist_and_bold_is_synthesized`,
`xml_keeps_its_own_root_elements_and_self_closing_tags` and
`temporary_files_go_in_the_source_folder`; 414 runtime tests pass. Swift
`testVerificationGoesWebsiteByWebsiteWithOneSessionForSourcesOnTheSameSite`.
Also in this build: `Canvas.drawBitmap` clips a source rectangle that runs
outside the bitmap, as Android does, instead of failing.

`runtimeSince` is 199, so the catalog check re-checks failures from
earlier builds.

IPA: [AniNext-unsigned-IPA](https://github.com/goon-123/AnimeCompanion/actions/runs/48393676132/artifacts/16333325832) (run 48393676132; every job passed, Swift manga runtime tests 141 of 141; one browser test failed its first try during simulator start-up, 18 s against its 5 s budget, and passed on the automatic retry).

## VIZ series, chapters and pages — version 0.62.43 / build 198

VIZ Manga and VIZ Shonen Jump listed Popular and Latest, but every series
stopped with "Missing support: java.util.concurrent.Executor" (your 0.62.39
catalog results, AniNext side). Fixed in the runtime and checked offline
with VIZ Shonen Jump 1.6.31 and saved pages shaped like the site's answers
(no requests to the site).

- **Why it stopped.** VIZ carries its own copy of Kotlin's coroutine
  library. Opening a series starts a coroutine, which loads that library's
  thread scheduler, and the scheduler is a `java.util.concurrent.Executor`,
  which the runtime did not define. AniNext runs coroutines on one thread,
  so VIZ's coroutines now start there, as they do for every other source:
  the scheduler loads but is never asked to run work on threads of its own.
  That needed Kotlin's `createCoroutineUnintercepted`, which is added.
- **Further on the same path.** With series fixed, chapter pages and images
  needed three more runtime calls: reading a response body as a stream
  (`BufferedSource.inputStream()`, also through a peek, which VIZ uses to
  read a page's key from the image), and Kotlin's `indices` and `lastIndex`
  on arrays.
- **Offline result.** Series details (title, author, cover), the chapter
  list (locked chapters marked 🔒), a chapter's page list, and a page image:
  VIZ cuts each page into tiles and shuffles them, and the extension's own
  code put a test page back together (800 × 1200 in, 710 × 1060 out, as the
  extension crops it). Reading needs a VIZ account where the site asks for
  one; "Log in via WebView and subscribe" is the extension's own message.

Still on AniNext's side from the 0.62.39 report: MangaMachina (needs text
drawn into images).

Tests: Rust `a_suspend_function_that_is_not_a_lambda_starts_on_its_first_resume`,
`executor_is_an_interface_for_bundled_coroutine_schedulers`,
`input_streams_read_a_peek_then_the_source_it_came_from` and
`array_indices_and_last_index_follow_the_array_size`; 406 runtime tests
pass.

`runtimeSince` is 198, so the catalog check re-checks failures from
earlier builds.

IPA: [AniNext-unsigned-IPA](https://github.com/goon-123/AnimeCompanion/actions/runs/48365115955/artifacts/16315728836) (run 48365115955; every job passed, Swift manga runtime tests 139 of 139).

## Toon Hub, Tailspace and DouDouDoujin — version 0.62.42 / build 197

Three of the AniNext-side failures in the 0.62.39 catalog results, fixed in
the runtime and checked offline with the current packages and saved pages
shaped like the sites' answers (no requests to the sites).

- **Toon Hub (took longer than 120 seconds).** Toon Hub reads its 850 KB
  popular page one character at a time. AniNext's runtime converted the
  whole page on every character it read, so the work grew with the square
  of the page's size. Large strings now keep a character view and each read
  is immediate. Offline, a page of the same size parses in 1.6 seconds; a
  70 KB one took 8.6 seconds before (the 850 KB page would have taken about
  20 minutes). Every source that walks a big page or JSON text by character
  gets the same speedup.
- **Tailspace (execution limit).** Tailspace decodes the site's Remix
  "turbo-stream" data, which marks dates as `["D", …]`. It recognises the
  marker by comparing a JSON value with `JsonPrimitive("D")`. AniNext's
  runtime compared JSON values by identity rather than content, so the
  marker never matched, the decoder took the date for a list of positions
  and went round in circles until the execution limit. JSON values now
  compare (and hash) by content, as in Kotlin. Offline: 4.8 seconds then
  the limit before; 31 ms and the list now. Its Popular list also needed
  `filterNotNullTo`, which is added.
- **DouDouDoujin (execution limit).** Its decoder reads positions with
  `JsonPrimitive.int`. AniNext answered 0 for text that is not a number,
  where Kotlin throws, and 0 sent the decoder back to the start forever.
  On your phone the site's second page answered HTTP 202 with 137 bytes
  rather than a page of series (Remix answers that way when it redirects),
  and that is where the loop started. `int` and `long` now throw like
  Kotlin, so a reply like that ends with the extension's own error instead
  of an execution limit. With a normal second page the list loads both
  pages.

Still on AniNext's side from that report: MangaMachina (needs text drawn
into images) and VIZ (needs a background task executor).

Tests: Rust `a_character_walk_over_a_large_page_is_linear`,
`positions_count_utf16_units`, `ascii_pages_read_from_their_bytes`,
`a_reused_slot_never_reads_the_old_view`, `elements_are_equal_by_content`,
`whole_numbers_throw_for_other_content` and
`filter_not_null_to_adds_the_items_that_are_not_null`; 402 runtime tests
pass.

`runtimeSince` is 197, so the catalog check re-checks failures from
earlier builds.

IPA: in 0.62.43 (its own build, run 48361783664, was cancelled when 0.62.43's started).

## Atsumaru search, and a catalog check that puts AniNext's side first — version 0.62.41 / build 196

Atsumaru read in 0.62.40, but search stopped with "java.lang.Object[] cannot
be cast to [Lc4;". It was on AniNext's side. The report you attached is the
same 0.62.39 file as before (byte for byte), so it has no Atsumaru search
result; the screenshot was enough to find it.

- **Atsumaru search (AniNext side).** Searching passes the source its own
  filters. Atsumaru builds its "Sort By" filter from an array of its sort
  options and reads that array back when it searches. AniNext's runtime
  handed back a plain object array instead of the array Atsumaru gave it,
  so the cast failed. A filter's choices now come back exactly as the
  source created them (any source using `toTypedArray()` for a dropdown
  had the same problem). Checked offline with Atsumaru 1.6.29 and a saved
  answer: search returns titles, and choosing "Top Rated" sends
  `sort_by=mbRating:desc`. It failed with the same error before the fix.
- **Why the check missed it.** The check read a chapter (popular list,
  series, pages, first image) but never searched. It now ends with a
  Search step: it searches for a word from the series it read. An error
  fails the step; no results does not. About six requests per source now
  instead of five.
- **That error was filed as "Source side".** An untyped object array where
  Kotlin code expects its own array type can only come from AniNext's
  runtime, so the runtime now files it as AniNext side.
- **Check the catalog, focused on AniNext.** The shared results start with
  a count ("To fix in AniNext: N. Not AniNext's: website side …"), then
  AniNext-side and unclassified failures in full with their debug details.
  Website, source and connection failures and verification requests
  follow, one line each with the runtime's short diagnostic, and the
  sources that read are listed on one line at the end.
- **Check only AniNext's side.** A new button re-checks only the failures
  AniNext can fix (and unclassified ones). Sources whose website or
  extension is known to be down, and verification requests, are left
  alone.
- **Tap results to inspect them.** Each results row (Read, each Failed
  group, Needs verification) opens its list of sources, and each source
  opens everything the check recorded: step, error, who can fix it,
  package and version, the runtime's diagnostic, the series, chapter, image
  and search it used, time per step, the requests of the step that stopped
  and the result before. From there: Verify on the website (for
  verification requests), Check this source again, and Copy details (that
  source's lines, to paste into a message).

Tests: Rust `select_values_keep_the_array_type_the_source_gave` (the array
comes back with its type and stays alive across a collection) and the
untyped array cast classification; Swift
`testSearchErrorsFailTheCheckButNoResultsDoNot`, the search step in
`testPassesEveryStepReadingTheOldestChapterAndItsFirstPage`, and the new
report layout, result groups, per-source details and AniNext-side plan in
`testCatalogRunKeepsEarlierReadsChecksTheRestAndExplainsWhatChanged`.

`runtimeSince` is 196: failures and verification requests from earlier
builds are checked again; sources that read stay counted as working.

IPA: [AniNext-unsigned-IPA](https://github.com/goon-123/AnimeCompanion/actions/runs/48350142623/artifacts/16312355823) (run 48350142623; every job passed, Swift manga runtime tests 139 of 139).

## Atsumaru covers and pages, and verifying sites from Check the catalog — version 0.62.40 / build 195

Atsumaru opened series but showed no covers, and chapters stopped at
"This page could not load". The 0.62.39 catalog check did catch it: Atsumaru
was under "Needs verification" at "First page image", because its image
server answered with a Cloudflare block page ("Attention Required!"). The
cause was on AniNext's side.

- **Atsumaru (AniNext side).** Before each image request, Atsumaru works
  out how its own site relates to the image server, the way a browser
  does: atsu.moe and cdn.atsu.moe are the same site. It asks Android's
  HTTP library for each address's registrable domain
  (`HttpUrl.topPrivateDomain()`). AniNext's version only removed a leading
  "www.", so it answered "cdn.atsu.moe", Atsumaru sent
  `Sec-Fetch-Site: cross-site`, and the image server's hotlink protection
  refused every cover and page. The runtime now uses the official Public
  Suffix List, the data Android's library uses, so `cdn.atsu.moe` gives
  `atsu.moe`, `www.example.co.uk` gives `example.co.uk`, and `github.io`
  pages stay separate sites. Checked offline with Atsumaru 1.6.29: the
  image request now says `same-site`. (It could not be tried against the
  live site from here; the phone check below confirms it.)
- **Verify from Check the catalog.** Sources that are not installed had no
  globe button, so a "Needs verification" result could not be acted on.
  Results now have a "Needs verification" section: tap Verify, complete
  the website's check in AniNext's private web view (it opens the page
  that was challenged), tap Use session, and AniNext checks that source
  again right away with your session. Nothing is solved automatically.
  Results from builds before 0.62.40 show "Check again first" until the
  source is checked again.
- **Comix "JsonPrimitive.length"**: the screenshot came from 0.62.37
  (taken at 7:59 PM, before 0.62.38), and that error is what 0.62.38 fixed.
  Checked again offline: Comix's series page with an Omniscient Reader
  sized list (900 chapters from several groups, plus a 1,500 chapter list)
  reads on a fresh and on a kept source. It also reads on a test
  interpreter that collects memory at every chance and never reuses a
  slot, so no freed object is touched.

Tests: Rust `public_suffix_compat` (registrable domains, exceptions and
wildcards, IP addresses, hosts from URLs with credentials and ports); Swift
`testCatalogRunKeepsEarlierReadsChecksTheRestAndExplainsWhatChanged` now
also covers the verification key, front page and single-source plan.

`runtimeSince` is 195, so failures and verification requests from 0.62.39
are checked again. The Public Suffix List (MPL 2.0) is bundled unmodified
as `Tools/MangaRuntime/support/public_suffix_list.dat` and named in NOTICE.txt.

IPA: [AniNext-unsigned-IPA](https://github.com/goon-123/AnimeCompanion/actions/runs/48320946140/artifacts/16297880464) (run 48320946140; every job passed, Swift manga runtime tests 138 of 138).

## Check the catalog: keep what reads, explain what fails — version 0.62.39 / build 194

Your catalog checks keep reading the same few hundred sources. Now those
count as working, and each run goes to the ones that do not read, with
enough detail in the saved file to reproduce each failure offline.

- **Sources that read stay read**, also after an AniNext update. Results
  are no longer thrown away when the app updates. Continue checks new
  sources, new extension versions, packages that did not download and,
  after an update, sources that failed or asked for verification. A new
  "Check the N that did not read" button re-runs only those (after
  verifying websites, say). "Check all again" is the full run for the end.
- **A failure is checked once more** before it counts (not after an HTTP
  4xx answer, where the site refused, nor for verification requests). The
  report lists "Read on the second try" separately: unsteady sites, or
  something AniNext gets wrong only now and then.
- **Changes since the previous check**: Now read, Stopped reading, Still
  failing differently, each with the earlier build's result.
- **Debug details** per failure and verification request: package and
  source id, APK file name, build, the step and how long each step took,
  the runtime's diagnostic (kind, missing API or exception class, where it
  was thrown, HTTP status), the series, chapter and image the check used,
  and the failing step's requests (method, address, status, content type,
  size, time, and an HTML page's title, such as "Just a moment..."). Query
  values whose names look secret (token, key, sig, auth, session...) are
  hidden; no headers, cookies or page contents are recorded.
- **Slowest sources that read** (10 s or more), with time per step.
- The catalog check now runs unattended like Check sources: an extension's
  own site check is marked as needing verification instead of opening the
  Site check sheet in the middle of a long run, and no source stays loaded
  after its check.

Tests (CI, Swift): `MangaSourceCheckTests` —
`testCatalogHistoryKeepsResultsFromEarlierBuildsAndKnowsWhichAreCurrent`,
`testCatalogRunKeepsEarlierReadsChecksTheRestAndExplainsWhatChanged`,
`testRequestTrailHidesSecretQueryValuesAndKeepsTheLastLines`, plus debug
fields in the existing check tests.

`runtimeSince` is 194. Includes 0.62.38.

IPA: [AniNext-unsigned-IPA](https://github.com/goon-123/AnimeCompanion/actions/runs/48237576571/artifacts/16254287272) (run 48237576571; every job passed, MangaSourceCheckTests 12 of 12).

## Sources no longer fail on the first try — version 0.62.38 / build 193

On your phone SubManhwa, MangaCloud and Comix sometimes failed the first time
with messages that made no sense ("Missing support:
org.jsoup.nodes.Element.add", "StreamingJsonDecoder.deserialize",
"JsonPrimitive.length", "could not run part of this extension (at
Generated.e)"), and worked after Try again. Not timeouts: two live objects
were sharing one memory slot, so a list turned into a page element, a
serializer into a decoder, a string into a JSON value.

- **Interpreter (the cause).** A collection hands every unreachable slot back
  to the free list, including slots already on it from an earlier
  collection. Two collections in a row listed a slot twice, and two later
  objects got the same one. A fresh source collects about once; a source
  kept between screens (since 0.62.36) collects again before each reuse,
  so its second and later screens broke. A failed source is discarded,
  which is why Try again, on a fresh load, worked. The arena now records
  which slots are free and lists each once; a collection also drops dead
  objects' contents at once, as the young collection already did.
  Reproduced offline: with the old collector, kept sources gave wrong
  answers by the third or fourth screen for Comix, MangaDex, MangaFire,
  Danbooru, Dynasty Scans, Project Suki, Manga UP! and others, with the
  same kind of message ("no method unbox-impl found on
  okhttp3.Request$Builder", "no method get found on java.util.Iterator").
  With the fix, all 139 pinned extensions answer six screens in a row from
  a kept source exactly as from a fresh one.
- **Safety net.** If a kept source still stops on AniNext's side (a method
  or field the interpreter cannot resolve, an internal stop), the same
  screen runs once more on a freshly loaded source before an error shows.
  Exceptions the extension throws itself are not repeated.
- A per-thread record of half-decoded objects (kotlinx missing fields) is
  cleared at the start of each operation, since object ids are reused.

Tests: `kotlin_helpers_compat::tests::collections_in_a_row_never_give_one_slot_to_two_objects`,
`session_cache::tests::a_reused_source_stopped_by_the_runtime_is_retried_on_a_fresh_load`,
`session_cache::tests::kept_sources_answer_like_fresh_ones` (ignored, all
fixtures, now six screens and no retries; 163 s). Full suite: 392 passed.

`runtimeSince` is 193.

IPA: [AniNext-unsigned-IPA](https://github.com/goon-123/AnimeCompanion/actions/runs/48230231204/artifacts/16252370852) (run 48230231204; every job passed, including the Swift runtime tests).

## Faster interpreter, large lists and the 0.62.35 catalog fixes — version 0.62.37 / build 192

Every source runs faster, and the AniNext-side failures in the 0.62.35
catalog check are addressed where they could be reproduced offline.

- **Runtime speed.** The interpreter patch reads `DEXVM_TRACE` once instead
  of on every call and native, and drops the per-instruction debug logging,
  which formatted class names on every step whether or not anything was
  logged. About 25% faster for every source (Kemono's 20,000 creators: 2.13 s
  to 1.60 s). `prepare-manga-interpreter.py` migrates the 0.62.36 checkout and
  this version's earlier pushes.
- **Missing calls.** `JsonObject.keySet` (Pornhwa.me), `RequestBody.EMPTY`
  (SchaleNetwork), `Cookie.Companion` (Webnex), `DecimalFormat.format(Object)`
  (Webtoons.com), the kotlinx decoder's `decodeLong`/`Short`/`Byte`/`Char` and
  null marks (ReiManga), `ByteArraySerializer.getDescriptor` (J-Novel). The
  first five no longer show as gaps when their real packages are scanned.
- **Infinite-Scan.** `Regex.findAll` kept a copy of the whole text in every
  match, and a 32 MB total cap stopped it after a few matches in the site's
  multi-megabyte script. Each match now keeps only its own span, with its
  UTF-16 offset and the next match; `MatchResult.next()` works for them.
  Reproduced and fixed with a 3.7 MB script.
- **Misfiled as source side.** Mangago's pages said “The source says:
  Unknown compiled QuickJS script”, but that message is AniNext's: Mangago
  compiles a script with one QuickJS engine, closes it, and runs the
  compiled bytes on a new engine. AniNext's compiled bytes were only a
  number inside the first engine; they now carry the script, as real
  QuickJS bytecode does. Dynasty Scans' series stopped with a
  NullPointerException in `MapsKt.plus`: it adds a field to each chapter's
  JSON object, and the interpreter's `plus` took only its own maps. It now
  takes JSON objects too, and the result goes back into `JsonObject(...)`.
  Both reproduced from the extensions' own code.
- **Large lists (Kemono, Coomer, Pawchive).** These load a site's whole
  creator list in one response. Four limits stood in the way, all ours:
  instructions (each response now grants 12 per byte, up to 600 million),
  collection calls refusing more than 100,000 elements (now a million,
  each still charged), memory, and a 16 MB response cap (now 32 MB).
  Memory: nothing was freed until an operation ended, so sorting and
  decoding kept every temporary object. `Vm::gc_young` (interpreter patch)
  reclaims objects allocated since a point that nothing older, no static,
  no frame and no given root reaches; native sorts and list decoding use
  it as they go, and list items decode one at a time. Offline with
  synthetic creator lists: 19 MB (100,000 creators) peaked at 1.4 GB and
  now 0.64 GB; 31 MB (160,000) now loads in 13 s at about 1 GB.
- **Rate limiters.** KillSixBillionDemons and Tailspace use the lock-and-
  clock limiter that 0.62.36's timed waits fixed; DouDouDoujin's Remix data
  is covered by the per-byte budget. Not reproduced offline.
- **Time limits (App).** 17 sources in the check failed with "NSURLErrorDomain
  error -1001" and were filed as website side, but AniNext's own 60-second
  limit for one step threw that same error, so the two could not be told
  apart. The step limit now has its own message ("took longer than AniNext
  allows for one step") and counts as AniNext side, and a website that stops
  answering is still a timeout. Limits now follow Mihon's client: 30 s
  without data and two minutes per request (was 20 s and 25 s, which also
  cut off a 32 MB list on a slow connection); a step may take two minutes
  (was 60 s), plus time on a site check as before.

Not fixed: VIZ (bundled coroutine scheduler, task 40), Webtoons' translated-
text interceptor (draws text, task 39), Ahri Gallery details (needs the real
page), MangaMachina (no longer in Keiyoushi's release list). Whether Coomer's
and Pawchive's lists fit in 32 MB is unknown without fetching them.

Tests: `kotlin_helpers_compat::tests::young_collection_keeps_what_older_objects_statics_and_roots_reach`,
`sorting_reclaims_what_the_comparator_leaves_behind`,
`collections_of_a_creator_list_size_are_charged_not_refused`,
`regex_compat::tests::find_all_matches_keep_their_span_offsets_and_order`,
`MangaRuntimeIssueTests.testNewKindsExplainWhoCanFixAFailureWithoutPrivateText` (step limit),
`serialization_compat::tests::byte_array_descriptor_is_one_list_named_like_kotlinx`,
`quickjs_compat::tests::compiled_scripts_run_on_another_engine_after_the_first_is_closed`,
`extension_gap_compat` (five, with `plus_on_a_json_object_gives_a_map_its_constructor_takes`),
`response_budget_compat` (one). Full suite: 390 passed.

`runtimeSince` is 192.

IPA: run 48147382662, artifact 16209559894 (AniNext-unsigned-IPA).

## Sources stay loaded between screens — version 0.62.36 / build 191

MangaCloud showed its Site check on Popular, Latest, a series and a chapter,
and Comix was slow on every screen, for one reason on AniNext's side: each
operation built the extension from scratch. Extensions remember things in
memory between operations (Mihon keeps one instance per source for as long
as the app runs). MangaCloud keeps the time of its last handshake and only
runs its Turnstile check when that is zero or the site answers 409; Comix
keeps its signing key. A fresh interpreter per screen forgot both.

- **Runtime.** `session_cache` keeps up to three sources loaded, each
  released after ten idle minutes, on one worker thread (VMs are not
  `Send`). A kept source is reused only for the same APK, source, settings,
  locale, time zone, user agent and cache folder, and only when its last
  operation ended normally or with an exception the extension threw (its
  `finally` blocks ran). A missing API, an execution limit or a panic
  discards it. Before each reuse: a collection, a fresh instruction budget,
  the default locale, and `browser_compat::begin_call` (old browsers
  destroyed, ids from 1 again, queued callbacks and check time dropped).
  The command asks for this with `keepSession`; `ac_manga_release_sessions`
  drops them all without waiting.
- **Runtime.** `Condition.awaitNanos` returned at once, so OkHttp rate
  limiters (MangaCloud, and likely KillSixBillionDemons and Tailspace, which
  ran out of instructions) spun until their time came. `lock_wait_compat`
  sleeps in 20 ms slices, watching the operation's deadline. CPU for three
  MangaCloud calls: 3.0 s to 0.02 s.
- **App.** Screens someone is using send `keepSession` (`attended` calls
  with a source and network). Check sources and the catalog check keep
  nothing. Sources are released on a memory warning, a reset, installing,
  updating or removing an extension, and when the website session changes
  (so a source that remembered a failure starts over).

Offline: MangaCloud 1.6.2 Popular, Latest, Popular on one kept source runs
the check and the handshake once (fresh sources: every time). Comix 1.6.69
series details: the second and later calls skip the home page, both
scripts and the key page (5 requests and a web view down to 2), 2.0 s to
1.0 s. Comix also waits 2.5 to 5 s between some requests on purpose; that is
the extension's pacing. All 139 fixture APKs answer the same kept as fresh.
Tests: `session_cache::tests::mangacloud_checks_the_site_once_per_kept_session`,
`sources_stopped_by_the_runtime_are_not_kept`,
`browser_compat::tests::a_new_call_starts_without_the_last_calls_browsers`,
`lock_wait_compat::tests::a_timed_condition_wait_sleeps_instead_of_returning_at_once`,
`HiperRuntimeTests.testKeptSourceAnswersLikeAFreshOneAndCanBeReleased`.
MangaCloud 1.6.2 is now a pinned fixture.

`runtimeSince` is 191.

IPA: run 48131258471, artifact 16206525430 (AniNext-unsigned-IPA).

## Site checks a source draws itself — version 0.62.35 / build 190

MangaCloud asked again after every website check because its token never
comes from the website. MangaCloud and Comix use Keiyoushi's shared
Turnstile code: it renders Cloudflare's widget in a page of its own (base
URL the site, `turnstileBridge` for the answer), hidden until Cloudflare
wants a tap, then shows it in a Dialog over the resumed Activity. The
runtime refused that hidden page (0.62.32), and the refusal read as a
website check, so the app opened the website, which could not help.
Reproduced offline with MangaCloud 1.6.2 `book`: the refusal at
`x3.invokeSuspend via WebView.loadDataWithBaseURL`.

Now such a page is shown to the person instead of refused:

- **Runtime.** A page that loads a captcha script and talks to one of the
  source's bridges loads with `"check": true`; a captcha provider's own
  address is still refused. `site_check_compat` gives the code what it
  looks for around the page: lifecycle listeners hear at once that one
  Activity is resumed (else "Captcha needs interaction, but the app isn't
  in the foreground"), a Dialog that keeps its content and listeners
  (`dismiss`/`cancel` call them as Android does), and the view sizing calls
  it makes. Deadlines run on a clock that stops while a check is on screen
  (three minutes at most in all), so the person's time is not counted; the
  extension's own two-minute limit still applies. A `cancelled` browser
  event ends the check with "The site check was closed before it finished",
  worded so the app does not open the website instead.
- **App.** A check load presents the page's own web view in a sheet ("Site
  check", Cancel, a short notice); the sheet closes when the source closes
  the page. The op's 60-second limit leaves out the time the sheet is up
  (up to three minutes). Only calls someone is watching show it:
  `MangaRuntime.attended` is cleared for batch source checks, where a check
  load is refused as a website check.

Nothing here answers a check: the person does, or Cloudflare lets them
through, as on any visit to the site.

Offline (scripted browser events): MangaCloud `book` shows the page, takes
`token:…`, posts `/auth/handshake {"token":…}` and asks for the series; with
`show`/`hide` first it takes the Dialog path; Cancel gives the closed-check
message. Comix `book` with the API answering 403 `captcha_required` now runs
its own flow: `/@waf/challenge`, the page shown, `/@waf/verify
{"cf_turnstile_token":…}`, then the API again (the `waf_pass` cookie the
site sets is what its later requests need). Tests:
`browser_compat::time_on_a_site_check_does_not_count_against_deadlines`,
`site_check_compat` (dialog listeners, the foreground Activity),
`BrowserExtensionRuntimeTests.testASourcesOwnSiteCheckOnlyLoadsWhereSomeoneCanSeeIt`.

`runtimeSince` is 190.

IPA: run 48077599955, artifact 16177488552.

## Comix verification page — version 0.62.34 / build 189

On 0.62.33 Comix got past the lock and reached the site's check: its API
answered 403 `{"error":"captcha_required","challenge":"/@waf/challenge"}`.
AniNext opened the verification sheet, but on the API address, which only
returns that JSON, so there was nothing to complete.

When a challenged reply is JSON, the sheet now opens the check page the
reply names (`challenge`, `challenge_url`, `challengePath` and similar, same
host only): for Comix, `https://comix.to/@waf/challenge`, the site's own
check page. Without one it opens the site's front page. HTML challenges
still open where they happened. Test:
`MangaWebsiteSessionTests.testJSONCaptchaAnswersOpenAPageAPersonCanComplete`.

The runtime is unchanged, so `runtimeSince` stays 188. IPA: run
48071751806, artifact 16172962788 (superseded by 0.62.35 before testing).

## Comix series, for real — version 0.62.33 / build 188

0.62.32 still showed "Mutex would suspend the single guest thread" on a
Comix series. The 0.62.32 repro ran `details` alone; the app opens a series
with `book`, which fetches details and chapters side by side. Both need
Comix's signing key. Fetching it takes a lock (`p5.a`, `Mutex.withLock`) and
then waits on a hidden page for the site's key script. While the first task
waited, the second asked for the same lock, and the runtime's `Mutex.lock`
threw instead of waiting.

`Mutex.lock` now suspends as in kotlinx. A coroutine run by the scheduler
parks its continuation as a `MUTEX` event and resumes once the holder
unlocks (the second task then finds the key cached). A plain call runs
other ready coroutines until the lock is free, and fails clearly ("Mutex
would wait without another coroutine to release it") only when nothing
could release it.

Offline, with Comix 1.6.69 and plain JSON replies, `book` now completes:
the key is fetched once, details and chapters both parse. Chapter pages go
through the same key step that Popular already passes on the phone (the
offline browser cannot answer that step for single-task operations).

MangaCloud is unchanged since 0.62.32. On the phone, verifying on the
website and tapping Use session did not help: it asks again. Its token comes
from its own captcha page, which the runtime refuses to run hidden, so it
needs that page shown to the person (the "Captchas inside an extension"
gap).

`runtimeSince` is 188. IPA: run 47995006151, artifact 16139329161.

## Comix series details — version 0.62.32 / build 187

On 0.62.31 Comix's Popular list loaded, but opening a series stopped with
"Mutex would suspend the single guest thread". Comix runs its site check
(`/@waf/challenge`: a Cloudflare Turnstile widget in a hidden WebView, then
`/@waf/verify`) inside `mutex.withLock`. On the phone that hidden widget
ran, and while it waited the same locked step was asked for again. Four
fixes on AniNext's side:

- **Hidden captchas are refused.** A hidden WebView never loads a captcha
  host (Cloudflare challenges, hCaptcha, reCAPTCHA). It also refuses page
  HTML that loads a Turnstile, hCaptcha or reCAPTCHA script and talks to one
  of the source's own JavaScript bridges, which is what a page built to hand
  a token back looks like. Site pages that only carry a comment-form captcha
  still load (about 90 extensions run site HTML this way). The load throws
  an `IOException` ("The site asks for a captcha check; open in WebView to
  pass it yourself"). The extension's lock is
  released, and the error is reported as website verification, so the app
  offers "Verify on website". Passing the check stays manual. MangaCloud
  uses the same shared Turnstile code (`turnstileBridge`), so its hidden
  captcha page is refused the same way.
- **`ResponseBody.contentType()`** always answered null. A response's body
  now carries the type its `Content-Type` header names, or the one it was
  created with. `MediaType.type()`/`subtype()` drop parameters and are lower
  case (`application/json; charset=utf-8` is `json`). Comix reads
  `captcha_required` only from JSON errors; before this it reported a bare
  "HTTP error 403".
- **`Response.newBuilder()` kept no body.** An interceptor returning
  `chain.proceed(request).newBuilder().request(request).build()` (Comix's
  mirror interceptor) handed back an empty response. The builder now starts
  from the response's own body and earlier responses, as in OkHttp.
- **Typed request tags.** `Request.Builder.tag(Class, Object)`,
  `tag(KClass, Object)`, `tag(Object)` and `Request.tag(Class)`/
  `tag(KClass)`/`tag()` now store and return values, which survive
  `build()`, `newBuilder()` and the redirect-landed request. Comix tags its
  API requests with its mirror and reads the tag back in its interceptors.

Offline repro (Comix 1.6.69 with captcha replies on the API and on the home
page): both paths now end with website verification and no Mutex error.

`runtimeSince` is 187. IPA: run 47986798175, artifact 16136079586.

## Comix request signing — version 0.62.31 / build 186

On 0.62.30 Comix got past the key step and stopped on
`okhttp3.HttpUrl.querySize`: it signs each API request from the URL's
query, read by index (`querySize`, `queryParameterName(i)`,
`queryParameterValue(i)`). The runtime had none of the three. A static scan
of Comix 1.6.69 against the runtime's registered calls found a few more on
its path, now added too:

- `HttpUrl.username`/`password` and their encoded forms, and the matching
  `HttpUrl.Builder` setters (its interceptor rebuilds the Referer with
  empty credentials);
- `java.net.ProtocolException` as an `IOException`;
- Kotlin `String.toLongOrNull(radix)` and `toLong(radix)`;
- Kotlin `Random.nextLong(until)` and `nextLong(from, until)`.

The response decoder (`new Buffer()`, raw `InflaterSource`, `writeAll`,
`readByteArray`) already worked and now has a test. What the scan still
lists is unreachable here: Comix adds its Cronet interceptor (which reads
`OkHttpClient` settings and `RealCall.getClient`) only when
`java.vm.name` is `Dalvik`, and `Connection.protocol` is read only when
`chain.connection()` is non-null; the runtime reports `dexvm` and a null
connection.

`runtimeSince` is 186. IPA: run 47976064750, artifact 16132490150; rebuilt
with the longer simulator boot in run 47981419738, artifact 16133610651.

## Comix on the phone — version 0.62.30 / build 185

On 0.62.29 your phone got past the site key step: the hidden browser
returned the key, so the isolated-world feature noted below was not
needed there. Comix then stopped on
`kotlin.coroutines.jvm.internal.Boxing.boxByte`: its key step splits the
result and boxes each number as a Byte before `toByteArray`. The runtime
had no `boxByte` or `boxShort`, and its `boxChar` returned the bare number
instead of a `Character`. All three now make the right objects. Every other
call in that step (raw-deflate `Inflater(true)`, `okio.InflaterSource`,
`Buffer.writeAll`, `readByteArray`, `decodeToString`, `copyOfRange`,
`split` on chars) already has a native.

`runtimeSince` is 185. IPA: run 47963833395, artifact 16126961233.

## Comix and cellular downloads — version 0.62.29 / build 184

- **Comix** ("The source says: No value present"): this was AniNext, not
  the site. Before every request Comix loads its home page
  (`https://comix.to`), and its rate-limit filter calls
  `url.pathSegments.first()`. okhttp gives `[""]` for a root URL; the
  runtime gave `[]`, so `first()` threw `NoSuchElementException` ("No value
  present") before anything was sent. `HttpUrl.pathSegments`,
  `encodedPathSegments` and `pathSize` now keep empty segments as okhttp
  does ("/" is `[""]`, "/a/" is `["a", ""]`), and `pathSegments` decodes
  percent escapes. Offline, Comix 1.6.69 now loads the home page, its
  `main-…` script and its `secure-…` script, then runs that script in a
  hidden browser.
- **Comix, next gap**: that browser step injects its scripts with AndroidX
  WebKit's `JS_INJECTION_IN_FRAME_AND_WORLD` (an isolated JavaScript world,
  Chromium 146+), through `org.chromium.support_lib_boundary`. The runtime
  reports no AndroidX WebKit features, so nothing is injected and the step
  waits until it gives up. This joins Temple Scan's AndroidX WebKit gap
  (WebKit's `WKContentWorld` is the matching iOS feature).
- **Video downloads over cellular**: downloads were Wi-Fi only (the
  background session, the compatibility session and every request refused
  cellular). Downloads has a new **Allow cellular downloads** switch. Each
  download records the rule its request was made with
  (`OfflineDownload.allowsCellular`; `nil` for older records, Wi-Fi only),
  because a running or resumed request keeps it. One started with the
  switch off says so and offers Restart to use mobile data.

`runtimeSince` is 184. IPA: run 47955734975, artifact 16123277700.

## Gaps from the 0.62.27 catalog check — version 0.62.28 / build 183

The 0.62.27 English export read **457 of 715** (up from 437). Its 34
AniNext-side failures, reproduced offline from the extension packages:

- **Execution limit** (23 sources: 8Muses, Baetoon, DesireScans, Diva
  Scans, DouDouDoujin, Drake Scans, Elf Toon, GoComics, Kayn Scans, Kemono,
  KillSixBillionDemons, Komix, MangaMachina, NexComic, NovelDex, PornhwaDB
  Reader, ReadComicsOnline.lol, SilentQuill, Tailspace, Toon Hub, Valir
  Scans, Webnex, WebtoonClub): 0.62.27 charged text search, string building
  and array copies one budget unit per character, so a large page used up
  the run's 30 million units. Text and primitive-array work now costs one
  unit per kilobyte (`charge_bytes`). A 1.1 MB page now goes through
  GoComics, Kayn Scans and KillSixBillionDemons without hitting the limit.
- **Mangago**: `CharsKt.digitToIntOrNull` (with and without a radix) and
  `digitToInt(Char, Int)`, including full-width digits.
- **J-Novel**: `ByteArraySerializer.INSTANCE` is the built-in serializer.
- **Top Manhua, XCOMIC** ("size limit"): the per-step request cap was
  reported as a size limit. The cap is now 256 requests with its own message
  ("sent more website requests in one step than AniNext allows"), and the
  total transfer per step is 64 MB.
- **The Far Side, Broccoli Soup**: `Typeface.DEFAULT/DEFAULT_BOLD/SANS_SERIF/
  SERIF/MONOSPACE`, `Typeface.create`/`defaultFromStyle`, the
  `Layout.Alignment` enum, a `Paint.setTypeface` that no longer reads past
  its arguments (it panicked the host), and `Response.Builder()` with state
  (keiyoushi's text-to-image interceptor builds its own response). Both now
  return images, but **text is not drawn yet**: The Far Side's caption area
  and Broccoli Soup's text page are blank.
- **Infinite-Scan** ("could not run part of this extension", no detail):
  works offline with a page of the site's shape. A fatal or resolution error
  now records where it stopped the run (the method, and the native when one
  raised it), so the next export says where it happens on the phone.

Still open on our side:

- **Text drawing** (31 catalog extensions draw text pages or captions:
  xkcd, SMBC, Webtoons notes, Questionable Content, Broccoli Soup, The Far
  Side and others). Their text pages come out blank.
- **VIZ series details**: VIZ bundles its own renamed kotlinx.coroutines.
  Its scheduler implements `Executor` and runs worker threads that park
  with `LockSupport`. Thread.start runs synchronously here, so this needs
  inline dispatch or a virtual clock, not just the missing interface.
- **Coomer, Pawchive**: popular-list responses over the 16 MB response cap.
- **Temple Scan**: AndroidX WebKit features, unchanged.

`runtimeSince` is 183. IPA: run 47942715950, artifact 16118032484.

## Gaps from the 0.62.26 catalog check — version 0.62.27 / build 182

The 0.62.26 English export read **437 of 715**. Reproduced offline from the
extension packages; most of these were filed as the source's or the
website's, but the cause was in the runtime:

- **Tidal Scans, Infinite-Scan** ("could not run part of this extension",
  once at `mod.rs:927`): a VM helper unwrapped a null receiver and
  panicked, and the public invoke helpers aborted the run on null. Both now
  throw `NullPointerException`, as Java does. Kotlin's `compareValues` puts
  null first instead of calling `compareTo` on it; their shared header code
  sorts with it.
- **Assorted Scans, Lua Scans, Omega Scans, Schale Scans**: `joinTo$default`
  was mapped to `joinToString$default`, whose parameters start one place
  earlier, so the buffer was read as the separator.
- **Cyanide & Happiness**: `replaceAfterLast` (and the other seven
  `replaceAfter/Before` forms) read the replacement and the missing-value
  text the other way round and checked the wrong default bit.
- **J-Novel, Mangahere**: Kotlin `indexOf`/`lastIndexOf` returned UTF-8
  byte offsets, so text with a non-ASCII character cut at the wrong place
  (Mangahere's packed script then failed with "SyntaxError: expecting
  ';'"). Indexes now count UTF-16 units, as Java does.
- **Mangago**: `Cipher` "AES/CBC/ZeroBytePadding" and "AES/ECB/ZeroBytePadding".
- **The Far Side**: `java.time` patterns with weekday names ("EEEE, MMMM d,
  yyyy"); a weekday that does not match the date is rejected, as in Java.
- **emaqi** ("GCM operation failed"): AES-GCM with a 16-byte IV built the
  wrong initial counter (the 64 zero bits before the IV length were left
  out), so every page's tag failed. Fixed in the VM patch with a reference
  vector.
- **War For Rayuba, DLsite** (`ClassCastException`): every JSON object key
  was decoded as a String, so `Map<Int, V>` code that casts keys to
  `Number` failed. Keys now go through the map's key serializer, and
  primitive list items and map values go in boxed, as on the JVM.
- **Manga Drama**: `Node.nextElementSibling`/`previousElementSibling`, and
  `Element.textNodes` returns the nodes in the tree.
- **VIZ**: `TypeIntrinsics.beforeCheckcastToFunctionOfArity`, the
  `CoroutineContext` default bridges and `AbstractCoroutineContextElement`.
- From an audit of Kotlin default-argument masks: `thread$default` with a
  defaulted `start` now starts the thread. `Paint`/`TextPaint` start with
  Android's defaults (opaque black, 12 px text) and copy another paint.

Still open on our side:

- **Text rendering** (Broccoli Soup and others that draw text on a bitmap):
  `StaticLayout` is registered under the wrong descriptor and does not lay
  out or draw text. Broccoli Soup gets past `Paint` now and stops there.
- **VIZ series details**: its bundled kotlinx.coroutines scheduler needs real
  threads (`java.util.concurrent.Executor` next). Popular and Latest work.
- **Temple Scan**: AndroidX WebKit features, unchanged (see 0.62.26).
- Not yet reproduced: Comix and DeviantArt ("No value present" is the
  runtime's message for any `NoSuchElementException`, such as `first()` on
  an empty list, so the cause may be the site's response), Fanon and
  Madokami (`IOException`), and the sources that "could not read the
  website's response".

`runtimeSince` is 182. IPA: run 47909187670, artifact 16102087623.

## Keiyoushi's second rebuild — version 0.62.26 / build 181

The 0.62.25 English export read **0 of 715**: 701 failed on
`kotlinx.coroutines.CancellableContinuationImpl.init`. Keiyoushi rebuilt
every extension again on 7 December 2026 (index tag `c838d42`, same version
numbers). Its shared network code now sends each request through its own
`Call.await` (`suspendCancellableCoroutine { enqueue(callback) }`) instead of
the `awaitSuccess` AniNext provides, and stamps failures with
`Throwable.setStackTrace`.

- New `cancellable_compat.rs`: `CancellableContinuationImpl` on the same
  state machine as `SafeContinuation` (OkHttp's `enqueue` answers at once, so
  `getResult` returns the response), and `Throwable.setStackTrace`.
- The host's top-level continuation now reports the runtime's coroutine
  context instead of null.
- The pinned Weeb Central 1.6.27 is now the 7 December build, so its
  end-to-end tests go through the new request path.
- Offline, all 674 English and multi-language packages of the new build
  behave as the previous build did.
- New `unsafe_compat.rs`: **VIZ** now bundles its own kotlinx.coroutines,
  whose atomic fields go through `sun.misc.Unsafe` (`objectFieldOffset` on a
  reflected field, then compare-and-swap, get and put on that slot). VIZ
  Popular and Latest run again offline.
- **MangaCloud** (filed as source side): `Json.encodeToString` of a null
  value through `String.serializer().nullable` now gives `null`, as
  kotlinx does, instead of a NullPointerException. MangaCloud then runs its
  own Turnstile page in the app's off-screen browser, as it does in Mihon;
  AniNext does not solve or skip the captcha, and if Cloudflare asks for
  interaction the source stops with its own message.
- Network errors are still reported as website side: the new code wraps
  them in `IOException`, but the app's own record of the failed request
  takes priority.

Still open on our side: **Temple Scan** stops with "Update Android System
WebView". Its shared web view code (Keiyoushi's `KeiyoushiWebView`, in 31
packages) asks AndroidX WebKit for the `MULTI_PROFILE` and
`CUSTOM_REQUEST_HEADERS` features, only to blank the `X-Requested-With`
header that Android's WebView adds. The runtime offers no AndroidX features,
and the other 30 packages skip that step. WebKit never sends that header,
so supporting it means reporting the two features and accepting the blank
header (`SupportLibReflectionUtil`, `Proxy.newProxyInstance` for the
boundary interfaces, `ProfileBoundaryInterface` header calls). It failed
the same way on the previous build.

`runtimeSince` is 181. IPA: run 47853918375, artifact 16079390858. CI gives
the runtime build 45 minutes: a slow runner took 29 and was cut off at 30.

## Gaps from the 0.62.24 catalog check — version 0.62.25 / build 180

The 0.62.24 English export read **436 of 715** (21 AniNext side, 50 website
side, 150 source side, 58 need verification). Reproduced offline from the
extension packages and fixed:

- **Infinite-Scan** Popular: async blocks returning null and numbers inside
  top-level JSON maps (`parseAs<Map<String, Map<String, Int>>>`). Pinned test.
- **Pepper&Carrot** Popular: protobuf encoding and root-list decoding, and
  `Locale.getDefault()` was empty. The app now sends the device locale.
  Pinned test, also checked with fr_FR.
- **Leslie&Victims** pages: `parseAs<Int>()` returned an unboxed int.
  Pinned test.
- **XCOMIC / XOXO Comics** details: `ZonedDateTime`/`LocalDateTime` field
  reads (`getYear`, `getMonthValue`, …), `MonthDay`, `Instant.plus/minus`,
  `LocalDate.minusMonths/minusYears/plusWeeks/minusWeeks`.
- **DLsite** Popular: the `MS932`/`windows-31j` charset (Shift_JIS), plus
  other legacy charsets for strings and URL encoding.
- **DC Universe Infinite** pages: a response now keeps one body and the body
  one source, so reading a size header, then the encrypted image, continues
  where it left off. Pinned test with an AES fixture.
- **Commit Strip / MadaraDex** first page: these sources set every image in
  their page list and refuse to resolve one later. A page with no image is
  now reported as the source's failure, not AniNext's.
- `Headers.values(name)`; `HttpUrl.get` now throws `IllegalArgumentException`
  for a bad URL, as OkHttp does, instead of a later unrelated
  NullPointerException; `HttpException.code` (18 sources catch it);
  `Element.className()`; `CRC32` for Keiyoushi's ZIP reader.
- **Locations in reports:** failures now say where they started, such as
  "(NullPointerException in p0.a via Request$Builder.url)" for an extension
  exception or "(… at coroutine_compat.rs:613)" for a runtime crash. Only
  code names are shown. The about 40 unexplained "Source side" NullPointerExceptions should
  now be told apart from site changes.

`runtimeSince` is 180, so the catalog check starts fresh.

IPA: run 47760680872, artifact 16035143169 (https://github.com/goon-123/AnimeCompanion/actions/runs/47760680872/artifacts/16035143169).

Still open: execution limit (Ahri Gallery, Comico.moe, DouDouDoujin, Kemono,
KillSixBillionDemons, Tailspace) and size limit (Coomer, Pawchive, Top
Manhua, XCOMIC all) depend on the size of the real pages; Tidal Scans
Popular works offline and needs the new location from the next export.

## Gaps from the 0.62.23 catalog check — version 0.62.24 / build 179

The 0.62.23 English export read **420 of 715** (up from 231): 187 sources
moved from "Website side" to Read once links kept their domain. This build
covers the named AniNext-side gaps from that export:

- **ToonLook** page images: function references now store their bound
  receiver and are `KFunction`s; Mihon's and Tachiyomi's native image
  decoders, which AniNext does not have, now fail with a catchable
  `NoClassDefFoundError` (a `LinkageError`) so the extension falls back to
  `BitmapFactory`, as on an app without them (Gallery Epic, WebtoonLib,
  ProComic and hv2tcomics share that code); `Bitmap.getConfig`, and
  `Bitmap.compress` writes WebP (lossless). Checked offline end to end.
- **Schale Scans**: kotlinx `InstantSerializer` (ISO 8601). Checked offline.
- **PandaChaika** pages: `String.CASE_INSENSITIVE_ORDER` (the report said
  "Comparator", the field's type; reports now name the field).
- **Atsumaru**: `kotlin.time.jdk8.toJavaInstant` / `toKotlinInstant`.
- **Rule34Comic**: `Duration.times`.
- **PornhwaDB Reader**: jsoup `Element.before` / `after` (and on `Node`).
- **VIZ**: the `CoroutineStackFrame` interface its bundled kotlinx.coroutines
  tests for.
- **First page image "source unavailable"** (Lovesjane, Manga 18x, SUPER
  MEGA, Girl from Random Chatting): the runtime already percent-encodes like
  OkHttp, so these are most likely plain `http://` links, which iOS blocks.
  Public `http://` requests now go to the same address over `https://`.
  Self-hosted sources still on a local address (Bakkin Self-hosted,
  LANraragi, StashApp) now say to set the server address instead of "source
  unavailable".

`runtimeSince` is 179, so the catalog check starts fresh.

IPA: run 47713637513, artifact 16015972597 (https://github.com/goon-123/AnimeCompanion/actions/runs/47713637513/artifacts/16015972597).

Still open (need a real page to reproduce, or limits): series-details runtime
gaps without a method name (Diva, Drake, Elf Toon, Kayn, NovelDex, Valir),
Infinite-Scan / Tidal Scans / XCOMIC / XOXO / Pepper&Carrot Popular,
Leslie&Victims and Mangack pages, MadaraDex UnsupportedOperationException, DC
Universe Infinite IllegalArgumentException, DLsite MS932, size limit (Coomer,
Pawchive, Top Manhua) and execution limit (Kemono, DouDouDoujin,
KillSixBillionDemons, Tailspace). About 40 "Source side" NullPointerExceptions
carry no location, so they cannot yet be told apart from site changes.

## MangaTaro search body — version 0.62.23 / build 178

MangaTaro's Popular and Search failed with a ClassCastException. Its rebuilt
request body is encoded through a `JsonTransformingSerializer` subclass, which
AniNext only supported for decoding. `JsonTransformingSerializer` now
implements `KSerializer`/`SerializationStrategy` and encodes through the
wrapped serializer and the subclass's `transformSerialize`. Offline, MangaTaro
Popular sends `{"page":1,"search":"","years":"[]",...}`.
`runtimeSince` is 178. 0.62.22's CI build was cancelled in favour of this one,
which contains the URI fix below.

IPA: run 47697957414, artifact 16009187649 (https://github.com/goon-123/AnimeCompanion/actions/runs/47697957414/artifacts/16009187649).

## Links kept their domain — version 0.62.22 / build 177

The 0.62.21 English export (saved with the new Save to Files button) read
**231 of 715**. 217 of its 271 "Website side" failures said "A server with
the specified hostname could not be found", always after that site's Popular
list had worked.

**Cause (ours):** the December rebuild bundles Keiyoushi's own
`setUrlWithoutDomain`, which strips a link's domain with `java.net.URI`
`getPath()`, `getQuery()` and `getFragment()`. Before the rebuild AniNext
supplied that function natively. The pinned `URI.getPath` returned everything
after `://`, so `https://everia.club/manga/x/` became `everia.club/manga/x/`
and the next request went to `https://everia.cluberia.club/...`.

`java.net.URI` now splits like Java (RFC 2396) for `getPath`, `getRawPath`,
`getHost`, `getPort`, `getAuthority`, `getQuery`, `getFragment`, `getScheme`
and `isAbsolute`. Everia.club's chapter links come out as `/manga/x/` offline.
`runtimeSince` is 177, so the catalog check starts fresh.

Still open from that export (AniNext side, 32): ToonLook `KFunction`, VIZ
`CoroutineStackFrame`, PornhwaDB `Element.before`, Schale Scans
`InstantSerializer`, Atsumaru `toJavaInstant`, PandaChaika `Comparator`,
Pepper&Carrot encoding, DLsite MS932, Coomer/Pawchive/Top Manhua size,
Kemono/DouDouDoujin/KillSixBillionDemons/Tailspace execution limit, and a
group of series-details runtime gaps without a method name (Diva, Drake,
Elf Toon, Kayn, NovelDex, Valir Scans) that need the real page to reproduce.

## Save check results to Files — version 0.62.21 / build 176

Check results no longer depend on the share sheet, which kept opening empty
on iPad. *Check the catalog* and *Check sources* now have three buttons:

- **Save to Files:** writes `AniNext catalog check <date time>.txt` to
  Files › On My iPad › AniNext › Check results, then opens the system Save
  dialog (a full sheet, not a popover) for any other place. The app's
  Documents folder is now visible in Files (`UIFileSharingEnabled`); nothing
  else is stored there.
- **Copy results:** copies the whole report to the clipboard.
- **Share results:** the UIKit share sheet from 0.62.20.

The runtime is unchanged from 175, so catalog results from 0.62.20 carry over.
The 0.62.20 IPA is run 47683081402, artifact 16003165851. The 0.62.21 IPA is run 47686449821, artifact 16003962186.

## Keiyoushi rebuild support — version 0.62.20 / build 175

The 0.62.19 export read **0 of 715** sources: 563 failed at *Series details
and chapters* with "Missing support: java.lang.Object.values". AniNext had not
changed. On 2026-12-06 Keiyoushi re-released **every extension** (release
`2dab490`) without changing version numbers. The regenerated source library
copies each `SManga` and reads `update_strategy` through
`UpdateStrategy.values()` and `ordinal()`, then `SManga.initialized`.

- **Runtime:**
  - `UpdateStrategy.values()` and `valueOf()`, `SManga.getInitialized()`.
  - `SManga.update_strategy` defaults to `ALWAYS_UPDATE`, as in Mihon.
    It was null, which caused a NullPointerException.
  - `java.net.URI` `getQuery`, `getFragment` and `getScheme`, plus the raw
    variants. The rebuild added these; 11 of the 160 sample sources need them.
  - A title keeps its URL when the source leaves it unset (1Manga.co).
  - Diagnostics name Mihon source-API classes, so a gap like this one reads
    `eu.kanade.tachiyomi.source.model.UpdateStrategy.values`, not
    `java.lang.Object.values`.
- **Checked offline:**
  - Downloaded all 1,727 rebuilt packages and scanned them statically.
  - Swept 160 of them through every operation, before and after the
    rebuild: no other new gaps.
  - The rebuilt 1Manga.co APK is pinned with an owned-response test.
- **Share sheet:** check results are now shared through
  `UIActivityViewController`, centred and without an arrow. The SwiftUI
  `ShareLink` still opened an empty popover on iPad.
- **Catalog history:** `runtimeSince` is 175. The 0.62.19 results are discarded
  and the catalog check starts fresh.

## iPad share sheet for check results — version 0.62.19 / build 174

Sharing *Check the catalog* or *Check sources* results on an iPad opened an
empty share sheet: the report went out as one long string, and the sheet
tried to preview hundreds of lines before listing any app. Results now go out
as a text file (`AniNext catalog check.txt`, `AniNext source check.txt`) with a
short preview title, written only when an app is picked.

The runtime is the same as build 173, so catalog results from 173 carry over
(`MangaCatalogCheckHistory.runtimeSince`). Raise that number whenever the
runtime or the check changes, so an update with new fixes starts afresh.

## English catalog retest — version 0.62.18 / build 173

The build 172 export counted 377 reads in 715 entries and zero package-download failures. The catalog checker could reuse a result across app updates and label the export with the currently installed build. Catalog history now records the build that ran it. Older results start a fresh check, and closing and reopening the same build preserves progress.

The Rust runtime now moves existing Jsoup child nodes into streamed HTML placeholders using their sibling positions. Toonz 1.6.8 returns its Popular title on an owned response. Android HTML escaping lets The Draw Play 1.6.0 return its strip and caption pages on an owned response. Both published APKs have regression tests. The report groups all 83 AniNext failures by cause and records what still needs a phone retest. [Catalog analysis](docs/catalog-check-0.62.17.md)

## English catalog check fixes — version 0.62.17 / build 172

Fixes from the English *Check the catalog* export of 0.62.16 (285 of 715
read). Most of its 214 "Website side" failures were GitHub throttling our
package downloads; release data is now kept for hours and the check stops on
GitHub's request limit instead of failing every source.

**Runtime APIs added:** `java.math.RoundingMode`, `Instant.fromEpochMilliseconds`,
`MatchResult.range`, `GZIPOutputStream`, Kotlin collection helpers
(`IndexedValue`, `Long` bit operations, unsigned strings), coroutine
`Semaphore` and `CoroutineScope.cancel(message)`, `YearMonth`,
`DateTimeFormatter.parse(text, query)`, LocalDate comparisons,
`Grouping.eachCount`, JSON `Set` serialization, OkHttp `removePathSegment`
keeping the trailing slash, readable `okio.cipherSource`, `TimeMark.hasPassedNow`,
a working `android.util.LruCache`, and zone names (`z`) in date formats.

**Runtime fixes:** keiyoushi's `runWebViewBlocking` waits for the page instead
of spinning (Dream-Manga, InfinityScans); decoded `Map<String, Long>` values
are boxed (Guya, Danke fürs Lesen, Hachirumi, Magical Translators); a null in
`listOf(null, …)` no longer stops the VM (Pixiv); `sortedWith`/`sortWith` are
n log n instead of insertion sorts (Kemono's creator list); Jsoup `data()`
accepts inline scripts up to the response size (Ahri Gallery). Descriptors
report nullable members, so extensions that ship their own kotlinx-protobuf
read proto3's omitted strings as null instead of failing on a missing field
(Manga UP!, Manga Million, BookWalker); missing-field errors now name the
field. OkHttp `Headers` iterate as name/value pairs (Comikey's chapter pages).
`Okio.cipherSource` with AES/CTR decrypts any length (Philia Scans' images).

**Failure origins:** running out of instructions reads as the execution
limit; exceptions our runtime raises for missing features (charset, date
pattern, Jsoup limits) count as *AniNext side*; JSON of another shape than
the extension's model, or a required field the response lacks, counts as an
unreadable response.

**Hosted validation:** iOS build run 47568186362 on `bc5a728`: build, core,
on-device runtime, startup cache, Safari and MangaBaka jobs passed; unsigned
IPA artifact `AniNext-unsigned-IPA` (id 15954116125). Locally: runtime tests
306 passed, 5 ignored, clippy clean.

## Sources page, catalog check and failure origins — version 0.62.16 / build 171

**Sources page.** Two tabs instead of three. *Sources* is for reading
(search every source, Check sources, pinned, jump back in, all sources), with
a one-line total and an updates shortcut. *Extensions* merges Manage and Add
into one list — updates, installed, then everything Keiyoushi offers — with
filter chips (All, Installed, Updates, Available). **Select** turns the
installed rows into checkboxes; the bar at the bottom updates, turns off or
removes the selection (removal asks first).

**Check the catalog.** Extensions → *Check the catalog* checks every catalog
source in a language without installing anything: each package is downloaded
and verified like an install, kept in memory while its sources are checked
the way the reader reads, then dropped. The screen stays on while it runs;
results are kept, so *Continue* picks up after a stop, and *Share results*
exports them.

**Who can fix it.** Check results now say where a failure comes from:
*AniNext side* (the runtime lacks something), *Website side* (HTTP error,
no answer, verification), *Source side* (the extension stopped on what the
site sent, or found nothing — compare with Mihon), or *Your connection*.
Shared reports group failures that way. The runtime reports only the
exception class, the HTTP status, or a short reader-facing sentence from the
extension, never URLs or tokens.

**Runtime.** QuickJS results now reach extensions as the real library
returns them (arrays as `Object[]`, boxed numbers, thrown script errors), so
無限動漫 (ComicABC 1.6.2) lists its chapter pages again.

Hosted validation passed at [run 47543510951](https://github.com/goon-123/AnimeCompanion/actions/runs/47543510951) on `8fc6100`: build, Swift manga runtime tests (133), core, runtime regressions and Safari checks. [Download the 0.62.16 / build 171 unsigned IPA](https://github.com/goon-123/AnimeCompanion/actions/runs/47543510951/artifacts/15942969268). Device testing is left to the user.

## Extension reading and filters — version 0.62.15 / build 170

This test build includes the runtime changes from `ce02e55`. The runtime
preserves trailing slashes and resolves query-only URLs the way OkHttp does.
Coroutine scopes contain child failures, and closing a buffered source lets
KeiSource finish loading its filter cache. The native reading fixtures now
exercise nine more current APK versions.

On device, try the language picker with MangaBall and confirm only the
selected languages appear. In Toonily, open Filters, tap Reset when prompted,
and check that Genres and Tags appear. Use **Check sources** to capture any
reading failures and the step where they occur.

## Check sources — version 0.62.14 / build 169

The Read tab of Installed sources gains "Check sources". It runs "Check
this source" over every source listed (after the language chips and
search, so a run can be narrowed to one language), one source at a time
with a pause between, and marks each as read, failed at a named step with
the source's error, or waiting on website verification. Results stay on
the device with the extension version and date; single checks count too.
"Share results" sends a plain-text list, failures first, and "Check the N
that did not read" retries only those. Runs of more than 20 sources ask
first, and a run stops when its screen closes.

The simulator suites find Explore by its options button: search moved into
that menu, and every suite's launch check was still waiting for the old
floating search button.

## Check this source — version 0.62.13 / build 168

A source's settings gain "Check this source". It reads one series the way
the reader does: the popular list, one series' details and chapters, the
oldest chapter's pages (the one most often free) and the first page image,
and shows each step as passed, failed with the source's error, or stopped
because the website asks for verification. If the first title lists no
chapters it tries the next two. It sends about five requests, only when run,
on the device's own network and website session, so it is the quickest way
to confirm a source reads after an update.

The compatibility audit can follow Keiyoushi's latest catalog:
`--catalog-ref latest`, or the workflow's catalog_ref input, resolves the
commit the published catalog is at and pins the run to it.

## Source search filters, latest Keiyoushi catalog — version 0.62.12 / build 167

Each source's own search filters are in the app. The filter button on a
source's page opens the filters the extension itself offers (genres with
include and exclude, status, type, sort with direction, author and similar
text fields), exactly as the extension defines them in Mihon. Choosing
filters runs a search, with or without search text; Clear filters returns
to Popular. Reset reloads the source's filters: Madara-based sources load
their genre list from the website and show "Tap 'Reset' to load filters"
when that page could not be reached.

The runtime lists `getFilterList()` as JSON and applies the reader's choices
to a fresh list before each search, matched by kind and name, so a list that
changed between calls keeps the source's defaults rather than sending a
value meant for another filter. A three-state genre marked "exclude" is now
reported as excluded (`STATE_EXCLUDE` is 2, as in Mihon; the runtime checked
for -1), and `Filter.Text` accepts `setState`. Tests drive real MangaKatana,
Weeb Central, MangaDex and Toonily extensions and check that each choice
reaches the request the source builds.

The audit moved to the latest Keiyoushi catalog (`84bc090`, 1,724 packages,
2,832 sources): five extensions were removed upstream and Lunar Anime was
updated. Every source still passes the offline probes except Epsilon Scan and
Soft Epsilon Scan. The bundled badges are refreshed from that audit.

## BookWalker catalog, Hanabi Manga settings, fresher badges — version 0.62.11 / build 166

The runtime now encodes Kotlin sealed classes (upstream
`AbstractPolymorphicSerializer`): a cached descriptor of kind
`PolymorphicKind.SEALED`, the subclass serializer picked by the value's class,
and upstream's JSON form for JSON encoders. BookWalker's popular, latest and
search requests carry a protobuf one-of and are now built; the offline probe
checked the bytes (limit, sort, formats, and the one-of written as the chosen
subclass's own field). Hanabi Manga's settings screen opens: a plain
`Preference` row accepts a click listener like its subclasses.

The full-catalog audit on this runtime (Keiyoushi `f8311c3`, 1,729 packages,
2,837 sources) leaves 2 sources with a Known issue, down from 8 two audits
ago: Epsilon Scan and Soft Epsilon Scan. Their shared module drives the
whole site in an off-screen Android web view on a virtual display, with
simulated taps and swipes and frame capture for pages and covers; supporting
it means emulating those Android display and input APIs on WebKit, and is
deferred. The bundled compatibility badges are refreshed from this audit.

The audit retries GitHub release lookups that fail on the network and says
which one failed, instead of silently auditing nothing. Runtime sources pass
`cargo fmt --check` and `cargo clippy -D warnings` again. SubManhwa's website
verification and search were confirmed working on a device with 0.62.10.

## Verification check finishes, cached searches — version 0.62.10 / build 165

Website verification no longer spins forever. Cloudflare's check widget builds
its own frames inside the page (about:blank, about:srcdoc, data: and blob:
documents); both in-app browsers cancelled them, so the check never finished.
Frames inside a page may now load those documents and HTTPS pages; top-level
pages are still limited to HTTPS.

Search across installed sources keeps its results for 10 minutes per source
and query. Opening a result and coming back no longer searches again, and a
repeated query fills from the cache without contacting the site. Pull to
refresh searches every source again.

## One page for sources, grouped languages, verification fix — version 0.62.9 / build 164

Installed sources is one page with three tabs. Read keeps pinned, recent and
all sources. Manage shows the single Keiyoushi repository and every installed
extension with its sources, languages and version; each row updates in place
and its menu (or a long press) chooses languages, turns the extension off,
opens the website or removes it. Add lists every extension not yet installed,
with Install on each row and a language prompt for multi-language packages.

Languages are grouped: `es`, `es-419`, `es-ES` and other regional codes are one
Spanish chip, filters start at All languages, and multilingual sources match
every language.

Website verification now reuses the verifying browser's identity: the web
view keeps WebKit's own user agent and source requests that carry its
Cloudflare session send the same string (the old fixed agent was malformed
and did not match). Verification opens on the page that was challenged, such
as SubManhwa's search, instead of only the home page. Checks stay manual;
AniNext does not solve them automatically.

## Animated images, persistent source caches and more extension APIs — version 0.62.8 / build 163

Covers in source catalogs and library grids, and reader pages in both the
paged and webtoon readers, play GIF, animated WebP, APNG and HEIC sequences.
Frames decode on demand at the size the first frame was prepared at, on two
shared workers; short animations keep their frames and long strips keep none.
Playback stops off screen, honours loop counts and browser-style minimum frame
delays, and can be turned off (`manga.animatedImages`).

Each source gets a private, size-capped cache folder (removed with the
source), so extensions that keep tokens or downloaded keys on disk work.
`HttpSource.headersBuilder()` carries the host User-Agent by default.

Runtime additions: RSA (PKCS#1, OAEP, raw), P-256 ECDH/ECDSA, key factories
and generators, AES-CTR, HMAC via `Mac`, okio `ByteString` digests and
HMACs, kotlin.io file helpers, the encoding half of kotlinx.serialization
(JetBrains' `AbstractEncoder`, list/object/primitive serializers) and binary
okio reads and writes. Ganma, COMIC FUZ, Manhuaren, Bilibili, Temple Scan and
others now get through request building in the offline probe. Remaining
known gaps: Epsilon Scan's off-screen WebView capture and BookWalker's
protobuf one-of fields.

## Source updates on Home and broader extension compatibility — version 0.62.7 / build 162

Home checks the Keiyoushi repository for newer versions of installed
extensions at launch and when the app returns (at most every 30 minutes) and
shows a banner naming them, with Update all and Review. Error screens in the
catalog, series and reader offer "Update to …" when the failing source has a
newer version, so an outdated install no longer needs a manual reinstall.

Mangakakalot and the other MangaBox sources read chapters again
(`Sequence.mapIndexed`). MangaKatana search passes the source's default
filters, as Mihon does, and follows the single-result redirect to the series
page (the host now reports where a redirect chain ended). SubManhwa's search
page is behind Cloudflare; after one Verify on website, requests carry the
web view's cookie and user agent. Pinned MangaKatana 1.6.2, SubManhwa 1.6.5
and Mangakakalot 1.6.32 flows cover search, details, chapters, pages and
images. Live sites were not reachable from the build environment.

An offline probe of the 44 packages the audit flagged found and filled the
missing platform calls: custom OkHttp TLS clients (`x509TrustManager`,
`TrustManager[]` arrays, `Protocol`), `ByteString.of`, `readUtf8Line`,
`HttpUrl.defaultPort`, `System.getProperties`, `WeakReference`,
`java.time.Year`, `TimeZone.getID`, `Locale.Builder`, `LocaleList`,
`ApplicationInfo`/`Configuration`/`DisplayMetrics` fields, the ICU
`RuleBasedCollator` with numeric ordering, `Matrix`/`ColorMatrix` drawing,
adapted function references and `Json.Default`. A page that is not JSON now
throws a catchable `SerializationException` (shown as a source response
problem) instead of reporting a missing runtime API. The per-operation request
cap rose from 24 to 64.

The refreshed audit (Keiyoushi `f8311c3`, 1,729 packages) leaves 8 sources
with a Known issue (was 63): RSA/EC cryptography (Bilibili Manga, Manhuaren,
Temple Scan ESP, Nexus Scanlation, Emaqi) and custom kotlinx encoders
(BookWalker, COMIC FUZ, Ganma). Mangakakalot, MangaKatana and SubManhwa are
badged Partial; 369 sources keep Tested before. Epsilon Scan, Soft Epsilon
Scan and ReiManga still need a persistent cache folder the runtime does not
grant.

## MangaFire, automatic verification and compatibility badges — version 0.62.6 / build 161

MangaFire 1.6.41 (KeiSource) formats series descriptions with Keiyoushi's
MarkdownDescription, so every series page failed in the runtime: jsoup
`Element` was not a `Node` and lacked `isBlock()`, and Kotlin's vararg
`StringBuilder.append` dropped characters. Those are fixed, together with
`CharSequence.lastOrNull/lastIndex` and `StringBuilder.insert(int, char)`.
A pinned 1.6.41 owned flow covers catalog, search, details (with formatted
links, bold text and lists), chapters, pages and images, plus its
`captcha_required` answer. Live mangafire.to was not reachable from the
build environment.

When a source hits a captcha or bot check, the catalog, series and reader
screens now open the website session on their own once, explain the check,
and retry after Use session. The runtime classifies extension IOExceptions
that name a captcha, Cloudflare or "Open in WebView" as websiteVerification
(kind only), and the HTTP host recognises challenge pages and API captcha
answers.

The compatibility audit now covers Keiyoushi repo `f8311c3` with the release
runtime library and exports `App/MangaCompatibility.json`. Extension cards,
extension details and installed sources show Tested, Partly tested, Tested
earlier version or Known issue badges, and the filter can hide known issues.
The audit's top runtime gaps were also filled: `WebSettings.setMixedContentMode`
(29 packages), Kotlin `Function6`–`Function22`, `Headers.Builder.get`, OkHttp
timeout builders, `android.graphics.Point`, `ConcurrentHashMap.newKeySet` and
`TimeMark` plus/minus. The final audit (1,729 packages checksummed, 2,826
sources enumerated, 20,273 operation probes) badges 102 packages: 2 sources
Tested at their current version (MangaFire 1.6.41, Manga Ball 1.6.8), 366
Tested earlier version and 63 Known issue. Remaining top gaps are
`X509TrustManager` (6 packages), `java.time.format.DateTimeFormatter` (5) and
`System.getProperties` (4).

## Reading history, sources and Manga Ball — version 0.62.5 / build 160

Built on 0.62.4 (build 159). Link to My Library searches MangaBaka for the
source's title and can add the chosen series to the library before linking it.
Installing a multi-language extension asks which languages to keep; the choice
can be changed from the extension's details and only kept languages appear in
source lists, search and counts.

Home's Continue reading heading now opens a Reading history screen (also in the
Home menu and the manga reading menu). History is grouped by day, searchable,
and entries can be removed one at a time or cleared; saved series and chapter
progress are kept. Installed sources has a summary, language chips, pinned
tiles, a recent row and A–Z, language or extension grouping with badges for
same-named sources in different languages.

Manga Ball 1.6.8 parses through Keiyoushi's `parseAs`, which relies on Mihon's
injected `Json { explicitNulls = false }`. The runtime treated absent nullable
members without defaults as missing, so every catalog without CDN cover fields
failed. Absent required members are now reported once and decode as null;
non-nullable reads of them still raise a missing-field error. A pinned 1.6.8
owned reading flow covers catalog, details, chapters, pages and images. From
this cloud environment mangaball.net answered with a Cloudflare block, so live
reading is unverified; bot-check responses now show a website-verification
message instead of a generic HTTP error.

## Dusk branding — version 0.61.5 / build 150

Adopt the approved 4B peach sparkle on plum for the app icon, onboarding logo,
shared UIKit/SwiftUI launch artwork and GitHub landing page. Keep the fixed launch
lockup and full-screen centering introduced in build 148 so its name and colors
do not shift during startup. Preserve build 149's stable Appearance navigation.

Default to Peach accents and a Plum canvas. Light appearance uses warm ivory
surfaces and a darker terracotta accent for legibility; dark appearance uses
plum surfaces and peach controls. Existing custom/nondefault themes are retained.
The old Violet/Classic default migrates once; users can still explicitly select
Violet/Classic afterward. Reset theme selects the new default. Bundle IDs, URL
schemes, accounts, sources, library and sync storage keys remain unchanged.

Focused checks: launch artwork/geometry, icon opacity and dimensions, Safari/app
version alignment, theme migration and contrast across all canvases. Hosted validation passed: [universal iPhone/iPad Release build and regression workflow](https://github.com/goon-123/AnimeCompanion/actions/runs/46164964404).
The core suite executed 725 tests with 12 skipped and zero failures. The unsigned
IPA was checked for version 0.61.5/build 150, both device families, matching Safari
extension version and archive integrity.
Device checks: cold-open the app; confirm one steady peach/plum launch lockup;
open Appearance, switch accents/canvases/light/dark without leaving that page;
reset the theme; confirm existing libraries and playback remain available.

## Series, episode cards and torrent sources — version 0.44.0 / build 104

Separate Home Airing Now from Weekly Schedule. Home weekly posters open anime details, with a poster chooser for multi-title days. Add persisted Small/Medium/Large designs to the large artwork/countdown widgets. Redesign anime and manga/novel details with visible artwork and connections, richer anime episode cards and progress-based watched/replay treatment.

Repair Seanime DOM/fetch compatibility, numeric/empty-hash torrent decoding, multi-provider status and foreground resumption. Redesign installed-provider management with direct configuration/testing, preserve reviewed-update configuration and avoid duplicated inline source in storage. Public episode metadata uses exact entry IDs, bounded cache/pagination and conservative fallbacks. See docs/SERIES_EPISODES_TORRENTS.md for behavior, implementation limits and focused device checks.

Validation uses the normal Core/runtime checks and universal Release compile/IPA packaging. The longer native UI/simulator suites remain opt-in under the existing user preference. No claim of successful live playback through every marketplace extension is made by the fixture tests.

## Balanced Home cards — version 0.37.3 / build 96

Use medium 80/72/64-point artwork for watching, reading and upcoming cards, 12-point panel padding, tighter metadata spacing and two-line titles. Watching cards use 90% of the shelf up to 400 points, leaving the next card visible; tablet grids use a 270-point minimum. Remove the extra watch footer and place the compact Continue pill beside the episode label, with a vertical fit fallback. Artwork and title remain separate details links from the playback action, avoiding nested buttons and overlay sizing dependencies. Retain the 44-point action touch area, accessibility stacking, clear Home posters, saved resume, progress, routes and section preferences.

Validation at source handoff: whitespace, project/workflow YAML and Safari resource/version checks pass. Hosted Release compilation and unsigned IPA packaging are pending; native visual checks are delegated to the user. Manual checks: docs/HOME_CARD_MANUAL_CHECKS.md.

## Larger Home cards and compact Continue action — version 0.37.2 / build 95

Remove all anime poster badge overlays from Home. Keep the existing rounded panel style, with 128-point Continue Watching artwork, 112-point reading artwork and 88-point Up Next artwork. Watching cards fit the shelf's actual width up to 520 points; reading/upcoming cards use a roomier tablet grid and one column on compact panes or accessibility text sizes. A shared layout stacks artwork and metadata when necessary without imposing fixed card heights.

Replace the full-width prominent watch button with a small trailing Continue pill, retaining a 44-point touch area and the existing playback sheet. Keep this footer action outside the details NavigationLink so text and controls size independently. Retain episode selection, watched progress, chapter/page/source details, saved reader resume, MangaBaka routes, release times, filters, deduplication and Home section preferences. Manual checks: docs/HOME_CARD_MANUAL_CHECKS.md.

Validation at source handoff: whitespace, project/workflow YAML and Safari resource/version checks pass locally. Hosted Release compilation and unsigned IPA packaging are pending; visual/device verification remains delegated to the user. No broad UI run is requested.

## Compact badges and larger series artwork — version 0.37.1 / build 94

Refine build 93 from user feedback: keep My Library grid badge metrics unchanged, reduce rating/DUB fonts and padding in other listing contexts, and suppress all poster overlays in daily/weekly Schedule, Airing Now List/Grid and the small Home airing preview. Retain schedule time/source/catch-up text. Enlarge Related / You May Also Like posters to 160 points on phone and 200 on tablet with subheadline titles. Enlarge the main anime hero poster to 136/184 points, its banner to 280/360 points and its title; stack header content at accessibility text sizes or when the horizontal layout cannot fit. Preserve card and genre destinations, Library context menus and current broadcast progress semantics.

Validation at source handoff: diff whitespace, workflow/project YAML and Safari resource/version checks passed locally. The hosted iPhone/iPad Release compile and unsigned IPA are pending; native visual/device checking remains delegated to the user. Updated manual checks: docs/POSTER_CARD_MANUAL_CHECKS.md. No new broad UI runs are requested.

## Unified anime poster cards — version 0.37.0 / build 93

Use one reusable AnimePoster and shared badge overlay for anime listings. Match the Library reference: currently-airing dot at top left, available English DUB above a 10-point AniList rating at bottom right, dark translucent rounded backgrounds, and responsive sizing down to agenda thumbnails. Keep artwork inside the existing full-height row/grid bounds. Preserve navigation, independent genre taps, Library context menus, progress tracks and original-broadcast catch-up/countdowns.

Classic and unified Explore, search/season catalogs, related/recommended titles, adaptations from MangaBaka, combined libraries, Home, Airing Now, schedules and playback headers now share the artwork treatment. Discovery metadata keeps the title, current AniList list status and optional genres; remove duplicate rating/dub rows and list synopsis/format clutter. Detailed metadata, dub announcements and counts remain available in series details. Related/adaptation responses include the optional rating, broadcast and MAL-ID fields needed by the same existing dub store; posters make no new metadata requests. Missing evidence never creates a DUB or airing badge. Keep manga/novel posters and their routes unchanged.

Per the user's request, all long native UI/simulator suites require an explicit workflow dispatch with run_ui_tests enabled. Retain the normal Core check and universal Release compile/IPA packaging; remove the duplicate macOS Core run and make the extra build-job live-provider sweep opt-in. Existing UI expectations use the available-dub accessibility label and no longer require a DUB on an arbitrary title with unknown availability.

Validation at source handoff: local whitespace, YAML and Safari bundle/version checks passed. No local Xcode/Swift toolchain is available. Hosted compilation and IPA packaging are pending; native visual/device checking is intentionally left to the user. Manual checks: docs/POSTER_CARD_MANUAL_CHECKS.md.

## Balanced list artwork and Today highlighting — version 0.36.1 / build 92

Raise the phone list-cover default to 128 points in My Library and Explore. Migrate the former 76/90-point defaults once while retaining other custom widths and narrow-window constraints. Both lists now use the same aspect-fill artwork renderer and fill the complete card height, including the genre area. Library ratings, DUB badges, broadcast catch-up/countdowns, card taps and independent genre actions remain intact.

Highlight the entire actual Today section in the weekly agenda: header, all release cards, row spacing and empty-state row share a tint and a continuous accent rail. The styling follows the current local day independently of calendar selection and remains visible after its header scrolls offscreen.

Focused iPhone/iPad regressions cover wide, full-height artwork, badge separation, poster taps, iPad rotation, long Today sections in both appearances and empty-day highlights. Focused screenshots upload before the existing broader regression suites. Current hosted build and test results are recorded on PR #65.

## Library and anime details — version 0.36.0 / build 91

Library list and grid now share poster-embedded AniList ratings and a compact DUB badge for available English audio. List artwork fills the entire card height using aspect fill. Next-unwatched text retains the next original-broadcast countdown in both yellow (behind) and green (caught up); dub counts and the saved schedule-source preference cannot make broadcast catch-up green early. Missing or expired broadcast evidence stays neutral.

Anime details hide the tab dock and provide a scroll-independent right-side actions button for Edit Entry, Resume Episode and Find Manga / Manhwa. Outside taps and accessibility Escape dismiss the menu. Existing tracking, playback episode selection, source search and native back navigation are retained. A compact Aired / Dubbed / Watched row replaces the episode list; unknown values stay unknown and estimated dub totals retain their marker. Synopsis, metadata and additional information are visible without the former outer disclosures.

Validation: local diff, shell and JSON checks passed. Five core regressions and native iPhone/iPad UI journeys cover broadcast-vs-dub catch-up, countdowns, badge positioning, the overview, menu dismissal, editor/player navigation and swipe-back. Hosted compilation, packaging and simulator execution are pending for this commit.

## My Library presentation — version 0.35.1 / build 90

Rebuild anime Library grid cards as unified rounded poster/metadata panels, with ratings on artwork, aligned two-line titles, watched totals, a slim bounded progress track, next-episode text, dub counts and independent scrollable genre buttons. Compact list rows align metadata and genres beside the saved-size cover. Preserve saved layout, density, poster sizing, all sorting/status filters, native detail links and long-press playback/tracking actions. Combine layout/count/sort controls and adapt their arrangement at accessibility text sizes.

Remove the account button's custom circular surface beneath the native navigation-bar surface and inset its service badge inside a fixed 44-point hit target, addressing the overlapping rings and clipped badge beside My Library. Keep both accounts and account switching intact.

Native presentation journeys cover long titles in both appearances/layouts, detail navigation, saved grid selection, header/account hit targets, iPad rotation, accessibility text and unknown episode totals. Owned artwork/metadata fixtures are Debug-only. Local checks and hosted Release/native verification are pending at this checkpoint.

## Library and calendar — version 0.35.0 / build 89

Removed the visible play/+1/ellipsis stack from Library rows, posters and Airing Now. Native context menus retain playback, progress, tracking and list moves. Rebuilt Airing Now as compact neutral rows and Weekly Schedule as a seven-day date strip with selected-day highlighting, release dots and a time-led agenda. Today positioning, free full-week browsing, account-independent weekly access, saved filters and source certainty rules are retained.

Local whitespace, shell syntax and YAML parsing checks pass. The PR runs the existing Core and universal Release IPA jobs plus focused iPhone/iPad checks for context actions, correct playback episode, clean list/grid artwork, catch-up states, date selection, late loading, empty filters, appearance and week browsing. Native compilation and execution are pending at this checkpoint.

## MangaBaka discovery feed repair — version 0.32.2 / build 86

Rising in libraries and Hidden gems now request at most 20 titles, matching the discovery API contract. Ordinary catalog searches retain their normal paging limits. Discovery selections have no next page; duplicate or disallowed titles are filtered without replacing the provider’s ordering. Rising explicitly uses the last seven days.

If a discovery request returns 404, retry the same feed, limit and content settings once using MangaBaka’s documented full response schema. Cache a successfully decoded recovery. If both responses are missing, show a feed-specific refresh message instead of saying that a manga entry is missing. Authentication, rate-limit failures and unrelated searches do not use this retry.

Live HTTP inspection reproduced validation failures for the old limit=100 requests; both endpoints returned 20 titles successfully with the corrected limit, including the full-schema response. Four focused transport/contract regressions and one live app-client check cover the repaired requests. Hosted execution passed: five focused checks, zero failures, including the live app client for both discovery feeds. Universal iPhone/iPad Release compilation and unsigned IPA packaging passed at [workflow 40577219180](https://github.com/goon-123/AnimeCompanion/actions/runs/40577219180). [Download build 86 unsigned IPA](https://github.com/goon-123/AnimeCompanion/actions/runs/40577219180/artifacts/12768273069). App sources match packaging commit eec70d87dadcf1dd58364867615f1cb83b8b1cd8; the temporary workflow is removed from the PR. Device acceptance is left to the user.

## In-app anime links — version 0.32.1 / build 85

MangaBaka series now show Related anime from the exact linked AniList manga/novel identity. Tap a title to open its native anime detail page, including episodes and watch actions, on the current navigation stack. Multiple linked seasons remain separate choices. The lookup only accepts anime nodes with Source/Adaptation relations and respects AniList adult-content settings. No linked entry or a failed lookup retains an in-app anime search prefilled with the written title; errors offer Retry. The Anime jump reaches these links above the existing chapter/volume coverage notes. Remove the external AniList website action introduced in build 84.

Includes all build-84 swipe-back, category hit-target, compact-tag and coverage changes. Universal iPhone/iPad Release compilation and unsigned IPA packaging passed at [workflow 40567529391](https://github.com/goon-123/AnimeCompanion/actions/runs/40567529391). [Download build 85 unsigned IPA](https://github.com/goon-123/AnimeCompanion/actions/runs/40567529391/artifacts/12764901156). Device acceptance is left to the user. App sources match packaging commit 649e99e91726f11ec104f433473e4a6c0142b67a; the temporary packaging workflow has been removed.

## Swipe back and MangaBaka details — build 84

Version 0.32.0, stacked on build 83. Shared navigation stacks retain native interactive Back and add a public left-edge fallback for hidden bars, modal roots and split-detail browsing. Full-screen reader back routes through its existing save/close action, stops automatic scrolling and flushes progress/preferences. Full-screen artwork also closes with the edge gesture. Embedded WebKit page history takes priority; modal saving locks remain enforced.

Classic Explore expands the media buttons to a complete 44-point target and claims header whitespace so it cannot open the spotlight. MangaBaka tags start collapsed to eight, with one compact preview and full grouped expansion. Decode optional anime start/end notes without losing season text or breaking records with missing coverage. Add an Anime jump and the exact AniList manga/novel listing link from the existing source ID.

Local diff, shared-stack coverage and Safari resource/version checks passed. Universal iPhone/iPad Release compilation and unsigned IPA packaging passed: https://github.com/goon-123/AnimeCompanion/actions/runs/40558656917 . Download build 84: https://github.com/goon-123/AnimeCompanion/actions/runs/40558656917/artifacts/12762005044 . Automated suites and device journeys are left to the user. The immutable build-81 native runtime was reused after its source inputs matched. Application sources at the final PR head match packaging commit 4d30a53581883705fca80676260a30add2d697b3; the temporary packaging workflow is absent from the final diff.

## Saved MangaBaka accounts and account-page bar — build 81

Version 0.30.0, stacked on build 80. Add/select/remove saved MangaBaka identities without discarding other credentials. Atomic Keychain registry migration preserves the old single connection, persists selection and deduplicates verified server identities. Account switches isolate visible entries, late responses, token refresh and editor writes. Account-specific encrypted For you snapshots preserve the seven-day timestamp, survive switches and clear only on removing that saved identity. Fresh browser sessions support adding a different login. Replace the blank bottom strip with an inline library action.

Local diff, shell syntax and Safari bundle/version checks passed. New Core cases, native Keychain/store cases and three iPhone/iPad UI journeys cover restoration, removal, cache ownership, late requests and the inline action. Hosted Core/native execution, visual review and universal unsigned IPA packaging remain pending at this checkpoint.

## Content ratings and library defaults — build 80

Version 0.29.0. Stacked on account-switcher build 79. Independent persisted MangaBaka ratings and an unrated option are shared by Explore/search requests and immediate local filtering across shelves, recommendations, libraries, related titles and galleries. Retain the seven-day account-owned recommendation cache. One-time migration copies the old adult preference; AniList and video-source filtering remain separate afterward.

Initial library statuses are Watching / Reading / In progress, each independently configurable in Settings and library sort menus. Reading/combined sorts and directions persist separately; Anime adds All, release year and completion and saves reverse direction. Automatically load remaining selected-library pages so final search/sort covers all entries; retain cancellation/generation checks, partial results and retry.

Local checks: diff whitespace, simulator shell syntax and Safari bundle/version consistency passed. No local Swift/Xcode toolchain is available. Core type checking/execution, hosted iPhone/iPad journeys, visual review and unsigned Release packaging are pending. Native tests use neutral owned metadata and a two-page reading library; no real account mutations are part of these checks.

## Series headline matching and publisher search — build 77

Version 0.27.1 fixes the series-detail Headlines route, which previously required an exact season title inside the current small RSS batch. Match full English/romaji/preferred aliases and conservative base titles by removing explicit terminal season/part/cour markers. Preserve intrinsic numbers and short ambiguous names. The same anime aliases improve News For You matches.

Search Anime Corner's public title listings with up to two distinct base-title queries, in parallel with the existing recent feeds. The publisher's `/feed/?s=…` route ignores the search query, and `/?s=…&feed=rss2` returns HTML; neither supplies a reliable filtered RSS archive. Use `/?s=…`, validate its search surface and echoed query, and parse only listing cards, title, original link, displayed date, image URL and short excerpt. Require a recognized empty-search marker for successful empty results. Filter returned headlines locally and deduplicate after title matching. Reject a changed page, challenge or unrelated publisher URL rather than silently treating it as an empty search. Full articles stay on their publisher pages.

Keep title searches separate from general News feeds. Bound the cache to 40 series and 40 stories each, use 15-minute reuse, five-minute automatic failure cooldown, seven-day stale retention and explicit-refresh bypass. Share concurrent requests, restore bounded validated metadata from disk and preserve available stories if either the feeds or an archive alias fails. Series pages start with their own unread filter, show relevant loading/outage/empty states and retain ordinary bookmarks/history/topic/source/date controls.

Local live HTTP inspection verified the actual search page for the user-reported base title: ten listing cards, all ten with matching Apothecary Diaries headlines, and the expected echoed search term. This checks the public route and markup, not an installed app. Eleven owned Core regressions cover aliases, intrinsic numbers, safe query encoding, parser contracts, rejecting unrelated results, cache restart/expiry/corruption, independent outages, explicit empty refresh and request coalescing. Add an opt-in live search contract and a focused native News journey for season/base/archive matches, unread-filter isolation and saving an archive story into the main Saved collection.

Validation: local Swift 6.1.3 Core passes all 440 cases (nine opt-in live cases skipped, zero failures), including all eleven new cases. The new live Swift publisher-search contract passes separately for the exact user-reported season title. Native app/UI source passes the Swift frontend syntax parser; Safari resources/version, YAML/JSON and clean diff checks pass. Native iPhone/iPad type checking, the focused UI journey and Release packaging still require the hosted Xcode build. The existing focused News jobs include the new journey; broader simulator suites remain opt-in.

## Combined Explore designs & Airing Now poster grids — build 76

Version 0.27.0. Explore defaults to a single discovery home for anime, manga, manhwa and novels, without the Anime / Manga & Novels switch. Mix provider-scoped stories in Trending and Spotlight, then offer seasonal/upcoming anime, novels, trending reads, hidden gems, the existing weekly recommendation shelf, and full format catalogs. Search both catalogs from one field with independent loading, errors, retries and pagination; an unavailable catalog never blocks the other. Content settings filter before selection and on every render. Keep anime adaptations distinct from their manga/novel entries and preserve the original native details and tracking routes.

The layout button and Settings → Explore design offer Discovery shelves, Mixed poster grid and Classic sections. Classic restores both original pages, the remembered media section and the existing anime display/iPad preferences. Combined Explore uses full-width pages on iPad. Saved layouts do not change account connections or library content. Airing Now gains a remembered List / Grid picker; poster cards retain catch-up grouping, watched/aired counts, next-release times, source selection, the behind filter, playback and progress actions.

Five focused Core cases cover mixed identities, overlaps, format balance, adult filtering and design defaults. Four dedicated journeys per device are prepared for both provider routes, independent search paging, a provider outage, replacement of an in-flight search, all three designs, saved choices, Airing Now controls and rotation using owned Release-excluded metadata/artwork. Earlier native fixtures explicitly select Classic. Local Swift grammar parsing, diff, shell syntax, workflow YAML and Safari resource/version checks pass. This is syntax validation, not Swift type checking. There is no local Swift/Xcode toolchain in this workspace, so Core execution, native compilation, simulator checks, screenshot review and packaging remain unverified.

The user approved publishing this feature branch and opening a PR. Hosted Core, native iPhone/iPad, screenshot review and universal Release packaging are pending; record actual results and the build-76 artifact after CI completes.

The first hosted run passed Core (428 Linux / 431 macOS cases, zero failures), public-provider contracts, native runtime/Safari checks and universal Release packaging. Its iPad journeys confirmed saved grid choices and Airing Now progress/rotation. Search exposed an input beneath the adaptive navigation bar's hit area; use the native navigation-bar search field so UIKit owns its placement/focus. The Classic UI did restore, but its parent accessibility identifier masked the two option identifiers; explicitly contain its accessible children. Retain and rerun all behavior assertions with the native search field and corrected option identities.

Includes the News, reader, library and bottom-tab work from builds 74–75. Shared extension-runtime compatibility is unchanged by these presentation changes.

## News discovery, saved stories and reading history — build 75

Version 0.26.0 replaces the headline list with a daily briefing, a featured story, publisher excerpts, adaptive cards and a persistent compact layout. Latest / For You / Saved / History share search, topic, publisher, date and read-status filters. Follow topics, mute phrases, choose publishers, sort stories and mark a selection read. For You explains title matches from loaded AniList/MangaBaka libraries and followed topics; Dubs start followed. Saved metadata stays available when a publisher or phrase is muted, and manual bookmarks are not silently evicted. Both in-app reading and Safari handoff record read status and local history. Weekly/monthly reading highlights describe this device's activity.

Restore a bounded per-publisher disk cache immediately, reuse fresh feeds for 15 minutes, and bypass that interval on explicit refresh. Failed sources retain successful headlines for up to seven days with visible availability notices. Canonical publisher/LiveChart URLs collapse after source selection. Full articles remain on publisher websites. Card hit areas are constrained to their visible bounds so fill-scaled artwork cannot intercept bookmark controls on wide screens. Includes build 74's reader, library and tab customization changes.

Validation and the unsigned universal IPA are recorded in [PR #52](https://github.com/goon-123/AnimeCompanion/pull/52). Fifteen owned News Core cases cover parsing, legacy decoding, topics, composed filters, personalization, deduplication, persistence and cached/outage refresh behavior. Three focused native journeys per device cover bookmarks and preferences across relaunch, disabled publishers, read/history filters, partial-source failures, search, personalization and iPad rotation. The bookmark journey asserts the saved state immediately after tapping, guarding against image hit-area interception. Screenshots use the full display after layout settles. Fixtures use owned RSS/artwork and are excluded from Release. Existing Core, provider, runtime, Safari/WebKit, universal packaging and four reader/library journeys per device remain in CI; long broad simulator suites remain opt-in. Private-account and physical-device acceptance remain separate from fixture-based checks.

## Automatic chapter continuation & library/navigation customization — build 74

Version 0.25.27. Enable automatic next-chapter loading by default, with an opt-out in reader settings. Gate automatic advance on actual reading motion, the chapter end, every image succeeding, an active unobstructed reader, an unzoomed canvas and a next chapter. A per-chapter claim rejects duplicates/old events. Flush completed progress before changing chapters, prefetch at most one next page list, consume an in-flight prefetch rather than duplicate it, and retain explicit auto-scroll across automatic transitions. Manual chapter changes and app switches still pause scrolling. Failure leaves the existing source/Retry flow; final chapters never loop or auto-close. Invalidate queued canvas callbacks on teardown and check their original chapter before applying progress.

Fix the screenshot's MangaBaka header: a centered larger fit-mode cover and full-width centered title on narrow/accessibility layouts; a centered-alignment side-by-side composition on wide screens. Add saved manga-library grid/list layouts. A separate Library media filter adds All while keeping Anime/Manga & Novels views and Explore's existing filter. Combined rows use provider-scoped IDs, original progress units and correct detail routes. Merge/search/status/content filtering is local; partial-provider errors and remaining book pages are explicit. Existing remote account separation/writes and anime-only tablet presentation are preserved.

Persist tab order and visibility, defaulting Manga hidden. Prevent an empty tab bar, sanitize old/malformed/duplicate stored IDs, and fall back to the first visible tab if the active tab is hidden. Apply on Settings dismissal, keep Settings reachable on each root, and open source-search/genre/schedule sheets when their tab is hidden without modifying the saved visibility. Hidden sources, history, saved manga and progress remain intact.

Validation: local diff, Safari resource/version and shell checks; eight owned Core cases for tabs, automatic-chapter safety/default migration and combined identities/progress/filtering. Four focused UI journeys on each device use Release-excluded neutral metadata/owned art for grid/list, cover geometry, hidden-tab source handoff, Settings/visibility persistence, automatic next/opt-out and failed-image retry. The existing broad/long simulator suites stay opt-in. Hosted compile/test results and IPA availability are recorded on the PR. Private MangaBaka/AniList accounts and arbitrary live sources still require device acceptance.

## Weekly For you cache & native publisher browsing — build 73

Version 0.25.26. Save For you for seven days from the last successful request, including successful empty results, and remove the previous five-minute/30-second refresh windows and warm-profile retry. Reuse across library edits, scrolling, details/back and restarts. Content changes filter saved records immediately without invalidating the list; enabling additional ratings can use explicit Refresh for a new selection. Manual refresh/pull-to-refresh bypasses expiry and starts a new interval after success. Expired data is checked on screen appearance/foreground. Errors retain previous data and its timestamp; automatic failed-load retries have a five-minute cooldown.

The private feed and optional public rating-lookup response are stored together in one AES-GCM encrypted, size-bounded, backup-excluded file, separate from the public catalog cache. The Keychain-held connection secret supplies the key; access-token rotation re-encrypts the loaded snapshot without resetting its age. Restore happens before publishing a connected account. Account changes/disconnect clear the snapshot, and attempt ownership rejects late completions. Private library data stays memory-only. Cache-write failures are visible without hiding successfully loaded titles.

For you and See all open the same saved recommendation selection in a searchable native poster grid/detailed list with update/refresh dates and series navigation. Publisher chips open paginated native catalogs via publisher_id, or the v1 publisher-name filter for legacy metadata. Publisher filtering composes with genres/tags, text, format, status, ratings and sort, and can be removed in Discovery filters. It never silently becomes a title-name search.

Spotlight remains the first eligible Trending result. No rotation timer is added. Trending uses the existing 15-minute public cache; pull to refresh bypasses it, and an unchanged leading result keeps the same Spotlight series.

Focused owned Core tests cover weekly boundaries, empty results, explicit-refresh timestamps, stale failures, in-flight joining, policy changes, account/reset rejection, snapshot identity/hydration and publisher query composition. macOS Core additionally exercises encrypted restart, account-secret mismatch, tampering, token rotation, invalid/oversized replacement preservation and clear. The required public MangaBaka checks now exercise publisher-name and publisher-ID catalogs and paging through the app client. This workspace has no Swift/Xcode toolchain; hosted checks and the unsigned IPA are recorded on the PR. Native private-account recommendations and the user's installed phone/iPad interactions remain device checks. Existing Safari, tags, expandable Links and reading-source changes from build 72 are preserved; long simulator suites remain opt-in.

Protocol evidence: [MangaBaka API changelog](https://mangabaka.org/data/api/changelog), [publisher-ID client](https://github.com/Oazzies/MangaBaka-App/blob/6442ae386bcf2d6003c006a2d0d8f48f1866f628/lib/features/publisher/services/publisher_search_service.dart), [legacy publisher-name filter](https://github.com/Oazzies/MangaBaka-App/blob/6442ae386bcf2d6003c006a2d0d8f48f1866f628/lib/features/browse/screens/browse_results_screen.dart). Implementation and test metadata are independently written.

## Recommendation recovery, Safari opener compatibility & entry layout — build 72

Version 0.25.25. Repair recommendation decoding to prefer `results` and tolerate an individual malformed record, hydrate missing ratings using an identity-checked, public credential-free batch request, and normalize rating strings before filtering. The grouped lookup and private feed/status responses are not persisted. Add the service readiness endpoint and distinct unloaded, unavailable, content-filtered and building/stale-profile messages. Empty responses expire after 30 seconds; one warm/unknown-profile retry runs while Explore stays open. A visible Refresh action and website link remain available. Loaded cards retain the scrolling/navigation protection from builds 70/71.

Safari now defaults to VidHub’s minimal `/open` compatibility URL. The `/play` resume alternative preserves position without overriding the media filename with a webpage title. Users can change the preferred opener, try the alternative per stream, copy the exact stream URL, and test both openers with MDN’s public sample. Signed URL bytes, session-only storage, explicit-tap pausing and private account isolation remain covered. Core launch construction and WebKit decoded-stream playback checks cannot verify installed VidHub playback or access to a provider requiring Safari cookies/referrers/DRM. Safari pages must be reloaded after an extension update.

Entry tag options and expansion default to all. Fold long link lists with a count and every distinct HTTPS URL; put the installed-source search immediately below the library action. Local Node/resource/diff checks and hosted Core/live batch/WebKit/native Release results are recorded on the PR. Manual acceptance remains necessary for the user’s private recommendation feed, actual Safari → VidHub playback, the two sample opener tests, link disclosure and source-action placement on phone/iPad. Long simulator suites remain opt-in.

## Account-owned recommendation requests — build 71

Version 0.25.24. Build 70 retains the For you data/layout during scrolling. Complete request ownership by retaining the active task in MangaBakaStore, so a disappearing Explore screen cannot cancel shared work immediately before another appearance joins it. Identical concurrent callers await the same task; account, revision and content-policy changes cancel older work and the existing attempt guard rejects its late updates. Disconnect clears both task and private state. Existing cards stay visible through refresh. No private data is written to disk. The seven lifecycle tests and regular Core/Safari/runtime/Release checks run on the follow-up PR; hosted results and the build-71 IPA are recorded there. Real iPhone/iPad scrolling/navigation still needs a device check; longer simulator suites remain opt-in.

## Stable MangaBaka For you shelf — build 70

Version 0.25.23. The recommendation row previously owned a `.task` inside a vertical lazy section and cleared its cards whenever that task restarted. Move the request to the Explore screen and retain its state in the account store. Completed and concurrent identical requests are skipped, including successful empty results. Explicit refresh and library-revision updates preserve existing cards; cancellation is retryable and failures retain the last result with a retry action. Account disconnect/switch clears recommendations and rejects late results. Content-policy changes immediately filter cards and invalidate older requests. Private recommendations remain memory-only.

Use an eager stack for the small fixed set of vertical Explore sections while retaining lazy horizontal cards, and remove the manga section entrance opacity animation to keep scrolling sections visible. Pull to refresh also refreshes personal recommendations. Seven owned Core regressions exercise the actual lifecycle state, including rapid repeated appearances, stale requests, cancellation, refresh errors and account/content isolation. Hosted Core and iOS Release validation are pending on the PR; this workspace has no Swift/Xcode toolchain. Manual acceptance: open Manga & Novels, scroll For you offscreen and back repeatedly, open/back from a title, refresh, and check iPhone/iPad plus mature-content changes. Longer simulator suites remain opt-in.

## Safari repair & deeper MangaBaka exploration — build 69

Version 0.25.22. Recover Safari detection with partial/stale sender tab metadata, reinstall missing observers during manual scans, and tolerate unavailable session storage with a memory-only cache. Add an explicit page-based handoff from the stream picker for manual/embedded playback, without changing auto-prompt preferences or attaching anime tracking callbacks.

Add searchable MangaBaka genres/tags and content-rating navigation; combinable include/exclude tag filters; more informative poster cards and a persistent detailed-list option. Expand series details with section links, licensing/publication/publisher data, alternative titles, normalized provider scores, hierarchical weighted/spoiler/implied tags, a cover gallery and full-size viewer, real relationships/similar/readers-also-like sections and supplied overlap counts. Preserve explicit mature-content settings and apply them to covers and recommended records. Private library/account behavior is unchanged; novels remain metadata/tracking rather than a text reader.

The public API contract probe verified 46 genres and 7,151 tags on implementation day, plus the actual covers and recommendation response shapes. All new fixtures are owned neutral metadata. The first foundation head passed hosted Core, runtime, Safari and Release checks. Final UI-head checks are recorded on the PR. No Swift/Xcode toolchain is installed in this workspace; native compile uses hosted Xcode. Device acceptance remains necessary for native Safari-to-VidHub launch, phone/iPad navigation, tag selection, mature-rating switches, cover zoom/swipe and recommendation navigation. Long simulator suites stay opt-in.

## MangaBaka discovery & reading library — build 68

Version 0.25.21. Add a shared Anime / Manga & Novels selector to Explore and My Library. Written discovery uses MangaBaka's real public API, with native cover rails, a spotlight, six format tiles, search/status/format filters, paginated browsing and full series details. No library rail appears in Explore. The Manga tab remains the installed-source/reader hub; hand off title aliases rather than incompatible catalog IDs. Novels are metadata/tracking only, not a text-reader implementation. Written mode uses full-width native navigation on iPad without overwriting the anime split-layout preference.

Account integration uses ASWebAuthenticationSession, independent PKCE/state, strict callback/issuer/age checks, refresh rotation and this device's Keychain. Build 68 configures the public OAuth client ID supplied by the project owner for Anime Companion's native public application, with redirect `animecompanion://oauth/mangabaka` and profile/library/offline scopes. The normal account screen now offers sign-in directly; optional custom app IDs and user-issued API keys are under Advanced connection settings. Blank/whitespace-only overrides use the bundled registration, and existing custom IDs can be reset. No client secret or personal token is in the build. Live sign-in and private library writes still require user/device acceptance; no private account was accessed here. My Library provides reading statuses, paging, loaded-title filtering and confirmed explicit editing/removal; changes preserve dates/lists and other unowned fields. There is no automatic reader-progress synchronization.

Fix the Release compile failures by closing the reading-progress error/retry section correctly and extracting a smaller library-row view with preformatted chapter/volume labels. The row no longer combines LocalizedStringKey-only numeric interpolation with String concatenation. Core/runtime/Safari checks passed on both prior heads, but Release compilation failed; hosted checks must run again for the corrected build 68.

Public requests use an isolated cookie/credential-free redirect-rejecting session, bounded memory/disk catalog caching, request coalescing, search pacing and 429 cooldowns. Authenticated responses do not enter that cache. Account changes clear private state and invalidate outstanding work. Default safe/suggestive allowlists plus immediate local filtering apply to browsing/details/library/recommendations. Private lists remain unchanged on the service when content is hidden or the account disconnected. Failed refreshes retain the last displayed data.

Owned Core tests cover v1/v2 title/cover/numeric normalization, recommendation aliases, identity and URL validation, adult filtering, query encoding, pagination, cache restart/coalescing/failed refresh, no private cache/header leakage, cooldown, explicit-null writes and untouched fields, HTTP failures, PKCE callback validation and refresh-token rotation. An opt-in live public check exercises actual catalog/search/details/format/pagination/discovery endpoints without account access. Local diff/resource checks and hosted Core/Release IPA results are recorded on the PR. Long simulator suites remain opt-in per the user's manual-device-testing preference. No Swift/Xcode toolchain is installed in this workspace.

Manual acceptance: catalog switch, six formats, search/filter/page, series details/back, installed-source handoff, your own OAuth or key connection, add/edit/check website/remove, disconnect/account switching, large text and iPad rotation. Data sources and license attribution are visible in Explore, details, Library and Settings/About. Shared Java/Kotlin roadmap estimate remains **approximately 94%**, unchanged by MangaBaka work.

## Poster navigation, LiveChart headlines and faster reading — build 66

Version 0.25.19. The large Explore poster opens the series through the shared phone/iPad navigation route. Remove the featured expand icon and image modal; keep separate Watch, details and Library actions. Artwork viewing on details and in Visuals remains available.

Add LiveChart.me's public headlines RSS feed to the native News list and source picker. The feed has been identified in public GitHub clients, and its GUID/external-link/enclosure/date contract is evidenced by an existing public XML fixture. Implement independently with neutral owned tests, without copying news text or images into the repository. Require a LiveChart headline GUID before accepting external public HTTPS links; retain the other sources' domain restrictions. No social/video HTML thumbnail requests are made for LiveChart entries without feed images. LiveChart automated access is blocked here, so current live delivery remains a device check.

Raise both reader scrolling modes from 240 to **1,200 pt/s**, with quick preset menus and the settings slider. Keep saved choices, fine plus/minus controls, release/pause behavior and the existing elapsed-time motion calculation. Extend the existing persistence bounds and high-speed/chapter-end regressions.

Follow the agreed manual-testing workflow: ordinary CI still runs Core, runtime, resource and Release IPA checks. The longer simulator UI suites require the workflow-dispatch `run_ui_tests` option; they are available but not run automatically. Existing UI expectations follow the new poster action and speed menu. Local source/resource/diff checks and hosted compile/Core results are recorded on the PR; this environment has no Swift/Xcode toolchain. Manual checks: poster → correct series/back/swipe; News → LiveChart.me headlines and thumbnail/source opening; reader → fast preset, release/pause and saved speed after reopening.

References: [headline client endpoint](https://github.com/lkaijie/ani-sched-api/blob/9d14472436539fbecd5f35b7c66aa73f6fc4f915/ani_sched/config.py), [RSS schema sample](https://github.com/hunt-g/nyaa-torrent-search-py/blob/4ca65b697cf3475d66e539d466ac4671ffa60906/src/feeds/livechart.xml). Shared Java/Kotlin roadmap estimate remains **approximately 94%**, unchanged by this batch.

## Native LiveChart artwork galleries — build 65

Version 0.25.18. Per-title Visuals now loads the LiveChart gallery into a native adaptive grid, with full-size expansion, horizontal paging, previous/next controls, captions, available copyright credits and pinch/double-tap zoom. AniList artwork remains available; a missing mapping or denied/unavailable page uses MyAnimeList pictures through Jikan when possible and explains the fallback. Standard next-page links stay within the same title. Partial pagination and failed refreshes retain useful images and are labeled. LiveChart is an artwork source only; native tracking stays on AniList.

Match the unmodified public AnimeAPI index by unambiguous AniList/LiveChart IDs and reject contradictory MAL IDs. The current index distinguishes AniList 178789 / MAL 59193 / LiveChart 12735 from the later part, AniList 217434 / MAL 65077 / LiveChart 13827. Gallery metadata uses a bounded disk/memory cache, concurrent requests coalesce, and denied/rate-limited hosts observe a cooldown. Public requests use an isolated cookie-free session and never copy browser authentication or evade access restrictions. SwiftSoup 2.14.3 is pinned; software/data credits are bundled and visible in Settings.

Meaningful Core regressions cover the four character cards, malformed markup, full-size versus thumbnail URLs, caption credits, hostile URLs, pagination, conflicting season mappings, concurrent requests, credential absence, denied-source fallback, disk restart, failed-refresh preservation and partial galleries. New dedicated iPhone/iPad UI checks use clearly labeled owned drawings and the production HTML/JSON parser, client, image pipeline, grid and viewer. Hosted results are recorded on the PR; there is no Swift/Xcode toolchain in this local environment.

Live-source limitation: this environment cannot inspect LiveChart pages because automated access is blocked; the public gallery contract is evidenced by AnymeX source, not a current live-page replay. A direct Jikan request for MAL 59193 returned HTTP 503 here. Owned fixtures do not certify either public service or prove that all four actual Mushoku Tensei character images currently load on a device. The PR retains that manual acceptance check explicitly.

The first native compile identified an inherited build-64 News binding error (`$navigation.news.path` traversed a constant). News now uses the existing full-width AnimeTabPane, which directly observes its TabNavigationState and binds the published path. Gallery entries also use a typed AnimeVisualsRoute throughout the stack, so opening anime details does not mix value navigation with direct view pushes. At the preceding commit, the iPhone journey passed character cards, pagination, swiping, pinch zoom, panning and fallback; its final anime-details transition exposed this routing issue. The assertion is retained and both device journeys rerun. The visuals scope now includes the existing simulator crash watcher.

Shared Java/Kotlin roadmap estimate remains **approximately 94%**, unchanged by this artwork feature.

## Fluid catalogs, manga history and native anime updates — build 64

Version 0.25.17. Replace the empty Explore startup with a stable catalog skeleton, fade/glide the featured panel and shelves into place once, and cross-fade downloaded artwork. Cached refreshes keep existing content visible. Reduce Motion removes the entrance movement and shortens the fade.

Add a confirmed Clear Manga History action under Manga → History. It clears every recent-reading timestamp, including hidden/filtered titles, and Continue reading. Saved titles, exact chapter positions/read flags, pinned/recent sources and reader preferences are kept. The mutation uses the existing atomic store; a failed write does not publish a cleared state.

Remove the LiveChart metadata/tracker picker, website browser, ID-mapping client and settings option. Existing selections are retired; AniList tracking/progress stays native. Add Schedule, Visuals and Headlines shortcuts on anime details. Schedule reuses the native broadcast/dub data; Visuals displays AniList posters/banners and available trailers; Headlines conservatively matches title aliases in the current publisher feeds. News also opens the seasonal/upcoming artwork gallery. These are native equivalents, not a scraped LiveChart feed or a complete visual/news archive.

Offline coverage includes persisted history clearing and preservation, content filtering/deduplication, headline alias/boundary matching, a deliberately delayed catalog/artwork fixture, native update navigation and a confirmed history-clear/cancel/relaunch journey. Hosted Core runs 327 tests (5 skipped, no failures), Rust runs 221 tests and the universal IPA builds. Device checks now pass the startup reveal and native Schedule/Visuals/Headlines links on iPhone and iPad, and the history-clear/cancel/relaunch flow passes on iPad after the first iPhone pass. The loading skeleton fits the viewport and retains independent accessibility identities. The fixture reuses its owned bitmaps rather than repeatedly generating them on the UI thread. News uses the app's bound navigation path and typed anime routes, including related titles; the extra navigation check is rerunning. The existing iPad search keyboard-focus regression remains unresolved and is recorded separately on the PR. Current native results are recorded there.

Shared Java/Kotlin roadmap estimate remains **94%**; this batch changes app presentation and local reading history, not shared-runtime coverage.

## Consistent reader scroll speed — build 63

Version 0.25.16. Build 62 was merged as PR #43. Its source bridge and all 71 native runtime tests passed on iPhone and iPad; iPhone reader checks passed. The iPad reader test exposed slow-speed motion being lost between display frames.

Keep fractional scroll targets across frames rather than repeatedly adding tiny steps to a rounded UIKit offset. Use elapsed display time while bounding long pauses, reset the clock on stop, and follow external position changes. Add deterministic tests across 20/30/60/120 Hz and 2×/3× display scales, plus speed changes, release/reset, position jumps and chapter-end bounds. The native hold/release/speed test now holds long enough to measure slow scrolling reliably. Hosted verification is recorded in the follow-up PR.

The shared Java/Kotlin estimate remains **94%**; this change affects reader pacing.

## Requested source fixes, manga hub and hold scrolling — build 62

Version 0.25.15. Preserve each extension's bounded title metadata across catalog, saved-title and fresh-runtime refresh operations. Fix Toonily's URL value equality, MangaBall's Kotlin ByteArray request-body defaults, ISO_LOCAL_DATE_TIME parsing/formatting and callback interface loading. All three requested APKs now complete catalog/details/dated chapters/ordered pages/image-byte flows against neutral owned responses. MangaBall evidence covers its English identity (index 8), not all 42 identities.

Refresh the manga hub with a continue-reading rail, saved cover grid, history cards and adaptive pinned/recent source cards. Add hold-to-scroll (release to stop), quick speed controls, a 15–240 pt/s settings slider and a saved gesture preference. Preserve existing reader preferences and accessibility/navigation routes.

Local validation and native CI results are recorded in the PR. The [build-62 evidence](docs/manga-compatibility/requested-sources-build62.md) explains the exact APKs, source fixes, reader behavior and verification limits. Shared Java/Kotlin roadmap estimate: **93% → 94%**; broader coroutine/reflection/collection/date work remains. Controlled responses do not certify live website availability.

Build 61 was merged as PR #42. Its source-image header fix is retained: an extension's absent Referer is not silently added back.

## Constructor reflection and ISO date resolution — build 60

Version 0.25.13. Add actual constructor lookup/invocation, declared/public executable enumeration, access overrides, parameter/declaring-class/modifier/varargs metadata and Java equality/hash contracts. Declared exception types are decoded from real bounded DEX Throws annotations. Abstract/enum construction, wrong arguments and guest failures remain errors; VM budget/depth errors are never wrapped as guest exceptions. Reflection now lays out long/double arguments in Dalvik word slots, and Float/Double boxing interprets raw register bits correctly. Cached loaded Class objects remain GC roots; wrapper TYPE objects provide canonical primitive method metadata.

ISO_DATE_TIME now resolves strict dates, optional seconds/fractions, explicit offsets, default formatter zones and bracketed IANA regions. Covered local/zoned/Instant conversions and date arithmetic retain sub-millisecond remainders. Other formatter patterns/temporal operations and the full Java calendar range remain unfinished; chapter upload timestamps intentionally remain milliseconds. Dynamic proxies, generic/Kotlin reflection and the coroutine/collection scope listed in [progress](docs/manga-compatibility/java-kotlin-progress.md) are still open.

Senkuro 1.6.0 and Senkognito 1.6.0 execute checksum-pinned owned catalog, details, dated chapters, ordered pages and image transport. Their invalid-date fallback is the actual published extension's zero value. These are offline parser/interpreter replays, not live-site certification. A native Swift/C/Rust case reuses the same GraphQL fixtures; native iPhone/iPad and IPA checks await hosted CI.

Local validation: 211 Rust regressions, 16 audit/evidence/privacy tests, reference-JVM constructor/ISO contracts and reproducible Kotlin/D8 fixture, warnings-denied Clippy, formatting, license generation and version/resource/shell checks. The exact build-59 generated interpreter cache is preserved and upgraded; unknown edits are rejected unchanged. The [focused matrix](docs/manga-compatibility/build60/compatibility.html) inventories 4/4 APKs, enumerates 6 identities and records 44 production C-ABI probes against code `e59346af7b93a7949ad5996df52e15cee0036a6b`, with zero expected cells left unexecuted. Four rows have complete owned flows; the other two Komga identities remain unverified. [PR #41](https://github.com/goon-123/AnimeCompanion/pull/41) tracks hosted results. Its Linux runtime workflow passed at the code commit; native/IPA and full-catalog results are still pending.

Shared Java/Kotlin estimate: **90% merged baseline → approximately 93% with this proposed PR**. It is not 100% and does not count API registrations or newly reachable readers as full runtime coverage.

## Cooperative coroutine scheduling and JVM contracts — build 59

Version 0.25.12. Extend the single-threaded guest runtime with a bounded, VM-rooted cooperative event queue. Delayed/yielded tasks, pending await/join, ordered awaitAll (including guest collection iterators), nested child completion and failure propagation retain their real continuations and results across GC. Cancellation waits for finally completion; supervisor isolation and timeout/dispatcher restoration have compiled Kotlin tests. Synchronous app entry points pump pending work inline instead of leaking suspension tokens to Swift. Existing browser-backed reader regressions remain covered. No new OS-thread parallelism, general channels/flows/cancellation handlers or complete dispatcher/start semantics are claimed.

Java field lookup/get/set now respects real declarations, hidden parent/child slots, static initialization, access overrides, primitive widening and reference assignment. The shared DEX field-access instruction now resolves its declared owner, fixing a parent constructor writing into a same-named child field. Existing fieldless host delegate injection behavior is preserved separately; dynamic proxies, constructors/generic metadata and broader Kotlin reflection remain unfinished.

Instant/Duration value equality, ordering, hashes and strings preserve nanoseconds; precise Instant offsets retain pre-epoch sub-millisecond values. Standard TimeUnit conversions use integer truncation and signed saturation. Formatter/chapter transport remains millisecond based, with remaining formatter/calendar ranges and collection/view contracts still open. MangoLibreria 1.6.4 now loads its factory/settings after the TimeUnit class fix, but reading reaches a separate OkHttp connectTimeout(TimeUnit) overload gap. It is not claimed as a complete reader.

Local validation: 206 Rust regressions, 16 audit/evidence/privacy tests, warnings-denied Clippy, formatting, pinned APK/interpreter/probe checksums and Safari resource/version checks. The field/time contracts also pass on the reference JVM, and the Kotlin/D8 fixture rebuild matches byte-for-byte. The exact known build-58 interpreter cache is preserved and upgraded; unknown edits fail verification unchanged. Hosted runtime, iPhone/iPad and IPA results are recorded on the PR when available.

Shared Java/Kotlin roadmap estimate: **85% merged baseline → approximately 90% with this proposed PR**. This is a rough engineering estimate, not a measured percentage of working sources, API surface or time. See [remaining scope](docs/manga-compatibility/java-kotlin-progress.md). No new complete source reading flow is claimed by this batch; Komga/Jinman and earlier owned reading regressions remain passing. The [focused matrix](docs/manga-compatibility/build59/compatibility.html) covers 7/7 inventories, 9 source identities and 70 production C-ABI probes against code `10f7dee7091e5abc6cf8205807ba36c2be0727f2`, with zero unexecuted expected cells. Six rows retain complete owned-flow evidence, two are unverified and MangoLibreria remains blocked by the named OkHttp overload. [PR #40](https://github.com/goon-123/AnimeCompanion/pull/40) tracks hosted results.

## Kotlin collections and lazy sequences — build 58

Version 0.25.11. Continue the shared Java/Kotlin task with reference-array first/last/indexOf, actual default-map wrappers, Kotlin deque list/queue operations, character-range iteration/random selection, UTF-16 character lists and the FunctionAdapter interface. Map defaults retain their backing map, distinguish absent keys from stored nulls, call the real guest provider only through getValue and retain callbacks through GC. Typed deque arrays, ordering, self-addition and Java List equality/hash behavior are exercised by compiled Kotlin code. Guest callback errors, VM budgets, depth and operation deadlines propagate.

Line sequences split lazily on CR, LF and CRLF, retain trailing empty lines, reflect CharSequence changes before iteration and stop before unrequested lines. Shared iterator-based map/filter/first/toList operations preserve laziness and guest callbacks; the older native sequence consumers now use bounded virtual iteration for guest/lazy inputs. Immutable strings are scanned once as lines are consumed. The decoder now combines DEX modified UTF-8 surrogate pairs correctly, fixing supplementary characters, and rejects malformed byte sequences. Full unpaired-surrogate String semantics and arbitrary sequence/collection APIs remain outside this batch.

Nine exact published APKs reproduce nine distinct missing shared API/type blockers on the merged build-57 runtime. All nine are absent from the targeted post-change preflight. WaManga and HentaiHere execute complete owned catalog/details/chapters/ordered-pages/image flows; Webcomics verifies latest-catalog selection and its guest user-agent interceptor; Comicabc verifies catalog/details/chapters and remains partial because its reader needs separate JavaScript array-result support. Generic preflights do not establish those other sources' complete reading support. Two native Swift/C/Rust regressions share the neutral fixtures. Komga/Jinman regression coverage remains included.

The 201-test local runtime suite and 16 parser/evidence/privacy checks pass, along with warnings-denied Clippy, formatting, pinned interpreter/APK/probe checksums and Safari resource/version checks are validated for this batch; exact final counts and hosted results are recorded on the PR. The app-owned Kotlin/D8 fixture rebuild is byte-for-byte reproducible. The interpreter's exact known build-57 cache migrates safely; unknown edits are rejected without being discarded.

Estimated progress for the shared Java/Kotlin roadmap item: **80% merged baseline → approximately 85% with this PR**. This is a rough engineering estimate, not a measured percentage of APIs, compatible sources or time remaining. General coroutine scheduling/parallel execution, advanced reflection/proxies, remaining date/calendar contracts and broader collection/sequence behavior still need work. Track the estimate and remaining scope in [Java/Kotlin progress](docs/manga-compatibility/java-kotlin-progress.md). The [build-58 focused matrix](docs/manga-compatibility/build58/compatibility.html) inventories 11/11 APKs, enumerates 25 source identities and records 185 production C-ABI probes against code `c6bd98f28d9a1ce32e3f35ec0737ea9f2b9ab5d2`. Four source rows have complete owned flows and no missing API groups are observed in these selected probes. Hosted CI and the matrix distinguish completed evidence from remaining or unverified paths.

## Shared coroutine, reflection and date/time continuation — build 57

Version 0.25.10. Extend the shared Java/Kotlin runtime with bounded continuation resume chains, VM-local suspension tokens and SafeContinuation completion checks. Async tasks retain child contexts/results, honor lazy start and parent cancellation, and expose completion state. Delays now wait and check cancellation, the operation deadline and the VM budget. Execution remains on one guest thread; an unavailable external completion event raises an error instead of becoming a result.

Kotlin property references retain their bound receiver and dispatch actual guest getters/setters. Java method lookup uses interpreted metadata; invocation checks receiver/arguments, boxes results, widens primitives, checks access and wraps only guest exceptions. Dynamic proxies, arbitrary Kotlin reflection and general multi-thread scheduling remain separate work.

Date support adds Java Duration factories/arithmetic, Instant.now, Kotlin epoch-second factories/defaults/comparison and normalized nanosecond arithmetic, optional/numeric/custom-text/fractional date builders, localized weekday text, week fields and generic ZonedDateTime calendar/clock arithmetic. Calendar days retain zone/DST behavior, month ends clamp correctly and overflow fails. Formatter/chapter timestamp transport remains at millisecond precision; sub-millisecond zoned arithmetic and the complete Java calendar range remain outside this batch. Reading replays also fix shared boxed nullable numeric decoding and JsonNames aliases.

Local validation passes 191 Rust tests, 16 audit/evidence/privacy tests, warnings-denied Clippy, formatting, checksum-pinned interpreter/APKs, shell syntax, license generation and Safari version/resource checks. A compiler-produced, reproducible test-only DEX suspends, survives GC, resumes successfully or with a failure, rejects double resume, invokes private/virtual methods and checks primitive widening. Eight published target APKs load their real factories/settings. InManga and ArabManhwa have complete owned catalog/details/chapters/pages/image replays; ProComic verifies mutable cursor pagination, Code Arc refreshes image access through bound references, and Tappytoon/Line Manga/LectorJPG/Nude-Moon exercise their specific calendar paths. Earlier Komga and Jinman regressions remain passing. New native iPhone/iPad cases cover InManga, ArabManhwa, ProComic and Code Arc; hosted results are tracked on the PR. The [focused build-57 matrix](docs/manga-compatibility/build57/compatibility.html) inventories ten APKs, enumerates fourteen source identities and records 108 production C-ABI preflights against code `efd146f1f9481944976c11c565e663c2b0d81d05`, with no expected operation cells left unexecuted. Four source rows have complete owned flows, five are partial, four unverified and one retains a separate Line Manga Okio line-read blocker. The targeted observed JVM gaps are absent from this selected-package run; this is not a catalog-wide support rate.

## Jinman scrambled images and shared bitmap/stream support — build 56

Version 0.25.9. Continue the merged build-55 Java/Kotlin work through JinmanTiantang's modern image interceptor. Add independent, non-consuming Okio peek views with segment buffering, upstream-consumption invalidation, nested views and GC roots. Fix the shared static BitmapFactory stream/byte-array arguments and add real PNG/JPEG/WebP/GIF decoding, JPEG/PNG encoding, Android bitmap constants, checked rectangle copies, pixel-array ranges and recycling. The extension's own DEX code still chooses and rearranges the strips.

Gzip input uses virtual stream reads, validates CRC/trailers and bounds expansion. Its stream hierarchy, reads, zero-length/EOF behavior and closure are explicit. Encoded/decoded byte counts, live bitmap/peek storage and pixel work are bounded; VM limits remain fatal. Unsupported bitmap storage, non-default decode options, transformed/painted rectangle copies and WebP output encoding do not report placeholder success.

Local validation passes 172 Rust regressions, 16 audit/evidence/privacy tests, warnings-denied Clippy, formatting, verified interpreter preparation, shell syntax, license generation and Safari bundle/version checks. The [focused build-56 matrix](docs/manga-compatibility/build56/compatibility.html) inventories both exact APKs, enumerates four sources and records 30 production C-ABI preflights with no expected cells left unexecuted. Komga source 0 and Jinman have complete owned-flow evidence; the other two Komga identities remain enumeration-only. The runtime revision is `64d70e7584d54af37735282ff3edf03f21cf1644`. Owned synthetic color bands verify every output row for PNG/JPEG/WebP, gzip, all three strip-count branches and remainder rows; animated GIFs retain every original byte. Two native Swift/C/Rust cases reuse those files; iPhone/iPad execution and unsigned IPA packaging await hosted CI. No production APK or chapter content is bundled. Live availability, login/check-in/browser flows and universal Android/Java/Kotlin API coverage remain unverified.

Build 55 was merged as PR #36. Its final IPA and iPhone/iPad reader jobs passed. The separate iPad layout check failed, and its catalog audit downloaded 1,443/1,444 packages because one APK download timed out; neither is represented as a passing full run.

## Shared Java/Kotlin contexts, collections, reflection and dates — build 55

Version 0.25.8. Fix the shared `const/high16`/`const-wide/high16` double shift, keyed coroutine contexts with cancellation/error restoration, typed array concatenation/copying, actual ordered-set deserialization, reflective array/field metadata, signed Gregorian LocalDate arithmetic/rendering and Java Unicode-block regex compilation. Preserve transport ownership and all VM/resource limits. Komga's source-owned Authenticator now executes bounded challenge/retry flows with correct static Basic-auth arguments and charsets.

Komga 1.6.74 enumerates three sources; source 0 completes the owned catalog/details/dated chapters/ordered pages/image-transport flow on a configured public HTTPS server. Dates include 1969-12-31 and 2024-02-29. Accepted and rejected username/password authentication are tested. JinmanTiantang 1.6.59 loads all seven mirror choices and executes owned catalog/details/dated chapters/ordered pages plus an unscrambled image. A separate regression records the remaining `BufferedSource.peek()` blocker for scrambled images; Jinman is not marked fully compatible.

Local validation: 165 Rust regressions, 16 audit/evidence/privacy tests, warnings-denied Clippy, formatting, verified interpreter patch, shell/Python syntax and Safari bundle/version checks pass. Two added Swift/C/Rust native cases reuse the owned fixtures. Native iPhone/iPad execution and the unsigned build-55 IPA require hosted CI. Full Java/Kotlin API coverage, source-written state persistence, local/private HTTP, modern Jinman image processing and live-site certification remain outside this verified result.

The [build-55 focused matrix](docs/manga-compatibility/build55/compatibility.html) inventories 2/2 packages, enumerates four sources and records 30 production C-ABI preflights with no known cells left unexecuted. It shows one verified offline row (Komga source 0), one partial row (Jinman) and two enumeration-only Komga rows. Its runtime revision is `001e361119e0adbd21c18a20a7ecd58b42ea03bc`; generic image probing does not exercise Jinman's scrambled path. The full-catalog snapshot remains explicitly build 53.

The initial published build-55 commit's hosted Rust regressions, device/universal simulator libraries, core tests, Seanime runtime and Safari/browser checks passed. Native readers/layout checks and unsigned IPA packaging remain in progress, and the final evidence commit restarts checks for the updated branch. An isolated migration check also preserves/upgrades the exact build-54 generated interpreter and rejects unknown local edits without changing them.

## Source framework, preferences and configured readers — build 54

Version 0.25.7. Continue manga compatibility from the merged build-53 matrix. Add UnmeteredSource/Source inheritance, stable UpdateStrategy constants, the default DNS token, typed SharedPreferences.getAll snapshots, preference title getters and monotonic timing/catchable cancellation exceptions. Keep transport, source identity, VM limits and credential boundaries.

Complete reading replays expose a shared fresh-VM settings bug: generated sources reset the saved custom base URL when their default-URL tracking is absent. Initialize that migration and retain the explicit native override without suppressing other migrations. This is not general persistence of source-written state.

LANraragi 1.6.1, Mango 1.6.0 and StashApp 1.6.0 execute complete owned catalog/details/dated chapters/ordered pages/image flows against a configured public HTTPS host. Mango runs its own login and cookie interceptor; StashApp runs its generated enum/GraphQL serializers. Add shared bounded enum factories, descriptors/serial aliases and real encoder dispatch, removing a simple-factory out-of-bounds panic. Three native bridge cases share these fixtures. MangaDot's 108 source identities enumerate and FavComic/NoyACG settings schemas load; these narrower checks do not certify their reading flows.

Local verification passes 148 Rust regressions, 16 audit/evidence/privacy tests, warnings-denied Clippy, formatting, production-library compilation, license notices, shell syntax and Safari bundle/version checks. The [build-54 focused matrix](docs/manga-compatibility/build54/compatibility.html) inventories 11/11 targeted packages, enumerates 118 sources and records 88 offline preflights. It shows three verified owned flows, one runtime-blocked row and 115 unverified rows. MangaDot's large factory leaves 748 generic operation cells unexecuted. The full-catalog baseline remains build 53; the focused report is not a catalog-wide success rate.

Native iPhone/iPad execution and a build-54 unsigned IPA await publishing the branch and running hosted CI. The local browser regression could not run because the Chromium download failed; no matrix UI implementation changed. Full compatibility and live availability are not established. Komga coroutine-context construction, JinmanTiantang typed-array settings and PAM browser paths remain incomplete. No production APK or source content is bundled.

Build 53's hosted catalog audit and runtime regressions passed. Its device/simulator libraries, iPhone/iPad readers, iPhone layout and unsigned IPA packaging passed; the existing iPad split-layout job failed, leaving dependent broader suites skipped.

## Evidence-based matrix and shared HTTP compatibility — build 53

Version 0.25.6. Add a searchable, offline per-source matrix with exact APK/version/source evidence for catalog, details, chapters, ordered pages and image transport. Named passing owned fixtures determine verified/partial coverage; generic accepted responses say probe-only, while runtime blockers, browser requirements, limits and unexecuted cells remain distinct. Package-load failures produce package rows, not guessed language/source indices. Public catalog metadata supplies names/languages; reports never store guest exception strings, HTTP URLs, cookies or tokens. HTML, CSV, JSON and Markdown are rebuilt by the catalog-audit workflow, with a real browser regression and screenshots.

Inventory actual shared DEX dependency families and rank observed blockers by distinct packages. From the complete build-52 audit, fix multipart bodies (five packages) and Headers factories/companion initialization (four). Preserve GC-traced ordered parts and immutable builder snapshots, UTF-8 and binary bytes, body-derived content headers and matching MIME boundaries. Execute custom RequestBody serializers lazily, preserving unknown content lengths and errors. Bound header/body/part work, reject invalid multipart input and retain native depth/budget limits.

Complete published-APK replays also expose incorrect Jsoup evaluator Class/Id selectors and the absent virtual `http.agent` property used by image requests. Canonical escaped selectors preserve literal names and receiver scope. Swift supplies its existing source HTTP user agent on each command; older/offline callers use `AnimeCompanion/MangaRuntime`. Other virtual properties and the denied guest environment remain unchanged.

Digital Comic Museum 1.6.0, Rawkuma 1.6.41/NatsuId and Manhuawu 1.6.0/MCCMS pass owned catalog/details/chapters/pages/image flows. Digital Comic Museum additionally checks exact multipart search bytes and lazy image resolution; Rawkuma checks nonce handling, generated DTOs and chapter dates. Three native Swift/C/Rust cases share their neutral fixtures, with raw multipart bytes checked in Swift. App/Safari versions advance together; no test APKs or source content enter production.

Local verification: **139 Rust regressions**, **16 Python audit/evidence/privacy tests**, warnings-denied Clippy, formatting, production-library compilation, license notices, shell/Safari metadata and whitespace checks pass. Chromium verifies matrix search/status/language filters, evidence dialogs, CSV download, pagination, API-backlog navigation, phone layout and zero HTTP requests. The selected HTTP audit inventories all nine packages, enumerates nine sources and runs 68 offline probes, with no observed runtime API gaps; deadlines leave four operation cells unexecuted.

The [committed matrix](docs/manga-compatibility/README.md) lists all **1,444 packages** with complete immutable APK/dependency inventories, **2,042 enumerated sources** and **11,342 bounded offline probes** against runtime code `a43ce5173441b75112e0cb6a24312ebb3b78645f`. Its 2,322 entries include source rows and package rows where sources did not enumerate: **14 verified offline**, **13 partial**, **48 with a runtime blocker**, **2,247 unverified**. The five-second local per-package windows leave **3,887 known operation cells unexecuted**, and the wall-clock deadline leaves **271 packages without operation probes**. Their immutable inventories are completed separately without inventing probe outcomes. Counts reflect coverage, not a live success rate or like-for-like comparison with build 52's longer probe windows. The HTML displays these limits and the machine-readable report retains the completion provenance.

Native iPhone/iPad and unsigned IPA execution await build-53 hosted CI. Full compatibility is not established; remaining source-framework, time, crypto/TLS, serialization and platform gaps stay visible in the matrix.

## Shared Locale and Kotlin runtime compatibility — build 52

Version 0.25.5. Continue only manga extension compatibility. The completed build-51 full audit's largest remaining groups are Locale constants (16 packages), Random.Default.nextBytes(Int) (11) and KMappedMarker (7): 34 distinct packages. Published, SHA-256-pinned FuryoSquad 1.6.0, MangaFox.fun 1.6.38 and Assorted Scans 1.6.0 reproduce those failures before the adapters.

Add standard Locale values and constructor identity, GC-traced formatter Locale copies, and compiled month/weekday text with accented French parsing. Add bounded default random bytes, Kotlin collection marker inheritance and real guest Function5 resolution. Full reader replays expose further shared contracts: hex default arguments, nullable Boolean decoding, boxed Float, virtual Map.getValue, static URL form encoding/UTF-8 spelling and millisecond Kotlin Instant addition. Correct those APIs while retaining the APK's own requests, serializers and page parsers.

All three exact APK/source-0 fixtures pass popular, details, dated chapters, ordered pages and raw image transport. FuryoSquad checks dotted French leap-day and August names; MangaFox.fun checks a 32-character random hex key and fractional chapter with plaintext page metadata; Assorted Scans checks delegated iterables and nullable Boolean DTOs. Three native Swift/C/Rust cases share the same neutral owned fixtures. No production APK or real chapter content is included.

Local verification passes **131 Rust regressions**, **10 Python audit checks**, formatting, warnings-denied Clippy, production-library compilation, dependency-notice generation, shell syntax, Safari version/resources and whitespace checks. The selected audit inventories **34/34 packages**, enumerates **49 sources** and executes **357 offline probes**. All child processes complete, with **zero unexecuted operation cells** and **no observed runtime API gaps** in these exercised paths. Empty-response parser failures remain distinct from working readers; complete owned-flow evidence in this subset is limited to the three fixtures.

Build 52 is merged in [PR #33](https://github.com/goon-123/AnimeCompanion/pull/33). Its [full catalog audit](https://github.com/goon-123/AnimeCompanion/actions/runs/39541247162) inventories 1,444 APKs, enumerates 2,310 sources and runs 15,446 bounded offline probes, with eleven current-catalog complete owned flows. The [iOS run](https://github.com/goon-123/AnimeCompanion/actions/runs/39541246982) passes device/universal simulator libraries, native iPhone/iPad reader jobs, core/provider/Safari checks and unsigned IPA packaging. Its separate iPad split-layout job still fails. MangaHub's encrypted AES-GCM path, full Locale/CLDR/BCP47 behavior, seeded random conformance, general Kotlin Duration precision, guest-created cookie persistence and live-site availability remain unverified or incomplete.

## Shared calendar and time-zone compatibility — build 51

Version 0.25.4. Address the next shared runtime gaps from the completed build-50 audit: ChronoField (24 packages), DateTimeFormatter.withZone (18), LocalDate.getDayOfWeek (7), TimeZone.toZoneId (3), LocalDate.format (1) and ZonedDateTime.getDayOfWeek (1). These groups overlap across 54 packages; they are discovery targets, not newly certified working sources.

Replay the published, SHA-256-pinned Death Toll Scans 1.6.6 (FoolSlide), Dynasty 1.6.1 and Hiveworks 1.6.2 APKs against neutral owned responses. Their initial failures reproduce the first three gaps. Retain calendar defaults in builder parse order and immutable formatter snapshots; add canonical calendar-field/weekday enums, formatter zone copying and bounded date formatting. Supply actual IANA zone rules, fixed offsets and the host's explicit device time zone. Preserve zone references through GC, local-to-instant conversion, DST gaps/overlaps, calendar-day arithmetic and truncation; invalid dates, unknown zones and overflow remain catchable errors. The pinned chrono-tz 0.10.4 embeds TZDB 2025b, with no guest access to host zone files or environment; resolved dependency license notices are generated with the existing app notice workflow.

The full owned flows expose two additional shared contracts: Jsoup Element/Document.toString must return outer HTML, and a new HttpUrl.Builder must initialize empty components and reject building before scheme/host are supplied. Fix these shared APIs without adding source-specific production parsers. Death Toll Scans and Dynasty pass popular, details, dated chapters, ordered pages and raw image transport. Hiveworks passes its real weekday-dependent latest request; its full reader is not established. Three Swift/C/Rust bridge cases reuse the same owned response files. The FoolSlide fixture checks both UTC and Los Angeles dates; Dynasty's explicit UTC formatter remains UTC on a Los Angeles host.

All 118 Rust regressions and 10 Python audit checks pass locally, with formatting, warnings-denied Clippy, shell/Safari metadata and whitespace checks. Local production-library compilation and dependency-notice generation pass. The final targeted audit inventories all 54 packages, enumerates 56 source instances and executes 434 bounded offline probes; all child processes complete and no operation cells are left unexecuted. None of the six original gaps appears in those probes. Remaining observed APIs include Kotlin's monotonic clock, TextStyle, Instant.now, appendFraction, X509TrustManager and ObjectSerializer encoding. Empty-response acceptance/rejection is still separate from reader success, and only the two exact-version complete owned flows are added.

Build-51 hosted verification is complete: [offline runtime](https://github.com/goon-123/AnimeCompanion/actions/runs/39516756418), [full catalog audit](https://github.com/goon-123/AnimeCompanion/actions/runs/39516756415), native iPhone/iPad reader tests, device/universal-simulator libraries and unsigned IPA packaging pass. The [iOS workflow](https://github.com/goon-123/AnimeCompanion/actions/runs/39516756431) remains failed on its separate iPad split-layout test. The full audit inventories 1,444 APKs, enumerates 2,290 sources and executes 15,277 bounded offline probes, with eight current-catalog complete owned flows. LocalDate's pre-1970 limitation, millisecond precision, English date text, partial pattern/resolver support and remaining java.time/locale APIs remain explicit build-51 limitations; this is not a complete Java date implementation or live-site certification.

## Shared JSON and Kotlin type compatibility — build 50

Version 0.25.3. Keep this batch confined to manga extension compatibility and verification; app/Safari version metadata is advanced together.

Reproduce the build-49 failures using the published, SHA-256-pinned FlameComics 1.6.1 and AllManga/AllAnime 1.6.29 APKs. The former initially fails `getClassifier` on a Java Class stand-in; the latter cannot load `JsonElementSerializer`. Add shared JSON serializers, map encoding, genuine Kotlin type tokens/projections and generated descriptor optional flags. Keep serializer/argument references GC-traced and KClass wrappers canonical for polymorphic module lookup. Bound native map reentry and preserve catchable guest errors/fatal VM limits. Do not introduce source-specific production parsers.

FlameComics now passes owned popular/latest/search, details, dated fractional chapters, ordered pages and image transport. AllManga source 0 passes popular and combined details/dated chapters, including its generated nested Boolean-map GraphQL request. Its browser reader remains unverified. Its real client additionally exposes boxed predicate handling in `removeAll` and uninitialized non-null source-model memo defaults; both shared contracts are covered. Title metadata persistence across host operations is not expanded by this batch.

Local checks pass **107 Rust tests**, **10 Python audit tests**, Rust formatting/Clippy, shell syntax, Safari resource/version and whitespace checks. Two new Swift/C/Rust tests reuse the owned responses. The [full catalog audit](https://github.com/goon-123/AnimeCompanion/actions/runs/39511312101) inventories all 1,444 APKs, enumerates 2,273 source instances and runs 14,929 bounded offline probes. All three original JSON/type gaps are absent from executed paths, with six current-catalog complete owned flows. In [iOS CI](https://github.com/goon-123/AnimeCompanion/actions/runs/39511312362), runtime libraries, the native manga test suites on iPhone/iPad and unsigned IPA packaging pass. The broader iPhone reader job fails an editable-title UI assertion, and the iPad split-layout job also fails; the whole iOS workflow is not green.

The targeted audit inventories all **60 packages** associated with those three original gap groups, enumerates **170 source instances** and executes **658 bounded offline operation probes**. None of the three original gaps appears in the executed probes. Deadlines leave **583 operation cells unexecuted**, and many empty responses are rejected, so this is not 60 newly working sources. Remaining observed groups in this subset concern LocalDate day-of-week/format, ObjectSerializer encoding and a Json.Default API. Full owned-flow evidence is added only for FlameComics; AllManga remains partial.

## Catalog-wide manga compatibility — build 49

Version 0.25.2. Focus only on the shared manga runtime and its verification; no anime/provider or reader-layout redesign.

The [baseline audit](https://github.com/goon-123/AnimeCompanion/actions/runs/39471358711) inventories **1,444/1,444 APKs**, enumerates **2,221 source instances** and runs **15,190 offline operation probes**. The [first post-fix audit](https://github.com/goon-123/AnimeCompanion/actions/runs/39474438832) also inventories all 1,444 APKs, enumerates **2,273 source instances** and runs **15,002 probes**. All child processes exit normally, but their per-package deadlines leave **1,516 baseline / 2,060 post-fix operation cells unexecuted**. Counts are bounded discovery results, not an exhaustive like-for-like comparison or live certification.

The four targeted observed gaps no longer appear in that post-fix run: DateTimeFormatter.ofPattern(String) (75 baseline packages), optional Android EditText listener type (119), IndexedValue.component1 (17), and typed HashSet.toArray (7). Counts overlap. Packages with at least one observed runtime API error change from 378 to 201; differing unexecuted cells mean this must not be reported as 177 newly working sources. Five current-catalog source instances still have complete owned catalog/details/chapters/pages/image evidence.

Add genuine shared collection/date contracts, a catchable ArrayStoreException, and actual HentaiNexus settings-schema regressions in Rust and Swift/C. Correct the earlier evidence tag that confused injecting reader preferences with schema extraction. Android listener interfaces permit schema loading; Android callback execution remains explicitly unsupported.

A subsequent review finds that upstream UI listener/dialog/on-off-summary setters overwrite preference defaults, and EditText.setEnabled overwrites a value instead of enabled state. The schema projection now preserves defaults and enabled state without executing Android UI callbacks. A regression exercises the real virtual setter dispatch.

Fix a separately confirmed binary-body transport bug: the old HTTP bridge converted raw bytes through lossy UTF-8. Preserve bytes through both interpreter request paths and Rust/C/Swift, keep text compatibility and nil/empty distinctions, execute custom RequestBody serialization, preserve errors, honor explicit content types and enforce size limits. No per-source host parser, request builder or decoder is added.

The final settings batch passes **98 Rust tests** and Clippy in [run 39475626798](https://github.com/goon-123/AnimeCompanion/actions/runs/39475626798); its three formatting corrections are applied in the next commit. Audit parser/evidence/privacy checks pass **10 Python tests** in the earlier completed post-fix run. The iOS runtime builds for device/universal simulator and its macOS Rust regressions pass on the pre-settings-correction commit in [run 39474438787](https://github.com/goon-123/AnimeCompanion/actions/runs/39474438787). Latest full scan, native Swift/C iPhone/iPad checks and unsigned IPA remain under verification in [PR #30](https://github.com/goon-123/AnimeCompanion/pull/30).

Remaining high-impact observed blockers include JsonElementSerializer, reflective KClassifier lookup, ChronoField and additional JSON map encoding/date-zone APIs. Removing one barrier can expose another. Reports and exact-version coverage live in the Manga compatibility audit workflow artifacts; production carries neither the audit-only command nor APK corpus.

## HentaiNexus reader decoder — build 48

Version 0.25.1. Replay the published, SHA-256-pinned HentaiNexus 1.6.20 APK with neutral owned HTML and encoded page metadata. The original runtime passes popular/latest/search and the details/dated-chapter fixture, but cannot find the reader script because Jsoup :containsData(...) is unsupported. After adding that selector, the same APK exposes missing Kotlin `ByteArray.slice(IntRange)`.

Implement shared raw-data selectors and `Element.data()` for scripts/styles/comments, with case-insensitive matching, receiver/combinator preservation, temporary-marker cleanup and bounded traversal. Add boxed signed byte slices with empty-range/bounds semantics and budgeted allocation. The extension retains its own decoder and request logic.

Add the twentieth test-only pinned APK, three complete extension replay cases, five host contract regressions and two native bridge cases. No production APK, source content or image fixture is included. The catalog spinner's live cause is not established by offline replay.

Baseline CI: **81 passed, 2 reader failures** before the selector fix; **83 passed, 2 reader failures** before the byte-slice adapter. The fixed runtime passes all **88 Rust regressions** in [run 39463097814](https://github.com/goon-123/AnimeCompanion/actions/runs/39463097814); its formatting corrections are applied in the following commit. Final formatting/Clippy, native iPhone/iPad and unsigned IPA results are pending [PR #29](https://github.com/goon-123/AnimeCompanion/pull/29). No local executor is available for this follow-up; validation runs in hosted CI.

## Additional manga readers and actionable chapter errors — build 47

Version 0.25.0. Extend shared Java/Kotlin, Jsoup, URI and JSON APIs; continue interpreting the installed extension entirely on the device. Preserve float/double arithmetic opcode types for raw DEX constants, including two-address operations and unary conversions. The previous decoder discarded those types, causing Comics Kingdom's compact chapter arithmetic to throw. Keep the exact pinned interpreter, reviewable four-file patch, source hashes and verified cache migration; preserve known old generated checkouts and reject unknown edits.

Add case-insensitive date builders, optional patterns/English month names, formatter-zone lookup and correct fixed-offset midnight conversion; actual guest-field reflection; Kotlin property-delegate types, capture groups with nullable/empty and UTF-16-range semantics, sequence/attribute iterators and UInt boxing/unsigned comparison; JSON collection interfaces and construction of fresh JsonArrays. Reuse the already locked `time` version for calendar validation. Date coverage is a bounded pattern subset; general regional time zones/DST, pre-epoch LocalDate and arbitrary Java date formatting remain gaps.

The nineteen test-only, integrity-pinned APKs include these newly covered flows:

| Extension | Validated with owned data |
| --- | --- |
| Comic Fury 1.6.0 | Catalog/cover, combined details and dated chapters, ordered page selection and image requests |
| Comics Kingdom 1.6.0 | Catalog/cover/details, compact and individual chapter modes, individual dates, page order and image requests |
| Project Suki 1.6.0 | Catalog/cover, direct chapter POST/JSON/HTML parsing, numeric page sorting and image requests |
| MangaBuddy/MangaK 1.6.34 | Catalog/cover, Next.js chapter extraction, page order and image requests |

Project Suki and MangaK combined title/chapter updates are not established by these tests. Live availability, website accounts and paid chapters are not certified. No source-specific production scraper or website-access bypass is added.

The native reader identifies the failing source and shows a bounded host-generated diagnostic for missing runtime APIs, execution limits and unreadable JSON responses. Guest exception text, URLs and credentials remain absent from user-facing errors. **Open source website** opens the existing private source session; **Use session** retries the same chapter. Retry and source identification have a new iPhone/iPad UI regression. Add three Swift/C/Rust source-reader tests and two core diagnostic tests while retaining all earlier suites.

Local verification: all **80 Rust regressions** pass; project Clippy with warnings denied, formatting, patch preparation, Safari resource/version checks and shell/whitespace checks pass. A known build-45/46 cache is migrated with its original source retained; an unknown cache edit is rejected unchanged. This Linux workspace cannot run SwiftUI/Xcode. Native compilation, the new core/bridge/UI tests, iPhone/iPad screenshots and unsigned IPA packaging are pending hosted CI, and are not claimed as passes here.

## Manga catalog pagination, icons and anime search — build 46

Version 0.24.0. Keep the pagination task attached to a stable footer while its loading indicator changes, rather than cancelling the source request by removing its own task-bearing button. Append/deduplicate successful pages; pause automatic requests if an extension reports more pages but returns no new URLs. Retain loaded entries on failure, retry the same failed page, reject stale search completions and reset pagination on a fresh search/refresh. A manual next-page action can continue past an empty/repeated page without an automatic request loop.

Render repository-supplied source icons in available/installed extension lists, extension details, source rows and the new manga source chooser with the public artwork cache. Anime details expose a separate Find manga or manhwa action (including matched LiveChart details). Route into a fresh Manga title search with editable English/original title suggestions, source/language selection and extension setup. Retain the originating anime tab's navigation; only the chosen source receives a search. No source-specific scraper, ID mapping, external server or account/library mutation is added.

Core pagination/title tests, native model cancellation/stale-request/retry tests, PNG icon decode/cache checks and iPhone/iPad UI scenarios cover these paths with owned data. Give the new title field a 44-point tap target, explicit focus and a clear-title control; the original iPhone edit test exposed a keyboard-focus failure. Current CI results, screenshots and the final unsigned IPA are tracked in [PR #27](https://github.com/goon-123/AnimeCompanion/pull/27). Broader extension-runtime compatibility and website-access limitations remain unchanged.

## HiperDex and shared JSON compatibility — build 45

Version 0.23.0. Reproduce HiperDex 1.6.89 failing before HTTP because nullable JSON builder values throw. Correct nullable primitives/builders, JsonNull, JSON string output, JSON element serializer dispatch, configured JSON factories and sealed subtype/fallback deserialization. NamiComi 1.6.0 returns an owned entry, author and cover using its generated serializers, including an unknown relationship handled by its own fallback. Query components now encode reserved characters/Unicode, preserve fragments, replace repeated values correctly and distinguish encoded/plain inputs.

Carry bounded, opaque chapter memo JSON and chapter numbers from the actual extension through Swift persistence and back into a fresh reader VM. Preserve 64-bit IDs and fractional numbers for duplicate-number releases; reject malformed, oversized and excessively nested metadata before networking. Fix Dalvik float/double comparisons with raw constant registers, which otherwise ignore valid chapter numbers and fall back to URL IDs. Retain the pinned upstream and validate the complete reviewable patch; migrate only exact known generated-cache versions, preserving the old directory.

Owned responses cover HiperDex popular/latest/search, details, dated chapters, pages, browser-captured request headers and its own 401/homepage/retry interceptor. Keep Kotlin Float's shortest decimal when producing JSON, so chapter 1.1 is not widened to 1.100000023841858. All 66 project Rust regressions pass locally, along with Clippy/formatting; upstream default, minimal and full-feature suites, Clippy and documentation gates pass. Fifteen APKs are hash-pinned and test-only. Native iPhone/iPad tests add real WebKit header recovery and native Swift/C/Rust catalog/reader paths. Exact native results and the final build-45 IPA are tracked in [PR #26](https://github.com/goon-123/AnimeCompanion/pull/26); use its final-head artifact, not an earlier candidate. No production host scraper, challenge bypass, fabricated catalog or server dependency is added. Other gaps, including Comic Fury date builders, Comics Kingdom reflection, Project Suki property delegates and general browser resource/XHR APIs remain unfinished.

## On-device extension browser callbacks — build 44

Version 0.22.0. Connect extension-owned WebView loading, page events, JavaScript evaluation, JavaScript interfaces and deferred completion to private WebKit sessions on iPhone/iPad. Preserve callbacks through obfuscated APKs, virtual coroutine/Looper context, bounded scheduling, timeout and cancellation. Import the existing private source session for browser storage/cookies; browser completion reconciles its cookie changes without reverting newer native HTTP updates or deletions. Main-document and JavaScript fetch interceptors can run guest callbacks and supply custom responses. Browser settings, public-host controls and request/event limits accompany the bridge.

Fix shared ViewGroup/framework/functional contracts, URI string values, empty inlined Okio buffers, duration units and JSON optional/default field decoding. Comix 1.6.54, Cubari 1.6.0 and Manga UP! 1.6.3 each produce an owned entry with a cover through their actual APK callbacks and parsers. All 52 Rust regressions pass locally, including catchable callback exceptions, fatal VM limits and completed-null deferred results; retain previous catalog/chapter/page/image/decryption tests. Thirteen APKs are integrity-pinned in test-only storage. Clearing a profile stops its older browsers and prevents them restoring old cookies. Supplied HTML/custom responses use a simulated URL request to retain the source origin without fetching the site. The first native run passed all four iPhone reader UI cases but exposed WebKit's unsupported URL-filter alternation; split prohibited suffixes into separate rules and explicitly test real WebKit compilation with/without image blocking. Corrected native WebKit/catalog/storage/interceptor verification and final IPA packaging are pending. Remaining Android UI/Chromium APIs and general resource/XHR interception are explicit gaps; live website or universal support is not claimed.

## Shared extension runtime and private website sessions — build 43

Version 0.21.0. Fix runtime-wide bytecode and Java/Kotlin gaps found by auditing current APKs: 16-bit instance-of type indexes, typed null native arguments, boxed character/range collections, string joins, reentry-depth accounting, reverse iterators, Closeable interfaces, time offsets/formatting, atomic longs, read/write locks, companion/static fields and catchable optional-class reflection failures. Current MangaDex, MangaFire and Madara/ManhuaUS now return owned catalog entries with covers through the real C ABI. Retain all existing reader/protobuf/image regressions and add integrity-pinned family fixtures.

Keep source website cookies isolated by installed package hash and source ID, in memory only. Add a globe/verification sheet with a private WebKit profile, explicit Use session/retry and clearing; do not reuse Safari/app sessions. Preserve cookie domain/path/expiry and redirect boundaries. This is not an Android WebView implementation or an automatic challenge bypass. Comix 1.6.54 still requires unsupported Android display/browser APIs; all-source compatibility is unfinished. Native build/reader/session/core verification and the unsigned IPA are pending on this branch; do not treat earlier build-42 artifacts as build 43.

## Native source settings — build 42

Version 0.20.0. Add extension-declared switches, single/multiple choices and text fields from each source catalog's gear. Save typed per-source settings in a separate device-only Keychain item and seed them before source construction in every on-device command. Include passwords, Cancel, restoring defaults, package-change checks and settings-aware image cache identities. Custom Android controls, preference change listeners, persistent source-written state and browser challenge/login handling remain unfinished.

All 34 Rust regressions pass locally, including a real MANGA Plus APK whose quality/split requests change with selected settings, fresh-VM defaults, string-set fidelity and source namespace separation. Core verification covers typed encoding, malformed/future state, precision and bounds. Native coverage includes Keychain persistence/isolation, real-APK settings requests and iPhone/iPad save/cancel/reset/relaunch behavior, including retaining unsaved choices after returning from a choice screen. Current CI results and the unsigned IPA are recorded in [PR #22](https://github.com/goon-123/AnimeCompanion/pull/22). Build 41's older iPad anime-search keyboard-focus failure remains visible and unrelated. This does not establish compatibility with all live sources.

## Weeb Central page selection — build 40

Version 0.19.2. The device report confirms build 39 loads chapters but the reader receives no pages. Reproduce that separate issue by replacing the overly simple `x-data="scroll"` fixture with an Alpine-style `x-data="{ scroll: true, currentPage: 1 }"` reader section and an unrelated image section. The real Weeb Central 1.6.25 APK then returns zero pages before this correction. Its `section[x-data~=scroll] > img` selector uses Jsoup's regex-attribute operator; the pinned host interpreted it as CSS whitespace-word matching.

Add bounded regex-attribute compatibility to the host's string `select`/`selectFirst` entry points. Delegate the remaining selector/combinator/scope behavior to the existing host. Temporary markers are removed before source bytecode resumes, including on errors; original document objects, base URLs and node IDs are retained. Bound selector/pattern size, predicates, nodes, text, matches, regex backtracking and VM work. No website-specific scraper, guessed image URLs or access-policy bypass is added. Direct dependencies reuse the existing locked dom_query/fancy-regex versions; no dependency versions change.

All 19 Rust regressions pass, including the stronger real-APK page fixture and five selector cases covering substring matching, child/image order, receiver scopes, first results, regex groups/classes/Unicode, negation/has, quoted literal operators, invalid patterns, budget failures and DOM cleanup. The iOS bridge suite uses the same stronger fixture and adds a dedicated standalone page-list regression. Native build-40 verification and IPA packaging run in the follow-up PR. Live access from this environment is still unavailable, so real-device website availability is not claimed.

## Weeb Central chapter loading — build 39

Version 0.19.1. Reproduce the reported title-screen failure with the current, SHA-256-pinned Weeb Central 1.6.25 APK and owned HTML. Its chapter parser reads `kotlin.time.Instant.Companion`, missing from the pinned host's static fields. The host's `async` shim also discarded every task error and returned null, making the combined update fail as an invalid chapter list. Supply the missing standard-library companion, retain thrown task errors until `await`, and propagate fatal VM limits without converting them to success. No source-specific scraping or network-policy bypass is added.

All 14 Rust regressions pass, including Weeb Central's real details/chapter/page/image code, chapter timestamps, failed HTTP 503 propagation, stable companion identity across GC, and instruction-budget preservation. Clippy (library and tests), formatting, Safari resources/version, shell syntax and whitespace checks pass. Add two iOS Swift/C/Rust regressions using the same owned HTML; they run alongside the retained iPhone/iPad reader cases. Native build-39 results and the updated IPA are tracked in [PR #19](https://github.com/goon-123/AnimeCompanion/pull/19). A live request from this environment returned a short “Site Unavailable” page, so these offline parser checks do not establish live website availability on a phone.

## Webtoon reader and manga library — build 38

Version 0.19.0. Add a dedicated Manga tab with Library/Sources/History, cover-based popular/latest/search catalogs, pinned/recent sources, title details, chapter search/order/read filters, local favorites and reading history. Read with a continuous vertical canvas, gapless pages, chapter picker/previous/next, page scrubber, pinch/double-tap zoom, appearance settings and optional auto-scroll. Save exact positions within tall images; retry failed images without replacing the last readable position.

Route covers and pages through the actual extension's image request, source headers and image client. Preserve original page metadata and source array order. Bound encoded/decoded memory, decode tall strips by width and area, slice display textures, retain only nearby page views and cancel offscreen work. Local reading state is source-scoped, versioned and atomic; corrupt or failed writes retain existing files. The runtime remains experimental; this feature does not establish compatibility with every listed source.

Validation at source `20524c38773122ff4711d0f5bddb04a86dad0247`: all 300 active Swift core tests passed (306 enumerated, six optional skips), including ten reading-state/order/storage regressions. Nine Rust tests passed with pinned real classic/modern APKs, including binary image requests through both source clients, rejected HTTP failures, modern combined chapter/page parsing and classic chapter/page/lazy-image parsing using owned HTML. These exposed and fixed the pinned host's malformed regex match sequence and missing default image-URL request. Swift syntax parsing, Safari version/resource verification, shell syntax and whitespace checks passed.

The dedicated reader CI scope keeps the existing suites and tests the owned Debug-only source/cover/page fixtures, long-strip resume across relaunch, failed-page retry/progress retention, chapter selection and settings, alongside all native runtime and image tests. No copyrighted chapter fixtures are bundled in the app.

The final [run 39160150399](https://github.com/goon-123/AnimeCompanion/actions/runs/39160150399) passed all three reader UI cases and all six native runtime/ImageIO cases on both iPhone and iPad, without retries. Covers, within-strip resume across relaunch, failed-page retry/progress retention, settings and chapter switching passed. Core, Rust, Safari, Seanime, iPhone layout and Release packaging also passed. The older iPad anime search keyboard-focus case still failed after rotation/tab navigation; its other layout cases passed. Dependent broader suites were skipped, so the overall workflow is not reported as green. Restore the unrelated search-test interaction to its original form in build 39; no assertions or suites are removed.

The inspected [final build-38 IPA](https://github.com/goon-123/AnimeCompanion/actions/runs/39160150399/artifacts/12149036237) has intact ZIP layers, ARM64 app/extension executables without code-signature commands, matching host/Safari versions, iPhone/iPad families, runtime license notices and no test APKs, test bundles or owned preview-source strings. Its SHA-256 is `246ce2b8523128991ad0e29f9b0ab7badd74a2788e9fec9040f89513830ded1b`. Catalog, title, reader and settings screenshots were reviewed. This build predates the Weeb Central correction above.

## On-device Keiyoushi manga extensions — build 37

Version 0.18.0. Settings → Manga extensions accepts the supplied Keiyoushi link, loads its current gzip/protobuf catalog, and manages source APKs directly on iPhone/iPad. Include search, language/mature-source filters, manual installation and updates, enable/disable, removal, cached catalogs and popular/latest/search browsing. Verify the published SHA-256 and package/version before committing an installation; failed updates retain the previous package and saved state. A bundled, pinned DEX interpreter runs source bytecode off the main thread, with Swift-owned HTTPS and no remote execution service.

This is the extension stage. The page reader remains next. Compatibility is experimental: current Commit Strip 1.6.0 catalog/detail execution and classic request/HTML parsing pass; current MANGA Plus needs additional descriptor APIs, while live MangaPill/CuuTruyen probes encountered HTTP 403. Installation and a matching extension API version do not establish universal website support. See `Tools/MangaRuntime/README.md` for limits and reproducible verification.

Validation: 290 active Swift core tests passed with six opt-in skips, plus a separately enabled live Keiyoushi catalog check. Five Rust tests passed using integrity-pinned real classic/1.6 APKs. Device arm64 and both simulator architecture libraries build successfully using target-specific QuickJS bindgen and Xcode SDK arguments; the XCFramework supplies the C module without redundant repository header paths.

All three native Swift/C/Rust cases and the manga settings UI case passed on both iPhone and iPad in [run 39149745333](https://github.com/goon-123/AnimeCompanion/actions/runs/39149745333). Both setup screenshots were visually reviewed. The [Release build in run 39151265227](https://github.com/goon-123/AnimeCompanion/actions/runs/39151265227) passed and produced [the unsigned build-37 IPA](https://github.com/goon-123/AnimeCompanion/actions/runs/39151265227/artifacts/12144778781). Inspection confirms version 0.18.0/build 37, matching Safari extension versions, bundled runtime notices, iOS 17 host/iOS 18 Safari minimums, and no test APKs, fixture folders or XCTest bundles in the production app.

The final combined iPhone/iPad layout rerun is still active at this checkpoint; its status is tracked in [PR #18](https://github.com/goon-123/AnimeCompanion/pull/18). The retained Safari heading assertion now waits for navigation and tolerates system case styling. The iPad settings scenario reveals lazy form rows before querying them and uses a native search-field tap. No layout assertions or existing suites were removed. The latest documentation/file-ending cleanup does not change executable code.

## Safari → VidHub bundled extension — build 36

Version 0.17.0. Embed a Safari web-extension target in the existing app/IPA. Add Settings → Safari → VidHub with enable/website-access/sideloading guidance. The extension requires iOS/iPadOS 18 for MAIN-world declarative content scripts; the host app retains iOS 17 support.

Detect direct video sources, embedded frames, shadow-root players, resource timing and successful fetch/XHR URL/content-type metadata. Offer a dismissible top-page Open in VidHub prompt for eligible playing videos and a toolbar stream list, manual scan, global detection/prompt switches and persistent per-site exclusions. Hand off title, signed URL and available current timestamp through VidHub's documented `/play` route without anime callbacks or tracking changes. Ignore transport chunks, browser blob addresses and detected DRM. Sources requiring Safari sessions or unsupported headers may still fail.

Only preferences/excluded hosts persist. Private URLs use a bounded session cache and are cleared for disabled sites, tab closure and navigation. No external resolver, analytics, cookies permission, native messaging or unsupported iOS `webRequest` API. The extension/app versions, bundle relationship, executable and all manifest resources are verified in the Release app before IPA packaging.

Local checks: all 16 Node regressions, six real WebKit browser scenarios, and source-resource/syntax checks pass. Prompt and stream-picker screenshots were visually reviewed at an iPhone viewport. Browser testing caught and fixed MIME evidence being dropped during the second validation step for extensionless streams. The PR workflow runs native setup UI checks and verifies full compilation/IPA packaging; PR #17 tracks the current run and results. Browser tests use a test-only WebExtension API bridge; an installed signed extension handing off to an installed VidHub still requires real-device testing.

## iPad full-width and optional split presentation — build 35

Version 0.16.1. Default to a full-width NavigationStack on iPad and iPhone. Add Settings → iPad layout → Side-by-side browsing, saved on this device and applied by the presenting sheet's onDismiss callback so the sheet is not destroyed while editing. Explicitly switching modes returns each tab to browsing; normal rotation leaves its chosen navigation topology and route state intact. Single-page anime and related-title links use native push/back navigation. Optional split selection retains the existing independent detail stack.

News always uses one full-width stack instead of an unrelated empty anime-detail pane. Remove the extra adaptable tab sidebar. Request 60% of the available split window for browsing, bounded to 480–820 points. Fit split-grid cells to at least 160 points and limit split hero posters to the column’s 2:3 proportions. Saved poster density and full-width immersive preferences remain intact.

Add four core preference/width/poster/density regressions and native full-width, push/back retention, portrait/landscape, split enable/disable/persistence, proportioned poster and full-width News checks. Retain the previous split search/detail/rotation regression with an explicit opt-in fixture. The targeted iPhone/iPad gate exercises these layout scenarios; prior stream and playback suites remain in the broader scopes. CI validation is pending.

Build 34 passed all 280 active core cases (five optional skips), runtime checks, Release packaging, both iPhone layout checks, and the existing iPad split search/rotation/genre case. Its iPad screenshots confirm full-width Explore, Library and News in both orientations. The new iPad cases failed keyboard focus after a central wide-field tap and the expected width change after closing Settings. The follow-up adds an explicit whole-search-bar focus action, uses a leading text tap in the native scenario, moves layout application from Settings content disappearance to the actual sheet dismissal callback at every entry point, and captures width/hierarchy diagnostics if a transition still fails. These remaining checks are not claimed as passed yet.

Build-35 diagnostics establish that the simulator's row-center tap left the layout toggle off: its captured thumb remains on the left, so the following full-width frame is expected. The native helper now targets the actual trailing switch and verifies its changed accessibility value before dismissal. Default-layout keyboard entry runs in portrait before rotating the selected full-width detail into landscape, retaining query/back and both-orientation checks. This last adjustment changes test interaction only; the app version remains 0.16.1/build 35.

## Saved torrent sorting — build 33

Version 0.15.1. Add a compact Sort menu to the shared Seanime results section, available in both tracked Find streams and independent provider searches. Save Highest seeders, Release name or Provider order on this device. Default to English audio first, then descending seeders within each audio group. Missing/negative counts follow a known zero; equal ranks keep provider order. Subtitle-only English hints retain their existing non-dub classification.

Sort changes only reorder the current results. Existing filters, exact provider/torrent identities, selected releases and explicit account actions are retained. Add seven core ordering/identity regressions and a native change-sort/relaunch/persisted-default scenario using opt-in owned multi-release fixtures. CI validation is pending.

Build-32 results: core (269 passed, five optional skips), runtime (14 passed), Release IPA and targeted iPad picker checks passed. The iPhone filter/options case passed; the uncached case failed to locate its lazily rendered exact-file row. This existing native failure is separate from torrent ordering and remains visible in the retained regression suite. Live account playback is not established by fixtures.

## Cleaner Find streams — build 32

Version 0.15.0. Rebuild the tracked and independent source pickers around a compact header, shared language/release filters and consistent cards. Move setup, catalogs, advanced settings and lengthy help out of the results area. Keep exact episode selection, resume, raw source information, subtitles, source identity, local-only tracking and explicit cloud submission semantics.

- Direct streams and Seanime releases share one audio selection. The tracked picker’s text filter applies to both. Torrent title/provider search remains inline but collapsed until requested.
- Use compact, explicit EN/JA/unlisted badges, restrained metadata and one-tap play. Long release descriptions remain available through information buttons; no audio evidence is discarded to shorten a card. English hard/soft subtitle labels no longer incorrectly imply an English audio track.
- Use a compact inline TorBox status/progress header, one download action, and readable exact-file rows instead of repeated episode titles, paragraphs, confirmations and option panels. Status IDs are attached directly to text rather than a composite label. Failed cloud states stop automatic checks. Account/uncertain-submission safeguards are preserved.
- Build-31 native results: Settings and WebDAV scenarios passed on both device families. The uncached scenario failed: a 25-second search wait expired despite a result appearing in the failure hierarchy, and a retry could not hit the composite status element. New focused scenarios use the actual 60-second worker bound, a directly identified scroll surface/status text, and opt-in owned provider setup without repeating account/install navigation. They still execute real WebKit/TypeScript and production player builders.
- CI validation is pending. Fixtures cannot establish live account playback or actual third-party-provider availability.

## Settings and TorBox UX — build 31

Version 0.14.0. Address the reported WebDAV HTTP 404 after refresh, alphabetical cloud listings, crowded settings and repetitive uncached-download confirmations.

- Always re-read a folder even when the optional index-refresh endpoint fails. Show a separate index-delay notice; do not obscure actual folder/authentication errors.
- Request and parse DAV creation/modification timestamps; default to newest first with unknown dates last, a deterministic fallback, visible dates and a Name sort option.
- Replace the long settings page with categorized account, TorBox, Stremio, Seanime, player, content, tracking and attribution screens. Keep readable manifest URLs and secure key storage.
- Remove the cached-only toggle and extra add confirmation. A cache miss offers one explicit Download with TorBox action with an account-usage note. Show queued/downloading/ready states and percentage when supplied. Expanded foreground downloads use read-only five-second status checks, stopping on cancellation/background/error/readiness. Never automatically retry a submission.
- Add offline refresh-404/date-ordering regressions and native settings, uncached-progress-to-exact-file, and WebDAV navigation/search/404/newest-first scenarios on both device families. CI validation is pending; fixtures cannot prove live playback with a private TorBox account.

Reference: https://support.torbox.app/en/articles/14662867-torbox-webdav documents optional manual index refresh and a 15-minute index interval. The screenshot contains populated folders alongside a 404; the refresh request is a likely failure point, not a verified live-account diagnosis.

## TorBox WebDAV file browser and private player handoff — build 30

Version 0.13.0. The user's build-29 screenshot identifies the remaining failure as the app's rejection of an authenticated/account playback URL, before VidHub opens. Their existing TorBox WebDAV connection in VidHub lists the same folders and videos.

- Add a native TorBox WebDAV browser from My Library's folder button, Find streams, and Seanime & TorBox settings. Use the saved API key with TorBox's documented `torbox` username, so no second email/password setup or installed provider is required. Browse folders, search the current directory, see video sizes, play a chosen file, and explicitly refresh the TorBox index.
- List through authenticated HTTPS PROPFIND requests to the fixed WebDAV origin, depth one. Parse DAV multistatus/propstat responses, retain folders before naturally sorted files, handle root-level/flattened files and encoded Unicode/percent filenames, skip foreign/parent/deep/credential-bearing links, and reject malformed/DTD XML. Browser requests never delete or create cloud torrents. Server errors do not expose private bodies or keys.
- Construct the authenticated WebDAV file URL only on a Play tap. Pass it to the existing VidHub builder. Standalone browsing is untracked; browsing from a title preserves the explicitly selected episode and existing local resume callbacks. Explain in the UI that private playback URLs are shared with VidHub. Listing URLs, identifiers, progress storage and preview screenshots remain credential-free.
- For torrent-result playback, construct TorBox's documented private `requestdl` permalink with the exact ready torrent/file IDs. Let VidHub follow it, removing the failing attempt to classify returned account links as public CDN URLs. Do not use arbitrary returned URLs, resubmit a torrent, or guess an episode. The optional temporary-CDN resolver remains separate from external-player handoff.
- Add eight core regressions for WebDAV parsing/scope, authenticated requests and player URL round trips, malformed/error responses, refresh and exact sparse/zero file IDs. Add a native My Library → WebDAV scenario covering connection, a root video, nested folders, search, exact batch selection and refresh. The targeted iPhone/iPad gate also exercises unified torrent playback against the formerly rejected account-link fixture.

References: https://support.torbox.app/en/articles/14662867-torbox-webdav, https://api-docs.torbox.app/, and https://vidhub.okaapps.com/3rd-party-app-integration/. CI validation is pending. Controlled fixtures verify parsing, navigation and URL handoff, not live playback using the user's private account or a real VidHub installation.

## TorBox playback-link handoff — build 29

Version 0.12.1. The user confirmed build 28 lists ready TorBox files, but both single-file and multi-episode releases fail while resolving the link before VidHub opens. File count and torrent creation are not the failing stage shown in those screenshots.

- Request TorBox's documented `redirect=true` download result and capture its `Location` without following the redirect with account authentication. Keep the JSON `data:string` result compatible. Only the selected file ID is requested; no zip link, second torrent submission, or automatic episode choice is involved.
- Validate resolved HTTPS playback links separately from the extension network bridge, preserving valid CDN ports and signed path/query bytes. Keep API-key permalinks, URL credentials and private/unsupported addresses out of the player. Leave extension networking restrictions unchanged.
- Distinguish an unreadable playback response, a missing link, an unsupported address and an account link. Preserve TorBox authentication/rate-limit/service errors. Never show response bodies, credentials or signed URLs in errors.
- Add core coverage for documented redirect statuses, single file ID zero, sparse batch file IDs, JSON compatibility, signed URL round trips through both VidHub builders, and sanitized link failures. Native fixtures now return HTTP 307 with a signed CDN destination rather than a simplified JSON URL; targeted iPhone/iPad scenarios cover one video and a four-episode folder.

Reference: https://api-docs.torbox.app/ and its Request Download Link redirect example. Validation is pending on CI. These controlled regressions cannot establish live playback with the user's TorBox account; the screenshots do not expose the server's original response or rejected URL.

## Unified stream search and TorBox accepted-job recovery — build 28

Version 0.12.0. The user tested build 27 and confirmed Explore scrolling is fixed. Their TorBox account also received the selected torrent, but the app could not read its response or open its video.

- Keep streaming add-on results, on-device torrent search and TorBox video-file choices on the title's Find streams screen. Search all enabled torrent providers with two workers at a time, display results progressively with provider identity and English/JA hints, and share the audio preference. Selecting a torrent expands its file controls inline. Preserve explicit episode selection, subtitles, resume callbacks and manual AniList progress.
- Accept queued creation receipts separately from active torrent IDs. Tolerate TorBox's arbitrary success-error JSON and string integer IDs; optional display metadata cannot invalidate the file list. Keep required file identities and completion/safety checks strict. Choose batch files explicitly before handing the resolved CDN URL to VidHub.
- Find already-added releases by exact normalized info hash, including base32 and paged account lists. Persist a pending reference before POST, preserve accepted/uncertain references across closing/reopening, and refresh using GET only. A cache/account rejection permits a separately confirmed retry. A queued ID is never used as a torrent ID. Existing saved numeric references migrate without losing their jobs, and changing API keys clears both reference formats.
- Add seven core cases and four native scenarios covering queued receipts, unreadable file-list recovery, previously added releases and the unified Watch flow. Use owned providers and synthetic account responses throughout. Keep the confirmed pagination fix and all existing test suites.

The first build-28 run compiled and packaged the universal Release app; all 252 active core cases and 14 runtime cases passed (257 core cases enumerated, five optional/live skips). Native verification continues with two-provider coverage, an observed thumb tap for the cached-only switch, and exact tracked/untracked handoff assertions. Audio metadata is computed once per torrent result, rather than on every sort comparison. Live playback with the user's TorBox account is not claimed from fixture tests.

Run #79 verified the version 0.12.0/build 28 IPA's artifact digest, both ZIP CRCs, ARM64 executable, iPhone/iPad device families and bundled runtime/notices. All eight other targeted cases passed separately on both iPhone and iPad: three pagination checks and five TorBox response/recovery/handoff checks. The combined-screen test waited for two offscreen lazy-list buttons without scrolling. Its recording confirms it remained at the top of Find streams; this was a test visibility error. The follow-up scrolls to the torrent controls, checks the displayed two-result count, reveals each named provider, then verifies inline exact-file handoff and unchanged AniList progress. App sources are unchanged. The targeted CI gate reruns this remaining flow on both device families; the complete fixes/focused/full suites remain available and all prior cases stay enabled.

## Explore pagination and TorBox error recovery — build 27

Version 0.11.2, based on build 26 on main. Addresses the reported stalled Explore footer and misleading TorBox connection error.

- Replace footer-frame preference tracking with an observer of the enclosing scroll view's real offset, viewport and content size. Re-evaluate after appended pages and layout changes; preserve list/grid sizing, request identity, deduplication and results on detail return. Pause automatic continuation after an empty or duplicate-only batch; a new upward gesture continues the bounded scan. No Load more button is restored.
- Decode TorBox error envelopes before rejecting HTTP 400/5xx responses. Map cache misses, account limits, plan restrictions, invalid/missing torrents, offline state and timeout separately. Unknown HTTP failures show a status and validated code, never raw response details or API credentials. Keep cached-only enabled by default, explain its effect, and require the existing explicit account-action confirmation for an uncached retry. Do not auto-resubmit failed account writes.
- Add four pagination-policy and five TorBox HTTP/transport regressions, plus native large-two-column/list pagination and HTTP 400 cache-miss/retry cases. Add separate targeted iPhone/iPad CI jobs while keeping all prior native suites enabled. Tests use owned scripts, synthetic TorBox responses and in-memory state, never a user's TorBox API key or real account downloads.

Run #75 compiled the universal Release app and uploaded its version 0.11.2/build 27 IPA. Both ZIP CRCs and the GitHub artifact digest were verified; the app is ARM64 for device families 1/2 and contains the bundled Seanime worker/notices. All 245 active core cases and 14 runtime cases passed. Native verification exposed an iOS 18.5 simulator launch abort before the app UI: missing `/usr/lib/swift/libswiftWebKit.dylib`. The diagnostic follow-up in run #76 captured the exact DYLD crash instead of waiting for XCTest's launch timeout.

The runner now resolves that library from the selected simulator runtime's Cryptex directory and links it only into disposable simulator build products, following the workaround for WebKit bug 293831. Device IPA packaging/deployment targets are unchanged. Existing weekly/focused/full native jobs wait for the targeted bug checks so startup failures yield useful feedback first. A fresh native result is still required; no UI pass is inferred from successful compilation. Actual playback with the user's TorBox account is not asserted from fixture tests; the original screenshot alone does not reveal the HTTP status/error code hidden by the old implementation.

## Standalone Seanime torrent-provider runtime + TorBox only — build 25

Version 0.11.0 on `feature/on-device-seanime`, based on merged PR #15 (`f3796d8d04080bca34ae9f5fbcf5a72af6cf25e4`). User explicitly chose iPhone/iPad-only execution, no Seanime server, and **TorBox only**. No Real-Debrid integration or key was requested/used.

- Add independent torrent-provider manifest/source inspection, source-snapshot review, readable JSON URLs, enable/remove/configuration controls and exact approved-host preferences. Store source/configuration/private URLs, TorBox key and local cloud-job references in a separate device-only Keychain item. Commit persisted changes before publishing UI; unreadable state cannot be overwritten. The real marketplace is browsed, not mirrored; copying a link requires explicit user paste/select. Known adult manifests and provider settings respect the native adult toggle; unrated/web content limitations are disclosed.
- Bundle TypeScript 5.9.3 and linkedom 0.18.13 with the app at build time, pinned by npm lockfile. Generated resources and full notices for actual bundled package versions are built before XcodeGen in every native job and `build-ios.sh`; resources are reproducible ignored outputs, not remotely downloaded at runtime. Add a separate Ubuntu runtime regression job. No Seanime Go/server code or marketplace dataset is vendored.
- Execute reviewed code in a disposable Web Worker behind a trusted, non-persistent WKWebView host. Its CSP blocks direct web networking, external scripts and frames; the native bridge allows only bounded GETs to approved public HTTPS hosts, with no redirects/cookies/ambient credentials/custom headers. Source/response/request-count/deadline limits are explicit. Cancel, backgrounding and a 60-second deadline terminate work, including CPU-bound JavaScript. This is not a hard heap/streaming-download limit or a DNS firewall; arbitrary untrusted code is not claimed safe.
- Implement regular provider search, synchronous/await-compatible body APIs, preference access, a limited inert DOM adapter and conservative filename hints. **No Smart Search, automatic season/episode/file matching or full Seanime API compatibility is claimed.** Unsupported APIs and swallowed network failures remain errors; partial console errors are disclosed. Preserve source filenames and filename-reported EN/JA audio badges/English-first ordering. The supplied AnimeTosho (NEW), Nyaa and Sukebei TypeScript transpiles locally, but live executions are not claimed verified.
- Native TorBox-only client uses the fixed authenticated API origin, sanitized errors and no redirect/auth forwarding. Verify is read-only. Explicit confirmation adds a magnet/hash, with Cached only on by default and no seeding-setting override. Store returned job references under the current TorBox key, reuse them on reopen, refresh readiness manually and require exact safe video-file selection. Do not delete cloud jobs or resubmit automatically. Resolve the temporary CDN URL natively rather than forwarding a key-bearing API permalink. Changing keys clears local job references. Interrupted submissions may have reached TorBox and are disclosed accordingly.
- Add Watch-context search using its currently selected episode without guessing from torrents; selected-file handoff reuses validated VidHub URL/resume callbacks. Settings searches remain untracked. Neither path writes watched progress automatically. Preserve all prior Stremio features, Explore/Library changes and focused/full UI suites.
- Add 20 offline Swift regressions, 14 Node runtime cases and four offline iPhone/iPad UI cases. Cover manifest/source/policy validation, key isolation, multipart adds, cached/limit/auth errors, exact cloud/file IDs, readiness flags, unsafe files, key-permalink rejection, TypeScript/body/DOM contracts, swallowed failures, unsupported APIs, execution budgets, worker termination, production WebKit fixtures, blocked hosts, native timeout/cancel and exact TorBox-to-player handoff. Native fixtures use owned code, synthetic transports and isolated in-memory state, never real credentials, Keychain changes, real torrent jobs or external playback.

Local validation: **236 active core tests pass**, zero failures (241 enumerated, five existing optional/live skips). All **14 Node runtime tests pass**. Debug/Release App/UI-test syntax parsing, core type checking, shell syntax, YAML and whitespace checks pass. Three supplied upstream payloads transpile; they were not executed against live providers. This Linux workspace cannot compile SwiftUI/UIKit/WebKit or run native iPhone/iPad tests. Native compilation/resource packaging, WebKit/UI screenshots, live provider/TorBox playback and unsigned IPA remain pending the new PR workflow/device checks. No universal Seanime compatibility, native success or finished IPA is claimed. CI completion is not monitored automatically, per user request.

## In-app add-on directory and standard resource compatibility — build 24

Version 0.10.0 on `feature/addon-directory-compatibility`, based on merged PR #14 (`dad89594e1ac206de1e9de41f37db6fee2b4be63`). Implements the user's request to browse/configure/install/manage directory add-ons inside the app and show manifest URLs without masking them.

- Embed the real stremio-addons.net Anime directory and provider HTTPS configuration pages in an isolated, non-persistent WKWebView. Preserve website search/filters and attribution rather than mirroring the site's experimental API. Capture top-level main-frame HTTPS manifest / Stremio-scheme installs, the site's official Stremio Web install wrapper, and new-window handoffs into native review. Explicit native confirmation persists an installation; cancellation does not. Subframes cannot invoke native installation, unsupported app/file schemes do not auto-open, and app credentials/installed manifests are never injected into web content. No global Stremio URL scheme is registered.
- Replace the manifest SecureField with a readable URL TextField; add expandable readable installed URLs, capability descriptions, known configuration-required handling and provider configuration navigation. Preserve Keychain migration, stable per-configuration identities, duplicate-endpoint updates, independent toggles/removal and save-before-publish behavior.
- Accept standard manifests without requiring stream resources or AniList/MAL prefixes. Honor string/global versus object-scoped resource prefix semantics (object resources without prefixes accept all IDs), including older Keychain resource encodings. Build bounded, percent-encoded resource paths for catalog/meta/stream/subtitles, preserving opaque configured paths and query tokens and rejecting control/traversal input.
- Add installed catalog browsing, required/filter extras, optional search, automatic skip pagination with raw response offsets, stable deduplication, metadata lookup/fallback across compatible providers, exact provider video IDs/episodes and stream-only exact-ID entry. Enabled non-stream resources are excluded from stream aggregation. Native anime Watch retains AniList/MAL ID selection; IMDb/Kitsu/custom IDs use their explicit catalog or video request, without guessing TV seasons. Catalog videos' embedded stream lists are exclusive when provided.
- Reuse progressive, bounded multi-provider stream aggregation and the existing source/audio/original-text rows. Combine supplied subtitles with enabled compatible subtitle resources on explicit selection; pass available file hash/size/name hints. Catalog playback deliberately has no AniList callback or fabricated tracking key and clears an outstanding tracked handoff before opening VidHub. Native Watch resume/callback behavior remains unchanged.
- State direct-video/player limits explicitly: no torrent engine, DRM engine, YouTube-ID resolver, JavaScript plugins, legacy/IPFS transport or native nested add-on directories. Unimplemented resource capabilities stay labeled rather than falsely claimed playable. Known adult manifests follow the native content setting; unrated provider content and website-owned filters are disclosed. Existing immersive Explore, automatic Explore pagination, Library cleanup/airing dots and EN/JA source behavior are preserved.
- Add 23 core compatibility regressions and four offline iPhone/iPad cases for readable URLs, canceled/reviewed installs, configuration-required/configured paths, new-window/web-wrapper links, independent management, catalog exact-ID playback and external subtitle handoff. Native fixtures use local HTML, synthetic URLs/transports and isolated defaults, never the production Keychain or external player. Keep every prior focused/full native suite enabled.

Local validation: **216 active core tests pass**, zero failures (221 enumerated, five optional/live skips), on Swift 6.2. Debug/Release App and UI-test syntax parsing, core type checking, shell syntax, YAML parsing and whitespace checks pass. This Linux workspace cannot compile SwiftUI/UIKit/WebKit or execute native iPhone/iPad tests. Native build/layout, browser handoff screenshots and unsigned IPA packaging remain pending the new PR workflow. Actual directory/provider verification, configured third-party services and installed VidHub handoff remain device checks. No universal add-on playability, native visual success or completed IPA is claimed. CI completion is not monitored automatically, per request.

## Immersive Explore, Library cleanup and multiple manifests — build 23

Version 0.9.0 on `feature/immersive-explore-multiple-addons`, based on merged PR #13 (`7ef14cf47ff8bae4d82f2957dc4f105e3fb572e3`). Implements the user's supplied screenshot direction and explicit feature requests.

- Remove Continue Watching and Coming up for you from Library, their unused card UI and the Coming-up poster-size control. Search/status/layout/sort controls now lead directly into the Library. Per-title Watch and AniList-first episode/resume selection remain available; Schedule still owns airing catch-up and upcoming releases.
- Remove Explore's navigation/top-controls bars. Extend the featured artwork behind the status area, default its height to 94% of its viewport (bounded for small/wide panes), and keep one floating search control. Put seasons/filters/display/settings in its native context menu; category pages retain normal toolbars/back navigation. Add direct Watch on the poster, with compact detail/Library actions and artwork expansion. Apply the requested immersive mode once and preserve later customization.
- Replace Load more with a viewport-based automatic pagination marker and upward-swipe continuation. Existing in-flight/stale-query guards and deduplication remain in force. Local-filter scans remain limited to five additional pages per batch; an empty batch does not repeatedly trigger itself. Further upward swipes continue scanning. Failed requests pause automatic retries and preserve existing results.
- Store a collection of independently enabled manifest installations in the existing device-only Keychain item. Migrate legacy single installations, keep opaque stable IDs, update exact duplicate endpoints in place and retain different configurations of the same manifest. Save successfully before publishing changed state; failures preserve the old collection.
- Query up to four enabled providers concurrently and publish results as they arrive. Preserve installed order and provider/entry identities, retain original source/audio text and label the originating add-on. Existing English-first selection, original-text access, callbacks, subtitles and exact selected-stream handoff remain in use. Each failed refresh retains only its own previous episode sources; successful empty responses clear theirs. Disabled/removed providers cannot contribute cached sources.
- Add ten core regressions for migration, persistence, independent controls, progressive results, English selection identity, partial/all-provider failure, bounded concurrency and cancellation. Update native tests for the requested UI rather than asserting the removed shelves/top controls. Add three offline native cases for multi-manifest persistence/removal, provider-specific playback/audio filtering and scroll-driven pagination with retained results. Fixtures use isolated defaults and synthetic URLs; production Keychain/network access is excluded from those fixtures.

Local validation: **193 active core tests pass**, zero failures (198 enumerated, five optional/live skips), on Swift 6.2. Debug/Release App and UI-test syntax parsing, core type checking, shell syntax, YAML parsing and whitespace checks pass. This Linux workspace cannot compile SwiftUI/UIKit or run native iPhone/iPad UI tests. Native build/layout, screenshots and unsigned IPA packaging remain pending the new PR workflow. No native visual success or completed IPA is claimed. CI completion will not be monitored automatically, per request.

## Phase 3 performance and architecture start — build 22

Version 0.8.0 on `feature/phase-3-performance`, based on merged PR #12 (`cb3cdad89b4ddfda84d5e5a15ce5322abe737746`). Phase 3 starts at the user's explicit request; the prior Phase 2 validation run is not monitored or claimed green. The original audit's Phase 3 checklist could not be recovered. This is a concrete initial performance/architecture slice, not a claim to complete that unseen roadmap.

- Replace separate SwiftUI artwork loaders with one shared pipeline for covers, featured/detail artwork, related people/titles, trailers, news and enlarged images. Decode orientation-aware ImageIO thumbnails off the main actor, bucket display pixel sizes and cap the longest decoded edge at 3200 pixels. Existing frames, clipping, gestures and accessibility labels remain in their screen components.
- Bound decoded variants to 64 entries / 64 MB of bitmap cost and encoded memory to 64 entries / 24 MB. The dedicated public-image URLSession has an 8 MB memory / 128 MB disk URLCache using HTTP cache policy, without cookie or credential storage. Memory entries respect no-store/no-cache, max-age, Age/Date and Expires, with a five-minute ceiling. The 12 MB response check limits retained bytes after download; it is not a streaming download cap or a total app-memory guarantee.
- Share in-flight bytes across sizes and image/color consumers. Poster-color sampling uses a small decoded variant from that pipeline. A direct viewer Retry bypasses saved image responses; old normal responses cannot overwrite a refreshed encoded entry. Memory warnings clear pipeline memory and prevent existing flights from repopulating it.
- Replace AniList's nominal 80-item cache (which previously retained all fresh entries past the limit) with a hard 80-entry / 8 MB encoded-response-cost LRU and five-minute expiry. Store decoded public results, coalesce matching concurrent queries and keep throttling/429 behavior. Refresh skips saved results; authenticated reads and mutations do not share flights or public caching.
- Shared flights release cancelled callers immediately and cancel underlying work only when the last caller leaves. Late completions cannot remove replacement flights. Explore has a retained observable model and a core loading lifecycle that rejects superseded season/content-policy results/errors, retains usable saved catalogs on failures and supports cancellation/retry.
- Add 27 core regressions and two offline native artwork cases. Native cases exercise production ImageIO decoding, bitmap reuse, color/download reuse, memory clear, cache-bypassing Retry and EXIF orientation, using Release-excluded synthetic fixtures. All prior focused/full suites remain enabled, including playback audio, Library indicators and Phase 2 navigation.

Local validation: **183 active core tests pass**, zero failures (188 enumerated, five optional/live skips), using Swift 6.2. App/UI-test sources pass Debug and Release syntax parsing; core type checking, shell syntax, project/workflow YAML parsing and whitespace checks pass. No performance benchmark or native success is inferred from these checks. This Linux workspace cannot compile SwiftUI/ImageIO/UIKit or run iOS simulators. Native Release compilation, iPhone/iPad tests/screenshots and unsigned IPA packaging are pending the PR workflow. Physical-device memory/scroll profiling, real AniList login and installed-player handoff remain device checks.

Publishing the PR queues validation. Per request, completion is not polled or monitored.

## Phase 2 native-readiness fixes — build 21

Version 0.7.1 on `fix/phase-2-validation`, based on merged PR #11 (`4f718dad27a2f48e2eeb8323d4d646b69bb612ff`). At this checkpoint Phase 3 had not started: Phase 2 was merged and compiled, but native validation was not yet green.

Reviewed [build 20 validation](https://github.com/goon-123/AnimeCompanion/actions/runs/38731157756), including the retained iPhone/iPad accessibility hierarchies and test logs. The Release build and core job passed. Weekly iPhone passed; focused/full iPhone and weekly iPad had failures; the other iPad jobs were cancelled. A successful IPA build does not establish UI correctness.

- Confirmed iPhone hierarchies assign `explore-browsing-controls` to Search, dub filters and display buttons, overwriting their identifiers. Remove that container identifier and the equivalent Continue Watching container identifier. Keep identifiers on the individual controls.
- Confirmed iPad portrait shows the empty detail placeholder with the browse sidebar hidden. Bind split-view visibility explicitly to `.all`, and restore browsing visibility on genre navigation, Schedule selection and the Browse action. Keep native compact-column behavior and browse/detail history.
- Put detail expansion identifiers on explicit toggle buttons, so episode actions retain their own identifiers when expanded. The same dub history, episode choices and secondary information remain available.
- Distinguish the playback sheet's resume label from the identical Continue Watching text behind it. Retain the exact episode-10 source assertion, assert that the sheet's resume disappears, then confirm the queue still resumes AniList's episode 9 at 2:05. No progress-storage or callback logic changes.
- Preserve positive UI assertions while waiting for typed episode values and using bounded, directional gestures to avoid overshooting the shorter detail header. Add an offline initial-tab browsing check across portrait/landscape/portrait. All six Phase 2 native cases remain in focused/full iPhone and iPad suites.
- Give the expanded focused/full suites 45/60-minute job limits; build 20's iPad jobs were cancelled at the former 30/35-minute limits. Per-test retries remain bounded, and no assertions or suites are disabled.

Local validation: all **156 active core tests pass**, zero failures (161 enumerated, five optional/live skips), by directly executing the freshly rebuilt Swift 6.2 XCTest bundle after the container's SwiftPM test runner hit its `/proc/stat` runtime crash. No tests were disabled. App/UI-test syntax parsing, core type checking, shell syntax, YAML parsing and whitespace checks pass. Native build/UI checks for build 21 remained pending at this checkpoint; their completion was not monitored automatically. The Phase 3 deferral at this checkpoint is superseded by the user's explicit build 22 instruction above.

## Remaining Phase 2: watch-first screens and adaptive navigation — build 20

Version 0.7.0 on `feature/phase-2-navigation`, based on merged PRs #9 and #10 (`788d96c3babb0f2068bab3060704f72fa3d09a63`). Phase 3 has not started.

- Balanced Explore hero, direct Library editor action and one compact browsing-controls bar. Existing immersive/custom-height and independent poster-size preferences remain available.
- Continue Watching projects watching/rewatching entries from AniList, resumes only the matching episode, excludes completed/unreleased/confirmed caught-up titles, and never writes tracking merely by opening playback.
- Airing Now groups Ready, Caught up, Upcoming and Unverified titles and uses one compact release/progress block per card. English-dub catch-up still requires reported counts, not estimates.
- Shorter detail header, watch/tracking/dub first, collapsible dub history/sources, bounded episode choices and More information. An explicit episode choice overrides automatic selection only for that playback sheet; ordinary resume still follows AniList.
- Native adaptive iPad tabs/sidebar and browse/detail panes share the same split-navigation state as the compact stack. Detail selection/history is separate from browse paths. Genre shortcuts retain fresh-route initialization; Schedule still returns to Airing Now when selected.
- Existing source EN/JA labels, filters, original text, English-first source identity, Library airing dots, OAuth hardening, source-refresh retention and filtered-pagination behavior are retained.

Local validation:

- Swift 6.2 core regressions: **156 active tests pass**, zero failures (161 enumerated, five optional/live checks skipped). Includes 12 new watch-first/episode/group/layout cases.
- One repeat invocation hit an environment-specific SwiftPM `/proc/stat` runner crash before building. Retrying the unchanged command rebuilt the final core changes and passed the full suite; no tests were disabled.
- All App and UI-test sources pass Swift frontend syntax parsing. Shell syntax and patch whitespace checks pass.
- Five offline native Phase 2 cases are added to both focused/full iPhone and iPad suites, covering the watch queue, grouped Schedule, detail disclosures/explicit episode selection, browse/detail rotation and saved hero mode. Existing native tests target the actual pane and adaptive tabs rather than assuming a full-width iPad screen or a bottom-only bar.
- This Linux workspace cannot compile SwiftUI or run iOS simulators. Native Release compilation, UI tests/screenshots and unsigned IPA validation remain **pending GitHub Actions**; syntax/core checks do not establish native success. Actual AniList sign-in, installed VidHub handoff and iPad multitasking/interactive-back behavior remain device checks.
- Validation will be triggered by the PR. Per request, no completion polling or ongoing monitoring is performed.

## Phase 2 start: source audio clarity and Library airing dots — build 19

Version 0.6.0 on `feature/phase-2-audio-sources`, based on merged PR #9.

- Correct the over-aggressive Phase 1 cleanup: remove balanced broken-expression text while retaining usable text on the same line. Parse source audio from the original name, description, title and filename before clipping display text. Recognize en/eng/English, ja/jpn/Japanese, regional tags, AIOStreams small-cap codes and flags. Subtitle lists, template literals, explicit negative reports and unspecified dual/multi audio do not prove English audio. Playback URLs are never rewritten.
- Begin Phase 2's compact source picker: prominent audio badges, playable-English count, saved audio filter, English-first ordering with stable original source identities, separate provider/quality/codec/size fields, a direct first-choice Play action, and expandable secondary controls/help. Sources with unspecified languages remain accessible, and an empty audio filter can reset independently of provider results.
- Library list and grid cards reuse Explore's currently-airing green dot. Completed/unreleased titles stay unmarked; duplicate Schedule catch-up panels remain absent from My Library.
- Give the source-information sheet's Done action its own accessibility identifier. The prior run's focused suites failed on an ambiguous test query matching two Done buttons. The iPad schedule-return regression now waits for the actual portrait tab to become hittable after rotation, retaining all navigation assertions.

### Validation

- Swift 6.2 compiled and ran **144 active core tests** (149 enumerated, five optional/live skips), with zero failures. Thirteen new cases cover original-field language recovery, English subtitles versus audio, mixed/unknown audio, small-cap and flag formats, broken-expression masking, technical fields, stable audio filtering/order and unchanged video URLs.
- All App/UI-test Swift syntax checks, shell syntax and whitespace checks pass.
- Two new native source-audio cases cover long/broken metadata, English filtering, correct episode handoff, unspecified-language safety, Japanese audio with English subtitles, reset recovery and iPad rotation. Existing Library checks now assert the dot in list/grid and its absence on finished titles. Native Release and full/focused iPhone/iPad execution will be triggered by this PR and is pending; no native pass, screenshots or IPA validation is claimed yet.
- Preview metadata and callback fixtures remain DEBUG-only with synthetic URLs and no AniList account writes. Physical sign-in, installed VidHub handoff and the actual audio tracks offered by a provider remain device/provider checks.

Phase 2 is started, not complete: the Explore/Library navigation overhaul, grouped Schedule cards, progressive detail sections and adaptive iPad navigation are subsequent work.

## Audit Phase 1: playback and discovery reliability — build 18

Version 0.5.0 on `improvement/phase-1-reliability`, based on merged build 17.

- Clean source names/descriptions without rewriting video URLs, remove broken template diagnostics from rows, bound row text and offer original add-on text in a separate information sheet.
- Preserve the selected episode and loaded sources on same-episode refresh failure. Changing episode or add-on still clears stale results. Existing AniList-first selection, manual overrides and local-only VidHub progress are retained.
- Continue filtered browsing in batches of up to five additional pages, aiming for twelve matches. Show checked-title coverage and distinguish a partial empty scan, completed empty scan, provider failure and missing dub information. Pagination retry preserves loaded pages.
- Add next-unwatched labels to Library list/grid cards without restoring duplicate Schedule catch-up panels. Completed/unreleased titles avoid misleading next-episode labels.
- Add random state correlation to the existing AniList implicit sign-in flow; reject duplicate/valueless callback parameters, credentialed redirects, malformed expiry and blank tokens. Registered redirect/client-ID setup is unchanged. OAuth state handling follows RFC 6749 section 4.2; sign-in with the user's actual account has not been performed.
- Add core cases for cleaned display text, exact playback URLs, successful empty stream responses, episode/return correlation, Library next labels, scan bounds/coverage and OAuth state validation. Five native Phase 1 cases cover cleaned source text/original inspection, failed refresh retention, callback episode isolation, a dubbed match on page six and continuing a partial empty scan to its end. Fixtures are DEBUG-only, and preview callback progress uses isolated defaults.

### Local validation, October 15, 2026 UTC

- Swift 6.2 compiled the complete core package and test bundle. The directly executed XCTest bundle passed **all 131 active core tests** (136 enumerated, five optional/live skips), with zero failures. This includes all fourteen new cases: twelve Phase 1 regressions and two playback regressions. The normal SwiftPM runner crashed in this container after compilation; invoking the same built XCTest bundle directly completed every suite successfully. No tests were removed or disabled.
- Core frontend type checking, syntax parsing of all App and UI-test Swift sources, shell syntax and whitespace checks pass.
- Five new native Phase 1 UI cases are included in the existing focused/full iPhone and iPad suites; their execution remains pending. Native compilation, screenshots and an IPA are not claimed as validated.
- The user explicitly approved publishing the Phase 1 branch on October 15, 2026 UTC. The destination is the existing public `goon-123/AnimeCompanion` repository. Hosted native checks will run on the implementation PR; their results are pending.

Physical AniList sign-in, signed installation and an actual installed VidHub handoff remain device validation. Previewed player returns exercise the production URL builder, callback parser and local progress store with isolated test defaults; they do not open an installed VidHub app or write to AniList.

## Today positioning, focused Library and genre fixes — build 17

Version 0.4.1 on `fix/schedule-today-library-genres`, based on merged PR #7.

- Weekly Schedule keeps all seven local calendar days, highlights Today and initially positions its releases below fixed week/filter/day controls. Day shortcuts and free scrolling remain available. A chosen day stays in view as releases arrive; freely scrolling cancels pending positioning, including while releases are loading. Previous/upcoming weeks do not jump back to the current week. Day/foreground notifications refresh today and follow a week boundary only when already browsing the current week.
- My Library list/grid cards no longer repeat catch-up panels, green/yellow poster markers or associated next-airing lines. Watched progress, dub availability/counts, Watch/+1/edit actions, sorting, saved display controls and the independent expandable Coming up for you section are retained. Schedule's full Airing Now comparison and detail progress remain unchanged.
- Genre destinations now have explicit route identity so replacing an Explore path cannot retain an earlier category's State filters. Repeated taps, including the same genre, open fresh all-catalog results. Normal anime detail/back navigation retains category state. Compact horizontal scroll views keep independent genre buttons outside anime links; list-card blank areas now share the link's hit shape.
- Added seven local-calendar unit cases (including timezone, next-day, week boundary, first-weekday and both daylight-saving changes), two deterministic native weekly cases, and list/grid/featured/all-shelf tap and swipe checks. Existing Library badge checks now assert their absence only in My Library and their continued presence in Schedule. All preview clocks/releases are DEBUG only, with no credentials or account writes.
- Local whitespace and shell syntax checks pass. This Linux workspace has no Swift/Xcode; application validation was performed on hosted runners as recorded below.

Earlier build-17 candidates exposed competing scroll-reader scopes and selected-day displacement as late release rows arrived. The corrected implementation isolates the vertical reader and keeps the requested day in place until a free scroll clears it. Dedicated weekly iPhone/iPad jobs supplement every existing suite. Test scroll helpers use shorter, direction-aware gestures; genre menu choices have distinct identifiers to avoid matching clickable tags.

### Verified application source: `df95b5f28f80f77f234af96940a0ce533e5be84a`

[Validation run 38067191016](https://github.com/goon-123/AnimeCompanion/actions/runs/38067191016):

- All **117 active core tests** passed (122 total, five gated/optional skips), including all seven calendar/timezone/DST cases.
- Universal Release compilation and all **four public-provider checks** passed. The unsigned ARM64 IPA is version 0.4.1/build 17, supports device families 1 and 2, retains iOS 17 minimum support and all four iPad orientations, and contains no DEBUG preview flags. IPA SHA-256: `245b05b533d448dc0e345b62bcd8552ac5ffe4f582fcfba3463f86ea0e9b4e25`.
- All **29 full iPhone** and **25 full iPad** UI cases passed on their first attempts on iOS/iPadOS 18.5 simulators built with Xcode 26.0.1/the iOS 26 SDK. This includes repeated category detail/back navigation and pagination, genre menu selection, list/grid/featured/every-shelf genre shortcuts and swipe-only behavior, Library cleanup with Schedule indicators retained, saved filters/custom sizing/rotation, dub counts, tracking validation, AniList-first resume selection and the previewed player flow.
- Both dedicated weekly jobs passed their two cases on the first attempt. All **17 focused iPhone** cases also passed on the first attempt.
- The duplicate focused iPad job hit its old 20-minute budget after an XCTest snapshot-query timeout; that case passed on retry, and the complete full iPad suite independently passed every case. The workflow as a whole therefore is **not** reported as green. The documentation/CI-only follow-up raises the focused budget to 30 minutes without disabling or changing any test assertion; its fresh run is pending.
- Reviewed weekly opening/manual-day/landscape captures and Library/genre-result layouts. Personal AniList sign-in/server writes, a signed installation and an actual installed VidHub handoff remain device checks; these suites use no account credentials or external writes.

The final follow-up changes only documentation and the focused-job deadline; application code, tests, project settings and simulator scripts are identical to the validated source above.

## Schedule, genre navigation and cinematic details — build 16

Version 0.4.0 on `design/schedule-genres-details`, based on PR #6's build-15 polish; PR #6 is left untouched.

- Schedule opens with the user's airing watchlist, behind-first ordering, green/yellow/neutral progress, original/dub comparison, next-airing times, direct playback and tracking actions. The weekly sub/dub calendar, saved filters, date picker and both week directions remain behind Weekly Schedule.
- Shared single-row genre buttons work in Explore, list/grid library entries, releases, details, related titles and recommendations. A tap switches to Explore and opens a fresh all-season genre query; genre buttons are outside the anime's navigation link.
- Details now use a larger fading banner, overlapping poster and clear status/rating/dub summary, a progress-aware resume button, four-part broadcast countdown, and consistent cards. AniList/LiveChart switching, tracking editor, image expansion, full dub evidence/history/dates, supporting metadata, trailers and external links remain.
- Added two core genre/model regressions and four native design/navigation regressions to the existing iPhone/iPad suites; moved the Airing Now filter assertions to Schedule and retained the library badge checks. UI fixtures are DEBUG only and contain no credentials or account writes.
- [Merged-source run 38014110089](https://github.com/goon-123/AnimeCompanion/actions/runs/38014110089) passed all 110 active core tests, universal Release compilation and public-provider checks. Native iPhone/iPad suites failed: genre navigation retained old filter state, and the full discovery-navigation case also reported a detail-opening failure. Build 17 addresses the genre identity bug and list-link hit shape and reruns the existing assertions. This earlier workflow was not a native validation pass.

# Build verification

## Version 0.3.2 / build 15

Simplifies native Explore featured titles, shelves, search and category list/grid cards to a green currently-airing dot, AniList list status and compact English-dub availability. Next-sub/next-dub episode numbers, dates and countdown rows no longer appear in Explore. Original broadcasts marked RELEASING receive the dot; a scheduled premiere alone does not. Reported/listed availability, partial dubs, estimates, announcements, unconfirmed reports and unknown data remain distinct. Full dub counts, catch-up progress and schedules remain in My Library, Schedule and anime details.

Explore shelves now use a neutral dark background; featured artwork retains its cover-derived accent and fades into that background. Poster sizing, grid-density preferences, metadata switching and tracking are retained. List rows wrap all reported genres instead of showing only the first three.

Adds nine core presentation cases and two native iPhone/iPad cases, included in both focused and full regression suites. Existing discovery checks now assert the requested compact badges and absence of schedule rows; library/detail count assertions remain.

[Build 13 / run 38010174866](https://github.com/goon-123/AnimeCompanion/actions/runs/38010174866), source `a7bb039fbfc28a09ad8ed5b87782a5edb5940e31`, compiled successfully. All 108 active core tests (113 enumerated, five optional/live skips) and all four separately executed live-provider checks passed. Its inspected universal ARM64 IPA is intact, unsigned and has no Debug fixtures; SHA-256: `ea4fdc4186e7d576cdfd95be18b577a72569dd5e7a71e539fa43f8d75671708a`. The focused iPhone suite passed eight of nine unique cases, but the new detail-dub-count lookup failed twice before the positive airing-dot portion of that case could run. The other new presentation case passed. Other native jobs were still running when this record was written; the workflow did not pass.

Build 14 removes the details panel's inherited container identifier, which overwrote child identifiers, and scrolls the existing count assertion into view before waiting for it. The failed build 13 accessibility hierarchy confirms that the visible label "Dub ~26/26 · estimated" inherited "anime-dub-schedule" instead of its child identifier. The count and positive airing-dot assertions remain enabled. [Build 14 / run 38011518553](https://github.com/goon-123/AnimeCompanion/actions/runs/38011518553), source `6fc066f2c99a1a92c58347129aaa3f9226f74a39`, compiled with all 108 active core tests and all four live-provider checks passing. Native jobs were still running when this record was written.

Reviewed three build 13 iPhone screenshots of the unchanged featured/shelf/list design. They showed the requested compact badges and no episode dates, and also revealed shelf controls showing through the always-transparent navigation bar. Build 15 restores native automatic navigation-background behavior as Explore scrolls and fixes singular episode wording. Final build 15 compilation, native regression results, screenshot review and IPA inspection are pending. Earlier results do not validate these final changes.

## Version 0.3.1 / build 12

Adds currently-airing library catch-up cards: green Caught up, yellow episodes behind, watched/aired episode numbers, the next airing time, a behind-only filter and Behind first sorting. Original broadcast and English dub comparisons are separately selectable and labeled. Unknown/stale original schedules and estimated dub counts cannot create a confirmed green/yellow status.

VidHub searches the next unwatched AniList episode for tracked titles, ignoring stale local episode-one resumes while preserving the selected episode's resume position. Library cards provide a direct Watch button; details place Watch before longer metadata. Active-library refreshes preserve Undo only if confirmed tracking fields remain unchanged. This version also fixes inherited LiveChart control identifiers and Debug preference reset persistence discovered in the build 9 native results.

### Completed build 12 verification

[Run 37943034223](https://github.com/goon-123/AnimeCompanion/actions/runs/37943034223) completed successfully on October 9, 2026 UTC. The built and tested source is `df62a903ae99bbd75bc592b8f057c33d7cc1038a` (tree `fd5e3d1a086074002a7df44f5b6a1ec700177908`). Subsequent verification-document updates do not change the app, package, tests or workflow.

- All 99 active core tests passed: 104 enumerated, five optional/live checks skipped, zero failures. All four separately executed live-provider checks passed, including AniList and LiveChart matching; their actual results were checked rather than relying on the step's continue-on-error setting.
- All seven focused native UI cases passed on each device family: airing catch-up/playback, immersive artwork/source launch, metadata matching, tracking controls and adult-setting persistence.
- All 19 full iPhone 16 simulator UI cases passed, with zero failures and no test retries.
- All 15 full 11-inch iPad Pro (M4) simulator UI cases passed, with zero failures and no test retries. These include portrait/landscape layout, saved display preferences, airing indicators, playback, filters, repeated detail returns and real pagination.
- Xcode 26.0.1 and the iOS 26 SDK compiled the universal ARM64 Release app. Native UI tests used iOS/iPadOS 18.5; this is not a claim that build 12 was natively tested on iOS 26. The simulator script prefers the available iOS 18 runtime to avoid hosted iOS 26 first-boot stalls and does not pause simulator system services. All navigation, scroll-retention, pagination, filter-reset and layout assertions remained enabled.
- Reviewed 11 build 12 screenshots: caught-up and behind list cards, grid poster markers and complete airing panels, automatically selected VidHub episode 9 for eight watched episodes, iPad rotation, reachable Reset and retained populated discovery results.
- Inspected both archive ZIP layers and the delivered IPA. It is version 0.3.1/build 12, minimum OS 17, iPhone/iPad families, all four iPad orientations, with an executable ARM64 app, no signature or embedded provisioning profile, and no Debug fixtures or preview launch strings. IPA SHA-256: `07d695310c8befa5a66f090345b5e9501678b5881a0ba25a3763a857ed835a70`. GitHub artifact ZIP SHA-256: `37fd5edc60104d267c21e372a002a0f9023bb28804c19193733a7e973f150772`.

The native airing tests use Debug-only synthetic progress/schedules and a safe player-launch recorder. They exercise the real episode selection and URL builder, but do not sign in, mutate a personal AniList library or launch the installed VidHub app. Actual account writes, player handoff and signed physical-device behavior still require the user's device. Opening Watch does not itself mark an episode watched. The unsigned IPA needs the existing signing/sideloading method; it is not a TestFlight build.

### Earlier candidates and fixes

The first candidate, [build 10 / run 37939078512](https://github.com/goon-123/AnimeCompanion/actions/runs/37939078512), compiled successfully. All 99 active core tests (104 enumerated, five skipped), all four live-provider checks and all seven focused native cases on each device family passed. Screenshot review found an unavailable SF Symbol rendering the library next-episode button blank. Build 11 replaces it with an explicit +1 label and adds a colored catch-up marker on grid posters. Its native grid check also reveals the full airing panel, and playback screenshots capture the automatically selected episode before manual override.

Build 10's full iPad suite passed all 15 cases. Its full iPhone suite passed 17 of 19 unique cases, but the discovery edge-swipe case failed twice and the saved-dub-filter case failed twice; the workflow did not pass. The failure hierarchy retained active filters after the bottom Reset button was tapped, and the retry inherited those filters. Build 12 moves Reset into the always-reachable toolbar and adds explicit reset-state assertions. The automated edge swipe is slower, with every original return/scroll/pagination assertion retained. Full jobs have a 35-minute limit so startup and artifact export do not cut off the larger suites.

[Build 11 / run 37941696936](https://github.com/goon-123/AnimeCompanion/actions/runs/37941696936), source `ae81ce87192d286d59f04afef141771ad794c17a`, compiled with all 99 active core tests and all four live-provider checks passing. Its inspected universal ARM64 IPA is intact and unsigned with no Debug fixtures, version 0.3.1/build 11, minimum OS 17 and all iPad orientations. IPA SHA-256: `e02387ae6b4a105de9a3d418665b615974ca848e3ae520d419543bf9c9958e18`. All seven focused native cases on each family and all 15 full iPad cases passed. The full iPhone suite again passed 17 of 19 unique cases, with discovery edge-swipe and saved-dub-filter cases each failing twice (21 executions, four failures). That workflow failed; build 12's successful results above validate the subsequent fixes.

Whitespace and shell syntax checks passed locally. The earlier temporary local Swift toolchain is no longer available, so the final Swift compilation and native verification were performed on the hosted macOS runners.

## Version 0.3.0 / build 9

Adds LiveChart web metadata switching with ID-matched AniList tracking, a persistent adult-content setting, an episode/rating/notes editor, next-episode actions, optional completion, and confirmed-save Undo. Native adult filtering and discovery caches are connected throughout the app.

Local validation on October 9, 2026 UTC:

- Swift 6.2 core suite: 93 tests enumerated, 88 active tests passed, five optional/live checks skipped, zero failures. New tests cover bidirectional ID matching and ambiguous seasons, shared mapping downloads, every adult-query filter, separate discovery caches, tracking bounds/completion/rewatches, preservation and explicit clearing of tracking fields, confirmed deletion, and metadata refresh.
- Direct Swift frontend type checking of AnimeCore and syntax parsing of all App/UI-test sources passed. Shell syntax and patch whitespace checks passed.
- Live checks: LiveChart ID matching and news passed. AniList public requests returned HTTP 403 in this environment, also preventing the dub test's AniList metadata probe. This is not a claim that AniList is unavailable on devices; repeat those checks from the hosted build runner.
- [Published run 37880226775](https://github.com/goon-123/AnimeCompanion/actions/runs/37880226775), source commit `c9cfce4f92d85968d11471bd258d751efb28128f`: universal ARM64 Release compiled with Xcode 26.0.1/iOS 26 SDK. All 88 active core tests and all four live-provider checks passed on GitHub, including AniList and LiveChart matching. The inspected IPA has intact ZIP layers, version 0.3.0/build 9, iPhone/iPad families, minimum OS 17, all four iPad orientations, an executable ARM64 app, no signature and no Debug preview strings. IPA SHA-256: `e7b8efddc3b6d745c64537c633516379265d9d1982954f4883ad0f2f2b3d8063`.
- Native checks ran on iOS/iPadOS 18.5. Immersive artwork/source-launch checks, adult-setting persistence and invalid-episode rejection passed on both families. The overall native workflow failed: the LiveChart edit-button test could not locate its identifier because the parent identifier overwrote child identifiers; its reset also did not persist the source choice and affected later playback tests. Some full iPhone discovery/filter checks also failed. Version 0.3.1 fixes the identified identifier/reset issues and reruns the assertions rather than treating that failed workflow as a pass.

## Earlier build verification

Verified app implementation: `470380ee4fbe00450faaa3d0794c19d8fd688914`.

[Successful universal build and native iPhone/iPad workflow](https://github.com/goon-123/AnimeCompanion/actions/runs/37328305383), October 5, 2026 (UTC).

The archive inspected before the workspace disconnected was built from `c4e8c0465c202d1ef0f395df9382a15ca6aba572`. The subsequent commit changes only CI scripts; App and AnimeCore sources are identical. [Download that validated build 4 archive](https://github.com/goon-123/AnimeCompanion/actions/runs/37326188379/artifacts/11352576849). Extract AnimeCompanion-unsigned.ipa and use the existing signing method.

## Build 4 changes

- Added saved English-dub filters: All anime, Dub available, Airing dubs, Scheduled dubs and No dub reported. Explore previews, full categories and search share these choices, a minimum AniList rating and Hide completed setting.
- Missing provider data stays unknown. No dub reported describes an index record without a dub listing, release or announcement; it does not predict whether a dub will ever be made. Scheduled dubs requires a verified future date and excludes estimates and indefinite delays. Known complete or partial dubs with unknown episode counts remain eligible for Dub available.
- Added large swipeable featured posters with every reported genre, rating, library status, current dub availability, next dub/sub airing, synopsis, View details and full-screen artwork expansion. Wide iPad windows show the complete cover beside its information. Narrow windows show information over a faded portrait cover. The selected poster remains selected after returning from details.
- Added an independent, automatically saved featured-poster height control. Existing Explore shelf/list/grid sizes and library list/grid/Coming up for you sizes remain independent. Requested grid density stays saved from one to eight columns, with temporary fitting limits for narrow windows.
- Adopted silver native Liquid Glass navigation on iOS/iPadOS 26. Bottom tabs remain accessible on iPad in portrait and landscape. Earlier supported systems use material styling for custom controls. Reduce Transparency uses opaque controls; Reduce Motion avoids animated poster selection.

## Completed validation

- Compiled the universal ARM64 Release app with Xcode 26.0.1 and the iOS 26.0 SDK. The minimum remains iOS/iPadOS 17. The IPA declares both iPhone and iPad families and all four iPad orientations, retaining the existing bundle identifier and build number 4.
- Inspected the delivered archive and IPA before the workspace disconnected. The ZIP is intact, the app executable is ARM64 and executable, signing is absent, and Debug-only preview launch arguments are excluded. IPA SHA-256: `feda96d82014c2a1da1413c539ddd014d2ea45cade8f3a4a8aedd826cc164905`. GitHub artifact ZIP SHA-256: `53a75926ef62acb109345939ab96935fe4e9b81bcf6301a83481652ecb54bef8`.
- Passed **30 offline core tests**, including missing-provider filter matching, verified versus estimated dub dates, inclusive rating thresholds, completed-library filtering, saved preferences and existing poster-fitting bounds. The optional captured-source test was skipped because captures are not bundled. Three live checks are gated during the offline step.
- Passed **all three separately executed live checks**: AniList public browsing, Anime News Network and English dub providers. Their actual passing results were checked even though the workflow permits that diagnostic step to tolerate temporary provider outages.
- Passed **all 10 native iPhone simulator UI cases**: all tabs/settings, dub/library/Completed/next-airing indicators, category filters, display options and density, library rating sorting, details and expanded artwork, schedule/date navigation and saved Dub selection, repeated category Back/edge-swipe returns with real pagination, featured-poster paging/expansion/return retention, and shared dub/rating/completed filters across search, categories and relaunch.
- Passed **all six native 11-inch iPad Pro simulator UI cases**: both new Explore feature cases, repeated list/grid category returns and real pagination, every tab and details/full-screen artwork in both orientations, independently enlarged Explore shelf/list/grid artwork, two-/three-/eight-column layouts, larger library and Coming up for you posters, and saved independent preferences across rotation and relaunch.
- The iPad Explore sizing case needed one test retry after a drag selected 411 points against the test's 420–480 point setup range. The retry passed the complete original growth, shrink, density, bounds, genre and persistence assertions. The initial failed attempt is retained in the result bundle. This run contains seven iPad test executions for six unique cases; the workflow concluded successfully.
- Reviewed **52 screenshots of the unchanged app implementation** before the workspace disconnected: 27 iPhone and 25 iPad images from [the earlier verification run](https://github.com/goon-123/AnimeCompanion/actions/runs/37319567520), including large featured artwork, silver tabs, saved filters, populated detail returns, wrapping genres, enlarged shelves/library posters, details, schedule and tablet rotation. Later changes concern only UI-test gestures and CI startup; the final simulator run also provides screenshots and result bundles.

## Retained behavior and verification scope

Category pages reuse loaded results and pagination for unchanged filters. Canceled or stale requests cannot overwrite the current selection, and explicit refresh replaces results after a successful response. The shared navigation case checks three detail-return cycles in each of List and Grid, retained scroll/filters/density/count, and another actual page before a further return.

Every reported genre remains visible in Explore and My Library grid cards and Explore shelf cards. Continue watching and mature-story browsing remain removed. Coming up for you remains in My Library. News retains multiple sources, optional thumbnails and clearly labeled on-device weekly/monthly reading-history popularity.

Native checks use iOS/iPadOS 26 simulators. Earlier OS material fallbacks, physical devices and actual multitasking windows are separate device checks; narrow-window fitting is covered by core tests. Preview library progress and the future release used for Coming up for you resizing are Debug-only fixtures, excluded from the device app. They do not authenticate or write to an AniList account.

The existing AniList implicit sign-in, callback validation and confirmed-server-write behavior remain unchanged. Personal-account sign-in, token persistence and actual library mutations require the signed device and its existing AniList client setup.

## CI and artifacts

Hosted iOS 26 simulators can stall at first boot. Startup is bounded separately. Spotlight indexing is disabled on the disposable runner, and a runtime-path-guarded watcher pauses known simulator wallpaper/background push processes and resumes them on cleanup. Push-delivery tests must run separately without that watcher. Every UI assertion remains enabled, and XCTest permits one retry while retaining both attempts.

The successful run provides AnimeCompanion-unsigned-IPA, AnimeCompanion-simulator-screenshots, AnimeCompanion-iPad-screenshots, AnimeCompanion-simulator-check and AnimeCompanion-iPad-simulator-check artifacts. Screenshot export also runs after a failure.

The local workspace disconnected during delivery, so the direct IPA attachment could not be saved. The validated GitHub artifact above is the delivery fallback. Repository source and this verification record remain available at [goon-123/AnimeCompanion](https://github.com/goon-123/AnimeCompanion).

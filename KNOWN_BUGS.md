# Known bugs

Bugs the user has reported that are still open. Every assistant working on
AniNext reads this file: it is linked from `AGENTS.md`, `HANDOFF.md` and
`HANDOFF-CHATGPT.md`.

- Add a bug in the user's terms, as the behavior they saw, not as a diagnosis.
- When a build fixes one, move it to "Fixed" with the build number, and add
  the item to that build's phone checklist so the user can confirm it.
- Leads are guesses about where to look. Check them before relying on them.

## Open

No other reports currently listed.

## Fixed

### Build 219 (0.62.64) — awaiting phone confirmation

### Linked series show the linked icon but aren't in my MangaBaka list

- Reported: 16 December 2026, on 0.62.63 (218).
- What happened: many saved series showed the MangaBaka link icon, but
  weren't in the MangaBaka reading list. Most came from the Tachimanga
  import, and nothing showed whether a series was only linked or actually
  tracked.
- Cause: the import (and any link) only records which MangaBaka series a
  saved series belongs to. The app showed every link as if the series were
  tracked, and the import screen called them "tracked series".
- Fix: the app keeps the MangaBaka reading list separately from links
  (`MangaBakaReadingList`, checked on demand and kept per account). A link
  alone shows a mint link; a series in the list shows its status symbol in
  the status colour; Saved series cards say "Not in MangaBaka list". The
  import screen now says links don't add series to the list.

### No way to see which linked series are tracked, or to add them

- Reported: 16 December 2026, on 0.62.63 (218).
- What happened: there was no way to check the whole library against the
  MangaBaka list or to add linked series to it.
- Fix: Saved series → grid menu → Check MangaBaka list (also from a notice
  when linked series are missing). It reads the whole list, shows what's
  in it and what isn't, lets you pick series one by one or all at once,
  shows what each would be added as, asks before adding, and never changes
  an entry already in the list or progress on the phone. Sign-in and
  connection problems stop the run with a clear message and Try again.

### "Open in [source]" reopens the MangaBaka page

- Reported: 16 December 2026, on 0.62.63 (218).
- What happened: on a linked series, choosing Open [source] page showed the
  MangaBaka page again; going back revealed the source page underneath.
- Cause: Saved series (and some other lists) opened the MangaBaka page with
  a view link, and SwiftUI keeps such a page above every page pushed after
  it with a route, so the source page went underneath.
- Fix: every series and source page now opens through a route, registered
  on every navigation stack, so Open [source] page goes on top and Back
  returns to the series page, then to the list.

### Build 218 (0.62.63) — awaiting phone confirmation

### Dropped doesn't show in red

- Reported: 16 December 2026, on 0.62.62 (217).
- What happened: anime list status colours weren't the same everywhere.
  In Explore, Watching was yellow and Completed green, but Dropped (and
  Paused, Planning) showed grey, and My Library and series details didn't
  colour the status at all.
- Fix: one status palette for the whole app (`TrackingStatusTone` in
  AnimeCore, colours and icons in `App/TrackingStatusStyle.swift`):
  Watching yellow, Completed green, Dropped red, Paused orange, Planning
  blue. Explore, search, My Library (cards and status filters) and series
  details all use it, and manga statuses follow the same colours.

### Explore cards don't show the dub and rating badges

- Reported: 16 December 2026, on 0.62.62 (217).
- What happened: My Library posters show a small DUB badge and an AniList
  rating; Explore's posters didn't (Explore had them turned off and showed
  a line of text instead, and See all lists showed neither).
- Fix: Explore, See all, search, Home's trending shelves and related
  series use the same poster badges as My Library, at the same sizes:
  grid cards like My Library's grid, list rows and shelves like its list.

### There's no dub filter in Explore

- Reported: 16 December 2026, on 0.62.62 (217).
- What happened: the dub filter could only be found in See all lists and in
  Settings; Explore's own header had no way to open it.
- Fix: a filter button in Explore's header (and Dub filters in its ⋯ menu).
  While a filter is on, a bar above the shelves says which, with Clear.

### Build 217 (0.62.62) — awaiting phone confirmation

### The app crashes when I long-press a series in the local library

- Reported: 16 December 2026, on 0.62.61 (216).
- What happened: touching and holding any series in Saved series ended the
  app every time, so its actions (Select, Link, Categories, Remove) couldn't
  be used.
- Cause (reproduced in the simulator): the larger card shown above the
  actions is put on screen by the system, away from the Saved series screen.
  Its cover looked for the app's source store on that screen, didn't find
  it, and SwiftUI stopped the app.
- Fix: the card is given the source store directly and has a fixed size, and
  covers no longer depend on the screen's display scale. A UI test touches
  and holds a saved series, then uses Select series and Link with another
  series.

### Build 214 (0.62.59) — awaiting phone confirmation

### All tab shows anime differently from the Anime tab

- Reported: 15 December 2026, on 0.62.58 (213).
- What happened: anime in All used a plainer card without the countdown,
  progress bar, genres and DUB details the Anime tab shows.
- Fix: All uses the Anime tab's rows and cards for anime, and the Manga &
  Novels ones for reading.

### Manga library and For you are missing score and status

- Reported: 15 December 2026, on 0.62.58 (213).
- What happened: some manga showed a rating and others didn't, a series on
  hiatus didn't say so, and For you showed "Unknown" for many series even
  though their pages had a status.
- Fix: score and status are shown in the library, and slim MangaBaka records
  are filled in from the public catalog.

### Import from Tachimanga doesn't let me select the backup file

- Reported: 15 December 2026, on 0.62.58 (213).
- What happened: choosing a `.tmb` or `.tachibk` in the file picker didn't
  continue the import.
- Fix: the import uses the system document picker directly.

### Build 213 (0.62.58) — awaiting phone confirmation

### The Anime tab's grid size doesn't change

- Reported: 15 December 2026, on 0.62.57 (212).
- What happened: choosing how many titles show per row in the Anime tab's
  grid changed nothing.
- Fix: All, Anime, and Manga & Novels each keep their own titles-per-row
  choice, from the grid button or by pinching.

### Build 212 (0.62.57) — awaiting phone confirmation

Build 212 combines both builds that were numbered 211. The two fixes below
first appeared in the build 211 made from `main`.

### Linked series looks different from Library than from Saved series

- Reported: 15 December 2026, on 0.62.55 (210).
- What happened: a series linked to a reading source opened one page from
  the Library and another from Saved series.
- Fix: both open the same MangaBaka page, which shows Chapters first.

### Covers for saved series and the library are not kept on the phone

- Reported: 15 December 2026, on 0.62.55 (210).
- What happened: covers were downloaded again and did not show offline.
- Fix: Library and Saved series covers are kept on the phone.

### Build 210 (0.62.55) — awaiting phone confirmation

The reader now handles interruptions independently of the slider, checks
the current read-ahead window again and opens Next at page one. The exact
trigger for the intermittent slowdown is still unconfirmed.

### Reader: auto-scroll, hold to scroll and next-chapter loading stop working

- Reported: 12 December 2026. The build was not stated; the newest build then
  was 0.62.54 (209).
- What happens: sometimes auto-scroll, hold to scroll and automatically
  loading the next chapter all stop working while reading.
- Expected: all three keep working for the whole reading session.
- Reproduce: not yet known. It happens only some of the time.
- Lead: `App/WebtoonReaderView.swift` (`autoScroll`, `prepareNext`,
  `requestNext`, `nextLoad`) and `App/WebtoonCanvas.swift`. Build 209 changed
  how hold, auto-scroll and continuation use the scene phase.

### Reader: images load less efficiently after that

- Reported: 12 December 2026, together with the bug above.
- What happens: once auto-scroll, hold to scroll and next-chapter loading
  have stopped working, the reader starts behaving oddly and page images load
  less efficiently than before.
- Expected: images keep loading as quickly as at the start of the session.
- Reproduce: follows the bug above. Check both together.
- Lead: the image read-ahead and cache in `App/WebtoonCanvas.swift`.

### Reader: Next in the middle of a chapter opens the next chapter in the middle

- Reported: 12 December 2026.
- What happens: tapping Next while partway through a chapter opens the next
  chapter at about the same scroll position, in its middle.
- Expected: Next always opens the next chapter at its first page.
- Reproduce: open a chapter, scroll to about the middle, tap Next.
- Lead: `select(_:extensions:)` and `showPages(_:)` in
  `App/WebtoonReaderView.swift`. `showPages` restores a saved position unless
  `startAtBeginning` is set, and `select` reuses pages already in the strip.

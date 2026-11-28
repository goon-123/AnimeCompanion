# Retain the Settings sheet while changing colors — 0.61.6 (151)

The 0.61.4 host refresh change was insufficient: the user still observed a pop
from Appearance to Settings in 0.61.5. Previously each tab owned its Settings
sheet, and the sheet content owned its navigation path. The account menu also
pushed a separate Settings directory without registering the Appearance route.

Settings now has a session-owned presentation state and navigation path. A single
presenter above the native tab hosts presents Settings; tab buttons only request
it. Supplementary feature sheets use the same retained state, with the underlying
presenter disabled while they are shown. The account menu dismisses before
opening this same Settings sheet. Existing Back, Done, account selection and
deferred tab/iPad layout changes still use normal dismissal.

New and reset themes use Peach accents with Classic backgrounds/cards. Upgrades
from the stock Peach/Plum revision-1 theme adopt Classic; other customized themes
are preserved. Explicit Plum selections saved by this version remain Plum.

The UI regression starts in Light mode, changes several accents, and waits for
any delayed pop. It also checks background and color scheme changes, reset to
Peach/Classic, reopening, Back/Done, tab switching and the account-menu route.
State tests cover duplicate open requests, delayed account presentation and
applying an account selection exactly once on dismissal.

Manual check: Settings → Appearance & layout → Light → Rose → Emerald → Peach.
Stay on Appearance for every choice, then try a background, custom accent and
Dark/System. Reset should select Peach and Classic. Repeat via Accounts → App
settings. Back and Done should still work, including after switching accounts.

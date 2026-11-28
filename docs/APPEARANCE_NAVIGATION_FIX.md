# Keep Appearance open when changing colors — 0.61.4 (149)

The native tab environment previously treated every theme or light/dark change
as a reason to replace its hosting root. That update could reset the navigation
of the Settings sheet, returning from Appearance & layout to the directory.

Visual preferences now update inside the retained pane: its observed activity
forwards color scheme, and its SwiftUI body observes the live semantic colors.
UIKit still receives the current background and tint. Structural layout changes
and content identity changes keep their existing refresh behavior.

Settings also owns an explicit NavigationPath with a value-based appearance
route, used by both the normal directory and search results. The selected page
is independent of the label or destination being redrawn with a new color.

The focused regression changes accent presets, background palette, light/dark/
system appearance and reset, checking that the page remains visible. It also revisits Appearance to check
the saved selection, then returns to the directory and switches tabs. The system custom color picker uses the same retained pane.

Manual check: open Settings → Appearance & layout; change an accent, custom
color, background and color scheme. The page, scroll position and picker should
stay open while colors update immediately. Back and Done should still work.

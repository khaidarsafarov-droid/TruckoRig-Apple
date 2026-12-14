# Home / Journal screen contract (Android and iOS)

Shared names, strings and rules for the main screen, from Gemini's Home review (all 20 items approved by the owner).
Android implements this first; iOS matches it. If a rule changes, change it here first and in both apps.

Numbering: P0 = items 1-7, P1 = 8-15, P2 = 16-20 (the numbering in the Gemini reply file is shifted).

## 1. Screen order (top to bottom, phone)
1. Compact top bar, 56 dp/pt: [menu] TruckoRig + gold lock icon | [search] [share report].
   No greeting line, no avatar button (the Profile tab covers it). The lock opens the Privacy screen.
2. Search field (only while search is open; autofocus, clear "x").
3. Week / period summary card (hero), compact, about 148 dp. No weekday dots (they live in Stats/Goal).
4. Quick-action strip: one row of 4 capsules, 40-44 dp tall: Diesel, Expense, Scan, Paycheck (in this order), gold icon + 13-14 sp label.
5. Checklist (see section 5).
6. One sticky filter row: chips + calendar button on the right.
7. Load cards.
8. Gold FAB "Add load" bottom right (16 dp from the edge, above the bottom bar). It stays the reference on Android; iOS moves its "+" to the same FAB.

Target: about 290 dp from the top of the screen to the first card, so 2 cards are visible above the fold.

## 2. Filters (one model, no duplicate menu + chips)
Chip order: This week (default on both platforms), Today, Last week, This month, All loads, Open disputes, Not delivered.
The calendar button opens one sheet with tabs Day / Week / Date range. A chosen day, week or range appears as an extra gold chip "Nov 10 - Nov 16  x"; the x returns to This week.
- Open disputes = active disputes only (dispute open, not completed).
- Not delivered = loads that are not cancelled and have no actual finish date, and whose last delivery date is today or later or unknown.
Share / period report stays in the top bar and exports the currently selected filter.

Summary card rules:
- This week: "Week N · Dec 13 - Dec 19", gross, "of $8,000 goal", Est. net when cost records exist, goal ring with the percent only (no "of goal" caption inside the ring), RPM | Miles | Loads.
- Today / Last week / This month / custom: period title ("Last week · Dec 6 - Dec 12"), gross, Est. net, RPM | Miles | Loads, no ring.
- All loads: "All time" (or the chosen year), same stats, no ring.
- Period title never repeats the load count ("Last week", not "Last week (0 loads)").
- Open disputes / Not delivered: one-line summary banner instead of the full card ("Open disputes · 1 load · $780").
- The summary always follows the selected filter.
- Hidden when the selected filter has 0 loads (the empty state speaks instead). When the whole journal has 0 loads, the welcome card replaces it.

## 3. Load card (one card on both platforms)
- Header band (navy): "Sat, Dec 12 · #T-114820", status chip, RPM badge "$3.08/mi" on the right.
- Body: amount "$1,850" (24-26 sp), camera and scanner buttons (48x48 dp touch target), route as city names only ("Columbus, OH" to "Atlanta, GA"), one chevron inside the card.
- Footer: "600 mi · 2 stops · 2d" and the source tag (RELAY / MANUAL / BROKER).
- Not on the card (they belong in Load Detail): street addresses, "$X/day" pace.
- Active dispute: 3 dp red left bar + chip "In dispute" with a warning icon. No red wash over the card.
- Resolved dispute: neutral slate chip "Dispute resolved" with a check icon, no red bar.
- Cancelled: 3 dp amber left bar + amber chip "Cancelled · TONU $175", RPM badge hidden.
- Compact mode (P2, for long journals): 2-line card about 84 dp, no camera/scanner buttons on the face.

## 4. Delete
- Swipe left = delete. Plain load: removed from the list at once, snackbar "Load deleted" with Undo for 5 s; the real delete happens after the snackbar closes.
- Load with attached photos/documents or an active dispute: confirm dialog first.
- Delete failure: snackbar with Retry (not a toast).

## 5. Checklist and empty states
| Place | Text (EN) | Rule |
|---|---|---|
| Welcome card (0 loads in journal) | "Start your load journal" / "Paste an Amazon Relay trip or add a load by hand to track rate per mile and weekly net." / "+ Add your first load" / "Paste from Amazon Relay" | Only when the journal has 0 loads. Replaces the $0 summary. |
| Checklist, full | Title "Quick setup", badge "X of 4", close "x". Steps: 1 Add your first load, 2 Set a weekly goal, 3 Log a fuel stop, 4 Add your name | Journal has 0 loads and not dismissed. No fake pre-completed step (starts at "0 of 4"). |
| Checklist, collapsed | "Quick setup · 2 of 4 · Next: Log a fuel stop" > x | After the first load. Hidden at 4 of 4 or after x. |
| Empty filter | "No loads in Last week" / "Pick another period or add a load for these dates." / "Show This week" / "Add load" | Journal has loads, the selected filter has none. |
| Empty search | "No matching loads" / "Try a different trip #, city, or date." / "Clear search" | Search has no result. |

The checklist is shown offline too (the app is local-first). Rows use vector icons and announce "Completed" / "Not completed".

## 6. Tabs, banners, grouping
- Tabs: Journal / Stats / Profile on both platforms.
- Search placeholder: "Trip #, city, or date".
- Shared banners: offline banner, loading skeleton on first load, import notice after pull-to-refresh.
- Week grouping in This month, All loads and custom ranges: section header "Dec 4 - Dec 10 · 3 loads · 1,005 mi · $3,255". Month names are capitalized ("Dec", not "dec").

## 7. Bottom clearance and FAB
The list, checklist and empty states keep bottom padding = bottom bar + FAB + 32 dp, so nothing is hidden behind the FAB or the floating bar.
The FAB is hidden while the empty state already shows a big "Add" button. It collapses from "+ Add load" to a "+" circle when the list is scrolled down.

## 8. Accessibility
- Checklist rows and load cards merge their children for screen readers; states are announced.
- Text on the navy hero: primary #F8FAFC, secondary no darker than #A5B4CF.
- No state is shown by color alone: RPM badge and dispute/cancel chips carry text and are read out with their meaning.
- At font scale >= 1.5 the hero stacks vertically.

## 9. Layout tokens
topBar 56, quickAction 42, fab 56, hero radius 24, card radius 20, pill 999.
Theme stays Midnight & Gold. Pricing stays $4.99/month, $49.99/year, 14-day trial.

## 9. Android implementation notes (for iOS parity)
- Filter chips: This week (default), Today, Last week, This month, All loads, Open disputes, Not delivered, plus a calendar button. A custom day/week shows a gold chip with × that returns to This week.
- "Open disputes" lists active disputes only (dispute not completed).
- "All loads" summary is titled "All time"; a selected archive year is titled with the year. A period with 0 loads shows no summary card.
- Delete: swipe left deletes with an "Undo" snackbar for 5 s. If the load has photos/scans or an active dispute, a confirm dialog appears first ("Delete this load?"). A failed delete shows a snackbar with "Retry".
- Pull-to-refresh shows a short "Journal updated" capsule.
- Week grouping headers: "Dec 4 - Dec 10 · 3 loads · 1,005 mi · $3,255" in This month, All loads and a calendar week. Week start follows the loads week-start setting (default Sunday).
- "Set goal" gold capsule in the This week hero when no goal is set opens a bottom sheet "Weekly goal" with "Save".
- Compact cards: toggle "Compact cards" appears above the list when the journal has more than 20 loads; compact card is a two-line ~84 dp card (date · #trip, gross / route, miles or status), no camera/scan buttons on the card. Choice is remembered.
- Haptics: confirm feedback when the weekly goal reaches 100% and after a load is saved.

## 10. iOS implementation notes (TruckoRig-Apple)
Sections 1-9 above are copied unchanged from MyFinance docs/home-screen-contract.md (feature/home-p2).
- Quick actions: Diesel, Expense, Scan, Paycheck (same order as Android).
- Compact cards: toggle "Compact cards" above the list when the journal has more than 20 loads; remembered.
- Delete: swipe hides a plain load with an Undo banner for 5 s, then deletes; photos/scans or active dispute ask first; a failed delete shows "Could not delete load" with Retry.
- Banners: offline banner, loading skeleton until the first journal read is published, "syncing" banner during pull-to-refresh, import/refresh result as the shared banner.
- Set goal capsule opens the weekly goal screen (Stats).
- Deviations to reconcile: FAB does not collapse to a circle on scroll and has no long-press menu; Open disputes / Not delivered still show the full summary card instead of the one-line banner.

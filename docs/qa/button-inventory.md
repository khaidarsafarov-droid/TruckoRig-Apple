# Button inventory

Checked against the SwiftUI screens on this branch. “Covered” means an automated test opens that control and checks the result. Screenshots of the light Midnight & Gold theme are the `qa-screens` artifact from the macOS workflow (`ScreenCatalogScreenshotTests`).

Prices stay $4.99 / month and $49.99 / year. The only trial is the 14-day App Store introductory offer.

| Screen | Control | Expected action | Covered | Status |
| --- | --- | --- | --- | --- |
| Journal | Add load | Opens the add-load sheet | yes | SaveLoadUITests saves a load; the tour opens the sheet and cancels |
| Journal | Records menu | Opens Analytics, Paychecks, Diesel, Expenses, Taxes, Maintenance, Gallery, Map | yes | Screen tour opens each and checks the title |
| Journal | Search | Shows the search field | yes | Screen tour types `qa` and closes search |
| Journal | Filter All | Shows every load | yes | Screen tour |
| Journal | Filter Today | Filters to today | yes | Screen tour |
| Journal | Filter This week | Filters to this week | yes | Screen tour |
| Journal | Filter On a date | Shows the date picker | no | Chip exists; the tour does not open the picker |
| Journal | Filter Range | Shows from/to dates | no | Chip exists; the tour does not open the range |
| Journal | Filter menu | Same filters, plus disputes, unfinished, yesterday, last week, this month | no | Menu is the same model as the chips |
| Journal | Calendar | Month grid; close returns to the journal | yes | Screen tour opens and closes it |
| Journal | Calendar, select week | Filters the journal to that week | no | Not tapped, so the journal filter is not changed |
| Journal | Month chip | Month and week picker; close returns | yes | Screen tour |
| Journal | Share | Asks PDF or text, or cancel | yes | Screen tour opens the dialog and cancels |
| Journal | Share PDF / text | Builds a file and opens the system share sheet | no | Needs a load and leaves the app for the system sheet |
| Journal | Load row | Opens the load | yes | SaveLoadUITests finds the saved row |
| Journal | Camera on a load | Opens the camera, or the library when there is no camera | no | Simulator has no camera; the library button is an in-app stand-in during UI tests, but the tour does not open a card |
| Journal | Scanner on a load | Opens the document scanner, or the locked Premium pane | no | UI tests no longer auto-present the system scanner; the tour does not open a card |
| Journal | Swipe delete | Confirms, then deletes the load | no | Destructive; left for the phone checklist |
| Journal | Pull to refresh | Asks Telegram for new loads | no | No bot token in CI |
| Add load | Trip, rate, miles, save | Saves the load onto the journal | yes | SaveLoadUITests |
| Add load | Add pickup, stop, notes | Notes stay above the keyboard | yes | AddLoadNotesUITests |
| Add load | Cancel | Dismisses the sheet without saving | yes | Screen tour |
| Add load | Paste / document import | Fills the form from a file | no | Needs a document |
| Goal | Tab | Opens the weekly goal | yes | Screen tour |
| Goal | Set goal / suggested amounts / save | Stores the weekly target | no | Empty-state wording depends on data; not tapped |
| Goal | Nudges toggle | Turns goal reminders on or off | no | Would ask for notification permission |
| Goal | Premium teaser | Opens the paywall | no | Shown only when Premium is off and the teaser is on screen |
| Profile | Tab | Opens the driver profile | yes | Screen tour |
| Profile | Edit | Opens the editor; cancel leaves it | yes | Screen tour |
| Profile | Save on the editor | Writes the name and truck | no | The tour cancels so it does not change the profile |
| Profile | Premium row | Opens the paywall when Premium is off | yes | Screen tour closes it; BillingUITests buys the yearly plan |
| Profile | Backup row | Opens Settings at the backup block | no | The tour uses the Settings row instead |
| Profile | Settings | Opens Settings | yes | Screen tour |
| Settings | Light theme | Switches Midnight & Gold to light | yes | Screen tour taps Light |
| Settings | System / Dark theme | Switches the theme | no | Not tapped |
| Settings | OLED, motion, sound, vibration | Toggles those preferences | no | Not tapped |
| Settings | Missing-week and maintenance notifications | Toggles reminders | no | Would ask for notification permission |
| Settings | Quiet hours | Toggles the window and the hour sliders | no | Not tapped |
| Settings | Week start, RPM bands, language, units | Changes those settings | no | Not tapped |
| Settings | Widget settings | Opens the widget form and save | no | Not tapped |
| Settings | Telegram connect, test, unpair, BotFather | Token dialog and the bot | no | Needs a real bot token |
| Settings | Premium block | Same paywall as Profile | yes | BillingUITests and the profile row |
| Settings | Paywall Subscribe | Buys the selected plan in the StoreKit test config | yes | BillingUITests |
| Settings | Paywall Restore | Asks StoreKit to restore | no | Not tapped |
| Settings | Paywall Monthly / Yearly | Selects the plan | no | Yearly is already selected; BillingUITests buys that plan |
| Settings | Paywall Back | Closes the paywall | yes | Screen tour |
| Settings | Export backup | Writes a JSON file and shares it | no | System share sheet |
| Settings | Import backup | Opens the file picker | no | System file picker |
| Settings | iCloud sync, photos, journal toggles | Turns iCloud backup on or off | no | Needs an iCloud account |
| Settings | iCloud sync now / delete cloud copy / restore | Syncs or replaces the journal | no | Destructive or needs iCloud |
| Settings | Export CSV | Premium export, then the share sheet | no | System share sheet |
| Settings | Privacy | Opens the privacy screen | yes | Screen tour |
| Settings | About | Opens the about screen | yes | Screen tour |
| Settings | What to improve | Opens the feedback form | yes | Screen tour |
| Settings | Share the app | System share sheet with the store links | no | System share sheet |
| Settings | Delete all data | Confirms, then erases the journal | no | Destructive |
| Paychecks | Add, row, delete | Creates or removes a paycheck | no | Screen opens in the tour; the form is not filled |
| Diesel | Add, row, delete | Creates or removes a fill-up | no | Screen opens; the form is not filled |
| Expenses | Add, row, delete | Creates or removes an expense | no | Screen opens; the form is not filled |
| Taxes | Day, export, send | Builds the tax file | no | Screen opens; export is a share sheet |
| Maintenance | Add reminder, done, history, delete | Stores a service visit | no | Screen opens; camera and delete are not tapped |
| Gallery | Photo row | Opens the viewer | no | Empty without photos |
| Map | Period, state, zoom, add load | Shows RPM by state | no | Screen opens. Without Premium it is the lock. With Premium the map needs the Google key, which CI does not have |
| Onboarding | Continue, skip, Telegram steps | Finishes first launch | no | UI tests skip onboarding on purpose |
| Camera | Shutter, flash, library, save batch | Saves a geotagged photo | no | Simulator has no camera. UI tests get a fixed Dallas location and an in-app library stand-in instead of the system picker |
| Scanner | Scan, library, save | Saves a document scan | no | UI tests do not auto-open the system document camera |
| Load detail | Edit, miles, deadhead, finish, dispute, cancel, delete, restore | Updates that load | no | Needs the saved load from SaveLoadUITests; those chips are not tapped |
| Widget | Goal widget taps | Opens the matching screen | no | Widget is not part of the iPhone UI test |

No control was found that is wired to an empty action. The gaps above are system sheets, destructive confirms, hardware, or a form the tour does not fill.

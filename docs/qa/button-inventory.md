# Button inventory

70 controls. “Covered” means an automated test uses that control and checks the result. Light Midnight & Gold screenshots, including the editors, are the `qa-screens` artifact.

Prices stay $4.99 / month and $49.99 / year. The only trial is the 14-day App Store introductory offer.

| Screen | Control | Expected action | Covered | Status |
| --- | --- | --- | --- | --- |
| Journal | Add load | Opens the add-load sheet | yes | SaveLoadUITests saves; the tour cancels |
| Journal | Records menu | Opens Analytics, Paychecks, Diesel, Expenses, Taxes, Maintenance, Gallery, Map | yes | Screen tour |
| Journal | Search | Shows the search field | yes | Screen tour |
| Journal | Filter All | Shows every load | yes | Screen tour |
| Journal | Filter Today | Filters to today | yes | Screen tour |
| Journal | Filter This week | Filters to this week | yes | Screen tour |
| Journal | Filter On a date | Shows the date picker | yes | Screen tour |
| Journal | Filter Range | Shows from/to dates | yes | Screen tour |
| Journal | Filter menu | Same filters in one menu | yes | Screen tour |
| Journal | Calendar | Month grid; close returns | yes | Screen tour |
| Journal | Calendar, select week | Filters the journal to that week | yes | Screen tour |
| Journal | Month chip | Month picker; close returns | yes | Screen tour |
| Journal | Share | Asks PDF or text, or cancel | yes | Screen tour cancels |
| Journal | Share PDF / text | System share sheet | no | Manual |
| Journal | Pull to refresh | Asks Telegram for new loads | yes | Screen tour swipes down |
| Journal | Load row | Opens the load | yes | SaveLoadUITests and the load-chip test |
| Journal | Camera on a load | Library stand-in when there is no camera | yes | Load-chip test opens it and closes the stand-in |
| Journal | Live camera shutter | Takes a photo with the hardware camera | no | Manual |
| Journal | Scanner on a load | System document camera | no | Manual. UI tests do not auto-present it |
| Journal | Swipe delete | Deletes the load after confirm | yes | Load screen Delete removes QADETAIL |
| Add load | Trip, rate, miles, save | Saves the load onto the journal | yes | SaveLoadUITests and the load-chip test |
| Add load | Add pickup, stop, notes | Notes stay above the keyboard | yes | AddLoadNotesUITests |
| Add load | Cancel | Dismisses the sheet | yes | Screen tour |
| Add load | Document import | System file picker | no | Manual |
| Goal | Tab | Opens the weekly goal | yes | Screen tour and the settings test |
| Goal | Set goal / save | Stores the weekly target | yes | Settings test saves 8000 |
| Goal | Nudges toggle | Turns goal reminders on or off | yes | Settings test |
| Goal | Premium teaser | Opens the paywall | yes | Billing test and the profile row |
| Profile | Tab | Opens the driver profile | yes | Screen tour |
| Profile | Edit | Opens the editor | yes | Settings test |
| Profile | Save | Writes the name | yes | Settings test saves QA DRIVER |
| Profile | Premium row | Opens the paywall when Premium is off | yes | Billing test buys; the tour closes |
| Profile | Backup row | Opens Settings | yes | Settings test |
| Journal | Menu → Settings (last item) | Opens Settings | yes | Screen tour |
| Settings | Light theme | Switches to light | yes | Settings test |
| Settings | System and Dark | Switches the theme | yes | Settings test |
| Settings | Motion, sound, vibration | Toggles those preferences | yes | Settings test. OLED appears only while Dark is on |
| Settings | Notification toggles | Toggles the two reminders | yes | Settings test |
| Settings | Quiet hours | Toggles the quiet window | yes | Settings test |
| Settings | Language, weeks, units, RPM | Changes those settings | yes | Settings test |
| Settings | Widget settings | Toggles a switch and saves | yes | Settings test |
| Settings | Telegram add token | Opens the sheet; cancel leaves it | yes | Settings test |
| Settings | BotFather | Opens a web page | no | Manual |
| Settings | Paywall Subscribe | Buys in the StoreKit test config | yes | BillingUITests |
| Settings | Paywall Restore | Asks StoreKit to restore | yes | BillingUITests, before subscribe |
| Settings | Paywall Monthly / Yearly | Selects the plan | yes | BillingUITests |
| Settings | Paywall Back | Closes the paywall | yes | Screen tour |
| Settings | Export backup | System share sheet | no | Manual |
| Settings | Import backup | System file picker | no | Manual |
| Settings | iCloud toggles | Turns iCloud backup on or off | no | Manual |
| Settings | iCloud sync, delete, restore | Syncs or replaces the journal | no | Manual |
| Settings | Export CSV | System share sheet | no | Manual |
| Settings | Privacy | Opens the privacy screen | yes | Screen tour |
| Settings | About | Opens the about screen | yes | Screen tour |
| Settings | What to improve | Opens the feedback form | yes | Screen tour |
| Settings | Share the app | System share sheet | no | Manual |
| Settings | Delete all data | Confirms, then the journal is empty | yes | ZDeleteAllDataUITests |
| Paychecks | Add, edit, delete, total | 200, then 350, then the row is gone | yes | FinanceFormsUITests |
| Diesel | Add, edit, scope, delete, total | 10×$4, then 20 gallons, then gone | yes | FinanceFormsUITests |
| Expenses | Add, edit, confirm delete, total | 15, then 40, then confirm delete | yes | FinanceFormsUITests |
| Taxes | A calendar day | Per diem count goes to 1, then 0 | yes | FinanceFormsUITests |
| Maintenance | Reminder add and confirm delete | QAOIL appears, then is gone | yes | FinanceFormsUITests |
| Maintenance | Visit add and confirm delete | QASHOP at 80 appears, then is gone | yes | FinanceFormsUITests |
| Gallery | Open the screen | The empty gallery is on screen | yes | Screen tour. A photo needs the live camera |
| Map | Week, month, year | Switches the window after Premium is on | yes | FinanceFormsUITests |
| Onboarding | Continue | Name, then Later, then the journal | yes | Onboarding test |
| Onboarding | Skip | Journal without a name | yes | Onboarding test |
| Load | Miles, deadhead, finish, dispute | Each chip opens and Cancel closes it | yes | Load-chip test |
| Load | Delete | Confirms and the row is gone | yes | Load-chip test |
| Widget on the Home Screen | Tap | Opens the app | no | Manual. The in-app widget form is covered |

70 controls are listed. 58 are covered by a test. The other 12 need a real phone: the system share sheet, the file picker, iCloud, the live camera, the document scanner, and BotFather.

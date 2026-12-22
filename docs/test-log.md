# Test log

Checks from the app handoff. Device checks need Dave's iPhone, a real puck and a real Thingy:53.
Copy timings from Slab Night > Event log, which can be shared as text.

| # | Check | Result | Date and notes |
| --- | --- | --- | --- |
| 1a | `make build` succeeds | Pass | 2026-12-22, Xcode 27.3, simulator build |
| 1b | Signed build under Dave's team | Pass | 2026-12-22, from the command line, installed and launched on an iPhone 15 Pro Max |
| 2 | Write a blank tag; tap starts blocking, tap again stops it | Not run | Start and stop logic passes in unit tests |
| 2b | App closed: hold the phone to a puck, tap the notification, blocking toggles | Not run | Needs the association file live |
| 2d | The Slab Night's own NFC tag pairs without writing, then starts and stops a profile | Not run | Needs firmware that sends the https link, and the NFC antenna fitted |
| 2c | Opening the puck link in Safari changes nothing | Not run | |
| 3 | Same ID on a new tag still works; unknown tag is ignored | Not run | Unknown ID passes in unit tests |
| 4 | Device pairs, minor is saved, settings stick after Apply | Not run | Needs firmware |
| 5 | Calibration saves cutoffs; recalibrating replaces them | Not run | |
| 6 | App force-quit, phone locked: entering the room blocks within 30 s | Not run | |
| 7 | Leaving unblocks within 60 s; so does the end of the hours | Not run | |
| 8 | 8 hours in bed with no on-off flapping | Not run | |
| 9 | Entering outside Night hours does nothing | Not run | State machine passes in unit tests |
| 10a | Bluetooth off during the hours keeps the block and warns | Not run | |
| 10b | Beacon off during the hours keeps the block | Expected to fail | iOS reports it as leaving the range. See Known limits |
| 11 | Revoking Always location or Screen Time shows a warning | Not run | Screen Time warning seen in the simulator |
| 12 | Emergency unblock ends any block and the count drops | Not run | Passes in unit tests |
| 13 | Strict mode stops the app being deleted while blocking | Not run | |
| 14 | Event log shows regions, signals, states, block on and off | Not run | |

## Night walk timings

| Date | Direction | App state | Event | Seconds | Median dBm |
| --- | --- | --- | --- | --- | --- |

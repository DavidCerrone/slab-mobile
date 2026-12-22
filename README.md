# Slab for iPhone

Slab blocks distracting apps in two ways:

- **Slab Tap:** tap an NFC puck to start a blocking profile, and tap the same puck to stop it.
- **Slab Night:** apps are blocked while the phone is in the bedroom during set hours. The room is
  detected with a Slab Night device, a Nordic Thingy:53 that broadcasts an iBeacon.

Slab is a fork of [Foqos](https://github.com/awaseem/foqos) by Ali Waseem, under the MIT license.
Everything stays on the phone: no accounts, servers or analytics.

## Build and run on a Mac

You need Xcode with the iOS platform installed, a paid Apple Developer Program team, and an iPhone in
Developer Mode. Screen Time shields, NFC and beacons don't work in the simulator.

1. Sign in to your team in Xcode > Settings > Accounts.
2. Create `Config/Local.xcconfig` (git ignores it) with your team ID:
   ```
   DEVELOPMENT_TEAM = ABCDE12345
   ```
3. Open `foqos.xcodeproj`, choose the `foqos` scheme and your iPhone, then Run.

If you use another team, also replace `com.davidcerrone.slab` across the project. Bundle IDs and the
App Group are tied to one team.

| Command | What it does |
| --- | --- |
| `make build` | Builds for the simulator, no signing needed |
| `make device` | Builds a signed app for a real iPhone |
| `make test` | Runs the unit tests in the simulator |
| `make lint` | Checks formatting with the `swift-format` that comes with Xcode |

The Family Controls (Development) capability only covers your own devices. TestFlight and the App Store
need Apple's Family Controls Distribution entitlement.

## Set up

**Slab Tap:** create a profile on Home, then open Slab Tap > Set Up a Puck and hold the phone to a blank
NTAG213, 215 or 216. To start or stop, hold the unlocked phone to the puck and tap the notification. You
can also open Slab and press **Tap Puck**. **Pair a Tag That Has an ID** adds a tag without writing to it: the
one inside a Slab Night, or a puck set up on another iPhone.

**Slab Night:** open Slab Night and work down the Setup list. Allow Screen Time and Always location, hold
the device's button for 3 seconds and pair it, calibrate from the bed and the doorway, then choose what
to block and the hours.

## How it works

New code is in `Foqos/Slab/`. Foqos folder, target and type names are unchanged so upstream changes
still merge.

| Path | Contents |
| --- | --- |
| `Slab/Core` | Foundation-only logic: tag IDs, firmware contract, hours, state machine, signal maths |
| `Slab/Night/NightStore.swift` | State, settings and event log in the App Group, behind a file lock |
| `Slab/Night/NightController.swift` | Applies events and makes the shields match. Used by the app and the monitor extension |
| `Slab/Night/NightZoneMonitor.swift` | Beacon region, ranging, room checks and warnings |
| `Slab/Night/SlabConfigClient.swift` | Bluetooth setup and device settings |
| `Slab/Tap`, `Slab/Views` | Pucks and screens |

The interface contract with the device is `docs/spec.md` in the slab-fw repo. `SlabContract.swift` has
to match it.

### Night mode

| From | To | When |
| --- | --- | --- |
| Idle | Armed | Night hours start |
| Armed | Checking | The phone enters the beacon's range, the screen turns on inside it, or the open app sees a strong signal |
| Checking | Blocking | The median signal over 15 s is at or above the enter cutoff |
| Checking | Armed | It isn't |
| Blocking | Armed | iOS reports the phone left the range, or the open app sees the signal under the exit cutoff for 60 s |
| Any | Idle | Night hours end, or an emergency unblock |

- The screen-on check covers being in bed already when the hours start. iOS sends no enter event then.
- Night uses its own `ManagedSettingsStore`, so ending a Slab Tap session can't lift a Night block.
- An emergency unblock keeps Night off until the next night.

### Puck links

Pucks hold `https://davidcerrone.com/tap/<id>`. iOS offers to open Slab from that link because
davidcerrone.com serves `/.well-known/apple-app-site-association`, naming this app as
`<Team ID>.com.davidcerrone.slab`. If the team or bundle ID changes, that file has to change too. The app
only acts on links that iOS read from a physical tag. Older `slab://tap/<id>` tags work with **Tap Puck**.

### Known limits

- **iOS always asks before opening an app from a tag.** The phone has to be unlocked, and you tap the
  notification. No app can skip that step.
- **Unplugging the beacon ends the block.** To iOS, a device that is off looks the same as leaving the
  room. Turning Bluetooth off is detected and keeps the block on.
- One Slab Night device can be paired at a time.
- Night doesn't have a Live Activity, because iOS only lets an app start one while it's open. The Slab
  Night widget shows armed and active instead.
- The Foqos Mac targets are still in the project but aren't maintained. Mac sync is off.

## Testing

`make test` covers the logic. Everything that needs hardware is in [docs/test-log.md](docs/test-log.md).

## License

MIT. See [LICENSE](LICENSE), which keeps the original Foqos copyright notice.

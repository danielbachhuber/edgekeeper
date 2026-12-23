# Edgekeeper

A menu bar app that keeps a Universal Control link between two Macs working. Install it on both Macs and switch it on.

When it's on, Edgekeeper:

- Keeps the Mac from idle-sleeping, like KeepingYouAwake.
- Follows Universal Control's log to see when the link drops and comes back.
- Waits 15 seconds after a drop, since some drops recover by themselves. If the link is still down, it restarts `rapportd` and `sharingd` (the services that find nearby devices) and asks the other Mac's Edgekeeper to do the same. If that doesn't help, it restarts Universal Control. It keeps trying at 45 seconds, 2 minutes, and then every 5 minutes until the link is back.
- Checks in with the other Mac's Edgekeeper every 5 seconds over the local network. If the two copies can reach each other while Universal Control says the other Mac is unavailable, the network is fine and the problem is in Universal Control.

The menu bar icon is a monitor that shows the link's state:

| State | Icon |
|---|---|
| Linked | One monitor, with marks at the top and bottom edges where the two Macs meet |
| Just dropped | Torn into two halves along a jagged red edge |
| Recovering | One red crack across the monitor while Edgekeeper restarts services |
| Off | The whole monitor in dashes |
| Other Mac missing | Linked, but the other Mac's Edgekeeper can't be reached: the right half in dashes |
| Waiting | A plain monitor, until Universal Control connects or drops |

Clicking the icon opens a panel with:

- A **Keep linked** switch that turns Edgekeeper on and off.
- The current status: linked and for how long, or down and what Edgekeeper is doing about it, plus whether the other Mac's Edgekeeper can be reached.
- A timeline of today, red wherever the link was down, built from Universal Control's log when Edgekeeper starts and kept up to date after that. The log only reaches back a few hours, so the start of the day may show as no data.
- **Reconnect Now**, which restarts the discovery services on both Macs. Hold Option to restart Universal Control instead.

Events also go to `~/Library/Logs/Edgekeeper.log`.

To check every icon state, run `build/Edgekeeper.app/Contents/MacOS/Edgekeeper --export-icons /tmp`. It writes `/tmp/icons.png`, with each state on a dark and a light menu bar, and quits.

To check the panel without clicking the menu bar icon, launch with `open build/Edgekeeper.app --args --show-panel-window`. The panel also opens in an ordinary window.

## Install

Edgekeeper needs macOS 13 or later. Download `Edgekeeper-0.1.0.zip` from the [latest release](https://github.com/danielbachhuber/edgekeeper/releases/latest), or build it yourself as described below. Then, on each Mac:

1. Unzip the download and move `Edgekeeper.app` to `/Applications`.
2. Open Edgekeeper. The app isn't notarized, so macOS blocks it the first time. Go to System Settings > Privacy & Security, find the message about Edgekeeper near the bottom, and click **Open Anyway**. You only need to do this once per Mac.
3. Allow **Local Network** access when macOS asks. Without it, the two copies can't find each other.
4. Turn on **Launch at Login** in the Edgekeeper panel.

## Build

Needs Apple's command line tools (`xcode-select --install`). The full Xcode app isn't required.

```
./scripts/build-app.sh
```

This writes `build/Edgekeeper.app`, a universal app for Apple silicon and Intel Macs with an ad-hoc signature. To install your own build, copy it to `/Applications` and follow the install steps from step 2. On the second Mac, you can AirDrop the app over.

## Test

```
./scripts/test.sh
```

The tests cover parsing Universal Control's log, building the day's drop history, the duration text, and which menu bar icon each state gets. The log tests use real lines from macOS 27. If a macOS update changes the wording, add the new lines to `Tests/EdgekeeperTests/LogPatternsTests.swift` and update `LogPatterns.swift` until the tests pass. GitHub Actions runs the tests and the universal build on every push to `main` and every pull request.

## Things to know

- Edgekeeper reads Universal Control's log with `/usr/bin/log`. Apple doesn't document these messages, and they can change in any macOS release. All the patterns are in `Sources/Edgekeeper/LogPatterns.swift`.
- Restarting `rapportd` and `sharingd` pauses AirDrop and Handoff for a few seconds. Restarting Universal Control drops the link to every device for a moment.
- `launchctl kickstart` isn't used because System Integrity Protection blocks it for Apple's launch agents. Edgekeeper uses `killall` instead, and macOS relaunches the services right away.
- Any Mac on the local network running Edgekeeper can ask yours to restart its discovery services. Edgekeeper honors that at most once every 2 minutes.

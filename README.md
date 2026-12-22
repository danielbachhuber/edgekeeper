# Edgekeeper

A menu bar app that keeps a Universal Control link between two Macs working. Install it on both Macs and switch it on.

When it's on, Edgekeeper:

- Keeps the Mac from idle-sleeping, like KeepingYouAwake.
- Follows Universal Control's log to see when the link drops and comes back.
- Waits 15 seconds after a drop, since some drops recover by themselves. If the link is still down, it restarts `rapportd` and `sharingd` (the services that find nearby devices) and asks the other Mac's Edgekeeper to do the same. If that doesn't help, it restarts Universal Control. It keeps trying at 45 seconds, 2 minutes, and then every 5 minutes until the link is back.
- Checks in with the other Mac's Edgekeeper every 5 seconds over the local network. If the two copies can reach each other while Universal Control says the other Mac is unavailable, the network is fine and the problem is in Universal Control.

The menu shows the link state, whether the other Mac's Edgekeeper is reachable, drops today, and recent events. Events also go to `~/Library/Logs/Edgekeeper.log`.

## Build

Needs Apple's command line tools (`xcode-select --install`). The full Xcode app isn't required.

```
./scripts/build-app.sh
```

This writes `build/Edgekeeper.app`, a universal app for Apple silicon and Intel Macs with an ad-hoc signature.

## Install on each Mac

1. Copy `build/Edgekeeper.app` to `/Applications` (on the second Mac, AirDrop it over).
2. The app isn't notarized, so the first time, Control-click it and choose **Open**, then confirm.
3. Allow **Local Network** access when macOS asks. Without it, the two copies can't find each other.
4. Turn on **Launch at Login** in the Edgekeeper menu.

## Things to know

- Edgekeeper reads Universal Control's log with `/usr/bin/log`. Apple doesn't document these messages, and they can change in any macOS release. All the patterns are in `Sources/Edgekeeper/LogPatterns.swift`.
- Restarting `rapportd` and `sharingd` pauses AirDrop and Handoff for a few seconds. Restarting Universal Control drops the link to every device for a moment.
- `launchctl kickstart` isn't used because System Integrity Protection blocks it for Apple's launch agents. Edgekeeper uses `killall` instead, and macOS relaunches the services right away.
- Any Mac on the local network running Edgekeeper can ask yours to restart its discovery services. Edgekeeper honors that at most once every 2 minutes.

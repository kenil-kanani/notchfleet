# Building NotchFleet

How to build, run and test NotchFleet, and how releases are made. Read the [contributing guide](../CONTRIBUTING.md) before you open a pull request.

## Build and run

You need macOS 14 or later and Xcode 27 or later.

```sh
git clone https://github.com/kenil-kanani/notchfleet.git
cd notchfleet
make run
```

`make run` builds `dist/NotchFleet.app` and opens it. Builds from source don't update
themselves; only releases do.

## Sample cards

Debug builds can show made-up cards without T3 Code:

```sh
CONFIGURATION=debug make app
open dist/NotchFleet.app --args --card paged
```

| Samples | What they show |
| --- | --- |
| `single`, `multi`, `paged`, `typed` | Questions with one or more choices, several pages, or your own answer |
| `access`, `unsent`, `unreadable`, `elsewhere` | A sign-in below the thread's access, an answer that wasn't sent, a question that can't be read, and one answered in T3 Code |
| `command`, `files`, `app` | Approvals for a command, a file change and an app's access |
| `secret`, `link`, `waiting`, `guest` | A secret, a machine link, a wait with nothing to read, and a guest message |
| `handled` | An approval finished in T3 Code |
| `finished`, `failed`, `limit` | A finished run you can reply to, a failed one, and one stopped by a usage limit |
| `unsentreply` | A finished run whose reply can't be sent |
| `queue` | An approval, a question, a guest message and a finished run, one after another |
| `fleet` | The fleet view, with agents working, one waiting, one starting and one queued, and two runs ready for review |
| `thread` | A working thread opened from the fleet view, with its steps, a message field and Stop |

Add `--autoplay` to step through a sample by itself.

## Tasks

Run `make help` to see every task, including `make test` and `make lint`. To also run the
tests that talk to a real T3 Code, point them at it. They never approve anything:

```sh
T3CODE_MCP_URL=http://127.0.0.1:3773/mcp make test
```

## Project layout

| Path | What's there |
| --- | --- |
| `Sources/NotchFleetKit` | Logic with no UI: Peek's looks, notch geometry and what needs you |
| `Sources/NotchFleetKit/Connection` | Signing in to T3 Code and talking to its MCP server, events included |
| `Sources/NotchFleetKit/Fleet` | Threads and events, and what they mean for Peek |
| `Sources/NotchFleet` | The app: Peek beside the notch, the cards, onboarding and the window |
| `Sources/NotchFleet/Onboarding` | The window that connects NotchFleet to T3 Code |
| `Sources/NotchFleet/Cards` | The cards that grow out of the notch, for requests and results |
| `Tests/NotchFleetKitTests` | Tests for NotchFleetKit, using Swift Testing |
| `Support` | The app's `Info.plist` and icon |
| `scripts` | Building the app bundle, making releases and drawing the icon |

## Releasing

`make release VERSION=x.y.z` builds, signs, notarizes and publishes a release, then updates
the Homebrew cask. [RELEASING.md](../RELEASING.md) covers the one-time setup.

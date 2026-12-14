# NotchFleet

![NotchFleet: answer your T3 Code agents from the MacBook notch](.github/assets/banner.png)

Answer your T3 Code agents from the MacBook notch, so they never sit waiting on you.

When an agent asks a question, NotchFleet opens in the notch so you can answer it right
there. Approvals and other requests open the exact thread in T3 Code. Finished and failed
runs show up as one quiet card. A small character called Peek lives beside the notch and
lets you know when something needs you.

NotchFleet is unofficial and not affiliated with T3 Tools, Inc. It talks to T3 Code only
through T3 Code's documented MCP connection.

[Website](https://notchfleet.app) · [Download](https://notchfleet.app/download) ·
[Releases](https://github.com/kenil-kanani/notchfleet/releases) · [Changelog](CHANGELOG.md)

If NotchFleet saves you a trip back to T3 Code, ⭐ star this repo. It's how other T3 Code
users find it.

## Install

NotchFleet needs macOS 14 or later and [T3 Code](https://t3.codes). On a Mac without a
notch, Peek hangs from the top center of the screen instead.

**Homebrew**

```sh
brew install --cask kenil-kanani/tap/notchfleet
```

**Download**

Get [NotchFleet.dmg](https://notchfleet.app/download), open it, and drag NotchFleet to
Applications. The app is signed with a Developer ID and notarized by Apple.

The first time it opens, NotchFleet walks you through connecting to T3 Code.

NotchFleet has no menu bar icon. Peek and the cards live in the notch, and everything else
is in NotchFleet's window: open NotchFleet from Applications, Spotlight or Launchpad, even
while it's running. The window shows what's going on, your T3 Code sign-in, Peek's settings
and updates. While it's open, NotchFleet sits in the Dock with its menus in the menu bar, so
**⌘Q** quits it. You can also quit from **General → Quit NotchFleet**.

### Updates

NotchFleet updates itself with [Sparkle](https://sparkle-project.org). After the first
launch it asks whether to check for updates automatically. Checks go to this repo's GitHub
Releases once a day and share only NotchFleet's version. You can change this, or
check right away, under **General → Updates** in NotchFleet's window, or choose
**NotchFleet → Check for Updates…** while the window is open. When a new version is out,
Sparkle opens its update window. Every update is signed, and NotchFleet refuses one that
isn't.

Homebrew installs update the same way, so `brew upgrade` leaves NotchFleet alone.

### Privacy

NotchFleet has no account, no analytics and no server of its own. It talks to T3 Code and,
for updates, to GitHub. Your T3 Code sign-in stays in your Keychain. See the
[privacy policy](https://notchfleet.app/privacy-policy).

## Using NotchFleet

### Connecting to T3 Code

NotchFleet signs in through T3 Code's own approval page, the same way any MCP app does.

1. Open T3 Code. NotchFleet looks for it at `localhost:3773`, or you can enter another
   machine's address.
2. Pick what NotchFleet may do, then click **Continue in browser**.
3. On T3 Code's page, choose the same level and approve. If that browser isn't signed in to
   T3 Code, create a pairing code in T3 Code → Settings → Sharing & access and enter it as
   the sign-in code.

The sign-in lasts 30 days and is kept in your Keychain. You can sign out or sign in again
in the **T3 Code** pane of NotchFleet's window.

### What Peek shows

Once connected, Peek follows your agents live:

- **Working**: open eyes that look around while any main thread runs.
- **Question**: wide lavender eyes when an agent asks you something.
- **Approval**: round amber eyes when an agent waits on an approval, a secret or another
  step in T3 Code.
- **Guest request**: a glance to the side when a guest on a shared thread asks for something.
- **Done**: happy eyes for a few seconds when a run finishes.
- **Failed**: a wince that stays until you've looked, on the failure card or in NotchFleet's
  window.

Subagents are left out. NotchFleet hears about changes through T3 Code's MCP events as
they happen, and reads the thread list every few seconds to stay in step.

To see each of Peek's looks without waiting for an agent, pick one under **Peek → Preview**
in NotchFleet's window, or launch NotchFleet with one:

```sh
open dist/NotchFleet.app --args --preview question
```

A launch with `--preview` doesn't connect to T3 Code, so it never asks for Keychain access.

### Answering questions

When an agent asks a question, a card grows out of the notch with T3 Code's own question
layout: options with descriptions, a field for your own answer, and paging when one request
holds several questions.

- Click an option or press **1**–**9**, then **Submit answer**. While you type your own
  answer, the shortcuts are **⌥1**–**⌥9**.
- **Return** goes to the next question or sends. **Esc** stops typing, then hides the card.
- The card never takes the keyboard when it appears. Typing starts only after you click it.
- **Later** hides the card for 5 minutes. **Show What's Waiting** in NotchFleet's window
  brings it back.
- An answer counts as sent only when T3 Code takes it. If it can't be sent, the card keeps
  your answer and offers **Retry**.
- If you answer in T3 Code or on your phone first, the card closes by itself.

T3 Code takes answers only from apps signed in at the thread's access level or higher. When
NotchFleet's sign-in is below it, the card says so and opens the thread in T3 Code instead.

### Approvals and other requests

Approvals, secrets, machine links and guest messages are finished in T3 Code. Their cards
show what's waiting, and **Open in T3 Code** takes you to the thread.

- An approval card shows the command the agent wants to run, or the kind of change it wants
  to make and why.
- A request for a secret or a machine link names what's asked for. Secrets and pairing codes
  are never typed into NotchFleet.
- A guest message card says who sent it. T3 Code doesn't share the message outside the app,
  so you read it and send or dismiss it there.
- If you finish a request in T3 Code first, the card says so and folds away.

When several things wait, the cards come one at a time in the order they arrived.

### Finished and failed runs

When a main thread's run ends by itself, a short card says so once nothing else needs you.

- A finished run shows the agent's last message and how long it ran. It leaves after 4
  seconds, and clicking it opens the thread.
- A failed run says why it stopped, like a provider error or a usage limit, with **Open in
  T3 Code**. It stays 8 seconds, and Peek keeps wincing until you've looked.
- Pointing at a result keeps it on screen. **Esc** dismisses it.
- Runs you stop yourself, and subagents, don't get a card.

## Build from source

You need macOS 14 or later and Xcode 27 or later.

```sh
git clone https://github.com/kenil-kanani/notchfleet.git
cd notchfleet
make run
```

`make run` builds `dist/NotchFleet.app` and opens it. Builds from source don't update
themselves; only releases do.

### Sample cards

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
| `finished`, `failed`, `limit` | A finished run, a failed one, and one stopped by a usage limit |
| `queue` | An approval, a question, a guest message and a finished run, one after another |

Add `--autoplay` to step through a sample by itself.

### Tasks

Run `make help` to see every task, including `make test` and `make lint`. To also run the
tests that talk to a real T3 Code, point them at it. They never approve anything:

```sh
T3CODE_MCP_URL=http://127.0.0.1:3773/mcp make test
```

### Project layout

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

### Releasing

`make release VERSION=x.y.z` builds, signs, notarizes and publishes a release, then updates
the Homebrew cask. [RELEASING.md](RELEASING.md) covers the one-time setup.

## Contributing

Contributions are welcome. Read the [contributing guide](CONTRIBUTING.md) first, and
follow the [Code of Conduct](CODE_OF_CONDUCT.md). To report a security problem, see the
[security policy](SECURITY.md).

## License

[MIT](LICENSE)

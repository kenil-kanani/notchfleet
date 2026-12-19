<div align="center">

<img src=".github/assets/banner.png" alt="NotchFleet: answer your T3 Code agents from the MacBook notch" width="100%" />

**When a T3 Code agent needs you, it shows up in the notch. Answer it there and keep working.**

<p>
  <a href="https://notchfleet.app/download"><img src="https://img.shields.io/badge/Download%20for%20macOS-000000?style=for-the-badge&logo=apple&logoColor=white" alt="Download for macOS" /></a>
  <a href="#1-install"><img src="https://img.shields.io/badge/brew%20install-FBB040?style=for-the-badge&logo=homebrew&logoColor=black" alt="Install with Homebrew" /></a>
  <a href="https://notchfleet.app"><img src="https://img.shields.io/badge/notchfleet.app-1E90FF?style=for-the-badge&logo=safari&logoColor=white" alt="Website" /></a>
  <a href="https://github.com/kenil-kanani/notchfleet/releases/latest"><img src="https://img.shields.io/github/v/release/kenil-kanani/notchfleet?style=for-the-badge&label=release&color=000000" alt="Latest release" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/MIT%20License-3DA639?style=for-the-badge" alt="MIT License" /></a>
</p>

<sub>Unofficial. Not affiliated with T3 Tools, Inc.</sub>

</div>

Agents in T3 Code stop and wait when they have a question, and you only find out when you switch back. With NotchFleet, the question grows out of the notch in T3 Code's own layout, and you answer it right there. Approvals and other requests open the exact thread in T3 Code. Finished and failed runs show up as one quiet card.

Peek, a pair of eyes beside the notch, shows how your agents are doing at a glance: busy, waiting on you, done, or stuck. NotchFleet talks to T3 Code only through its documented MCP connection, signs in on T3 Code's own approval page, and has no account, no analytics and no server of its own.

## Demo

<img src=".github/assets/demo.gif" alt="An approval card opens from the notch and is put off with Later, a question is answered and sent, a guest message waits, and a finished run counts down and folds back into the notch." width="100%" />

<sub>Recorded from the live demo on [notchfleet.app](https://notchfleet.app), which is built from the app's own shapes, springs and sample threads.</sub>

## Quick Start

NotchFleet runs on macOS 14 or later and works with [T3 Code](https://t3.codes). On a Mac without a notch, Peek hangs from the top center of the screen.

### 1. Install

Pick whichever fits your flow.

**1.1 Download the app**

<a href="https://notchfleet.app/download"><img src="https://img.shields.io/badge/⬇%20Download-NotchFleet.dmg-000000?style=for-the-badge&logo=apple&logoColor=white" alt="Download NotchFleet.dmg" /></a>

Open the disk image and drag NotchFleet to Applications. It runs on Apple silicon and Intel, is signed with a Developer ID, and is notarized by Apple.

**1.2 Install with Homebrew**

```sh
brew install --cask kenil-kanani/tap/notchfleet
```

**1.3 Let your agent set it up**

Paste this into a T3 Code thread:

```
Install NotchFleet for me: https://github.com/kenil-kanani/notchfleet

Run `brew install --cask kenil-kanani/tap/notchfleet`, then open NotchFleet.
If Homebrew isn't installed, download https://notchfleet.app/download instead
and copy NotchFleet from the disk image to /Applications.
```

However you install it, NotchFleet keeps itself up to date. It checks GitHub once a day, which you can turn off, every update is signed, and it refuses one that isn't.

### 2. Connect to T3 Code

The first time it opens, NotchFleet walks you through signing in, the same way any MCP app does:

1. Open T3 Code. NotchFleet finds it at `localhost:3773`, or you can enter another machine's address.
2. Pick what NotchFleet may do, then click **Continue in browser**.
3. On T3 Code's page, choose the same level and approve.

### 3. Try your first question

Paste this into any T3 Code thread:

```
Before you go on, ask me to pick one of three names for this project.
```

A card grows out of the notch. Click the name you like and **Submit answer**, and the agent carries on while you stay where you were.

## Highlights

| Feature | What it does |
|---|---|
| **Answer without switching windows** | Questions open in the notch with T3 Code's own layout: options with descriptions, a field for your own answer, and pages when one request holds several questions. Pick with **1**–**9**, send with **Return**. The card never takes the keyboard until you click it, and **Later** hides it for 5 minutes. |
| **Every agent at a glance** | Point at Peek, or click it, and the notch opens into the fleet view: what needs you, what's working, and what's ready for review, with each thread's project, model and run time. |
| **Look inside a run** | Click a thread to open it in the notch: the agent's latest message, its latest commands and file changes with their output and diffs, and the files it changed. Send it a message, or stop the run, without switching to T3 Code. |
| **Peek shows how your agents are doing** | Open eyes that look around while agents work, wide eyes for a question, round amber eyes for an approval, a glance for a guest, happy eyes when a run finishes, and a wince that stays until you've looked at a failure. |
| **Requests go straight to the right thread** | Approvals, secrets, machine links and guest messages show what's waiting, and **Open in T3 Code** jumps to the exact thread. Secrets and pairing codes are never typed into NotchFleet. |
| **Finished and failed runs, quietly** | A finished run shows the agent's last message and how long it ran, then folds away. Reply right on the card to give the agent its next step. A failed run says why it stopped, and Peek keeps wincing until you've looked. |
| **Built on T3 Code's documented MCP** | NotchFleet signs in on T3 Code's approval page at the access level you choose, hears about changes as they happen, and never reads T3 Code's private files. |
| **Private by design** | No account, no analytics and no server of its own. Your sign-in stays in the macOS Keychain, and update checks share only NotchFleet's version. |

## What happens where

NotchFleet answers what T3 Code lets outside apps answer, and hands everything else to T3 Code.

| When an agent… | In the notch | In T3 Code |
|---|:---:|:---:|
| Asks a question | ✓ Answer it | ✓ |
| Wants approval for a command or a change | Shows what and why | ✓ Approve |
| Needs a secret or a machine link | Shows what's asked for | ✓ Enter it |
| Gets a message from a guest | Shows who sent it | ✓ Send or dismiss it |
| Finishes or fails a run | ✓ One quiet card, then Ready for review | ✓ |
| Finishes and you have a next step | ✓ Reply from the card | ✓ |
| Is working and you want to see how | ✓ Its latest steps, output and diffs | ✓ |
| Is working and you have a next step | ✓ A message for when the turn ends | ✓ |
| Is going the wrong way | ✓ Stop it | ✓ |

## Docs

- [Using NotchFleet](docs/usage.md): connecting, Peek's looks, the fleet view, answering questions, requests, results, updates and privacy
- [Building NotchFleet](docs/development.md): building from source, sample cards, tests, project layout and releases
- [Changelog](CHANGELOG.md) and [privacy policy](https://notchfleet.app/privacy-policy)

## Contributing

Contributions are welcome. Read the [contributing guide](CONTRIBUTING.md) and follow the [Code of Conduct](CODE_OF_CONDUCT.md). [Report a problem](https://github.com/kenil-kanani/notchfleet/issues/new/choose) in the issues, and send security problems through the [security policy](SECURITY.md) instead.

If NotchFleet saves you a trip back to T3 Code, ⭐ star this repo. It's how other T3 Code users find it.

## License

[MIT](LICENSE). NotchFleet is unofficial and not affiliated with T3 Tools, Inc. T3 Code is a product of T3 Tools, Inc.

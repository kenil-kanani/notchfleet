# Changelog

Every release's notes. The section for a version is also what the GitHub release and the
in-app update window show.

## 0.4.0 - 2026-12-19

### Added

- **A thread up close.** Click a thread in the fleet view to open it in the notch: the
  agent's latest message, its latest commands and file changes with their output and diffs,
  and the files the run changed. It follows a working thread every few seconds.
- **Message any thread.** The thread view has a field for your next message. On a run
  that's under way, the message waits for the turn to end instead of steering it.
- **Stop a run** from the thread view. Click **Stop** twice: the first click asks.
- **Ready for review.** Runs that ended while you were away stay in the fleet view until you
  open them, clear them, or their thread starts another run.

### Changed

- The fleet view groups threads under **Needs you**, **Working** and **Ready for review**,
  and its top line says only what matters most, like **1 needs you**.
- Clicking a thread that needs you brings its card back, even one put off with **Later**.
  Clicking any other thread opens it up close. **Open in T3 Code** shows when you point at a
  row.

### Fixed

- The sign-in screen said NotchFleet never messages agents, which stopped being true when
  replies came in 0.3.0. It now says what NotchFleet does: it sends your answers and
  messages, stops a run when you click **Stop**, never starts new threads and can't approve
  anything.

## 0.3.0 - 2026-12-19

### Added

- **The fleet view.** Point at Peek, or click it, and the notch opens into a list of every
  thread that's working or waiting on you, with its project, model and how long its run has
  gone. Threads that need you come first. Click one to open it in T3 Code.
- Peek looks back at you when you point at it.
- **Reply from the Done card.** A finished run's card has a **Reply to …** field. Type the
  agent's next step and press **Return** to send it as a new turn, without switching to T3
  Code. The card stays while you reply.

## 0.2.2 - 2026-12-15

### Fixed

- NotchFleet no longer keeps a CPU core busy whenever the notch has no card to show, which
  is most of the time. macOS listed it under **Using Significant Energy**. It now uses about
  none while it waits.

## 0.2.1 - 2026-12-14

### Changed

- New installs check for updates automatically from the first launch, instead of asking on
  the second. Checks still go only to GitHub, once a day, and share only the app's version.
  Turn them off under **General → Updates**. If you already answered, your choice stays.

### Added

- **⌘Q** and the Dock's **Quit** ask first, since quitting stops Peek and the notch cards
  too. **Close Window** keeps them running. Turn the question off with **Don't ask again**
  or under **General → Ask before quitting**. Logging out, updates and Homebrew never ask.

## 0.2.0 - 2026-12-14

### Changed

- NotchFleet has no menu bar icon anymore. Open NotchFleet from Applications, Spotlight or
  Launchpad, even while it runs, for its window: what's going on, your T3 Code sign-in,
  Peek's settings, updates and About. It's laid out like T3 Code's settings.
- While the window is open, NotchFleet sits in the Dock with its own menus, so **⌘,**,
  **⌘W** and **⌘Q** work, and ⌘V pastes in the onboarding window.
- Sparkle opens its own window when an update is out. The window's General pane offers it
  too.
- Peek's preview moved from the menu bar menu to the Peek pane.

### Added

- After you've answered 5 questions from the notch, or a week after you started, the
  General pane asks once for a star on GitHub. **Not Now** puts it away for good, and it
  never shows in the notch. About and the Help menu link to the repo too.

## 0.1.0 - 2026-12-14

The first release.

### Added

- Peek, a pair of eyes beside the notch that shows how your T3 Code agents are doing, even
  with every card closed.
- Answer agent questions from the notch, with T3 Code's own question layout, number-key
  shortcuts, your own answers and several pages per request. **Later** hides a card for
  5 minutes.
- Cards for approvals, secrets, machine links and guest messages. **Open in T3 Code** takes
  you straight to the thread.
- A short card when a run finishes or fails, with the agent's last message or what went
  wrong.
- Sign-in through T3 Code's own approval page, kept in your Keychain for 30 days.
- Settings for Peek, the T3 Code connection and updates.
- Updates through Sparkle. NotchFleet asks before it checks GitHub for new versions.

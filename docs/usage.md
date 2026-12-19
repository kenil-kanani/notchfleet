# Using NotchFleet

How NotchFleet connects to T3 Code, what Peek shows, and how each card works. For installing, see the [README](../README.md#quick-start).

## NotchFleet's window

NotchFleet has no menu bar icon. Peek and the cards live in the notch, and everything else
is in NotchFleet's window: open NotchFleet from Applications, Spotlight or Launchpad, even
while it's running. The window shows what's going on, your T3 Code sign-in, Peek's settings
and updates. While it's open, NotchFleet sits in the Dock with its menus in the menu bar.

Closing the window, with **⌘W** or its close button, keeps Peek and the cards running.
Quitting stops them until you open NotchFleet again, so **⌘Q** and the Dock's **Quit** ask
first. **Close Window** keeps NotchFleet running. **Don't ask again**, or **General → Ask
before quitting**, turns the question off. **General → Quit NotchFleet** quits right away.

## Connecting to T3 Code

NotchFleet signs in through T3 Code's own approval page, the same way any MCP app does.

1. Open T3 Code. NotchFleet looks for it at `localhost:3773`, or you can enter another
   machine's address.
2. Pick what NotchFleet may do, then click **Continue in browser**.
3. On T3 Code's page, choose the same level and approve. If that browser isn't signed in to
   T3 Code, create a pairing code in T3 Code → Settings → Sharing & access and enter it as
   the sign-in code.

The sign-in lasts 30 days and is kept in your Keychain. You can sign out or sign in again
in the **T3 Code** pane of NotchFleet's window.

## What Peek shows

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

## The fleet view

Point at Peek for a moment, or click it, and the notch opens into the fleet view: every main
thread that's working or waiting on you, across all your projects.

- Threads that need you come first, in the order they asked, then the ones working, then
  the ones starting or queued.
- Each row shows what the thread is doing, its title, project and model, and how long its
  run has gone.
- Click a row to open the thread in T3 Code.
- The view stays while the pointer is on Peek or the card, and folds away a moment after it
  leaves. **Esc** or another click on Peek folds it too.
- A question or approval takes the notch over, as always. Finished runs wait until the view
  folds away.
- Pointing at Peek makes it look back at you.

Subagents are left out, as everywhere else in NotchFleet. Peek only takes the pointer while
it shows, so the menu bar under it works as before when it's hidden.

## Answering questions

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

## Approvals and other requests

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

## Finished and failed runs

When a main thread's run ends by itself, a short card says so once nothing else needs you.

- A finished run shows the agent's last message and how long it ran. It leaves after 4
  seconds, and clicking it opens the thread.
- To give the agent its next step, click **Reply to …** on a finished run's card and type.
  **Return** sends it as the thread's next turn, the same as sending it in T3 Code, and
  **Shift-Return** adds a line. While you're replying, the card stays and anything new
  waits behind it. **Esc** stops typing, and again dismisses the card. If the message
  can't be sent, the card keeps it and offers **Retry**.
- The reply field shows only when NotchFleet's sign-in can message the thread: Full access,
  or Partial access on a Supervised thread.
- A failed run says why it stopped, like a provider error or a usage limit, with **Open in
  T3 Code**. It stays 8 seconds, and Peek keeps wincing until you've looked.
- Pointing at a result keeps it on screen. **Esc** dismisses it.
- Runs you stop yourself, and subagents, don't get a card.

## Updates

NotchFleet updates itself with [Sparkle](https://sparkle-project.org). It checks this
repo's GitHub Releases once a day, starting on the first launch, and shares only
NotchFleet's version. You can turn checks off, turn on automatic installs, or check right
away under **General → Updates** in NotchFleet's window, or choose
**NotchFleet → Check for Updates…** while the window is open. When a new version is out,
Sparkle opens its update window. Every update is signed, and NotchFleet refuses one that
isn't.

Homebrew installs update the same way, so `brew upgrade` leaves NotchFleet alone.

## Privacy

NotchFleet has no account, no analytics and no server of its own. It talks to T3 Code and,
for updates, to GitHub. Your T3 Code sign-in stays in your Keychain. See the
[privacy policy](https://notchfleet.app/privacy-policy).

# Contributing to NotchFleet

Thanks for helping. NotchFleet is a small macOS app with a narrow job: tell you when a
T3 Code agent needs you, let you answer questions from the notch, and tell you when runs
finish or fail. Contributions that keep it small, fast and reliable are the most welcome.

## Ground rules

- **Documented APIs only.** NotchFleet talks to T3 Code through its documented MCP
  connection (`/mcp`). Don't read T3 Code's database, local storage or other private files,
  and don't use its internal protocol.
- **Nothing under the camera.** The notch is a camera housing with no pixels. Content goes
  beside it or below it.
- **Feels like T3 Code.** The UI follows T3 Code's own look (colors, type, spacing and
  status colors). New UI should match the existing screens.
- **Unofficial.** Don't use T3 Code's logo or name as our branding. "Works with T3 Code" is
  fine.
- **Be kind.** Everyone here follows the [Code of Conduct](CODE_OF_CONDUCT.md).

## Before you start

- For a bug, open an issue with the bug report form first, unless the fix is tiny.
- For a feature, open an issue to talk about it before writing code. NotchFleet says no to
  most features on purpose, so it's worth checking first.
- Security problems go through the [security policy](SECURITY.md), never a public issue.

## Making a change

1. Fork the repo and create a branch from `main`, named for the change, like
   `fix/question-card-focus` or `feat/guest-requests`.
2. Make the change, with tests for any logic you add or change. [Building
   NotchFleet](docs/development.md) shows how to build and run the app.
3. Run `make test` and `make lint` before you push. `make format` fixes most lint problems.
4. Commit using [Conventional Commits](https://www.conventionalcommits.org/):
   `feat:`, `fix:`, `docs:`, `refactor:`, `test:`, `chore:` or `ci:`, with a short summary
   in the imperative ("add", not "added").
5. Open a pull request and fill in the template. Keep each pull request to one change.

All changes reach `main` through pull requests that pass CI. Pull requests are squash
merged, so the pull request title becomes the commit title on `main`.

## Code style

- Swift 6 with strict concurrency. Keep UI code on the main actor and logic in
  `NotchFleetKit`, where it can be tested without a window.
- Format with `make format`, which runs `swift format` with the repo's configuration.
- If Xcode is installed but `xcode-select` points at the Command Line Tools, the Makefile
  finds the macro plugins Swift Testing and SwiftUI need, so `make build` and `make test`
  still work.
- Prefer small types with clear names over comments that explain clever code.
- Write user-facing text in plain, short sentences.

## License

By contributing, you agree that your contributions are licensed under the
[MIT License](LICENSE).

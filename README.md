# NotchFleet

Answer your T3 Code agents from the MacBook notch, so they never sit waiting on you.

When an agent asks a question, NotchFleet opens in the notch so you can answer it right
there. Approvals and other requests open the exact thread in T3 Code. Finished and failed
runs show up as one quiet card. A small character called Peek lives beside the notch and
lets you know when something needs you.

> [!NOTE]
> NotchFleet is in early development and not ready to install yet.

NotchFleet is unofficial and not affiliated with T3 Tools, Inc. It talks to T3 Code only
through T3 Code's documented MCP connection.

## Build from source

You need macOS 14 or later and Xcode 27 or later.

```sh
git clone https://github.com/kenil-kanani/notchfleet.git
cd notchfleet
make run
```

`make run` builds `dist/NotchFleet.app` and opens it. NotchFleet doesn't connect to T3 Code
yet, so to see Peek, choose a status from **Preview Peek** in its menu bar menu, or launch
it with one:

```sh
open dist/NotchFleet.app --args --preview question
```

Run `make help` to see every task, including `make test` and `make lint`.

### Project layout

| Path | What's there |
| --- | --- |
| `Sources/NotchFleetKit` | Logic with no UI: Peek's looks, notch geometry and what needs you |
| `Sources/NotchFleet` | The menu bar app: status item, Peek beside the notch and Settings |
| `Tests/NotchFleetKitTests` | Tests for NotchFleetKit, using Swift Testing |
| `Support` | The app's `Info.plist` and icon |
| `scripts` | Building the app bundle and drawing the icon |

## Contributing

Contributions are welcome. Read the [contributing guide](CONTRIBUTING.md) first, and
follow the [Code of Conduct](CODE_OF_CONDUCT.md). To report a security problem, see the
[security policy](SECURITY.md).

## License

[MIT](LICENSE)

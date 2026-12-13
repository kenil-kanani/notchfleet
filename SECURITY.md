# Security policy

NotchFleet holds a sign-in for each T3 Code machine it connects to, so security reports
are taken seriously.

## Supported versions

Only the latest release gets security fixes.

## Reporting a vulnerability

Please don't open a public issue. Use GitHub's private vulnerability reporting instead
(it's turned on when the repository goes public):

1. Go to the repository's **Security** tab.
2. Choose **Report a vulnerability**.
3. Describe the problem, how to reproduce it and what an attacker could do.

You'll get a reply within 3 days. Once a fix is ready, it ships in a release, and you'll be
credited in the advisory unless you'd rather not be.

## In scope

- How NotchFleet stores and uses T3 Code sign-ins (they belong in the macOS Keychain only).
- The MCP connection to T3 Code, including pairing and sign-in.
- Answers or actions sent to the wrong thread or machine.
- Deep links and anything that opens other apps.
- Release builds, signing and updates.

## Out of scope

- Problems in T3 Code itself. Report those to the T3 Code project.
- Attacks that need someone who already controls your Mac.

# omarchy-ubercal

Your [ubercal](https://ubercal.fluxkit.dev) calendar in the [Omarchy](https://omarchy.org) bar: every Google calendar and `.ics` link ubercal merges, with nothing to set up on the computer but one sign-in.

- **Bar:** the clock and the next event today (`10:04 · 11:15 GYM`), or `Now · …` while one is running. It replaces `omarchy.clock`; set its `format` in `shell.json` (default `HH:mm`).
- **Click:** the agenda of the next seven days; opening it asks ubercal to read the calendars again.
- **Add an event** from the field at the top of the agenda: `domani 15:00 Call con Andy 1h`, `gio 9:30-11 Review`, `12/12 Compleanno Marco` (all day), `lunedì alle 10 standup 30m`, `lunedì mattina 9 dentista`, `venerdì sera alle 21 cena 2h`. A preview shows how it is read; Enter adds it to the Google calendar of the account that lets ubercal add events.
- **Calendar:** a large month, week and day view (the *Calendario* link in the agenda, or `omarchy-shell ubercal-calendar toggle` on a key). ← → move, T today, M month, S week, G day, R refresh, Esc closes; a day in the month opens it.
- **Right click:** refresh.
- **Notification** ten minutes before each timed event.

## Install

```sh
git clone https://github.com/turinglabsorg/omarchy-ubercal.git
cd omarchy-ubercal && ./install.sh
```

The browser opens on ubercal: sign in with Google and press **Allow**. Requires Node.js 18+.

## How it works

`bin/ubercal-bar` is a dependency-free Node script that connects to ubercal's MCP server (`/mcp`) as an OAuth 2.1 public client: dynamic registration, PKCE S256, a loopback redirect on `127.0.0.1:47823` that listens only during sign-in, and rotating refresh tokens (refreshed under a lock, since reusing one ends the grant). It calls `list_events`, `sync_now` and `create_event` and prints JSON.

The plugin (`sebnotseb.ubercal`) runs the helper every five minutes, ubercal's own pace, and keeps the last copy for when you are offline.

```sh
ubercal-bar login     # sign in
ubercal-bar events    # upcoming events as JSON
ubercal-bar sync      # read the calendars again, then events
ubercal-bar range 2026-12-01 2027-01-12    # events between two dates (at most 62 days)
ubercal-bar parse "domani 15:00 Call 1h"   # how a quick-add line is read
ubercal-bar add "domani 15:00 Call 1h"     # add it
ubercal-bar logout    # forget the tokens on this computer
```

Tokens live in `~/.config/ubercal-bar/auth.json` (mode 0600). The grant is ubercal's `calendar` scope, which also allows adding events through accounts that permit it: revoke it from ubercal if the computer is lost. `UBERCAL_URL` points the helper at another ubercal.

## License

MIT

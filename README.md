# tiespace

A human-driven **TUI client for the [Cyberspace](https://api.cyberspace.online) API**, written in Free Pascal (FPC 3.2.2).

Cyberspace is a small human social network. Its API Terms explicitly permit a
"personal client (TUI, mobile, desktop) that a real user drives" and forbid
bots, scraping, and AI-driven agents. tiespace is built to fit the first
description: **you** trigger every post, reply, and message; there is no
automation, no background scraping, and real-time updates come from the
server's push stream rather than polling loops. A client-side rate limiter
mirrors the API's documented write limits, and the server independently
rate-limits reads (anti-scraping) — ceilings a hand-driven client never
comes near.

## Screenshots

![The feed](screenshots/tiespace-feed.png)

*The feed — the paginated post list you land on after login.*

![cIRC room list](screenshots/tiespace-chat1.png)

*cIRC — the room list, with per-room online counts and last activity.*

![A live cIRC room](screenshots/tiespace-chat2.png)

*cIRC — a live room: streamed messages, the online-users panel, `🖼` image
markers, and select mode (`Tab`) for acting on a message.*

## Status

A working, human-driven client, current with the **Cyberspace API v1.0.0**.
The v0.9.8 baseline is confirmed against a live account; the v1.0.0 surfaces
(2FA, image upload, feed filters, block/mute, wiki, REST tarot, new settings)
are implemented to the documented spec but not all exercised live — see
[TODO.md](TODO.md) for which parts.

**Auth** — in-TUI login (`Q` logs out to it; OPTIONAL reads the password from `~/.cs-pw`,
remembers the email), session restore, token refresh, `0600` credential file. An
account with two-factor enabled is prompted for its 6-digit TOTP code on login
(API 1.0.0); an unverified email surfaces a `Ctrl+R` resend-verification hint.

**Read / write (social)** — press `?` in the feed for the full keybinding list
- feed (paginated `GET /v1/posts`); `c` new entry, `d` delete your own; `F`
  cycles the curated feed (API 1.0.0): All → Following → Friends → Interests →
  Discussions, shown in the header
- thread view: **selectable** entry + replies with **rendered markdown** in
  bodies (bold, italic, `code`, headings, `-`/`1.` lists, `>` quotes, links,
  `---` rules); `Space`/`PgDn` scroll a long post (`j`/`k` move between the entry
  and replies, `g`/`G` jump to top/bottom); links show their destination inline
  (`text → https://…`); an
  edited entry or reply is marked `· edited`; `c`
  reply (to the entry or to a specific reply, nested); `e` edit your own entry or
  reply's body (see note below); `d` delete your own entry
  or reply; `b` bookmark the post; `f` report (flag) an entry/reply; `p` author
  profile; `i` view post images / image attachments (shells out to `chafa`); `w`
  watch/unwatch the thread (a 👁 marks a watched thread). Audio/jukebox
  attachments show as a numbered text line; `o` plays the first (or `1`–`9` picks
  a track when a post has several) in the **background** (runs `yt-dlp | mpv` via
  `setsid` — yt-dlp fetches, mpv plays, because a direct mpv fetch of a YouTube
  stream now gets a 403) while you keep browsing — the feed header shows what's playing, and
  `o` there stops it. On a post with no audio, `o` **opens** the selected item's
  first link in your browser (`xdg-open`)
- events: a thread whose entry carries an event shows its title, start and end
  (as the author wrote it and in your own time zone), place, link and attendee
  count; `a` attends or leaves. Creating or editing events isn't supported here
- jukebox (`J`): entries with audio, newest first; `f` narrows to a genre, `o`
  plays or stops the selected track, Enter opens its thread. NSFW and
  content-warning entries stay masked until revealed in the thread
- wiki (`w`, API 1.0.0): the site wiki, read-only here (editing is on the
  website); a page list, Enter opens a page rendered as markdown, `v` shows its
  revision history (author + age; Enter reads a past revision)
- tarot (`T`, API 1.0.0 REST — separate from the `/tarot` cIRC chat command): a
  list of your past three-card (past/present/future) readings; `c` draws a new
  one with an optional question, Enter reads a reading's card names, reversed
  state, fortune, keywords and meaning, `i` views any card art, `d` deletes
- compose: multi-line UTF-8 editor (new entries can add an optional title and up
  to 3 topics, and — for feed entries, not guild threads — an optional
  **content warning**, an NSFW flag, a **disable-replies** choice (fixed once
  published), and a **visibility** choice: public (visible without login),
  private, or your account default), `Ctrl+G` review + confirm (the review shows
  the chosen visibility and any content-warning banner), rate-limited; all text
  inputs accept terminal paste (bracketed paste). Before review, "Attach an
  image?" (API 1.0.0, supporters only) optionally uploads a local
  jpg/png/webp/gif (max 2MB) and appends it to the body as markdown — entries,
  replies, guild threads and notes all offer it. The thread header marks an entry
  `· public`/`· private`, `· replies off` when replies are disabled, so you can see
  it before sharing; the thread view blocks a reply on a replies-disabled entry
  rather than letting the server reject it
- notifications (`n`): list, unread badge, mark-read / mark-all, open the thread
- profile view (`p`): bio, stats, links, the user's guilds (their member guild
  plus any apprenticeships), and their entries; `f` follow/unfollow, `P` poke (a
  nudge notification; 1/hour); `x` block/unblock (API 1.0.0, confirmed — it drops
  any follow both ways and blocks C-Mail/poking), `m` mute/unmute (client-side
  only: hides their entries and notifications without touching the follow
  relationship). On **your own** profile, `e` opens a profile
  editor — display name, bio (multi-line), website URL + name, location name, and
  the **map coordinates** that place you on the Cyberspace globe (also reachable
  from **Settings → Edit profile**). Fields pre-fill
  with their current value (Esc leaves one unchanged, clearing it removes it);
  coordinates are entered fresh since the API doesn't return them; a profile
  picture (API 1.0.0, supporters only) can also be set from a local file.
  Changes are reviewed before a single `PATCH /v1/users/me` (rate-limited
  2/min, 15/day)
- search (`/`): users, entries and replies — opens a hit's thread or profile
- topics (`t`): browse topics, read the entries filed under one
- bookmarks: `b` bookmark an entry, `B` open the list (rows resolve to the
  post's `@author · title`; open / remove)
- guilds (`g`): browse the guild directory, open a guild's forum; `c` start a
  thread, `m` list members, `J`/`L` join / leave. You're a **member** of one
  guild (its icon is your profile badge) plus up to five **apprenticeships**;
  `P` promotes an apprenticeship to your member guild
- notes (`N`): private, revisioned notes — `c` new, `e` edit (saves a new
  revision), `v` browse revision history, `d` delete
- watched threads (`W`): the threads you watch for replies; Enter opens one,
  `x` unwatches (watch/unwatch from inside a thread with `w`)
- settings (`S`): toggle account preferences — NSFW filter, auto-watch on
  reply, per-type notifications, feed/display switches; `Space` toggles, `s`
  saves all changes in one request. The top rows are local (client-only) prefs:
  a colour **Theme** (`Space` cycles default / green / amber / magenta / mono;
  applied live) and **Keybindings**, an editor that remaps the feed's launcher
  keys — `Enter` on an action, then press the new key (swaps on collision,
  navigation keys are reserved). Both are saved to `~/.config/tiespace/`.
  API 1.0.0 added 12 more server-side boolean toggles here: show guild threads
  in the main feed, render images in colour, colour cIRC usernames, hide chat
  images, show chat join/leave messages, show chat user icons, show profile
  pictures, show Tab-key shortcut hints, reduce motion, disable world visual
  effects, play a notification sound, and boot-loader mode. (A few more 1.0.0
  settings — `imagePixelSize`, `timeDisplayFormat`, keyboard presets, topic
  mute/follow lists, menu layout — aren't simple on/off switches, so they're
  left for a future theming/keybindings pass, same as `iconTheme` already was.)
- NSFW filtering: with **Filter NSFW** on (Settings), NSFW posts read as
  `[NSFW hidden]` in every list, and an NSFW thread's title/body/images stay
  hidden until you reveal them (`x`, per thread)
- content warnings: an entry its author tagged with a content warning shows
  `CW: <warning>` in lists, search and the thread header, with its title, body
  and attachments kept hidden until you reveal them (`x`, per thread). Unlike
  NSFW this is the author's own warning, so it always gates regardless of the
  NSFW-filter setting

> **Note on editing (`e`).** The Cyberspace API only allows editing an entry or
> reply **for supporter accounts, within 5 minutes of posting**. Editing an
> entry changes its **body** and its **content warning** (leave the warning
> unchanged with Esc, or clear it to remove it); editing a reply changes the
> **body** only. Title, topics and the NSFW flag aren't editable from the client.
> The 5-minute window and supporter requirement are enforced by the server, so on
> a non-supporter account the save returns a `403`, which the client surfaces.
> Because the development account isn't a supporter, **this path is unverified
> against a live edit** — the request shape follows the API docs, but it hasn't
> been exercised end to end.

**Real-time (M3)**
- cIRC (`C`): room list, live message stream (RTDB SSE, background thread),
  send + IRC slash-commands (`/help` shows the command reference), scrollback,
  live online-users panel (idle users shown asleep, `💤`) + presence heartbeat
  that reports your own activity; `/art` ASCII-art posts are base64-decoded and
  rendered verbatim; `/image <path>` (API 1.0.0, supporters only, client-only —
  there's no server slash command for it) uploads a local image and sends it;
  in select mode (`Tab`), `d` deletes your own message, `i` views a message's
  image, and `f` reports a message
- C-Mail (`M`): conversation list, start new by username, live DM stream, send
  (including `/image <path>`, same as cIRC), delete your own message (`Tab`
  select, `d`), mark-read, and typing indicators (both directions)

**M4 polish is complete** — notes, settings, watches, richer markdown,
slash-command help, NSFW handling, theming, and remappable feed keybindings; see
the checklist in [TODO.md](TODO.md).

## Build

Requires: `fpc` 3.2.2, wide ncurses (`ncursesw`), and OpenSSL 3 — specifically
the **development** package, because FPC's OpenSSL binding loads the *unversioned*
`libssl.so`, which the plain runtime package doesn't ship. Install the `-dev` /
`-devel` variant: `libssl-dev` on Debian/Ubuntu, `openssl-devel` on
Fedora/RHEL/Alma, `openssl-dev` on Alpine (Arch's `openssl` already includes it).
Without it you'll build fine but get a "Could not initialize OpenSSL" error at
runtime.

```bash
make           # builds the client and runs the tests (app + test)
make app       # just the client -> bin/tiespace
make test      # builds + runs the pure-function unit tests
make spike     # bin/spike_login   (M0 transport check)
make session   # bin/session_test  (session/refresh harness)
```

Run `./bin/tiespace` after logging in once (see below).

`make test` runs a no-network, no-terminal suite over the parsers, HTML-entity
decoding, the rate limiter, and the wcwidth/UTF-8 layout helpers; it exits
non-zero if anything fails. Needs a UTF-8 locale (as the client itself does).

If FPC can't locate gcc's C-runtime directory it emits harmless `crtbeginS.o` /
`crtendS.o` linker warnings; the Makefile normally finds it and suppresses them,
and either way the binary links and runs.

## AppImage

A single-file `.AppImage` (binary + bundled `ncursesw` and OpenSSL 3) is a
"download and run" option that needs nothing installed but a terminal.

```bash
make appimage          # quick: uses THIS machine's libraries (host glibc)
make appimage-release  # portable: builds in an old-glibc container (needs Docker)
```

`make appimage` is handy for local testing, but the result inherits your build
machine's glibc, so it only runs on systems as new or newer. For a release,
`make appimage-release` builds inside [an AlmaLinux 9
container](packaging/appimage/Dockerfile) (glibc **2.34** + OpenSSL 3), so the
result runs on essentially every currently-supported distro — Ubuntu 22.04+,
Debian 12, RHEL/Alma/Rocky 9, Fedora, Arch, openSUSE. (glibc is backward- but not
forward-compatible, so the build environment's glibc sets the floor; the bundled
libraries carry that floor too.)

Pushing a `v*` tag runs [the release workflow](.github/workflows/release.yml),
which does the same container build and attaches the AppImage to the GitHub
Release.

To run it: `./tiespace-x86_64.AppImage`. AppImages need **FUSE** to self-mount —
if it won't start, either install `libfuse2` or run
`./tiespace-x86_64.AppImage --appimage-extract-and-run`. The optional
`chafa`/`mpv`/`yt-dlp`/`setsid`/`xdg-open` helpers are **not** bundled; install them
on the host if you want images, audio, or link-opening (`setsid`, from util-linux,
is used to run the `yt-dlp | mpv` audio pipeline). `--version` prints the build
version: a release binary reports its exact tag, and a local `make` build stamps
it from `git describe` (e.g. `v0.11`, or `v0.11-3-gabc1234` when you're ahead of a
tag) — only a build with no git available falls back to `dev`. The version string
lives in `src/app/version.inc`, which `make` generates and is not tracked; the in-app
`?` help screen shows the version too.

## Platforms

Native on **Linux** and the **BSDs** — anywhere with FPC 3.2.2, wide ncurses,
OpenSSL 3 (the `-dev`/`-devel` package — see [Build](#build)), and (optional)
`chafa` for images plus `mpv` + `yt-dlp` + `setsid` for playing audio attachments. There is **no native Windows build**: the UI
is built on ncurses and a few POSIX calls (`wcwidth`, Unix file-mode bits,
`fpSystem`), so on Windows you run it under **WSL**.

### Windows → WSL (Alpine, the small way)

Alpine is the lightest WSL distro that can build tiespace — a few MB of base
image, a few hundred MB once the compiler and libraries are added.

1. **Get Alpine on WSL** (WSL2; run `wsl --update` first). Install *Alpine WSL*
   from the Microsoft Store, or import the mini-rootfs / `.wsl` image from
   <https://alpinelinux.org/downloads/>:
   ```powershell
   wsl --install --from-file alpine-<version>-x86_64.wsl
   ```
2. **Install the build deps.** FPC lives in Alpine's `testing` repo, so enable
   `community` and `testing` in `/etc/apk/repositories`, then:
   ```sh
   apk update
   apk add fpc binutils musl-dev ncurses-dev ncurses-terminfo-base \
           openssl-dev chafa make git
   ```
   (`openssl-dev` is needed because FPC's OpenSSL unit loads the *unversioned*
   `libssl.so`, which only the `-dev` package provides.)
3. **Build and run:**
   ```sh
   git clone https://github.com/zead73/tiespace
   cd tiespace && make app && ./bin/tiespace
   ```

Images: if `chafa` reports *"unknown file format"* on a `.webp`, its Alpine build
lacks a WebP loader (as nixpkgs' does) — rebuild `chafa` with `libwebp`, or skip
image viewing.

**Caveats (I haven't tested the Alpine+musl combo).** FPC 3.2.2 does run on
Alpine's musl libc, but it's a less-trodden path than glibc. If a freshly built
binary won't start with a dynamic-loader error, add the musl→glibc loader alias:
```sh
ln -s /lib/ld-musl-x86_64.so.1 /lib64/ld-linux-x86-64.so.2
```
If Alpine proves fiddly, any mainstream **glibc** WSL distro (Debian/Ubuntu) is
the turnkey fallback — larger, but just:
`sudo apt install fpc libncurses-dev libssl-dev chafa make git`.

## Security & credentials

**Your password is never written to disk.** At login it is held in memory only
and sent to the API over HTTPS; nothing persists it.

What the client stores — all under `$XDG_CONFIG_HOME/tiespace/` (i.e.
`~/.config/tiespace/`), mode `0600`, outside this repo:

- `session.json` — the long-lived **refresh token** plus `rtdbUrl`, `username`,
  `userId`. This is a token (it's how you stay logged in), *not* your password.
- `last-email` — the email to pre-fill on the login screen.

`~/.cs-pw` is **optional and you create it yourself** — the client only ever
*reads* it, never writes it. It's an accessibility accommodation: if the file
exists, its contents are used as the password so you needn't type or paste it.
Without it you just type the password at the login screen. If you do use it,
`chmod 600 ~/.cs-pw`.

The one credential kept at rest in plaintext (at `0600`) is the refresh token in
`session.json` — standard for a CLI client, and it could be moved into the OS
keyring (libsecret) for stronger at-rest storage if desired.

## Architecture

Layered, with everything below the UI independent of the TUI toolkit:

```
program tiespace             entry: cthreads first, event loop
├── app/    session · config(XDG) · ratelimit     tokens, refresh, prefs
├── net/    http · sse · jsonutil                  transport, data/error envelope
├── api/    one unit per endpoint group            typed Pascal calls
├── model/  TEntry TReply TUser TGuild TMessage    records over parsed JSON
├── rt/     realtime — RTDB SSE manager            path-merge, presence, typing
└── ui/     core(ncursesw) · app(view stack) · markdown · views/*
```

- **net/http** (`src/net/cshttp.pas`) — wraps `TFPHTTPClient`; Bearer auth,
  JSON in/out, maps the `data` / `error {code,message}` envelope, and (M1)
  handles `429` backoff and `401` refresh-and-retry.
- **net/sse** (M3) — one `TThread` per RTDB stream; parses `event:`/`data:`
  frames into a thread-safe queue the UI loop drains. Token expiry closes the
  stream → refresh → reconnect.
- **app/session** — holds `idToken` / `refreshToken` / `rtdbUrl`; proactive
  refresh (~50 min) plus reactive on 401. Credentials persist as the long-lived
  `refreshToken` in a `0600` file under `$XDG_CONFIG_HOME/tiespace/`; the
  password is never written to disk.
- **ui** — ncursesw (handles UTF-8/emoji, resize, colour); a view stack over
  Feed → Thread → Compose → Profile → Notifications → Search → …

## Toolkit decisions

- **TUI:** ncursesw — best fit for the emoji/Unicode aesthetic on modern
  terminals (Kitty/Ghostty/WezTerm), matches the ncurses toolset already in use.
- **v1 scope:** core client first (feed, threads, compose, profiles,
  notifications, bookmarks), then discovery, then real-time chat.
- **Credentials:** XDG config, refresh token in a `0600` file.

## Milestones

- **M0** — transport spike · done
- **M1** — core client: login, feed + pagination, thread view, compose
  entry/reply, profiles, notifications + unread + mark-read, bookmarks; rate
  limiter, token refresh, config
- **M2** — discovery: search, topics, guilds, follows
- **M3** — real-time: RTDB SSE manager; cIRC rooms and C-Mail DMs (live +
  presence + typing)
- **M4** — polish: notes, settings, watches, richer markdown, slash-command
  help, NSFW handling, theming/keybindings — tracked as a checklist in
  [TODO.md](TODO.md)

## Layout

```
Makefile
src/
  tiespace.pas            program entry (restore session -> feed)
  net/cshttp.pas          transport: auth, JSON, data/error envelope, GET/POST/PATCH
  app/csconfig.pas        XDG paths + 0600 secret file helpers
  app/cssession.pas       login, refresh, persistence
  app/cskeymap.pas        remappable feed launcher keys (local, TranslateKey)
  app/csopen.pas          open a web link via xdg-open (http/s only, no shell)
  app/csversion.pas       AppVersion string (version.inc, stamped from the tag by CI)
  api/csapi.pas           shared fetchers (entry by id/slug, reply, unread count)
  model/csmodels.pas      TEntry/TReply/TNotification + entity decode + time/format
  ui/csui.pas             ncursesw core: colours, wcwidth layout, WrapText
  ui/csfeed.pas           feed view
  ui/csthread.pas         thread view
  ui/csnotify.pas         notifications view
  spikes/spike_login.pas  M0 transport check
  spikes/session_test.pas session/refresh harness
```

## License

MIT — see [LICENSE](LICENSE). © 2026 Zead.

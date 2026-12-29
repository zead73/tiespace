# tiespace — M4 polish checklist

Everything through M3 plus discovery (feed, threads, compose, profiles, search,
topics, bookmarks, notifications, cIRC, C-Mail, guilds) is done. What remains is
the M4 "polish" bucket, tracked here so we can check items off as we land them.

## API 1.0.0

M4 was tracked against API v0.9.8; the API has since moved through v0.9.9 (bug
fixes; the empty-page cursor fix did need a client change, see below) to v1.0.0, which adds several independent
surfaces. Tracked here one at a time, same as the 0.9.x items below were.

- [x] **TOTP two-factor login** — `POST /v1/auth/login` can now 403
      `TOTP_REQUIRED`; `cssession.Login` gained an optional `code` param, and
      `ui/cslogin.pas` adds a second stage prompting for the 6-digit code on that
      response, then retries. Esc from the code prompt returns to credentials.
- [x] **Email verification** — `403 EMAIL_NOT_VERIFIED` on an authenticated
      request (e.g. the post-login `/v1/users/me` lookup) surfaces an inline
      `Ctrl+R` hint on the login screen that calls the new
      `POST /v1/auth/resend-verification` (`csapi.ResendVerification`); rate rule
      `verify_resend` = 1/min, 5/hour. Unverified-email 403s elsewhere in the app
      (any authenticated call, not just login) still show as a raw `[CODE] message`
      error rather than offering a resend — not built.
- [x] **Image upload** — `POST /v1/images?context=post|reply|note|circ|cmail|profile`,
      supporters only, raw bytes body (not JSON), 2MB cap, 5/min·16/day shared with
      web uploads (rate rule `image`). `cshttp.TCsClient.PostBytesObj` (raw-body
      POST; response parsing factored into `ParseEnvelope`, shared with the
      JSON path) + `csapi.UploadImage` (reads a local file, guesses the
      `Content-Type` from its extension, 2MB client-side check before even
      uploading). Wired into every documented context:
      - `post`/`reply`/`note`: `ui/cscompose.pas`'s composer and note editor
        prompt "Attach an image?" → a local file path → `![image](url)`
        appended to the content as markdown
      - `circ`/`cmail`: a client-only `/image <path>` command in
        `ui/csrooms.pas` / `ui/csmail.pas` (there's no server-side slash
        command for this, so it's intercepted like `/help`) uploads then sends
        with `imageUrl` set (`csapi.SendChatMessage`/`SendCMail` gained an
        optional `imageUrl` param)
      - `profile`: `ui/csprofileedit.pas` prompts for a picture, sends
        `profilePictureUrl` in the `PATCH /v1/users/me` body
      Supporters-only, like editing — the dev account isn't a supporter, so
      none of this is verified against a live upload.
- [x] **Feed filters** — `GET /v1/posts?feed=following|friends|interests|discussions`,
      alongside the existing `audio`/`genre` filters. `csfeed.FetchFeedPage` takes
      the mode; `F` (new remappable launcher key, `kaFeedFilter`) cycles
      All → Following → Friends → Interests → Discussions, reloading the feed and
      showing the active mode in the header. Help screen gained a row for it.
- [x] **Block / mute** — `POST|DELETE /v1/users/:username/block`, `.../mute`,
      `GET /v1/users/me/blocks|mutes`. 10/min, 100/day shared (rate rule
      `block_mute`). `ui/csprofile.pas`: `x` block/unblock (confirmed, since it's
      a two-way relationship change), `m` mute/unmute; status shown in the
      profile header and status line. `csapi.IsBlocked`/`IsMuted` page the
      `me/blocks`/`me/mutes` lists looking for the viewed username — the exact
      list-item shape isn't pinned in the docs, so the match is defensive
      (top-level `username`, or nested under `user`/`blockedUser`/`mutedUser`);
      unverified against a live account.
- [x] **Wiki (read-only)** — `GET /v1/wiki`, `/v1/wiki/:slug`,
      `/v1/wiki/:slug/revisions`. New `ui/cswiki.pas` (feed key `w`, remappable
      `kaWiki`): page list → markdown-rendered page (via `CsMarkdown`/`DrawRuns`,
      same renderer as the thread view) → `v` revision history → a past revision.
      `csmodels.TWikiPage`/`TWikiRevision` + parsers, `csapi.FetchWikiList`/
      `FetchWikiPage`/`FetchWikiRevisions`. Read-only endpoints aren't
      client-side rate-limited (matches the rest of the app); list/revision
      item field names aren't pinned in the docs, so parsing is defensive.
- [x] **Tarot readings (REST)** — `POST/GET/DELETE /v1/tarot`, `GET /v1/tarot/:id`,
      separate from the existing cIRC `/tarot` chat command. New `ui/cstarot.pas`
      (feed key `T`, remappable `kaTarot`): reading list → `c` draws a new one
      (optional question, `UIPromptLine`) → read view (card name/reversed/
      fortune/keywords/meaning, `i` views card art via the existing
      `CsImage.ViewImages`, `d` deletes). Rate rule `tarot` = 3/min, 30/day on
      creation only (matches the docs; delete isn't separately limited, same as
      other delete flows). `csmodels.TTarotReading`/`TTarotCard` assume a fixed
      past/present/future card order since the docs don't give an explicit
      per-card position field; unverified against a live account.
- [x] **Settings: new fields** — `PATCH /v1/settings` grew to 33 documented
      fields total in API 1.0.0. `ui/cssettings.pas`'s `BOOLS` array (the only
      part of the screen that needed a code change) picked up the 12 that are
      plain booleans: `showGuildPostsInFeed`, `imageColor`, `colorNicknames`,
      `hideImagesInChat`, `showChatJoinLeave`, `showChatIcons`,
      `showProfilePictures`, `showTabShortcuts`, `reduceMotion`,
      `disableWorldEffects`, `notificationSound`, `bootLoaderMode`. Left out —
      not simple toggles, same reasoning as the pre-existing `iconTheme`
      exclusion: `imagePixelSize` (enum), `timeDisplayFormat` (enum),
      `keyboardBindings`/`keyboardPreset`/`keyboardLayout`, `mutedUsersByRoom`,
      `followedTopics`/`mutedTopics` (arrays), `defaultLandingTab` (enum),
      `notificationVolume` (number), `menuOrder`/`menuVisibleDesktop`/
      `menuVisibleMobile` (arrays). `bootLoaderMode`'s actual effect isn't
      documented beyond the field name, so its caption is deliberately literal.

## API-backed (endpoints exist; the client just doesn't use them yet)

### Profile editing — PATCH /v1/users/me ✅ done (`e` on your own profile)
- [x] `ui/csprofileedit.pas`: `EditOwnProfile` — fetches `/v1/users/me`, prompts for
      display name, bio (multi-line via the exposed `CsCompose.EditValue`), website
      URL (http/https) + name, location name, and globe lat/long (asked explicitly;
      entered fresh since the API doesn't return coordinates). Only changed fields
      are sent; an emptied field is sent as `null` to remove it; review before PATCH.
- [x] `csmodels.ParseCoord` (locale-independent decimal + range), unit-tested
- [x] `csratelimit`: new `profile` rule (2/min, 15/day)
- [x] `csprofile.pas`: `e` opens the editor on your own profile, reloads on save
- [x] README + this checklist. NOT verified against a live PATCH (avoids mutating a
      real profile) — request shape follows the docs, like the edit-entry path.

### Notes — private notes with revision history ✅ done (feed key `N`)
Private to you; editing creates a new revision rather than overwriting.
- [x] `csapi`: get (`FetchNote`, `?revision=N`) / create / update (PATCH) / delete
      (list + revision history are read inline in the view)
- [x] `csmodels`: `TNote` + parser
- [x] `ui/csnotes.pas`: list → read (scrollable) → new / edit (reuse the composer) →
      revision history → view a past revision → delete
- [x] feed entry point (`N`)
- [x] rate rule — reused existing `note` (3/min, 30/day)
- [x] README + this checklist

### Thread watching — `thread_reply` notifications for threads you follow ✅ done
Auto-watched when you reply or are @mentioned; also manual watch/unwatch.
- [x] `csapi`: FetchWatchStatus (`GET /v1/posts/:id/watch`), WatchThread (`POST`), UnwatchThread (`DELETE`); list read inline by the view (`GET /v1/watches`)
- [x] thread view: `w` toggle + a `👁 watching` header indicator
- [x] watched-threads list view (`ui/cswatches.pas`, feed key `W`): rows resolve
      postId → "@author · summary" lazily; Enter opens, `x` unwatches
- [x] rate rule: `watch` = 10/min, 100/day
- [x] README + this checklist

### Settings — read/write account preferences ✅ done (feed key `S`)
`GET` / `PATCH /v1/settings`.
- [x] `ui/cssettings.pas`: toggle-and-save checklist — reads GET /v1/settings and
      PATCHes only changed fields (self-contained; no separate csapi/csmodels layer
      since these prefs are view-local). `Space` toggles, `s` saves in one request,
      discard-guard on quit with unsaved changes.
- [x] fields: the documented top-level booleans (`filterNSFW`, `autoWatchOnReply`,
      `defaultPublicPost`, `showFollowerCount`, `hideImagesInFeed`, `hideAudioInFeed`,
      `useLegacyMenuOrder`) + per-type notification switches read **dynamically** from
      the returned `notifications` object (sent back in full so a replace-PATCH is safe)
- [x] rate rule: `settings` = 2/min, 15/day
- [x] README + this checklist
- ~~complex fields (keyboardBindings/preset, iconTheme, muted/followed topics,
      imagePixelSize, timeDisplayFormat) left for the theming/keybindings items~~

## Client-side polish (no new API — just UI/rendering)

- [x] **Add colours to the new help screen** — cyan frame, bold-cyan section headers, bold-yellow key shortcuts, blue title band, highlighted `[bracketed]` context keys
- [x] **Read-side NSFW handling** — honours the `filterNSFW` setting (loaded into the
      session, kept in sync when Settings saves). Centralised `FeedSummary` masks NSFW
      rows to `[NSFW hidden]` across feed/profile/topics/guilds; the thread view gates an
      NSFW entry's title/body/images behind `x` reveal (and blocks `i` until revealed).
- [x] **Content warnings (API 0.9.0)** — `TEntry.ContentWarning` parsed from
      `contentWarning`; new `ListSummary` masks list/search teasers to `CW: <warning>`
      (feed/profile/topics/guilds via `FeedSummary`, plus search, bookmarks and watches).
      The thread view gates
      a CW entry's title/body/attachments behind `x` reveal — always, regardless of the
      NSFW filter (it's the author's own warning) — reusing the NSFW reveal affordance
      (`Gateable`/`Gated`); `i`, `o` and `1`–`9` playback are blocked until revealed.
      Model gating unit-tested. Compose side: the new-entry composer prompts for an
      optional content warning (`CreateEntry` sends `contentWarning` on `POST /v1/posts`),
      shown as a banner in the review. Editing an entry (`e`) also edits its content
      warning: the prompt is pre-filled with the current warning (Esc keeps it, clearing
      removes it) and `EditEntry` sends `contentWarning` on `PATCH /v1/posts/:id`. Reply
      edits stay content-only (replies have no CW). The edit path is supporter/5-min
      gated server-side, so it's unverified against a live edit.
- [x] **cIRC 0.9.0 nits** — `/localtime HH:MM` added to the `/help` reference; cIRC
      scrollback latches "no more history" when an older page returns empty (0.9.0 caps
      history to newest 1000 / <180 days), so up-presses at the wall stop re-requesting.
- [x] **Audio playback fix (`o`)** — YouTube now 403s a direct mpv/ffmpeg fetch of a
      resolved stream, so `o` went silent. `csplayer` now runs `yt-dlp -o - <url> | mpv -`
      (yt-dlp fetches, mpv plays stdin) via `setsid`, so `StopAudio` can `kill(-pgid)` the
      whole pipeline, not just the shell. `--no-playlist` + `bestaudio/best` cover radio
      URLs and direct (latex-origin) files; both legs silence stderr. New dep: `setsid`.
- [x] **Disable replies (API 0.9.3)** — `TEntry.RepliesDisabled` parsed; the composer
      offers a disable-replies toggle on new feed entries (`CreateEntry` sends
      `repliesDisabled`, shown in the review; fixed once published, so not editable). The
      thread view shows a `· replies off` marker and blocks `c` with a message instead of
      letting the server 403 a wasted reply. Parse unit-tested.
- [x] **Events (API 0.9.5)** — event details in the thread view (author's offset and
      local time), `a` to attend/leave, `event_*` notification wording. Not built:
      creating/editing events from the composer, attendee list.
- [x] **Delete own C-Mail (API 0.9.8)** — `Tab` select mode in a conversation, `d`
      with confirmation. Delete is unreleased.
- [x] **Jukebox (API 0.9.7)** — `ui/csjukebox.pas`, feed key `J`, `?audio=1` / `?genre=`.
- [x] **`/art` in C-Mail (API 0.9.5)** — rendered verbatim like cIRC (`SplitLines`).
- [x] **cIRC 0.9.4 help** — `/tarot` and `/spin` added to the `/help` reference (they
      already work via the pass-through slash-command path, rendering as action messages).
- [x] **Richer markdown rendering** — new `ui/csmarkdown.pas` renders decoded content
      into styled runs (bold, italic→underline, `code`, links, headings, `-`/`1.` lists,
      `>` quotes, `---` rules); CsUI gained a run/underline draw path (`TStyleRuns`,
      `DrawRuns`/`DrawStyled`) and the thread view draws bodies as styled runs. Parser is
      unit-tested (18 asserts).
- [x] **Slash-command help** — `/help` (or `/commands`, `/?`) in a cIRC room opens a
      scrollable static reference of the slash commands (intercepted client-side, posts
      nothing); status line hints `/help cmds`
- [x] **Theming** — 5 built-in colour themes (default/green/amber/magenta/mono) in CsUI;
      cycled from the Settings screen's top row, applied live, saved **locally**
      (`~/.config/tiespace/theme`) — not via the server `iconTheme`, which is the
      website's icon set, a different concept. Theme fns unit-tested.
- [x] **Keybindings** — the feed's launcher keys are remappable from a Settings →
      Keybindings editor. A translation layer (`CsKeyMap.TranslateKey`) rewrites a
      pressed key to the bound action's default before the feed's `case` sees it,
      so feed dispatch is unchanged and it's a no-op identity until you remap.
      Rebinds swap on collision, reject reserved nav keys, and save **locally**
      (`~/.config/tiespace/keys`) — not via server `keyboardBindings`. In-view nav
      keys stay fixed. Keymap logic unit-tested (translate/swap/orphan/round-trip).

## Notes on ordering

- **Settings + read-side NSFW + watching** interlock: the settings screen exposes
  `filterNSFW` and `autoWatchOnReply`, so building them near each other avoids rework.
- **Notes** is the most self-contained (a standalone view that reuses the composer),
  so it's the easiest single win to start with.

- [x] **Empty pages with a cursor (API 0.9.9)** — a page of entries, guild
      threads or replies can come back empty and still carry a cursor, so an
      empty page isn't the end. `csmodels.SkipEmptyPage` (unit-tested) decides
      when to fetch the next one; the feed, topics, jukebox, profile entries,
      guild threads and thread replies now step over empty pages, up to
      `MAX_EMPTY_PAGE_SKIPS` (5) per load, so a filtered-out page no longer
      shows "no entries" with more behind it.

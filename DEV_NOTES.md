# DEV_NOTES

Append-only log of decisions and why. Newest last. The full design notes live in docs/PLAN.md.

## 2026-11-04: proxy traffic, proxy auto-detection, API-price estimates

- **Problem.** Claude Code moved to CLIProxyAPI through `~/.claude-cliproxy`. That dir signs in
  with an API token, not OAuth, so no account owned it, and Projects showed almost nothing.
- **Decision: one transcript pool for proxy-routed dirs.** The proxy picks the login per request,
  so per-account attribution of that traffic is unknowable. One pool, counted once, shown in
  "All", the only account, and proxy-served accounts. Rejected: guessing an account by timestamp.
- **Decision: detect, do not ask.** The address comes from Claude Code's own `ANTHROPIC_BASE_URL`.
  A keyless `GET /` confirms CLIProxyAPI. The management key is the only input left, because the
  proxy stores only its hash.
- **Decision: ATS off for http.** `NSAllowsArbitraryLoads`, because the proxy host is user-chosen
  and usually plain http. Before this, Settings > CLI Proxy could never connect to an http proxy.
  Undo: remove the key from `scripts/make-app.sh`.
- **Decision: dollar estimates, reversing the "no cost analytics" non-goal.** Matyas asked for
  prices in the charts. They show API list-price value ("≈ $"), not a bill. The y axis stays in
  tokens. Unknown models cost $0. A price table change needs a `TranscriptIndex` store version
  bump, so indexed costs are recomputed.

## 2026-11-04: review before v0.2.0

- **Fixed.** Rolling ranges ("Last 30 days", the 5-hour window without a known reset) now start
  on a fixed grid. Their cache key moved every minute, so the report was never found again.
  "Last 30 days" now means the 29 days before today, plus today.
- **Fixed.** A proxy ban seen on the usage path now holds every proxy call until it ends.
  Before, only the login listing honored it, so the next poll extended the ban.
- **Fixed.** `ProxyHub` reads the saved key off the main thread. A locked Keychain could freeze
  the menu bar for up to 10 s.
- **Fixed.** The proxy key goes to `security -i` on stdin, not on the command line, where `ps`
  showed it.
- **Fixed.** Popover opens in "Through Claude Code" mode no longer read usage sooner than the
  10-minute interval that protects the usage endpoint's budget.
- **Fixed.** `release.sh` no longer reads a SIGPIPE from `grep -q` as "no Developer ID cert".
- **Known, not fixed.** The transcript index removes duplicate responses per file, not across
  files. Measured on 31 days: 0.36% of responses in ~/.claude, 1.01% in the proxy folder. A fix
  needs an index-wide key set (about 150k keys). Not worth it for a 1% overcount.
- **Fixed (found while checking the release build).** A burn now needs 10 minutes of samples.
  Readings come in whole percents, so 1% → 2% in 30 s after a reset drew a full red forecast.
- **Fixed (seen after the v0.2.0 update).** Weekly forecasts vanished. Readings wobble by a
  point (64 → 63) with the same reset time, and any drop over 0.5 read as a rollover, so three
  days of history were cut to minutes. A drop under 3 points now counts only when the reset time
  moved later.

## 2026-11-05: menu bar percent drawn as an image

- **Fixed.** The Percent styles rendered as a SwiftUI `Text` label. MenuBarExtra redraws a
  `Text` in its own font and as a template, so the number was too big and never colored. It is
  now one `NSImage` at 11 pt, like the other styles.
- **Decision: green at rest for the text styles.** The number is the only thing in the icon, so
  it carries the full green/amber/red state like a bar. The popover and inline-bar numbers stay
  ink below 70%, because a bar sits beside them.
- **Decision: tighter status item, every icon style.** MenuBarExtra gives the item a variable
  length, and AppKit pads it by 8 pt per side. It now gets a fixed length of the icon width plus
  4 pt per side. MenuBarExtra hides its NSStatusItem, so `StatusItemFit` reads it from the
  status bar window by key and does nothing if the key goes away. The Percent icon went from
  42 pt to 34 pt. Undo: remove `StatusItemFit` and its calls in `CClimitApp.swift`.

## 2026-11-06: plain footer buttons, release signing check

- **Fixed.** On macOS 27 the round Liquid Glass footer buttons drew heavy rims, and the glyphs
  crowded the circles. The footer now has plain monochrome icons with a quiet circle on hover
  and press, on every macOS version. Undo: restore `.buttonStyle(.glass)` in `FooterButton`.
- **Found.** The v0.2.2 release went out signed with "Apple Development", not Developer ID,
  and not notarized (`ALLOW_DEV_SIGN`). Gatekeeper rejects its DMG on other Macs. The Developer
  ID cert and the notary profile now exist, so the next `scripts/release.sh` signs correctly.

## 2026-11-23: plan billing state (standing)

- **Found.** Matyas's cernymatyas plan stopped working, but the account still showed and still
  counted in the pool as Ultra. The keychain and `.claude.json` still showed Max 20x, because
  sign-in writes the plan and nothing updates it. `/api/oauth/profile` returned
  `subscription_status: past_due` and a Stripe invoice URL. Usage numbers stayed at the last reading.
- **Decision: a standing check per login.** `AccountStanding` (CClimitCore/Standing.swift) reads
  the profile endpoint. It maps Stripe states to active, trial, payment failed (past_due, unpaid,
  incomplete), paused, ended (canceled, incomplete_expired), and no plan (no status, free org).
  An unknown status counts as active, so the check never raises a false alarm.
- **Cadence.** Every 6 h while the plan is paid, every 30 min while it is held, so a paid invoice
  shows soon. A failed check waits 1 h and keeps the last answer. The answer is saved to
  `standing<suffix>.json`, so a relaunch shows it at once.
- **Sources.** Direct mode uses the token it already reads. Proxy accounts use the proxy's
  `api-call`, which now takes any URL. The "Through Claude Code" mode without a proxy reads no
  token, so it gets no standing check.
- **Effects.** A plan that is not paid stays out of the pool and its bars. Its row dims and shows
  "Payment failed", "Plan paused", "Plan ended" or "No plan". The single-account view shows a
  banner with Pay Invoice (Stripe link) or Open Billing. One notification fires per change.
  Ended and no-plan logins hide by default, using the same rule as dormant logins. The profile
  also gives the current plan, so the badge and pool weight follow an upgrade or downgrade.
  For a login with no plan, the misleading setup-token advice no longer shows.
- **Fixed after the audit.** A hidden account is not polled. So an account hidden because its
  plan ended now gets the billing check alone at each discovery, and a resubscribe shows it
  again. A user's own hide is left alone. A standing older than 24 h counts for nothing, so a
  check that cannot run (Claude Code source, proxy gone) never holds an account out forever.
  A held account's frozen numbers raise no alerts or notifications. Settings has the Pay
  Invoice button too. A state change re-sorts visibility at once.
- Debug: `cclimit-dump --standing`.

## 2026-12-02: v0.2.4 shipped without notarization
- **Found.** Apple's notary service answers 403: the developer agreement is missing or expired.
  Only Matyas can accept it at developer.apple.com.
- **Decided.** v0.2.4 ships Developer ID signed, not notarized, like v0.2.2 and v0.2.3.
  `SKIP_NOTARIZE=1 scripts/release.sh` does this. Drop the switch once the agreement is signed.

## 2026-12-04: frozen numbers shown as current
- **Found.** A popover on another Mac showed weekly 72% and Fable 37% with "updated just now",
  while Claude Code's `/usage` on the same account said 15% and 0%. Restart and refresh changed
  nothing. Guessed cause, fitting every symptom: a local login that the proxy also holds read
  only the proxy's last headers. When Claude Code talks to Anthropic without the proxy, those
  headers freeze, and the footer still said "just now" because it showed the poll time.
  Also found on this Mac: a Claude Code `get_usage` failure other than "not found" (here
  `noCredentials`) never fell back to the direct call, so Fable froze for good.
- **Decided.**
  - `ProxyFreshness`: proxy headers older than 10 min are stale. A login with a local token
    then reads directly (probe + supplement). A proxy-only login gets a 1-token header probe
    sent through the proxy's `api-call` (`CLIProxyClient.probe`).
  - The supplement falls back to the direct usage call on any Claude Code failure except 429.
  - Manual refresh forces the supplement once, backoff or not.
  - A cached supplement past its reset time counts as empty in direct mode too.
  - The footer shows the age of the numbers, not of the poll, and says "stale" past 30 min.
  - A per-model row older than its refresh cycle fades, shows "last known", and says why.
- **Limit.** Fable comes only from the usage endpoint. If Anthropic keeps that endpoint at 429,
  no source gives a fresh Fable number: the row is dimmed and labeled, not corrected.
- Debug: `cclimit-dump --proxy <url> --probe`.
- **Shipped as v0.2.5** (2026-12-04), Developer ID signed, not notarized: Apple still answers 403 on the agreement.

## 2026-12-15: a login whose token never renews
- **Found.** The popover said "Token expired" and showed numbers 21 h old. The default login's
  Keychain token expired on 2026-12-12 and stayed expired. Matyas's Claude Code sessions talk to
  Anthropic through the CLI proxy, so Claude Code never used that token and never renewed it.
  The direct probe got 401 at every poll. One `claude` run with the app's environment renewed it
  at once (checked: expiry moved from Dec 12 to Dec 15 17:34).
- **Decided.** cclimit renews the token itself, through Claude Code. When the stored token is
  past its expiry, or the probe gets 401, the monitor starts Claude Code once (`get_usage`).
  Claude Code renews and stores the token, so cclimit still writes nothing. The answer is a full
  reading, and the next poll uses the fast probe again.
- The Claude Code child no longer inherits `ANTHROPIC_BASE_URL`, `ANTHROPIC_AUTH_TOKEN`,
  `ANTHROPIC_API_KEY` or `CLAUDE_CODE_OAUTH_TOKEN`. From a proxied shell it would answer for the
  proxy's account and renew nothing.
- A 401 now shows only when Claude Code cannot renew the login either. The text says to sign in
  again with `/login`, not to "use `claude` once".

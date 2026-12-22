# Changelog

## Unreleased — per-country 3x-ui add report

- Check each selected country separately, skip ambiguous or conflicting entries, and report added, existing and not-added countries.
- Recreate a complete stale record only if its recorded ID and known managed objects are absent, with a state backup; stop on uncertain API writes.

## Unreleased — consistent confirmations

- Use YES (case-insensitive) for existing confirmations across menus, including inbound deletion, credential removal, uninstall and lock recovery.

## Unreleased — route-based inbound deletion

- Identify linked inbounds through managed outbound routes and preview IDs, tags, ports and client counts before explicit confirmation.
- Call only the inbound deletion API, not Delete All Clients; clients are detached on tested 3x-ui 3.12.0. Skip ambiguous or shared routes.

## Unreleased — TLS settings for new panel inbounds

- Set panel hostname as SNI, TLS 1.2–1.3, Chrome fingerprint and h2/http/1.1 ALPN, with panel certificate/key file paths.
- Keep cipher suites automatic and the reject-unknown-SNI, disable-system-root and session-resumption options disabled. Existing inbounds are unchanged.

## Unreleased — safer partial country deletion

- Report and skip selected countries with missing or changed managed objects; allow explicitly confirmed deletion of other safe selections.
- Keep skipped state and objects unchanged and never delete inbounds containing clients.

## Unreleased — skip existing 3x-ui countries

- Adding countries skips complete, verified managed entries and previews only new countries.
- Repeated ALL is a no-op; incomplete state, missing objects and unmanaged tag or route conflicts stop safely.

## Unreleased — selective re-pin

- Select installed nodes by country code or ID, or use ALL with exclusions.
- Show selected and skipped IPs and require confirmation; revalidate selected state under the node lock.
- Scheduled optimizer and auto-heal settings are unchanged and can still change IPs later.

## Unreleased — speed-tested pin selection

- Benchmark up to three eligible sampled exits using isolated Tor processes, three 1 MiB downloads and IP verification before and after testing.
- Rank by median throughput; reject invalid tests and exits above the configured risk limit. Roll back rather than pin an untested exit.

## Unreleased — bounded Tor startup wait

- Bound Tor readiness checks by elapsed time, including network probe time, and report interactive waiting progress.
- Keep the isolated optimizer startup budget at 60 seconds and show the Tor log path on failure.

## Unreleased — node lock manager

- Add main menu option 10 to inspect the node lock and identify processes with the file open.
- With explicit confirmation and Linux pidfd support, allow closing an eligible stopped node-app shell with no live children; never remove the lock file or stop Tor.

## Unreleased — queued node additions

- Preview missing and existing main-country nodes; recheck under the operation lock to preserve existing nodes.
- Interactive node additions wait for an active operation to release the lock rather than failing immediately; report its owner where available.
- Keep exclusive locking and avoid automatically terminating an unknown or stopped lock holder.

## Unreleased — English manager menus

- Present the 3x-ui manager and fixed-exit manager in English, with numbered options styled like the main menu.
- Translate panel connection, credential, selection, lock and error messages without changing panel operations.

## Unreleased — restore native terminal scrolling

- Run interactive menus directly in the terminal and avoid clearing earlier output.
- Remove the tmux-based resume feature; operation locks remain in place.

## Unreleased — resumable single menu

- Interactive node-app uses a private tmux session and reattaches the existing menu, detaching older clients without killing active work.
- Disable Ctrl-Z inside the private menu pane to avoid accidentally suspending a panel operation.
- Install tmux as a dependency; retain a clearly warned ordinary-menu fallback.

## Unreleased — saved panel connection

- Save and reuse the verified panel URL and API token locally in a private 0700 directory and 0600 file.
- Add menu options to change or remove saved login details without deleting nodes or routing.
- Preserve old credentials if replacement fails; refuse unsafe permissions and symbolic links.

## Unreleased — compact 3x-ui status

- Show detailed connection results once and place the latest API/TLS status inside the 3x-ui menu border.
- Rechecks update the compact status without repeating the initial details.

## Unreleased — masked token and panel lock diagnostics

- Mask terminal API token entry with asterisks; preserve backspace and restore terminal settings.
- Show the actual panel lock-holder PID where Linux reports it, without killing processes or bypassing locks.

## Unreleased — 3x-ui connection status

- Show an explicit, styled HTTPS/API connection result and inbound TLS certificate readiness.
- Add a connection recheck option and actionable HTTP/TLS error messages; do not display tokens.

## Unreleased — 3x-ui menu and input handling

- Style 3x-ui menu and country selection to match node-app; add numeric and all-country selection.
- Handle malformed terminal UTF-8 without crashing and report invalid panel responses or state file encoding clearly.
- Clarify panel lock contention without deleting locks or interrupting active operations.

## Unreleased — 3x-ui lock handling

- Keep 3x-ui menu available while another panel operation holds its lock.
- Lock only add/delete operations and return a clear message without exiting the menu.

## Unreleased — responsive menus

- Keep menus accessible while node-changing operations are serialized.
- Release the operation lock when each action completes, rather than holding it while the menu is open.

## Unreleased — lock handling

- Prevent Tor processes from inheriting the node-app operation lock.

## Unreleased — 3x-ui and speed optimizer

- Add token-authenticated 3x-ui management with TLS, tracked objects, pre-change backups and explicit confirmation.
- Add opt-in isolated speed testing with conservative median thresholds and rollback.
- Restore previous pin configuration on failed re-pin; retain pins when relay status is unavailable.
- Add simulated integration and rollback tests.

## Unreleased — node-app

- Combined installation and application in `bash.sh`; command is `node-app`.
- Preserves existing nodes and settings; migrates an existing auto-heal cron job.
- Corrected the 5.0.4 performance notes: those defaults were not actually changed.

## [5.0.4] — 2026-12-21

### Changed
- Speed tuning: latency now weighs `latency_ms / 10` (was `/25`) in `score_exit`, so a fast
  exit beats a slightly cleaner but slow one; `MAX_CIRCUIT_DIRTINESS` default is now `1800`
  (was `43200`) — with a pinned exit, shorter-lived circuits let Tor find a faster path to the
  same relay while the IP stays fixed.
- Fixed Exit Settings menu (option 4 → 3) can now also edit the circuit age.

## [5.0.3] — 2026-12-21

### Fixed
- `install.sh` default `REPO` pointed at the old upstream
  (`petrovveaceslav43-pixel/tor-automate`), so `bash install.sh` printed the V5.0 banner but
  downloaded the V4.5 script. Default is now this repo
  (`farzadqavidel/multi-location`); `REPO=` still overrides it for forks.

## [5.0.2] — 2026-12-20

### Added
- `--xui`: prints the socks outbound JSON and the routing rules JSON for every installed node,
  plus the live exit IP of each SOCKS port, so manual 3x-ui/PasarGuard wiring cannot mix the
  address and the port (`127.0.0.1` + `9088`, not `127.0.0.19088`). The output is valid JSON
  (asserted in the tests).

## [5.0.1] — 2026-12-20

### Added
- `--doctor`: per node verdict `FIXED` / `CHURNING` / `MISMATCH` / `BROKEN` from five fresh
  requests plus the torrc and the stored pin, with the relay name and AS of every observed IP.
- `--verify <CC>`: one node, five requests, exit code 1 unless the exit is really pinned.
- `classify_exit_state()` as a pure helper (unit tested) so the verdict logic is not guesswork.
- README section explaining “check-host shows 23.111.15.127, ipleak shows 139.99.8.57” — both
  were real Singapore exits, the node was simply still unpinned — and the WebRTC row that is not
  Tor at all.
- Tests: 67 unit assertions and 31 simulated end-to-end assertions (doctor included).

## [5.0.0] — 2026-12-20

### Removed
- **All automatic panel integration** (PasarGuard / Marzban / x-ui): `panel_login`, `panel_menu`,
  `panel_batch_create`, core/host discovery, inbound cloning, outbound + routing injection,
  Xray restart handling, `pasargad_panel.conf` and related caches. Option 9 is now the Fixed Exit
  IP Manager. Legacy files are deleted by `purge_legacy_panel_files`; objects already created in a
  panel must be removed there.

### Added
- **Fixed exit IPs.** Each node samples real exits, scores them and pins the winning relay
  fingerprint (`ExitNodes $FP` + `StrictNodes 1`), verified with three subsequent requests.
  State lives in `state/node_<CC>_<port>.json` and survives restarts and the cron healer.
- **Quality ranking**: stopforumspam `confidence`/`frequency` (free, no key), DNSBL
  (`bl.spamcop.net`), Tor `BadExit` exclusion, consensus weight, relay uptime, measured latency;
  duplicate `/24`s are penalised and pool mode picks across distinct `/24`s.
- Pool mode (`PIN_MODE=pool`, 2–4 relays) so a single relay failure does not kill the node.
- `--pin CC`, `--status`, `--help` CLI flags for scripting; auto-heal no longer restarts blindly —
  it re-pins only when the pinned relay actually left the consensus.
- `ClientUseIPv6 0` in every instance; SOCKS binds to `127.0.0.1` by default (`SOCKS_BIND`).
- Tests: `tests/run-tests.sh` (54 assertions) and `tests/sim-e2e.sh` (25 assertions) with a
  simulated `tor`/`curl`/`sudo`, covering pinning, verification, pool mode, relay death and re-pin.

### Fixed
- The V4.5 “IP reputation” check parsed `abuser_score` from `api.ipapi.is`, but the free tier does
  not return that field — every IP was reported clean and accepted.
- Relay uptime was always 0: Onionoo returns `last_restarted` as `YYYY-MM-DD HH:MM:SS`, which is
  not ISO-8601 and made `fromdateiso8601` fail.
- `pkill` + fixed `sleep` replaced by a wait-for-exit loop (no more `Address already in use`).
- Menu `[8]` (locked) removed; ports are documented in the `NODES` table.

## [4.5.0]
- Last version with the PasarGuard API integration.

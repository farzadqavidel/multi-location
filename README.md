# node-app — Fixed-Exit Edition

Automated Tor node management engine: many country exits on one server, one SOCKS5 port per
country, and — new in V5.0 — **a fixed, quality-ranked exit IP per node** instead of a new IP on
every connection.

> The old PasarGuard / Marzban integration was removed. The current release offers opt-in
> 3x-ui API management without cloning existing clients or hosts. It only edits its own newly
> created inbounds, outbounds and routing rules.

---

## What changed vs V4.5

| | V4.5 | V5.0 |
|---|---|---|
| Exit IP | `ExitNodes {cc}` — Tor picks a **new relay per circuit**, so the IP changes on every connection | samples real exits, scores them, then pins the fingerprint: `ExitNodes $FP` + `StrictNodes 1` → **one stable IP** |
| IP quality | `api.ipapi.is` `abuser_score` — **the free tier returns no such field**, so `grep High` never matched and every IP was accepted | risk from **stopforumspam** (free, no key) + **DNSBL**, plus Tor flags, consensus weight, uptime and measured latency |
| Selection | first IP that answered, up to 3 retries | up to *N* sampled exits pre-ranked by `score`; eligible candidates are benchmarked on isolated Tor instances before pinning |
| Panel | option 9 = PasarGuard API (login, core upload, hosts, xray restart) | option 9 = **Fixed Exit IP Manager** (pin / re-pin / inspect) |
| Auto-heal | restarted the instance, accepting whatever IP came | checks the pin first; may re-pin after a failed probe or relay check |
| SOCKS | `0.0.0.0` | `127.0.0.1` by default (`SOCKS_BIND`); IPv6 disabled in the client |

### Why the IP used to change

`ExitNodes {de}` only means “*a* German relay”. Tor chooses the exit **per circuit**, and a new
connection = a new circuit = a new relay = a new IP. A country is not an IP address. The only way
to hold one IP is to pin a **relay fingerprint**, which is exactly what V5.0 does.

---

## Requirements

- Ubuntu 22+ / Debian 11+ (systemd, `debian-tor` or `tor` user)
- Root access
- `tor`, `tor-geoipdb`, `curl`, `jq`, `cron`, `python3`

---

## Installation

On Debian / Ubuntu with root access:

```bash
git clone https://github.com/farzadqavidel/multi-location.git
cd multi-location
sudo bash bash.sh
```

The single `bash.sh` installs dependencies and `/usr/local/bin/node-app`, then opens the menu.
To update an existing clone: `git pull --ff-only` followed by `sudo bash bash.sh`.
Existing node configurations, pins, ports, and settings are preserved; installation does not
re-pin or restart running nodes. Existing `tor-automate` installations retain their old binary for
compatibility. Existing `/etc/cron.d/tor_automate_heal` is migrated to `node_app_heal`;
a new installation does not automatically enable auto-heal. Auto-heal, if enabled, can re-pin
and change an exit IP. Dependencies are installed with apt, so network access is required.

---

## Usage

```
node-app                 # interactive menu
node-app --pin DE        # (re-)pick the best fixed exit for one country
node-app --status        # table of every node and its pinned exit IP
node-app --auto-heal     # run an auto-heal check (may re-pin)
node-app --doctor        # are my nodes really fixed? (FIXED / CHURNING / MISMATCH / BROKEN)
node-app --verify SG     # 5 fresh requests through one node, must all return one IP
node-app --xui           # ready-to-paste 3x-ui outbounds + routing rules
```

### 3x-ui manager (menu 8)

On the **same host**, with a compatible 3x-ui panel (API verified against 3.12.0):

1. Back up the panel using its Backup & Restore function. Enable HTTPS with a
   trusted certificate whose name matches the panel domain.
2. In 3x-ui create an **admin API token** under Panel Settings → Security → API
   Tokens. Do not post the token or put it in shell history.
3. Run `sudo node-app` → 8 (or `sudo node-app --xui-manage`), enter the panel
   base URL and paste the token when prompted; input is masked with asterisks. After the first
   successful connection, the URL and token are stored locally and reused automatically.
   `/etc/tor/t_sin_nodes/private/xui-credentials.json` is plaintext, owned by the executing
   account (normally root), with directory mode 0700 and file mode 0600; root and anyone with
   access to root-readable backups can read it. Keep backups private. Menu options 6 and 7
   change or delete the saved login without deleting managed nodes or panel settings.
   The connection screen
   shows the API read-access result and whether the panel certificate/key passed the TLS
   preflight. It does not test write access; an admin token is still required. Subsequent menus
   show the last API/TLS status inside the header. Use option 4 to recheck without repeating
   the detailed output.
4. Select numbered countries or country codes (comma-separated), or `99` / `ALL` for all. The manager previews the changes and
   skips countries already tracked as complete after checking their managed objects. Only new
   countries are previewed for confirmation. When all known managed objects and the recorded
   ID are absent, a complete but stale record may be recreated after confirmation and a state
   backup. Incomplete state, ambiguous missing objects or unmanaged tag conflicts are reported
   and skipped individually. A per-country report lists added, existing and not-added entries.
   A global error or uncertain API write stops further changes to avoid compounding partial state. It creates an empty VLESS/TCP/TLS inbound named with
   flag and country, a local SOCKS outbound and a matching inbound-tag route. New inbounds
   use the panel hostname as SNI, TLS 1.2–1.3, Chrome uTLS fingerprint, h2 and HTTP/1.1
   ALPN, and the panel's certificate/key file paths. Cipher suites remain automatic; the
   reject-unknown-SNI, disable-system-root and session-resumption switches are off. Existing
   inbounds are not modified. Certificate renewal must keep these paths valid, and Xray must
   be able to read them.
   **No clients are created**; add clients through 3x-ui before attempting to
   connect. Open the chosen TCP inbound ports in the firewall if necessary.
5. The delete menu locates inbounds via managed outbounds and their routing rules,
   previews inbound IDs, tags, ports and client counts, and requires `YES`.
   It calls the panel's inbound delete endpoint, **not** Delete All Clients. In tested
   3x-ui 3.12.0 this detaches clients while retaining their global records; they lose
   access through the deleted inbound. Other versions may behave differently. Shared,
   broad or ambiguous routes are skipped for review. A private backup is taken, but
   panel changes may still be partial after an API or network failure.

The 3x-ui menu can be opened in multiple sessions, while add/delete operations
use a separate lock to prevent simultaneous panel changes. If another operation
held the lock, the action reports that it is busy and returns to the menu. Option 5 shows
the lock status and, when available, the actual holder PID from `/proc/locks`. Close the
previous manager session to release it; never delete the lock file to bypass an active lock.

The panel API may restart/reload Xray. A private local snapshot of the Xray
settings and inbounds is saved before changes under
`/etc/tor/t_sin_nodes/xui-backups` (it may contain sensitive credentials).
If an API operation partially fails, the manager stops and keeps its state and
backup; inspect the panel before retrying. Do not edit the panel concurrently
with a manager operation. Unsupported API shapes, untrusted/invalid certificates,
existing tag collisions and broad catch-all rules cause a safe refusal. This
is not a guarantee of compatibility with every 3x-ui release.

### Speed optimizer (menu 9 → 6 / 7 / 8)

A separate temporary Tor process samples exits without replacing the running
node during discovery. For one candidate, the optimizer compares three 256 KiB
HTTPS downloads per route (Cloudflare speed endpoint), using median throughput
and first-byte time. It changes the fixed relay only when measured throughput
is at least 20% higher and first-byte time no more than 10% worse, the risk
limit is met, and the new fixed exit verifies. Results depend on the target,
network, and Tor circuits; this does not guarantee a faster experience or lower
ping. Failed tests retain the old pin; after a failed live switch the previous
configuration is restored, with a backup under `optimizer-backups`.

Run once via menu 9 → 6 or `sudo node-app --optimize`. Menu 9 → 7 enables a
six-hour cron schedule; option 8 disables it. **Optimization changes the public
IP** when it switches. It uses bandwidth and can fail or skip when the test
endpoint, Tor, or Onionoo is unreachable. The schedule is not enabled by default.
The menu remains accessible while a shared lock prevents simultaneous node-changing
operations. A scheduled check skips if another operation holds the lock. The legacy
auto-heal schedule is separate and may also change IPs.

Main menu:

```
[1] Install Engine & Core Tools        [5] Bulk Add Nodes
[2] Update System                      [6] View Active Nodes
[3] Uninstall System                   [7] Edit or Delete Nodes
[4] Add Location Node (Fixed IP)       [8] 3x-ui Manager
                                       [9] Fixed Exit IP Manager
```

### Adding nodes and operation locks

Bulk deployment previews existing and missing nodes, and rechecks each node under the
operation lock so existing configurations are not overwritten. Interactive single and
bulk additions wait automatically if a node mutation is already running, then proceed
when the lock is released. The displayed PID is diagnostic; a stopped or stuck owner
can prevent progress indefinitely. Cancel waiting with Ctrl+C, investigate the holder,
and do not delete the lock file or kill a process blindly. Background and other
non-interactive commands still fail fast on contention.

### Node lock manager

Use main menu option `10` to inspect the node-operation lock. The process list shows
who has the file open, not necessarily who owns the kernel lock. Option `2` can request
termination only for a positively identified, stopped `node-app` Bash process with no
live children, after typing `YES`. It never deletes the lock file or terminates
Tor. It requires Linux pidfd support, rechecks process identity and state, and refuses
unsafe or ambiguous cases. An interrupted operation may be incomplete, and another
process may still hold the lock. Review state after recovery. This menu is separate from
the 3x-ui manager's panel lock diagnostics.

### Terminal behavior

The menu runs directly in the terminal and retains previous output for normal scrollback.
A new invocation opens a separate menu; it cannot reattach an earlier menu. Mutating
operations retain their existing locks to prevent simultaneous conflicting changes.
Avoid suspending an active operation with Ctrl-Z, as it can continue holding its lock.

`[9] Fixed Exit IP Manager`:

```
[1] Re-pin one node          [4] Change settings (fixed / pool, risk, samples)
[2] Re-pin selected / all except...  [5] Return a node to rotating mode (unpin)
[3] Show a country's relay pool
```

### Choose which nodes to re-pin

In Fixed Exit IP Manager choose option 2. Enter country codes or node IDs, such as
`US,CA` or `03,08`, or use `ALL,!FR,!US` to re-pin every installed node except France
and the US. The confirmation screen lists both selected and skipped nodes with their
current recorded IPs. Type `YES` to proceed or anything else to cancel. Selected nodes
may briefly disconnect and their IPs may change even if the prior exit was faster.
The action does not re-pin skipped nodes; it does not disable a separately enabled
optimizer or auto-heal, which can later change IPs. Selection is revalidated under the
operation lock, and a changed selected configuration aborts the action.

When you add a node the engine prints what it measured and what it pinned:

```
[*] Sampling 12 exits for DE ...
[*] DE: testing exit 1/3 (84.200.1.5; 3 x 1 MiB downloads)...
[*] DE: 84.200.1.5 median download 19.00 Mbps; latency 110 ms.
    exit IP           fingerprint   risk  lat    cw       relay
    84.200.1.5        AAAAAAAAAAAA  0     13ms   30000    CleanExit
[+] Fixed IP verified: 84.200.1.5  (CleanExit)
```

---

## How an exit is chosen

1. **Pool** — Onionoo (`type=relay&country=cc&running=true&flag=Exit`) returns every live exit of
   the country; `BadExit` relays are dropped, the rest cached for an hour.
2. **Sample** — the node bootstraps with `ExitNodes {cc}` and *N* (`PROBE_SAMPLES`, default 12)
   real requests are made, each with a random SOCKS credential so Tor opens a **fresh circuit**
   every time. Each sample gives an exit IP and a latency.
3. **Map** — the IP is resolved to its relay fingerprint through the pool (falls back to an
   Onionoo `search=<ip>` lookup if the geo databases disagree).
4. **Score** — higher is better:

   ```
   score = 70 - risk
           + consensus_weight / 8000        (capped at +25)
           + 10  if uptime > 72 h
           +  5  if uptime > 720 h
           - latency_ms / 25                (500 ms → -20)
   ```

   `risk` (0…100, lower is better) comes from:
   - **stopforumspam** `confidence`; a listing that also carries `torexit=1` costs only 30 % of it
     (every Tor exit is listed somewhere — that is expected), a listing without `torexit` costs 80 %;
   - `+10` when `frequency > 200`, `+25` for a DNSBL hit (`bl.spamcop.net`), `+5` when no source
     could be reached.
5. **Benchmark** — discard candidates above `RISK_MAX`. Test up to three of the highest
   preliminary scores by starting isolated Tor instances pinned to each fingerprint. Verify
   the IP before and after three 1 MiB downloads from Cloudflare, then rank by median
   download throughput (first-byte latency breaks ties). The shortlist may not include the
   fastest relay in the entire network, and actual application performance may vary. Pool
   mode can test up to four candidates when four pins are required. This can take several
   minutes and uses up to 9 MiB of test downloads per country with the default shortlist.
   If no candidate passes, fail without pinning an unmeasured exit; a re-pin restores the
   old configuration. A re-pin can briefly interrupt that node while testing.
6. **Pin** — the winner becomes `ExitNodes $FP` (plus `StrictNodes 1`), and *pool mode* adds the
   best relays from **different /24s** instead of siblings on one subnet.
7. **Verify** — three more requests must all return the pinned IP, otherwise the engine warns
   (`tor-geoipdb` missing is the usual cause).

State is stored in `/etc/tor/t_sin_nodes/state/node_<CC>_<port>.json`, so the pin survives
restarts, reboots and the cron healer.

### Auto-heal (every 30 min)

For each node: is the process alive → is the exit still the pinned IP → is the pinned relay still
`Running` in the consensus? Only if the relay is really dead does it re-pin, using the same
sample → score → pin pipeline (never a random restart).

---

## Settings

`/etc/tor/t_sin_nodes/settings.conf`, or `[9] → [4]`:

| Key | Default | Meaning |
|---|---|---|
| `PIN_MODE` | `fixed` | `fixed` = one relay, one IP. `pool` = 2–4 relays, IP rotates only among them |
| `PIN_POOL_SIZE` | `1` | number of pinned relays (forced to ≥ 2 in pool mode) |
| `PROBE_SAMPLES` | `12` | how many exits are sampled before choosing |
| `RISK_MAX` | `50` | maximum candidate risk accepted for the speed benchmark |
| `SOCKS_BIND` | `127.0.0.1` | changed only if the consumer of the SOCKS port is on another host |
| `MAX_CIRCUIT_DIRTINESS` | `43200` | how long a circuit may be reused; changing it does not guarantee a faster path |

### A note on `fixed` vs `pool`

A single pinned relay is a **single point of failure**: with `StrictNodes 1` Tor will use *only*
that relay, so if it disappears the node has no exit at all. The cron healer re-pins within 30
minutes, and you can also re-pin by hand (`--pin CC`). If you prefer to keep working through a
relay outage at the cost of a slightly less predictable IP, choose `pool` with 2–3 pins.

---

## Security

- `SocksPort` binds to **127.0.0.1** by default and uses `IsolateSOCKSAuth` so circuits stay
  isolated per client credential.
- If the consumer is remote, set `SOCKS_BIND` to the local interface **and** restrict the port with
  `iptables`/`ufw` to that one IP — the SOCKS port accepts arbitrary credentials by design, so an
  open port is an open proxy.
- `ClientUseIPv6 0` is written into every instance so IPv6 cannot escape the tunnel.
- The optional 3x-ui manager can change panel configuration. Review its confirmation screen
  and keep panel backups; legacy objects not tracked by the manager require separate review.

---

### Wiring the nodes into 3x-ui / Xray by hand

As an alternative to the optional 3x-ui API manager, `--xui` prints example manual wiring
for Xray. Verify the actual inbound tags before applying any routing rules:

```bash
sudo node-app --xui
```

```
 CC   port   outbound tag     inbound tag (replace)  socks port
 SG   9088   SG-socks         inbound-SG             23.111.15.127 (312ms)
```

```json
[ {"tag":"SG-socks","protocol":"socks",
   "settings":{"servers":[{"address":"127.0.0.1","port":9088}]}} ]
```

```json
[ {"type":"field","inboundTag":["inbound-SG"],"outboundTag":"SG-socks"} ]
```

Rules of thumb:

1. `address` is exactly `127.0.0.1`; the port goes into its **own** field (`9088`, never
   `127.0.0.19088`).
2. `inboundTag` must be the real tag of that inbound — the generator uses `inbound-<CC>` as a
   placeholder.
3. Xray must run on the **same host** as Tor. If it does not, change `SOCKS_BIND` and restrict the
   port in the firewall — a SOCKS port accepts any credentials, so an open one is an open proxy.
4. After `--pin <CC>`, reconnect the client (or restart Xray) so it stops reusing the old circuit.

---

## “check-host says one IP, ipleak says another” — why

That is the **same symptom** as before, and it means the node you are browsing through is still
unpinned (`ExitNodes {sg}`). Two different **Singapore** exits are perfectly normal for one
unpinned node:

| Where you looked | IP | What it actually is |
|---|---|---|
| engine table (`last_ip.txt`) | `23.111.15.127` | Tor relay `FEEDMESEYMOUR`, AS Leaseweb Singapore |
| check-host.net | `139.99.8.57` | Tor relay `DirtyMoney`, AS OVH Singapore |
| ipleak “WebRTC” row | e.g. `211.218.49.240` | **not Tor at all** (Korea Telecom) — a local WebRTC/DTLS leak from the app |

Both addresses are real Singapore Tor exits. Without a fingerprint pin Tor is free to use
**several circuits at the same time**, so different destinations (check-host, ipleak, Google, …)
can leave through different relays at the very same moment — and it also changes over time.

Fix and prove it on the server:

```bash
sudo node-app --doctor          # per node: FIXED / CHURNING / MISMATCH / BROKEN
sudo node-app --pin SG          # pin the best SG exit
sudo node-app --verify SG       # 5 fresh requests must all return one IP
```

```
CC   port   torrc              pinned/state IP   measured (unique)          verdict
SG   9088   ExitNodes {sg}     23.111.15.127     23.111.15.127 139.99.8.57  CHURNING
```

After `--pin SG` the same command must report `FIXED`; then check-host **and** ipleak both show
the pinned IP. If it still says `MISMATCH`, the usual causes are a missing `tor-geoipdb`, two
instances fighting for the same port (`ss -tlnp | grep 9088`), or a relay that just left the
consensus (run `--pin SG` again).

### Can the IP of a config be *any* IP?

No — the IP your client shows is the **exit** of the chain. For a Tor node you cannot choose an
arbitrary address; you can only pin **one of that country's real exits**, which is what
`--pin` does. Two honest caveats:

* Tor exits are shared by thousands of users, so some sites (Cloudflare, Google, Reddit) may block
  or CAPTCHA them no matter how clean the relay is. The scoring prefers relays with low
  stopforumspam/DNSBL risk, but it cannot make a Tor exit look like a residential IP.
* If you need an IP that websites trust completely, a Tor exit is the wrong tool — use a real
  residential/datacenter proxy (`--provider manual`-style setups) for that country instead.

### WebRTC / IPv6 leaks are not the exit

A row like `WebRTC: 211.218.49.240` comes from the browser talking DTLS **locally**, not through
the tunnel. Disable WebRTC in the client (or use a client that never enables it) — pinning cannot
fix it. `ClientUseIPv6 0` is already written into every torrc so IPv6 cannot escape the tunnel.

---

## Support

Telegram: https://t.me/tor_automate

### Donate
USDT (BEP20): `0xB637Be81e7ED32738A850bA6774466FC430E8eAA`
Tron (TRC20): `TX1eFkxRNrjJabHpCJLQJuaWoXHmAgitcX`

## License

MIT License

Copyright (c) 2026 petrovveaceslav43-pixel

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

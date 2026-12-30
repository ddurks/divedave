# divedave-leaderboard

Global top-10 leaderboard for Dive Dave challenge mode, split by platform
(web vs iOS). One zero-dependency Node.js Lambda behind a public Lambda
Function URL, one on-demand DynamoDB table. Nothing bills at idle; expected
cost at real traffic is ~$0/month.

## Architecture

```
divedave.drawvid.com (web game)     iOS app
        │ fetch()                      │ URLSession
        ▼                              ▼
https://divedave-leaderboard.drawvid.com
        │  (Route53 alias → CloudFront E36ORHO56VI4HX, *.drawvid.com cert)
        ▼
https://<id>.lambda-url.us-east-1.on.aws
        │
   Lambda "divedave-leaderboard"
     GET  /       → leaderboard HTML page
     GET  /top    → top 10 per platform (JSON)
     POST /score  → validated, signed submission
     POST /report → flags a name on the board, emails the owner
        │
   DynamoDB "divedave-leaderboard" (on-demand)
```

- The Lambda serves the leaderboard page itself, so the game's S3 bucket and
  CloudFront distribution are untouched.
- The table holds **at most 10 rows per platform** — every accepted submission
  prunes anything beyond the top 10.
- Rate-limit counters live in the same table under `pk = "rl#<ip>"` and are
  swept by DynamoDB TTL (`expires` attribute).

## Data model

| Attr  | Type | Content                                              |
|-------|------|------------------------------------------------------|
| `pk`  | S    | `"web"` or `"ios"` (or `"rl#<ip>"` for rate limits)  |
| `sk`  | S    | `<score zero-padded to 6>#<epoch-ms>#<random>` — lexicographic order = score order |
| `name`| S    | display name, 1–10 chars                             |
| `score`| N   | the submitted score                                  |
| `ts`  | N    | submission time, epoch seconds                       |

## API

`GET /top` →

```json
{ "web": [ { "name": "DAVE", "score": 812, "ts": 1753207000 } ], "ios": [] }
```

`POST /score` body:

```json
{ "platform": "web", "name": "DAVE", "score": 812, "streak": 40, "ts": 1753207000, "sig": "<hex>" }
```

`sig = sha256("<platform>|<name>|<score>|<streak>|<ts>|<secret>")` (hex).

Responses: `{ "ok": true, "rank": 3 }`, or `{ "ok": false, "error": "..." }`
with errors `bad_json | bad_platform | bad_name | blocked_name | bad_streak | bad_score |
bad_timestamp | bad_signature | rate_limited | below_top_10 | not_found`.

`POST /report` body: `{ "platform": "web", "name": "DAVE", "score": 812 }`.
The name must be on the board (`not_on_board` otherwise). The first report of an
entry is saved under `pk = "report"` and emailed through the SNS topic
`divedave-leaderboard-reports`, with the command that removes it. Limited to 5
reports per IP (per /64 for IPv6) per UTC day, and to 20 report emails per day
across everyone, which holds even if the IP is faked. Set the address once with
`REPORT_EMAIL=... ./deploy.sh`.

## Anti-cheat guards (proportionate, not bulletproof)

1. Plausibility: `1 ≤ streak ≤ 500`, `1 ≤ score ≤ streak × 30` (30 = the hard
   per-dive max: 3 judges × 10).
2. Only scores beating the current top-10 floor are stored.
3. Request signing with a shared secret + a ±5-minute timestamp window
   (blocks replay and drive-by `curl`). The secret ships in the public web
   bundle, so this is a deterrent, not real auth.
4. Per-IP rate limit: 10 submissions/hour, tracked in DynamoDB. The IP is
   the `x-viewer-ip` header set by the CloudFront function `viewer-ip.js`; a
   request straight to the function URL can fake it.
5. Reserved Lambda concurrency of 10 caps worst-case throughput and cost
   (kept above one page view's ~7 parallel requests; CloudFront edge-caches
   the static assets so most never reach Lambda).

Names are checked by `lambda/blocklist.mjs`: the `obscenity` npm package plus our
own words and disguised-spelling check.

Junk that slips through is deleted by hand in the DynamoDB console (table
`divedave-leaderboard`, partition `web` or `ios`). If the secret leaks into
active abuse, rotate it: change it in `deploy.sh` + both game `Constants`
files, redeploy all three.

## Deploy

```sh
./deploy.sh
```

Idempotent: creates the table, role, function, and function URL on first run;
re-runs just update the code. Needs npm and AWS CLI ≥ 2.28 (Oct 2025): function URLs
now require a second resource-policy statement (`lambda:InvokeFunction`
scoped via `--invoked-via-function-url`) or every request 403s.

Both games point at the stable custom domain via `LEADERBOARD_URL`
(`divedave-web/src/util/Constants.js`) and `Game.leaderboardURL`
(`divedave-ios/divedave Shared/Util/Constants.swift`). An empty URL constant
disables all leaderboard features in the games.

## Custom domain

`https://divedave-leaderboard.drawvid.com` is a Route53 alias (zone
`Z6OEJ6TI3FSOM`, A + AAAA) to CloudFront distribution `E36ORHO56VI4HX`,
which fronts the raw function URL as its origin. It reuses the existing
`*.drawvid.com` ACM cert, caching disabled, managed origin-request policy
`AllViewerExceptHostHeader` (forwards `Origin`, so the function URL's CORS
config still governs browser access). Created one-off via CLI 2026-07-22 —
not managed by `deploy.sh`. The same goes for its viewer-request function
`divedave-viewer-ip` (source: `viewer-ip.js`).

If the function URL is ever deleted/recreated (its random hostname changes),
update the distribution's origin domain; the games never need to change.

## Smoke tests

```sh
URL="https://divedave-leaderboard.drawvid.com"

curl "$URL/top"

# Valid signed submission (bash):
SECRET="<the shared secret>"
TS=$(date +%s)
SIG=$(printf 'web|DAVE|30|1|%s|%s' "$TS" "$SECRET" | shasum -a 256 | cut -d' ' -f1)
curl -X POST "$URL/score" -H 'content-type: application/json' \
  -d "{\"platform\":\"web\",\"name\":\"DAVE\",\"score\":30,\"streak\":1,\"ts\":$TS,\"sig\":\"$SIG\"}"

# Should be rejected (score exceeds streak × 30):
SIG=$(printf 'web|DAVE|999|1|%s|%s' "$TS" "$SECRET" | shasum -a 256 | cut -d' ' -f1)
curl -X POST "$URL/score" -H 'content-type: application/json' \
  -d "{\"platform\":\"web\",\"name\":\"DAVE\",\"score\":999,\"streak\":1,\"ts\":$TS,\"sig\":\"$SIG\"}"

open "$URL/"
```

## Client behavior (both games, kept at parity)

- Fetch `/top` once on first load of the main menu (retried on a later menu
  visit only if the first fetch failed).
- Re-fetch immediately when a run sets a new personal high score, so the
  qualification check at the end of the run uses fresh data.
- On a failed challenge dive, if the run's score beats the cached top-10
  floor for the platform, prompt for a name (prefilled from the last one
  used; skippable). "submitting..." shows until the server answers. A blocked
  name re-opens the prompt with "TRY ANOTHER NAME"; any other failed
  submit shows "score not saved".
- Tapping a name on the leaderboard asks "report name?"; tapping it again sends
  the report.
- Arcade runs never submit — the leaderboard is challenge scores only.

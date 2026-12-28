# AIGPI Bill Watch: developer guide

Bill Watch screens Montana bill drafts (LCs) and bills for tribal interests and tribal consultation, and publishes the results as a static web app on GitHub Pages. A Python pipeline does the work on a schedule in GitHub Actions. Supabase stores the things people enter: reviews, MAIC notes, the watchlist, and sign-ins.

Repository: `um-aigpi/MTBillTracker`. App: https://um-aigpi.github.io/MTBillTracker/

## How data flows

```
Bill Explorer (bearbeta.legmt.gov)          Supabase (reviews, notes, people)
        │  legmt.py                               ▲              │
        ▼                                         │ browser      │ pull_reviews()
billwatch.py ──► data/billwatch.db (SQLite) ◄─────┼──────────────┘
        │  analysis.py screens each text          │
        ▼                                         │
docs/feed-YYYY.json + sessions.json + config.js ──► docs/index.html (GitHub Pages)
```

Every 2 hours `.github/workflows/billwatch.yml` runs `python billwatch.py run`. In order, it:

1. Reads any CSV dropped in `data/inbox/`.
2. Syncs the current session from Bill Explorer and downloads new texts, fiscal notes and amendments.
3. Pulls review decisions from Supabase.
4. Checks for sign-up requests waiting for an admin, and opens or closes a GitHub issue.
5. Builds the digest and writes the feed.
6. Commits the database and `docs/` back to the repo, which republishes the Pages site.

## Root files

| File | Purpose |
|---|---|
| `billwatch.py` | The pipeline and its command line. Commands: `init`, `sync`, `backfill`, `ingest-csv`, `reviews`, `requests`, `screen`, `digest`, `feed`, `report`, `serve`, `run`. It owns the SQLite schema and migrations, stores document text zlib-compressed (`pack` and `unpack`), records changes between versions, matches MAIC members by name (`maic_member_roles`), and exports the feed (`export_feed`, `slim`). `check_access_requests` gets the number of waiting requests from Supabase and manages the GitHub issue. Email and push alerts are still in the code but are turned off in config. |
| `webpush.py` | Sends app alerts with the Web Push standards (RFC 8291 encryption, RFC 8292 VAPID), using only the `cryptography` package. Also makes the VAPID key pair (`python billwatch.py vapid-keys`). |
| `analysis.py` | The screening logic. `Analyzer.analyze()` returns a result with these parts: tribal-interest level and score, signals, consultation finding (present, notice only, absent, unknown) with the quoted evidence, MCA sections, Pathways tags, MAIC priority tags, and the `gap` flag. `clean_text` strips line numbers from the official text. For flagged items, `_add_quotes` adds `quotes` to each signal: where each term was found (title, official subject, or the sentence in the text, trimmed to about 240 characters around the term; two places per direct term, at most four per signal), using the same rule that matched, so exclusions such as "indigenous to" or "reservation of rights" hold. The app shows them under Why it was flagged with the term highlighted. `compare_versions` and `compare_fiscal` produce the "What changed" summaries. |
| `legmt.py` | Client for the Bill Explorer backend. It reads current sessions through `/bills/v1` and `/docs/v1`, and past sessions back to 1999 through `/archive/v1`. It also builds explorer links and pulls text out of PDFs (`pdf_to_text`). |
| `config.yaml` | Everything you edit without touching code. It holds the session id, per-run limits, tribal-interest term lists, consultation terms, Pathways, the MAIC members and priorities, Supabase URL and publishable key, `notify_github` (the admins to assign on sign-up issues), `app_url`, and the email and push settings (off). |
| `requirements.txt` | Python packages: requests, PyYAML, pypdf. |
| `README.md` | Setup and operation for admins: GitHub Pages, Actions, Supabase, sign-in, keywords. |
| `DEVELOPERS.md` | This file. |
| `.gitignore` | Keeps local caches and virtual environments out of the repo. |

## `.github/workflows/`

| File | Purpose |
|---|---|
| `billwatch.yml` | Main job. Runs every 2 hours (keep `CHECK_EVERY` in `docs/index.html` in step), on manual run (task `run`, `backfill` or `rescreen`, with an optional year), and on pushes to `data/inbox/**` or `config.yaml`. Needs `contents: write` to commit and `issues: write` for sign-up issues. |
| `access-requests.yml` | Hourly job that runs only `python billwatch.py requests`. Admins hear about sign-ups within about an hour without waiting for the 4-hour sync. It reads nothing but a count. |

## `data/`

| Path | Purpose |
|---|---|
| `billwatch.db` | The SQLite database, committed by the workflow. **Never upload over it by hand**; it holds all synced history. |
| `inbox/` | Drop a Bill Explorer or LegiScan CSV here and push. The next run ingests it and moves it to `inbox/processed/`. |

Tables in `billwatch.db`:

| Table | Holds |
|---|---|
| `items` | One row per LC or bill per session: title, numbers, requester, by request of, sponsor, subjects, status, history, link, first seen, last changed. |
| `docs` | Every downloaded document (text versions, fiscal notes, amendments), with compressed text. |
| `analysis` | The latest screening result per item: tags, MAIC tags, tribal level and score, signals, consultation and evidence, MCA sections, basis, gap. |
| `changes` | Summaries of what changed between versions and fiscal notes. |
| `reviews` | AIGPI review decisions copied from Supabase. |
| `calendar` | Hearing dates (LegiScan, when a key is set). |
| `events` | The change log that feeds "New since your last visit" and the digest. |
| `meta` | Bookkeeping: backfill progress, last runs, and other state. |

## `docs/` (the published site)

| Path | Purpose |
|---|---|
| `index.html` | The whole app in one file: the views (Needs attention, Tribal interests, AIGPI tracking, MAIC, Review queue, Pathways, All bills) shown in three labeled groups (`TAB_GROUPS`), search, a Filters panel (session and topic), an account menu, bill details, sign-in (password, create account, forgot-password code), access requests, the People page for admins, the MAIC watchlist and notes, and the review form. It talks to Supabase directly from the browser using the publishable key. Row-level security decides what each role can do. |
| `faq.html` | FAQ and glossary for tribal legislators, MAIC, AIGPI and the public. |
| `participate.html` | "Watch and take part": three steps (find the hearing, watch live, speak up) linking to the Legislature's official sites, plus testimony tips and a Share button. Bill links open it as `participate.html?bill=HB%20101&title=…&link=…` so the page names that bill. It only accepts a `link` that points to bills.legmt.gov. |
| `sw.js` | Service worker for offline use and installing to the home screen. **Bump `CACHE` (now `billwatch-v30`) whenever `index.html`, `faq.html` or `participate.html` changes**, so phones load the new version. |
| `manifest.webmanifest` | App name, colors and icons for installing to the home screen. |
| `brand/`, `icons/` | AIGPI logo, emblem, and app icons. |
| `legislators.json` | Generated each sync: legislators' names as Bill Explorer spells them, used to suggest names when an admin adds a MAIC member. |
| `config.js` | Generated from `config.yaml`: Supabase URL and key, Pathways and MAIC lists. **Generated; don't edit.** |
| `sessions.json` | Generated list of sessions available in the session menu. |
| `feed-YYYY.json` | Generated, one per session: every item, with full detail for flagged items and a slim record for the rest. |

## `supabase/` (run in the Supabase SQL editor, in order)

| File | Purpose |
|---|---|
| `schema.sql` | First install. Creates `reviews`, `review_notes`, `review_history`, the reviewer list, and grants. |
| `upgrade-v2.sql` | Adds roles: the `people` table (admin, reviewer, maic), seeds the first admin, and adds `maic_watch` and `maic_notes` (public or private) with row-level security, plus `keep_an_admin` so the last admin can't be removed. |
| `upgrade-v3.sql` | Password sign-in. Binds `people` to `auth.users` by `user_id`. Adds `my_role()` and the `access_requests` table, `approve_request()`, and `pending_access_requests()`, which returns only a count, for the GitHub notice. |

| `upgrade-v10.sql` | Adds the review value `indirect` (Indirect implications); `aigpi_tracking` is true for direct and indirect. Existing reviews are kept. |
| `upgrade-v9.sql` | Gives the Secret key (service_role) read access to the tables the alert sender reads. |
| `upgrade-v8.sql` | Advocate requests must record agreement to the Advocate pledge (`commitment_agreed`, server-stamped `agreed_at`). |
| `upgrade-v7.sql` | App alerts: `alert_prefs` (each person's choices) and `push_subscriptions` (their devices), each readable and changeable only by its owner; `register_push()` adds a device for approved people only; removing someone from `people` removes their alerts. |
| `upgrade-v6.sql` | The advocate (view only) role: `is_advocate()`, read access to the MAIC watchlist, AIGPI internal notes, and review history; approvals allow it. Advocates pass no write policy. |
| `upgrade-v5.sql` | The MAIC member list (`maic_members`): anyone can read it, only admins can change it. Seeded with the 2027 members. |
| `upgrade-v4.sql` | Security hardening: records the one-time email linking as done, so unverified accounts are never linked by email; stops an approval from moving an existing person's access to a different account; adds size limits on notes and requests. |

All the scripts can be run again safely.

Key functions: `my_role()`, `is_reviewer()`, `is_admin()`, `is_maic()`, `is_advocate()`, `approve_request(req_user, new_role)`, `pending_access_requests()`.

## `tests/`

| File | Purpose |
|---|---|
| `test_offline.py` | End-to-end test against a fake Bill Explorer: sync, screening, consultation removed by amendment, fiscal changes, MAIC member and priority matching, the all-bills feed, and a 2019 archive session. Run with `python tests/test_offline.py`; it needs no network. |
| `test_alerts.py` | Alerts: who gets what, message shape, and the whole send step against a fake Supabase and push service (real encryption). Run with `python tests/test_alerts.py`. |
| `sample_hb21.txt` | Sample bill text used by the test. |

## Common changes

- **Add or remove keywords, Pathways, or MAIC members and priorities.** Edit `config.yaml` and push. The workflow runs on that push. Run the workflow with task `rescreen` to apply the changes to past items.
- **Change the app.** Edit `docs/index.html`, bump `CACHE` in `docs/sw.js`, and push.
- **Add a session year.** Run the workflow with task `backfill` and the year.
- **Change who can do what.** Write a new `supabase/upgrade-vN.sql`, and keep the row-level security policies and grants together.
- **Run locally.** Run `pip install -r requirements.txt`, then `python billwatch.py run`, then `python billwatch.py serve`.

## Security notes

- Everything a visitor or user types is shown through `esc()`, and links pass through `safeUrl()`, which accepts only `https:` links. Keep that pattern when adding features; never put unescaped text into `innerHTML`.
- Each page has a Content Security Policy: scripts load only from the site and cdn.jsdelivr.net, and the app talks only to `*.supabase.co`. If you move Supabase to a custom domain, add it to `connect-src` in `docs/index.html`.
- The publishable Supabase key is meant to be public. Row-level security protects the data. Never put the secret or service_role key in the repo or in `config.yaml`.
- Email addresses on new accounts aren't verified while Confirm email is off. Access comes only from an admin approval, so admins should confirm who they're approving.
- The Python pipeline uses parameterized SQL; column names in its SQL come from the code, never from outside data.

## MAIC members, links and exports (app details)

- **MAIC members** live in the Supabase table `maic_members`, edited on the People page by admins. The app reads the list on every visit and matches it against each bill's sponsor, requester, and "by request of" names in the browser (`memberRoles`). Every word of a member's name (or another spelling) must appear in one person's name; hyphenated names stay whole. The pipeline uses the same list and rules (`load_maic_members`, `maic_member_roles`) for the feed and digest, and falls back to `config.yaml` if Supabase isn't set up.
- **Bill text links** add `?open_tab=bill` (bills and past sessions) or `?open_tab=lctext` (drafts) to the Bill Explorer address, which opens that tab (`textTabUrl`).
- **Exports** are built in the browser from what the signed-in person can already see: the current tab with its topic, search, and member filters. "Download spreadsheet" writes a CSV, with cells that start with `=`, `+`, `-`, or `@` prefixed so spreadsheets don't run them as formulas. "Print or save as PDF" fills `#print-area` and prints it; it stops at 400 bills. AIGPI internal notes are fetched only for reviewers at export time.
- **Long tables**: Supabase returns at most 1,000 rows per request, so `fetchAll` reads reviews, notes, and the watchlist a page at a time.

## App alerts

1. Every change is an `events` row with a `kind`. `ALERT_GROUPS` (in both `billwatch.py` and `index.html`) puts each kind in one of five groups: flagged, consultation, hearing, moves, aigpi.
2. After each update, `send_app_alerts` reads the events since the last run (`meta.alerts_last_event`), then reads devices, people, alert choices, and the MAIC watchlist from Supabase with `SUPABASE_SECRET_KEY`, which bypasses row-level security and lives only in GitHub secrets.
3. `plan_alerts` decides who hears about what: a change is sent when its group is one the person ticked **and** the bill is on the watchlist, is by a MAIC member they chose, or is flagged (if they chose flagged bills). Only people with an approved role get alerts.
4. `alert_messages` makes up to three notifications per person, or one summary; `webpush.send` encrypts and sends each. Devices the push service reports gone (404/410) are deleted. Logs print counts only, because Actions logs are public.
5. `send_test_alert` (workflow task `test-alert`) sends a test to admins' devices only and logs each failure's status code with a fix.
6. `sw.js` shows the notification and opens the link on tap; it only ever opens a page inside Bill Watch. The app's Alerts list (`recentAlerts`) applies the same rules to the last 14 days of the feed.

## Tribal implications (screening)

`tribal_interests.implications` in `config.yaml` lists four areas (ILS definition): treaty rights; culture, lands, access; ability to govern or serve; health, safety, welfare. A match in the title or subjects, or at least `implications_text_hits` mentions in the text, adds `weights.implications` (4), so the bill is at least "possible" on its own. A term counted here isn't counted again as an agency/program term. Re-screening after a rules change records new flags as `rescreen_flagged` / `rescreen_gap` events: they show in a bill's activity but don't send alerts or fill the Alerts list, because the bill itself didn't change.

## Direct and indirect implications

`isIndirect(i)` in `index.html`: an AIGPI review decides when there is one (`confirmed` = direct, `indirect`); otherwise a flagged bill is direct when its signals include Direct Tribal terms, Official subject, or Amends Tribal-related law, and indirect when flagged only through Tribal implications, geography, or programs. Needs attention, Tribal interests, AIGPI tracking, and the Review queue sort direct bills first with a heading over each group; Filters → "Direct implications only" hides the indirect ones. Exports include a "Direct or indirect" column.

**List order.** `filtered()` sorts by: no longer moving last (`isDropped`: status says died, withdrawn, canceled, tabled, failed, vetoed, or missed deadline, unless it was taken from the table or a veto was overridden), then direct before indirect in the review tabs, then the person's **Sort** choice (`state.sort`, saved in localStorage as `bw-sort`): `date` (default) uses `nextUp(i)`, the soonest of any hearing or any Bill Explorer status dated today or later, or a date written in a "scheduled/hearing/reading" status such as "1/20"; undated bills follow in `byNumber` order (HB, SB, HJ, SJ, HR, SR, then LC drafts). `number` and `recent` (the feed's old newest-change order) are the other choices. Filters → "Hide bills that died or were withdrawn" (`bw-hide-dropped`). The feed itself is still written newest-change first; the app does the sorting, so no pipeline change was needed. The "Coming up" box and the CSV "Next date" column use the same `nextUp`.


**December 2026 rule changes.** 5-11-210 is no longer a Tribal-related law area (it's the general rule for interim committee reviews). Nation names (Blackfeet, Crow, Salish, Fort Belknap, Assiniboine, Sioux, Northern Cheyenne, Rocky Boy's, Chippewa Cree, Little Shell, and others) are direct terms; towns, hub cities, and counties stay geography. Direct terms no longer match "indigenous to", "reservation of" or a water reservation, or bare "sovereign" (state sovereign immunity); they match Tribal sovereignty and sovereign nations. A "none" rating from the title alone shows as "Title only, no text yet" (`levelLabel`). The page shows the last update time and the check interval under the title, and marks it when it's more than three intervals old.

**Review queue reading order.** `readTier(i)` puts the queue in four groups: 1 = direct with no consultation provision (`gap` or consultation removed) or AIGPI-confirmed and amended since; 2 = other direct; 3 = indirect with two or more signals (non-implication signals plus each implication area); 4 = indirect with one. Within a group, the Sort choice applies (soonest hearing or reading by default). Dates within `SOON_DAYS` (14) are marked on the Next line.

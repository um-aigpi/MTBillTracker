# AIGPI Bill Watch

A project of the American Indian Governance and Policy Institute (AIGPI), University of Montana.

Screens every Montana LC draft and bill for **tribal interests** and **tribal consultation**, tags each with **AIGPI Pathways** areas, tracks what amendments change, and gives AIGPI reviewers a place to confirm what goes on the public tracker for the Montana American Indian Caucus.

## What it does

**Collects** from Bill Explorer's own data service (the same one bills.legmt.gov uses): every draft request with its requester, by-request-of, status, and official subjects; draft text once posted; every bill version; fiscal notes; amendments. The Bill Explorer CSV export still works as a fallback.

**Screens** each item three ways (all term lists live in `config.yaml`):

| Result | How |
|---|---|
| **Tribal interests**: likely, possible, or none | Points from: direct tribal terms; Bill Explorer's "Indians" subject code; amending a tribal-related section of the MCA (IEFA, ICWA, water compacts, Hanna's Act, state-tribal relations, and more); geography (reservations, nations, hub cities Missoula, Great Falls, Billings, nearby counties); and, only alongside another signal, creating or changing an agency program, board, rule, or grant, or being requested by an agency. |
| **Consultation provision**: present, notice only, absent, or unknown | Read sentence by sentence. "Consult with tribes," state-tribal agreements, tribal seats on a board count. The standard "send a copy of [this act] to each tribal government" counts as **notice only**, not consultation. |
| **Pathways tags** | Tribal consultation; substance misuse and mental health; housing; education; economic development and tourism; law enforcement and criminal justice; health care; water; child welfare and foster care. |

**The key flag** is *tribal interests likely or possible, but no consultation provision*. Those land in **Needs attention**.

**Tracks amendments.** Each new version is compared with the last: language added and removed, flags gained or lost, MCA sections added or dropped, and whether consultation language was removed (a priority alert). Revised fiscal notes show which dollar figures changed.

**AIGPI review.** Reviewers sign in on the app with an email link, then mark each item *confirmed*, *not implicated*, or *not yet reviewed*, and record whether the text has a consultation provision (yes, partial, no). Confirmed items get the **AIGPI tracking** flag. Items amended after review show *Amended since AIGPI review* and return to the queue. Public notes show to everyone; internal notes are reviewers only. Every change is logged.

**Publishes** everything to the app (public, per your choice): views for Needs attention, Tribal interests, AIGPI tracking, Review queue (reviewers only), Pathways, MAIC, and All bills, plus a session picker (2027 and any past years you load), Pathways filter, and search. The numbers on the view buttons count what that view would show with your current Pathways and search filters.

## Setup

### 1. GitHub (runs everything, free)
1. Create a repository and upload this folder, including the hidden `.github` folder and `data/billwatch.db`.
2. **Settings → Actions → General → Workflow permissions:** Read and write.
3. **Settings → Pages:** deploy from branch `main`, folder `/docs`. The app is at `https://<user>.github.io/<repo>/`.
4. **Settings → Secrets and variables → Actions:** add `SUPABASE_SECRET_KEY` and `VAPID_PRIVATE_KEY` for app alerts (see **App alerts** below). `LEGISCAN_API_KEY` is optional now.
5. **Actions → Bill Watch → Run workflow → run.** The first run loads all current drafts as a baseline (no alert flood) and fetches posted text, up to 600 items per run; the rest come in on the next runs.

### 2. Past sessions (1999 to 2025)
**Actions → Bill Watch → Run workflow**, choose **backfill**, and type the year (any regular session: 2025, 2023, 2021 ... 1999). It reads the final text of every bill that year, then the full version history of those with tribal interests, so you can see where consultation language was added or stripped. Each year shows up in the app's session picker and in the review queue.

A year can take an hour or two. Each run handles up to 1,500 bills; if the log ends with "bills still to do," run the same year again and it picks up where it stopped. To keep the database small, text is kept only for bills with tribal interests. Sessions before 2025 come from the Legislature's archive, so requester names there are as the archive lists them. Special sessions: `python billwatch.py backfill --session 20172` (2017 special).

### 3. Sign-in for AIGPI and MAIC (Supabase, free tier)
People sign in with email and password, so everyday sign-in sends no email and isn't held to Supabase's email limit. Access is granted by an admin, inside the app.

1. Create a project at supabase.com.
2. **SQL Editor → New query:** run `supabase/schema.sql`, then `supabase/upgrade-v2.sql` (check its FIRST ADMIN email), then `supabase/upgrade-v3.sql`, `supabase/upgrade-v4.sql`, `supabase/upgrade-v5.sql`, `supabase/upgrade-v6.sql`, `supabase/upgrade-v7.sql`, and `supabase/upgrade-v8.sql`.
3. **Authentication → Sign In / Providers → Email:** keep Email on, and turn **Confirm email** off. (Access still needs an admin's approval, so an unconfirmed address gets nothing.)
4. **Authentication → URL Configuration:** set Site URL to the app URL, and add it under Redirect URLs.
5. **Forgot password?** emails a one-time sign-in link; opening it takes the person to choose a new password. (Editing the email template needs your own email (SMTP) settings in Supabase; the default link works without it.)
6. Click **Connect** at the top of the project (or **Settings → API Keys**) and copy the **Project URL** and the **publishable key** (starts with `sb_publishable_`) into `config.yaml` under `review:`. Never use the secret key here.
7. Commit.

**The first admin** must have signed in once before `upgrade-v3.sql` runs (an earlier emailed-link sign-in counts), so the script can link the admin row to that account. If **People** doesn't appear, sign in, then run `upgrade-v3.sql` again. To set a password on an account that only used emailed links, choose **Forgot password?**

**MAIC members:** on **People → MAIC members**, admins add or remove legislators and can pause someone without removing them. Bills those legislators sponsor or requested appear in the MAIC tab, with a menu to pick one member. Changes show right away; nothing in the code or `config.yaml` needs editing. Type names as Bill Explorer spells them (the box suggests names); if a member shows 0 bills, check the spelling or add another spelling.

**Roles:** admin (everything, plus People), reviewer (AIGPI reviews and internal notes), MAIC member (watchlist and MAIC notes), and advocate (view only: print and export, the MAIC watchlist, the review queue and AIGPI internal notes; no private MAIC notes and no changes).

**Exports:** signed-in people can print a tab (or save it as a PDF) or download it as a spreadsheet, with the notes they're allowed to see.

**Getting access:** a person chooses **Create account**, then **Request access** as a MAIC member or AIGPI reviewer. Within about an hour, the **Access requests** workflow opens a GitHub issue, "Bill Watch: access requests waiting (N)", assigned to the GitHub users under `review: notify_github` in `config.yaml`, and GitHub emails them. The issue gives only a count, never names or emails, because the repo is public, and it closes itself when nothing is waiting. Admins should also **Watch** the repo (Custom → Issues) so they get the email even when they aren't assigned. An admin opens **People** (it shows how many are waiting), checks the request is real, picks the role, and approves. Admins can change roles or remove people there too.

| Role | Can |
|---|---|
| AIGPI admin | Review bills; approve requests, change roles, remove people |
| AIGPI reviewer | Review bills; read MAIC private notes and the watchlist |
| MAIC member | Add bills to the MAIC watchlist; write MAIC notes, public or private (MAIC + AIGPI) |

### MAIC tab
List MAIC members and MAIC priority areas under `maic:` in `config.yaml`. The MAIC tab shows bills those members sponsor or requested, bills matching the priorities, and the MAIC watchlist. Pathways stays separate: it is the shared MAIC and tribal leaders' policy lens.

### 4. Phones
Open the app URL and choose **Add to Home Screen**.

### 5. App alerts (notifications)
Signed-in people with approved access can get a notification on their phone or computer when a bill they follow changes. They turn it on and choose what to hear about under their name → **Alerts**. The same choices drive an **Alerts** list in the app, so a dismissed notification isn't lost.

One-time setup:
1. In Supabase → SQL Editor, run `supabase/upgrade-v7.sql`.
2. On your computer, in the project folder: `pip install -r requirements.txt`, then `python webpush.py` (needs only `webpush.py` and the `cryptography` package). It prints two keys.
3. Put the **public** key in `config.yaml` under `alerts: vapid_public_key:` and commit it.
4. In GitHub → Settings → Secrets and variables → Actions, add:
   - `VAPID_PRIVATE_KEY`: the **private** key from step 2.
   - `SUPABASE_SECRET_KEY`: Supabase → Project settings → API keys → **Secret keys** (starts with `sb_secret_`).
   Never put either secret in `config.yaml`, the app, or a chat. If one leaks, make new ones (people then turn alerts on again).
5. Run the **Bill Watch** workflow. The first run records a starting point; alerts begin with the next change.
6. To check a phone right away, turn on notifications there (Bill Watch → your name → **Alerts**), then run the **Bill Watch** workflow with task **test-alert**. Every admin device with notifications on gets "Test from Bill Watch". If one doesn't, the run's log says why and what to do.

Notifications go out after each 4-hour update. Three or fewer changed bills arrive as one notification each; more arrive as one summary that opens the Alerts list. On iPhone and iPad, people must first add Bill Watch to the Home Screen. Notifications show only public information (bill number, title, what changed), never private notes. Signing out turns alerts off on that device, and removing someone's access stops their alerts.

## On your own computer
```
python -m pip install -r requirements.txt
python billwatch.py sync            # pull 2027 drafts and text
python billwatch.py serve           # open the app at http://localhost:8000
python billwatch.py report          # every flagged item to a CSV for Excel
```
Other commands: `backfill --year 2023`, `ingest-csv FILE.csv`, `reviews`, `screen`, `digest`, `feed`, `run`.

## Tuning
Edit term lists in `config.yaml` and commit; the workflow re-scores everything. The MCA list under `amended_law_areas` is a starter set for AIGPI to verify and extend. Err toward catching too much: a missed bill costs more than an extra item in the queue.

## Known limits
- Bill Explorer's data service is public but undocumented. If the Legislature changes or blocks it, the run log says so; `legmt.py` is the one file to update, and the CSV export keeps working meanwhile.
- Screening reads words, not intent. It nominates; AIGPI decides.
- Scanned PDFs without a text layer can't be read and will screen on title only.
- When you edit `docs/index.html`, change the `CACHE` name in `docs/sw.js` so phones load the new version.

## Branding
The app uses the AIGPI logo (`docs/brand/`) and palette: maroon `#663040`, copper `#c08040`, stone `#d3ccc4`. Colors are set as variables at the top of `docs/index.html`. Home-screen icons in `docs/icons/` use the logo's beadwork emblem. To swap in a new logo, replace `docs/brand/aigpi-logo.png` (1200 px wide) and `aigpi-logo-600.png`, then change `CACHE` in `docs/sw.js`.

See `DEVELOPERS.md` for what every file does.

## Tests
`python tests/test_offline.py` runs the whole pipeline against a stand-in Bill Explorer (needs `reportlab`).

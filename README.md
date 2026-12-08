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
| **Pathways tags** | Tribal consultation; substance misuse and mental health; housing; education; economic development and tourism; law enforcement and criminal justice. |

**The key flag** is *tribal interests likely or possible, but no consultation provision*. Those land in **Needs attention**.

**Tracks amendments.** Each new version is compared with the last: language added and removed, flags gained or lost, MCA sections added or dropped, and whether consultation language was removed (a priority alert). Revised fiscal notes show which dollar figures changed.

**AIGPI review.** Reviewers sign in on the app with an email link, then mark each item *confirmed*, *not implicated*, or *not yet reviewed*, and record whether the text has a consultation provision (yes, partial, no). Confirmed items get the **AIGPI tracking** flag. Items amended after review show *Amended since AIGPI review* and return to the queue. Public notes show to everyone; internal notes are reviewers only. Every change is logged.

**Publishes** everything to the app (public, per your choice): views for Needs attention, Tribal interests, AIGPI tracking, Review queue (reviewers only), and All Pathways, plus a session picker (2027 and any past years you load), Pathways filter, and search. The numbers on the view buttons count what that view would show with your current Pathways and search filters.

## Known limits
- Bill Explorer's data service is public but undocumented. If the Legislature changes or blocks it, the run log says so; `legmt.py` is the one file to update, and the CSV export keeps working meanwhile.
- Screening reads words, not intent. It nominates; AIGPI decides.
- Scanned PDFs without a text layer can't be read and will screen on title only.



## Tests
`python tests/test_offline.py` runs the whole pipeline against a stand-in Bill Explorer (needs `reportlab`).

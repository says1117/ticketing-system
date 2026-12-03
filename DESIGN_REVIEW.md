# Ticketing: design review brief

For an agent whose job is to **critique this design, find the holes, and
refactor toward smaller, more readable code with the same behavior or
better**. It describes the system as built, the behavior that must not
change, the source material in the Limbitless repo, and a list of suspected
problems to verify and fix.

Treat every item in section 5 as a hypothesis. Read the code and confirm the
problem before you change anything. If an item is wrong, say so and skip it.

Read first: `README.md` (data model, stock rules, permissions) and
`HANDOFF.md` sections 2 and 10 (decisions the owner already made).

---

## 1. Ground rules for the refactor

- **Same behavior.** Every user-visible flow, every database write and every
  security rule result stays the same unless section 5 names a bug and you
  fix it on purpose. Write each fix as its own change, with a test that
  failed before.
- **Wire format is frozen.** Paths, field names, enum strings
  (`inProgress`, `remade`, ...) and the `JOB-0042` id format are read by the
  security rules and by data already in the database. Don't rename them.
  Changing the schema (for example adding `cancelledAt`) is a decision for the
  owner: propose it, don't do it.
- **Inventory is read-only** apart from `inventory/{id}/stock`. Don't touch
  lsicompapp's inventory page.
- **Designs stay as they are.** The look comes from lsicompapp (section 2).
  Refactoring widgets is fine; changing the layout, colors or wording isn't.
- **Gates, all green before and after each step:**
  - `flutter test` (about 190 `test`/`testWidgets` cases today; record the
    exact count on the untouched tree)
  - `flutter analyze` → "No issues found!"
  - `cd rules_test && npm test` (Firebase emulator; needs Node and Java)
  - After changing any write in the repository:
    `dart run tool/export_rule_fixtures.dart`, then rerun the emulator tests.
    `git diff rules_test/fixtures/writes.json` should be empty unless you meant
    to change a write.
  - After changing `tool/rules_source.dart`: `dart run tool/build_rules.dart`.
    `git diff rules/ticketing.rules.json` should be empty for a pure refactor.
- **Don't commit.** The owner reviews all code. Leave changes in the working
  tree, or on a branch if asked.
- **House style:** short lowercase `//` comments that say *why*; logic in
  plain Dart (`*_logic.dart`, repository) with unit tests; widgets only
  display; colors only from `Theme.of(context)` with `secondaryHeaderColor`
  as the accent; keep `package:flutter/material.dart` with the existing
  `// ignore: deprecated_member_use` line.

---

## 2. Getting the designs and the database info from the Limbitless repo

The Limbitless app is **lsicompapp**
(`https://github.com/LimbitlessSolutionsInc/lsicompapp`, private to the
org). On this machine it's a sibling folder:
`../../lsicompapp` from this `ticketing/` folder. Ticketing work is on its
**`ticketing` branch**.

```bash
# if it isn't already there (needs org access on GitHub)
git clone https://github.com/LimbitlessSolutionsInc/lsicompapp.git ../../lsicompapp
cd ../../lsicompapp && git checkout ticketing
```

Read it; don't edit it. Nothing here needs a change in lsicompapp.

### Database info (the part you'll need)

| What | Where in lsicompapp |
| --- | --- |
| Which database: the `team` Realtime Database, `https://limbitless-solutions-team.firebaseio.com/` | `lib/team/main/engineering/ticketing_setup.dart` (`teamDatabaseUrl`); the app's general pattern is `Database` in `lib/src/database/database.dart` (`limbitless-solutions$fixedName`) |
| Inventory record shape (`inventory/{id}`: `name`, `itemNumber`, `stock`, `threshold`, `url`, `location`, plus fields ticketing ignores) | `lib/src/packages/inventory/helper.dart`, `class InventoryItem` |
| The inventory page (owner of those records; the stale-copy save and `stock--` bugs) | `lib/team/main/engineering/inventory.dart` (around line 1292), `lib/src/packages/inventory/inventoryTab.dart` |
| Users: `users/{uid}/orgData` (`active`, `status`, `department`, `subDepartments`), `usersProfile/{uid}/displayName`, `allUsersData` (admins only) | `lib/root_page.dart` (where they load), `lib/src/organization/organization.dart` (`Org.depCheck`, `OrgStatus`) |
| How the page gets its store, user and names | `lib/team/main/engineering/ticketing.dart`, `ticketing_host.dart`, `ticketing_setup.dart` |
| Dev-mode sample data (same shape as the database) | `assets/json/ticketing_dev_data.json`, parsed by `ticketing_dev_data.dart` |
| lsicompapp's own fake DB (not used by ticketing: it has no `watch`) | `Database._devStore` in `lib/src/database/database.dart` |

The team database's **live rules** aren't in either repo. Get them from the
Firebase console (Realtime Database → team → Rules) and run
`dart run tool/merge_rules.dart live.rules.json`. To check live data, export
`inventory/` and `users/` from the console and run
`tool/check_live_data.dart`. `users.json` is personal data: keep it outside
the repo and delete it afterwards.

### Designs (reference only)

| What | Where |
| --- | --- |
| Owner's hand-drawn mockups | `../Ticketing #1.jpeg` … `#4.jpeg` (repo root, one level up). 3 MB each: `sips -Z 1100 "Ticketing #1.jpeg" --out /tmp/t1.jpg` |
| Table look the page copies | `LiteTable` in lsicompapp `lib/styles/savedWidgets.dart` (line ~1976) |
| Themes, fonts, colors | the `css` package, `https://github.com/LimbitlessSolutionsInc/css.git` (already a dependency of `preview/`) |
| Page pattern (PopScope, routing, nav tile) | lsicompapp `lib/team/main/cs/sha_keys.dart`, `lib/styles/globals.dart`, `lib/src/navigation/navigation.dart` |
| Running the look locally | `cd preview && flutter run -d chrome` (sample data, no Firebase) |

---

## 3. The system as built

```
lsicompapp (TicketingScreen / TicketingHost)
   │ builds TicketingUser, a TicketingStore, nameOf, people
   ▼
UI   lib/src/ui/   ticketing_page (786)  job_popup (1265)  job_form (519)
                   remake_form (433)  form_fields (284)
     pure logic:   page_logic (194)  remake_logic (96)  closed_job_logic (62)
   │ every write goes through ▼
TicketingRepository   lib/src/data/ticketing_repository.dart (582)
   │ checks Permissions, builds the new Job + HistoryEntry rows + exact stock
   │ values, writes them in ONE store.update, retries on TicketingWriteRejected
   ▼
TicketingStore (interface, 38)
   ├─ RtdbTicketingStore (59)     Firebase
   └─ MemoryTicketingStore (155)  tests, preview, DEV_MODE; copies two rules
Security rules  tool/rules_source.dart (284) ──build──▶ rules/ticketing.rules.json
Permissions     lib/src/rules/permissions.dart (165): same checks, for the UI
Deploy tools    tool/merge_rules + rules_merge, check_live_data + live_data_check
```

Database (team RTDB): `ticketing/jobs/{JOB-NNNN}`, `ticketing/history/{push}`
(append only), `ticketing/comments/{push}`, `ticketing/counters/job`, and
`inventory/{id}/stock` (shared with the inventory page).

### Behavior contract (must hold after the refactor)

1. **Status machine:** `requested → inProgress` (first claim) `→ completed`;
   `inProgress → requested` when the last claimer leaves; open `→ cancelled`;
   `inProgress|completed → remade` (create remake).
2. **Stock:** first claim takes every line's full quantity, blocked if any is
   short; joining or adding a scholar takes nothing; last unclaim and cancel
   return everything held; complete changes nothing; remake moves defective
   parts `held → scrapped`, never back to stock.
3. **Conservation:** per line, `stock + held + scrapped` is constant; stock is
   written as exact values, never increments; stock never goes below zero.
4. **Concurrency:** each job save has `rev = stored + 1` and a new
   `lastHistoryId` written in the same update; a rejected save is re-read,
   re-checked and retried (`maxAttempts = 3`), then the user sees
   `conflictMessage`.
5. **Remake is two saves on purpose:** (create remake + close original),
   then (creator claims remake). If the claim fails the remake waits in
   Requested.
6. **Permissions** as in README "Who can do what". `Permissions.can…` returns
   a user-facing reason or `null`.
7. **Every write is logged** in history under the person who made it.
8. **UI:** below 900 px, cards and full-screen dialogs with 44 px targets;
   the popup is one dialog per visit with an in-place back trail; it updates
   live.

---

## 4. Where the size is

| File | Lines | Notes |
| --- | --- | --- |
| `ui/job_popup.dart` | 1265 | popup host + trail navigation, 4 live subscriptions, every section, every action dialog. Formatted at 80 columns (the rest is 120) |
| `ui/ticketing_page.dart` | 786 | streams, styles, actions, tables, cards, log |
| `data/ticketing_repository.dart` | 582 | parsing, reads, validation, 8 state transitions, comments |
| `ui/job_form.dart` | 519 | also hosts `PartThumbnail` and the part picker |
| `ui/remake_form.dart` | 433 | |
| `rules_test/fixtures/writes.json` | 1527 | generated |

---

## 5. Suspected holes, to verify and fix

Ordered by value. Each has evidence and a direction. Line numbers are as of
commit `5bfd689`.

### A. Correctness and robustness

**A1. Unknown stored values fall back to misleading defaults.**
`Job.fromJson` reads an unknown `status` as `requested`
(`models/job.dart:148`), so a corrupt or future status shows a closed job as
claimable. `HistoryEntry.fromJson` reads an unknown `type` as `edited`
(`models/history_entry.dart`). Missing timestamps become 1970. Direction: keep
the row but mark it unknown (nullable status or an `unknown` value that is
never written), and have Permissions refuse every action on it. Test with a
hand-written bad row.

**A2. `createRemake` swallows every claim error.**
`ticketing_repository.dart:487-494` catches all `TicketingException` from the
follow-up `claim`, including permission and not-found errors, and returns the
remake as "waiting". The UI then explains it as short stock or a lost race
(`remake_logic.dart:84-95`). Direction: only treat short stock and conflicts
as "waiting"; surface anything else. Also `canCreateRemake` is checked twice
(`:429` and `:435`); the first exists only to avoid burning a job number,
which is worth a comment or a restructure.

**A3. "Date cancelled" uses `updatedAt`.**
`closed_job_logic.dart` `closedOn` assumes a cancel is the job's last save.
The rules let an **admin** write any existing job, closed or not
(`rules/ticketing.rules.json`, the admin branch of `jobs/$jobId/.write`),
while `Permissions` says closed jobs can't change. So the date can move, and
the rules and Permissions disagree about admins on closed jobs. Direction:
decide which is right (likely: rules should refuse closed jobs except the
`remade` transition) and propose a `cancelledAt` field to the owner. Add an
emulator test either way.

**A4. Three copies of the same rules.**
The stock and rev checks exist in `tool/rules_source.dart` (the real ones),
`MemoryTicketingStore.update` (`memory_ticketing_store.dart:96-140`) and,
partly, `Permissions`. Remake validation exists in both `RemakeDraft` and
`createRemake` (count ≥ 1, reason ≤ `maxReasonLength`). Drift between copies
means tests pass in memory and fail in Firebase. Direction: one validation
function per concern (e.g. `validateDefects(job, defects)` returning a reason
or null) used by both the form and the repository; keep the memory store's
copy but drive it from a shared table of the two invariants and say in a
comment that the emulator tests are the authority.

**A5. `Job.copyWith` is inconsistent.**
`priority` and `claimedAt` take closures so they can be cleared;
`completedAt`, `remadeAs` and `lastHistoryId` can't be cleared at all
(`models/job.dart:187`). Direction: one consistent approach, or a few named
transition methods on `Job` (`claimedBy`, `released`, `closedAs`) that make
the state machine visible.

**A6. Sequential reads inside save attempts.**
`stockFor` (`ticketing_repository.dart:124`), `_newLines` (`:191`),
`_returnAll` (`:211`) and `createRemake` read inventory items one at a time
with `await` in a loop. On RTDB each is a round trip, and a longer window
means more retries. Direction: `Future.wait`, or one read of the needed items
per attempt. Values must still be read fresh inside each retry attempt.

**A7. Whole-collection listeners.**
Each open popup watches the whole inventory and the whole comments collection
and filters on the device (`watchCommentsForJob`, `:103`); the page watches
all jobs, history and comments. Fine at trial size, but the cost grows with
every row ever written. Direction: add `watchQuery(collection, field, value)`
to `TicketingStore` (RTDB `orderByChild().equalTo()`, indexes already exist
for `jobId`) and use it for per-job comments; watch only the job's inventory
items. Flag the Log tab's paging as future work, not part of this refactor.

**A8. Known rule gaps** (already in README): a save can change stock of an
item not on the job, remove a line from a claimed job, or let one member
remove another from the claimers. Check whether each can now be closed in
`rules_source.dart` without breaking a fixture. Each closed gap needs a
"refused" emulator test.

### B. Compactness and readability

**B1. Every repository action is the same shape.** `editJob`, `claim`,
`addClaimer`, `unclaim`, `complete`, `cancel` all do: retry → require job →
check permission → compute new job + rows (+ stock) → `_next` → `_save` →
`store.update`. Direction: one helper, e.g.

```dart
Future<Job> _change(String jobId, String? Function(Job) check,
    Future<JobChange> Function(Job) apply)
```

with `JobChange(job, rows, stock)`. Better still, make the transitions pure
functions of `(Job, Map<String, InventoryItem>, user, now, newKey)` →
`JobChange`, so they're unit-testable without a store and the repository is
only load / check / apply / save / retry. Expect the repository to shrink by
a third.

**B2. `job_popup.dart` does too much.** Split into: the host and back trail
(`_JobPopupHost`, `_View`), a live data holder for the job + remake +
comments + inventory (today it's four subscriptions and four `loaded` flags
in `_JobPopupState`), the sections (details, parts, failure, comments), and
the action bar. Reformat at 120 columns like the rest, and drop the
80-column exception from GETTING_STARTED.

**B3. Duplicated UI pieces.** Verify each, then share one:

| Duplicate | Where |
| --- | --- |
| `_priorityColor` | `ticketing_page.dart:449`, `job_popup.dart:673` |
| `_stepButton` (− / + stepper) | `job_form.dart:403`, `remake_form.dart:426` |
| Date/time formats (`MMM d, y`, `MMM d, y, h:mm a`) | `ticketing_page.dart:115-123`, `job_popup.dart:340`, `:978`, `form_fields.dart:153` |
| Scholar picker `SimpleDialog` | `ticketing_page.dart:182` (unclaim), `job_popup.dart:402` (unclaim), `:430` (add scholar) |
| Unclaim flow (pick who, confirm, message) | `ticketing_page.dart:177-216` and `job_popup.dart:378-422` |
| Busy flag + run action + show message | `ticketing_page.dart:138` `_run`, `job_popup.dart:344` `_run` |
| Phone breakpoint 900 | `ticketing_page.dart:60` constant, `job_popup.dart:36` literal |
| `PartThumbnail` lives in `job_form.dart` but is used by the popup | move to `form_fields.dart` or a `widgets.dart` |

**B4. Manual stream plumbing.** The page and popup both hand-manage
`StreamSubscription` lists, `mounted` checks and `loaded` flags. A tiny
shared helper (or `StreamBuilder`s over combined streams) removes most of it.
Keep live updates and the error messages exactly as they are.

**B5. User-facing strings are scattered** across `Permissions`, the
repository, `remake_logic`, the page and the popup. Not a must-fix, but
gathering the action messages (e.g. "Claimed JOB-…") next to the logic that
decides them makes them testable without widgets.

**B6. Small cleanups to verify:** `readBool` in `json_read.dart` looks
unused; `remakeChain`'s cap of 50 is a magic number; `_closedReason`
boilerplate repeats in five `can…` methods (a guard helper would do);
history `from`/`to` hold stock counts as strings and raw uids/item ids
(`_describe`), so the edit history can't show names.

### C. Docs that drifted

- `HANDOFF.md` says "Nothing is committed yet" and "163 Dart tests"; there
  are 8 commits and about 190 test cases.
- `GETTING_STARTED.md` says the mockups aren't in the repo; they're in the
  parent folder (not in this git repo, which is `ticketing/`).
- `preview/README.md` is the Flutter template text.
- `rules_test/database-debug.log` sits on disk (ignored, fine).

Update docs last, in the same style, once the code settles.

---

## 6. Suggested order

1. Run all gates on the untouched tree and record the results.
2. A1, A2: small, user-visible bugs, each with a failing test first.
3. B1: repository transitions (pure functions + one save helper). Fixtures
   must not change.
4. A4, A5, A6 while the repository is open.
5. B3, B4, B2: shared widgets first, then split the popup.
6. A3, A7, A8: need an owner decision or new rules; write the proposal,
   implement only what's approved.
7. B5, B6, C.

After each step: gates green, `writes.json` and `ticketing.rules.json`
unchanged unless intended, and a short note of what changed and the line
count before and after.

## 7. What to hand back

- A list of section 5 items: confirmed and fixed, confirmed and proposed
  (needs owner), or not a problem (and why).
- Anything else you found, in the same form.
- Gate results and line counts per file, before and after.
- No commits.

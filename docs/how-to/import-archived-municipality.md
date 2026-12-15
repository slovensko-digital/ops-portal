# How to import and activate an archived municipality

An archived municipality from the old portal has its issues in the portal, hidden (state Archivovaný), and none in
Triage. Its issues created since 1 January 2020 have to be imported into Triage before it is activated. Older ones stay
only in the portal.

The steps below do that on production while everyone keeps working: the portal, Triage and the Backoffices stay
public, Triage's `import_mode` setting stays off. How it works: [08 Onboarding](../how-it-works/08-onboarding.md#before-the-activation-of-an-archived-municipality-pre-activation-and-import).

| Step | Task | Changes |
|---|---|---|
| 1 | `responsible_subjects:pre_activate` | Triage: group without an email address, 700 trigger with the volunteer. Activates nothing |
| 2 | `triage:import_archived_issues` | Triage: a ticket for every issue since 2020, owned by the volunteer. The issues stay hidden |
| 3 | `responsible_subjects:activate_basic` or `activate_pro` | the municipality is public, the group sends emails, the subscribers are notified again |

Each step prints what it will do and asks to confirm. Run every step with `DRY_RUN=1` first, it changes nothing.

## Before you start

- **The municipality's id**: find it in `/admin/municipalities`. Its page shows its issues by their original state and
  how many are to import (column *Na import do Triage*).
- **Its boundary is mapped** in `/admin/municipality_boundaries`. Without it the activation warns and goes on, but no
  issue can be reported in the municipality.
- **The volunteer** who will review its tickets exists in Triage as an Agent, e.g. `jozef.mak@odkazprestarostu.sk`.
  They will own all its tickets, the imported ones too. Use the same volunteer in steps 1 and 3.
- **BASIC**: the emails of the people who log in for the municipality, the first one gets its tickets.
  **PRO**: the URL of its Backoffice, see `responsible_subjects:activate_pro` without arguments.
- Only one person runs these steps for a municipality at a time.

The commands run the tasks on production with Kamal (`kamal rake`, see `config/deploy.yml`). They use the
Triage admin token the app has (`TRIAGE_ZAMMAD_ADMIN_API_TOKEN`). To try it first, run the same commands with
`-d staging`. Kamal doesn't pass quotes on to the task: write the arguments without quotes and spaces, e.g.
`USERS=podatelna@obec.sk,starosta@obec.sk`.

## Step 1: pre-activation

```bash
kamal rake -d production responsible_subjects:pre_activate \
  MUNICIPALITY_ID=1234 TRIAGE_ZAMMAD_AGENT_EMAIL=jozef.mak@odkazprestarostu.sk DRY_RUN=1
```

Read the checklist. It starts with a verdict: `✓ ready`, `⚠ ready, then change things by hand in Triage` or
`✗ cannot be activated` with the problems at the end. Check that:

- the **municipality** is the right one (name, district, number of issues),
- the **group** is created, or reused, with `email address none`,
- the **700 trigger** has `set owner` the volunteer,
- no other active 700 trigger of the municipality is listed (`⚠`). The import refuses to run with two: deactivate the
  other one in Triage (Admin › Triggers).

Then run it without `DRY_RUN=1` and confirm with `y`.

Check in Triage: Admin › Groups › the municipality's group has no *Email*, Admin › Triggers has
`700 - Priradenie podnetu skupine <municipality> <volunteer>`.

## Step 2: import

```bash
kamal rake -d production triage:import_archived_issues MUNICIPALITY_ID=1234 DRY_RUN=1
```

It prints how many issues it imports, into which group and with which owner (the volunteer's Triage id). When it
refuses, it says what is missing, usually step 1.

Try it on a few issues first:

```bash
kamal rake -d production triage:import_archived_issues MUNICIPALITY_ID=1234 LIMIT=20
```

It imports 20 of them, the oldest of each original state in turn, and prints their ids. When their jobs are done,
check them in Triage: in the group, owned by the volunteer, with their dates, the responsible subject's replies,
accepted verification tickets of the updates, the photos, and that nobody got an email. They stay hidden on the
portal. Then run it without `LIMIT` for the rest: it imports only the issues that are still not in Triage, oldest
first, so their tickets get Triage ids roughly in the order the issues were reported.

It only enqueues the jobs and ends. They run in the background after the portal's own jobs, so new issues of other
municipalities still reach Triage first. Žilina's 8,000 issues took about an hour on a test environment.

Follow it:

- the municipality's page in `/admin/municipalities`: *Na import do Triage* goes down to 0,
- `/admin/good_job`: the `SyncIssueToTriageJob`, `SyncIssueActivitiesToTriageJob` and
  `SyncIssueActivityObjectToTriageJob` jobs. A job that fails is retried 5 times, then it is discarded.

When it is done, *Na import do Triage* is 0. If it isn't and no job is left, look at the discarded jobs in
`/admin/good_job` for the reason, fix it, and run step 2 again: it imports only the issues that are still not in Triage.

Check in Triage: the municipality's group has the tickets, owned by the volunteer, with their original dates. On the
portal the issues are still hidden.

## Step 3: activation

BASIC:

```bash
kamal rake -d production responsible_subjects:activate_basic \
  MUNICIPALITY_ID=1234 \
  USERS=podatelna@obec.sk,starosta@obec.sk \
  TRIAGE_ZAMMAD_AGENT_EMAIL=jozef.mak@odkazprestarostu.sk \
  DRY_RUN=1
```

PRO: `responsible_subjects:activate_pro` with `BACKOFFICE_URL` instead of `USERS`, the rest is the same.

Check in the checklist that:

- the **group** is reused and only its `email address` changes, `id none → podnety@triaz.odkazprestarostu.sk`,
- the **700 trigger** is reused with no changes (with another volunteer it would change its owner, the imported
  tickets would keep the first one),
- **issues not in Triage** has no line *created since 2020*: all of them are in Triage. When it has one, the import
  isn't finished and the activation stops, go back to step 2. Don't pass `IMPORTED=1` to get past it: it activates
  the municipality with those issues left only in the portal,
- **subscriptions**: how many are activated, their subscribers get emails about the issues again,
- **issues in another state than Archivovaný** (`⚠`): they become public, check them.

Then run it without `DRY_RUN=1` and confirm. It prints what to change by hand in Triage, if anything.

Check that the municipality's issues are public on the portal, and that a new issue reported in it reaches its group
in Triage, owned by the volunteer.

## When something goes wrong

| Message | What to do |
|---|---|
| `Triage has no group …, run responsible_subjects:pre_activate … first` | run step 1 |
| `Triage group … sends emails from email address id …` | someone set the group's email address, run step 1 again, it removes it |
| `Triage has 2 active 700 triggers for …` | deactivate all but the volunteer's in Triage, run step 2 again |
| `… is active, its issues go to Triage as usual` | the municipality was activated already, its issues are not imported any more |
| `… issues … created since 2020-01-01 are not in Triage` (step 3) | the import isn't finished, see step 2 |
| discarded jobs in `/admin/good_job` | fix the reason, run step 2 again |

Steps 1 and 3 change Triage and can't be rolled back, a failure in the middle leaves what is done in place. Step 1 can
be run again, it reuses what exists and does the rest. For step 3, run it again with `DRY_RUN=1` and read the
checklist: it reuses the group, the trigger and the organization it finds, and stops on what it can't (e.g. a user it
created that is not in the organization), to fix by hand in Triage.

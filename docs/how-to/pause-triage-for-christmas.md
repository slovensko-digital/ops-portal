# How to pause the 15-day "Neriešený" in Triage over Christmas

Responsible subjects are on holiday around Christmas and answer later. So that their issues aren't marked as
*Neriešený* in the meantime, we switch off the Triage scheduler **NEMENIŤ - Neriešený po 15 dňoch od preposlania**
before Christmas and switch it on again in January. How it works:
[04 Resolution](../how-it-works/04-resolution.md#5-automatic-neriešený-after-15-days).

| Christmas | Off | On again | First run |
|---|---|---|---|
| 2026/2027 | [ops-triage-zammad#170](https://github.com/slovensko-digital/ops-triage-zammad/pull/170) | Saturday 16 January 2027 | Monday 18 January 2027, 9:00 |

Add a row every year.

## While it is off

- An issue without a reply stays in *Zaslaný zodpovednému*. There is no public note, and no email to the subscribers or
  the responsible subject.
- A reply still moves the issue to *V riešení*, and a volunteer can still set *Neriešený* by hand.
- The "čaká na autora" schedulers keep running: authors get their reminders after 7 and 14 days, and their issue is
  rejected after 21 days, over Christmas too.

## Switch it off and on with a deploy, not in the Triage admin

Triage sets its schedulers from `zammad/lib/tasks/ops/triage.rake` at every start. A change made only in the admin is
gone after the next deploy or restart.

## Before Christmas: switch it off

1. In `ops-triage-zammad`, set `job.active = false` for this scheduler in `zammad/lib/tasks/ops/triage.rake` and open
   a PR.
2. Merge it, which deploys it to DEV, then run the *Deploy to PROD* workflow.
3. Check in Triage, Admin › Scheduler, that it is inactive.

## In January: switch it on again

The first run takes everything that waited: every open issue sent to its responsible subject more than 15 days before
the run, at most 2,000 issues per run. Each one gets the public note and sends emails. A run on Monday 18 January takes
the issues sent before 3 January.

1. Prepare a PR that sets `job.active = true` again.
2. Merge it and run *Deploy to PROD* **on a Saturday**. The scheduler runs only Monday to Friday at 9:00, so nothing is
   sent over the weekend and there is time to check it.
3. Check in Triage, Admin › Scheduler: it is active, *Scheduled for* is Monday 9:00 and *Will process* is about the
   number of issues you expect. Issues that pass 15 days by Monday are added to it.
4. If there are too many, make it inactive in the admin before Monday 9:00 and don't deploy or restart Triage until it
   is sorted out, that would switch it on again.

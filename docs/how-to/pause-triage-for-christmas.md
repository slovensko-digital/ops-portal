# How to pause the 15-day "Neriešený" in Triage over Christmas

When a responsible subject doesn't reply to an issue within 15 days, a Triage scheduler marks the issue as *Neriešený*
and emails its subscribers and the responsible subject.

Responsible subjects are on holiday during Christmas, so we turn the scheduler off before it and on again in January.
Both are a one-line change in Triage, deployed to production:
[ops-triage-zammad#170](https://github.com/slovensko-digital/ops-triage-zammad/pull/170) turns it off.

For Christmas 2026 we turn it on again on Saturday 16 January 2027. It runs on weekdays at 9:00, so first on Monday
18 January, for all the issues that waited.

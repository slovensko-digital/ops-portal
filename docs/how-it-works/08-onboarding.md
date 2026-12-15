# 08 Onboarding municipalities and users

## Basic municipality: `responsible_subjects:activate_basic`

```
bin/rails responsible_subjects:activate_basic \
  MUNICIPALITY_ID=1234 \
  USERS=podatelna@rajec.sk,jan.novak@rajec.sk \
  TRIAGE_ZAMMAD_AGENT_EMAIL=volunteer@… [DRY_RUN=1] [YES=1] [IMPORTED=1]
```

The municipality has to exist: an archived one on production, or one created
in `/admin/municipalities/new` (inactive, with its name, kraj and aliases),
with its boundary mapped in `/admin/municipality_boundaries`: without one
`Municipality.find_by_coordinates` finds no municipality there, so no issue
can be reported in it. The task takes its id (`MUNICIPALITY_ID`, in
`/admin/municipalities`), as do `activate_pro`, `upgrade_to_pro` and
`downgrade_to_basic` (`ResponsibleSubjects::MunicipalityLookup`). It doesn't
create municipalities. Without a boundary, its own or one of its city parts',
the checklist marks the municipality ⚠ and the task goes on, the boundary can
be mapped later. NAME below is the municipality's name.

Needs `TRIAGE_ZAMMAD_ADMIN_API_TOKEN`. Code:
`lib/tasks/responsible_subjects.rake`,
`app/models/responsible_subjects/basic_activation.rb`. Tested in
`test/models/responsible_subjects/basic_activation_test.rb`; the rake wrapper
is not tested.

```mermaid
flowchart TD
  P[print checklist: verdict, every record by kind,<br/>its changes old → new, links,<br/>problems and changes by hand] --> V{all checks,<br/>nothing written}
  V -->|problems| X[abort]
  V -->|DRY_RUN| S[stop]
  V --> Q{confirm y/N<br/>or YES=1}
  Q -->|no| S
  Q --> A[Portal: RS subject_name NAME of the municipality,<br/>pro false, inactive, or the existing one]
  A --> B[Triage: RS user ops-rs-id, role Zodpovedný Subjekt]
  B --> C[Triage: group NAME, email podnety@triaz…,<br/>group added to Portal Tech Account,<br/>or the existing one set like a new one]
  C --> D[Triage: organization NAME,<br/>or the existing one set like a new one]
  D --> E[Triage: volunteer gets group NAME]
  E --> F[Triage: trigger 700 - Priradenie podnetu skupine NAME Agent<br/>new ticket with address_municipality NAME::city part or NAME,<br/>or RS changed to RS NAME → group, owner, RS,<br/>or the existing one set like a new one]
  F --> G[Triage: users. First = Externý zodpovedný subjekt, others Customer,<br/>org NAME → UpdatePortalUserFromTriageJob → portal User::ResponsibleSubject]
  G --> H[Portal tx: municipality and its city parts active, not archived + RS active]
```

What it refuses, and why:

- **A missing or unknown `MUNICIPALITY_ID`**: create the municipality in
  `/admin/municipalities/new` first.
- **An active municipality**, and one whose city parts have their own RS
  (Bratislava, Košice).
- **An existing RS named differently than the municipality**, e.g. "Obec
  Nižná" of Nižná. Triage finds the organization and its users by the RS's
  name (`UpdatePortalUserFromTriageJob` links a user to the RS named like its
  organization) and the group and the 700 trigger by the municipality's,
  `upgrade_to_pro` and `downgrade_to_basic` refuse it too.
  Rename the RS, or check it's the right one, and run it again.
- An existing municipality with several `Mesto` RS (not of a city part), or
  an active RS. The Triage user of an inactive RS (`external_id`) is reused:
  importing its issues creates it when they have comments of the RS.
- **An RS named NAME of another type than `Mesto`**, of the municipality or
  not. The municipality's RS is a `Mesto`.
- Another RS with the same `subject_name`, emails already used by an RS user
  or existing in Triage, unless they are members of the reused organization.

### Existing Triage setup

A municipality activated before may have left its group, 700 trigger and
organization in Triage. Triage can't delete groups and organizations, so the
task reuses them and sets them as it would create them. The checklist shows
each with its link, what is there now and what the activation changes
(`old → new`):

- group: active, email address `podnety@triaz.odkazprestarostu.sk`, follow-up
  possible, assignment after follow-up (`ZammadApiClient::GROUP_ATTRIBUTES`),
  full access of the Portal Tech Account role and of the agent,
- 700 trigger: the one named like the trigger the task would create, otherwise
  the first with the municipality in its condition, set like a new one: active,
  name, conditions (only the RS and the municipalities, e.g. the missing city
  parts, when that is all that differs, otherwise the whole conditions now and
  after), actions (group, owner = agent, RS),
  `disable_notification`, `activator`, `execution_condition_mode`,
- organization: active, not shared, no domain assignment, not VIP
  (`ZammadApiClient::ORGANIZATION_ATTRIBUTES`). Members that are among USERS are
  reused, their roles set.

What the task doesn't do is marked `⚠ by hand` and listed at the end of the
checklist under **Change by hand in Triage after the activation**, and again
after the activation, as warnings that don't stop it: the municipality's other
active 700 triggers (e.g. another volunteer's, with their owner), which still
assign its tickets, to delete or deactivate (inactive ones are only listed),
taking members of the organization who are not among USERS out of it. The task asks to confirm when there is
anything to change by hand, `YES=1` skips it.

A PRO municipality has no organization, `activate_pro` takes the users out of
an existing one and deletes it, like `upgrade_to_pro`
(`ResponsibleSubjects::OrganizationRemoval`).

### The municipality

The municipality `MUNICIPALITY_ID` is activated when it is not active (names
repeat across Slovakia, the id tells them apart). On production these are the
archived ones and those created in `/admin/municipalities/new`. Locally the dev seeds leave Banská Bystrica,
Trenčín (both with city parts), Trnava, Nitra, Malacky and Pezinok inactive with their RS, Nižná in Žilinský kraj
inactive without an RS (like a municipality created in `/admin/municipalities/new`), and archive Zázrivá,
Svätý Jur, Liptovská Teplička, Jarok, Nižná (Trnavský kraj) and Žilina (with its city parts) like production does, with old
issues not in Triage, one case each (`db/seeds/archived_municipalities.rb`). Its RS of type
`Mesto` (of the municipality as a whole, not of a city part) is reused too, or
created when it has none. Its RS of other types (`Iný subjekt`, e.g. the city
police) are listed in the plan and left as they are.
Step A sets the RS email to the first of USERS and `pro` false; step H also
sets `archived` false.

### Municipality with city parts

Banská Bystrica and Trenčín have city parts (`MunicipalityDistrict`), but one
RS covers them all, so they are activated, upgraded and downgraded as a whole
like any other municipality. The checklist lists the city parts, step H
activates them with the municipality (`active` true, `archived` false). The
portal sends Triage a ticket's municipality as `Mesto::Časť` when the issue has
a city part (`ZammadApiClient#build_ticket_municipality`), so the 700 trigger
matches each city part, then the municipality itself:

```
"ticket.address_municipality" => { "operator" => "is", "value" => [
  "Trenčín::Trenčín - Juh", "Trenčín::Trenčín - Sever", "Trenčín::Trenčín - Stred", "Trenčín::Trenčín - Západ", "Trenčín"
] }
```

A city part added after the activation is not in the trigger, add it by hand.
A municipality whose city parts have their own RS (`Mestská časť`, Bratislava's
`MÚ Staré Mesto`) is refused, the checklist marks those city parts ✗.

Before changing anything the task prints a checklist, even when something
stops it (`ResponsibleSubjects::Checklist`). The verdict comes first (`✗ cannot
be activated`, `⚠ ready, then change … by hand in Triage`, `✓ ready`), then
every record it touches under a heading of its kind, with what happens to it
(`reuse`, `create`, `keep`, `left as it is`), the attributes the activation
changes (`old → new`, or the values of a new record), those to change by hand
in Triage (`⚠ by hand`) and a link (`↗`) to the record. A heading with several
records shows each one's icon and the most serious one. It ends with the
problems and the changes to make by hand:

```
Zázrivá, Žilinský kraj: ✗ cannot be activated, 1 problem

Portal
  ✓ municipality
      Zázrivá (7), archived, 11 issues
      ↗ http://localhost:3000/admin/municipalities/7
      → reuse
          active    false → true
          archived  true → false
  ✓ responsible subject
      Zázrivá (30), Mesto, BASIC, 10 issues
      → reuse
          email        zazriva@not-existing-domain.com → podatelna@zazriva.example.com
          active       false → true
          external_id  none → the new Triage user
  ✗ issues not in Triage
      ✗ 6 created since 2020: Neriešený 1, V riešení 1, Vyriešený 1, Zamietnutý 1, Zaslaný zodpovednému 1, Čakajúci 1
        → import them into Triage first (responsible_subjects:pre_activate, then triage:import_archived_issues)
            ↗ http://localhost:3000/dopyty/300326  Vyriešený, 2020
            …
      · 4 created before 2020: Vyriešený 2, Neriešený 1, Uzavretý 1
        → stay only in the portal

Triage
  + responsible subject user
      → create
          name  Zázrivá
          role  Zodpovedný Subjekt
  ✓ group
      Zázrivá (8)
      ↗ http://localhost:8080/#manage/groups/1/id%3A8
      → reuse, no changes will happen
  ✓ agent
      Dobrovoľník Testovací (6), dobrovolnik@example.org
      ↗ http://localhost:8080/#manage/users/1/id%3A6
      → no changes, has full access to group Zázrivá
  ✓ 700 trigger
      700 - Priradenie podnetu skupine Zázrivá Dobrovoľník Testovací (37)
      ↗ http://localhost:8080/#manage/trigger/1/id%3A37
      → reuse, set as the activation would create it
          active  false → true
  ✓ organization
      Zázrivá (6)
      ↗ http://localhost:8080/#manage/organizations/1/id%3A6
      → reuse, set as the activation would create it
          members  none → podatelna@zazriva.example.com
  + user
      podatelna@zazriva.example.com
      → create in Triage and the portal
          name          podatelna Zázrivá
          organization  Zázrivá
          roles         Externý zodpovedný subjekt
          portal user   responsible subject user of Zázrivá

✓ ok   + new   · left as it is   ⚠ check it, or change it by hand in Triage   ✗ stops the activation

Stops the activation:
  - 6 issues of municipality Zázrivá created since 2020-01-01 are not in Triage, import them (…)
```

The links are those of the environment the task runs in: the portal's from
`APP_HOST` (`https` on preview and production, like the mailer's), Triage's
from `TRIAGE_ZAMMAD_PUBLIC_URL` (the preview) or `TRIAGE_ZAMMAD_URL`. A Triage
link opens the admin list searched for `id:ID`, which only a Triage with
Elasticsearch understands, without it the list is empty (the local Triage).
The municipality links to its admin page, the RS has none, the issues to
import and those that become public link to their pages (the first 20).

The task asks to confirm that the municipality is the one to activate, `YES=1`
skips the question, `DRY_RUN=1` only prints.

It also counts the issues of the municipality and its RS that are not in
Triage (no `triage_external_id` and no `resolution_external_id`) by their
original state. On production all issues of an archived municipality are in
state Archivovaný, the state they had is `archived_state_id`. Those created
since 1 January 2020 (`created_at`, `MunicipalitySetup::TRIAGE_IMPORT_FROM`,
`Issue.to_import_into_triage`) have to be imported into Triage first
(`responsible_subjects:pre_activate`, then `triage:import_archived_issues`, see
below); older ones are not imported and
stay only in the portal. The admin page of an archived municipality or city
part shows its issues by original state and how many of them are to import
(`Issues::StateCounts`), before running the task; it counts only the issues of
the municipality or city part, the task also those of its RS. The task doesn't
import them: it refuses such a municipality while any of them is not in
Triage. Once `triage:import_archived_issues` imported them all, it goes on.
`IMPORTED=1` activates it anyway, leaving them only in the portal:
`bin/activate-seeded-municipalities` passes it, the seeded issues are not
imported. Issues in another state than Archivovaný are
hidden only while the municipality is archived or its RS inactive
(`Issue#archived?`, `Issue.not_archived`): activating makes them public and
open to comments and changes, and `SyncIssueToTriageJob` would create their
tickets outside import mode on their next sync, the checklist lists them as
`in another state than Archivovaný`.

### Before the activation of an archived municipality: pre-activation and import

An archived municipality with issues since 2020 goes through three tasks, each
run and checked on its own (step by step for the person running them:
[How to import and activate an archived municipality](../how-to/import-archived-municipality.md)):

```
bin/rails responsible_subjects:pre_activate MUNICIPALITY_ID=1234 \
  TRIAGE_ZAMMAD_AGENT_EMAIL=jozef.mak@odkazprestarostu.sk [DRY_RUN=1] [YES=1]
bin/rails triage:import_archived_issues MUNICIPALITY_ID=1234 [LIMIT=20] [DRY_RUN=1]
bin/rails responsible_subjects:activate_basic MUNICIPALITY_ID=1234 …   # or activate_pro
```

All three need `TRIAGE_ZAMMAD_ADMIN_API_TOKEN`.

**Pre-activation** (`ResponsibleSubjects::PreActivation`, the same for BASIC
and PRO) creates, or reuses and sets as it would create them, what the import
needs in Triage, and activates nothing: the inactive RS of type `Mesto`, its
Triage user, the group NAME **without an email address**, so nothing can be
sent from it before the activation, accessible to the agent and to the Portal
Tech Account role, and the 700 trigger with the agent as owner. It prints the
activation's checklist, without the issues to import.

**Import** (`Triage::ArchivedIssuesImport`) refuses a municipality that is
active, or without that pre-activation: no group, a group with an email
address, no active 700 trigger or more than one, a trigger without an owner.
The trigger's agent owns every imported ticket, as it owns the municipality's
new ones: one owner of a municipality's tickets. It imports the oldest issues
first, so their tickets get Triage ids roughly in the order the issues were
reported (the jobs run in parallel). `LIMIT` imports only that many, the oldest
of each original state in turn, to try it on production first; another run
imports the rest. The old portal's agent of an
issue (`issues.owner_id`) is not used; agents of the old portal still become
Triage agents with access to the group as authors of the comments they wrote.

Everyone keeps working while it runs: the portal, Triage and the Backoffices
stay public, Triage's `import_mode` setting stays off. Instead each request of
the import carries the header `X-Ops-Import: true`
(`TriageZammadEnvironment.import_client`), and Triage handles that one request
as if it were in import mode (`Ops::ImportRequest` in ops-triage-zammad, only
for a user with `admin.ticket`, the portal's tech account): the ticket and its
articles keep the portal's `created_at`, no trigger, notification or email runs
for them, no webhook goes back to the portal. Every other request and job of
Triage runs as usual.

**Activation** reuses the RS, its Triage user, the group and the trigger, sets
the group's email address, creates the organization and users (BASIC) or
connects the Backoffice (PRO) and activates the municipality. It also
activates the subscriptions of its issues in another state than Archivovaný:
they come from the old portal inactive (`IssueSubscription#active`, the
notifications send only to active ones), so their subscribers hear nothing
until the issues are public. Pass it the same agent: another one gets the
trigger, so new tickets, while the imported ones keep the pre-activation's.

```mermaid
flowchart TD
  A[municipality archived, inactive] --> P[pre_activate: inactive RS, its Triage user,<br/>group without email address, 700 trigger with the owner]
  P --> D[import: SyncIssueToTriageJob import: true<br/>for each issue since 2020 not in Triage]
  D --> F[Triage, X-Ops-Import: ticket in group NAME, owned by<br/>the trigger's agent, with its created_at, then its comments]
  F --> E[portal: state ← archived_state, saved with the ticket's id,<br/>no notification of its subscribers]
  E --> G[the issue stays hidden:<br/>its municipality is archived]
  G --> H[activate_basic / activate_pro, all imported<br/>sets the group's email address, makes the issues public]
```

Each issue is taken out of the archive (its state becomes its
`archived_state`) without notifying its subscribers (`Issue#importing`), and
sent as `SyncIssueToTriageJob` always did with `import: true`. The state is
saved together with the ticket's id: when the job fails before, the issue stays
archived and not in Triage, its retry or another run of the task imports it.
An issue of a city part goes into the group of its city part when Triage has
one (`Bratislava::Staré Mesto`), otherwise into the municipality's, the one its
700 trigger routes every city part to (Žilina). An imported update of the old
portal gets its verification ticket accepted and closed (see 04).

`bin/rails triage:simulate_import MUNICIPALITY_ID=… TRAFFIC_MUNICIPALITY_ID=…`
(local development and PR previews, `Triage::ImportSimulation`) pre-activates
a seeded archived municipality with the seeds' volunteer, imports it while
citizens report and comment issues in an active one for as long as the import
runs, then checks both: every imported issue is in Triage, still hidden, no
webhook, notification or email (Mailpit) mentions it, a sample of tickets keep
their dates and got no trigger article; the new issues were routed by their
700 trigger and emailed about as usual.

`bin/activate-seeded-municipalities` runs it with `YES=1` for every seeded
inactive municipality, see "Seeded data" in the README. The seeded issues are
not sent to Triage.

What it doesn't handle:

- **No rollback for Triage.** If step C–G fails, the portal still has the
  inactive municipality and RS, and Triage has a partial setup. A re-run fails
  validation on the already-created group or organization. The cleanup is
  manual.
- City parts with their own RS (Bratislava, Košice), see
  [Municipality with city parts](#municipality-with-city-parts).
- PRO setup, see [`activate_pro`](#pro-municipality-responsible_subjectsactivate_pro) and
  [`upgrade_to_pro`](#basic-to-pro-responsible_subjectsupgrade_to_pro).

## PRO municipality: `responsible_subjects:activate_pro`

```
bin/rails responsible_subjects:activate_pro \
  MUNICIPALITY_ID=1234 \
  TRIAGE_ZAMMAD_AGENT_EMAIL=volunteer@… \
  BACKOFFICE_URL=https://stupava.odkazprestarostu.sk/ [DRY_RUN=1]
```

Like `activate_basic`, with the same checks on the agent, the municipality and its RS, the same reuse of an existing group
and trigger with the fixes to do by hand in Triage, and the same confirmation
of the municipality. It also refuses a `Connector::Tenant` named NAME,
and points an active BASIC RS to `upgrade_to_pro`. Code:
`app/models/responsible_subjects/pro_activation.rb`, tested in
`test/models/responsible_subjects/pro_activation_test.rb`.

1. Portal: RS NAME of the municipality as `activate_basic` does, with
   `pro` true and no email (step A above).
2. Triage: RS user, group NAME for the volunteer and the 700 trigger
   (steps B, C, E and F above). No organization and no users, the
   municipality works its tickets in the Backoffice, so Triage emails nobody.
3. Portal: `Client` and `Connector::Tenant` (`BACKOFFICE_URL`,
   `CONNECTOR_WEBHOOK_URL`, generated keys, `API_TOKEN` and `WEBHOOK_SECRET`
   generated unless passed), then the municipality and the RS active.

It prints the Backoffice's environment (`OPS_RESPONSIBLE_SUBJECT(_ID)`,
`WEBHOOK_TENANT_ID`, `API_TOKEN`, `WEBHOOK_SECRET`, `OPS_CONNECTOR_URL`),
deploy the Backoffice with it. Like `activate_basic`, Triage changes are not rolled back
when a step fails.

## Basic to PRO: `responsible_subjects:upgrade_to_pro`

```
bin/rails responsible_subjects:upgrade_to_pro MUNICIPALITY_ID=1234 \
  BACKOFFICE_URL=https://malacky.odkazprestarostu.sk/ [DRY_RUN=1] [YES=1]
```

For the active BASIC RS of type `Mesto` of the municipality, named NAME, with
its Triage user, group and 700 trigger. It refuses a municipality without
such an RS or with several, a PRO or inactive RS, an RS with an active
`Client`, and a `Connector::Tenant` named NAME other than the one a downgrade
disabled. It lists the changes and asks to confirm them (`YES=1` skips it).
Code: `app/models/responsible_subjects/pro_upgrade.rb`, tested in
`test/models/responsible_subjects/pro_upgrade_test.rb`.

1. Triage: keeps the RS user, group NAME and the 700 trigger as they are,
   including the volunteer the trigger assigns tickets to.
2. Triage: takes every user of organization NAME out of it, role Externý
   zodpovedný subjekt becomes Customer, so Triage no longer emails them about
   the municipality's tickets (ops#1343), then deletes the organization. When
   Zammad refuses (tickets still belong to it), it deactivates it, logs that
   and goes on, the Triage UI can't delete organizations either
   (`ResponsibleSubjects::OrganizationRemoval`).
   Each user goes through `UpdatePortalUserFromTriageJob` right away, so the
   portal makes them `User::Citizen` even when Triage's `user.updated` webhook
   doesn't reach it. Their RS comments stay, they belong to the RS, not to
   the user. The users stay in Triage and in the portal, what should happen
   to them is not decided yet.
3. Portal: `Client` and `Connector::Tenant` as `activate_pro` does, or enables
   the ones a downgrade disabled, with the new URL, token and secret. The
   Tenant keeps its id (`WEBHOOK_TENANT_ID`) and its `Connector::Issue`s.
   Sets `pro` on the RS.

It prints the Backoffice's environment like `activate_pro`.

## PRO to basic: `responsible_subjects:downgrade_to_basic`

```
bin/rails responsible_subjects:downgrade_to_basic MUNICIPALITY_ID=1234 \
  USERS=podatelna@malacky.sk,jan.novak@malacky.sk [DRY_RUN=1] [YES=1]
```

For the active PRO RS of type `Mesto` of the municipality, named NAME, with an
active `Client`, its Triage group and 700
trigger, and no organization NAME in Triage. The municipality's tickets are
all in Triage, the Backoffice had copies, so nothing moves back. It refuses a
user of USERS who is in a Triage organization or is a user of another RS in
the portal. It lists the changes and asks to confirm them (`YES=1` skips it).
Code: `app/models/responsible_subjects/pro_downgrade.rb`, tested in
`test/models/responsible_subjects/pro_downgrade_test.rb`.

1. Triage: keeps the RS user, group NAME and the 700 trigger.
2. Triage: organization NAME and its users as `activate_basic` does (step G
   above). A user already in Triage, e.g. a Customer left by the upgrade,
   joins the organization instead and keeps its other roles.
3. Portal: disables the `Client` (`active` false, the API refuses its tokens)
   and the `Connector::Tenant` (`inactive`, the Connector webhooks refuse it),
   sets `pro` false and the RS email to the first of USERS. A later
   `upgrade_to_pro` enables them again.

Stop the Backoffice after the downgrade.

### Locally

`bin/activate-seeded-municipalities` activates Malacky with `activate_pro` and Trnava with `activate_basic` and then
`upgrade_to_pro`, each when its local Backoffice (`bin/ops`) answers, see
"Seeded data" in the README. The seeds make every responsible subject BASIC,
only these tasks make one PRO.

## A volunteer leaves

Their 700 triggers and tickets go to other volunteers with the Triage rake tasks
[`ops:owner_handover`](https://github.com/slovensko-digital/ops-triage-zammad/blob/main/zammad/lib/tasks/ops/owner_handover.rake).
Locally, Triage has volunteers without municipalities to hand them over to:
`jana.zelena@example.org`, `marek.kovac@example.org` and
`eva.horvathova@example.org` (`dev/setup_users.rb` in ops-triage-zammad).

## Portal login

Rodauth: `app/misc/rodauth_main.rb`, views in `app/views/rodauth/`, emails in
[09](09-emails.md#portal--anyone-rodauthmailer). Every way in needs a verified
account (`status` `verified`); a citizen verifies the email after registering.

| Way in | Route | Citizen | RS user |
|---|---|---|---|
| Email and password | `/login` | yes | refused with 403 and "Pre tento účet je povolené prihlásenie iba cez email." (`before_login_attempt`) |
| Email link (magic link) | "Prihlásiť sa cez email" on `/login` → `/email-auth-request` → email → `/email-auth?key=` (10 min) → "Prihlásiť" | yes | yes, the usual way |
| Google / Facebook | `/auth/google`, `/auth/facebook`, only when `GOOGLE_*` / `FACEBOOK_*` are set | yes. An unknown email registers a new citizen, verified at once; an unverified account with the same email gets verified | yes, when the Google / Facebook email is the RS user's email or the identity was linked before (e.g. while a citizen). The portal tells RS users only about the email link (the refused password login, the password reset email), so as not to confuse them: most municipalities have no Google Workspace, so Google / Facebook is of little use to them |

- `/email-auth-request` is titled "Prihlásenie cez email", or "Prihlásenie pre
  samosprávy" with `?force_rs_login` (the issue links in Triage emails to an RS,
  see [04](04-resolution.md#1-basic-rs-email-then-the-portal-observed), and
  the email below). `?email=` fills in the address.
- A login link or a password reset email is not sent again within 5 minutes
  (Rodauth's resend interval); the page says one was sent recently.
- Every login sets the remember cookie (`after_login { remember_login }`), and
  its deadline is extended on use. A banned user is logged out on their next
  request (`check_banned_user`).
- After login the user returns to Rodauth's `session[:login_redirect]`: the
  page that required login (`login_return_to_requested_location?`), or the
  issue of a `force_rs_login` link.

**Password reset** ("Zabudnuté heslo?" → `/reset-password-request`): a citizen
gets a link to `/reset-password?key=`. An RS user gets the email that the
password can't be changed, because RS accounts log in via email, with a button
to `/email-auth-request?force_rs_login&email=…` (`create_reset_password_email`).
The reset key is still created, only so that the resend interval applies; it is
never sent. The `/login` page also tells users of the old portal to request a
new password before their first login.

**RS users and the password.** An RS user created in Triage gets a random
password, which nobody knows. The profile settings still offer "Zmeniť heslo",
"Zmeniť email" and "Vymazať" (close account), and Rodauth asks for the current
password in each, so an RS user can't use any of them.

When someone cannot log in, `/admin/users` (admins only, no link to it) shows
whether the portal has their account, its type, status, RS, Triage
`external_id`, login methods (password, Google / Facebook) and any unused
verification, magic link or password reset email. For an RS user the password
shows "nepoužíva sa", and a password reset request shows as "Žiadosť o zmenu
hesla … poslaný e-mail, že heslo nie je možné zmeniť"
(`User::LoginState#password_login?`).

## Users across systems

A user is created either in the portal (citizen registration) or in Triage
(an agent adds them, e.g. when onboarding an RS). The portal sends a user to
Triage on their first activity, and Triage sends changes back through the
`user.updated` webhook → `Triage::UpdatePortalUserFromTriageJob`. Triage sends
it when a user is created with an organization and on every save of a user,
in the admin UI's user form or through the API. A user added to an
organization through the organization's members, or by email domain, is not
sent: they reach the portal only when they are saved again. There are no
agreed rules for the resulting state of a user in both systems, so the table
below describes what the code does today, gaps included. Deciding those rules
is the epic [ops#1350](https://github.com/slovensko-digital/ops/issues/1350).

| Event | Where it starts | Effect |
|---|---|---|
| Citizen registers (password / Google / Facebook) | Portal (Rodauth) | `User::Citizen`; email verify; onboarding; SMS phone verification (AWS) for full access. Without `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_REGION` or `AWS_PINPOINT_PROTECT_CONFIGURATION_ID`, locally or in a preview (`Rails.env.development?` / `Preview.enabled?`, `SendVerificationCodeJob.sms_skipped?`) the job only generates the code and the phone and code forms say no SMS will come and how to read the code in the Rails console; elsewhere the job raises `NotConfiguredError`, which goes to Rollbar without a retry, and the forms show nothing. Wrong credentials fail and retry like any job error |
| Citizen's first issue | Portal → Triage | customer `ops-user-<id>`, role Portal User, `origin=portal` |
| Citizen renames | Portal | `SyncUserUpdateToTriageJob` + `SyncUserUpdateToBackofficeJob` (all active tenants) |
| Citizen closes account | Portal | `User#anonymize!` changes `firstname`, which fires the rename sync: the Triage customer becomes "Anonym …" with an empty last name (`zammad_api_client.rb:523-530`). Their articles in Triage (including the original description) stay |
| Volunteer bans a user | Triage user `banned` → `user.updated` | portal `banned`, and `check_banned_user` logs them out. Only for Triage users with `origin=portal` (citizens). RS users created in Triage (`create_user!`) have no `origin`, so the ban is not copied and they keep logging in |
| Volunteer deactivates a user | Triage user `active` → `user.updated` | nothing. The job ignores `active` |
| User added to an organization named like an RS | Triage → `user.updated` | only the organization counts, the Triage role is ignored. The portal user (matched by `external_id`, then by email) becomes or is created as `User::ResponsibleSubject` (verified, onboarded, random password; logs in as in [Portal login](#portal-login)). First name, last name and email are copied from Triage. A user matched by email keeps its old `external_id` |
| Portal citizen added to that organization | Triage → `user.updated` | same as above. The citizen's Triage customer has `firstname = display_name`, no last name and no email, so the portal name is mangled and the email is overwritten with an empty value unless the agent fills it in. Nobody tells them that their password stopped working; the login form and the password reset then behave as for any RS user ([Portal login](#portal-login)). A Google / Facebook identity linked while they were a citizen keeps working |
| User removed from that organization | Triage → `user.updated` | back to `User::Citizen`. Their RS comments and subscriptions stay as they are |
| Name or email changed in Triage | Triage → `user.updated` | copied only while the user is in an RS organization. Citizens are not updated |
| RS user edits their profile | Portal | `SyncUserUpdateToTriageJob` looks up the login `ops-user-<id>` only. RS users created in Triage have their email as login, so nothing is synced |
| RS renamed | — | `subject_name` is the join key to the Triage organization and the `responsible_subject` label. A rename breaks the email recipients and the RS user mapping |

## Open issues

Known problems in this flow, tracked in the private `slovensko-digital/ops` repo. When one is fixed, update the section above in the same PR and remove its row.

| Issue | Section | Problem |
|---|---|---|
| [ops#1341](https://github.com/slovensko-digital/ops/issues/1341) | [Basic municipality: `responsible_subjects:activate_basic`](#basic-municipality-responsible_subjectsactivate_basic) | `activate_basic` has no Triage rollback |
| [ops#1343](https://github.com/slovensko-digital/ops/issues/1343) | [Basic to PRO: `responsible_subjects:upgrade_to_pro`](#basic-to-pro-responsible_subjectsupgrade_to_pro) | A PRO RS with Externý email users gets everything twice. `upgrade_to_pro` removes them, PRO municipalities set up by hand before it may still have them |
| [ops#1347](https://github.com/slovensko-digital/ops/issues/1347) | [PRO municipality: `responsible_subjects:activate_pro`](#pro-municipality-responsible_subjectsactivate_pro) | Backoffice `API_TOKEN` rotation is ignored after the first deploy |
| [ops#1350](https://github.com/slovensko-digital/ops/issues/1350) | [Users across systems](#users-across-systems) | Epic: no agreed sync rules for users between the portal and Triage, so bans, deactivation, organization and role changes leave inconsistent data |
| [ops#1315](https://github.com/slovensko-digital/ops/issues/1315) | [Users across systems](#users-across-systems) | An RS user deactivated in Triage can still log in to the portal |
| [ops#1304](https://github.com/slovensko-digital/ops/issues/1304) | [Users across systems](#users-across-systems) | An RS comment crashes when the RS has no `external_id` in Triage |
| [ops#1306](https://github.com/slovensko-digital/ops/issues/1306) | [Users across systems](#users-across-systems) | The "user already exists" fallback never runs on a duplicate Triage login |

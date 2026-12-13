# Odkaz pre starostu

The citizen portal of [Odkaz pre starostu](https://novy.odkazprestarostu.sk), a Rails app on PostgreSQL with
PostGIS. Issues reported here are worked by volunteers in Triage and by municipalities in their own Backoffice, both
Zammad.

## How it works

[docs/how-it-works/](docs/how-it-works/README.md) maps what users can do and how data syncs between the
portal, Triage and Backoffice: the issue lifecycle, which action triggers what, emails,
scheduled jobs, test coverage per flow, and the open issues that affect each flow.
Update the matching file there when you change a flow.

## Prerequisites

Tested on macOS and Linux.

1. **Ruby** through [asdf](https://asdf-vm.com), which installs the version pinned in `.tool-versions`. Don't
   install Ruby or Rails by hand.

   ```bash
   # macOS, with Homebrew; on Linux see https://asdf-vm.com/guide/getting-started.html
   brew install asdf openssl@3 readline libyaml gmp autoconf
   asdf plugin add ruby
   ```

   Then put asdf's shims on your `PATH` as its [guide](https://asdf-vm.com/guide/getting-started.html) says, for
   zsh add `export PATH="${ASDF_DATA_DIR:-$HOME/.asdf}/shims:$PATH"` to `~/.zshrc`. mise or rbenv work too, they
   read `.tool-versions` or `.ruby-version`.
2. **System libraries**, including the PostgreSQL client: `db:prepare` loads `db/structure.sql` with `psql`.

   ```bash
   # macOS, with Homebrew (https://brew.sh)
   brew install pkg-config libexif vips libpq && brew link --force libpq

   # Ubuntu, Debian
   sudo apt install pkg-config libexif-dev libvips libpq-dev postgresql-client libcurl4-openssl-dev tzdata
   ```

3. **[Docker](https://docs.docker.com/get-started/get-docker/)**, `docker compose up -d` starts PostgreSQL 17 with
   PostGIS 3.6 from `docker-compose.yml`.

   <details>
   <summary>Use your own PostgreSQL instead of Docker</summary>

   It has to be PostgreSQL 17 with PostGIS 3.6, e.g. Postgres.app, on port 5432. Create the role from
   `DATABASE_URL` in `.env`, it has to be a superuser to create the PostGIS extension:

   ```bash
   # macOS (Homebrew, Postgres.app)
   psql postgres -c "CREATE ROLE ops LOGIN SUPERUSER PASSWORD 'ops';"
   # Linux
   sudo -u postgres psql -c "CREATE ROLE ops LOGIN SUPERUSER PASSWORD 'ops';"
   ```

   Then skip `docker compose up -d`. A Postgres listening on port 5432 takes it first, the portal then uses it, and
   `bin/ops` leaves the Docker one off.

   </details>

## Run only the portal

To work on the portal itself, e.g. the frontend, without Triage and the Backoffices:

1. Clone the repo as `portal` into a folder `ops/`, the project's folder: Triage, the Backoffice and the environments
   of [`bin/worktree`](#work-on-several-branches-at-once) go next to it. Then install Ruby:

   ```bash
   mkdir ops && cd ops
   git clone https://github.com/slovensko-digital/ops-portal.git portal && cd portal
   asdf install   # or mise install, rbenv install; check with ruby -v
   ```

2. Copy the local settings:

   ```bash
   cp .env.sample .env
   ```

3. Start Postgres:

   ```bash
   docker compose up -d
   ```

4. Install the gems, create and seed the database:

   ```bash
   bin/setup --skip-server
   ```

5. Import the municipality boundaries, the new issue wizard finds the municipality by them. It downloads them from
   ZBGIS once (to `tmp/`), it takes a few minutes:

   ```bash
   bin/rails municipality_boundaries:download_and_import_municipalities
   ```

6. Start the portal (Rails server and the Sass watcher, `Procfile.dev`) on http://localhost:3000:

   ```bash
   bin/dev
   ```

Log in as a [seeded user](#seeded-data), emails are at http://localhost:3000/letter_opener. Every day:
`docker compose up -d`, then `bin/dev`. `bin/setup --reset --skip-server` wipes the database and seeds it again,
import the boundaries again after it.

What doesn't work without the rest of the stack, and in both setups:

- New issues can be reported only in Bratislava, the only municipality the seeds activate. Nothing reaches Triage:
  the jobs that send issues there fail in http://localhost:3000/admin/good_job. To work on a flow between the
  portal, Triage and a Backoffice, run the whole stack instead.
- The new issue wizard's suggestions and checks and the comment moderation need `GEMINI_API_KEY` in `.env`. The seeds
  publish the AI prompts from `db/seeds/fixtures/ai_prompt_*.md`, edit them at http://localhost:3000/admin/prompt_playground.
- Google and Facebook login need `GOOGLE_*` and `FACEBOOK_*`.

## Run the stack locally

The portal, a local Triage and local Backoffices, to click through the whole flow:

1. Install the [prerequisites](#prerequisites). Docker is needed here even with your own PostgreSQL, Triage and the
   Backoffices run in it. Give it about 4.5 GB of memory (about 1.5 GB per Zammad: Triage and two Backoffices).

2. Clone [ops-triage-zammad](https://github.com/slovensko-digital/ops-triage-zammad) and
   [ops-backoffice-saas](https://github.com/slovensko-digital/ops-backoffice-saas) next to this repo, in `ops/`, as
   `triage-zammad` and `backoffice-saas`:

   ```bash
   cd .. && git clone https://github.com/slovensko-digital/ops-triage-zammad.git triage-zammad \
     && git clone https://github.com/slovensko-digital/ops-backoffice-saas.git backoffice-saas && cd portal
   ```

3. Install the gems:

   ```bash
   bundle install
   ```

4. Start the stack. It copies `.env` from `.env.sample`, starts Postgres, creates and seeds the database, starts
   Triage and Malacky's Backoffice and waits until they answer. The first start takes a few minutes.

   ```bash
   bin/ops up
   ```

5. Set up the seeded municipalities in the fresh Triage, see [Seeded data](#seeded-data):

   ```bash
   bin/activate-seeded-municipalities
   ```

6. Start the portal (Rails server and the Sass watcher, `Procfile.dev`) and open http://localhost:3000,
   see [Local URLs](#local-urls):

   ```bash
   bin/dev
   ```

Every day: `bin/ops up`, then `bin/dev`.

`bin/ops` starts the Docker Postgres unless your own server answers on its port. Triage and the Backoffices keep
their databases there too, next to the portal's, so one connection reaches all of them, see
[Local URLs](#local-urls). They reach it from Docker on `host.docker.internal:5432`. On Linux your own server has to
listen on the Docker bridge too (`listen_addresses` and `pg_hba.conf`), the Docker Postgres does already.

## bin/ops commands

`bin/ops` starts, stops and resets the local stack: the portal's Postgres and database, Triage and the Backoffices.
It never starts the portal itself, that is `bin/dev`. Run it without arguments to see its commands:

```
$ bin/ops
Commands:
  bin/ops up [--backoffices=LIST] [--build]   # Start Postgres, Triage and the Backoffices, prepare the database
  bin/ops down                                # Stop them all, keep the data
  bin/ops status                              # Show what runs, its URLs and Docker memory
  bin/ops reset [--backoffices=LIST] [--yes]  # Wipe them all and the portal's data, then start them like a first up
  bin/ops logs TARGET [SERVICE]               # Follow the logs of portal, postgres, triage or a Backoffice

Then bin/activate-seeded-municipalities on a fresh Triage, and bin/dev.

Without --backoffices, up and reset start the Backoffices set up before, running or stopped, Malacky when there are
none. reset always wipes every Backoffice, then starts only these.

Options:
        --backoffices=LIST           up, reset: Backoffices to start, e.g. malacky,trnava or none
        --build                      up: rebuild the Zammad images
        --yes                        reset: don't ask
```

`up` and `reset` start the Backoffices in `--backoffices` (`none`: only Triage). Without it they start the ones set
up before, running or stopped (each has a `.env.<instance>` in `../backoffice-saas`), Malacky when there are
none. So after `up --backoffices=none` a plain `reset` starts the stopped Backoffices again. The list of Backoffices
is in `config/local_backoffices.yml`.

`bin/ops` only touches the compose projects `ops-triage-zammad`, `ops-backoffice-<instance>`, the container
`ops-postgres` and the databases `ops_triage_development` and `ops_backoffice_<instance>_development` in it, other
projects (e.g. `ops-triage-e2e`) keep running. It starts Triage with `docker-compose.ops-postgres.yml`, which leaves
out Triage's own Postgres, the Backoffices' `dev/compose` does the same. In an environment of `bin/worktree` these
names have the environment in them, see [Work on several branches at once](#work-on-several-branches-at-once).

### up

Gets the stack ready, also on a fresh clone: Postgres, `db:prepare` (creates and seeds a new database, migrates an
existing one), Triage and the Backoffices, all at once, then waits until each Zammad answers. It stops the
Backoffices that are not picked, they keep their data. `--build` rebuilds the Zammad images after a pull in
`ops-triage-zammad` or `ops-backoffice-saas`.

```bash
bin/ops up
bin/ops up --backoffices=malacky,trnava
bin/ops up --backoffices=none
bin/ops up --build
```

With `--backoffices=none` the PRO municipalities stay PRO in the portal, their issues' Connector jobs fail in
`/admin/good_job` until their Backoffice runs. Use the other municipalities, or `bin/ops reset --backoffices=none`
and `bin/activate-seeded-municipalities` to have all of them BASIC. A Backoffice added by `up` after the activation
stays unused, its municipality is BASIC: `bin/ops reset --backoffices=malacky,trnava`, then activate.

### down

Stops Triage, the Backoffices, then the Docker Postgres, the data stays. Stop `bin/dev` with Ctrl-C.

```bash
bin/ops down
```

### status

Shows what runs, its URLs, the databases with how to connect to them, and how much Docker memory it uses. `up` and
`reset` show it when they are done.

```
$ bin/ops status
Portal              stopped (bin/dev)  http://localhost:3000
Postgres            running            localhost:5432                                                0.1 GB
Triage              ready              http://localhost:8080, Mailpit http://localhost:8025          1.2 GB
Backoffice malacky  ready              http://malacky.localhost:8081, Mailpit http://localhost:8026  1.1 GB
Backoffice trnava   ready              http://trnava.localhost:8082, Mailpit http://localhost:8027   1.1 GB

Databases on localhost:5432: ops_backoffice_malacky_development, ops_backoffice_trnava_development, ops_development, ops_test, ops_triage_development
Connect: psql postgresql://ops:ops@localhost:5432/<database>
  without psql: docker exec -it ops-postgres psql -U ops -d <database>

Docker memory: 3.6 GB used of 8.2 GB (about 1.5 GB per Zammad)
```

### reset

Wipes Triage and every Backoffice with their volumes and databases, the portal's uploaded files (`storage/`), logs, `tmp/` and the
portal database (`db:reset`), then gets everything ready like a first `up`, with Triage and the Backoffices rebuilt
from their checked out branches (`--build`). It asks first, `--yes` doesn't. Stop
`bin/dev` first, `bin/ops` refuses while port 3000 is in use. Then run `bin/activate-seeded-municipalities` and
`bin/dev`.

It always wipes every Backoffice, also the ones it doesn't start again. Without `--backoffices` it starts again
the ones set up before, e.g. both after `up --backoffices=malacky,trnava`. `--backoffices` changes which ones, for
the activation that follows: `malacky,trnava` makes both municipalities PRO, `none` makes all of them BASIC. A
Backoffice left out is not set up any more (its `.env.<instance>` is removed), the next `up` and `reset` don't start
it.

```bash
bin/ops reset                                  # the Backoffices set up before
bin/ops reset --backoffices=malacky,trnava     # both, Malacky and Trnava become PRO
bin/ops reset --backoffices=none               # no Backoffice, every municipality becomes BASIC
bin/ops reset --yes                            # don't ask
```

Always reset the portal, Triage and the Backoffices together, with their volumes and databases. Resetting only the portal leaves
tickets, groups and triggers in Triage for issues and municipalities the portal no longer has. The reseeded portal
starts its issue ids at 300300 again, and a Backoffice that kept its tickets refuses a ticket number `OPS-<id>` it
already has: the Connector job then fails in `/admin/good_job` with "Please contact your administrator". A reset
also applies a changed Triage `WEBHOOK_SECRET`, Triage sets it on webhooks only when seeding.

Portal only, without Triage: `rm -rf storage/[!.]* && bin/rails db:reset`, with `bin/dev` and consoles stopped.

### logs

Follows the logs of the portal (`log/development.log`), Postgres, Triage or a Backoffice, optionally of one compose
service.

```bash
bin/ops logs portal
bin/ops logs triage zammad-railsserver
bin/ops logs malacky
```

## Work on several branches at once

`bin/worktree` gives each branch an environment: a folder in the project's folder `ops/`, next to the clones, with a
worktree of this repo on the branch. Triage and the Backoffice are a worktree on the same branch when the branch
changes them, otherwise a link to their clone, the same rule as the [PR previews](#pr-preview-environments) (the
branch of the same name, `main` when there is none).

```
ops/                                             the project's folder
  portal, triage-zammad, backoffice-saas         the clones, keep them on main: the environment main
  admin-home/portal                              worktree on feat/admin-home
  admin-home/triage-zammad -> ../triage-zammad   link to the clone, the branch doesn't change Triage
  admin-home/backoffice-saas -> ../backoffice-saas
  opsi-links/portal                              worktree on feat/opsi-links
  opsi-links/triage-zammad                       worktree on feat/opsi-links
  opsi-links/backoffice-saas -> ../backoffice-saas
```

Each environment has databases, a Triage and Backoffices of its own: its migrations, seeds and tickets don't reach
the others. They share the ports and the Postgres, so one stack runs at a time: `bin/ops up` in an environment stops
the Triage and the Backoffices of the others, their data stays, and warns when `bin/dev` of another one runs on port
3000 (Triage sends its webhooks there). Tests need no stack, they run in several environments at once.

```
$ bin/worktree
Commands:
  bin/worktree new BRANCH [--name=NAME] [--triage] [--backoffice]  # Environment for a new or an existing branch
  bin/worktree pr NUMBER [--name=NAME]                             # Environment for a pull request
  bin/worktree add triage|backoffice [NAME]                        # Worktree on the branch instead of the link
  bin/worktree list                                                # Environments, their branches, which one runs
  bin/worktree rm NAME [--yes]                                     # Remove it, its data and its merged branches
```

Test a pull request locally, from any checkout:

```bash
bin/worktree pr 284                  # also from a fork; Triage and the Backoffice on its branch when they have one
cd ../triage-trigger-districts/portal          # from the clone, bin/worktree prints where
bin/ops up                           # builds the images of its own Triage the first time
bin/activate-seeded-municipalities
bin/dev
```

Start new work, the branch starts from `origin/main`:

```bash
bin/worktree new feat/admin-home     # the environment admin-home, Triage and the Backoffice linked to their clones
bin/worktree new fix/x --triage      # with a worktree of Triage on fix/x from the start
bin/worktree add triage              # later, in the environment: Triage on its branch instead of the link
bin/ops up --build                   # after add, and after changing Triage or the Backoffice
```

Clean up after the merge, with its `bin/dev` stopped:

```bash
bin/worktree rm admin-home
```

`rm` lists what it removes and asks first: the worktrees and links, the databases, the Docker containers, volumes
and images of its Triage and Backoffices, and the branches that are in `origin/main`. A branch that isn't, e.g.
squash merged or not merged yet, stays, `rm` prints how to delete it. It refuses while a worktree has uncommitted or
untracked files.

`new` copies `.env` from the clone, writes the environment's databases into `.env.development.local` and
`.env.test.local`, links the boundary downloads of `tmp/`, installs the gems and creates the test database. The
names:

| | `main` | the environment `admin-home` |
|---|---|---|
| Portal databases | `ops_development`, `ops_test` | `ops_development_admin_home`, `ops_test_admin_home` |
| Triage | compose project `ops-triage-zammad`, database `ops_triage_development` | `ops-triage-zammad-admin-home`, `ops_triage_development_admin_home` |
| Backoffice Malacky | http://malacky.localhost:8081, compose project `ops-backoffice-malacky`, database `ops_backoffice_malacky_development` | http://malacky-admin-home.localhost:8081, `ops-backoffice-malacky-admin-home`, `ops_backoffice_malacky_admin_home_development` |

The ports are the same in each environment, see [Local URLs](#local-urls). `bin/lib/environment.rb` makes the
names, `bin/ops` and `bin/activate-seeded-municipalities` use them. Keep the clones on `main`: the links run
whatever is checked out there. `bin/ops` refuses to run in a worktree made without `bin/worktree`, it would use
the databases of `main`.

### Move to this layout

The clones go next to each other into one folder, `ops/` is the name we suggest, without the `ops-` of their repos'
names. From clones named after their repos, with `bin/dev` stopped:

```bash
cd ops   # the folder with the clones
mv ops-portal portal && mv ops-triage-zammad triage-zammad && mv ops-backoffice-saas backoffice-saas
for repo in portal triage-zammad backoffice-saas; do git -C "$repo" worktree repair; done   # their worktrees find them again
cd portal && bin/ops up   # recreates the containers from the renamed folders, the data stays
```

A worktree made before by `git worktree add` (e.g. `ops-portal-admin-home` next to the clones) has no environment of
its own, `bin/ops` refuses to run in it: commit or stash its changes, `git worktree remove` it and make it again with
`bin/worktree new <its branch>`. Replace a second clone (e.g. `ops-portal-2`) the same way: push its branch, remove
it, then `bin/worktree new <its branch>`.

## Local URLs

| What | URL | Login |
|---|---|---|
| Portal | http://localhost:3000 | [seeded users](#seeded-data) |
| Portal jobs | http://localhost:3000/admin/good_job | |
| Portal emails | http://localhost:3000/letter_opener | |
| Triage | http://localhost:8080 | `admin@example.org` or volunteer `dobrovolnik@example.org`, `PASSword123` |
| Triage emails (Mailpit) | http://localhost:8025 | |
| Backoffice of Malacky | http://malacky.localhost:8081 | `admin@example.org` / `PASSword123` |
| Backoffice of Malacky emails (Mailpit) | http://localhost:8026 | |
| Backoffice of Trnava (`--backoffices=malacky,trnava`) | http://trnava.localhost:8082 | `admin@example.org` / `PASSword123` |
| Backoffice of Trnava emails (Mailpit) | http://localhost:8027 | |
| Databases of the portal, Triage and the Backoffices | `postgresql://ops:ops@localhost:5432/<database>`: `ops_development`, `ops_triage_development`, `ops_backoffice_malacky_development`, `ops_backoffice_trnava_development` | `ops` / `ops` |

Each Backoffice has a host name of its own. Cookies ignore ports, so on the same host name Triage and the
Backoffices log each other out. Chrome and Firefox resolve `*.localhost` without any setup. In an environment of `bin/worktree`
the Backoffices have it in their host name, e.g. http://malacky-admin-home.localhost:8081, the ports stay the same.

Who calls whom: the portal calls Triage at `localhost:8080` and a Backoffice at `localhost:<port>`. Triage and the
Backoffices call the portal at `host.docker.internal:3000` (webhooks signed with `WEBHOOK_SECRET`,
`/connector/backoffice/webhook`, responsible subject search), so `bin/dev` has to be running for their changes to
reach the portal.

### Connect to the databases

The portal, Triage and the Backoffices keep their databases in one Postgres on `localhost:5432` (user `ops`,
password `ops`). Open a shell in one of them:

```bash
psql postgresql://ops:ops@localhost:5432/ops_triage_development       # with the PostgreSQL client
docker exec -it ops-postgres psql -U ops -d ops_triage_development    # without it, inside the Docker Postgres
bin/rails dbconsole                                                   # the portal's database
```

In `psql`, `\l` lists the databases and `\c ops_backoffice_malacky_development` switches to another one. A GUI client
(TablePlus, DBeaver, RubyMine) connects with the same URL.

## Seeded data

After `bin/activate-seeded-municipalities`:

| Municipality | Responsible subject | In Triage |
|---|---|---|
| Banská Bystrica, Trenčín, Nitra, Pezinok, Nižná (Žilinský kraj) | BASIC, Banská Bystrica and Trenčín as a whole with their city parts | group and 700 trigger of the volunteer `dobrovolnik@example.org` (the trigger of Banská Bystrica and Trenčín also matches their city parts), organization with `podatelna@<municipality>.example.com` and `jan.novak@<municipality>.example.com` |
| Malacky | PRO when its Backoffice runs, otherwise BASIC | group and 700 trigger, no organization when PRO |
| Trnava | PRO with `--backoffices=malacky,trnava` (activated BASIC, then upgraded), otherwise BASIC | group and 700 trigger, no organization when PRO |
| Bratislava and its city parts | BASIC, seeded active | nothing, `activate_basic` doesn't support city parts with their own responsible subjects yet |
| Zázrivá, Svätý Jur, Liptovská Teplička, Jarok, Nižná (Trnavský kraj), Žilina with its city parts | archived and inactive like on production, with old issues not in Triage (all Archivovaný, before and since 2020), activate them by hand: `bin/rails responsible_subjects:activate_basic MUNICIPALITY_ID=… USERS=… TRIAGE_ZAMMAD_AGENT_EMAIL=dobrovolnik@example.org` | nothing |

The archived municipalities are the cases of activating an existing one (`db/seeds/archived_municipalities.rb`):
Zázrivá is reused with its RS, Svätý Jur also has its city police, which is left as it is, Liptovská Teplička has no
RS and gets one, Jarok's RS is named `Obec Jarok` and is refused until renamed, and Nižná (Trnavský kraj) shares its name
with the Nižná in Žilinský kraj that `bin/activate-seeded-municipalities` activates, their ids tell them apart. The
one in Žilinský kraj is seeded the way a municipality created in `/admin/municipalities/new` is: inactive, without a
responsible subject or issues, its boundary mapped by its location. Žilina is activated as a whole with its archived city parts, its 700 trigger matches each of them. A database seeded
before they were added gets them by `bin/rails runner 'load "db/seeds/archived_municipalities.rb"'` and
`bin/rails municipality_boundaries:match_municipalities_by_location`. The city parts and Nižná in Žilinský kraj come
by `bin/rails runner 'load "db/seeds/municipalities.rb"'`, then `bin/rails municipality_boundaries:import_all` maps
their boundaries by their location.

New issues in an activated municipality go to the volunteer's group in Triage. The seeded issues stay only in the
portal, the seeds don't send them to Triage.

Portal users, all with the password `password`: `admin@example.com`, `jana@example.com`, `peter@example.com`,
`anonym@example.com`, `novy@example.com` (phone not verified), `citizen1@example.com` … `citizen20@example.com` and
the responsible subject's `stare-mesto@example.com`. Set `DEFAULT_USER_EMAIL` in `.env` to seed a verified account
with your own email too, the emails of `ADMIN_EMAILS` get one each.

## Responsible subject activation

A municipality joins as BASIC or PRO. BASIC works its tickets through Triage's emails, PRO in a Backoffice of its
own. What each task changes is in [docs/how-it-works/08](docs/how-it-works/08-onboarding.md), the Backoffice
connection in [docs/how-it-works/07](docs/how-it-works/07-backoffice-connector.md).

```
$ bin/rails -T responsible_subjects
bin/rails responsible_subjects:activate_basic      # Activate a new BASIC municipality in the portal and Triage
bin/rails responsible_subjects:activate_pro        # Activate a new PRO municipality with its own Backoffice
bin/rails responsible_subjects:downgrade_to_basic  # Downgrade a PRO responsible subject to BASIC
bin/rails responsible_subjects:upgrade_to_pro      # Upgrade a BASIC responsible subject to PRO with its own Backoffice
```

Run a task without arguments for its help. Every task needs `TRIAGE_ZAMMAD_ADMIN_API_TOKEN`, a Triage admin's token
(deployed apps get it as a Kamal secret, `.env.sample` has the local Triage's). Each validates everything first and
changes nothing when something is wrong, `DRY_RUN=1` stops after the validation. Triage changes cannot be rolled
back: when a step fails, the steps printed before it are done.

### BASIC

First create the municipality in `/admin/municipalities/new` (unless it exists, archived) and map its boundary in
`/admin/municipality_boundaries`, the tasks don't create municipalities. They take its id (`MUNICIPALITY_ID`, see
`/admin/municipalities`), as do `upgrade_to_pro` and `downgrade_to_basic`. Without a boundary no issue can be
reported in the municipality, the activations warn about it (⚠ municipality) and go on.

`activate_basic` creates the municipality's responsible subject in the portal, and in Triage the volunteer's
group, the 700 trigger and the municipality's organization with its users, then activates it. Triage emails the
municipality's users about its tickets.

```bash
bin/rails responsible_subjects:activate_basic MUNICIPALITY_ID=1234 \
  USERS="podatelna@nizna.sk, starosta@nizna.sk" TRIAGE_ZAMMAD_AGENT_EMAIL=… DRY_RUN=1
```

### PRO

`activate_pro` creates the same without the organization and users, plus the Backoffice's `Client` and
`Connector::Tenant`. `upgrade_to_pro` makes an active BASIC one PRO and deletes its Triage organization.
`downgrade_to_basic` goes back: it creates the organization again and disables the Backoffice's `Client` and
`Connector::Tenant`, a later `upgrade_to_pro` enables them again. Both ask to confirm, `YES=1` doesn't.

```bash
bin/rails responsible_subjects:activate_pro MUNICIPALITY_ID=1234 \
  TRIAGE_ZAMMAD_AGENT_EMAIL=… BACKOFFICE_URL=https://stupava.odkazprestarostu.sk/ DRY_RUN=1
bin/rails responsible_subjects:upgrade_to_pro MUNICIPALITY_ID=1234 BACKOFFICE_URL=https://malacky.odkazprestarostu.sk/ DRY_RUN=1
bin/rails responsible_subjects:downgrade_to_basic MUNICIPALITY_ID=1234 USERS="podatelna@malacky.sk, jan.novak@malacky.sk"
```

`activate_pro` and `upgrade_to_pro` generate the Backoffice's `API_TOKEN` and `WEBHOOK_SECRET` unless you pass
`BACKOFFICE_API_TOKEN` and `BACKOFFICE_WEBHOOK_SECRET`, and print the environment to deploy the Backoffice with at
the end. After `downgrade_to_basic`, stop the Backoffice, the portal no longer accepts it.

## PR preview environments

Every PR gets its own portal, Triage and Backoffice of Malacky with the seeded data on the dev server, the links are
in a comment of the PR. Triage and the Backoffice run the branch with the same name as the PR's in their repos (`main`
when there is none): for a change in Triage or a Backoffice, open the ops-portal PR from a branch with exactly the
same name, or the preview won't have it. See [preview/README.md](preview/README.md).

## Testing

Create the test database once with `RAILS_ENV=test bin/rails db:prepare` (`bin/worktree new` does it in a new
environment), then run `bin/rails test:all` (system
tests need Chrome). `bin/ci` runs everything CI runs. See [docs/TESTING.md](docs/TESTING.md) for what to test at which
level.

### Click through the flow

A manual end-to-end check across the portal, Triage and the Backoffices, with the stack running.

Triage:
1. Create an issue in an activated municipality, e.g. Nitra (seeded issues are not in the local Triage).
2. The ticket shows up in Triage (if not, check `/admin/good_job`).
3. Work the ticket in Triage: change the state, add a public comment, change the responsible subject.
4. The issue changes in the portal. Emails from Triage (e.g. to the new responsible subject) are in Mailpit.

Backoffice (a PRO municipality), and with Trnava a hand-off from one PRO municipality to another:
1. Create an issue in Malacky in the portal.
2. Accept the ticket in Triage (as `admin@example.org` or `dobrovolnik@example.org`), it shows up in the Backoffice
   of Malacky in group Incoming.
3. In the Backoffice, post a public (not internal) note or change the OPS state, it reaches Triage and the portal.
4. With Trnava: change the responsible subject to Trnava in the Backoffice of Malacky, the ticket shows up in the
   Backoffice of Trnava.
5. Downgrade and upgrade again: `bin/rails responsible_subjects:downgrade_to_basic MUNICIPALITY_ID=<Trnava's id>
   USERS=podatelna@trnava.example.com,jan.novak@trnava.example.com`, Triage emails Trnava again (Mailpit). Then
   `upgrade_to_pro` with Trnava's `BACKOFFICE_*` values from `config/local_backoffices.yml`, the Backoffice of
   Trnava works again.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `role "ops" does not exist`, `password authentication failed for user "ops"`, `extension "postgis" is not available`, or port 5432 already allocated | Another Postgres has port 5432, the portal reaches it instead of the Docker one. Stop it, or set it up as your own server ("Use your own PostgreSQL" in [Prerequisites](#prerequisites)). |
| `unrecognized configuration parameter "transaction_timeout"` | Your Postgres is older than 17. Use the Docker one or upgrade. |
| `failed to execute: psql` | Install the PostgreSQL client, see [Prerequisites](#prerequisites). |
| `bin/ops`: `is a worktree without an environment of its own` | The worktree was made by `git worktree add`, it would share the databases of `main`. Make it with `bin/worktree new <branch>`, see [Work on several branches at once](#work-on-several-branches-at-once). |
| `bin/dev` of a worktree serves the data of `main`, while `bin/rails db:migrate` uses its own database | Its branch has a `bin/dev` that lets foreman load `.env`, whose `DATABASE_URL` names `ops_development`. Rebase the branch on `main`, or run `bin/dev --env /dev/null`. |
| `docker compose`: `permission denied` (Linux) | `sudo usermod -aG docker $USER`, then log out and in. |
| `bin/rails db:test:prepare` drops the development database | Use `RAILS_ENV=test bin/rails db:prepare`. `db:test:prepare` reads `DATABASE_URL` from `.env`, which names the development database. |
| The new issue wizard says "Samospráva nie je zatiaľ zapojená do portálu Odkaz pre starostu" | The municipality boundaries are missing (step 5 of [Run only the portal](#run-only-the-portal)), or the place is outside an active municipality. |

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Only maintainers can push to this repo, open pull requests from a fork.

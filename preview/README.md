# Preview environments

A preview environment runs on the dev server (`dev.slovensko.digital`, the staging server): the portal, Triage and
0-2 Backoffices (Malacky, Trnava), each from a branch, tag or commit, with the seeded data activated by
`bin/activate-seeded-municipalities`. A Backoffice's municipality becomes PRO, the others stay BASIC.

Every PR in ops-portal gets one, `p<PR>`, and anybody with write access can start one by hand (see "By hand"). The PR's
comment, or the summary of the run, has the links, the branches and the commits, and how long the run took. The comment
comes when the first run ends (ready or failed), later runs only edit it: GitHub emails a new comment, not an edit. A
cancelled run, by a newer one (a commit, the PR merged or closed) or by hand, only edits it: a PR merged before its
environment was built gets no comment.

| | URL |
|---|---|
| Portal | `https://<name>.ops.dev.slovensko.digital` |
| Triage | `https://<name>-triage.ops.dev.slovensko.digital` |
| Backoffice Malacky | `https://<name>-malacky.ops.dev.slovensko.digital` |
| Backoffice Trnava | `https://<name>-trnava.ops.dev.slovensko.digital` |
| Mailpit, every email of the apps | `https://<name>-mail.ops.dev.slovensko.digital` |

## A PR's environment

- A PR of an internal developer (author association `OWNER`, `MEMBER` or `COLLABORATOR`) gets one when it is
  opened. Anybody else's gets one when a member adds the label `preview`. A PR from a fork never gets one: its code
  would run on the dev server with the secrets.
- A new commit updates it: new images, the portal runs its migrations, Zammad runs its own. The data stays.
- The label `preview-reset` wipes the data (databases, uploaded files) and starts it like a new one, e.g. after
  changing or deleting a migration. The workflow removes the label again.
- Closing the PR removes it with its data.
- The server runs at most 5 environments (`PREVIEW_MAX_ENVS`), PRs' and by hand together, about 4 GB each with one
  Backoffice, a second one adds to it. When all 5 are taken, a new one doesn't start: the workflow checks it before
  copying anything to the server, and the comment lists the environments there are.

Triage and the Backoffice Malacky run the branch of the same name as the PR's in their repos, `main` when there is none.
A PR's environment has no Backoffice Trnava. A commit in those repos doesn't update it: re-running the PR's last Preview
run does (the comment links it), with the latest commits of their branches. A re-run of a reset only updates.

## By hand

Actions, "Preview environment", "Run workflow" (`.github/workflows/preview-environment.yml`, it shows up there once it is
on `main`):

- name: the URLs' prefix, e.g. `ai-demo`. `p<number>` belongs to the PRs. Not a host name another app has already
  (`triage` and `malacky` are staging's), and not ending with `-triage`, `-mail`, `-malacky` or `-trnava` (those are
  the hosts of another environment): the run stops before building and says so.
- action: `up` starts or updates it and keeps its data, `reset` wipes the data first, `down` removes it. It stays until
  `down`, mind the limit of the server.
- portal, triage (`main` by default), backoffice_malacky, backoffice_trnava (empty by default, no Backoffice): a branch,
  a tag or a full commit SHA.

Once started, its Backoffices stay: another set of Backoffices needs `reset`. To update, reset or remove it, run the
workflow again with the same name and another action, the run's summary has the commands.

```bash
gh workflow run preview-environment.yml -R slovensko-digital/ops-portal -f name=ai-demo -f portal=feat/ai \
  -f backoffice_malacky=main -f backoffice_trnava=feat/upgrade
```

## Logins

- Portal and Mailpit: basic auth, user `ops`, password `PORTAL_PASSWORD` of the GitHub environment `preview`.
  Then the seeded users, e.g. `admin@example.com` / `password` (see "Seeded data" in README.md), and the people of
  `ADMIN_EMAILS` (the GitHub environment `preview`) with the same password, verified, with the terms accepted, and
  admins (GoodJob at `/admin/good_job`). They are seeded on the first start: after a change of `ADMIN_EMAILS` an
  environment gets them with a reset.
- Google: any Google account, it registers a new citizen as on staging (see "Google login"). Facebook doesn't work yet.
- Triage and Backoffice: `admin@example.org`, and in Triage the volunteer `dobrovolnik@example.org`, both with
  `ZAMMAD_ADMIN_PASSWORD` of the GitHub environment `preview`.

## How the layers fit

```
browser ── DNS *.ops.dev.slovensko.digital ──▶ dev server :443 ──▶ kamal-proxy ──(host name)──▶ a container
                                                                       │
                                     ┌─────────────────────────────────┼──────────────────────────────┐
                                     ▼                                 ▼                              ▼
                       staging (Kamal deploys it)        p319 (bin/preview starts it)       ai-demo, ...
                ops.dev…, triage.ops.dev…, malacky.ops.dev…   p319.ops.dev…, p319-triage.ops.dev…, ...
```

| Layer | What it does | Set up by |
|---|---|---|
| DNS | The wildcard record `*.ops.dev.slovensko.digital` points every name to the dev server. It knows nothing about the environments: `p319-triage.ops.dev…` and staging's `triage.ops.dev…` are the same IP. | Exists already |
| kamal-proxy | The one entry point of the server, ports 80 and 443, a container. It terminates TLS and routes each request by its host name (and a path prefix, `/ws`) to a container. No authentication. | Kamal boots it with staging's deploys, the environments only add routes to it |
| Kamal | Deploys staging and production: builds the image, pushes it to the registry, starts the containers, registers their hosts in kamal-proxy. The environments don't use Kamal, only its kamal-proxy and its directory of custom certificates (`~/.kamal/proxy/apps-config/`). | `kamal deploy` in each repo |
| GitHub Actions | `preview.yml` decides when (PR opened, commit, labels, closed). `preview-environment.yml` checks the limit and the name, copies the checkouts and the secrets to `~/previews/<name>/`, runs `bin/preview` and writes the comment. | This directory |
| `bin/preview` | Runs an environment on the server: the limit, the secrets, the images, the compose projects, waiting until they answer, the activation, and its routes in kamal-proxy. From your computer it runs itself on the server over ssh. | This directory |
| docker compose | The containers of one environment: the projects `preview-<name>` (portal, Postgres, Mailpit), `preview-<name>-triage`, `preview-<name>-backoffice-<instance>`. | `compose.*.yml` |
| Docker network `preview-<name>` | The apps call each other by name (`portal:3000`, `triage:3000`, `backoffice-malacky:3000`, `postgres`, `mailpit`), webhooks and API calls never leave the server. kamal-proxy is connected to it to reach the containers. | `bin/preview` |
| The apps | The logins: the portal's basic auth (`PORTAL_PASSWORD`), Mailpit's, Zammad's own in Triage and the Backoffice. | The apps |

### kamal-proxy

A request to `https://p319-triage.ops.dev.slovensko.digital/`:

1. DNS (the wildcard) gives the dev server.
2. kamal-proxy takes it on 443, with the wildcard certificate (or a Let's Encrypt one for this host).
3. It finds the service with this host. `bin/preview up` registered it, as Kamal does for staging:
   `kamal-proxy deploy preview-p319-triage --host p319-triage.ops.dev.slovensko.digital --target preview-p319-triage-zammad-railsserver-1:3000`.
   `/ws` of the same host is another service, `preview-p319-triage-ws`, Zammad's websocket.
4. It forwards the request to that container on the network `preview-p319`.

Staging keeps working next to it: `https://triage.ops.dev.slovensko.digital/` is another host name, registered by
`kamal deploy` of ops-triage-zammad, and kamal-proxy matches the host exactly. The same for `ops.dev…` (staging's portal)
and `p319.ops.dev…`, or `malacky.ops.dev…` (staging's Backoffice) and `p319-malacky.ops.dev…`. Staging and the
environments share only kamal-proxy and the server's CPU and memory, hence the limit.

Two consequences:

- One host belongs to one service. Before it builds, `bin/preview check` refuses a name whose host names another app
  of kamal-proxy has (staging's `triage`, `malacky`, ..., or another environment's), and names ending with `-triage`,
  `-mail`, `-malacky` or `-trnava`, the hosts of another environment.
- A new kamal-proxy container (`kamal proxy reboot`, a Kamal upgrade on a staging deploy) keeps the routes, but it is on
  none of the networks `preview-<name>`: the environments answer 502 while staging works. Every `up` connects it to
  all the environments again, or `bin/preview reconnect` right away. `bin/preview list` shows the ones it can't reach.

## How it works

`.github/workflows/preview-environment.yml` checks out the repos, copies them to `~/previews/<name>/` on the server
(user `kamal`, key `DEV_DEPLOY_KEY`, an organization secret) with `ci.env`, the secrets of the GitHub environment
`preview`, and `source`, the run and the ref and commit of each app (`bin/preview list` and `show` print them), then
runs `PREVIEW_BACKOFFICES="malacky trnava" bin/preview up <name>`, which runs itself on the server.
`.github/workflows/preview.yml` runs it for the PRs, with their branches.

- docker compose projects on one Docker network `preview-<name>`:
  - `preview-<name>` (`compose.portal.yml`): the portal (web, GoodJob worker) from the production image, the one
    Postgres (PostGIS) with the databases of all the apps, the one Mailpit,
  - `preview-<name>-triage`: `docker-compose.yml` of ops-triage-zammad with `compose.triage.yml`,
  - `preview-<name>-backoffice-<instance>` for each Backoffice: `docker-compose.yml` of its ops-backoffice-saas
    checkout with `compose.backoffice.yml`, the ids of its municipality from `config/local_backoffices.yml`, the
    tenant ids in that order (Trnava's is 1 when there is no Malacky),
- the apps call each other on that network (`http://portal:3000`, `http://triage:3000`,
  `http://backoffice-malacky:3000`): webhooks, API calls and syncs never go through the public URLs or the basic auth,
- like staging, Triage and the Backoffice run without nginx, and without Elasticsearch (Zammad searches in its
  database),
- `secrets.env` has the secrets the apps share (database password, API tokens, webhook secrets), generated on the
  first start of an environment,
- the first start seeds the portal (`db:prepare`, the sample data with `SEED_SAMPLE_DATA=1`) and runs
  `bin/activate-seeded-municipalities`, the municipalities with a Backoffice become PRO,
- the existing kamal-proxy of the server gets the routes, with the wildcard certificate (see below) or, without it,
  a Let's Encrypt certificate per host name. The wildcard DNS record `*.ops.dev.slovensko.digital` points to the
  server already.

The run's log has a collapsible group for each phase of `bin/preview up` (building, starting, waiting, the activation,
the routes), and how long each one took at the end.

The images are built on the server and stay there, nothing is pushed to the registry. Docker's layer cache on the
server makes a commit that changes no gems quick.

## The commands

`bin/preview`, from your ops-portal checkout. The environments run on the dev server, so the script runs itself there
over ssh (`kamal@dev.slovensko.digital`, fixed in the script): you need ssh access as `kamal`, not Docker on your
computer. The comment of each environment (or the summary of its run) has its commands.

```bash
bin/preview list                           # the environments with their PR or workflow run, how many of 5 are taken
bin/preview show p123                      # its PR or run, its apps with their links, memory, refs, whether they run
bin/preview logs p123 triage               # portal, triage, malacky or trnava, the last 200 lines
bin/preview logs p123 triage -f --since 10m   # follow them, the options of docker compose logs
bin/preview logs p123 portal --tail all | grep Error
bin/preview console p123 triage            # a Rails console, portal, triage, malacky or trnava
bin/preview down p123                      # e.g. an environment of a PR closed while CI was down
bin/preview reconnect                      # the environments answer 502 after kamal-proxy was booted again
```

`logs` and `console` need the app. It runs the script of your checkout on the server, the environment keeps running what its workflow copied there.

A preview sends no SMS. The phone verification forms tell how to read the code in the portal's `console`.

## On your computer

The same stack starts on your own Docker (`PREVIEW_PROXY=none`, otherwise `bin/preview` goes to the server), without
public URLs, to try a change of the preview itself. It needs about
4 GB of Docker memory, and builds amd64 images (slow on Apple Silicon). It uses the clones of [Run the stack locally](../README.md#run-the-stack-locally) (`portal`, `triage-zammad` and
`backoffice-saas` in one folder, or with the repos' names), the Backoffices use `backoffice-saas`:

```bash
cd portal
echo "ACTIVE_STORAGE_SERVICE=local" > ../ci.env   # no S3 keys: the uploads go to a Docker volume
PREVIEW_ROOT=.. PREVIEW_PROXY=none PREVIEW_BACKOFFICES=malacky bin/preview up local
PREVIEW_ROOT=.. PREVIEW_PROXY=none bin/preview down local
```

## Setup (once)

- GitHub environment `preview` in ops-portal, with the secrets `PORTAL_PASSWORD`,
  `ZAMMAD_ADMIN_PASSWORD`, `ANTHROPIC_API_KEY`, `GEMINI_API_KEY`, `GOOGLE_CLIENT_SECRET`, `FACEBOOK_APP_SECRET`,
  `AWS_S3_ACCESS_KEY_ID`, `AWS_S3_SECRET_ACCESS_KEY`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`,
  `ROLLBAR_ACCESS_TOKEN`, `ADMIN_EMAILS` (a secret: the run log shows a variable, and the log is public) and the
  variables `GOOGLE_CLIENT_ID`, `FACEBOOK_APP_ID` (the values of staging, except the two passwords).
  Optionally the wildcard certificate, see below.
- The labels `preview` and `preview-reset`.
- `https://login.ops.dev.slovensko.digital/auth/google/callback` in staging's Google OAuth client, see "Google login".
- The first `up` installs the docker compose and buildx plugins for the user `kamal` (`~/.docker/cli-plugins`), the
  server has neither. Without buildx the Backoffice's Dockerfile does not build.

## Google login

Google takes no wildcard in a redirect URI, so all the environments share one,
`https://login.ops.dev.slovensko.digital/auth/google/callback`, on staging's OAuth client (`GOOGLE_CLIENT_ID`):

1. The portal of `p319` has `GOOGLE_REDIRECT_URI` set to it (`bin/preview` writes it). It sends Google this
   redirect URI and a state that starts with its subdomain, `p319.<random>` (`app/misc/rodauth_main.rb`).
2. Google sends the browser to `login.ops.dev…` with the code and the state.
3. The container `ops-preview-login`, nginx with `preview/login.nginx.conf`, redirects it to
   `https://p319.ops.dev…/auth/google/callback` with the same query. It only redirects to a subdomain of
   `ops.dev.slovensko.digital`.
4. The portal checks the state against its session, as always, and gets the token with the same redirect URI.

`bin/preview up` starts the container and its route in kamal-proxy when they are missing or the config changed. It is
one for the server, on kamal-proxy's network `kamal`, and stays after `down`. An environment can't be named `login`.

Set up once: in the Google Cloud console, staging's OAuth client, "Authorized redirect URIs", add
`https://login.ops.dev.slovensko.digital/auth/google/callback`.

## Wildcard certificate

All the environments share one certificate for `*.ops.dev.slovensko.digital`, so a new PR doesn't take new Let's
Encrypt certificates (at most 50 a week for all of `slovensko.digital`, production included). It is renewed by hand,
on purpose: no API key of the DNS (Websupport, it has production records too) is on the dev server or in GitHub.

It lasts 90 days, renew it in about 2 months. Two weeks before it expires the PR comments warn. An expired one or none
at all is no outage: the environments then get a Let's Encrypt certificate per host name.

1. Get it, with the DNS-01 challenge, on your computer:

   ```bash
   mkdir le && docker run -it --rm -v "$PWD/le:/etc/letsencrypt" certbot/certbot certonly --manual \
     --preferred-challenges dns -d '*.ops.dev.slovensko.digital' --agree-tos --no-eff-email -m <team email>
   ```

2. certbot shows a value for the TXT record `_acme-challenge.ops.dev.slovensko.digital`. Add it in the Websupport
   administration, wait until `dig +short TXT _acme-challenge.ops.dev.slovensko.digital` shows it, press Enter.
3. Put it in the GitHub environment `preview`, then delete `le/` and the TXT record:

   ```bash
   R=slovensko-digital/ops-portal
   gh secret set PREVIEW_TLS_CERTIFICATE_PEM --env preview -R $R < le/live/ops.dev.slovensko.digital/fullchain.pem
   gh secret set PREVIEW_TLS_PRIVATE_KEY_PEM --env preview -R $R < le/live/ops.dev.slovensko.digital/privkey.pem
   rm -rf le
   ```

The next run of each PR's preview takes it (a commit, or "Re-run jobs" of its last Preview run). The workflow copies it
to `~/.kamal/proxy/apps-config/ops-previews/tls/` on the server, where kamal-proxy reads the custom certificates of
Kamal apps.

## Not yet

- Facebook login: the same login host would work, but omniauth-facebook doesn't take the state from the request.
- Environments for PRs in ops-triage-zammad and ops-backoffice-saas (`t<PR>`, `b<PR>`), and updating `p<PR>` when its
  Triage or Backoffice branch gets a commit.
- A PR's environment with no or both Backoffices.
- Sleeping after an hour without use.

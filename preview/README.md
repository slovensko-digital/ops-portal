# PR preview environments

Every PR in ops-portal gets its own environment on the dev server (`dev.slovensko.digital`, the staging server):
the portal of the PR, Triage and the Backoffice of Malacky, with the seeded data activated by
`bin/activate-seeded-municipalities`. A comment in the PR has the links and the status.

| | URL |
|---|---|
| Portal | `https://p<PR>.ops.dev.slovensko.digital` |
| Triage | `https://p<PR>-triage.ops.dev.slovensko.digital` |
| Backoffice Malacky | `https://p<PR>-malacky.ops.dev.slovensko.digital` |
| Mailpit, every email of the three apps | `https://p<PR>-mail.ops.dev.slovensko.digital` |

## When

- A PR of an internal developer (author association `OWNER`, `MEMBER` or `COLLABORATOR`) gets one when it is
  opened. Anybody else's gets one when a member adds the label `preview`. A PR from a fork never gets one: its code
  would run on the dev server with the secrets.
- A new commit updates it: new images, the portal runs its migrations, Zammad runs its own. The data stays.
- The label `preview-reset` wipes the data (databases, uploaded files) and starts it like a new one, e.g. after
  changing or deleting a migration. The workflow removes the label again.
- Closing the PR removes it with its data.
- The server runs at most 5 (`PREVIEW_MAX_ENVS`), about 4 GB each. The comment says when a PR got none.

Triage and the Backoffice run the branch of the same name as the PR's in their repos, `main` when there is none.

## Logins

- Portal and Mailpit: basic auth, user `ops`, password `PORTAL_PASSWORD` of the GitHub environment `preview`.
  Then the seeded users, e.g. `admin@example.com` / `password` (see "Seeded data" in README.md).
- Triage and Backoffice: `admin@example.org`, and in Triage the volunteer `dobrovolnik@example.org`, both with
  `ZAMMAD_ADMIN_PASSWORD` of the GitHub environment `preview`.

## How it works

`.github/workflows/preview.yml` checks out the three repos, copies them to `~/previews/p<PR>/` on the server (user
`kamal`, key `DEV_DEPLOY_KEY`, an organization secret) with `ci.env`, the secrets of the GitHub environment `preview`, then runs
`preview/preview up p<PR>` there:

- three docker compose projects on one Docker network `preview-p<PR>`:
  - `preview-p<PR>` (`compose.portal.yml`): the portal (web, GoodJob worker) from the production image, the one
    Postgres (PostGIS) with the databases of all three apps, the one Mailpit,
  - `preview-p<PR>-triage`: `docker-compose.yml` of ops-triage-zammad with `compose.triage.yml`,
  - `preview-p<PR>-backoffice`: `docker-compose.yml` of ops-backoffice-saas with `compose.backoffice.yml`,
- the apps call each other on that network (`http://portal:3000`, `http://triage:3000`,
  `http://backoffice-malacky:3000`): webhooks, API calls and syncs never go through the public URLs or the basic auth,
- like staging, Triage and the Backoffice run without nginx, and without Elasticsearch (Zammad searches in its
  database),
- `secrets.env` has the secrets the apps share (database password, API tokens, webhook secrets), generated on the
  first start of an environment,
- the first start seeds the portal (`db:prepare`, the sample data with `SEED_SAMPLE_DATA=1`) and runs
  `bin/activate-seeded-municipalities`, Malacky becomes PRO with its Backoffice,
- the existing kamal-proxy of the server gets the routes and their Let's Encrypt certificates, one per host name.
  The wildcard DNS record `*.ops.dev.slovensko.digital` points to the server already.

The images are built on the server and stay there, nothing is pushed to the registry. Docker's layer cache on the
server makes a commit that changes no gems quick.

## On the server

```bash
ssh kamal@dev.slovensko.digital
previews/p123/ops-portal/preview/preview list
previews/p123/ops-portal/preview/preview logs p123 triage    # portal, triage or backoffice
previews/p123/ops-portal/preview/preview down p123           # e.g. an environment of a PR closed while CI was down
```

## On your computer

The same stack starts on your computer, without public URLs, to try a change of the preview itself. It needs about
4 GB of Docker memory, and builds amd64 images (slow on Apple Silicon). Put the three checkouts in one directory:

```bash
cd ops-portal
echo "ACTIVE_STORAGE_SERVICE=local" > ../ci.env   # no S3 keys: the uploads go to a Docker volume
PREVIEW_ROOT=.. PREVIEW_PROXY=none preview/preview up local
PREVIEW_ROOT=.. PREVIEW_PROXY=none preview/preview down local
```

## Setup (once)

- GitHub environment `preview` in ops-portal, with the secrets `PORTAL_PASSWORD`,
  `ZAMMAD_ADMIN_PASSWORD`, `ANTHROPIC_API_KEY`, `GEMINI_API_KEY`, `GOOGLE_CLIENT_SECRET`, `FACEBOOK_APP_SECRET`,
  `AWS_S3_ACCESS_KEY_ID`, `AWS_S3_SECRET_ACCESS_KEY`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`,
  `ROLLBAR_ACCESS_TOKEN` and the variables `GOOGLE_CLIENT_ID`, `FACEBOOK_APP_ID`, `ADMIN_EMAILS` (the values of
  staging, except the two passwords).
- The labels `preview` and `preview-reset`.
- The first `up` installs the docker compose and buildx plugins for the user `kamal` (`~/.docker/cli-plugins`), the
  server has neither. Without buildx the Backoffice's Dockerfile does not build.

## Not yet

- Google and Facebook login: their redirect URIs have to be registered per host name. A fixed login host for all the
  environments is a follow-up.
- Environments for PRs in ops-triage-zammad and ops-backoffice-saas (`t<PR>`, `b<PR>`), and updating `p<PR>` when its
  Triage or Backoffice branch gets a commit.
- Sleeping after an hour without use.
- One wildcard certificate (DNS-01) instead of one per host name.

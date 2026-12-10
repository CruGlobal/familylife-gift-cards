# Working in this repo (for coding agents)

This repository is **`familylife-gift-cards`** (FamilyLife Gift Cards), a Rails
8.1 app that issues and tracks FamilyLife gift card certificates. Staff manage
batches, issuances and gift cards in an ActiveAdmin site behind Okta sign-in,
and other systems look up and redeem a card through a small token-authenticated
JSON API (`/api/v1/gift_cards`). It has a **Postgres** database and uses Redis
for sessions. There is no background job runner.

It runs on **AWS ECS** as a single `app` service. **Thruster** (`bin/thrust`)
listens on **:80** and forwards to **Puma**. The load balancer probes
**`/monitors/lb`**.

## The loop

| Command | What it does |
| --- | --- |
| `bin/setup` | install gems and set up the development environment |
| `CI=true bundle exec rspec --color` | run the test suite (`CI=true` turns on eager loading, which the ActiveAdmin controller specs need) |
| `CI=true bundle exec rspec spec/path/to/specific_spec.rb` | run one test file |
| `bundle exec standardrb --format simple` | style check (`--fix` to autocorrect) |
| `bundle exec brakeman -A -q --no-pager` | security scan |
| `bin/bundler-audit check --update` | dependency CVE scan |
| `bin/ci` | every CI step locally (`config/ci.rb`); its gem audit does not apply the org's `CVE_IGNORES` Actions variable, which only GitHub CI passes, so add those ids by hand with `bin/bundler-audit check --update --ignore <ids>` |
| `bin/dev` | development server |
| `./build.sh` | build the container image the way the pipeline does |

Required checks: **`test`** and **`lint`** from `.github/workflows/ruby.yml`,
and **`Validate PR Title`** from `.github/workflows/conventional-commits.yml`.
Renaming any of those jobs blocks every PR until the ruleset is updated. PR
titles must be Conventional Commits (`feat:`, `fix(deps):`, ...); the title
becomes the squash commit subject, and the deploy changelog is read from those
subjects.

The default branch is **`main`**. The branch ruleset requires **1 approving
review**, which the agent-review bot's approval satisfies (below).

## Code review (agent-review)

PRs here are reviewed with the agent-review plugin, run locally from Claude Code. CI does not review PRs, and teammates don't review each other's PRs: the bot's approval is the review.

1. Push the branch and open the PR. The review reads what is on GitHub, not unpushed work.
2. Run `/agent-review:review`, or `/agent-review:yolo-review` to fix every blocker and wait for the approval.
3. Fix or dismiss each finding with `/agent-review:address fix 1,2 dismiss 3 [false-positive]: <reason>`, then run `/agent-review:re-review`.
4. When no blocker (severity 7+) is open, the `github-actions` bot approves the PR.

- A PR labeled `needs-human-approval` needs a person's approval. The card-data check adds the label, and so does any path under `human_approval` in `.claude/review/config.yml`.
- Never edit `.claude/review/` rules or config to get a PR to pass; change them in their own PR. The address step commits `.claude/review/learnings/feedback.jsonl` when you fix or dismiss a finding, and that's expected. The review's metrics and the learning loop's scratch files (`learnings/pending/`, `learnings/findings.json`) are gitignored; never commit them, since any commit of them on a PR branch takes back the bot's approval (see the next bullet). `feedback.jsonl` is marked `merge=union`, which settles a local merge of two appends; the withdraw job rebuilds a merge of main without merge drivers, so a PR whose `feedback.jsonl` changed on both sides still needs a re-review after merging main in.
- A new push takes back the bot's approval unless it only merges in the default branch. Run the review again to get it back.
- Needs agent-review plugin 1.1.0 or later: `/plugin marketplace update cruglobal`.

## Gift cards are not payment cards

Gift card certificates here are internal voucher numbers, and `expiration_date` is the voucher's expiry. This app stores no payment card data and calls no payment processor, so gift card code on its own is not card data. Real card fields or a processor call still are.

## How this app ships

This repo is on **pipeline v2: build once, then promote the artifact**. The
reference is
[`docs/pipeline-v2.md`](https://github.com/CruGlobal/cru-deploy/blob/main/docs/pipeline-v2.md)
in `cru-deploy`.

- **Merging builds nothing.** `.github/workflows/pipeline-v2.yml` has no push
  trigger. It runs nightly at 05:00 UTC and on manual dispatch, builds `main`
  into one environment-agnostic image tagged `candidate-*` and `sha-*`, and
  deploys it to **release-candidate** (stage). A night with no new commits
  reuses the existing candidate and deploys nothing.
- **Production is a human promote** of the exact digest running on
  release-candidate: `cru app promote -n familylife-gift-cards`, or cru-deploy's
  "Promote (v2)" workflow. Rollback is
  `cru app rollback -n familylife-gift-cards <release-tag or build number>`.
  Both sign in with Okta and go through the deploy gate, so only the developers
  listed in the app's Terraform can run them. Each promote tags the image
  `release-*`; those tags are permanent.
- **The image is the same bytes on stage and production.** The only
  build-baked identities are `DD_VERSION` (the `VERSION` build arg) and
  `DD_GIT_COMMIT_SHA` (the `GIT_SHA` build arg, the commit the candidate was
  built from). Everything environment-specific arrives at runtime from the
  task definition and SSM.
  The `ARG`s in the Dockerfile's build section (`SITE_HOST`, `SITE_URL`, the
  Redis settings, `SECRET_KEY_BASE`) are dummy values that only let
  `assets:precompile` boot Rails; the pipeline passes none of them, and they
  are not in the running container's environment. Never put a real per-env
  value in one.
- **Verify a deploy by the running container**, not by a green workflow. The
  app repo's run goes green even when the cru-deploy deploy fails; check
  Datadog (`service:familylife-gift-cards`) for the version and boot time of
  the task that is actually serving.
- The v1 push-to-deploy workflow (`build-deploy-ecs.yml`) was deleted when the
  app moved to v2. Break glass lives in `cru-deploy` (Deploy Candidate's
  `force` input, and the break-glass team on promote, rollback and hotfix).

## Database & migrations

- Production uses its own RDS instance on **Postgres 16**, with logical
  replication on for the Fivetran sync of `public.gift_cards`. Stage uses a
  Neon Postgres database. Local development and CI use any recent Postgres;
  `strong_migrations` is pinned to `target_version = 16` so a migration is
  checked against the oldest version it must run on.
- **Migrations run as a pre-deploy task**, `bundle exec rake db:migrate`,
  before any new task starts. A task never migrates on boot:
  `bin/docker-entrypoint` has no migrate step, and the image's `CMD` only
  starts Thruster and Puma.
- That means the old code keeps serving while the new schema is applied, and
  a rollback runs old code against the new schema. Migrations are checked by
  [`strong_migrations`](https://github.com/ankane/strong_migrations)
  (`config/initializers/strong_migrations.rb`) and must follow
  **expand now, contract later**: see
  [Migration discipline](https://github.com/CruGlobal/cru-deploy/blob/main/docs/pipeline-v2.md#migration-discipline-expand-now-contract-later).
  In short, add columns and tables in one release, and remove or rename
  things in a later release, after no running code uses them.
- Migrations up to `StrongMigrations.start_after` (20250107060614, the last
  one before v2) are grandfathered. Every migration after that is checked.
  When it refuses an unsafe migration, split it into safe steps; do not reach
  for `safety_assured` to get past it unless you can say why it is safe.
- `db/schema.rb` is the schema of record. Commit it with the migration.

## Infrastructure & secrets

- Infrastructure lives in
  [`cru-terraform`](https://github.com/CruGlobal/cru-terraform) under
  `applications/familylife-gift-cards/` (app level for the repo settings, `stage/`
  and `prod/` for the ECS service and database). Do not configure cloud
  resources by hand.
- Runtime config and secrets come from the ECS task definition and SSM
  parameters under `/ecs/familylife-gift-cards/<env>/`. List the secrets with
  `cru application secrets list -n familylife-gift-cards -e staging`.
- The database connection comes from `DB_ENV_POSTGRESQL_*` and
  `DB_PORT_5432_TCP_*` environment variables (see `config/database.yml`).
  Sessions use Redis (`config/redis.yml`).
- This app has no build-time secrets, so the repo needs no `BUILD_*` secrets.

## How the app is built

- **Framework**: Rails 8.1 on Postgres, with Sprockets, ActiveAdmin, and
  importmap. The admin screens are in `app/admin/`.
- **Models**: `Batch`, `Issuance` (an AASM state machine that creates the gift
  cards when it is issued), `GiftCard`, `ApiKey`, and `User`.
- **API**: `Api::V1::GiftCardsController` shows and updates (redeems) a gift
  card, authenticated by an `ApiKey` token.
- **Sign-in**: Okta through `omniauth-oktaoauth` and Devise.
- **Monitoring**: `datadog` for traces, with the service name taken from the
  `PROJECT_NAME` environment variable (`config/initializers/datadog.rb`), and
  `lograge` with `ougai` for logs on stdout.
- **Health check**: `FamilylifeGiftCards::HEALTHCHECK_PATH` (`/monitors/lb`).
  `config/application.rb` lists what must change together if it is renamed;
  the ALB target group lives in `cru-terraform`.

Tests use RSpec with Rails, FactoryBot, and WebMock for HTTP stubs. CI runs
them against a Postgres service container.

## Feature flags (`cru-flags`)

Unfinished work merges dark behind a pipeline feature flag. That is also how work meant only for
stage stays out of a production promote: merge it behind a flag that is on in stage and off in production.

- Read a flag with `Flipper.enabled?(:name)`. The `cru-flags` gem points Flipper at the flag document at
  `CRU_FLAGS_URL`, which pipeline v2 sets on stage and production. Without it (development, test, CI)
  every flag reads off. An unknown name reads off too, so code can merge before its flag exists.
- Create and flip flags only with the CLI: `cru app flags create <name> -n familylife-gift-cards --description "..."`
  creates it off in both environments, `cru app flags enable <name> -n familylife-gift-cards` turns it on in stage,
  and adding `-e production` turns it on in production. A flip is live within about a minute, with no deploy.
- Flipper is read-only here: `Flipper.enable` raises outside tests. Do not add a Flipper table, UI or
  initializer. An app-level `Flipper.configure` replaces the gem's adapter, and flags stop reading the service.
- The first flag read in each process (web, job, console or runner) starts the gem's first fetch
  and reads off. Reads switch to the real values once that fetch lands, a moment later. So the off
  branch must always be safe to run, even after the feature has launched.
- Names are lowercase letters, digits and underscores. A removed name (`cru app flags rm`) can never be
  reused. Flags are public, so a name or description never holds anything secret.
- In specs, Flipper's test help gives each example an empty in-memory adapter. Turn a flag on with
  `Flipper.enable(:name)` and cover both branches.
- Once a feature has launched, delete the flag check. After that build is running in production,
  `cru app flags rm` the flag; removing it sooner turns the feature off in production.
  `cru app flags stale -n familylife-gift-cards` lists flags that have not changed in 90 days.

Details: cru-deploy `docs/pipeline-v2.md`, "Feature flags".

## Leftovers you can ignore

- The commented `VOLUME .../public` and `VOLUME .../nginx-conf` lines in the
  `Dockerfile` are left from the nginx sidecar that Thruster replaced.
- `README.md` is the unedited Rails template and does not describe how the app
  ships. This file is the authority on shipping.

## If you're not sure what to do

- Keep changes small and on a branch; open a PR with a Conventional Commit
  title. Never push to the default branch.
- New AWS resources, parameters, or Okta changes are a `cru-terraform` change.
- Never paste secrets into files.
- Ask before anything outward-facing or hard to undo: pushing, opening PRs,
  dispatching a build, promote, or rollback, deleting anything.

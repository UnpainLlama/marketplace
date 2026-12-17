# Bugesera Market

Android classifieds app for Nyamata and Bugesera, Rwanda. Land, rentals and motorbikes.
Kotlin + Jetpack Compose app, Cloudflare Workers / D1 / R2 backend.

```text
├── api/          Cloudflare Worker, D1 migrations, wrangler.toml
├── admin/        Moderation panel (later)
├── app/          Android app (later)
└── .github/workflows/
```

See `api/API.md` for the endpoint spec, `api/migrations/` for the schema, and [docs/DECISIONS.md](docs/DECISIONS.md) for the locked v1 rules.

## Branches and environments

| Branch | Deploys to | Gate |
|---|---|---|
| `develop` | Staging (own D1 database and R2 bucket) | CI checks pass |
| `main` | Production | Pull request, CI checks pass, then deploy |
| feature branches | nothing | CI runs on the pull request |

Work flows feature branch -> `develop` (test on staging) -> `main` (production).
Production deploys only from `main`, and only after checks pass.

CI checks: type check, and all migrations apply cleanly to an empty database.
Each deploy applies migrations first, then deploys the Worker, then calls `/health`.

## One-time setup

1. **Cloudflare resources**
   ```
   cd api
   npx wrangler d1 create marketplace-staging
   npx wrangler d1 create marketplace-prod
   npx wrangler r2 bucket create marketplace-photos-staging
   npx wrangler r2 bucket create marketplace-photos-prod
   ```
   Confirm the staging and production D1 IDs in `wrangler.toml` match the databases in your Cloudflare account.
2. **GitHub environments** (Settings -> Environments): create `staging` and `production`.
   - Secrets in each: `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID`. Use a separate, narrowly scoped token per environment (Workers, D1, R2 edit only).
   - Variable in each: `API_URL` (that environment's Worker URL, no trailing slash).
   - On `production`, add yourself as a required reviewer if you want a manual approval before each deploy.
3. **Branch protection on `main`** (Settings -> Branches): require a pull request, require the `api-checks` status check, block force pushes and branch deletion.
4. **Worker secrets** (never committed), set per environment with `npx wrangler secret put NAME --env staging|production`:
   `HASH_SALT`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `ACCESS_TEAM_DOMAIN`, `ACCESS_AUD`.
5. **First admin**: after the first deploy, insert yourself into `admin_users` with `npx wrangler d1 execute DB --remote --env production --command "..."`.

## Public repo notes

This repo is public. Keep secrets out of it, and never use the `pull_request_target` trigger in workflows. Fork pull requests do not receive secrets, which is what we want.

## Local development

```
cd api
npm install
npm run migrate:local
npm run dev
```

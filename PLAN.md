# Subflag v1.0 Plan

Status: planning complete, work not started.
Capacity: evenings + some client time (~5–15 hrs/wk).
Calendar estimate: 4–6 months to ship all three phases.
No external deadline.

---

## 1. Context

### What's happening

Subflag started as a managed SaaS for feature flags (Kotlin/Ktor server, React/TS dashboard, multiple SDKs). The SaaS has zero users. The Rails gem (`subflag-rails`) is used in one production project — a client app of mine.

The SaaS won't be sustained. The Rails gem is the only piece with real-world traction and a defensible position in the market (no other Rails-native flag gem with reusable segments, multi-variant flags, and a polished Admin UI exists).

### What v1 is

A ground-up rewrite of `subflag-rails`. The gem becomes the product. The SaaS server, React dashboard, and non-Ruby SDKs are deleted.

v1 ports the SaaS's targeting model into the gem (reusable segments, multi-variant flags, polymorphic subject overrides, sampled eval logging, audit log) and adds a small HTTP API for non-Rails callers (specifically, the client's Android app).

### Why now

- The SaaS is dormant (3 months no commits); maintaining two codebases is wasted effort.
- The gem's v0 has architectural ceiling — single-variant flags, inline targeting only, no reusable segments. The client app is bumping against these limits.
- A clean cut removes the "is this SaaS-led or gem-led?" ambiguity that has confused positioning.

### Why the gem is the right bet

- Rails-native flag management with serious targeting is unowned in the market. Flipper dominates booleans + has anemic targeting. LaunchDarkly/Statsig/PostHog are full-stack SaaS plays nobody wants to pay for at small scale.
- Solo-maintainable. No infra to operate, no on-call, no billing system. OSS Pro tier (Sidekiq Pro model) remains a future option after stars/installs justify it.
- The existing gem already has install generator, OpenFeature compliance, ActiveRecord backend, basic Admin UI, percentage rollouts. v1 isn't from scratch — it's a substantial extension.

---

## 2. Identity & positioning

| Property | Decision |
|---|---|
| Gem name | `subflag-rails` (unchanged) |
| License | MIT (already in gemspec) |
| First v1 release | `1.0.0` — signals ground-up rewrite, commits to semver going forward |
| Old line | v0.6.x preserved on `v0-archive` branch in new repo, last release stays on RubyGems |
| Positioning | "The Rails-native feature flag gem with real targeting." Flipper++ for Rails shops that have outgrown booleans but won't pay LaunchDarkly. |

---

## 3. Architectural decisions

Each decision below is final unless something in dogfooding the client app reveals it wrong. Don't relitigate without new evidence.

### 3.1 UI stack: Hotwire + precompiled Tailwind

**Decision:** Admin UI is built in ERB + Turbo Frames + Stimulus. CSS is Tailwind, compiled at gem-release time via the standalone Tailwind CLI and committed to `app/assets/builds/subflag.css`. Host app installs zero JavaScript toolchain.

**Why:**
- Mountable Rails engines in 2026 use Hotwire or pre-date Hotwire. None ship React. Demanding esbuild + React + Tailwind in a host `package.json` is a deal-breaker for many target users.
- Hotwire is faster to build CRUD-heavy admin UIs than React (less code, no API layer, no state-sync).
- Precompiled Tailwind preserves the visual design language from the dead React app without requiring host config.

**Alternatives rejected:**
- Pre-bundled React app inside the gem: 500KB–1MB of compiled JS shipped per release, foreign-feeling UI inside host apps, permanent npm maintenance burden.
- Vanilla CSS / PicoCSS only: cheaper to maintain but throws away the design work and feels dated.
- Use the host's Tailwind if present: fragile, breaks if absent or on a different version.

**Implications:**
- Treat the React app's screens as a visual spec; don't try to port code.
- Visual rule builder is the hardest UI piece — Stimulus controller with dynamic add/remove of condition rows.
- JSON value editor: consider embedding CodeMirror via importmaps.
- Gem release process now includes a Tailwind compile step.

### 3.2 Multi-environment: per-env DBs (Flipper model)

**Decision:** No `Environment` entity in the schema. Each Rails env (dev/staging/prod) connects to its own database and only sees its own flag data. Admin UI in each env shows only that env's flags.

**Why:**
- Rails-idiomatic. Matches how every other piece of the host app is already split across envs.
- Zero ops burden — no shared DB to provision, no network rules between envs.
- Schema stays small.

**Alternatives rejected for v1:**
- Shared Subflag DB across envs (env as column): requires ops setup, breaks "drop in your Rails app" claim.
- Per-env DBs + cross-env read API for diffing: duct-tape, defers complexity to later.

**Implications:**
- No env switcher in v1 Admin UI.
- "Promote staging → prod" is a rake task: dump JSON from one DB, import into another. Cut from v1 UI; add to v1.x if needed.
- Cross-env management = open multiple browser tabs.

**Revisit trigger:** if dogfooding reveals "did I remember to flip this in prod?" is a daily pain point, evaluate Option C (per-env DBs + cross-env read API for diff view) in v1.x. Migrating to a fully shared-DB model later requires schema migration + backfill.

### 3.3 Context model: User-integration with anonymous fallback

**Decision:** Context is derived from the host's user model via a configured block. An anonymous attribute-bag path exists for unauthenticated/system contexts.

```ruby
# config/initializers/subflag.rb
Subflag.configure do |c|
  c.targeting_subject = User
  c.context_attributes = ->(user) {
    {
      role: user.role,
      plan: user.subscription_plan,
      email: user.email,
      created_at: user.created_at.iso8601
    }
  }
end

# Primary: user-based
Subflag.evaluate(:new_checkout, user: current_user)

# Fallback: anonymous attribute bag
Subflag.evaluate(:new_checkout, context: { targeting_key: "session-abc", country: "US" })
```

**Why:**
- The host's `User` model is the natural identity layer. Duplicating it in a `subflag_contexts` table (the SaaS approach) is a leaky abstraction — snapshots go stale, identity exists in two places.
- "Force user X to variant Y" via autocomplete-from-users is much better UX than typing a UUID.
- The Android endpoint becomes `GET /subflag/values_for_user` → `current_user` → context → eval → JSON bag. Host's existing auth fully solves identity.

**Alternatives rejected:**
- Pure stateless (v0's model): overrides keyed by raw string, no User integration. Loses autocomplete UX.
- Auto-created `Context` entity (SaaS model): leaky abstraction, stale snapshots.

**Implications:**
- Install generator must ask for the user class.
- Host apps with no User model fall back to the anonymous path.
- Multiple user types (polymorphic principals) handled via subject polymorphism (3.4).

### 3.4 Polymorphic subjects: `subject_type` + `subject_id`

**Decision:** Overrides reference subjects polymorphically, not via a hard FK to a single class. Schema:

```
flag_context_overrides:
  flag_id          (FK, NOT NULL)
  variant_id       (FK, NOT NULL)
  subject_type     (string, nullable)
  subject_id       (string, nullable)
  targeting_key    (string, nullable)  -- for anonymous overrides
  created_at, updated_at
  CHECK (subject_id IS NOT NULL OR targeting_key IS NOT NULL)
  UNIQUE (flag_id, subject_type, subject_id) WHERE subject_id IS NOT NULL
  UNIQUE (flag_id, targeting_key) WHERE targeting_key IS NOT NULL
```

**Why:**
- The cost of polymorphism is small (one extra string column, slightly more Admin UI). The value of optionality is large.
- Forward-compatible with `Account`/`Workspace`/`Team` as targetable subjects without schema migration.
- Forward-compatible with a future entitlements pivot (where `Account` is the natural subject, not `User`).
- The "no FK integrity" downside is theoretical — model-level validation suffices.

**Alternatives rejected:**
- Hard FK to `users.id`: locks the gem to one subject class per install. Migration to polymorphic later is annoying.

**Implications:**
- Admin UI override form has a subject-type picker (defaults to whatever's configured as `targeting_subject`).
- v1 only supports the configured `targeting_subject`. Multiple targetable types is a v1.x feature unlocked by the schema.

### 3.5 Eval history: sampled async logging + always-on counters

**Decision:**
- **Counters:** always on. One row per `(flag_id, variant_id, day)`. Bumped atomically. Optionally batched per-request via thread-local buffer flushed in `after_action`.
- **Sampled logs:** roll a die per eval; if `< log_sample_rate`, enqueue an ActiveJob to write a row to `flag_evaluation_logs`. Defaults: `0.1` in production, `1.0` in development.
- **Sync fallback:** for low-traffic apps without a job backend, allow `config.log_writes = :sync`.
- **Retention:** `config.log_retention_days = 30` (default). `rake subflag:purge_logs` task.
- **Batch endpoint optimization:** `/values_for_user` evaluates many flags in one call. Emit ONE log row per call with a JSON column of results, not N rows.
- **Database:** writes to host's primary DB by default. Document multi-DB as opt-in for high-volume apps.

**Why:**
- A row per eval, synchronous, to the primary DB is the obvious wrong answer. A hot endpoint at 1k RPS evaluating 5 flags = 5k writes/sec into the host's primary DB. Will wreck production.
- Counters give aggregate observability ("flag X evaluated 1.2M times today, returned variant Y 73%") at negligible cost.
- Sampled logs give per-call debugging ("show me 50 recent evaluations and what context they had") without unbounded growth.
- Matches the SaaS's existing behavior so the ported test suite covers it.

**Alternatives rejected:**
- Log everything, synchronously: dangerous.
- Counters only: kills debugging.
- Separate eval buffer (Redis) + roll-up job: over-engineered for v1.

**Implications:**
- Requires ActiveJob to be set up for async path (most Rails apps have it).
- `config.log_sample_rate`, `config.log_writes`, `config.log_retention_days` are public config.
- Counter contention at very high RPS may need future optimization (per-process buffer + periodic flush), but defer until measured.

### 3.6 Public HTTP API for non-Rails callers

**Decision:** Two endpoints, mounted by the engine:

```
GET  /subflag/values_for_user
     Auth: host's existing user auth (delegated)
     Query: ?flags=foo,bar,baz (optional; absent = all flags for the user)
     Response: { "foo": true, "bar": "string", "baz": {...} }

POST /subflag/values_for_context
     Auth: host's existing auth (configurable; bearer token, signed request, etc.)
     Body: { "context": { "targeting_key": "...", "country": "US", ... },
             "flags": ["foo", "bar"]  // optional
           }
     Response: { "foo": true, "bar": "string" }
```

**Why:**
- Caller-specified flag lists (when provided) bound the API surface to what the client knows about. New flags don't auto-expose to old client builds.
- "Return all" mode supports the developer's "I want everything for this user" case (admin tools, debugging, fully-trusted clients).
- Auth delegation means the gem doesn't reinvent auth; piggybacks on the host's existing model.
- One log row per call (per 3.5) keeps eval logging tractable.

**Alternatives rejected:**
- No `flags` filter, always all: full implicit-publish exposure. Too easy to accidentally leak.
- Per-flag `scope` column with default-off opt-in: friction in the 95% case where flags are dual-purpose. (Original recommendation; reversed after pushback.)
- Two endpoints with separate auth scopes: over-engineering for v1.

**Implications:**
- No `scope` column in v1's `flags` table.
- Document explicitly: "calling without a flag list publishes everything to that client — be intentional."
- Defense-in-depth: defer per-flag "exclude from public API" kill-switch until a real need surfaces.
- The endpoint integrates with whatever auth scheme the host uses (Devise, JWT, custom session). Provide a config hook like `config.authenticate_request = ->(req) { ... return User or nil }`.

### 3.7 Schema migration from v0: clean break

**Decision:** v1 introduces a fresh schema. v0 schema is dropped. No automatic data migration in the gem.

**Why:**
- Single host (the client app), small flag count, manually re-creatable.
- Building a bidirectional migration would take longer than the client app's manual re-creation.
- v0 → v1 is conceptually a different model (multi-variant, reusable segments, polymorphic subjects) — mapping is lossy.

**Implications:**
- Write an `UPGRADE.md` for the client-app migration (specific to that app, not in the gem).
- One-off Ruby script for the client app: read v0 targeting rules (the long email lists), create v1 `Segment` rows, wire them up to flags. ~30–50 lines.
- v1 install generator drops the v0 tables (or instructs the user to do so).

---

## 4. Schema sketch (v1.0)

Names and types are illustrative; bikeshed during implementation.

```
flags
  id, key (unique), name, description
  value_type (enum: boolean, string, integer, double, object)
  default_variant_id (FK → flag_variants, nullable)
  created_at, updated_at

flag_variants
  id, flag_id (FK), name, value (string/jsonb)
  created_at, updated_at
  UNIQUE (flag_id, name)

segments
  id, key (unique), name, description
  conditions (jsonb)  -- AND/OR tree of {attribute, operator, value}
  created_at, updated_at

flag_targeting_rules
  id, flag_id (FK), variant_id (FK), segment_id (FK, nullable)
  conditions (jsonb, nullable)  -- inline override; alternative to segment_id
  percentage (integer, nullable, 0-100)
  position (integer)            -- ordering for rule evaluation
  created_at, updated_at

flag_context_overrides
  id, flag_id (FK), variant_id (FK)
  subject_type (string, nullable)
  subject_id (string, nullable)
  targeting_key (string, nullable)
  created_at, updated_at
  CHECK (subject_id IS NOT NULL OR targeting_key IS NOT NULL)
  -- v1.1
```

Added in v1.1.0:
```
flag_evaluation_logs
  id, flag_id (FK), variant_id (FK, nullable)
  subject_type (string, nullable), subject_id (string, nullable)
  targeting_key (string, nullable)
  context (jsonb)  -- snapshot of attributes at eval time
  result_source (enum: override, segment, percentage, default)
  created_at

flag_evaluation_counters
  id, flag_id (FK), variant_id (FK, nullable)
  day (date)
  count (integer)
  UNIQUE (flag_id, variant_id, day)
```

Added in v1.2.0:
```
tags
  id, name (unique), color
  created_at, updated_at

flag_tags
  flag_id (FK), tag_id (FK)
  PRIMARY KEY (flag_id, tag_id)

audit_logs
  id, actor_type, actor_id  -- polymorphic
  action (string)            -- e.g., "flag.create", "segment.update"
  subject_type, subject_id   -- the thing changed
  changes (jsonb)            -- before/after diff
  created_at
```

---

## 5. Phased roadmap

Three releases. Each is independently shippable and dogfoodable on the client app.

### v1.0.0 — Foundation (3–4 weeks focused, 2–3 months calendar)

The big one. Cut line for v1.0 is: "client app can fully migrate off v0 onto this."

- New schema: `flags`, `flag_variants`, `segments`, `flag_targeting_rules`
- Multi-variant flag model
- Polymorphic subjects (`subject_type` + `subject_id`)
- Reusable Segments (model + dedicated Admin UI page)
- Hotwire/Tailwind Admin UI: flag list, flag editor, variant editor, segment list, segment builder, targeting matrix per flag
- Install generator updates (asks for user class, sets up multi-DB hook, generates Tailwind builds)
- HTTP API: `GET /subflag/values_for_user`, `POST /subflag/values_for_context`
- Auth delegation hook
- Migration of the client app (manual + one-off script for email-list segments)
- [done] Mine SaaS targeting test cases into Ruby specs (highest-leverage prep work, do first)
  - In-memory targeting engine + flag evaluator landed alongside this as pure-Ruby POROs at `lib/subflag/targeting/`. Multi-variant flag, reusable-segment, and AND/OR/percentage-rollout logic exist as `Data.define` value objects with 56 passing specs. **Schema/AR-model/UI for these are still open** — the engine is just shaped to be wired up to AR (duck-types on `.rules`, etc.).

Out of scope for v1.0.0: context overrides, eval logging, counters, tags, audit, JSON value editor improvements.

### v1.1.0 — Operational (~2 weeks focused, ~1–2 months calendar)

- `flag_context_overrides` table + polymorphic Admin UI (subject-type picker + autocomplete)
- `flag_evaluation_logs` (sampled, async via ActiveJob)
- `flag_evaluation_counters` (atomic increment)
- Eval log viewer UI (filter by flag, by subject, by time)
- Counter aggregate views (per-flag dashboard)
- `rake subflag:purge_logs[days]`
- `config.log_sample_rate`, `config.log_retention_days`, `config.log_writes`

### v1.2.0 — Admin niceties (~1.5 weeks focused, ~1 month calendar)

- `tags` + `flag_tags` (categorize flags)
- Stale flag detection ("not evaluated in N days" badge + filter)
- `audit_logs` (record all admin actions; viewer UI)
- JSON value editor (CodeMirror in Stimulus)
- Misc polish surfaced from dogfooding v1.0/v1.1

---

## 6. Client app migration

The client app is the only live user. Migration plan, specific to that app:

1. Wait until v1.0.0 is shippable (passes its own test suite + basic Admin UI usable).
2. In the client app, drop v0 tables in a migration (or rename them as backup).
3. Run new v1 install generator. Configure `User` as targeting subject.
4. Write a one-off Ruby script (in the client app, not the gem): read existing v0 flags + targeting rules, create v1 `Flag`/`FlagVariant`/`Segment`/`FlagTargetingRule` rows. Specifically handle the "long email list" pattern: create a named segment with `email IN [...]` condition, reference it from the flag's targeting rule. ~30–50 lines.
5. Manually verify each flag in the new Admin UI matches v0 behavior.
6. Deploy. Monitor.

No staged rollout. No feature flag for the flag system. (Tempting; resist.)

---

## 7. Repository setup & cleanup

### New gem repo

- Create `github.com/subflag/subflag-rails` (public).
- Populate via `git filter-repo` from the current monorepo:
  ```bash
  git clone --no-local /Users/lucas/develop/subflag /tmp/subflag-extract
  cd /tmp/subflag-extract
  git filter-repo \
    --path sdk/packages/subflag-rails/ \
    --path-rename sdk/packages/subflag-rails/:
  git remote add origin git@github.com:subflag/subflag-rails.git
  git push -u origin main
  ```
  This preserves only the gem's commit history, with files at repo root.
- Pre-flight: grep for secrets in gem files before pushing:
  ```bash
  grep -r -i -E "(api[_-]?key|secret|password|token|bearer)" \
    sdk/packages/subflag-rails/ --exclude-dir=node_modules \
    --exclude="*.lock" | grep -v _spec.rb
  ```
- Add to new repo at root: `LICENSE` (MIT, already exists), `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `SECURITY.md`, `.github/ISSUE_TEMPLATE/`, `.github/PULL_REQUEST_TEMPLATE.md`.
- Update gemspec metadata URLs to point at new repo.
- Move gemspec to repo root.
- Set up branch protection on `main`: required PR review, required CI checks.
- Set up GitHub Actions release workflow with OIDC trust to RubyGems (preferred) or `GEM_HOST_API_KEY` scoped to a `release` environment with manual approval. Never expose release credentials to PR workflows from forks.

### Archive the SaaS code

1. **First, mine for value.** Port the Kotlin `targeting/engine/` test suite (28K LOC) into Ruby specs. This is months of edge-case work that should become the v1 gem's spec. Do this *before* archiving.
2. Tag the current private monorepo's HEAD as `v-final-saas`.
3. Add an `ARCHIVED.md` to the private monorepo: "Subflag is now an open-source Rails gem at <new repo URL>."
4. Archive the private monorepo on GitHub (read-only).
5. Archive the `subflag/sdk` public mirror with a README pointer to the new repo.

### Delete

- `server/` (Kotlin/Ktor) — archived in the monorepo, never ported.
- `web/` (React/TypeScript) — same. Screenshots taken first for use as visual spec.
- `sdk/packages/openfeature-node-provider`
- `sdk/packages/openfeature-web-provider`
- `sdk/packages/openfeature-kotlin-provider`
- `sdk/packages/openfeature-ruby-provider` — kept only if v1.0 still depends on it for the SaaS backend path. Likely deleted with the SaaS backend (3.x already implies no SaaS provider in v1).
- `subflag_provider.rb` (the gem's SaaS-pointing backend) — delete.
- `docs/` Docusaurus site.
- `sdk/examples/node-express-api`, `sdk/examples/react-web-app` — non-Ruby examples.
- Marketing site, deploy scripts, Railway config.

### Keep / migrate

- The Rails gem itself (`sdk/packages/subflag-rails/`) — promoted to root of new repo.
- The one Ruby example app under `sdk/examples/` (if it exists; otherwise create a minimal Rails example as part of v1.0).
- The Kotlin targeting test cases — mined into Ruby specs before the monorepo is archived.

### subflag.com domain

- Replace the current landing page with a one-page sunset notice: "Subflag is now an open-source Rails gem — see github.com/subflag/subflag-rails." Plain static HTML. No build pipeline.
- Or redirect to the new repo URL directly.
- Decide later whether to renew or let expire. Not blocking anything.

---

## 8. CI / release

### Test matrix

GitHub Actions matrix:
- **Rails:** 7.0, 7.1, 7.2, 8.0 (drops 6.1 — EOL'd, not worth carrying)
- **Ruby:** 3.2, 3.3, 3.4 (drops 3.1 — EOL'd March 2025; targeting engine uses `Data.define` which requires 3.2+)

Use the `appraisal` gem to manage per-Rails-version Gemfiles.

Update `gemspec`:
- `spec.required_ruby_version = ">= 3.2.0"` (bumped from `>= 3.1.0` for `Data.define`)
- `spec.add_dependency "railties", ">= 7.0"` (bump from `>= 6.1`)
- `spec.add_dependency "actionview", ">= 7.0"` (bump from `>= 6.1`)

### Release process

- Tag-driven: push a `v1.0.0` git tag → GitHub Actions workflow builds + publishes to RubyGems.
- Use RubyGems OIDC trust (preferred over long-lived API key).
- MFA required on RubyGems (already declared in gemspec metadata).
- `gem owner subflag-rails` — confirm I'm the owner. Add a backup owner if possible.

### Versioning

- v1.0.0 → v1.1.0 → v1.2.0 as the phased roadmap.
- Semver strict from v1.0 forward. Breaking changes → v2.0.
- CHANGELOG.md updated per release. Migration steps for breaking changes called out explicitly.

---

## 9. Deferred decisions

Things explicitly punted. Do not pre-build for these.

- **Multi-environment management UI** (Option B shared DB / Option C cross-env API). Revisit only if dogfooding reveals daily friction.
- **Per-flag "exclude from public API" kill-switch.** Add when a real flag needs it.
- **Account/Workspace/Team as additional targeting subjects.** Schema is ready (polymorphic). UI hook added when needed.
- **Paid Pro tier** (Sidekiq Pro model). Defer until stars/installs justify spending time on a paywall.
- **External launch** (Reddit/HN/Rails Weekly post). Defer past v1.0. Ship privately, dogfood, then promote when v1.2 has shipped and the gem is genuinely complete.
- **Python/Go SDKs** (or any non-Ruby SDK). Out of scope, possibly forever.
- **Open-source contribution acceptance.** Decide policy when a PR shows up. Until then, no contribution-flow infrastructure beyond the basics.
- **Cross-flag dependencies** ("only enable B if A is on"). SaaS didn't have it, v1 doesn't need it.
- **Scheduled rollouts** ("enable at 9 AM tomorrow"). Out of scope.
- **Webhooks on flag change.** Out of scope.

---

## 10. Anti-goals

What v1 explicitly is NOT.

- **Not a multi-tenant SaaS.** No `Organization`/`Account` ownership model inside the gem (the host's app may have one; the gem doesn't care).
- **Not authenticated by the gem.** Auth is delegated to the host. The gem invents no users, roles, or sessions.
- **Not API-key-authenticated.** No `subflag_api_keys` table. The Android endpoint authenticates as the user via the host's auth.
- **Not OpenFeature-multi-language.** Ruby/Rails only. The OpenFeature provider for Ruby may stay if it's the cleanest integration path, but no Node/Web/Kotlin maintenance.
- **Not "drop-in zero-config."** The install generator asks meaningful questions (user class, context attributes). The cost of asking is worth the resulting UX.
- **Not feature-complete vs the SaaS dashboard.** Some SaaS features (env switcher, copy-between-envs, multi-project) are intentionally cut.

---

## 11. First-week task list

Concrete sequencing for the start of work.

1. Pre-flight: grep gem files for secrets. Resolve any hits.
2. Create new public repo `subflag/subflag-rails`.
3. Run `git filter-repo` from monorepo clone, push to new repo.
4. Update gemspec: metadata URLs, Rails 7.0 minimum, move to repo root.
5. Set up CI matrix (Rails × Ruby), branch protection, release workflow with OIDC.
6. Add `LICENSE`, `CONTRIBUTING.md`, `SECURITY.md`, `CODE_OF_CONDUCT.md`, issue/PR templates.
7. Mine Kotlin targeting test cases → Ruby specs scaffold (this becomes the spec for v1.0 evaluation behavior).
8. Tag private monorepo as `v-final-saas`, prepare archive.
9. Begin v1.0.0 development: new schema, new generators.

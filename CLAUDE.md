# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## We are in a rebuild phase

`PLAN.md` is the source of truth for this repo right now. **Read it before doing anything non-trivial.** The gem is mid-pivot:

- The Subflag SaaS (Kotlin server + React dashboard + non-Ruby SDKs) is being wound down.
- `subflag-rails` is being promoted from "one of several SDKs" to **the product**.
- v1.0 is a ground-up rewrite that ports the SaaS's targeting model into the gem (multi-variant flags, reusable Segments, polymorphic subjects). Phased v1.0 → v1.1 → v1.2 per PLAN §5.
- Capacity is ~5–15 hrs/wk (evenings + client time). Calendar estimate is 4–6 months.
- Cut line for v1.0: "client app can fully migrate off v0 onto this." Everything else is deferred.

**Implication for any change Claude makes:** check whether the area you're editing is on the v0-to-be-deleted list (PLAN §7 "Delete") or part of the v1 schema/UI being built (PLAN §3, §4). Don't polish or extend v0 code that's scheduled for removal — `subflag_provider.rb` (cloud backend) and the broader Subflag-Cloud path are going away; the OpenFeature dependency may go with them.

## Final-unless-dogfooded decisions (PLAN §3)

These are settled. Don't relitigate without new evidence:

- **UI: Hotwire + Tailwind, precompiled into the gem.** Host app installs zero JS toolchain. Treat the dead React app as a visual spec; do not port its code.
- **Multi-env: per-env DBs.** No `Environment` entity in schema. No env switcher UI.
- **Context: host's `User` model via configured block,** with an anonymous attribute-bag fallback. No `subflag_contexts` table.
- **Subjects are polymorphic (`subject_type` + `subject_id`).** v1.0 only exposes the configured `targeting_subject`; schema is ready for more.
- **Eval logging: sampled async via ActiveJob + always-on counters.** Never one synchronous row per eval.
- **No v0→v1 data migration in the gem.** Clean break. Client app gets a one-off script.

## Explicit anti-goals (PLAN §10)

The gem is **not** becoming: multi-tenant, API-key-authenticated, OpenFeature-multi-language, drop-in zero-config, or feature-parity with the SaaS dashboard. If a request implies any of those, surface the conflict before building.

## Deferred — don't pre-build (PLAN §9)

Multi-env management UI, per-flag public-API kill-switch, additional targeting subject types, paid Pro tier, external launch, non-Ruby SDKs, cross-flag dependencies, scheduled rollouts, webhooks. Schema-level forward-compatibility (e.g., polymorphic subjects) is fine; UI/feature work is not.

## How Lucas works (see memories)

- [[user-role-and-stack]]: solo dev, Rails 5/6 → 7+/Hotwire transition (new to Turbo/Stimulus), comfortable with React/Kotlin background. Evenings + client time.
- [[feedback-decision-style]]: lead with the simplest option that meets the stated need. Don't hedge — give one concrete recommendation with reasoning; pushback is signal, not failure. When he picks the simpler option, treat deferred complexity as a real revisit trigger with named conditions.
- [[feedback-grill-format]]: on `/grill-me`, each question presents the decision with tradeoffs and an explicit recommendation. Use however many options make sense for the decision — don't force A/B/C. One question at a time.

## Commands

```bash
bundle exec rspec path/to/spec.rb:LINE   # one example
bundle exec rake                          # default: spec + rubocop
```

`spec/spec_helper.rb` stubs `::Rails` so specs run without a host Rails app — extend that stub rather than booting Rails when adding specs that touch new Rails APIs.

## When PLAN.md and the code disagree

PLAN.md wins for direction; the code wins for "what's true right now." If you find drift (PLAN says X but code does Y), flag it — it usually means either the code hasn't been updated yet (expected during rewrite) or PLAN.md needs revising.

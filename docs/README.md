# FMD app: start here

Everything needed to build the FMD (FindMyDentist) mobile app. Written 29 Nov 2026 from the backend
(`main-websie/server` @ commit `bef000c`), the backend team's own web apps, the website, and the clickable prototype.

Read in this order:

| File | What it covers |
|---|---|
| [01-context.md](01-context.md) | Who builds what, the repos, the prototype, decisions made, working rules |
| [02-backend.md](02-backend.md) | The API: auth for mobile, every endpoint, errors, limits, and the blockers to fix first |
| [03-phase1-screens.md](03-phase1-screens.md) | Every Phase 1 screen: fields, rules, states, exact wording |
| [04-rules-and-messages.md](04-rules-and-messages.md) | Validation rules and the backend's exact messages |
| [05-design.md](05-design.md) | The look (Draft 01 Obsidian Royal): tokens, type, components, navigation |
| [06-flutter-structure.md](06-flutter-structure.md) | Project layout, packages, state, testing |
| [07-roadmap.md](07-roadmap.md) | What comes after Phase 1, what the backend lacks, and what not to build |
| [08-app-decisions.md](08-app-decisions.md) | Decisions made while building, and where the docs and the backend differ |
| [apis.md](apis.md) | Every backend endpoint (89) and whether the app uses it (63) |
| [09-backend-reference.md](09-backend-reference.md) | The older backend (`main`, 89 routes), route by route |
| [10-backend-staging-reference.md](10-backend-staging-reference.md) | **The current backend (`staging`, 348 routes)**: every route, shapes, rules, and what the app must change (section 27) |
| `reference/` | `rules.js` (every rule ported from the backend, tested), `api-samples.json` and `api-recorded-session.json` (real API responses) |

## The one-line version

Build **Phase 1** first: exactly what the backend supports today (sign-in, account, Find a dentist, dentist
verification and profile, Clinic OS basics), in the **Draft 01** look. Everything else in the prototype's
"Full idea" mode is a roadmap, not a spec.

Live prototype: <https://fmd-app-prototype.vercel.app/?mode=phase1> (Phase 1) and
<https://fmd-app-prototype.vercel.app> (full idea). Its source is in `../fmd-website/phone_prototype/`.

# FMD app

Flutter mobile app for FMD (FindMyDentist). Read `docs/README.md` first: it links the context, the backend
contract, the Phase 1 screen spec, rules and messages, design, structure and roadmap.

- Build Phase 1 (`docs/03-phase1-screens.md`) against the real backend (`../main-websie/server`). Don't build
  features the backend can't serve; `docs/07-roadmap.md` lists what's missing and what not to copy from the draft.
- Look: Draft 01 Obsidian Royal (`docs/05-design.md`).
- Rules: port `docs/reference/rules.js` and test it against `docs/reference/api-recorded-session.json`.
- Branches: all new work happens on `staging` (feature branches start from it, PRs target it). `main` is the Play Store
  version: never commit or push to it directly; it changes only by a `staging` → `main` PR when the user asks for a release.
- Git: commit, push and open PRs only when asked. **No AI attribution** in commits or PRs (no `Co-Authored-By`,
  no "Generated with" lines).

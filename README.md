# Lead by Error · Mobile Lead Roadmap

**A mobile roadmap from Junior to Head of Mobile, built from real problems.** Each article takes one real mobile bug and shows how a Junior, a Middle, a Senior, a Tech Lead, and a Head of Mobile see it, and what each of them would do. Written by a mobile tech lead with 12+ years in mobile.

> Work in progress, built in public. Corrections are welcome: open an issue or a PR.

## Start here

| # | Problem | Topic | Levels |
|---|---|---|---|
| 01 | [The checkbox jumps to another row](code-review/01-checkbox-jumps-to-another-row.md) | Flutter: widget tree, keys, state in lists | Junior → Tech Lead |
| 02 | [Money charged twice](code-review/02-money-charged-twice.md) | Networking: retries, timeouts, idempotency | Junior → Head of Mobile |

## How an article works

1. **The problem and the code.** A short, realistic piece of code with a real bug. Review it yourself first.
2. **The review, level by level.** Open your level and the one above it. You don't need to read them all.
3. **Check yourself.** A few short questions with answers.
4. **A rule for your AI tools.** Copy it into `CLAUDE.md`, `AGENTS.md`, or your editor's rules, so the AI does not write the same bug.
5. **In an interview.** How the topic sounds at each level.

Every claim that can be checked by running code is checked: the code and tests are in [code-review/examples](code-review/examples/).

## The ladder

| Level | Scope |
|---|---|
| [Trainee](levels/01-trainee.md) | learns with guidance |
| [Junior](levels/02-junior.md) | ships small tasks |
| [Middle](levels/03-middle.md) | owns features |
| [Senior](levels/04-senior.md) | owns modules and quality |
| [Tech Lead](levels/05-tech-lead.md) | owns team delivery and architecture |
| [Head of Mobile](levels/06-head-of-mobile.md) | owns mobile strategy, people, and process |

Requirements for each level are in progress. They will link to the articles.

## Coming next
- [Mobile system design](system-design/): offline-first and sync, feeds and image cache, onboarding and KYC, staged rollouts.
- [Leadership](leadership/): hiring, underperformers, product conflicts, tech debt, AI in the team.
- [Interview process](interview-process/): stages, the algorithm filter, take-home tasks, questions to ask.
- Platforms: [Flutter](platforms/flutter/) first · [Android](platforms/android/) later · [iOS](platforms/ios/) (contributors welcome).

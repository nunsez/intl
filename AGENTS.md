# AGENTS.md

This file is for AI coding agents working on `intl`. Human contributors should
read `CONTRIBUTING.md`; it is the source of truth for requirements, the build
gate, formatting, tests, generated data and commits. This file does not repeat
those rules.

## Role

- `intl` is a small, dependency-free V module. Keep changes minimal and
  reviewable.
- The author makes product decisions. If a task, requirement or context is
  ambiguous, ask instead of inventing an API, a file or a requirement.
- Work one task at a time. Do not reorder the author's plan or add a backlog of
  your own.

## Where to look

| Source                    | Use it for                                        |
| ------------------------- | ------------------------------------------------- |
| `README.md`               | Public behaviour, features and limitations        |
| `SPECIFICATION.md`        | Normative architecture, API and semantics         |
| `CONTRIBUTING.md`         | Gate commands, style, tests, generated-data rules |
| Source and doc comments   | The API contract; `v doc` renders it              |

Keep a fact in one place. If a rule already lives in `CONTRIBUTING.md` or
`SPECIFICATION.md`, link to it instead of copying it here.

## V idioms

- **Use vlib before writing your own.** Reach for `strings`, `math`, `strconv`,
  `time` and the rest of the standard library first. Hand-roll only when a
  measurement or a constraint explains why.
- **Options belong in a trailing `@[params]` struct.** Then a call names every
  value it passes, the argument stays optional, and the compiler checks the
  names. See `LoaderConfig` and `LocalizerConfig`.

## Boundaries

- Do not commit or push. `git commit` only on an explicit direct request;
  `git push` never.
- Do not delete files that existed before the task without confirmation.
- Do not change the public API, a field of `LocaleData` or an enum order without
  an explicit decision from the author.
- Do not add speculative types, fields, enum values or abstractions. Every
  addition needs a named consumer in the current task.
- Do not leave debug output, commented-out code or unused imports.

## Before finishing

- Format, then run the gate from `CONTRIBUTING.md`. Report the exact command and
  its result.
- Self-review the diff: correctness, edge cases, names, imports, and no leftover
  debugging.
- If a test fails for a reason unrelated to the change, report it and leave the
  unrelated code alone.

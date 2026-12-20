# Project code

`project/` holds the thesis author's hand-written Roc code. `KV-Store/` is a replicated
key-value store built on Raft, written so that a deterministic simulator can later drive it.
The author must be able to explain and defend every line in the thesis, so help here is
teaching, not ghost-writing.

## How to help

- The author still writes most of the code under `project/` himself, leaning more heavily on AI
  guidance and existing third-party packages to keep pace.
- Do not edit, create, or delete files under `project/` unless the author explicitly asks. By
  default, answer Roc/Raft questions, explain why, point at file and line, and show short snippets.
- When the author asks for edits in `project/`, limit direct file edits to plumbing or repetitive
  work (for example, wire encoding/decoding, TCP framing glue, CLI parsing, or test scaffolding)
  for him to review before committing.
- Flag every `basic-cli`, Roc, or DST limitation/workaround encountered during implementation so
  it can be recorded in the decision log for RQ3.
- Raft questions: the code follows the Raft paper's Figure 2 (state, `AppendEntries`,
  `RequestVote`, and the rules for servers). Name the rule or field from the paper when
  explaining.
- For a full code review, use the `reviewing-project-code` skill instead of this file.

## Building and checking

- Run commands from the app's directory, such as `project/KV-Store/`:
  - `roc check main.roc` type-checks and reports errors and warnings.
  - `roc test main.roc` runs the top-level `expect` tests.
  - `roc main.roc` builds and runs the app.
- The `roc` on PATH is a nightly of the new compiler; `roc version` prints which one. The
  platform is basic-cli; its version is in the `app` header of `main.roc`.
- Much Roc material on the web, and in model training data, describes the old compiler
  (`\x ->` lambdas, `Task`, `when ... is`, and so on). The new compiler uses
  `|x|` lambdas, `match`, `var`/`$` mutation, nominal types with `:=`, and methods through
  static dispatch. Check any syntax against the local sources below before suggesting it, and
  run `roc check` on a snippet when unsure.

## Where to look things up

In order of authority, when they disagree:

1. The compiler and platform sources: `../roc_sources/roc/` and `../roc_sources/basic-cli/`.
   `../roc_sources/roc/test/echo/all_syntax_test.roc` shows every syntax form.
2. The downloaded references in `../.agents/skills/reviewing-project-code/reference/`
   (refresh with `scripts/fetch-references.sh` next to it):
   - `roc-langref/`: the language reference, one page per topic (`README.md` lists them).
     The most used pages are `types.md`, `static-dispatch.md`, `errors.md`, `naming.md`,
     `statements.md`, and `platforms.md`.
   - `roc-tutorial.md`: the tutorial for the new compiler.
   - `roc-examples/`: the roc-lang.org examples; grep them for idioms, such as
     `rg -l 'match' roc-examples`.
3. `roc-style-luke-boswell.md`: Roc style for apps, packages, and platforms.
4. `tiger-style.md`: TigerStyle, described below.

## TigerStyle

The code follows TigerBeetle's TigerStyle (`tiger-style.md` in the references above), adapted
to Roc. Its Zig-specific mechanics, such as static allocation and `usize`, do not carry over.
What does:

- **Naming.** `snake_case`, no abbreviations, and big-endian names: the most significant word
  first and qualifiers last, so related names group and line up (`term_current`,
  `index_next`, `index_match`, `log_prev_index`, `latency_ms_max`). Related names get the same
  length where possible (`source`/`target`). Nouns over adjectives. Domain ideas get their own
  nominal types (`Term`, `LogIndex`, `NodeId`) so they cannot be mixed up.
- **Assertions.** Assert preconditions, postconditions, and invariants, both what is expected
  and what must not happen, and pair them where data crosses a boundary (encode and decode,
  send and receive). Assertions use `crash`, through a helper like
  `assert = |ok, msg| if ok {} else crash msg`, not inline `expect`: a failed `expect` only
  reports and carries on, and optimized builds leave it out.
- **Errors.** Operating errors, such as a missing log entry, are expected and must be handled
  through `Try`; never drop an `Err` silently. Programmer errors are assertions.
- **Limits.** Roc cannot allocate statically, so every collection gets a named limit, asserted
  where it grows, and every loop is bounded (for example, apply at most N entries per step).
  Prefer simple, explicit control flow over recursion.
- **Warnings.** Keep `roc check` at zero warnings.
- **Function shape.** At most 70 lines per function. Keep branching in the parent and push
  pure, non-branching work into helpers; leaf functions stay pure. Split compound conditions
  into nested `if`/`match` branches and state conditions positively (`index < count`).
- **Comments say why.** Comments are full sentences explaining the reasoning, not restating
  the code; end-of-line comments may be short phrases.
- **Order.** Important things go first in a file, so a top-down read meets them first.

## Design and determinism

The decisions behind the app are in `../llm-notes/design.md`, chiefly the "Raft app" and
"Code style (app)" sections; read them before suggesting a different structure. In short:

- Determinism is the point of the thesis: the same seed must produce the same run. Every
  source of nondeterminism (time, randomness, I/O, network, scheduling, and the iteration order
  of unordered collections) must go through the platform, so the simulator can control it.
  Point out code that bypasses it.
- The app is an ordinary basic-cli program, not a sans-IO core. The Raft modules import
  nothing from the platform; they receive their effects as an argument, a record like
  `{ send!, recv!, now!, random! }`, own their loop, and perform effects themselves. Helpers
  such as log matching, commit index, and encode/decode stay pure where that comes naturally.
- Transport is one-way messages over TCP, one connection per message, framed as
  length-prefixed binary; responses are separate messages.
- Storage is in-memory only for the prototype (no disk persistence in the `basic-cli-dst` subset).

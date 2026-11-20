---
name: reviewing-project-code
description: Reviews the thesis project code under project/ (the hand-written Roc code, such as KV-Store) without editing it. Use when asked to review code, a diff, or a change in project/.
---

# Reviewing project code

The code under `project/` is written by hand by the author, who must be able to defend every
line of it in the thesis. A review here teaches; it does not fix.

## Rules

- Never edit, create, or delete files under `project/`, and do not paste complete replacement
  code. Point at the problem, explain why it is one, and describe the fix in words. A short
  snippet of at most a few lines is fine when words cannot make it clear.
- Review only what was asked: the uncommitted diff under `project/` by default
  (`git diff -- project/` plus untracked files from `git status -- project/`), or the files,
  commit, or range the user names.
- Check Roc syntax and platform APIs against the references below and the local sources before
  claiming something is wrong: `roc_sources/roc/test/echo/all_syntax_test.roc` for syntax and
  `roc_sources/basic-cli/` for the platform. Run `roc check` on the changed app when a `roc`
  binary is available, and say so when it is not.
- Ground style and design findings in the references: name the guide and section a finding
  comes from, so the author can read the rule. Mark findings that rest on judgment alone.

## References

Downloaded copies in `reference/` (date in `reference/FETCHED`; rerun
`scripts/fetch-references.sh` to refresh). Read the ones that apply to the change before
reviewing; grep the larger ones for the construct at hand.

- `reference/roc-langref/`: the official Roc language reference, one page per topic
  (`README.md` lists them). The source of truth for semantics and for Roc's own conventions,
  chiefly `naming.md`, `errors.md`, `types.md`, and `static-dispatch.md`; `platforms.md`
  covers the app/platform boundary.
- `reference/roc-style-luke-boswell.md`: opinionated Roc style for apps, packages, and
  platforms, building on the langref. The primary style guide beyond the langref.
- `reference/roc-tutorial.md`: the Roc tutorial for the new compiler. Language semantics and
  idioms.
- `reference/roc-examples/<Name>/`: the roc-lang.org examples, each a `README.md` plus `.roc`
  sources. `AllSyntax/main.roc` shows every syntax form; find idioms with
  `rg -l '<construct>' reference/roc-examples`.
- `reference/tiger-style.md`: TigerBeetle's TigerStyle. Use its safety, assertion, naming,
  and bounded-resource principles, and its emphasis on determinism, which matter for a DST
  thesis. Its Zig-specific mechanics do not apply to Roc.
- `reference/rust-api-guidelines/`: the Rust API Guidelines (start with `checklist.md`).
  Use them by analogy for naming, conversions, error types, and type-driven API design the Roc
  references leave open, and say that it is an analogy.
- `reference/rust-style-guide/`: the Rust style guide. Formatting only, and only by analogy
  where `roc format` and the Roc references leave a question open.

When references disagree, follow this order: the Roc compiler sources, the langref, and the
tutorial, then Luke Boswell's Roc style guide, then TigerStyle, then the Rust API
Guidelines, then the Rust style guide.

## What to look for

In order of importance:

1. Correctness: bugs, unhandled errors, wrong results on edge cases.
2. Determinism, the point of the thesis: every source of nondeterminism (time, randomness, I/O,
   scheduling, iteration order of unordered collections) must go through the platform
   boundary so a simulator can control it. Flag any that does not, and any state that would
   differ between two runs with the same seed.
3. Design: whether the app/platform split is clean and whether the code would be easy to
   explain in the thesis. Flag code the author may struggle to justify.
4. Safety in the TigerStyle sense: assertions on invariants, explicit bounds on loops,
   queues, and memory, and errors handled rather than ignored.
5. Idiomatic Roc, naming, and readability, per the style references.

## Report

Group findings by severity (must fix, should fix, consider). For each, give a link to the file
and line, what is wrong, why it matters, and a hint toward the fix. End with a one-line verdict.
If nothing is wrong, say so plainly instead of inventing findings.

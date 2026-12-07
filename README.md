# Bachelor thesis: Roc platform model for deterministic simulation testing

Deterministic simulation testing is hard and puts a lot of constraints on your applications design and code.
Rocs platfrom model provides a native boundary to decouple non determinism from the application.
This thesis explores that boundary and how it might help writing a deterministic simulator for your applications or even a general one.

All of the projects code is written by myself, excluding the experiments. Not because I hate LLMs but because I think it is valuable in this context to do so.
I need to defend this thesis and its project so I should know whats written in it and more importantly why it was written.
The thesis will also be hand-written, the expose isn't.

Everything below this line is LLM-generated.

---

This repo contains most of the work for my bachelor thesis about deterministic simulation testing with roc.

- [project/](project/): the author's hand-written Roc code for the thesis.
  - [KV-Store/](project/KV-Store/): replicated key-value store built on Raft (on upstream basic-cli, to be run under the deterministic simulator).
- [expose.typ](expose.typ): the one-page exposé (build commands at the top of the file; the university version needs `.env`, see `.env.example`; earlier long versions are in git history). [expose-public.pdf](expose-public.pdf) is the shareable build, without university, student ID or supervisor.
- [notes/](notes/): the author's own notes. [notes/criteria.md](notes/criteria.md): evaluation criteria v1 (sources of nondeterminism, practices required of the app, simulator properties)
- [llm-notes/](llm-notes/): notes written by AI agents (Amp), recording the author's decisions, reading and experiment results. See its README.
  - [reading.md](llm-notes/reading.md): Zotero triage (essential, cite only, skip) and missing sources
  - [design.md](llm-notes/design.md): design decisions and their reasons
  - [criteria-v1.md](llm-notes/criteria-v1.md): evaluation criteria v1 draft (v0 is in git history)
  - [findings.md](llm-notes/findings.md): experiment results, basic-cli facts, prior art, Zulip feedback
  - [basic-cli.md](llm-notes/basic-cli.md): basic-cli's platform structure
  - [open-questions.md](llm-notes/open-questions.md)
- [experiments/](experiments/): `baton` (several blocking nodes under a seeded scheduler, with `Fiber.spawn!` for fibers inside a node; flake and `build.sh`), `platform-compatibility` (unchanged source on upstream), and `subset-link` (full API trim and subset-only host linking)
- [roc_sources/](roc_sources/): upstream basic-cli and the Roc compiler as git submodules, for
  reading and for the experiments' scripts. Clone with `git clone --recurse-submodules`, or run
  `git submodule update --init` afterwards.
- [dst_sources/](dst_sources/): TigerBeetle and FoundationDB as git submodules, set up to run
  their simulators (the VOPR, `fdbserver -r simulation`) by hand. See its README.

Feedback from the Roc Zulip thread "Deterministic simulation testing (DST) with Roc platforms"
(2026-10-23/24) is summarized in [llm-notes/findings.md](llm-notes/findings.md).

# Local source checkouts

- This thesis workspace is `~/dev/thesis`.
- Upstream sources are git submodules under `roc_sources/`: basic-cli in `roc_sources/basic-cli/`
  and the Roc compiler in `roc_sources/roc/`. After cloning, run
  `git submodule update --init`.
- Prior-art simulators are git submodules under `dst_sources/`: TigerBeetle (VOPR) and
  FoundationDB, pinned to the tags their tooling matches. `dst_sources/README.md` says how to
  run them.
- Roc's syntax examples are in `roc_sources/roc/test/echo/all_syntax_test.roc`.
- Check these local sources before searching elsewhere for platform or language details.
- The experiments pin their own revisions (`--rev`, `--glue-rev` in each `check.py`), so the
  submodule commits are for reading, not what the experiments build against.

# Project code

- `project/` holds the thesis author's hand-written Roc code (`project/KV-Store/`). Before
  answering questions about it or about Roc, read `project/AGENTS.md`: it covers how to help,
  commands, where to look up Roc, TigerStyle, and the design.

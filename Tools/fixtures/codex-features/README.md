# Codex feature flags, reviewed per version

*Some working documents referred to here (the owner's check list, session notes and research) are kept private.*

The doc lines are quoted from OpenAI Codex (https://github.com/openai/codex), licensed under the Apache License 2.0.

One file per Codex version Glint has met: the flags that version turned on by default and that Glint's lists
did not know, each with its stage, its default and its doc comment, and what Glint's learn rule does with it.
They are the reviewed side of the rule the owner approved on 2026-11-26 (O1, O2 a-d in
`docs/handoff/research/2026-11-26-cli-resilience/owner-decisions.md`):

- **switchOff** — Glint writes `[features] <name> = false` into its own `config.toml`, learned for that Codex
  version from what the server reports before any user text, restarts once and runs the same check again, which
  must report the flag off (`CodexLearn`, `CodexPreflight.featureCheck`).
- **keepAtDefault** — never switched off: on the reviewed keep-at-default list, or its name holds a protection
  word (approval, approve, review, guardian, untrusted, trust, sandbox, policy, permission, elicitation, secure,
  safe, restrict, deny, confirm, protect, guard); in an act also mcp, app, connector, tool_call or oauth. Left at
  Codex's default, allowed, and reported, so the owner sorts it into a list in the next build.
- **removedStage** — at stage `removed`: allowed by its stage alone ("The feature flag is useless but kept for
  backward compatibility reason", features/src/lib.rs), unless Glint has ever switched it off, which stops
  ChatGPT answers.

The doc lines are read as text from `codex-rs/features/src/lib.rs` at the version's `rust-v` tag; nothing was
executed. `removedStageEnabled` lists the removed flags the server reports enabled, and whether
`Features::apply_map` skips the key, so that no config can change it. `CodexLearnTableTests` holds every verdict
to `CodexLearn`, and `Tools/tests/test_spike_codex_act.py` holds the act probe's copy of the rule to it.

These files are not part of the pinned schema in `codex-schema/`, whose `SHA256SUMS` lists every file it holds.

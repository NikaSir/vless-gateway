# Single-VLESS trial implementation plan

**Goal:** Deliver beta014 with a separately invoked, time-limited single-source/single-destination routed trial.
**Architecture:** root-only Go renderer plus a volatile shell/procd guard. Preserve existing baseline and installation gates.
**Spec:** docs/superpowers/specs/2026-12-26-single-vless-trial.md

- [ ] Red/green Go tests for exact derived inbound, one outbound, rejection of foreign configuration and private output.
- [ ] Red/green shell guard tests of scoped rule, foreign resource refusal, timer gating, partial/hard failure and cleanup; production script refuses unauthorized or incompatible execution.
- [ ] Package guard, documentation and tests in existing branch; verify secret scan, local tests and CI before delivery. No merge or install.

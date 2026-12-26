# Persistent system-config recovery implementation plan

**Goal:** exercise persistent five-file disk recovery with metadata and early boot entry.
**Architecture:** source read-only snapshot and parsed candidate from beta010, private filesystem-shaped target, durable journal and lock. Explicit optional bench init only.
**Tech stack:** POSIX shell, BusyBox, UCI, procd, flock, sha256sum, stat.
**Spec:** docs/superpowers/specs/2026-12-26-host-recovery-design.md

- [x] Write a failing fixture test of durable baseline/candidate, metadata preservation, interrupted publication, committed boot recovery and refusal of foreign data/symlinks.
- [x] Implement the host-shaped guard and optional boot hook using a unique journal namespace, with no live target argument.
- [x] Integrate package manifest and CI, document scope and physical test instructions.
- [ ] Verify regression suite and exact CI, package version beta011 only after green.

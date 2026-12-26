# Beta013 DIRECT transit implementation plan

**Goal:** protected isolated physical two-port routed transit.
**Architecture:** explicit DIRECT candidate profile, same protected
beta012 guard with persistent profile identity; no direct commit.
Actual UCI parser plus root-only namespace kernel test; not a claim
of device fw4 execution.
**Spec:** docs/superpowers/specs/2026-12-26-isolated-direct-transit.md

- [x] RED profile and refusal tests in private fixture.
- [x] Generate constrained DIRECT UCI candidate and pass through snapshot pipeline.
- [x] Bind profile and deadline to guard; validate actual fw4 runtime, no commit.
- [x] Add actual UCI and separate namespace forwarding fixture; regression tests.
- [ ] Exact CI, ARM64 archive inspection and delivery; physical trial separately authorized.

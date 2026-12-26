# Beta012 isolated live topology implementation plan

**Goal:** protected offline management-port trial with actual host rollback.
**Architecture:** separate live guard, fixed live journal path, accepted
beta011 snapshot producer, independent procd timer, checked early boot hook.
Production installer gate remains intact. Private fixture exercises the
same state machine and atomic file replacement without system operations.
**Spec:** docs/superpowers/specs/2026-12-26-isolated-live-topology.md

- [x] RED transaction state and refusal tests in private fixture.
- [x] Implement journal, protected real target, local console and offline
  preflight, boot hook and timer, bounded system restart, fresh management check.
- [x] Test boot/manual/expiry recovery and package/CI wiring.
- [ ] Verify and deliver exact CI archive; seek separate physical approval.

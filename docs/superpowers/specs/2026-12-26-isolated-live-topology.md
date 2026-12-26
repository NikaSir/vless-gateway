# Beta012: protected isolated physical management trial

Goal: first actual application of the established candidate on the owned
NanoPi, offline, with a durable restore of exactly five configuration files.
Do not activate inline policy or attach the home network. Choose runtime
bounded service restarts and a procd timer over trial-on-reboot: the proven
early boot hook always restores unconfirmed transactions, rather than
risking a boot into an unguarded candidate. Expiry restores the durable
baseline before requesting one controlled reboot. On reboot the guard
verifies the baseline before networking starts. The actual physical trial
requires separate owner approval, interactive local console and all three
Ethernet cables removed; web/SSH cannot authorize activation. Then attach
only the isolated laptop to eth0 with 192.0.2.2/30. First physical run
must allow expiry, not commit. The installer remains blocked.

One fixed live journal; explicit owner console activation, exact observed
hardware/OS, permanent distinct MACs, baseline UCI shape and empty staged
edits, valid source metadata, boot-hook checksum and enabled link, timer
registered before any write, monotonic expiry, lock serializes changes.
Each file is replaced atomically with original metadata, prevalidation
of all known target files, durable applied marker. A partially replaced
configuration is recovered on reboot. Runtime expiry writes and verifies
baseline, records reboot-pending and requests reboot; on boot the status
becomes rolledback. Restore refuses foreign current data or metadata,
corrupt backup and staged UCI; use independent console if any refusal.
Committed state requires authenticated fresh management SSH connection
with source 192.0.2.2, local 192.0.2.1, route via eth0, no default route,
data ports physically disconnected, applied candidate matches, active timer
and valid fw4. Commit remains optional and explicitly separate. An
explicit rollback from console or fresh management remains available.

CI runs the identical transaction engine in a private filesystem-shaped
target (fixed fixture namespace, no actual system commands). It tests
unarmed apply refusal, deadline, partial publication, boot recovery,
runtime rollback/reboot-pending state, commit persistence and manual rollback,
foreign/mismatched metadata, corrupted journal, staged edit preservation.
Actual service restart and management paths require physical acceptance.

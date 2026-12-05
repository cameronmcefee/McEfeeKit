# Ledger

An index, not an archive: one line per resolution worth carrying, each pointing at where the real context lives.

- 2026-11-02 — R1 [components] Finished the shared spinner initiative: McEfeeKit 2026.1.0 exports CircularProgressView and DelayedSpinner, with tint falling back to the app’s accent color, and each app’s switch is tracked in its own repo. [#2](https://github.com/cameronmcefee/McEfeeKit/issues/2)
- 2026-12-03 — R2 [components] Finished the versioned saved models initiative: McEfeeKit 2026.2.0 adds McEfeeKitPersistence (VersionedStore, canonical JSON matching mcefeekit-js v1.0.1) and McEfeeKitPersistenceTesting golden-file checks, with append-only and conformance CI on every PR. [#4](https://github.com/cameronmcefee/mcefeekit/issues/4)
- 2026-12-04 — R3 [components] McEfeeKit releases are bare tags with no GitHub Release page or published notes, because it's Cameron's own package and no one else should depend on it. [#6](https://github.com/cameronmcefee/mcefeekit/issues/6)
- 2026-12-04 — R4 [components] Finished the versioned store follow-ups: McEfeeKit 2026.4.0 adds VersionedStore.save(_:layout: .compact) for URL payloads (pretty stays the default and the golden-file form), and mcefeekit-js#2 adds a runs-on input to the reusable append-only workflow for v1.1.0. [#10](https://github.com/cameronmcefee/mcefeekit/issues/10)
- 2026-12-04 — R5 [components] A saved file from a newer build is refused but not reported: VersionedStore.load (McEfeeKit 2026.5.0) and mcefeekit-js load (v1.2.0) throw newerVersion / newer_version without calling report, and each app designs its own update screen. Every other issue is still reported. Follows Cameron's agents.md ruling 3c926cd3. [#13](https://github.com/cameronmcefee/mcefeekit/issues/13)

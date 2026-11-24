# Independent audio outputs

- [x] Verify native per-player API and connected target — SDK header and Apple docs, 2026-11-22.
- [x] Enumerate outputs and handle disappearance without default fallback — 3 new Swift tests pass, 2026-11-22.
- [x] Device player, relay-only website sessions, native transport and clock — Bilibili physical probe ok=true; 2 new backend tests pass.
- [x] Output picker and clear volume/monitor behavior — debug build and physical model probe pass.
- [x] Regression tests and physical Select 4 Go test — 42 Swift + 44 Python passed; Bilibili and local WAV probes keep macOS on external headphones.
- [x] Final packaged relay check and build — signed Release bundle verified; frozen helper read 4096 Bilibili audio bytes in output=device mode and completed stop/shutdown without casting. Final 42 Swift + 44 Python tests passed.

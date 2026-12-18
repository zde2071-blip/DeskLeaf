# DeskLeaf

Read [product](docs/product.md) and [decisions](docs/decisions.md) first. See [development](docs/development.md) for tests, [style](docs/STYLEGUIDE.md) for panels and [deployment](docs/deployment.md) for archives and rollback.

- This is an independent Swift package. Keep Orca support in `Integrations/Orca`. The app must work without a plugin, a running editor or an external service.
- Preserve the manually saved starting layout. Update the latest layout on scene departure. Match windows conservatively, keep unrelated scenes visible on failure and persist recovery identities before minimizing. Never quit another app or close its windows.
- Use synthetic data. For all automated runs set `ORCA_BACKGROUND_LAUNCH=1`. Do not focus windows, request live permissions, read personal browser sessions or move the developer's actual windows in automated checks. The offscreen renderer and isolated command server exist only in debug builds.
- Run `scripts/test.sh --filter <name>` when iterating. Run `scripts/check.sh` for a complete local check. For packaging run `scripts/build.sh` and `scripts/verify-release.sh`. The macOS workflow builds and checks archives without publishing.
- Keep real scene libraries, logs, local paths, authorization fingerprints, signing materials and generated packages out of source control. Never include personal screenshots. Use English and Simplified Chinese for visible app strings.
- Do not install a trusted worker, change live workspace bindings, publish releases or enable distribution credentials without the associated user request. Never disable Gatekeeper or bypass macOS consent.

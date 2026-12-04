# Contributing to lattice

Thanks for taking the time to contribute. This document covers the workflow
and the rules that keep the library reviewable.

## Before you start

- Bugs: open an issue with a minimal reproduction.
- Public API changes: open an issue first. `lib/lattice.dart` exports are
  frozen and pinned by `test/public_api_test.dart`; API changes ship
  separately from behavior fixes.
- Security issues: do not open a public issue. See [SECURITY.md](SECURITY.md).

## Setup

Requires Flutter stable 3.35+ and Dart 3.10+.

```bash
flutter pub get
flutter run -t example/main.dart
```

## Verify your change

```bash
dart format --output=none --set-exit-if-changed lib test example
flutter analyze lib test example
flutter test
```

## Architecture rules

- `lib/src/document/` is pure data and math. It never imports widgets.
- `lib/src/render/` and `lib/src/ui/` read `document` and `canvas`;
  `lib/src/canvas/` orchestrates.
- Intra-package imports use `package:lattice/src/...` (never relative paths,
  never the public barrel from inside `lib/src/`).
- Geometry, hit testing, edge paths, and viewport math stay in Dart.
- The public surface is `lib/lattice.dart` only. Update
  `test/public_api_test.dart` in the same change as any deliberate API
  addition.
- `null == stop` for inactive conditional branches.

See [ARCHITECTURE.md](ARCHITECTURE.md) for the full model.

## Tests

- Add or update tests for every behavior change.
- Layer suites live under `test/canvas/`, `test/document/`, `test/render/`,
  `test/interaction/`, `test/ui/`, and `test/internal/`.
- `test/public_api_test.dart` pins the frozen barrel;
  `test/dependency_closure_test.dart` bans stray implementation
  dependencies.
- Keep tests deterministic: no wall-clock sleeps, no network access.

## Commits and pull requests

- Use conventional commits (`feat:`, `fix:`, `docs:`, `refactor:`, `perf:`,
  `test:`, `chore:`).
- One logical change per pull request. Describe the user-visible behavior and
  the commands you ran.
- Do not commit generated output (`build/`, `.dart_tool/`, coverage) or
  secrets.

## License

By contributing, you agree that your contributions are licensed under the
MIT License in [LICENSE](LICENSE).

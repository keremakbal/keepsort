# 0001 Package layout, language mode, tests, rule priority
Status: accepted (owner approved)

## Decisions
- One Swift Package: `KeepsortCore` library (inventory, plan; later apply, verify, undo) plus a thin `keepsort` CLI target. A SwiftUI app may reuse the core later.
- Swift 6 language mode, macOS 13+. Dependencies: Foundation, CryptoKit; swift-argument-parser in the CLI target only.
- Tests use Swift Testing with synthetic temp folders only.
- Rule priority for top-level entries, first match wins:
  1. Credential-like file by name or content (see README) -> `_secrets`
  2. Exact duplicate (same SHA-256) among top-level files, or same-name destination file with same SHA-256 -> `_duplicates`; keeper: no copy marker, shortest name, sorted path
  3. Top-level `*.app` -> `app`
  4. Other top-level folder moves whole -> `other`, flagged `review`
  5. File by extension -> `dmg pkg zip doc media app`
  6. Everything else -> `other`
- Folders containing credential-like files are flagged in the plan, not split.
- Name clash: suffix ` (1)`, ` (2)`; never overwrite. Same volume only.

## Consequences
- Core stays UI-free and testable; outputs (`manifest.csv`, `plan.csv`) are never written inside the source folder.

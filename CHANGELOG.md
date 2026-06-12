# Changelog

All notable changes to this project are documented in this file.

The format is based on Keep a Changelog, and the project follows Semantic Versioning.

## [Unreleased]

## [2.5.0] - 2026-06-12

### Security
- **Docker**: Scanner image now runs as non-root user (`fortressci`, UID 10001) instead of root.
- **Waiver CLI**: Fixed shell-to-Python code injection in `expire` and `remove` commands — values are now passed as CLI arguments instead of interpolated into inline Python.
- **Waiver CLI**: Fixed regex injection in duplicate/removal checks — switched from `grep` to `grep -F` (fixed-string match).
- **Report generation**: `generate-report.py` and `summarize.py` now distinguish missing files from corrupt JSON, logging warnings for the latter instead of silently returning empty data.

### Added
- **Policy enforcement**: FCI-POL-002 (no root containers) is now enforced in `fortressci-policy-check.sh` — checks all Dockerfiles for a non-root `USER` directive.
- **Scanner error tracking**: `run-all.sh` now tracks which scanners failed and prints a summary instead of silently swallowing errors with `|| true`.
- **Help flags**: Added `--help` / `-h` to `run-all.sh` and `auto-fix.sh`.
- **Doctor remediation hints**: `fortressci-doctor.sh` now prints install instructions when tools are missing (e.g., "install: pip install semgrep").
- **Config documentation**: Added threshold combination examples to `.fortressci.yml` and template.

### Changed
- Added `set -euo pipefail` to `fortressci-init.sh` for safer script execution.
- Updated AI model reference from deprecated `claude-3-5-sonnet-20240620` to `claude-sonnet-4-6`.
- `auto-fix.sh` now uses proper flag parsing (`--dry-run`) instead of positional arguments.

## [2.4.0] - 2026-03-25

### Changed
- Added missing shebangs (`#!/usr/bin/env python3`) to `generate-report.py` and `summarize.py`.
- Fixed deprecated `datetime.utcnow()` call in `generate-compliance-report.py` — now uses `datetime.now(timezone.utc)`.
- Fixed unquoted `$RESULTS_DIR` variable expansions in `run-all.sh` for shellcheck compliance.
- Updated expired example waivers in `.security/waivers.yml` (dates were 2024-12-31, now 2026-12-31).
- Replaced placeholder `[INSERT EMAIL ADDRESS]` in `CODE_OF_CONDUCT.md` with a contact address.
- Consolidated duplicate roadmap files: removed `fortressci-improvement-roadmap.md` (all items complete and documented in `ROADMAP.md`).
- Rewrote `fortressci-roadmap.md` to accurately reflect all delivered phases and remove stale "Upcoming" section that listed already-completed work.
- Updated `CLAUDE.md` and `GEMINI.md` to include all current scripts and reflect v2.4.0 state.

## [2.3.1] - 2026-03-10

### Added
- Added waiver governance enforcement: FCI-POL-005 (no secrets) and FCI-POL-006 (expired waivers) in `fortressci-policy-check.sh`.
- Added waiver status reporting (active/expired/expiring_soon) to `summarize.py` and `summary.json`.
- Added diff-aware scanning: `scripts/changed-files.sh` detects changed files in PRs and categorises them by scan type.
- Added `detect-changes` job to `devsecops.yml` — SAST, SCA, and IaC scans skip on PRs when their file category has no changes.
- Added fixture-driven tests: `tests/python/test_summarize.py` (4 tests), `tests/bash/fortressci-policy-check.bats` (5 tests), `tests/bash/fortressci-waiver.bats` (6 tests).

### Changed
- Fixed `check-thresholds.sh` to subtract active waivers per-severity from finding counts before threshold evaluation.
- Hardened `run-all.sh` with `set -euo pipefail` and quoted all variable expansions.

### Fixed
- Fixed `check-thresholds.sh` waiver condition grouping (precedence bug with `||` vs `&&`).

## [2.2.0] - 2026-02-16

### Added
- Added `scripts/generate-adoption-roadmap.py` to generate prioritized 30/60/90-day DevSecOps plans with maturity and feasibility scoring.
- Added roadmap outputs in scan flow: `results/adoption-roadmap.json` and `results/adoption-roadmap.md`.
- Added MCP tool `get_devsecops_adoption_roadmap` for assistant access to roadmap data.
- Added dedicated Bicep SARIF handling (`bicep.sarif`) in local scan orchestration and reporting pipelines.
- Added Bicep summary regression test: `tests/python/test_summarize_bicep.py`.
- Added roadmap generator tests: `tests/python/test_generate_adoption_roadmap.py`.
- Added an end-to-end Azure DevOps template flow in `templates/azure/azure-pipelines.yml` (build, scan, gate, publish artifacts, roadmap highlights).

### Changed
- Updated GitHub IaC scan scope from `./terraform` to repository root (`.`) to include Bicep and non-Terraform IaC paths.
- Updated setup wizard detection to identify Bicep repositories.
- Updated README and roadmap documentation to reflect roadmap intelligence, Azure integration, and Bicep coverage.

### Fixed
- Updated `.github/workflows/devsecops.yml` run blocks to satisfy actionlint ShellCheck checks (quoted expansions and consolidated audit JSON generation).

## [2.1.6] - 2026-02-13

### Added
- Added `scripts/fortressci-doctor.sh` for health checks across config files, hooks, tools, secrets, and CI setup.
- Added initial script test suites:
  - Python tests in `tests/python/` (cross-repo analyzer)
  - Bash tests in `tests/bash/` (doctor and threshold gating)
- Added `.yamllint.yml` baseline project lint rules for stable YAML linting in CI.

### Changed
- Added doctor guidance to `scripts/fortressci-init.sh` output.
- Included doctor utility in the Docker image as `fortressci-doctor`.
- Updated README and roadmap documentation for doctor workflow and status.
- Added a non-blocking `doctor-check` job in `.github/workflows/devsecops.yml` that uploads `fortressci-doctor.log`.
- Added blocking `quality-lint` and `script-tests` jobs to `.github/workflows/devsecops.yml`.

## [2.1.5] - 2026-02-13

### Fixed
- Fixed a syntax error in `scripts/cross-repo-analyzer.py` that prevented execution.

### Changed
- Rebuilt cross-repo analysis logic with stronger error handling and deterministic output.
- Added optional Snyk correlation (`sca.json`) to identify vulnerable shared dependencies.
- Added ranked `top_shared_risk_hotspots` to prioritize high-impact remediation work.

### Documentation
- Added cross-repo analyzer usage docs in `README.md`.
- Updated `ROADMAP.md` and `fortressci-roadmap.md` to reflect current delivery status.

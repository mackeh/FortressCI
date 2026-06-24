#!/bin/bash
set -euo pipefail

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    cat <<'USAGE'
Usage: run-all.sh [workspace_path]

Runs all FortressCI security scans against the given workspace and writes
results to /results/ (Docker) or the configured results directory.

Scans: TruffleHog (secrets), Semgrep (SAST), Snyk (SCA), Checkov (IaC),
       Trivy (container), Syft (SBOM).

Options:
  workspace_path  Path to the project to scan (default: current directory)
  -h, --help      Show this help message

Environment:
  SNYK_TOKEN      Required for Snyk SCA scanning
  RESULTS_DIR     Override results output directory (default: /results)
USAGE
    exit 0
fi

WORKSPACE="${1:-.}"
RESULTS_DIR="${RESULTS_DIR:-/results}"
mkdir -p "$RESULTS_DIR"

SCAN_ERRORS=()

track_scan() {
    local name="$1" exit_code="$2"
    if [ "$exit_code" -ne 0 ]; then
        SCAN_ERRORS+=("$name (exit $exit_code)")
    fi
}

echo "🏰 FortressCI Local Scan"
echo "========================"

echo "🔐 [1/6] Secret scanning (TruffleHog)..."
trufflehog filesystem "$WORKSPACE" --json > "$RESULTS_DIR/secrets.json" 2>&1 || track_scan "TruffleHog" $?

echo "🔍 [2/6] SAST (Semgrep)..."
semgrep --config auto --sarif -o "$RESULTS_DIR/sast.sarif" "$WORKSPACE" || track_scan "Semgrep" $?

echo "📦 [3/6] SCA (Snyk)..."
# Snyk requires authentication, skip if token not present or handle gracefully
if [ -z "${SNYK_TOKEN:-}" ]; then
    echo "⚠️ SNYK_TOKEN not found. Skipping Snyk scan."
else
    snyk test --json "$WORKSPACE" > "$RESULTS_DIR/sca.json" || track_scan "Snyk" $?
fi

echo "🏗️ [4/6] IaC (Checkov)..."
has_bicep=0
if find "$WORKSPACE" -type f -name "*.bicep" \
    -not -path "*/.terraform/*" \
    -not -path "*/node_modules/*" | grep -q "."; then
    has_bicep=1
fi

if [ "$has_bicep" -eq 1 ]; then
    echo "Detected Bicep files."
    if checkov --help 2>/dev/null | grep -q -- "--skip-framework"; then
        # Exclude Bicep from baseline IaC scan and run a dedicated Bicep pass.
        checkov -d "$WORKSPACE" --skip-framework bicep --output-file-path "$RESULTS_DIR" --output sarif || track_scan "Checkov" $?
        checkov -d "$WORKSPACE" --framework bicep --quiet --compact --output sarif > "$RESULTS_DIR/bicep.sarif" || track_scan "Checkov-Bicep" $?
    else
        echo "⚠️ checkov --skip-framework unavailable; running unified IaC scan."
        checkov -d "$WORKSPACE" --output-file-path "$RESULTS_DIR" --output sarif || track_scan "Checkov" $?
    fi
else
    checkov -d "$WORKSPACE" --output-file-path "$RESULTS_DIR" --output sarif || track_scan "Checkov" $?
fi

echo "🐳 [5/6] Container scan (Trivy)..."
if [ -f "$WORKSPACE/Dockerfile" ]; then
    trivy fs --scanners vuln --format sarif -o "$RESULTS_DIR/container.sarif" "$WORKSPACE"
else
    echo "No Dockerfile found. Skipping container scan."
fi

echo "📦 [6/6] SBOM Generation (Syft)..."
if [ -f "/usr/local/bin/generate-sbom" ]; then
    bash /usr/local/bin/generate-sbom "$WORKSPACE" "$RESULTS_DIR"
else
    # Local run outside of docker context fallback
    if [ -f "scripts/generate-sbom.sh" ]; then
        bash scripts/generate-sbom.sh "$WORKSPACE" "$RESULTS_DIR"
    fi
fi

echo "🛡️ [7/7] OWASP ZAP (Baseline)..."
# ZAP is typically for running apps. We'll skip for static analysis or add a placeholder.
echo "Skipping ZAP for static analysis run."

echo ""
if [ ${#SCAN_ERRORS[@]} -gt 0 ]; then
    echo "⚠️  Scan complete with ${#SCAN_ERRORS[@]} scanner error(s):"
    for err in "${SCAN_ERRORS[@]}"; do
        echo "   - $err"
    done
    echo "Results (partial) in $RESULTS_DIR/"
else
    echo "✅ Scan complete. Results in $RESULTS_DIR/"
fi

# Generate HTML Report
if [ -f "/usr/local/bin/generate-report.py" ]; then
    echo "📊 Generating HTML report..."
    python3 /usr/local/bin/generate-report.py "$RESULTS_DIR" || echo "Failed to generate report"
fi

# Generate unified summary (produces summary.json)
if [ -f "/usr/local/bin/summarize.py" ]; then
    python3 /usr/local/bin/summarize.py "$RESULTS_DIR" || true
else
    echo "Summary script not found."
fi

# Run threshold gating if config exists
if [ -f "$WORKSPACE/.fortressci.yml" ] && [ -f "/usr/local/bin/check-thresholds.sh" ]; then
    echo ""
    echo "🔒 Running threshold checks..."
    bash /usr/local/bin/check-thresholds.sh "$RESULTS_DIR" "$WORKSPACE/.fortressci.yml"
fi

# Run policy check if config exists
if [ -f "$WORKSPACE/.security/policy.yml" ] && [ -f "/usr/local/bin/fortressci-policy-check" ]; then
    echo ""
    echo "🛡️ Running policy checks..."
    bash /usr/local/bin/fortressci-policy-check "$WORKSPACE/.security/policy.yml" "$RESULTS_DIR"
elif [ -f "scripts/fortressci-policy-check.sh" ]; then
    echo ""
    echo "🛡️ Running policy checks (local)..."
    bash scripts/fortressci-policy-check.sh "$WORKSPACE/.security/policy.yml" "$RESULTS_DIR"
fi

# Generate Compliance Report
if [ -f "/usr/local/bin/generate-compliance-report" ]; then
    echo ""
    echo "📋 Generating compliance report..."
    python3 /usr/local/bin/generate-compliance-report "$RESULTS_DIR" "$WORKSPACE/.security/compliance-mappings.yml"
elif [ -f "scripts/generate-compliance-report.py" ]; then
    echo ""
    echo "📋 Generating compliance report (local)..."
    python3 scripts/generate-compliance-report.py "$RESULTS_DIR" "$WORKSPACE/.security/compliance-mappings.yml"
fi

# AI Triage
if [ -f "/usr/local/bin/ai-triage" ]; then
    echo ""
    /usr/local/bin/ai-triage --results-dir "$RESULTS_DIR" --config "$WORKSPACE/.fortressci.yml"
elif [ -f "scripts/ai-triage.py" ]; then
    echo ""
    python3 scripts/ai-triage.py --results-dir "$RESULTS_DIR" --config "$WORKSPACE/.fortressci.yml"
fi

# Generate Badge
if [ -f "/usr/local/bin/generate-badge" ]; then
    echo ""
    /usr/local/bin/generate-badge "$RESULTS_DIR"
elif [ -f "scripts/generate-badge.py" ]; then
    echo ""
    python3 scripts/generate-badge.py "$RESULTS_DIR"
fi

# Build Attack Graph
if [ -f "/usr/local/bin/build-attack-graph" ]; then
    echo ""
    /usr/local/bin/build-attack-graph "$RESULTS_DIR"
elif [ -f "scripts/build-attack-graph.py" ]; then
    echo ""
    python3 scripts/build-attack-graph.py "$RESULTS_DIR"
fi

# Generate DevSecOps Adoption Roadmap
if [ -f "/usr/local/bin/generate-adoption-roadmap" ]; then
    echo ""
    /usr/local/bin/generate-adoption-roadmap --results-dir "$RESULTS_DIR" --workspace "$WORKSPACE" --config "$WORKSPACE/.fortressci.yml"
elif [ -f "scripts/generate-adoption-roadmap.py" ]; then
    echo ""
    python3 scripts/generate-adoption-roadmap.py --results-dir "$RESULTS_DIR" --workspace "$WORKSPACE" --config "$WORKSPACE/.fortressci.yml"
fi

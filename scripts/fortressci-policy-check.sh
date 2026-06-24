#!/bin/bash
# FortressCI Policy-as-Code Checker
# Enforces organisational security rules defined in .security/policy.yml.

set -euo pipefail

POLICY_FILE=${1:-.security/policy.yml}
RESULTS_DIR=${2:-./results}

if [ ! -f "$POLICY_FILE" ]; then
    echo "⚠️  Policy file $POLICY_FILE not found. Skipping policy check."
    exit 0
fi

echo "🛡️  FortressCI Policy Check"
echo "=========================="
echo "Policy: $POLICY_FILE"
echo ""

FAILED=0
TOTAL_POLICIES=0

# Helper to check if a policy is enabled
is_enabled() {
    local policy_id="$1"
    grep -A 5 "id: $policy_id" "$POLICY_FILE" | grep "enabled: true" > /dev/null
}

# --- Helper: locate Dockerfiles in workspace ---
find_dockerfiles() {
    find "${RESULTS_DIR}/.." -maxdepth 3 -name "Dockerfile*" -not -path "*/.git/*" 2>/dev/null || true
}

# 1. Action Pinning (FCI-POL-001)
if is_enabled "FCI-POL-001"; then
    TOTAL_POLICIES=$((TOTAL_POLICIES + 1))
    echo "🔍 [FCI-POL-001] Checking GitHub Actions pinning..."
    if ./scripts/check-pinning.sh --actions --strict > /dev/null 2>&1; then
        echo "   ✅ Pass"
    else
        echo "   ❌ Fail: All GitHub Actions must be SHA-pinned"
        FAILED=1
    fi
fi

# 2. No Root Containers (FCI-POL-002)
if is_enabled "FCI-POL-002"; then
    TOTAL_POLICIES=$((TOTAL_POLICIES + 1))
    echo "🔍 [FCI-POL-002] Checking Dockerfiles for USER directive..."
    root_violations=0
    while IFS= read -r dockerfile; do
        [ -z "$dockerfile" ] && continue
        # A Dockerfile should have a USER directive (not root/0) after the final FROM
        if ! grep -qiE "^USER\s+" "$dockerfile" 2>/dev/null; then
            echo "   ⚠️  No USER directive in $dockerfile — container runs as root"
            root_violations=$((root_violations + 1))
        elif grep -iE "^USER\s+" "$dockerfile" | tail -1 | grep -qiE "^USER\s+(root|0)\s*$"; then
            echo "   ⚠️  Container runs as root in $dockerfile"
            root_violations=$((root_violations + 1))
        fi
    done < <(find_dockerfiles)
    if [ "$root_violations" -eq 0 ]; then
        echo "   ✅ Pass"
    else
        echo "   ❌ Fail: $root_violations Dockerfile(s) run as root"
        FAILED=1
    fi
fi

# 3. Docker Base Pinning (FCI-POL-004)
if is_enabled "FCI-POL-004"; then
    TOTAL_POLICIES=$((TOTAL_POLICIES + 1))
    echo "🔍 [FCI-POL-004] Checking Docker base image pinning..."
    if ./scripts/check-pinning.sh --docker --strict > /dev/null 2>&1; then
        echo "   ✅ Pass"
    else
        echo "   ❌ Fail: Docker base images must be version-pinned with digests"
        FAILED=1
    fi
fi

# 4. No Critical CVEs (FCI-POL-003)
if is_enabled "FCI-POL-003"; then
    TOTAL_POLICIES=$((TOTAL_POLICIES + 1))
    echo "🔍 [FCI-POL-003] Checking for critical CVEs..."
    SUMMARY_FILE="$RESULTS_DIR/summary.json"
    if [ -f "$SUMMARY_FILE" ]; then
        CRITICAL=$(jq '.totals.critical' "$SUMMARY_FILE")
        if [ "$CRITICAL" -eq 0 ]; then
            echo "   ✅ Pass"
        else
            echo "   ❌ Fail: Found $CRITICAL critical vulnerability/ies"
            FAILED=1
        fi
    else
        echo "   ⚠️  Skip: summary.json not found"
    fi
fi

# 5. SBOM Generated (FCI-POL-007 - New)
# (Adding a check for SBOM even if not in policy.yml yet)
if [ -f "$RESULTS_DIR/sbom-source.spdx.json" ]; then
    echo "🔍 [FCI-POL-007] Checking SBOM generation..."
    echo "   ✅ Pass"
fi

# 6. No Secrets Detected (FCI-POL-005)
if is_enabled "FCI-POL-005"; then
    TOTAL_POLICIES=$((TOTAL_POLICIES + 1))
    echo "🔍 [FCI-POL-005] Checking for leaked secrets..."
    SUMMARY_FILE="$RESULTS_DIR/summary.json"
    if [ -f "$SUMMARY_FILE" ]; then
        SECRET_COUNT=$(jq '.tools.trufflehog | (.critical + .high + .medium + .low)' "$SUMMARY_FILE" 2>/dev/null || echo "0")
        if [ "$SECRET_COUNT" -eq 0 ]; then
            echo "   ✅ Pass"
        else
            echo "   ❌ Fail: Found $SECRET_COUNT secret(s) in codebase"
            FAILED=1
        fi
    else
        echo "   ⚠️  Skip: summary.json not found"
    fi
fi

# 7. Security Waivers Must Not Be Expired (FCI-POL-006)
if is_enabled "FCI-POL-006"; then
    TOTAL_POLICIES=$((TOTAL_POLICIES + 1))
    echo "🔍 [FCI-POL-006] Checking for expired waivers..."
    WAIVERS_FILE="${RESULTS_DIR}/../.security/waivers.yml"
    # Fallback: look in workspace root
    if [ ! -f "$WAIVERS_FILE" ]; then
        WAIVERS_FILE=".security/waivers.yml"
    fi
    if [ -f "$WAIVERS_FILE" ]; then
        TODAY_STAMP=$(date +%Y-%m-%d)
        EXPIRED_COUNT=0
        while IFS= read -r line; do
            expires=$(echo "$line" | grep -oP 'expires_on:\s*"\K[^"]+' || true)
            if [ -n "$expires" ] && [ "$expires" \< "$TODAY_STAMP" ]; then
                EXPIRED_COUNT=$((EXPIRED_COUNT + 1))
            fi
        done < <(grep "expires_on:" "$WAIVERS_FILE" 2>/dev/null)
        if [ "$EXPIRED_COUNT" -eq 0 ]; then
            echo "   ✅ Pass"
        else
            echo "   ❌ Fail: $EXPIRED_COUNT expired waiver(s) — run 'fortressci-waiver.sh expire' to clean up"
            FAILED=1
        fi
    else
        echo "   ⚠️  Skip: waivers.yml not found"
    fi
fi

echo ""
if [ "$FAILED" -eq 1 ]; then
    echo "❌ Policy check FAILED"
    exit 1
else
    echo "✅ Policy check PASSED ($TOTAL_POLICIES policies checked)"
    exit 0
fi


#!/bin/bash

# Automated Health Checker
# Dockerized Nginx Website Project

PASS=0
FAIL=0

echo "========================================"
echo "       AUTOMATED HEALTH CHECK"
echo "========================================"

check_pass() {
    echo "[PASS] $1"
    ((PASS++))
}

check_fail() {
    echo "[FAIL] $1"
    ((FAIL++))
}

echo ""
echo "1. CHECKING DOCKER CONTAINERS"

for container in nginx-website prometheus grafana node-exporter blackbox-exporter; do
    if docker inspect "$container" >/dev/null 2>&1; then
        status=$(docker inspect -f '{{.State.Status}}' "$container")
        if [ "$status" = "running" ]; then
            check_pass "$container is running"
        else
            check_fail "$container is $status"
        fi
    else
        check_fail "$container does not exist"
    fi
done

echo ""
echo "2. CHECKING WEBSITE"

if curl -fsS -o /dev/null http://localhost:8082; then
    check_pass "Website responds successfully"
else
    check_fail "Website is unavailable"
fi

echo ""
echo "3. CHECKING PROMETHEUS"

if curl -fsS http://localhost:9090/-/healthy >/dev/null; then
    check_pass "Prometheus is healthy"
else
    check_fail "Prometheus is unavailable"
fi

echo ""
echo "4. CHECKING GRAFANA"

if curl -fsS http://localhost:3000/api/health >/dev/null; then
    check_pass "Grafana is healthy"
else
    check_fail "Grafana is unavailable"
fi

echo ""
echo "5. CHECKING PROMETHEUS TARGETS"

targets=$(curl -fsS http://localhost:9090/api/v1/targets)

if [ $? -eq 0 ] && python3 -c '
import json, sys
data = json.load(sys.stdin)
required = {"prometheus", "node", "website"}
targets = data["data"]["activeTargets"]
found = {t["labels"].get("job"): t["health"] for t in targets}
missing = required - found.keys()
down = [job for job in required if found.get(job) != "up"]
if missing or down:
    print("Missing:", sorted(missing), "Not UP:", sorted(down))
    sys.exit(1)
' <<< "$targets"; then
    check_pass "Required Prometheus targets are UP"
else
    check_fail "One or more Prometheus targets are missing or DOWN"
fi

echo ""
echo "6. CHECKING BLACKBOX WEBSITE PROBE"

probe=$(curl -fsSG http://localhost:9090/api/v1/query \
    --data-urlencode 'query=probe_success{job="website"}')

if [ $? -eq 0 ] && python3 -c '
import json, sys
data = json.load(sys.stdin)
results = data.get("data", {}).get("result", [])
if not results or not any(float(r["value"][1]) == 1 for r in results):
    sys.exit(1)
' <<< "$probe"; then
    check_pass "Blackbox confirms website is reachable"
else
    check_fail "Blackbox website probe failed"
fi

echo ""
echo "7. CHECKING NODE EXPORTER METRICS"

if curl -fsS http://localhost:9100/metrics | grep -q '^node_cpu_seconds_total'; then
    check_pass "CPU metrics are available"
else
    check_fail "CPU metrics are unavailable"
fi

if curl -fsS http://localhost:9100/metrics | grep -q '^node_memory_MemTotal_bytes'; then
    check_pass "Memory metrics are available"
else
    check_fail "Memory metrics are unavailable"
fi

if curl -fsS http://localhost:9100/metrics | grep -q 'node_filesystem_size_bytes.*mountpoint="/"'; then
    check_pass "Root disk metrics are available"
else
    check_fail "Root disk metrics are unavailable"
fi

echo ""
echo "========================================"
echo "             FINAL REPORT"
echo "========================================"
echo "PASSED: $PASS"
echo "FAILED: $FAIL"

if [ "$FAIL" -eq 0 ]; then
    echo "RESULT: ALL CHECKS PASSED"
    exit 0
else
    echo "RESULT: SOME CHECKS FAILED"
    exit 1
fi

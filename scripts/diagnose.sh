#!/bin/bash
echo "=== DATO"; date
echo "=== OS"; . /etc/os-release; echo "$PRETTY_NAME"; uname -r
echo "=== MINNE OG SWAP"; free -h
echo "=== DISK"; df -h /; docker system df
echo "=== CONTAINERE"; docker ps -a --format "table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}"
echo "=== RESSURSBRUK"; docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}"
echo "=== LYTTENDE PORTER"; ss -tln
echo "=== NETTSIDEN"; curl -sI -m 5 http://localhost:8082 | head -5
echo "=== NGINX-KONFIG"; docker exec nginx-website nginx -t 2>&1
echo "=== NGINX-LOGG"; docker logs --tail 15 nginx-website 2>&1
echo "=== PROMETHEUS-MAL"; curl -s -m 5 http://localhost:9090/api/v1/targets | grep -o '"health":"[a-z]*"' | sort | uniq -c
echo "=== FEIL I GRAFANA OG PROMETHEUS"; docker logs --tail 200 grafana 2>&1 | grep -i -E "error|fail" | tail -10; docker logs --tail 200 prometheus 2>&1 | grep -i -E "error|fail" | tail -10
echo "=== GIT"; cd ~/web-projects/docker-web-cicd && git status -sb && git log --oneline -3
echo "=== SYSTEMFEIL"; journalctl -p err -n 10 --no-pager 2>&1
echo "=== OPPDATERINGER"; apt list --upgradable 2>/dev/null | wc -l

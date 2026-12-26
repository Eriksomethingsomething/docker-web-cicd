#!/bin/bash
set -uo pipefail
cd /home/ubuntu/web-projects/docker-web-cicd || exit 1
URL="http://127.0.0.1:8082/"
export IMAGE_NAME=nginx-website
check() { for i in $(seq 1 30); do curl -fsS "$URL" >/dev/null && return 0; sleep 2; done; return 1; }

git pull --ff-only || exit 1
REGISTRY_IMAGE=ghcr.io/eriksomethingsomething/docker-web-cicd/nginx-website
SHA=$(git rev-parse HEAD) || exit 1
docker pull "$REGISTRY_IMAGE:$SHA" || exit 1
docker tag "$REGISTRY_IMAGE:$SHA" nginx-website:local || exit 1

if IMAGE_TAG=local docker compose -p docker-web-cicd up -d --force-recreate && check; then
  # Bare en versjon som har bestått sjekken, blir reserve
  docker tag nginx-website:local nginx-website:previous
  echo "Deploy OK"; exit 0
fi

echo "Deploy failed, rolling back"
if docker image inspect nginx-website:previous >/dev/null 2>&1; then
  IMAGE_TAG=previous docker compose -p docker-web-cicd up -d --force-recreate && check && echo "Rolled back"
fi
exit 1
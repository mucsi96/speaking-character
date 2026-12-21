#!/bin/bash
set -e

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
POD_NAME="speaking-character-test"
HEALTH_URL="http://localhost:8080/health"
CLIENT_URL="http://localhost:8000/"
MAX_WAIT=120

if [ "${SKIP_BUILD:-}" = "1" ]; then
  echo "Skipping image build (SKIP_BUILD=1)..."
else
  echo "Building server image..."
  podman build -t localhost/speaking-character:test "$PROJECT_DIR"
  echo "Building client image..."
  podman build -t localhost/speaking-character-client:test -f "$PROJECT_DIR/client/Dockerfile" "$PROJECT_DIR"
fi

echo "Cleaning up existing pod..."
podman kube down "$PROJECT_DIR/test/test-pod.yaml" 2>/dev/null || true

echo "Starting pod..."
podman kube play "$PROJECT_DIR/test/test-pod.yaml"

echo "Waiting for the server and the client to become healthy..."
ELAPSED=0
while true; do
  if [ "$ELAPSED" -ge "$MAX_WAIT" ]; then
    echo "Timeout waiting for $POD_NAME to become healthy"
    podman logs "$POD_NAME-speaking-character" 2>&1 | tail -30 || true
    podman logs "$POD_NAME-speaking-character-client" 2>&1 | tail -30 || true
    exit 1
  fi
  if curl -fsS "$HEALTH_URL" >/dev/null 2>&1 && curl -fsS "$CLIENT_URL" >/dev/null 2>&1; then
    echo "Server and client are healthy!"
    break
  fi
  sleep 2
  ELAPSED=$((ELAPSED + 2))
done

# The server is API-only now: the UI must not be served from it.
if curl -fsS "http://localhost:8080/" >/dev/null 2>&1; then
  echo "The server still serves / - it should only serve /api"
  exit 1
fi
curl -fsS "http://localhost:8080/api/state" >/dev/null
curl -fsS "$CLIENT_URL" | grep -q '<div id="root">'
curl -fsS -o /dev/null "http://localhost:8000/models/coco.glb"

echo "Server is ready at $HEALTH_URL, client at $CLIENT_URL"

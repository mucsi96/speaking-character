#!/bin/bash

set -e  # Exit immediately if a command exits with a non-zero status

: "${AZURE_KEYVAULT_NAME:?Environment variable AZURE_KEYVAULT_NAME is required}"
: "${DOCKERHUB_USERNAME:?Environment variable DOCKERHUB_USERNAME is required}"

# The API server (node-app chart) keeps the existing release name so its
# PersistentVolumeClaim stays bound. The UI is a separate release (client-app).
RELEASE_NAME=party
CLIENT_RELEASE_NAME=party-client

# Create a temporary file in /dev/shm (RAM) to avoid writing to disk
KUBECONFIG=$(mktemp /dev/shm/kubeconfig.XXXXXX)
export KUBECONFIG

# Ensure the temporary file is deleted when the script exits
trap 'rm -f "$KUBECONFIG"' EXIT

"$(dirname "$0")/pull_kubeconfig.sh"

# Pull deployment configuration and secrets from the Azure Key Vault.
HOSTNAME=$(az keyvault secret show --vault-name "$AZURE_KEYVAULT_NAME" --name hostname --query value -o tsv)
API_CLIENT_ID=$(az keyvault secret show --vault-name "$AZURE_KEYVAULT_NAME" --name api-client-id --query value -o tsv)
ELEVENLABS_API_KEY=$(az keyvault secret show --vault-name "$AZURE_KEYVAULT_NAME" --name eleven-labs-api-key --query value -o tsv)

# Latest published server image tag (skip the floating "latest" tag). The
# pipeline pushes the client image with the same version tag.
latestTag=$(curl -s "https://registry.hub.docker.com/v2/repositories/$DOCKERHUB_USERNAME/speaking-character/tags" | jq -r '.results | map(select(.name != "latest")) | sort_by(.last_updated) | reverse | .[0].name')
SERVER_IMAGE=$DOCKERHUB_USERNAME/speaking-character:$latestTag
CLIENT_IMAGE=$DOCKERHUB_USERNAME/speaking-character-client:$latestTag

if ! curl -fsS -o /dev/null "https://registry.hub.docker.com/v2/repositories/$DOCKERHUB_USERNAME/speaking-character-client/tags/$latestTag"; then
    echo "Client image $CLIENT_IMAGE not found on Docker Hub" >&2
    exit 1
fi

echo "Updating Helm repositories..."
# The mucsi96 charts no longer bundle Prometheus exporter sidecars or
# ServiceMonitors (client-app >= 22.0.0, spring-app >= 30.0.0, node-app >= 20.0.0).
# This deploy rolls out the updated charts and drops those containers.
helm repo add mucsi96 https://mucsi96.github.io/k8s-helm-charts --force-update

# Pinned chart versions. Look them up in
# https://mucsi96.github.io/k8s-helm-charts/index.yaml and bump deliberately:
# major versions can change routing (node-app 28.0.0 removed `basePath`).
nodeAppChartVersion=28.0.0
clientAppChartVersion=30.0.0

helm show chart mucsi96/node-app --version "$nodeAppChartVersion" >/dev/null
helm show chart mucsi96/client-app --version "$clientAppChartVersion" >/dev/null

# The client goes first. Its route sends page loads (/, /admin, /script, ...)
# to the static UI as /index.html and serves the assets. The node-app route
# matches only `PathPrefix /api` and forwards it unchanged, so /api (including
# the SSE stream GET /api/events) keeps reaching the server.
echo "Deploying client $CLIENT_IMAGE using client-app chart $clientAppChartVersion"

helm upgrade $CLIENT_RELEASE_NAME mucsi96/client-app \
    --install \
    --version $clientAppChartVersion \
    --set image=$CLIENT_IMAGE \
    --set host=$HOSTNAME \
    --set appPort=8000 \
    --wait

echo "Deploying server $SERVER_IMAGE using node-app chart $nodeAppChartVersion"

helm upgrade $RELEASE_NAME mucsi96/node-app \
    --install \
    --version $nodeAppChartVersion \
    --set image=$SERVER_IMAGE \
    --set host=$HOSTNAME \
    --set appPort=8080 \
    --set clientId=$API_CLIENT_ID \
    --set serviceAccountName=party-workload-identity \
    --set env.PORT=8080 \
    --set env.CACHE_DIR=/app/cache \
    --set persistentVolumeClaims[0].name=party-pvc \
    --set persistentVolumeClaims[0].accessMode=ReadWriteOnce \
    --set persistentVolumeClaims[0].volumeName=party-app \
    --set persistentVolumeClaims[0].mountPath=/app/cache \
    --set persistentVolumeClaims[0].storageClassName="" \
    --set persistentVolumeClaims[0].storage=1Gi \
    --set env.ELEVENLABS_MODEL_ID=eleven_v3 \
    --set env.ELEVENLABS_API_KEY=$ELEVENLABS_API_KEY \
    --set env.ELEVENLABS_VOICE_ID=w3wNNJF8d1omt8wc0Bxg \
    --set resources.requests.memory=128Mi \
    --set resources.requests.cpu=50m \
    --set resources.limits.memory=256Mi \
    --set resources.limits.cpu=500m \
    --wait

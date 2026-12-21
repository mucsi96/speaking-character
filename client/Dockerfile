# Static UI image for the mucsi96/client-app Helm chart.
# Build from the repository root (npm workspaces share one lockfile):
#   docker build -f client/Dockerfile -t speaking-character-client .

# ---- Build stage ----
FROM node:22-slim AS build
WORKDIR /app

COPY package.json package-lock.json* ./
COPY client/package.json ./client/
COPY server/package.json ./server/
RUN npm install

COPY . .
RUN npm run build -w client

# ---- Runtime stage ----
# Unprivileged nginx: runs as a non-root user, listens on 8000 (the chart's
# default appPort).
FROM nginxinc/nginx-unprivileged:1.29-alpine AS runtime

COPY client/nginx/default.conf /etc/nginx/conf.d/default.conf
COPY --from=build /app/client/dist /usr/share/nginx/html

EXPOSE 8000

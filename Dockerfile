# API server image (mucsi96/node-app chart). The UI is a separate static image,
# see client/Dockerfile.

# ---- Build stage ----
FROM node:22-slim AS build
WORKDIR /app

# Install all workspace dependencies (root + client + server).
COPY package.json package-lock.json* ./
COPY client/package.json ./client/
COPY server/package.json ./server/
RUN npm install

# Build the server.
COPY . .
RUN npm run build -w server

# Prune to production dependencies for the runtime image.
RUN npm prune --omit=dev

# ---- Runtime stage ----
FROM node:22-slim AS runtime
WORKDIR /app
ENV NODE_ENV=production
ENV PORT=8080
ENV CACHE_DIR=/app/cache
ENV STATE_FILE=/app/data/state.json

# Server runtime + build output.
COPY --from=build /app/node_modules ./node_modules
COPY --from=build /app/package.json ./package.json
COPY --from=build /app/server/package.json ./server/package.json
COPY --from=build /app/server/dist ./server/dist
# Markdown show content: the server builds the default script from it at boot.
COPY --from=build /app/client/src/script/content ./client/src/script/content

RUN mkdir -p /app/cache /app/data
EXPOSE 8080

CMD ["node", "server/dist/index.js"]

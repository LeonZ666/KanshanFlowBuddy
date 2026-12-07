FROM node:24-bookworm-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY --chown=node:node package.json hackathon.config.json server.mjs ./
COPY --chown=node:node lib/ ./lib/
COPY --chown=node:node public/ ./public/

ENV NODE_ENV=production PORT=4173
USER node
EXPOSE 4173
HEALTHCHECK --interval=30s --timeout=4s --start-period=5s \
    CMD curl --fail --silent --max-time 3 "http://127.0.0.1:${PORT}/api/health" || exit 1
CMD ["node", "server.mjs"]

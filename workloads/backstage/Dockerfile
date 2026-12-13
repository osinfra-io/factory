FROM node:26-trixie-slim AS build

RUN apt-get update && \
    apt-get install -y --no-install-recommends build-essential python3 pkg-config libsqlite3-dev libsecret-1-dev && \
    rm -rf /var/lib/apt/lists/* && \
    mkdir -p /app /home/node/.yarn/berry && chown -R node:node /app /home/node/.yarn

WORKDIR /app
COPY --chown=node:node . .
USER node
RUN --mount=type=cache,target=/home/node/.yarn/berry/cache,uid=1000,gid=1000 \
    node .yarn/releases/yarn-4.13.0.cjs install --immutable && \
    node .yarn/releases/yarn-4.13.0.cjs tsc && \
    node .yarn/releases/yarn-4.13.0.cjs build:backend && \
    node .yarn/releases/yarn-4.13.0.cjs workspaces focus --all --production && \
    tar -xzf packages/backend/dist/bundle.tar.gz

FROM node:26-trixie-slim

RUN apt-get update && \
    apt-get install -y --no-install-recommends libsqlite3-0 libsecret-1-0 && \
    rm -rf /var/lib/apt/lists/*

ENV NODE_ENV=production
WORKDIR /app
COPY --from=build --chown=node:node /app /app
USER node
EXPOSE 7007
CMD ["node", "packages/backend", "--config", "app-config.yaml", "--config", "app-config.production.yaml"]

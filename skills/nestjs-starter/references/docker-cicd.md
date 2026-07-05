# Docker & CI/CD

## .dockerignore (MUST create — security risk without it)

```
node_modules/
dist/
.env
.env.*
*.env
Dockerfile
Dockerfile.*
docker-compose*.yml
.git/
.gitignore
README.md
*.md
.vscode/
.idea/
.DS_Store
coverage/
**/*.test.ts
**/*.spec.ts
**/*.e2e-spec.ts
logs/
*.log
npm-debug.log*
.github/
src/prisma/migrations/
```

## Dockerfile (multi-stage)

```dockerfile
# ── Stage 1: base ────────────────────────────────────────────────────────
# Shared base image and working directory for all stages.
FROM node:24-alpine AS base
WORKDIR /projects/<project-name>

# ── Stage 2: builder ─────────────────────────────────────────────────────
# Install ALL deps (including dev), generate Prisma client, compile TypeScript.
FROM base AS builder
# Copy manifests first for Docker layer caching
COPY package*.json ./
# Copy Prisma config + schema (needed for prisma generate)
COPY prisma.config.ts ./
COPY src/prisma ./src/prisma/
# Install all dependencies (including devDeps for build tooling)
RUN npm ci
# Generate the typed Prisma client from schema
RUN npx prisma generate
# Copy the rest of the source code
COPY . .
# Transpile TypeScript → JavaScript into ./dist
RUN npm run build

# ── Stage 3: final ───────────────────────────────────────────────────────
# Production runtime image — no source code, no devDeps, no build tools.
FROM base AS backend-final
# Copy manifests for prod-only install
COPY package*.json ./
# Copy Prisma config + schema for runtime prisma generate
COPY prisma.config.ts ./
COPY src/prisma ./src/prisma/
# Fresh install with prod deps only — no devDeps in the final image
RUN npm ci --omit=dev && npm cache clean --force
# Generate Prisma client fresh (ensures correct platform binaries)
RUN npx prisma generate
# Copy compiled JS from builder stage
COPY --from=builder /projects/<project-name>/dist ./dist

# API port — overridden to nothing for the worker
EXPOSE 3000
# ENTRYPOINT is node; compose overrides CMD for the worker
ENTRYPOINT ["node"]
CMD ["dist/main.js"]
```

## compose.local.yml (with healthcheck)

```yaml
services:
  postgres:
    image: postgres:16-alpine
    container_name: <project-name>-postgres
    restart: unless-stopped
    environment:
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: postgres
      POSTGRES_DB: <project_name>_dev
    ports:
      - "5432:5432"
    volumes:
      - postgres-data:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U postgres -d <project_name>_dev"]
      interval: 10s
      timeout: 5s
      retries: 5
      start_period: 10s

volumes:
  postgres-data:
    name: <project-name>-postgres-data
```

## compose.yml (production — with awslogs + Alloy)

```yaml
services:
  <project-name>-api:
    image: ${ECR_REGISTRY}/<project-name>:latest
    stop_grace_period: 30s
    stop_signal: SIGTERM
    ports:
      - "3000:3000"
    env_file: .env
    restart: unless-stopped
    volumes:
      - ./src/config/firebase/firebase-service-key.json:/projects/<project-name>/src/config/firebase/firebase-service-key.json
    deploy:
      resources:
        limits: { cpus: "1", memory: 768M }
        reservations: { cpus: "0.25", memory: 384M }
    logging:
      driver: awslogs
      options:
        awslogs-region: eu-west-2
        awslogs-group: /<project-name>/api
        awslogs-stream: api-ec2-${EC2_NAME}

  <project-name>-worker:
    image: ${ECR_REGISTRY}/<project-name>:latest
    stop_grace_period: 30s
    stop_signal: SIGTERM
    env_file: .env
    command: ["dist/worker.js"]
    restart: unless-stopped
    volumes:
      - ./src/config/firebase/firebase-service-key.json:/projects/<project-name>/src/config/firebase/firebase-service-key.json
    deploy:
      resources:
        limits: { cpus: "0.5", memory: 384M }
        reservations: { cpus: "0.1", memory: 192M }
    logging:
      driver: awslogs
      options:
        awslogs-region: eu-west-2
        awslogs-group: /<project-name>/worker
        awslogs-stream: worker-ec2-${EC2_NAME}

  grafana-alloy:
    image: grafana/alloy:latest
    restart: unless-stopped
    volumes:
      - ./config.alloy:/etc/alloy/config.alloy
      - /var/run/docker.sock:/var/run/docker.sock:ro
    ports:
      - "12345:12345"
      - "4318:4318"
    env_file: .env
    command: run --server.http.listen-addr=0.0.0.0:12345 /etc/alloy/config.alloy
```

## GitHub Actions — ci.yml

```yaml
name: CI
on:
  pull_request:
    branches: [main]
  push:
    branches: [main]

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 24
          cache: npm
      - run: npm ci
      - run: npm audit --audit-level=high
      - run: npx prisma validate
      - run: npx prisma generate
      - run: npm run lint
      - run: npm run build
```

## GitHub Actions — deploy.yml

Generate only if user selected CI/CD. After generating, list these secrets:

| Secret | What to put |
|---|---|
| `EC2_HOST` | Public IP of EC2 |
| `EC2_USERNAME` | SSH username (ec2-user) |
| `EC2_SSH_KEY` | Full private SSH key |
| `EC2_PROJECT_PATH` | Project folder on EC2 |
| `AWS_ACCESS_KEY_ID` | IAM access key |
| `AWS_SECRET_ACCESS_KEY` | IAM secret key |
| `AWS_REGION` | AWS region |
| `ECR_REGISTRY` | ECR registry URL |
| `ECR_REPOSITORY` | ECR repository name |

## Rules

- No source code on EC2 — only Docker images from ECR
- No git pull or npm install on EC2
- No docker build on EC2 — only docker pull
- ECR_REGISTRY must exist in .env on EC2
- compose.yml is SCP'd to EC2 on every deploy
- Health check must return 200 within 20 seconds
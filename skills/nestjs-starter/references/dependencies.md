# Dependencies — AlgoAce NestJS Stack

## Production Dependencies

```bash
npm install \
  @nestjs/common @nestjs/core @nestjs/platform-express \
  @nestjs/config @nestjs/schedule @nestjs/throttler \
  @prisma/client @prisma/adapter-pg pg \
  zod \
  @ssut/nestjs-sqs \
  firebase-admin \
  aws-jwt-verify \
  @aws-sdk/client-cognito-identity-provider \
  @aws-sdk/client-s3 @aws-sdk/s3-request-presigner \
  @aws-sdk/client-sqs \
  helmet compression \
  pino pino-pretty \
  luxon \
  reflect-metadata rxjs \
  @willsoto/nestjs-prometheus prom-client \
  @opentelemetry/sdk-node \
  @opentelemetry/auto-instrumentations-node \
  @opentelemetry/exporter-trace-otlp-http \
  @opentelemetry/exporter-metrics-otlp-http \
  @opentelemetry/resources \
  @opentelemetry/semantic-conventions
```

## Dev Dependencies

```bash
npm install -D \
  @nestjs/cli @nestjs/schematics @nestjs/testing \
  prisma \
  @swc/cli @swc/core \
  typescript @types/node @types/express @types/luxon @types/compression \
  eslint @eslint/js @typescript-eslint/eslint-plugin @typescript-eslint/parser \
  typescript-eslint \
  prettier eslint-config-prettier eslint-plugin-prettier \
  ts-node tsconfig-paths \
  dotenv-cli \
  globals
```

Note: `dotenv-cli` is required — npm scripts use `dotenv -e .env.local --` prefix.
Note: Do NOT install `uuid` — use `crypto.randomUUID()` from Node.js built-in.

## Package.json Scripts

```json
{
  "scripts": {
    "build": "nest build",
    "start": "nest start",
    "start:dev": "nest start --watch",
    "start:local": "dotenv -e .env.local -- nest start --watch",
    "start:worker": "dotenv -e .env.local -- nest start --entryFile worker --watch",
    "lint": "eslint \"{src,apps,libs,test}/**/*.ts\" --fix",
    "format": "prettier --write \"src/**/*.ts\"",
    "db:local:up": "docker-compose -f compose.local.yml up -d",
    "db:local:down": "docker-compose -f compose.local.yml down",
    "db:local:reset": "docker-compose -f compose.local.yml down -v && docker-compose -f compose.local.yml up -d",
    "migrate:local": "dotenv -e .env.local -- npx prisma migrate deploy",
    "migrate:local:dev": "dotenv -e .env.local -- npx prisma migrate dev",
    "seed": "dotenv -e .env.local -- npx prisma db seed",
    "prisma:generate": "npx prisma generate",
    "prisma:studio": "dotenv -e .env.local -- npx prisma studio"
  }
}
```
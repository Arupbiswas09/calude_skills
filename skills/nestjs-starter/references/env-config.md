# Environment Configuration

## Env Validation — `src/config/env.validation.ts`

```ts
import { z } from "zod";

const envSchema = z.object({
  NODE_ENV: z.enum(["local", "development", "production"]).default("local"),
  PORT: z.coerce.number().default(3000),
  API_BYPASS_KEY: z.string().optional(),
  DATABASE_URL: z.string().url(),
  AWS_REGION: z.string(),
  COGNITO_USER_POOL_ID: z.string(),
  COGNITO_CLIENT_ID: z.string(),
  S3_BUCKET_NAME: z.string(),
  SQS_NOTIFICATION_QUEUE_URL: z.string().url(),
  IS_CRON_LEADER: z.string().optional(),

  // Firebase — path is hardcoded convention, not configurable.
  // Key file: ${process.cwd()}/src/config/firebase/firebase-service-key.json
  // Volume-mounted in Docker, manually placed in local dev.

  // OpenTelemetry — instrumentation.ts reads these directly
  OTEL_ENABLED: z.string().optional(),
  OTEL_SERVICE_NAME: z.string().optional(),
  OTEL_EXPORTER_ALLOY_TRACES_ENDPOINT: z.string().url().optional(),
  OTEL_EXPORTER_ALLOY_METRICS_ENDPOINT: z.string().url().optional(),

  // Grafana Cloud — config.alloy reads these
  GRAFANA_PROMETHEUS_URL: z.string().url().optional(),
  GRAFANA_PROMETHEUS_USER: z.string().optional(),
  GRAFANA_TEMPO_USER: z.string().optional(),
  GRAFANA_API_KEY: z.string().optional(),

  // Loki — config.alloy reads these for container log forwarding
  GRAFANA_LOKI_URL: z.string().url().optional(),
  GRAFANA_LOKI_USER: z.string().optional(),

  // EC2 instance name — used as label on metrics/logs
  EC2_NAME: z.string().optional(),

  LOG_LEVEL: z.enum(["debug", "info", "warn", "error"]).default("info"),
});

export function validateEnv(config: Record<string, unknown>) {
  const result = envSchema.safeParse(config);
  if (!result.success) {
    const errors = result.error.issues
      .map((i) => `  ${i.path.join(".")}: ${i.message}`)
      .join("\n");
    throw new Error(`Environment validation failed:\n${errors}`);
  }
  return result.data;
}
```

## .env.example (template — committed to Git)

```bash
# === APP ===
NODE_ENV=local
PORT=3000
API_BYPASS_KEY=

# === DATABASE ===
DATABASE_URL=postgresql://postgres:postgres@localhost:5432/<project_name>_dev

# === AWS ===
AWS_REGION=eu-west-2

# === COGNITO ===
COGNITO_USER_POOL_ID=
COGNITO_CLIENT_ID=

# === S3 ===
S3_BUCKET_NAME=

# === SQS ===
SQS_NOTIFICATION_QUEUE_URL=

# === CRON ===
IS_CRON_LEADER=true

# === OBSERVABILITY ===
OTEL_ENABLED=false
OTEL_SERVICE_NAME=<project-name>-api
LOG_LEVEL=info

# === ECR (production only) ===
# ECR_REGISTRY=
# EC2_NAME=
```

## .env.local (auto-generated — gitignored, pre-filled for local dev)

ALWAYS generate this file with working local defaults:

```bash
# === APP ===
NODE_ENV=local
PORT=3000
API_BYPASS_KEY=local-dev-bypass-key

# === DATABASE (points to Docker PostgreSQL from compose.local.yml) ===
DATABASE_URL=postgresql://postgres:postgres@localhost:5432/<project_name>_dev

# === AWS ===
AWS_REGION=eu-west-2

# === COGNITO (fill with your dev pool) ===
COGNITO_USER_POOL_ID=FILL_ME
COGNITO_CLIENT_ID=FILL_ME

# === S3 ===
S3_BUCKET_NAME=FILL_ME

# === SQS ===
SQS_NOTIFICATION_QUEUE_URL=FILL_ME

# === CRON ===
IS_CRON_LEADER=true

# === OBSERVABILITY (disabled locally) ===
OTEL_ENABLED=false
LOG_LEVEL=debug
```

Add `.env.local` to `.gitignore`.
# Folder Structure

```
<project-name>/
├── .github/
│   └── workflows/
│       ├── ci.yml
│       └── deploy.yml
│
├── src/
│   ├── instrumentation.ts                      # OTEL — FIRST import in main.ts/worker.ts
│   ├── main.ts                                 # API entry
│   ├── worker.ts                               # Worker entry (no HTTP)
│   ├── app.module.ts                           # API root module
│   ├── worker.module.ts                        # Worker root module
│   ├── app.controller.ts                       # Health + dev endpoints
│   ├── app.service.ts
│   │
│   ├── config/
│   │   ├── env.validation.ts                   # Zod schema for .env
│   │   ├── index.ts                            # Metadata keys + SQS_QUEUES
│   │   └── firebase/                           # firebase-service-key.json (NOT in repo)
│   │
│   ├── localStorage/
│   │   └── request-storage.ts                  # AsyncLocalStorage for requestId/userId/ip
│   │
│   ├── guards/
│   │   ├── auth.guard.ts                       # JWT auth + writes userId to ALS
│   │   ├── env.guard.ts                        # @Environment — returns 404 outside allowed env
│   │   ├── roles.guard.ts                      # @Roles + @SuperAdmin
│   │   └── throttler.guard.ts                  # Proxy-aware rate limiter
│   │
│   ├── middleware/
│   │   └── preRequest.middleware.ts             # requestId + ALS run()
│   │
│   ├── interceptors/
│   │   ├── logging.interceptors.ts             # Request log + slow API warnings
│   │   └── metrics.interceptors.ts             # Prometheus counters
│   │
│   ├── exceptions/
│   │   ├── error-codes.ts                      # All error codes
│   │   ├── error-registries.ts                 # Code → httpStatus + message
│   │   └── error-exception.filter.ts           # Global filter
│   │
│   ├── pipes/
│   │   └── zodValidationPipe.ts                # Zod → BadRequestException
│   │
│   ├── decorators/
│   │   └── index.decorator.ts                  # @Public, @Roles, @Environment, @SuperAdmin, @User
│   │
│   ├── logger/
│   │   └── index.logger.ts                     # Pino + ALS context
│   │
│   ├── prisma/
│   │   ├── prisma.module.ts                    # @Global
│   │   ├── prisma.service.ts                   # PrismaClient + pg adapter
│   │   ├── schema.prisma
│   │   ├── seed.ts                             # Comprehensive seed data
│   │   ├── migrations/
│   │   └── generated/prisma/                   # Never hand-edit
│   │
│   ├── services/
│   │   ├── sqs/
│   │   │   ├── notificationProducer.service.ts # API side
│   │   │   ├── notificationConsumer.service.ts # Worker side (OnModuleInit + error handlers)
│   │   │   ├── queueService.module.ts          # Producer module
│   │   │   └── queueConsumer.module.ts         # Consumer module
│   │   └── prometheus/
│   │       └── prometheus.controller.ts        # @Public /metrics
│   │
│   ├── modules/                                # One folder per domain module
│   │
│   ├── types/
│   │   ├── index.ts                            # SqsNotificationPayload, AppEnv
│   │   └── express.d.ts                        # request.requestId + request.currentUser
│   │
│   └── utils/
│       ├── utils.module.ts                     # @Global
│       └── utils.service.ts                    # Cognito verify, date helpers
│
├── config.alloy                                # Grafana Alloy (MUST exist — compose.yml mounts it)
├── Dockerfile
├── compose.yml                                 # Production (api + worker + alloy, awslogs)
├── compose.local.yml                           # Local dev (PostgreSQL + healthcheck)
├── .dockerignore                               # MUST exist — security
├── prisma.config.ts                            # Prisma v7 config
├── .env.example
├── .env.local                                  # Gitignored, pre-filled local defaults
├── .prettierrc
├── tsconfig.json
├── tsconfig.build.json
├── eslint.config.mjs
├── nest-cli.json
├── .gitignore
├── AGENTS.md
└── README.md
```

## Module Internal Structure

```
<module-name>/
├── <module-name>.module.ts
├── <module-name>.controller.ts
├── <module-name>.service.ts
├── dto/
│   └── index.dto.ts
└── entities/
    └── <module-name>.entity.ts
```
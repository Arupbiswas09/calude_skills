# Bootstrap — Entry Points & Root Modules

## main.ts

```ts
import "./instrumentation"; // MUST be first

import { NestFactory } from "@nestjs/core";
import { NestExpressApplication } from "@nestjs/platform-express";
import { VersioningType } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import helmet from "helmet";
import compression from "compression";
import { AppModule } from "./app.module";
import { CustomLogger } from "./logger/index.logger";
import { LoggingInterceptor } from "./interceptors/logging.interceptors";
import { PreRequestMiddleware } from "./middleware/preRequest.middleware";

async function bootstrap() {
  const app = await NestFactory.create<NestExpressApplication>(AppModule, {
    logger: new CustomLogger(),
  });

  // Read PORT via ConfigService (not process.env) for consistency
  const configService = app.get(ConfigService);
  const PORT = configService.get<number>("PORT");

  app.set("trust proxy", true);
  app.useGlobalInterceptors(new LoggingInterceptor());
  app.enableShutdownHooks();
  app.use(helmet({ contentSecurityPolicy: false }));
  app.use(compression());

  // Register middleware via app.use() — avoids path-to-regexp wildcard issue
  const preRequest = new PreRequestMiddleware();
  app.use(preRequest.use.bind(preRequest));

  app.enableVersioning({ type: VersioningType.URI, defaultVersion: "1" });
  app.setGlobalPrefix("api");

  app.enableCors({
    origin: [
      "http://localhost:3000",
      "http://localhost:3001",
      "http://localhost:5173",
      // Add production domains here
    ],
    methods: ["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
    credentials: true,
    // Explicitly allow X-Request-Id so clients can send correlation IDs
    allowedHeaders: ["Content-Type", "Authorization", "Accept-Encoding", "X-Request-Id"],
    maxAge: 86400,
  });

  await app.listen(PORT ?? 3000);
}

void bootstrap();
```

## worker.ts

```ts
import "./instrumentation"; // MUST be first

import { NestFactory } from "@nestjs/core";
import { WorkerAppModule } from "./worker.module";
import { CustomLogger } from "./logger/index.logger";

async function bootstrap() {
  const app = await NestFactory.createApplicationContext(WorkerAppModule, {
    logger: new CustomLogger(),
  });
  app.enableShutdownHooks();
}

void bootstrap();
```

## app.module.ts

```ts
import { Module } from "@nestjs/common";
import { ConfigModule } from "@nestjs/config";
import { APP_FILTER, APP_GUARD, APP_INTERCEPTOR } from "@nestjs/core";
import { ThrottlerModule } from "@nestjs/throttler";
import { ScheduleModule } from "@nestjs/schedule";
import { PrometheusModule, makeHistogramProvider, makeCounterProvider } from "@willsoto/nestjs-prometheus";

import { validateEnv } from "./config/env.validation";
import { PrismaModule } from "./prisma/prisma.module";
import { UtilsModule } from "./utils/utils.module";

import { AuthGuard } from "./guards/auth.guard";
import { RolesGuard } from "./guards/roles.guard";
import { EnvGuard } from "./guards/env.guard";
import { ThrottlerBehindProxyGuard } from "./guards/throttler.guard";

import { ErrorExceptionFilter } from "./exceptions/error-exception.filter";
import { MetricsInterceptor } from "./interceptors/metrics.interceptors";
import { MetricsController } from "./services/prometheus/prometheus.controller";

import { AppController } from "./app.controller";
import { AppService } from "./app.service";
// Domain module imports here

@Module({
  imports: [
    ConfigModule.forRoot({
      isGlobal: true,
      validate: validateEnv,
      envFilePath: process.env.NODE_ENV === "local" ? ".env.local" : ".env",
    }),
    ThrottlerModule.forRoot([{ ttl: 60000, limit: 100 }]),
    ScheduleModule.forRoot(), // Only if scheduled jobs selected
    PrometheusModule.register({ path: "/metrics", controller: MetricsController }),
    PrismaModule,
    UtilsModule,
    // Domain modules go here
  ],
  controllers: [AppController],
  providers: [
    AppService,
    // Guard order: Throttler → Env → Auth → Roles
    { provide: APP_GUARD, useClass: ThrottlerBehindProxyGuard },
    { provide: APP_GUARD, useClass: EnvGuard },
    { provide: APP_GUARD, useClass: AuthGuard },
    { provide: APP_GUARD, useClass: RolesGuard },
    { provide: APP_FILTER, useClass: ErrorExceptionFilter },
    { provide: APP_INTERCEPTOR, useClass: MetricsInterceptor },
    makeHistogramProvider({
      name: "http_request_duration_seconds",
      help: "Duration of HTTP requests in seconds",
      labelNames: ["method", "route", "status"],
      buckets: [0.01, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5],
    }),
    makeCounterProvider({
      name: "http_requests_total",
      help: "Total number of HTTP requests",
      labelNames: ["method", "route", "status"],
    }),
  ],
})
export class AppModule {}
```

## worker.module.ts — includes Prometheus

```ts
import { Module } from "@nestjs/common";
import { ConfigModule } from "@nestjs/config";
import { PrometheusModule } from "@willsoto/nestjs-prometheus";
import { validateEnv } from "./config/env.validation";
import { PrismaModule } from "./prisma/prisma.module";
import { QueueConsumerModule } from "./services/sqs/queueConsumer.module";
import { MetricsController } from "./services/prometheus/prometheus.controller";

@Module({
  imports: [
    ConfigModule.forRoot({ isGlobal: true, validate: validateEnv }),
    PrometheusModule.register({
      path: "/metrics",
      controller: MetricsController,
      defaultMetrics: { enabled: true },
    }),
    PrismaModule,
    QueueConsumerModule,
  ],
})
export class WorkerAppModule {}
```

## app.controller.ts — health + dev endpoints

```ts
import { Controller, Get, Delete, Logger } from "@nestjs/common";
import { Public, Environment } from "./decorators/index.decorator";
import { AppService } from "./app.service";

@Controller()
export class AppController {
  private readonly logger = new Logger(AppController.name);
  constructor(private readonly appService: AppService) {}

  // Basic health check — ALB hits this every 30 seconds
  // No auth, no side effects, no DB work
  @Public()
  @Get("health-check")
  healthCheck() {
    return { status: "ok", timestamp: new Date().toISOString() };
  }

  // Deep health check — pings the database (SELECT 1)
  // Use when ALB needs to verify DB connectivity
  @Public()
  @Get("health-check-db")
  healthCheckDb() {
    return this.appService.checkDb();
  }

  // Dev-only: wipe all database tables
  // Returns 404 in production (EnvGuard)
  @Environment("development")
  @Public()
  @Delete("empty-database")
  emptyDatabase() {
    this.logger.log("emptyDatabase: wiping all tables");
    return this.appService.emptyDatabase();
  }

  // Dev-only: delete all users from Cognito
  @Environment("development")
  @Public()
  @Delete("empty-cognito")
  emptyCognito() {
    this.logger.log("emptyCognito: removing all Cognito users");
    return this.appService.emptyCognito();
  }
}
```
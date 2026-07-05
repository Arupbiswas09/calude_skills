# Observability — ALS, Logger, OTEL, Prometheus, Middleware & Interceptors

## AsyncLocalStorage — `src/localStorage/request-storage.ts`

Every request runs inside an ALS context. Logger, guards, and services
can access requestId/userId/ip without passing them through parameters.

```ts
import { AsyncLocalStorage } from "node:async_hooks";

// Shape of data stored per-request in AsyncLocalStorage
export interface RequestContext {
  requestId: string;
  userId?: string;
  ip?: string;
}

// Singleton store — imported by middleware (to start), auth guard (to write userId),
// and logger (to read on every log call)
export const requestContextStorage = new AsyncLocalStorage<RequestContext>();

// Helper to read the current request context from anywhere in the call stack
export function getRequestContext(): RequestContext | undefined {
  return requestContextStorage.getStore();
}
```

## Pino Logger — `src/logger/index.logger.ts`

Reads ALS context on every log call. Every log line includes requestId + userId + ip.

```ts
import { LoggerService, Injectable } from "@nestjs/common";
import pino from "pino";
import { getRequestContext } from "src/localStorage/request-storage";

@Injectable()
export class CustomLogger implements LoggerService {
  private logger = pino({
    transport:
      process.env.NODE_ENV !== "production"
        ? { target: "pino-pretty", options: { colorize: true } }
        : undefined,
    level: process.env.LOG_LEVEL || "info",
    timestamp: pino.stdTimeFunctions.isoTime,
  });

  // Merge ALS request context into every log call automatically
  private getContextFields() {
    const ctx = getRequestContext();
    return ctx ? { requestId: ctx.requestId, userId: ctx.userId, ip: ctx.ip } : {};
  }

  log(message: any, context?: string) {
    this.logger.info({ context, ...this.getContextFields() }, message);
  }
  error(message: any, trace?: string, context?: string) {
    this.logger.error({ context, trace, ...this.getContextFields() }, message);
  }
  warn(message: any, context?: string) {
    this.logger.warn({ context, ...this.getContextFields() }, message);
  }
  debug(message: any, context?: string) {
    this.logger.debug({ context, ...this.getContextFields() }, message);
  }
  fatal(message: any, context?: string) {
    this.logger.fatal({ context, ...this.getContextFields() }, message);
  }
  verbose(message: any, context?: string) {
    this.logger.trace({ context, ...this.getContextFields() }, message);
  }
}
```

## PreRequest Middleware — `src/middleware/preRequest.middleware.ts`

Wraps the entire request in ALS context. Uses crypto.randomUUID() (no uuid package).

```ts
import { Injectable, NestMiddleware } from "@nestjs/common";
import { Request, Response, NextFunction } from "express";
import { randomUUID } from "node:crypto";
import { requestContextStorage } from "src/localStorage/request-storage";

@Injectable()
export class PreRequestMiddleware implements NestMiddleware {
  use(req: Request, res: Response, next: NextFunction) {
    // Use existing x-request-id header or generate a new UUID
    const requestId = (req.headers["x-request-id"] as string) || randomUUID();

    // Attach to request object for guards/interceptors
    req.requestId = requestId;

    // Echo back in response header for client-side correlation
    res.setHeader("x-request-id", requestId);

    // Run the entire request inside ALS context so logger/services
    // can access requestId and ip without parameter passing
    requestContextStorage.run({ requestId, ip: req.ip }, () => next());
  }
}
```

Register in main.ts via `app.use()` (not MiddlewareConsumer — avoids path-to-regexp wildcard issue):
```ts
const preRequest = new PreRequestMiddleware();
app.use(preRequest.use.bind(preRequest));
```

## OpenTelemetry — `src/instrumentation.ts`

MUST be imported as the VERY FIRST LINE in main.ts and worker.ts.
Uses process.env directly because it runs BEFORE ConfigModule loads — add a comment explaining this.

```ts
import { NodeSDK } from "@opentelemetry/sdk-node";
import { getNodeAutoInstrumentations } from "@opentelemetry/auto-instrumentations-node";
import { OTLPTraceExporter } from "@opentelemetry/exporter-trace-otlp-http";
import { OTLPMetricExporter } from "@opentelemetry/exporter-metrics-otlp-http";
import { PeriodicExportingMetricReader } from "@opentelemetry/sdk-metrics";
import { resourceFromAttributes } from "@opentelemetry/resources";
import { ATTR_SERVICE_NAME, ATTR_SERVICE_VERSION } from "@opentelemetry/semantic-conventions";

// process.env is intentional — this file runs BEFORE NestFactory.create(),
// so ConfigService is not yet available.
const isEnabled = process.env.OTEL_ENABLED === "true";

if (isEnabled) {
  // Resource identifies this service in all telemetry data
  const resource = resourceFromAttributes({
    [ATTR_SERVICE_NAME]: process.env.OTEL_SERVICE_NAME || "<project-name>-api",
    [ATTR_SERVICE_VERSION]: process.env.npm_package_version || "0.0.1",
    "deployment.environment.name": process.env.NODE_ENV || "local",
  });

  // Trace exporter — sends spans to Alloy which forwards to Grafana Cloud Tempo
  const alloyTraceExporter = new OTLPTraceExporter({
    url: process.env.OTEL_EXPORTER_ALLOY_TRACES_ENDPOINT
      || "http://grafana-alloy:4318/v1/traces",
  });

  // Metric exporter — sends metrics to Alloy which forwards to Grafana Cloud Prometheus
  const alloyMetricReader = new PeriodicExportingMetricReader({
    exporter: new OTLPMetricExporter({
      url: process.env.OTEL_EXPORTER_ALLOY_METRICS_ENDPOINT
        || "http://grafana-alloy:4318/v1/metrics",
    }),
    exportIntervalMillis: 30000,
  });

  const sdk = new NodeSDK({
    resource,
    traceExporter: alloyTraceExporter,
    metricReader: alloyMetricReader,
    instrumentations: [
      getNodeAutoInstrumentations({
        // Explicitly enable what we need
        "@opentelemetry/instrumentation-http": { enabled: true },
        "@opentelemetry/instrumentation-express": { enabled: true },
        "@opentelemetry/instrumentation-nestjs-core": { enabled: true },
        "@opentelemetry/instrumentation-pg": { enabled: true },
        "@opentelemetry/instrumentation-dns": { enabled: true },
        // Disable noisy instrumentations
        "@opentelemetry/instrumentation-fs": { enabled: false },
        "@opentelemetry/instrumentation-net": { enabled: false },
      }),
    ],
  });

  sdk.start();
  console.log("OpenTelemetry instrumentation started");

  // Graceful shutdown — flush pending telemetry before exit
  const shutdown = async () => {
    try {
      await sdk.shutdown();
      console.log("OpenTelemetry shut down successfully");
    } catch (err) {
      console.error("OpenTelemetry shutdown error:", err);
    }
  };
  process.on("SIGTERM", () => void shutdown());
  process.on("SIGINT", () => void shutdown());
} else {
  console.log("OpenTelemetry instrumentation disabled (OTEL_ENABLED !== 'true')");
}
```

## Logging Interceptor — `src/interceptors/logging.interceptors.ts`

```ts
import { Injectable, NestInterceptor, ExecutionContext, CallHandler, Logger } from "@nestjs/common";
import { Observable, tap } from "rxjs";

@Injectable()
export class LoggingInterceptor implements NestInterceptor {
  private readonly logger = new Logger(LoggingInterceptor.name);

  intercept(context: ExecutionContext, next: CallHandler): Observable<any> {
    const request = context.switchToHttp().getRequest();
    const { method, url, requestId } = request;
    const userId = request.currentUser?.id || "anonymous";
    const startTime = Date.now();

    this.logger.log(`→ ${method} ${url} | user=${userId} | rid=${requestId}`);

    return next.handle().pipe(
      tap(() => {
        const duration = Date.now() - startTime;
        const status = context.switchToHttp().getResponse().statusCode;
        const msg = `← ${method} ${url} ${status} | ${duration}ms | rid=${requestId}`;

        if (duration > 3000) {
          this.logger.warn(`SLOW API: ${msg}`);
        } else {
          this.logger.log(msg);
        }
      }),
    );
  }
}
```

## Metrics Interceptor — `src/interceptors/metrics.interceptors.ts`

```ts
import { Injectable, NestInterceptor, ExecutionContext, CallHandler, HttpException } from "@nestjs/common";
import { Request, Response } from "express";
import { Observable, tap, catchError, throwError } from "rxjs";
import { InjectMetric } from "@willsoto/nestjs-prometheus";
import { Histogram, Counter } from "prom-client";

@Injectable()
export class MetricsInterceptor implements NestInterceptor {
  constructor(
    @InjectMetric("http_request_duration_seconds") private duration: Histogram<string>,
    @InjectMetric("http_requests_total") private counter: Counter<string>,
  ) {}

  intercept(context: ExecutionContext, next: CallHandler): Observable<unknown> {
    const request = context.switchToHttp().getRequest<Request>();
    const response = context.switchToHttp().getResponse<Response>();
    const method = request.method;
    const route = request.url || "unknown";
    const startTime = Date.now();

    // Record both duration and count for the given status code
    const record = (status: number) => {
      const seconds = (Date.now() - startTime) / 1000;
      this.duration.observe({ method, route, status }, seconds);
      this.counter.inc({ method, route, status });
    };

    return next.handle().pipe(
      // Record on successful responses
      tap(() => record(response.statusCode)),
      // ALSO record on error responses — without this, 4xx/5xx are invisible in Prometheus
      catchError((err: unknown) => {
        const status = err instanceof HttpException ? err.getStatus() : 500;
        record(status);
        return throwError(() => err);
      }),
    );
  }
}
```
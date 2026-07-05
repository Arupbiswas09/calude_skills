# Error System — Exception Filter, Codes & Registry

## Error Codes — `src/exceptions/error-codes.ts`

Flat const map. These codes are part of the public API contract — frontend clients switch on them.

```ts
export const ErrorCodes = {
  // Generic
  INTERNAL_ERROR: "INTERNAL_ERROR",
  VALIDATION_ERROR: "VALIDATION_ERROR",
  UNAUTHORIZED: "UNAUTHORIZED",
  FORBIDDEN: "FORBIDDEN",
  NOT_FOUND: "NOT_FOUND",
  ACCOUNT_SUSPENDED: "ACCOUNT_SUSPENDED",
  AUTHENTICATION_ERROR: "AUTHENTICATION_ERROR",

  // Database
  DB_UNIQUE_CONSTRAINT: "DB_UNIQUE_CONSTRAINT",
  DB_FOREIGN_KEY_VIOLATION: "DB_FOREIGN_KEY_VIOLATION",
  DB_RECORD_NOT_FOUND: "DB_RECORD_NOT_FOUND",

  // Add domain-specific codes below as you create modules
  // Users related
  USER_NOT_FOUND: "USER_NOT_FOUND",
  USER_ALREADY_EXISTS: "USER_ALREADY_EXISTS",
  CANNOT_CHANGE_ADMIN_USER_TYPE: "CANNOT_CHANGE_ADMIN_USER_TYPE",
} as const;

export type ErrorCode = (typeof ErrorCodes)[keyof typeof ErrorCodes];
```

## Error Registry — `src/exceptions/error-registries.ts`

Each code maps to { httpStatus, code, message }:

```ts
import { HttpStatus } from "@nestjs/common";
import { ErrorCodes, type ErrorCode } from "./error-codes";

interface ErrorDefinition {
  httpStatus: HttpStatus;
  code: ErrorCode;
  message: string;
}

export const ErrorRegistry: Record<ErrorCode, ErrorDefinition> = {
  [ErrorCodes.INTERNAL_ERROR]: {
    httpStatus: HttpStatus.INTERNAL_SERVER_ERROR,
    code: ErrorCodes.INTERNAL_ERROR,
    message: "Internal server error",
  },
  [ErrorCodes.VALIDATION_ERROR]: {
    httpStatus: HttpStatus.BAD_REQUEST,
    code: ErrorCodes.VALIDATION_ERROR,
    message: "Validation failed",
  },
  [ErrorCodes.UNAUTHORIZED]: {
    httpStatus: HttpStatus.UNAUTHORIZED,
    code: ErrorCodes.UNAUTHORIZED,
    message: "Unauthorized",
  },
  // ... add all codes here
};

// Prisma error code mapping
export const PrismaErrorMap: Record<string, { httpStatus: HttpStatus; code: ErrorCode }> = {
  P2002: { httpStatus: HttpStatus.CONFLICT, code: ErrorCodes.DB_UNIQUE_CONSTRAINT },
  P2003: { httpStatus: HttpStatus.BAD_REQUEST, code: ErrorCodes.DB_FOREIGN_KEY_VIOLATION },
  P2025: { httpStatus: HttpStatus.NOT_FOUND, code: ErrorCodes.DB_RECORD_NOT_FOUND },
};
```

## Global Exception Filter — `src/exceptions/error-exception.filter.ts`

Catches four error categories and returns a structured JSON response:

```ts
import { ExceptionFilter, Catch, ArgumentsHost, HttpException, HttpStatus, Logger } from "@nestjs/common";
import { Prisma } from "src/prisma/generated/prisma/client";
import { ErrorRegistry, PrismaErrorMap } from "./error-registries";
import { ErrorCodes } from "./error-codes";

@Catch()
export class ErrorExceptionFilter implements ExceptionFilter {
  private readonly logger = new Logger(ErrorExceptionFilter.name);

  catch(exception: unknown, host: ArgumentsHost) {
    const ctx = host.switchToHttp();
    const response = ctx.getResponse();
    const request = ctx.getRequest();

    let status = HttpStatus.INTERNAL_SERVER_ERROR;
    let errorCode = ErrorCodes.INTERNAL_ERROR;
    let message = "Internal server error";
    let errors: any[] | undefined;

    // 1. Prisma known request errors (P2002, P2003, etc.)
    if (exception instanceof Prisma.PrismaClientKnownRequestError) {
      const mapped = PrismaErrorMap[exception.code];
      if (mapped) {
        status = mapped.httpStatus;
        errorCode = mapped.code;
        message = ErrorRegistry[mapped.code]?.message || exception.message;
      }
    }
    // 2. Prisma validation errors
    else if (exception instanceof Prisma.PrismaClientValidationError) {
      status = HttpStatus.BAD_REQUEST;
      errorCode = ErrorCodes.VALIDATION_ERROR;
      message = exception.message;
    }
    // 3. NestJS HttpExceptions (what services throw)
    else if (exception instanceof HttpException) {
      status = exception.getStatus();
      const exResponse = exception.getResponse() as any;

      if (exResponse?.code && ErrorRegistry[exResponse.code]) {
        errorCode = exResponse.code;
        message = ErrorRegistry[exResponse.code].message;
      }

      // Preserve Zod validation errors array
      if (Array.isArray(exResponse?.errors)) {
        errors = exResponse.errors;
      }
    }
    // 4. Cognito errors
    else if ((exception as any)?.$metadata?.httpStatusCode) {
      status = (exception as any).$metadata.httpStatusCode;
      errorCode = ErrorCodes.AUTHENTICATION_ERROR;
      message = (exception as any).message || "Authentication error";
    }
    // 5. Everything else
    else {
      this.logger.error("Unhandled exception", exception);
    }

    response.status(status).json({
      errorCode,
      code: status,
      message,
      ...(errors && { errors }),
      timestamp: new Date().toISOString(),
      path: request.url,
      requestId: request.requestId,
    });
  }
}
```

## Response Shape (API Contract)

Every error response follows this exact shape:

```json
{
  "errorCode": "VALIDATION_ERROR",
  "code": 400,
  "message": "Validation failed",
  "errors": [{ "path": ["title"], "message": "Required" }],
  "timestamp": "2026-01-01T00:00:00.000Z",
  "path": "/api/v1/entities",
  "requestId": "uuid-..."
}
```

## Rule

When adding a new error, update BOTH `error-codes.ts` AND `error-registries.ts`.
TypeScript enforces this because `ErrorRegistry` is typed `Record<ErrorCode, ErrorDefinition>`.

## PrismaErrorMap — add to `src/exceptions/error-registries.ts`

Map raw Prisma error codes to user-facing responses:

```ts
export const PrismaErrorMap: Record<string, { httpStatus: number; code: string; message: string }> = {
  P2002: { httpStatus: HttpStatus.CONFLICT, code: "DB_UNIQUE_CONSTRAINT", message: "This record already exists" },
  P2003: { httpStatus: HttpStatus.CONFLICT, code: "DB_FOREIGN_KEY_CONSTRAINT", message: "Referenced resource does not exist" },
  P2025: { httpStatus: HttpStatus.NOT_FOUND, code: "DB_RECORD_NOT_FOUND", message: "Record not found" },
};
```

Also add matching codes to `error-codes.ts`:
```ts
export const PrimsErrorCodes = {
  DB_UNIQUE_CONSTRAINT: "DB_UNIQUE_CONSTRAINT",
  DB_FOREIGN_KEY_CONSTRAINT: "DB_FOREIGN_KEY_CONSTRAINT",
  DB_RECORD_NOT_FOUND: "DB_RECORD_NOT_FOUND",
} as const;
```

## Exception Filter — must handle Prisma + Cognito errors

The filter MUST check these error types IN THIS ORDER (before HttpException):

```ts
import { Prisma } from "../prisma/generated/prisma/client";
import { CognitoIdentityProviderServiceException } from "@aws-sdk/client-cognito-identity-provider";

// 1. PrismaClientKnownRequestError → look up in PrismaErrorMap
// 2. PrismaClientValidationError → 400 VALIDATION_ERROR (developer bug)
// 3. CognitoIdentityProviderServiceException → UNAUTHORIZED (suppress raw Cognito message to prevent account enumeration)
// 4. HttpException → look up in ErrorRegistry (existing logic)
// 5. Everything else → 500 INTERNAL_ERROR

// Log in EVERY branch with requestId, method, url, status
```

## HttpException Branch — Simplified Pattern

AlgoAce services ALWAYS throw `{ code: ErrorCodes.X }` — never a raw string.
The filter should trust this pattern:

```ts
else if (exception instanceof HttpException) {
  httpStatus = exception.getStatus();
  const payload = exception.getResponse() as Record<string, any>;

  // Look up in our registry — services always throw { code: ErrorCodes.X }
  const registryEntry = ErrorRegistry[payload.code as keyof typeof ErrorRegistry];

  if (registryEntry) {
    errorCode = payload.code;
    message = registryEntry.message;
    if (payload.errors) errors = payload.errors;
  } else {
    // NestJS built-in exceptions (NotFoundException from pipes, etc.)
    message = String(payload.message ?? "Error");
  }
}
```

Do NOT add:
- `typeof payload === "string"` check — NestJS built-ins always return objects
- `const p = payload as ...` rename — just use `payload` directly
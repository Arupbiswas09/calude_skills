# Infrastructure Services — Validation, SQS, S3, Utils, Prisma

## Zod Validation Pipe — `src/pipes/zodValidationPipe.ts`

```ts
import { PipeTransform, Injectable, BadRequestException } from "@nestjs/common";
import { ZodSchema } from "zod";
import { ErrorCodes } from "src/exceptions/error-codes";

@Injectable()
export class ZodValidationPipe implements PipeTransform {
  constructor(private schema: ZodSchema) {}

  transform(value: any) {
    const result = this.schema.safeParse(value);
    if (!result.success) {
      throw new BadRequestException({
        code: ErrorCodes.VALIDATION_ERROR,
        errors: result.error.issues,
      });
    }
    return result.data;
  }
}
```

## Prisma Setup

### `src/prisma/prisma.module.ts`

```ts
import { Global, Module } from "@nestjs/common";
import { PrismaService } from "./prisma.service";

@Global()
@Module({
  providers: [PrismaService],
  exports: [PrismaService],
})
export class PrismaModule {}
```

### `src/prisma/prisma.service.ts`

```ts
import { Injectable, OnModuleInit, OnModuleDestroy, Logger } from "@nestjs/common";
import { PrismaClient } from "./generated/prisma/client";
import { PrismaPg } from "@prisma/adapter-pg";
import { ConfigService } from "@nestjs/config";

@Injectable()
export class PrismaService extends PrismaClient implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(PrismaService.name);

  constructor(private readonly config: ConfigService) {
    const dbUrl = config.get<string>("DATABASE_URL");
    const nodeEnv = config.get<string>("NODE_ENV");
    // SSL for AWS RDS only — local Docker Postgres has no SSL
    const sslConfig = nodeEnv === "local" ? undefined : { rejectUnauthorized: false };

    const adapter = new PrismaPg({
      connectionString: dbUrl!,
      max: 10,
      ssl: sslConfig,
    });
    super({ adapter });
  }

  async onModuleInit() {
    try {
      await this.$connect();
      await this.$queryRaw`SELECT 1`;
      this.logger.log("INFO: Database connected ======> OK");
    } catch (error) {
      this.logger.error("Database failed to connect — shutting down", { error: error as Error });
      process.exit(1);
    }
  }

  async onModuleDestroy() {
    await this.$disconnect();
    this.logger.log("Database disconnected cleanly");
  }

  // Used by health-check-db endpoint
  async checkDbLive() {
    return await this.$queryRaw`SELECT 1`;
  }
}
```
```

### Base `src/prisma/schema.prisma`

```prisma
generator client {
  provider = "prisma-client-js"
  output   = "./generated/prisma"
}

datasource db {
  provider = "postgresql"
  url      = env("DATABASE_URL")
}

// === CORE MODELS ===

model Users {
  id            String   @id @default(uuid()) @db.Uuid
  cognitoId     String   @unique
  email         String   @unique
  firstName     String
  lastName      String
  userType      UserType @default(CREW)
  accountStatus AccountStatus @default(ACTIVE)

  // Tenant FK — null for ADMIN (they ARE the tenant)
  adminId       String?  @db.Uuid
  admin         Users?   @relation("TenantUsers", fields: [adminId], references: [id], onDelete: Cascade)
  tenantUsers   Users[]  @relation("TenantUsers")

  // Notification
  isNotificationSeen Boolean @default(true)
  fcmTokens     FcmTokens[]

  createdAt     DateTime @default(now())
  updatedAt     DateTime @updatedAt

  // Back-relations for domain modules go here
  // e.g., ownedEntities  Entity[] @relation("EntityAdmin")

  @@index([adminId])
}

model FcmTokens {
  id     String @id @default(uuid()) @db.Uuid
  token  String
  userId String @db.Uuid
  user   Users  @relation(fields: [userId], references: [id], onDelete: Cascade)

  createdAt DateTime @default(now())

  @@unique([userId, token])
}

model Notifications {
  id               String           @id @default(uuid()) @db.Uuid
  title            String
  body             String
  notificationType NotificationType
  userId           String           @db.Uuid
  notifierUserId   String           @db.Uuid
  adminId          String?          @db.Uuid

  createdAt        DateTime         @default(now())

  @@index([userId, createdAt])
}

model AppLogs {
  id              String   @id @default(uuid()) @db.Uuid
  entityType      LogEntityType
  entityId        String
  entityName      String?
  actionType      ActionType
  performedById   String   @db.Uuid
  createdAtUTC    DateTime

  @@index([performedById, createdAtUTC])
}

// === ENUMS ===

enum UserType {
  ADMIN
  OFFICER
  CREW
}

enum AccountStatus {
  ACTIVE
  NOT_ACTIVE
  BANNED
  DELETED
}

enum NotificationType {
  // Add domain-specific types as modules are created
  GENERAL
}

enum LogEntityType {
  USERS
  // Add domain-specific types as modules are created
}

enum ActionType {
  CREATED
  UPDATED
  DELETED
}
```

## SQS Notification Pipeline

### Types — `src/types/index.ts`

```ts
import { Users } from "src/prisma/generated/prisma/client";

export interface SqsNotificationPayload {
  type: string; // NotificationType
  actionedStatus?: "CREATED" | "ACCEPTED" | "REJECTED";
  notifierUser: {
    id: string;
    firstName: string;
    lastName: string;
    userType: string;
    adminId: string | null;
  };
  actionedUser?: Partial<Users>;
  title: string;
  description: string;
}
```

### Producer — `src/services/sqs/notificationProducer.service.ts`

```ts
import { Injectable, Logger } from "@nestjs/common";
import { SqsService } from "@ssut/nestjs-sqs";
import { SQS_QUEUES } from "src/config";
import { SqsNotificationPayload } from "src/types";

@Injectable()
export class NotificationProducerService {
  private readonly logger = new Logger(NotificationProducerService.name);

  constructor(private readonly sqsService: SqsService) {}

  async sendNotification(payload: SqsNotificationPayload) {
    try {
      await this.sqsService.send(SQS_QUEUES.NOTIFICATION_QUEUE, {
        id: `notification-${Date.now()}`,
        body: payload,
      });
      this.logger.log(`Notification enqueued: ${payload.type}`);
    } catch (error) {
      this.logger.error("Failed to enqueue notification", error);
    }
  }
}
```

### Producer Module — `src/services/sqs/queueService.module.ts`

```ts
import { Module } from "@nestjs/common";
import { SqsModule } from "@ssut/nestjs-sqs";
import { ConfigService } from "@nestjs/config";
import { SQS_QUEUES } from "src/config";
import { NotificationProducerService } from "./notificationProducer.service";

@Module({
  imports: [
    SqsModule.registerAsync({
      useFactory: (config: ConfigService) => ({
        consumers: [], // No consumer on API side
        producers: [
          {
            name: SQS_QUEUES.NOTIFICATION_QUEUE,
            queueUrl: config.get("SQS_NOTIFICATION_QUEUE_URL"),
            region: config.get("AWS_REGION"),
          },
        ],
      }),
      inject: [ConfigService],
    }),
  ],
  providers: [NotificationProducerService],
  exports: [NotificationProducerService],
})
export class QueueServiceModule {}
```

### Consumer Module — `src/services/sqs/queueConsumer.module.ts`

Imported only by WorkerAppModule. See notification-patterns.md in the
nestjs-module skill for the consumer handler pattern.

## S3 Storage — `src/modules/s3-storage/s3-storage.service.ts`

```ts
import { Injectable, Logger } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { S3Client, PutObjectCommand, GetObjectCommand, DeleteObjectCommand,
         ListObjectsV2Command, DeleteObjectsCommand } from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";

@Injectable()
export class S3StorageService {
  private readonly logger = new Logger(S3StorageService.name);
  private s3: S3Client;
  private bucket: string;

  constructor(private config: ConfigService) {
    this.s3 = new S3Client({ region: config.get("AWS_REGION") });
    this.bucket = config.get("S3_BUCKET_NAME");
  }

  async generateUploadUrl(key: string, fileType: string, expiresIn = 600) {
    const putUrl = await getSignedUrl(
      this.s3,
      new PutObjectCommand({ Bucket: this.bucket, Key: key, ContentType: fileType }),
      { expiresIn },
    );
    const getUrl = await getSignedUrl(
      this.s3,
      new GetObjectCommand({ Bucket: this.bucket, Key: key }),
      { expiresIn },
    );
    return { putUrl, getUrl };
  }

  async generateDownloadUrl(key: string, expiresIn = 600) {
    return getSignedUrl(
      this.s3,
      new GetObjectCommand({ Bucket: this.bucket, Key: key }),
      { expiresIn },
    );
  }

  async deleteObject(key: string) {
    await this.s3.send(new DeleteObjectCommand({ Bucket: this.bucket, Key: key }));
  }
}
```

## Utils — `src/utils/utils.service.ts`

Always include ALL these generic functions — they're useful in every project.
Skip domain-specific ones (isWeekend, getWeekendBlockKey) unless the project needs them.

```ts
import { CognitoJwtVerifier } from "aws-jwt-verify";
import { JwtExpiredError } from "aws-jwt-verify/error";
import { CognitoAccessTokenPayload } from "aws-jwt-verify/jwt-model";
import { Injectable, Logger, UnauthorizedException } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { ErrorCodes } from "src/exceptions/error-codes";
import { DateTime } from "luxon";

@Injectable()
export class CommonUtilsService {
  private readonly USER_POOL_ID?: string;
  private readonly CLIENT_ID?: string;
  private readonly logger = new Logger(CommonUtilsService.name);

  constructor(private readonly config: ConfigService) {
    // Read Cognito config via ConfigService (not process.env)
    this.USER_POOL_ID = this.config.get<string>("COGNITO_USER_POOL_ID");
    this.CLIENT_ID = this.config.get<string>("COGNITO_CLIENT_ID");
  }

  // ── Auth ──────────────────────────────────────────────────────────
  // Verify Cognito JWT — distinguishes expired vs invalid tokens
  // so the client knows whether to refresh or re-login.
  // AUTH_TOKEN_EXPIRED and AUTH_INVALID_TOKEN must exist in error-codes.ts.
  verifyCognitoToken = async (
    token: string,
    group?: string,
  ): Promise<CognitoAccessTokenPayload | undefined> => {
    try {
      const verifier = CognitoJwtVerifier.create({
        userPoolId: this.USER_POOL_ID as string,
        tokenUse: "access",
        groups: group ? group : undefined,
        clientId: this.CLIENT_ID as string,
        includeRawJwtInErrors: true,
      });
      return await verifier.verify(token);
    } catch (error) {
      this.logger.warn("verifyCognitoToken: verification failed", {
        error: error instanceof Error ? error.message : String(error),
      });
      if (error instanceof JwtExpiredError) {
        throw new UnauthorizedException({ code: ErrorCodes.AUTH_TOKEN_EXPIRED });
      }
      throw new UnauthorizedException({ code: ErrorCodes.AUTH_INVALID_TOKEN });
    }
  };

  // ── Date Helpers ──────────────────────────────────────────────────
  // Convert ISO date string to UTC midnight Date (for Prisma @db.Date columns)
  isoDateToDbDate = (isoDate: string): Date => {
    return DateTime.fromISO(isoDate, { zone: "utc" }).toJSDate();
  };

  // Diff between two dates in whole days
  getDateDiffInDays = (date1: Date, date2: Date) => {
    const msPerDay = 1000 * 60 * 60 * 24;
    const utc1 = Date.UTC(date1.getFullYear(), date1.getMonth(), date1.getDate());
    const utc2 = Date.UTC(date2.getFullYear(), date2.getMonth(), date2.getDate());
    return Math.floor((utc2 - utc1) / msPerDay);
  };

  // Generate array of ISO date strings between two dates (inclusive)
  getDatesBetween = (startIsoDate: string, endIsoDate: string): string[] => {
    const dates: string[] = [];
    let d = DateTime.fromISO(startIsoDate, { zone: "utc" });
    const end = DateTime.fromISO(endIsoDate, { zone: "utc" });
    while (d <= end) {
      dates.push(d.toISODate() as string);
      d = d.plus({ days: 1 });
    }
    return dates;
  };

  // Check if a date is someone's birthday (month + day match)
  isBirthday(isoDate: string, dateOfBirth: Date) {
    const d = DateTime.fromISO(isoDate, { zone: "utc" });
    const dob = DateTime.fromJSDate(dateOfBirth, { zone: "utc" });
    return d.month === dob.month && d.day === dob.day;
  }

  // Check if a date falls within a range (inclusive, lexicographic)
  isInRange(isoDate: string, startIsoDate: string, endIsoDate: string) {
    return isoDate >= startIsoDate && isoDate <= endIsoDate;
  }

  // ── Array/String Helpers ──────────────────────────────────────────
  // Remove duplicates from array
  uniqueArray = <T>(array: T[]): T[] => {
    return array.filter((v, i, a) => a.indexOf(v) === i);
  };

  // Fisher-Yates shuffle
  shuffleArray = <T>(array: T[]): T[] => {
    let currentIndex = array.length;
    while (currentIndex !== 0) {
      const randomIndex = Math.floor(Math.random() * currentIndex);
      currentIndex--;
      [array[currentIndex], array[randomIndex]] = [array[randomIndex], array[currentIndex]];
    }
    return array;
  };

  // Capitalize first letter (or every word if allWords=true)
  toTitleCase = (text = "", allWords = false) => {
    if (allWords) {
      return text.split(" ").map((w) => w[0].toUpperCase() + w.substring(1)).join(" ");
    }
    return text[0].toUpperCase() + text.substring(1);
  };

  // Generate random 8-char alphanumeric password
  generateTempPass = (): string => {
    const charset = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
    let result = "";
    for (let i = 0; i < 8; i++) {
      result += charset.charAt(Math.floor(Math.random() * charset.length));
    }
    return result;
  };

  // Escape regex metacharacters for safe dynamic regex patterns
  escapeRegex = (text: string) => {
    return text?.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  };
}
```

**Required error codes** — always add to error-codes.ts:
```ts
AUTH_TOKEN_EXPIRED: "AUTH_TOKEN_EXPIRED",
AUTH_INVALID_TOKEN: "AUTH_INVALID_TOKEN",
```

### Utils Module — `src/utils/utils.module.ts`

```ts
import { Global, Module } from "@nestjs/common";
import { CommonUtilsService } from "./utils.service";

@Global()
@Module({
  providers: [CommonUtilsService],
  exports: [CommonUtilsService],
})
export class UtilsModule {}
```
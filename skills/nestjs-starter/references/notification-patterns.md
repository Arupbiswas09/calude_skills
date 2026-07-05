# Notification Patterns — SQS + FCM Pipeline

Only read this file if the module needs push notifications.

## Architecture

```
Service (API container)
  → notificationSQSService.sendNotification(payload)
  → AWS SQS (notification-queue)
  → NotificationConsumerService (Worker container)
  → FCM push + in-app Notifications DB rows
```

## SqsNotificationPayload — `src/types/index.ts`

```ts
export interface SqsNotificationPayload {
  type: string;
  notifierUser: {
    id: string;
    firstName: string;
    lastName: string;
    userType: string;
    adminId: string | null;
  };
  recipientUserId?: string; // Pre-resolved recipient (for single-target notifications)
  title: string;
  description: string;
}
```

## Consumer Service — `src/services/sqs/notificationConsumer.service.ts`

Key patterns from Vigisea (all must be followed):

### 1. Firebase init via OnModuleInit (not constructor)

```ts
@Injectable()
export class NotificationConsumerService implements OnModuleInit {
  private readonly logger = new Logger(NotificationConsumerService.name);
  private firebaseApp: FirebaseApp | null = null;

  constructor(private readonly prisma: PrismaService) {}

  // OnModuleInit runs AFTER DI is ready — safer than constructor
  onModuleInit() {
    try {
      // Path is a convention — volume-mounted in Docker, manually placed in local dev.
      // No env var needed — it never changes per environment.
      const keyPath = `${process.cwd()}/src/config/firebase/firebase-service-key.json`;
      this.firebaseApp = initializeApp({ credential: cert(keyPath) });
      this.logger.log("Firebase Admin SDK initialised");
    } catch {
      // Missing key = no push notifications, but app doesn't crash
      this.logger.warn("Firebase service key not found — push disabled");
    }
  }
```

### 2. SQS error handlers (processing_error + timeout_error)

```ts
  @SqsConsumerEventHandler(SQS_QUEUES.NOTIFICATION_QUEUE, "processing_error")
  public onProcessingError(error: Error, message: Message) {
    this.logger.error("SQS processing_error", {
      messageId: message.MessageId, error: error.message,
    });
  }

  @SqsConsumerEventHandler(SQS_QUEUES.NOTIFICATION_QUEUE, "timeout_error")
  public onTimeoutError(error: Error, message: Message) {
    this.logger.error("SQS timeout_error", {
      messageId: message.MessageId, error: error.message,
    });
  }
```

### 3. handleMessage with try/catch + re-throw

```ts
  @SqsMessageHandler(SQS_QUEUES.NOTIFICATION_QUEUE, false)
  async handleMessage(message: { Body: string }) {
    try {
      const event = JSON.parse(message.Body) as SqsNotificationPayload;
      this.logger.log(`Received: type=${event.type}`);

      switch (event.type) {
        case "NEW_COMMENT":
          await this.handleNewComment(event);
          break;
        // ... other cases
        default:
          this.logger.warn(`Unhandled type: ${event.type}`);
      }
    } catch (error) {
      this.logger.error("SQS handleMessage failed", { error });
      // Re-throw so SQS does NOT delete the message — it stays for retry
      throw error;
    }
  }
```

### 4. Store adminId on Notification rows

```ts
  private async createNotificationRow(
    recipientUserId: string,
    notifierUserId: string,
    notificationType: string,
    title: string,
    body: string,
    adminId: string | null,
  ) {
    await this.prisma.$transaction(async (tx) => {
      await tx.notifications.create({
        data: {
          userId: recipientUserId,
          notifierUserId,
          notificationType: notificationType as never,
          title,
          body,
          adminId, // Store for tenant-scoped notification queries
        },
      });
      await tx.users.update({
        where: { id: recipientUserId },
        data: { isNotificationSeen: false },
      });
    });
  }
```

### 5. FCM with modular SDK (not legacy namespace)

```ts
  // Use modular imports — tree-shakeable, modern API
  import { initializeApp, cert, type App as FirebaseApp } from "firebase-admin/app";
  import { getMessaging } from "firebase-admin/messaging";

  private async sendNotificationToTokens(tokens: string[], title: string, body: string) {
    if (tokens.length === 0) {
      this.logger.warn("No FCM tokens — DB-only notification");
      return { success: false, successCount: 0, failureCount: 0 };
    }
    if (!this.firebaseApp) {
      this.logger.warn("Firebase not initialised — skipping push");
      return { success: false, successCount: 0, failureCount: 0 };
    }

    try {
      const response = await getMessaging(this.firebaseApp).sendEachForMulticast({
        tokens,
        notification: { title, body },
        android: { priority: "high" },
        apns: { payload: { aps: { sound: "default" } } },
      });

      if (response.failureCount > 0) {
        const failures = response.responses
          .map((r, i) => (!r.success ? { token: tokens[i], error: r.error?.message } : null))
          .filter(Boolean);
        this.logger.warn("FCM partial failure", { failures });
      }

      return {
        success: response.successCount > 0,
        successCount: response.successCount,
        failureCount: response.failureCount,
      };
    } catch (error) {
      this.logger.error("FCM send failed", String(error));
      return { success: false, successCount: 0, failureCount: tokens.length };
    }
  }
```

## Producer (API side) — no changes from previous version

Send AFTER transaction commits. Import QueueServiceModule in the domain module.
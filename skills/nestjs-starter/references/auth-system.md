# Auth System — Guards, Decorators & Role Model

## Config Keys — `src/config/index.ts`

```ts
export const IS_PUBLIC_KEY = "isPublic";
export const ROLES_KEY = "roles";
export const ENVIRONMENT_KEY = "environment";
export const IS_SUPER_ADMIN_KEY = "isSuperAdmin";
export const SQS_QUEUES = {
  NOTIFICATION_QUEUE: "notification-queue",
};
```

## Decorators — `src/decorators/index.decorator.ts`

```ts
import { SetMetadata, createParamDecorator, ExecutionContext } from "@nestjs/common";
import { IS_PUBLIC_KEY, ROLES_KEY, ENVIRONMENT_KEY, IS_SUPER_ADMIN_KEY } from "src/config";
import { type AppEnv } from "src/types";

export const Public = () => SetMetadata(IS_PUBLIC_KEY, true);
export const Roles = (...roles: string[]) => SetMetadata(ROLES_KEY, roles);
export const Environment = (...envs: AppEnv[]) => SetMetadata(ENVIRONMENT_KEY, envs);
export const SuperAdmin = () => SetMetadata(IS_SUPER_ADMIN_KEY, true);
export const User = createParamDecorator(
  (data: string | undefined, ctx: ExecutionContext) => {
    const request = ctx.switchToHttp().getRequest();
    return data ? request.currentUser?.[data] : request.currentUser;
  },
);
```

## Guard Registration Order (CRITICAL)

```ts
{ provide: APP_GUARD, useClass: ThrottlerBehindProxyGuard },  // 1. Rate limit
{ provide: APP_GUARD, useClass: EnvGuard },                    // 2. Environment
{ provide: APP_GUARD, useClass: AuthGuard },                   // 3. JWT auth
{ provide: APP_GUARD, useClass: RolesGuard },                  // 4. Roles
```

## Environment Guard — `src/guards/env.guard.ts`

Returns **404** (not 403) outside allowed environments — route appears not to exist.

```ts
import { Injectable, CanActivate, ExecutionContext, NotFoundException } from "@nestjs/common";
import { Reflector } from "@nestjs/core";
import { ConfigService } from "@nestjs/config";
import { ENVIRONMENT_KEY } from "src/config";
import { ErrorCodes } from "src/exceptions/error-codes";
import { type AppEnv } from "src/types";

@Injectable()
export class EnvGuard implements CanActivate {
  constructor(private reflector: Reflector, private configService: ConfigService) {}

  canActivate(context: ExecutionContext): boolean {
    const allowedEnvs = this.reflector.getAllAndOverride<AppEnv[]>(ENVIRONMENT_KEY, [
      context.getHandler(), context.getClass(),
    ]);
    if (!allowedEnvs || allowedEnvs.length === 0) return true;

    const currentEnv = this.configService.get<string>("NODE_ENV");
    if (!allowedEnvs.includes(currentEnv as AppEnv)) {
      throw new NotFoundException({ code: ErrorCodes.ROUTE_NOT_FOUND });
    }
    return true;
  }
}
```

## Auth Guard — `src/guards/auth.guard.ts`

After user lookup, writes userId into ALS store for logger correlation.

```ts
import { Injectable, CanActivate, ExecutionContext, UnauthorizedException, Logger } from "@nestjs/common";
import { Reflector } from "@nestjs/core";
import { IS_PUBLIC_KEY } from "src/config";
import { PrismaService } from "src/prisma/prisma.service";
import { CommonUtilsService } from "src/utils/utils.service";
import { ErrorCodes } from "src/exceptions/error-codes";
import { requestContextStorage } from "src/localStorage/request-storage";

@Injectable()
export class AuthGuard implements CanActivate {
  private readonly logger = new Logger(AuthGuard.name);

  constructor(
    private reflector: Reflector,
    private prisma: PrismaService,
    private commonUtils: CommonUtilsService,
  ) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const isPublic = this.reflector.getAllAndOverride<boolean>(IS_PUBLIC_KEY, [
      context.getHandler(), context.getClass(),
    ]);
    if (isPublic) return true;

    const request = context.switchToHttp().getRequest();
    const authHeader = request.headers.authorization;
    if (!authHeader?.startsWith("Bearer ")) {
      throw new UnauthorizedException({ code: ErrorCodes.UNAUTHORIZED });
    }

    const token = authHeader.split(" ")[1];
    if (token === process.env.API_BYPASS_KEY) return true;

    try {
      const payload = await this.commonUtils.verifyCognitoToken(token);
      const user = await this.prisma.users.findFirst({
        where: { cognitoId: payload.sub },
      });

      if (!user) throw new UnauthorizedException({ code: ErrorCodes.UNAUTHORIZED });
      if (["BANNED", "NOT_ACTIVE", "DELETED"].includes(user.accountStatus)) {
        throw new UnauthorizedException({ code: ErrorCodes.ACCOUNT_SUSPENDED });
      }

      // Attach user to request for @User() decorator
      request.currentUser = user;

      // Write userId into ALS store so every subsequent log line
      // in this request automatically includes the authenticated user
      const store = requestContextStorage.getStore();
      if (store) {
        store.userId = user.id;
      }

      return true;
    } catch (error) {
      if (error instanceof UnauthorizedException) throw error;
      throw new UnauthorizedException({ code: ErrorCodes.UNAUTHORIZED });
    }
  }
}
```

## Roles Guard — `src/guards/roles.guard.ts`

```ts
import { Injectable, CanActivate, ExecutionContext, UnauthorizedException } from "@nestjs/common";
import { Reflector } from "@nestjs/core";
import { ROLES_KEY, IS_SUPER_ADMIN_KEY } from "src/config";
import { ErrorCodes } from "src/exceptions/error-codes";

@Injectable()
export class RolesGuard implements CanActivate {
  constructor(private reflector: Reflector) {}

  canActivate(context: ExecutionContext): boolean {
    const isSuperAdmin = this.reflector.getAllAndOverride<boolean>(IS_SUPER_ADMIN_KEY, [
      context.getHandler(), context.getClass(),
    ]);
    if (isSuperAdmin) {
      const { currentUser } = context.switchToHttp().getRequest();
      if (currentUser?.userType !== "SUPER_ADMIN") {
        throw new UnauthorizedException({ code: ErrorCodes.UNAUTHORIZED });
      }
      return true;
    }

    const requiredRoles = this.reflector.getAllAndOverride<string[]>(ROLES_KEY, [
      context.getHandler(), context.getClass(),
    ]);
    if (!requiredRoles || requiredRoles.length === 0) return true;

    const { currentUser } = context.switchToHttp().getRequest();
    return requiredRoles.some((role) => currentUser?.userType === role);
  }
}
```

## Throttler Guard — `src/guards/throttler.guard.ts`

```ts
@Injectable()
export class ThrottlerBehindProxyGuard extends ThrottlerGuard {
  protected getTracker(req: Record<string, any>): Promise<string> {
    return Promise.resolve(req.ips?.length ? req.ips[0] : req.ip);
  }
}
```

## Tenant Scoping Pattern

```ts
const adminId = currentUser.userType === "ADMIN"
  ? currentUser.id
  : (currentUser.adminId as string);
```

Identical in every project. Every service method, every query.

## Cron Leader Pattern

```ts
@Cron("*/5 * * * *")
async scheduledTask() {
  if (this.configService.get("IS_CRON_LEADER") !== "true") return;
}
```
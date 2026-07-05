# Module Patterns — Domain Module Scaffolding

## Module Structure

```
<name>/
├── <name>.module.ts
├── <name>.controller.ts
├── <name>.service.ts
├── dto/
│   └── index.dto.ts            # Zod schemas + z.infer types in ONE file
└── entities/
    └── <name>.entity.ts        # Placeholder or hand-rolled types
```

## DTOs — `dto/index.dto.ts`

All schemas in ONE file. NEVER class-validator — Zod only.

```ts
import { z } from "zod";

/*
 ** Post Dtos
 */
export const createEntitySchema = z.object({
  title: z.string().min(1).max(200),
  // ... domain fields
});

/*
 ** Get Dtos
 */
export const getEntitiesSchema = z.object({
  search: z.string().optional(),
  page: z.coerce.number().int().positive().optional(),
  limit: z.coerce.number().int().positive().optional(),
});

/*
 ** Patch Dtos
 */
export const updateEntitySchema = z
  .object({
    title: z.string().min(1).max(200).optional(),
    // ... optional domain fields
  })
  .refine((data) => Object.keys(data).length > 0, {
    message: "At least one field must be provided",
  });

export type CreateEntityDto = z.infer<typeof createEntitySchema>;
export type GetEntitiesDto = z.infer<typeof getEntitiesSchema>;
export type UpdateEntityDto = z.infer<typeof updateEntitySchema>;
```

Rules:
- `z.coerce.number()` for query params (arrive as strings)
- `z.coerce.boolean()` for boolean query params
- Import types with `type` keyword
- Update schema always has `.refine()` requiring at least one field

## Controller — Thin, Decorated

Use the user's defined role names in `@Roles()`.
Use `UserType` enum from `src/prisma/generated/prisma/enums`.

```ts
@Controller("entities")
export class EntityController {
  private readonly logger = new Logger(EntityController.name);
  constructor(private readonly entityService: EntityService) {}

  // Write operations — restricted to roles with write access
  @Roles(UserType.<WRITE_ROLE_1>, UserType.<WRITE_ROLE_2>)
  @Post()
  @UsePipes(new ZodValidationPipe(createEntitySchema))
  create(@User() currentUser: Users, @Body() dto: CreateEntityDto) {
    this.logger.log("create", { userId: currentUser.id });
    return this.entityService.create(currentUser, dto);
  }

  // Read operations — all authenticated roles (or subset)
  @Roles(UserType.<ALL_ROLES>)
  @Get()
  @UsePipes(new ZodValidationPipe(getEntitiesSchema))
  findAll(@User() currentUser: Users, @Query() query: GetEntitiesDto) {
    return this.entityService.findAll(currentUser, query);
  }

  // When using @Param AND @Body — apply pipe to @Body only
  @Roles(UserType.<WRITE_ROLE_1>, UserType.<WRITE_ROLE_2>)
  @Patch(":id")
  update(
    @User() currentUser: Users,
    @Param("id", ParseUUIDPipe) id: string,
    @Body(new ZodValidationPipe(updateEntitySchema)) dto: UpdateEntityDto,
  ) {
    return this.entityService.update(currentUser, id, dto);
  }
}
```

Rules:
- Controllers are THIN — validate, extract, delegate only
- `@UsePipes()` for body-only; `@Body(pipe)` when also using `@Param`
- `ParseUUIDPipe` on all `:id` params
- `@User()` to get authenticated user — never from body/query

## Service — Tenant-Scoped CRUD




```ts
@Injectable()
export class EntityService {
  private readonly logger = new Logger(EntityService.name);
  constructor(private readonly prisma: PrismaService) {}

  async create(currentUser: Users, dto: CreateEntityDto) {
    // Derive tenant scope — EVERY method starts with this
    const adminId = currentUser.userType === "ADMIN"
      ? currentUser.id : (currentUser.adminId as string);

    const result = await this.prisma.$transaction(async (tx) => {
      const entity = await tx.entity.create({
        data: { ...dto, adminId, createdById: currentUser.id },
      });

      // AppLogs — ALWAYS for create/update/delete
      await tx.appLogs.create({
        data: {
          entityType: "ENTITIES",
          entityId: entity.id,
          entityName: entity.title,
          actionType: "CREATED",
          performedById: currentUser.id,
          createdAtUTC: new Date(),
        },
      });
      return entity;
    });

    // Notification AFTER transaction (if needed)
    return result;
  }

  async findAll(currentUser: Users, query: GetEntitiesDto) {
    const adminId = currentUser.userType === "ADMIN"
      ? currentUser.id : (currentUser.adminId as string);

    const page = query.page || 1;
    const limit = query.limit || 10;
    const skip = (page - 1) * limit;
    const where: any = { adminId };

    if (query.search) {
      where.OR = [
        { title: { contains: query.search, mode: "insensitive" } },
      ];
    }

    // Standard pagination shape — copy exactly
    const [data, totalCount] = await this.prisma.$transaction([
      this.prisma.entity.findMany({
        where, skip, take: limit,
        orderBy: { createdAt: "desc" },
        include: { createdBy: { select: { id: true, firstName: true, lastName: true } } },
      }),
      this.prisma.entity.count({ where }),
    ]);

    const totalPages = Math.ceil(totalCount / limit);
    return {
      data, totalCount, totalPages,
      currentPage: page, pageSize: limit,
      hasNextPage: page < totalPages,
      hasPreviousPage: page > 1,
    };
  }

  async findOne(currentUser: Users, id: string) {
    const adminId = currentUser.userType === "ADMIN"
      ? currentUser.id : (currentUser.adminId as string);

    const entity = await this.prisma.entity.findFirst({
      where: { id, adminId },  // compound — defense-in-depth
    });
    if (!entity) {
      throw new NotFoundException({ code: ErrorCodes.ENTITY_NOT_FOUND });
    }
    return entity;
  }

  async update(currentUser: Users, id: string, dto: UpdateEntityDto) {
    await this.findOne(currentUser, id);
    const adminId = currentUser.userType === "ADMIN"
      ? currentUser.id : (currentUser.adminId as string);

    return this.prisma.$transaction(async (tx) => {
      const updated = await tx.entity.update({
        where: { id, adminId }, data: dto,
      });
      await tx.appLogs.create({
        data: {
          entityType: "ENTITIES", entityId: updated.id,
          entityName: updated.title, actionType: "UPDATED",
          performedById: currentUser.id, createdAtUTC: new Date(),
        },
      });
      return updated;
    });
  }

  async remove(currentUser: Users, id: string) {
    const entity = await this.findOne(currentUser, id);
    const adminId = currentUser.userType === "ADMIN"
      ? currentUser.id : (currentUser.adminId as string);

    await this.prisma.$transaction(async (tx) => {
      await tx.entity.delete({ where: { id, adminId } });
      await tx.appLogs.create({
        data: {
          entityType: "ENTITIES", entityId: entity.id,
          entityName: entity.title, actionType: "DELETED",
          performedById: currentUser.id, createdAtUTC: new Date(),
        },
      });
    });
    return { id };
  }
}
```

## Module File

```ts
@Module({
  imports: [/* QueueServiceModule if notifications needed */],
  controllers: [EntityController],
  providers: [EntityService],
})
export class EntityModule {}
```

Add to `src/app.module.ts` imports.

## Error Codes Per Module

Update BOTH files (TypeScript enforces this):

```ts
// error-codes.ts
ENTITY_NOT_FOUND: "ENTITY_NOT_FOUND",

// error-registries.ts
[ErrorCodes.ENTITY_NOT_FOUND]: {
  httpStatus: HttpStatus.NOT_FOUND,
  code: ErrorCodes.ENTITY_NOT_FOUND,
  message: "Entity not found",
},
```

## Prisma Model (tenant-scoped)

```prisma
model Entity {
  id          String   @id @default(uuid()) @db.Uuid
  adminId     String   @db.Uuid
  admin       Users    @relation("EntityAdmin", fields: [adminId], references: [id], onDelete: Cascade)
  createdById String   @db.Uuid
  createdBy   Users    @relation("EntityCreatedBy", fields: [createdById], references: [id], onDelete: Cascade)

  // domain fields here

  createdAt   DateTime @default(now())
  updatedAt   DateTime @updatedAt

  @@index([adminId, createdAt])
}
```


Add back-relations on Users model. Extend LogEntityType enum.

## Comment Policy (mandatory)

Every function, method, conditional, query, and business logic line must have a comment.
A non-developer must understand any service file. Specifically:

- Every service method: comment block (what it does, receives, returns)
- Every Prisma query: inline comment (what data, why)
- Every conditional: comment (which business rule)
- Every transaction: comment (what atomicity protects)
- Every AppLogs write: comment (what event is audited)
- Every SQS call: comment (who gets notified, why)

## Block Check on Replies (mandatory for threaded comments)

When a user replies to a comment, check blocks between the current user
and BOTH the post author AND the parent comment author. Move parent
validation BEFORE the block check so parentAuthorId is available:

```ts
// 1. Validate parent comment exists + is top-level
// 2. Block check: currentUser ↔ post.authorId
// 3. Block check: currentUser ↔ parentComment.userId (if replying)
// 4. Create comment
```

Without step 3, a blocked user can reply to someone who blocked them.

## Shared Blocked-User-Set Helper

The pattern of building excluded user IDs from BlockedUsers appears in
Posts, Comments, Reactions, SavedPosts — anywhere content is filtered.
Extract into a shared helper to avoid duplication:

```ts
// In UtilsService or a dedicated BlockService (@Global)
async buildExcludedUserSet(currentUserId: string): Promise<Set<string>> {
  const blocks = await this.prisma.blockedUsers.findMany({
    where: { OR: [{ blockerId: currentUserId }, { blockedId: currentUserId }] },
    select: { blockerId: true, blockedId: true },
  });
  const excluded = new Set<string>();
  for (const block of blocks) {
    excluded.add(block.blockerId);
    excluded.add(block.blockedId);
  }
  excluded.delete(currentUserId);
  return excluded;
}
```

Every module that filters by blocks should call this helper instead of
duplicating the query + set-building logic.
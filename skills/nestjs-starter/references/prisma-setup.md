# Prisma Model Patterns — Vigisea

## Standard Tenant-Scoped Model Shape

Every domain model follows this exact pattern:

```prisma
model <EntityName> {
  id        String   @id @default(uuid()) @db.Uuid

  // Tenant owner — the admin user that owns this vessel
  adminId   String   @db.Uuid
  admin     Users    @relation("<EntityName>Admin", fields: [adminId], references: [id], onDelete: Cascade)

  // Who created this record (admin or officer)
  createdById String @db.Uuid
  createdBy   Users  @relation("<EntityName>CreatedBy", fields: [createdById], references: [id], onDelete: Cascade)

  // --- Domain fields go here ---

  createdAt DateTime @default(now())
  updatedAt DateTime @updatedAt

  // Standard tenant-scoped listing index
  @@index([adminId, createdAt])
}
```

## Back-Relations on Users

For every new model, add back-relations on the `Users` model:

```prisma
// In the Users model block:
owned<EntityName>    <EntityName>[] @relation("<EntityName>Admin")
created<EntityName>  <EntityName>[] @relation("<EntityName>CreatedBy")
```

Follow the naming pattern from existing back-relations:
- `ownedRoutes` / `createdRoutes`
- `ownedAnnouncements` / `createdAnnouncements`

## Enums

Place new enums near existing enums at the bottom of `schema.prisma`:

```prisma
enum <EntityName>Status {
  ACTIVE
  INACTIVE
  // etc.
}
```

## Extending Existing Enums

When the feature involves notifications, add to `NotificationType`:
```prisma
enum NotificationType {
  // ... existing values ...
  <ENTITY>_CREATED    // new
}
```

Always extend `LogEntityType` for AppLogs:
```prisma
enum LogEntityType {
  // ... existing values ...
  <ENTITY_NAME>   // new — use uppercase plural matching the model name
}
```

## Date Fields

- Use `DateTime @default(now())` for timestamps
- Use `DateTime? @db.Timestamptz` for optional timezone-aware dates
- Use `DateTime @db.Date` for calendar-date-only fields (stored as UTC midnight)
- Never use `String` to store dates

## Indexes

Minimum: `@@index([adminId, createdAt])` for the standard listing query.

Add more indexes based on common query patterns:
- If filtering by status: `@@index([adminId, status])`
- If filtering by date range: `@@index([adminId, expiresAt])`
- If unique constraints needed: `@@unique([adminId, someField])`

## Migration

After schema changes:
```bash
npx prisma validate          # Check schema syntax
npm run migrate:local:dev    # Generate + apply migration locally
npx prisma generate          # Regenerate the Prisma client
```

Migration folder name convention: `YYYYMMDDHHMMSS_<snake_case_description>`
Example: `20260608120000_add_announcements_module`
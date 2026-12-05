-- The cockpit belongs to a workspace instead of a person (decision 0419, superseding 0104's rule
-- on ownership). Every cockpit row a person owned moves to their personal workspace, the one
-- ensurePersonalOrganization makes for them (`personal-<user id>`), so nothing is lost; a shared
-- workspace starts with an empty cockpit.
ALTER TABLE "cockpit_tags" DROP CONSTRAINT "cockpit_tags_name_unique";--> statement-breakpoint
ALTER TABLE "cockpit_tasks" DROP CONSTRAINT "cockpit_tasks_number_unique";--> statement-breakpoint
ALTER TABLE "cockpit_images" DROP CONSTRAINT "cockpit_images_user_id_users_id_fk";--> statement-breakpoint
ALTER TABLE "cockpit_inbox_items" DROP CONSTRAINT "cockpit_inbox_items_user_id_users_id_fk";--> statement-breakpoint
ALTER TABLE "cockpit_notes" DROP CONSTRAINT "cockpit_notes_user_id_users_id_fk";--> statement-breakpoint
ALTER TABLE "cockpit_tags" DROP CONSTRAINT "cockpit_tags_user_id_users_id_fk";--> statement-breakpoint
ALTER TABLE "cockpit_tasks" DROP CONSTRAINT "cockpit_tasks_user_id_users_id_fk";--> statement-breakpoint
DROP INDEX "cockpit_images_user_idx";--> statement-breakpoint
DROP INDEX "cockpit_inbox_items_user_idx";--> statement-breakpoint
DROP INDEX "cockpit_notes_user_idx";--> statement-breakpoint
DROP INDEX "cockpit_tasks_user_idx";--> statement-breakpoint
ALTER TABLE "cockpit_images" ADD COLUMN "organization_id" text;--> statement-breakpoint
ALTER TABLE "cockpit_inbox_items" ADD COLUMN "organization_id" text;--> statement-breakpoint
ALTER TABLE "cockpit_notes" ADD COLUMN "organization_id" text;--> statement-breakpoint
ALTER TABLE "cockpit_tags" ADD COLUMN "organization_id" text;--> statement-breakpoint
ALTER TABLE "cockpit_tasks" ADD COLUMN "organization_id" text;--> statement-breakpoint
INSERT INTO "organizations" ("id", "name", "slug", "created_at", "updated_at")
SELECT 'personal-' || "id", "name" || chr(39) || 's organization', 'personal-' || "id", now(), now()
FROM "users"
WHERE 'personal-' || "id" NOT IN (SELECT "id" FROM "organizations");--> statement-breakpoint
UPDATE "cockpit_images" SET "organization_id" = 'personal-' || "user_id";--> statement-breakpoint
UPDATE "cockpit_inbox_items" SET "organization_id" = 'personal-' || "user_id";--> statement-breakpoint
UPDATE "cockpit_notes" SET "organization_id" = 'personal-' || "user_id";--> statement-breakpoint
UPDATE "cockpit_tags" SET "organization_id" = 'personal-' || "user_id";--> statement-breakpoint
UPDATE "cockpit_tasks" SET "organization_id" = 'personal-' || "user_id";--> statement-breakpoint
ALTER TABLE "cockpit_images" ALTER COLUMN "organization_id" SET NOT NULL;--> statement-breakpoint
ALTER TABLE "cockpit_inbox_items" ALTER COLUMN "organization_id" SET NOT NULL;--> statement-breakpoint
ALTER TABLE "cockpit_notes" ALTER COLUMN "organization_id" SET NOT NULL;--> statement-breakpoint
ALTER TABLE "cockpit_tags" ALTER COLUMN "organization_id" SET NOT NULL;--> statement-breakpoint
ALTER TABLE "cockpit_tasks" ALTER COLUMN "organization_id" SET NOT NULL;--> statement-breakpoint
ALTER TABLE "cockpit_images" ADD CONSTRAINT "cockpit_images_organization_id_organizations_id_fk" FOREIGN KEY ("organization_id") REFERENCES "public"."organizations"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "cockpit_inbox_items" ADD CONSTRAINT "cockpit_inbox_items_organization_id_organizations_id_fk" FOREIGN KEY ("organization_id") REFERENCES "public"."organizations"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "cockpit_notes" ADD CONSTRAINT "cockpit_notes_organization_id_organizations_id_fk" FOREIGN KEY ("organization_id") REFERENCES "public"."organizations"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "cockpit_tags" ADD CONSTRAINT "cockpit_tags_organization_id_organizations_id_fk" FOREIGN KEY ("organization_id") REFERENCES "public"."organizations"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "cockpit_tasks" ADD CONSTRAINT "cockpit_tasks_organization_id_organizations_id_fk" FOREIGN KEY ("organization_id") REFERENCES "public"."organizations"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
CREATE INDEX "cockpit_images_organization_idx" ON "cockpit_images" USING btree ("organization_id");--> statement-breakpoint
CREATE INDEX "cockpit_inbox_items_organization_idx" ON "cockpit_inbox_items" USING btree ("organization_id","created_at");--> statement-breakpoint
CREATE INDEX "cockpit_notes_organization_idx" ON "cockpit_notes" USING btree ("organization_id","updated_at");--> statement-breakpoint
CREATE INDEX "cockpit_tasks_organization_idx" ON "cockpit_tasks" USING btree ("organization_id","status","position");--> statement-breakpoint
ALTER TABLE "cockpit_images" DROP COLUMN "user_id";--> statement-breakpoint
ALTER TABLE "cockpit_inbox_items" DROP COLUMN "user_id";--> statement-breakpoint
ALTER TABLE "cockpit_notes" DROP COLUMN "user_id";--> statement-breakpoint
ALTER TABLE "cockpit_tags" DROP COLUMN "user_id";--> statement-breakpoint
ALTER TABLE "cockpit_tasks" DROP COLUMN "user_id";--> statement-breakpoint
ALTER TABLE "cockpit_tags" ADD CONSTRAINT "cockpit_tags_name_unique" UNIQUE("organization_id","name");--> statement-breakpoint
ALTER TABLE "cockpit_tasks" ADD CONSTRAINT "cockpit_tasks_number_unique" UNIQUE("organization_id","number");
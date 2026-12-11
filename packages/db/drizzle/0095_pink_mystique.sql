ALTER TABLE "projects" ADD COLUMN "compaction_mode" text;--> statement-breakpoint
ALTER TABLE "projects" ADD COLUMN "compaction_after_tokens" integer;--> statement-breakpoint
ALTER TABLE "user_settings" ADD COLUMN "compaction_mode" text DEFAULT 'auto' NOT NULL;--> statement-breakpoint
ALTER TABLE "user_settings" ADD COLUMN "compaction_after_tokens" integer;
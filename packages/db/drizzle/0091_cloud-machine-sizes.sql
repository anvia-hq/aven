ALTER TABLE "cloud_sandboxes" ADD COLUMN "size_id" text;--> statement-breakpoint
ALTER TABLE "cloud_sandboxes" ADD COLUMN "vcpus" integer;--> statement-breakpoint
ALTER TABLE "cloud_sandboxes" ADD COLUMN "memory_mib" integer;--> statement-breakpoint
ALTER TABLE "cloud_sandboxes" ADD COLUMN "disk_mib" integer;--> statement-breakpoint
ALTER TABLE "projects" ADD COLUMN "sandbox_size" text;
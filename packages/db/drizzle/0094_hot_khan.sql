ALTER TABLE "providers" ADD COLUMN "wire_protocol" text;--> statement-breakpoint
ALTER TABLE "providers" ADD COLUMN "catalog_vendor" text;--> statement-breakpoint
ALTER TABLE "providers" ADD COLUMN "custom_models" jsonb;
-- 010_provider_categories.sql
-- Expand integration_connections.category CHECK constraint for Finance & Payments providers

ALTER TABLE integration_connections DROP CONSTRAINT IF EXISTS integration_connections_category_check;
ALTER TABLE integration_connections
    ADD CONSTRAINT integration_connections_category_check
    CHECK (category IN ('messaging', 'email', 'storage', 'crm', 'website', 'finance', 'ai'));

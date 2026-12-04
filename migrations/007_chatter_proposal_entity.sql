-- 007_chatter_proposal_entity.sql
-- Allow 'proposal' in chatter_messages and scheduled_activities CHECK constraints on live upgraded DBs

ALTER TABLE chatter_messages DROP CONSTRAINT IF EXISTS chatter_messages_entity_type_check;
ALTER TABLE chatter_messages
    ADD CONSTRAINT chatter_messages_entity_type_check
    CHECK (entity_type IN ('lead', 'proposal', 'client', 'contract', 'project', 'deliverable', 'invoice', 'vendor', 'support_ticket'));

ALTER TABLE scheduled_activities DROP CONSTRAINT IF EXISTS scheduled_activities_entity_type_check;
ALTER TABLE scheduled_activities
    ADD CONSTRAINT scheduled_activities_entity_type_check
    CHECK (entity_type IN ('lead', 'proposal', 'client', 'contract', 'project', 'deliverable', 'invoice', 'vendor', 'support_ticket'));

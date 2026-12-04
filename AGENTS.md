# AGENTS.md — StoryZenic Digital ERP

Follow `CLAUDE.md` as the primary project context.

## Agent Rules
1. Never commit `.env`, secrets, or real client credentials.
2. Never use ORMs; write parameterized `psycopg` SQL queries with `%s` placeholders.
3. Preserve all existing comments and docstrings unrelated to your changes.
4. Keep `PROGRESS.md` and `DECISIONS.md` updated at every stage exit gate.
5. Every money-moving endpoint must validate CSRF, check RBAC server-side, verify `SUM(debit) == SUM(credit)` in base currency (BDT) and transaction currency, and write an `audit_log` entry inside the same DB transaction.
6. Every stage exit gate must pass `pytest` 100% before moving to the next stage.

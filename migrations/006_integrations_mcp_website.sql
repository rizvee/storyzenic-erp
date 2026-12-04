-- 006_integrations_mcp_website.sql
-- StoryZenic Digital ERP: Encrypted Integration Hub, Plugins, Native MCP Server & Website Studio CMS

CREATE TABLE integration_connections (
    id SERIAL PRIMARY KEY,
    provider TEXT NOT NULL UNIQUE,
    display_name TEXT NOT NULL,
    category TEXT NOT NULL CHECK (category IN ('messaging', 'email', 'storage', 'crm', 'website', 'finance', 'ai')),
    is_enabled BOOLEAN NOT NULL DEFAULT FALSE,
    sandbox_mode BOOLEAN NOT NULL DEFAULT TRUE,
    config_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    credentials_encrypted TEXT NOT NULL DEFAULT '',
    secret_hint TEXT NOT NULL DEFAULT '',
    last_health_status TEXT NOT NULL DEFAULT 'untested',
    last_health_message TEXT NOT NULL DEFAULT '',
    last_checked_at TIMESTAMPTZ,
    updated_by INTEGER REFERENCES users(id),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE telegram_user_links (
    id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL UNIQUE REFERENCES users(id) ON DELETE CASCADE,
    telegram_user_id TEXT NOT NULL UNIQUE,
    telegram_username TEXT NOT NULL DEFAULT '',
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE custom_plugins (
    id SERIAL PRIMARY KEY,
    plugin_key TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    handler_name TEXT NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    permissions TEXT[] NOT NULL DEFAULT '{}',
    config_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    is_enabled BOOLEAN NOT NULL DEFAULT FALSE,
    created_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE plugin_executions (
    id BIGSERIAL PRIMARY KEY,
    plugin_id INTEGER NOT NULL REFERENCES custom_plugins(id) ON DELETE CASCADE,
    triggered_by INTEGER REFERENCES users(id),
    status TEXT NOT NULL CHECK (status IN ('ok', 'blocked', 'error')),
    input_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    output_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE mcp_tokens (
    id SERIAL PRIMARY KEY,
    label TEXT NOT NULL,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    token_prefix TEXT NOT NULL,
    token_hash TEXT NOT NULL UNIQUE,
    allowed_tools TEXT[] NOT NULL DEFAULT '{}',
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    last_used_at TIMESTAMPTZ,
    expires_at TIMESTAMPTZ,
    created_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE website_settings (
    id INTEGER PRIMARY KEY DEFAULT 1 CHECK (id = 1),
    hero_eyebrow TEXT NOT NULL DEFAULT 'GLOBAL POST-PRODUCTION STUDIO',
    hero_headline TEXT NOT NULL,
    hero_subheadline TEXT NOT NULL,
    primary_cta_label TEXT NOT NULL DEFAULT 'Book a Discovery Call',
    primary_cta_url TEXT NOT NULL DEFAULT '/contact',
    announcement_banner TEXT NOT NULL DEFAULT '',
    default_theme TEXT NOT NULL DEFAULT 'dark' CHECK (default_theme IN ('dark', 'light')),
    contact_email TEXT NOT NULL DEFAULT 'hello@storyzenic.com',
    social_links_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    seo_title TEXT NOT NULL DEFAULT 'StoryZenic Digital — Creator & Brand Video Editing Studio',
    seo_description TEXT NOT NULL DEFAULT '',
    og_image_url TEXT NOT NULL DEFAULT '',
    studio_metrics_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    updated_by INTEGER REFERENCES users(id),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE website_projects (
    id SERIAL PRIMARY KEY,
    slug TEXT NOT NULL UNIQUE,
    title TEXT NOT NULL,
    category TEXT NOT NULL CHECK (category IN ('long-form', 'short-form', 'ai-motion', 'motion-graphics', 'thumbnails')),
    editorial_label TEXT NOT NULL DEFAULT '',
    channel_name TEXT NOT NULL DEFAULT '',
    channel_handle TEXT NOT NULL DEFAULT '',
    channel_url TEXT NOT NULL DEFAULT '',
    subscribers TEXT NOT NULL DEFAULT '',
    views_label TEXT NOT NULL DEFAULT '',
    video_provider TEXT NOT NULL DEFAULT 'youtube',
    video_id TEXT NOT NULL DEFAULT '',
    video_url TEXT NOT NULL DEFAULT '',
    thumbnail_url TEXT NOT NULL DEFAULT '',
    aspect_ratio TEXT NOT NULL DEFAULT '16:9',
    duration TEXT NOT NULL DEFAULT '',
    summary TEXT NOT NULL DEFAULT '',
    metrics_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    is_featured BOOLEAN NOT NULL DEFAULT FALSE,
    sort_order INTEGER NOT NULL DEFAULT 100,
    status TEXT NOT NULL DEFAULT 'published' CHECK (status IN ('draft', 'published')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE website_creators (
    id SERIAL PRIMARY KEY,
    name TEXT NOT NULL,
    handle TEXT NOT NULL UNIQUE,
    channel_url TEXT NOT NULL DEFAULT '',
    avatar_url TEXT NOT NULL DEFAULT '',
    metric TEXT NOT NULL DEFAULT '',
    metric_label TEXT NOT NULL DEFAULT 'Subscribers',
    niche TEXT NOT NULL DEFAULT '',
    summary TEXT NOT NULL DEFAULT '',
    thumbnail_url TEXT NOT NULL DEFAULT '',
    video_url TEXT NOT NULL DEFAULT '',
    is_anonymous BOOLEAN NOT NULL DEFAULT FALSE,
    sort_order INTEGER NOT NULL DEFAULT 100,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE website_services (
    id SERIAL PRIMARY KEY,
    slug TEXT NOT NULL UNIQUE,
    title TEXT NOT NULL,
    tagline TEXT NOT NULL DEFAULT '',
    price_label TEXT NOT NULL DEFAULT '',
    turnaround_label TEXT NOT NULL DEFAULT '',
    features_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    cta_label TEXT NOT NULL DEFAULT 'Book a Call',
    cta_href TEXT NOT NULL DEFAULT '/contact',
    is_featured BOOLEAN NOT NULL DEFAULT FALSE,
    sort_order INTEGER NOT NULL DEFAULT 100,
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE website_testimonials (
    id SERIAL PRIMARY KEY,
    author_name TEXT NOT NULL,
    author_role TEXT NOT NULL DEFAULT '',
    company_or_channel TEXT NOT NULL DEFAULT '',
    quote TEXT NOT NULL,
    metric_badge TEXT NOT NULL DEFAULT '',
    avatar_url TEXT NOT NULL DEFAULT '',
    is_featured BOOLEAN NOT NULL DEFAULT TRUE,
    sort_order INTEGER NOT NULL DEFAULT 100,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE website_submissions (
    id SERIAL PRIMARY KEY,
    name TEXT NOT NULL,
    email TEXT NOT NULL,
    project_type TEXT NOT NULL DEFAULT '',
    brief TEXT NOT NULL,
    reference_url TEXT NOT NULL DEFAULT '',
    timeline TEXT NOT NULL DEFAULT '',
    budget TEXT NOT NULL DEFAULT '',
    attribution_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    status TEXT NOT NULL DEFAULT 'new' CHECK (status IN ('new', 'converted', 'archived')),
    converted_lead_id INTEGER REFERENCES leads(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

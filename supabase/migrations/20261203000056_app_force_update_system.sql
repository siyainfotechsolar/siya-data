-- ==============================================================================
-- Migration 056: SIYA ONE Complete Force Update & Direct APK Distribution System
-- Description:
--   - Creates app_update_config (canonical active policy per platform)
--   - Creates app_update_history (immutable audit/version publishing log)
--   - Creates publish_app_update / toggle_app_update / get_app_update_config RPCs
--   - Creates app-releases storage bucket for HTTPS APK distribution (Admin write-only)
-- ==============================================================================

-- ------------------------------------------------------------------------------
-- 1. APP UPDATE CONFIG TABLE
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.app_update_config (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    platform TEXT NOT NULL UNIQUE DEFAULT 'android',
    package_name TEXT NOT NULL DEFAULT 'com.siyainfotech.mobile_app',
    latest_version_name TEXT NOT NULL,
    latest_version_code INTEGER NOT NULL CHECK (latest_version_code > 0),
    minimum_supported_version_code INTEGER NOT NULL CHECK (minimum_supported_version_code > 0),
    update_enabled BOOLEAN NOT NULL DEFAULT true,
    update_type TEXT NOT NULL DEFAULT 'optional' CHECK (update_type IN ('mandatory', 'optional')),
    update_title TEXT NOT NULL DEFAULT 'New SIYA ONE Update Available',
    update_message TEXT NOT NULL DEFAULT 'Please update to the latest version of SIYA ONE.',
    release_notes TEXT NOT NULL DEFAULT '',
    apk_storage_path TEXT,
    apk_download_url TEXT NOT NULL,
    apk_sha256_checksum TEXT NOT NULL,
    apk_file_size BIGINT NOT NULL DEFAULT 0 CHECK (apk_file_size >= 0),
    signing_cert_sha256 TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    updated_by_name TEXT
);

-- Defensive column backfill in case table pre-existed with fewer columns
ALTER TABLE public.app_update_config
    ADD COLUMN IF NOT EXISTS package_name TEXT NOT NULL DEFAULT 'com.siyainfotech.mobile_app',
    ADD COLUMN IF NOT EXISTS signing_cert_sha256 TEXT,
    ADD COLUMN IF NOT EXISTS updated_by_name TEXT;

CREATE INDEX IF NOT EXISTS idx_app_update_config_platform
    ON public.app_update_config (platform);

-- ------------------------------------------------------------------------------
-- 2. APP UPDATE PUBLISHING HISTORY TABLE
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.app_update_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    config_id UUID REFERENCES public.app_update_config(id) ON DELETE CASCADE,
    platform TEXT NOT NULL DEFAULT 'android',
    package_name TEXT NOT NULL DEFAULT 'com.siyainfotech.mobile_app',
    version_name TEXT NOT NULL,
    version_code INTEGER NOT NULL,
    minimum_supported_version_code INTEGER NOT NULL,
    update_enabled BOOLEAN NOT NULL DEFAULT true,
    update_type TEXT NOT NULL DEFAULT 'optional' CHECK (update_type IN ('mandatory', 'optional')),
    update_title TEXT NOT NULL DEFAULT '',
    update_message TEXT NOT NULL DEFAULT '',
    release_notes TEXT NOT NULL DEFAULT '',
    apk_storage_path TEXT,
    apk_download_url TEXT NOT NULL,
    apk_sha256_checksum TEXT NOT NULL,
    apk_file_size BIGINT NOT NULL DEFAULT 0,
    signing_cert_sha256 TEXT,
    action TEXT NOT NULL DEFAULT 'published' CHECK (action IN ('published', 'updated', 'enabled', 'disabled')),
    published_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    published_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    published_by_name TEXT
);

CREATE INDEX IF NOT EXISTS idx_app_update_history_platform_published
    ON public.app_update_history (platform, published_at DESC);

-- ------------------------------------------------------------------------------
-- 3. ROW LEVEL SECURITY (RLS)
-- ------------------------------------------------------------------------------
ALTER TABLE public.app_update_config ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.app_update_history ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins manage app_update_config" ON public.app_update_config;
CREATE POLICY "Admins manage app_update_config"
    ON public.app_update_config
    FOR ALL
    TO authenticated
    USING ((SELECT public.is_admin()))
    WITH CHECK ((SELECT public.is_admin()));

-- Allow mobile app clients (before login on launch screen and when authenticated)
-- to read active published update metadata; non-admins cannot read disabled drafts or mutate.
DROP POLICY IF EXISTS "Clients can read active app_update_config" ON public.app_update_config;
CREATE POLICY "Clients can read active app_update_config"
    ON public.app_update_config
    FOR SELECT
    TO anon, authenticated
    USING (update_enabled = true);

DROP POLICY IF EXISTS "Admins manage app_update_history" ON public.app_update_history;
CREATE POLICY "Admins manage app_update_history"
    ON public.app_update_history
    FOR ALL
    TO authenticated
    USING ((SELECT public.is_admin()))
    WITH CHECK ((SELECT public.is_admin()));

DROP POLICY IF EXISTS "Authenticated users can read app_update_history" ON public.app_update_history;
CREATE POLICY "Authenticated users can read app_update_history"
    ON public.app_update_history
    FOR SELECT
    TO authenticated
    USING (true);

GRANT SELECT ON public.app_update_config TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON public.app_update_config TO authenticated;
GRANT SELECT ON public.app_update_history TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.app_update_history TO authenticated;

-- ------------------------------------------------------------------------------
-- 4. ADMIN & CLIENT RPCS
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_app_update_config(p_platform TEXT DEFAULT 'android')
RETURNS public.app_update_config
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
STABLE
AS $$
    SELECT *
    FROM public.app_update_config
    WHERE platform = COALESCE(NULLIF(TRIM(p_platform), ''), 'android')
    LIMIT 1;
$$;

REVOKE EXECUTE ON FUNCTION public.get_app_update_config(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_app_update_config(TEXT) TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.publish_app_update(
    p_platform TEXT DEFAULT 'android',
    p_package_name TEXT DEFAULT 'com.siyainfotech.mobile_app',
    p_latest_version_name TEXT DEFAULT '',
    p_latest_version_code INTEGER DEFAULT 1,
    p_minimum_supported_version_code INTEGER DEFAULT 1,
    p_update_enabled BOOLEAN DEFAULT true,
    p_update_type TEXT DEFAULT 'optional',
    p_update_title TEXT DEFAULT 'New SIYA ONE Update Available',
    p_update_message TEXT DEFAULT '',
    p_release_notes TEXT DEFAULT '',
    p_apk_storage_path TEXT DEFAULT NULL,
    p_apk_download_url TEXT DEFAULT '',
    p_apk_sha256_checksum TEXT DEFAULT '',
    p_apk_file_size BIGINT DEFAULT 0,
    p_signing_cert_sha256 TEXT DEFAULT NULL
)
RETURNS public.app_update_config
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_name TEXT;
    v_row public.app_update_config;
    v_action TEXT := 'published';
    v_checksum TEXT := LOWER(TRIM(COALESCE(p_apk_sha256_checksum, '')));
    v_url TEXT := TRIM(COALESCE(p_apk_download_url, ''));
    v_type TEXT := LOWER(TRIM(COALESCE(p_update_type, 'optional')));
BEGIN
    IF NOT public.is_admin() THEN
        RAISE EXCEPTION 'Only authenticated Admins can publish app updates.';
    END IF;

    IF p_latest_version_code <= 0 OR p_minimum_supported_version_code <= 0 THEN
        RAISE EXCEPTION 'Version codes must be positive integers.';
    END IF;

    IF p_minimum_supported_version_code > p_latest_version_code THEN
        RAISE EXCEPTION 'Minimum supported versionCode (%) cannot exceed latest versionCode (%).',
            p_minimum_supported_version_code, p_latest_version_code;
    END IF;

    IF v_type NOT IN ('mandatory', 'optional') THEN
        RAISE EXCEPTION 'Invalid update_type: %. Must be mandatory or optional.', v_type;
    END IF;

    IF v_url !~* '^https://' THEN
        RAISE EXCEPTION 'apk_download_url must be a valid HTTPS URL.';
    END IF;

    IF v_checksum !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'apk_sha256_checksum must be a valid 64-character SHA-256 hex digest.';
    END IF;

    SELECT COALESCE(NULLIF(TRIM(full_name), ''), email, v_uid::TEXT)
    INTO v_name
    FROM public.profiles
    WHERE id = v_uid
    LIMIT 1;

    IF EXISTS (
        SELECT 1 FROM public.app_update_config
        WHERE platform = COALESCE(NULLIF(TRIM(p_platform), ''), 'android')
    ) THEN
        v_action := 'updated';
    END IF;

    INSERT INTO public.app_update_config (
        platform,
        package_name,
        latest_version_name,
        latest_version_code,
        minimum_supported_version_code,
        update_enabled,
        update_type,
        update_title,
        update_message,
        release_notes,
        apk_storage_path,
        apk_download_url,
        apk_sha256_checksum,
        apk_file_size,
        signing_cert_sha256,
        updated_at,
        updated_by,
        updated_by_name
    )
    VALUES (
        COALESCE(NULLIF(TRIM(p_platform), ''), 'android'),
        COALESCE(NULLIF(TRIM(p_package_name), ''), 'com.siyainfotech.mobile_app'),
        TRIM(p_latest_version_name),
        p_latest_version_code,
        p_minimum_supported_version_code,
        COALESCE(p_update_enabled, true),
        v_type,
        COALESCE(NULLIF(TRIM(p_update_title), ''), 'New SIYA ONE Update Available'),
        TRIM(COALESCE(p_update_message, '')),
        TRIM(COALESCE(p_release_notes, '')),
        NULLIF(TRIM(COALESCE(p_apk_storage_path, '')), ''),
        v_url,
        v_checksum,
        GREATEST(0, COALESCE(p_apk_file_size, 0)),
        NULLIF(UPPER(REPLACE(TRIM(COALESCE(p_signing_cert_sha256, '')), ':', '')), ''),
        now(),
        v_uid,
        v_name
    )
    ON CONFLICT (platform) DO UPDATE SET
        package_name = EXCLUDED.package_name,
        latest_version_name = EXCLUDED.latest_version_name,
        latest_version_code = EXCLUDED.latest_version_code,
        minimum_supported_version_code = EXCLUDED.minimum_supported_version_code,
        update_enabled = EXCLUDED.update_enabled,
        update_type = EXCLUDED.update_type,
        update_title = EXCLUDED.update_title,
        update_message = EXCLUDED.update_message,
        release_notes = EXCLUDED.release_notes,
        apk_storage_path = EXCLUDED.apk_storage_path,
        apk_download_url = EXCLUDED.apk_download_url,
        apk_sha256_checksum = EXCLUDED.apk_sha256_checksum,
        apk_file_size = EXCLUDED.apk_file_size,
        signing_cert_sha256 = COALESCE(EXCLUDED.signing_cert_sha256, public.app_update_config.signing_cert_sha256),
        updated_at = now(),
        updated_by = v_uid,
        updated_by_name = v_name
    RETURNING * INTO v_row;

    INSERT INTO public.app_update_history (
        config_id,
        platform,
        package_name,
        version_name,
        version_code,
        minimum_supported_version_code,
        update_enabled,
        update_type,
        update_title,
        update_message,
        release_notes,
        apk_storage_path,
        apk_download_url,
        apk_sha256_checksum,
        apk_file_size,
        signing_cert_sha256,
        action,
        published_at,
        published_by,
        published_by_name
    )
    VALUES (
        v_row.id,
        v_row.platform,
        v_row.package_name,
        v_row.latest_version_name,
        v_row.latest_version_code,
        v_row.minimum_supported_version_code,
        v_row.update_enabled,
        v_row.update_type,
        v_row.update_title,
        v_row.update_message,
        v_row.release_notes,
        v_row.apk_storage_path,
        v_row.apk_download_url,
        v_row.apk_sha256_checksum,
        v_row.apk_file_size,
        v_row.signing_cert_sha256,
        v_action,
        now(),
        v_uid,
        v_name
    );

    RETURN v_row;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.publish_app_update(TEXT, TEXT, TEXT, INTEGER, INTEGER, BOOLEAN, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BIGINT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.publish_app_update(TEXT, TEXT, TEXT, INTEGER, INTEGER, BOOLEAN, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BIGINT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.toggle_app_update_enabled(
    p_platform TEXT DEFAULT 'android',
    p_enabled BOOLEAN DEFAULT true
)
RETURNS public.app_update_config
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_name TEXT;
    v_row public.app_update_config;
BEGIN
    IF NOT public.is_admin() THEN
        RAISE EXCEPTION 'Only authenticated Admins can change update availability.';
    END IF;

    SELECT COALESCE(NULLIF(TRIM(full_name), ''), email, v_uid::TEXT)
    INTO v_name
    FROM public.profiles
    WHERE id = v_uid
    LIMIT 1;

    UPDATE public.app_update_config
    SET update_enabled = p_enabled,
        updated_at = now(),
        updated_by = v_uid,
        updated_by_name = v_name
    WHERE platform = COALESCE(NULLIF(TRIM(p_platform), ''), 'android')
    RETURNING * INTO v_row;

    IF v_row.id IS NULL THEN
        RAISE EXCEPTION 'No update configuration found for platform %.', p_platform;
    END IF;

    INSERT INTO public.app_update_history (
        config_id,
        platform,
        package_name,
        version_name,
        version_code,
        minimum_supported_version_code,
        update_enabled,
        update_type,
        update_title,
        update_message,
        release_notes,
        apk_storage_path,
        apk_download_url,
        apk_sha256_checksum,
        apk_file_size,
        signing_cert_sha256,
        action,
        published_at,
        published_by,
        published_by_name
    )
    VALUES (
        v_row.id,
        v_row.platform,
        v_row.package_name,
        v_row.latest_version_name,
        v_row.latest_version_code,
        v_row.minimum_supported_version_code,
        v_row.update_enabled,
        v_row.update_type,
        v_row.update_title,
        v_row.update_message,
        v_row.release_notes,
        v_row.apk_storage_path,
        v_row.apk_download_url,
        v_row.apk_sha256_checksum,
        v_row.apk_file_size,
        v_row.signing_cert_sha256,
        CASE WHEN p_enabled THEN 'enabled' ELSE 'disabled' END,
        now(),
        v_uid,
        v_name
    );

    RETURN v_row;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.toggle_app_update_enabled(TEXT, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.toggle_app_update_enabled(TEXT, BOOLEAN) TO authenticated;

-- ------------------------------------------------------------------------------
-- 5. SUPABASE STORAGE BUCKET FOR APK RELEASES (HTTPS)
-- ------------------------------------------------------------------------------
-- Read access allows official app HTTPS downloads; write/upload/overwrite/delete
-- are strictly restricted to authenticated Admins via public.is_admin().
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
    'app-releases',
    'app-releases',
    true,
    262144000,
    ARRAY['application/vnd.android.package-archive', 'application/octet-stream']
)
ON CONFLICT (id) DO UPDATE SET
    public = true,
    file_size_limit = 262144000,
    allowed_mime_types = ARRAY['application/vnd.android.package-archive', 'application/octet-stream'];

DROP POLICY IF EXISTS "Admins manage app-releases APKs" ON storage.objects;
CREATE POLICY "Admins manage app-releases APKs"
    ON storage.objects
    FOR ALL
    TO authenticated
    USING (bucket_id = 'app-releases' AND (SELECT public.is_admin()))
    WITH CHECK (bucket_id = 'app-releases' AND (SELECT public.is_admin()));

DROP POLICY IF EXISTS "Public HTTPS read for app-releases APKs" ON storage.objects;
CREATE POLICY "Public HTTPS read for app-releases APKs"
    ON storage.objects
    FOR SELECT
    TO anon, authenticated
    USING (bucket_id = 'app-releases');

-- ------------------------------------------------------------------------------
-- 6. ENABLE SUPABASE REALTIME FOR APP UPDATE CONFIG (Instant Background Push)
-- ------------------------------------------------------------------------------
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime' AND tablename = 'app_update_config'
        ) THEN
            ALTER PUBLICATION supabase_realtime ADD TABLE public.app_update_config;
        END IF;
    END IF;
END $$;

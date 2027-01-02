-- =============================================================================
-- Migration 116: Customer Site GPS Location Capture & Sharing
-- =============================================================================
-- Extends existing public.consumer_records with optional site GPS columns:
--   - site_latitude, site_longitude
--   - site_gps_accuracy_meters, site_gps_source ('gps' | 'manual')
--   - site_gps_captured_at, site_gps_captured_by, site_gps_captured_by_name
-- Adds coordinate validity constraint & partial index for fast lookups.
-- =============================================================================

ALTER TABLE public.consumer_records
  ADD COLUMN IF NOT EXISTS site_latitude double precision,
  ADD COLUMN IF NOT EXISTS site_longitude double precision,
  ADD COLUMN IF NOT EXISTS site_gps_accuracy_meters double precision,
  ADD COLUMN IF NOT EXISTS site_gps_source text,
  ADD COLUMN IF NOT EXISTS site_gps_captured_at timestamptz,
  ADD COLUMN IF NOT EXISTS site_gps_captured_by uuid REFERENCES auth.users(id),
  ADD COLUMN IF NOT EXISTS site_gps_captured_by_name text;

ALTER TABLE public.consumer_records
  DROP CONSTRAINT IF EXISTS chk_consumer_site_gps_range;

ALTER TABLE public.consumer_records
  ADD CONSTRAINT chk_consumer_site_gps_range CHECK (
    (site_latitude IS NULL AND site_longitude IS NULL)
    OR (
      site_latitude BETWEEN -90 AND 90
      AND site_longitude BETWEEN -180 AND 180
      AND NOT (site_latitude = 0 AND site_longitude = 0)
    )
  );

CREATE INDEX IF NOT EXISTS idx_consumer_records_site_gps
  ON public.consumer_records (id)
  WHERE deleted = false
    AND is_merged = false
    AND site_latitude IS NOT NULL
    AND site_longitude IS NOT NULL;

NOTIFY pgrst, 'reload schema';

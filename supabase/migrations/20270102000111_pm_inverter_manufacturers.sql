-- =============================================================================
-- Migration 111: PM Surya Ghar Inverter Manufacturers Master + Add Company Option
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.pm_inverter_manufacturers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  normalized_name text GENERATED ALWAYS AS (
    upper(regexp_replace(btrim(name), '\s+', '', 'g'))
  ) STORED,
  is_active boolean NOT NULL DEFAULT true,
  created_by uuid REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT chk_pm_inv_mfg_nonempty CHECK (btrim(name) <> '')
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_pm_inv_mfg_norm_name
  ON public.pm_inverter_manufacturers (normalized_name)
  WHERE is_active = true AND btrim(normalized_name) <> '';

ALTER TABLE public.pm_inverter_manufacturers ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "PM Inverter manufacturers select" ON public.pm_inverter_manufacturers;
DROP POLICY IF EXISTS "PM Inverter manufacturers insert" ON public.pm_inverter_manufacturers;
DROP POLICY IF EXISTS "PM Inverter manufacturers update" ON public.pm_inverter_manufacturers;

CREATE POLICY "PM Inverter manufacturers select"
  ON public.pm_inverter_manufacturers FOR SELECT
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_sales_person())
    )
  );

CREATE POLICY "PM Inverter manufacturers insert"
  ON public.pm_inverter_manufacturers FOR INSERT
  TO authenticated
  WITH CHECK ((SELECT public.can_manage_pm_inverter()));

CREATE POLICY "PM Inverter manufacturers update"
  ON public.pm_inverter_manufacturers FOR UPDATE
  TO authenticated
  USING ((SELECT public.can_manage_pm_inverter()))
  WITH CHECK ((SELECT public.can_manage_pm_inverter()));

GRANT SELECT, INSERT, UPDATE ON public.pm_inverter_manufacturers TO authenticated;
REVOKE ALL ON public.pm_inverter_manufacturers FROM anon;

INSERT INTO public.pm_inverter_manufacturers (name)
VALUES
  ('Polycab'),
  ('Servotech'),
  ('Fujiyama'),
  ('V-Sole'),
  ('Cathode'),
  ('Waaree'),
  ('Xwatt')
ON CONFLICT (normalized_name) WHERE (is_active = true AND btrim(normalized_name) <> '') DO NOTHING;

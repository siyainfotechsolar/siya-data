-- ==============================================================================
-- Migration 130: Lock Already-Uploaded Inverter Records Except for Admin
-- ==============================================================================
-- Rule:
--   1. Data Collectors, Staff, and Sub Vendors can INSERT Inverter Data once
--      for a customer (when no active inverter record exists yet).
--   2. Once Photo & Serial No are saved in `pm_inverter_records`, non-Admins
--      cannot re-update/overwrite it (the Inverter section locks so only GPS
--      can be collected/updated).
--   3. Only Admin can UPDATE or DELETE invalid serial number entries.
-- ==============================================================================

DROP POLICY IF EXISTS "PM Inverter update by Admin and Staff" ON public.pm_inverter_records;

CREATE POLICY "PM Inverter update by Admin only"
  ON public.pm_inverter_records
  FOR UPDATE
  TO authenticated
  USING ((SELECT public.is_admin()))
  WITH CHECK ((SELECT public.is_admin()));

NOTIFY pgrst, 'reload schema';

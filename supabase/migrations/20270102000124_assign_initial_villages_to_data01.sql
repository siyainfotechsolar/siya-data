-- ==============================================================================
-- Migration 124: Seed Initial Active Villages for data01 (Only If None Assigned)
-- ==============================================================================
-- Ensures the default Data Collector login (data01) can immediately access the
-- active villages right after updating, while respecting any custom assignments
-- Admin makes later in Data Collector Management.
-- ==============================================================================

INSERT INTO public.data_collector_village_access (user_id, village_id)
SELECT p.id, v.id
FROM public.profiles p
CROSS JOIN public.villages v
WHERE p.employee_id = 'data01'
  AND p.role = 'inverter_data'
  AND v.is_active = true
  AND NOT EXISTS (
    SELECT 1
    FROM public.data_collector_village_access existing
    WHERE existing.user_id = p.id
  )
ON CONFLICT (user_id, village_id) DO NOTHING;

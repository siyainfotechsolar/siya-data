-- =============================================================================
-- Migration 108: Backfill zero total_customer_site_amount on vendor_site_assignments
-- =============================================================================
UPDATE public.vendor_site_assignments vsa
SET total_customer_site_amount = COALESCE(
      NULLIF(vsa.quotation_total_amount, 0),
      NULLIF((SELECT cr.total_amount FROM public.consumer_records cr WHERE cr.id = vsa.customer_id), 0),
      0
    ),
    updated_at = NOW()
WHERE COALESCE(vsa.total_customer_site_amount, 0) = 0
  AND (
    COALESCE(vsa.quotation_total_amount, 0) > 0
    OR EXISTS (
      SELECT 1 FROM public.consumer_records cr
      WHERE cr.id = vsa.customer_id AND COALESCE(cr.total_amount, 0) > 0
    )
  );

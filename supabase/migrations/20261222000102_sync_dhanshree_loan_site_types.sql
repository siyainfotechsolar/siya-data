-- ============================================================================
-- Migration: 20261222000102_sync_dhanshree_loan_site_types.sql
-- Purpose:
--   Synchronize vendor_site_assignments.payment_type ('Bank Loan Customer') and
--   loan_status where linked consumer_records have loan_required = 'Yes' or
--   loan credits already recorded (without modifying any financial totals).
-- ============================================================================

UPDATE public.vendor_site_assignments vsa
SET
    payment_type = 'Bank Loan Customer',
    loan_status = CASE
        WHEN COALESCE(vsa.total_loan_credited, 0) > 0
             AND COALESCE(cr.total_amount, 0) > 0
             AND vsa.total_loan_credited >= ROUND(cr.total_amount * 0.90, 2) THEN 'Fully Credited'
        WHEN COALESCE(vsa.total_loan_credited, 0) > 0 THEN 'Partially Credited'
        ELSE 'Applied'
    END,
    updated_at = now()
FROM public.consumer_records cr
WHERE cr.id = vsa.customer_id
  AND LOWER(COALESCE(vsa.status, '')) <> 'cancelled'
  AND LOWER(COALESCE(vsa.payment_type, '')) NOT LIKE '%loan%'
  AND (
      LOWER(COALESCE(cr.loan_required, '')) = 'yes'
      OR COALESCE(vsa.total_loan_credited, 0) > 0
  );

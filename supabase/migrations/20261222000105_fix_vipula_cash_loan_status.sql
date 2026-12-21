-- ============================================================================
-- Migration: 20261222000105_fix_vipula_cash_loan_status.sql
-- Purpose:
--   Fix stale consumer_records.loan_status = 'Initiated' on Cash Customer
--   Vipula Ganesh Khairnar (096601042638, loan_required = 'No') so
--   Dhanshree Solar accurately counts 8 Bank Loan + 3 Cash Customer sites.
-- ============================================================================

UPDATE public.consumer_records
SET loan_status = 'Not Required',
    updated_at = timezone('utc'::text, now())
WHERE id = '03eba5ab-6484-4251-94bc-54b89dc76016'
  AND consumer_no = '096601042638'
  AND LOWER(COALESCE(loan_required, 'no')) = 'no'
  AND LOWER(COALESCE(loan_status, '')) = 'initiated';

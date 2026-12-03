-- ============================================================================
-- Migration: 20261203000058_sub_vendor_quotation_app_wide_sync.sql
-- Purpose:   App-wide automatic database sync whenever a site's quotation or
--            customer site amount is edited in Sub-Vendor, Customer Master, or
--            Customer Quotations.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.fn_sync_quotation_across_app()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_total NUMERIC(12, 2);
  v_taxable NUMERIC(12, 2);
  v_gst NUMERIC(12, 2);
  v_is_loan BOOLEAN;
  v_expected_loan NUMERIC(12, 2);
  v_remaining_10 NUMERIC(12, 2);
BEGIN
  IF pg_trigger_depth() > 1 THEN
    RETURN NEW;
  END IF;

  IF TG_TABLE_NAME = 'vendor_site_assignments' THEN
    v_total := GREATEST(
      0,
      COALESCE(NEW.quotation_total_amount, NEW.total_customer_site_amount, 0)
    );
    v_is_loan := LOWER(COALESCE(NEW.payment_type, 'cash')) LIKE '%loan%';
    v_expected_loan := CASE WHEN v_is_loan THEN ROUND(v_total * 0.90, 2) ELSE 0 END;
    v_remaining_10 := CASE WHEN v_is_loan THEN ROUND(v_total - v_expected_loan, 2) ELSE 0 END;

    -- Keep statutory 70:30 Taxable & GST aligned when total changes
    v_gst := ROUND(
      (v_total * 0.70 * 5.0 / 105.0) + (v_total * 0.30 * 18.0 / 118.0),
      2
    );
    v_taxable := ROUND(v_total - v_gst, 2);

    IF NEW.customer_id IS NOT NULL AND v_total > 0 THEN
      UPDATE public.consumer_records cr
      SET
        total_amount = v_total,
        pending_amount = GREATEST(0, v_total - COALESCE(NEW.customer_paid_amount, 0)),
        payment_status = CASE
          WHEN GREATEST(0, v_total - COALESCE(NEW.customer_paid_amount, 0)) <= 0.01 THEN 'Paid'
          WHEN COALESCE(NEW.customer_paid_amount, 0) > 0.01 THEN 'Partial'
          ELSE 'Pending'
        END,
        loan_required = CASE WHEN v_is_loan THEN 'Yes' ELSE 'No' END,
        loan_sanctioned_amount = COALESCE(NEW.loan_sanctioned_amount, cr.loan_sanctioned_amount),
        updated_at = NOW()
      WHERE cr.id = NEW.customer_id;

      UPDATE public.customer_quotations cq
      SET
        grand_total = v_total,
        total_system_cost = COALESCE(NULLIF(NEW.quotation_taxable_amount, 0), v_taxable),
        gst_amount = COALESCE(NULLIF(NEW.quotation_gst_amount, 0), v_gst),
        bank_loan_amount = v_expected_loan,
        customer_contribution = CASE WHEN v_is_loan THEN v_remaining_10 ELSE v_total END,
        quotation_no = COALESCE(NULLIF(NEW.ref_quotation_no, ''), cq.quotation_no)
      WHERE cq.customer_id = NEW.customer_id
         OR (NULLIF(NEW.consumer_no, '') IS NOT NULL AND cq.consumer_no = NEW.consumer_no);
    END IF;

    -- Keep unapproved draft settlements aligned
    UPDATE public.vendor_settlements vs
    SET
      total_quotation = v_total,
      expected_loan_amount = v_expected_loan,
      loan_difference_amount = v_remaining_10,
      taxable_revenue = v_taxable,
      output_gst_liability = v_gst,
      goods_taxable_70 = ROUND((v_total * 0.70) - (v_total * 0.70 * 5.0 / 105.0), 2),
      goods_gst_5 = ROUND(v_total * 0.70 * 5.0 / 105.0, 2),
      services_taxable_30 = ROUND((v_total * 0.30) - (v_total * 0.30 * 18.0 / 118.0), 2),
      services_gst_18 = ROUND(v_total * 0.30 * 18.0 / 118.0, 2),
      updated_at = NOW()
    WHERE vs.assignment_id = NEW.id
      AND COALESCE(vs.is_approved, FALSE) = FALSE;

  ELSIF TG_TABLE_NAME = 'consumer_records' THEN
    v_total := GREATEST(0, COALESCE(NEW.total_amount, 0));
    IF v_total > 0 THEN
      v_gst := ROUND(
        (v_total * 0.70 * 5.0 / 105.0) + (v_total * 0.30 * 18.0 / 118.0),
        2
      );
      v_taxable := ROUND(v_total - v_gst, 2);

      UPDATE public.vendor_site_assignments vsa
      SET
        quotation_total_amount = v_total,
        total_customer_site_amount = v_total,
        quotation_taxable_amount = v_taxable,
        quotation_gst_amount = v_gst,
        expected_loan_amount = CASE
          WHEN LOWER(COALESCE(vsa.payment_type, 'cash')) LIKE '%loan%'
            THEN ROUND(v_total * 0.90, 2)
          ELSE 0
        END,
        remaining_10_percent = CASE
          WHEN LOWER(COALESCE(vsa.payment_type, 'cash')) LIKE '%loan%'
            THEN ROUND(v_total - ROUND(v_total * 0.90, 2), 2)
          ELSE 0
        END,
        customer_outstanding = GREATEST(0, v_total - COALESCE(vsa.customer_paid_amount, 0)),
        customer_payment_status = CASE
          WHEN GREATEST(0, v_total - COALESCE(vsa.customer_paid_amount, 0)) <= 0.01 THEN 'Paid'
          WHEN COALESCE(vsa.customer_paid_amount, 0) > 0.01 THEN 'Partial'
          ELSE 'Pending'
        END,
        updated_at = NOW()
      WHERE vsa.customer_id = NEW.id;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_quotation_from_assignment ON public.vendor_site_assignments;
CREATE TRIGGER trg_sync_quotation_from_assignment
AFTER UPDATE OF quotation_total_amount, total_customer_site_amount, quotation_taxable_amount,
  quotation_gst_amount, ref_quotation_no, payment_type, loan_sanctioned_amount
ON public.vendor_site_assignments
FOR EACH ROW
EXECUTE FUNCTION public.fn_sync_quotation_across_app();

DROP TRIGGER IF EXISTS trg_sync_quotation_from_consumer ON public.consumer_records;
CREATE TRIGGER trg_sync_quotation_from_consumer
AFTER UPDATE OF total_amount
ON public.consumer_records
FOR EACH ROW
WHEN (OLD.total_amount IS DISTINCT FROM NEW.total_amount)
EXECUTE FUNCTION public.fn_sync_quotation_across_app();

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND tablename = 'consumer_records'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.consumer_records;
  END IF;
EXCEPTION WHEN OTHERS THEN
  NULL;
END $$;

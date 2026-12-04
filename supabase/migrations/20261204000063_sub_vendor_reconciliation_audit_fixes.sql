-- ============================================================================
-- Migration: 20261204000063_sub_vendor_reconciliation_audit_fixes.sql
-- Purpose:
--   1. Fix fn_sync_quotation_across_app() column references on
--      vendor_site_assignments (replace non-existent customer_paid_amount and
--      consumer_no with total_customer_received and consumer_records lookup).
--   2. Harden get_sub_vendor_central_reconciliation():
--      - Exclude Cancelled & RECEIPT_ACK rows in vmt_agg
--      - Include quotation_total_amount in GREATEST(...) site quotation total
--      - Deduplicate mirrored reference_id / outward_number in direct_ledger_agg
--   3. Allow re-entering UTR on uq_vendor_customer_payments_ref once a previous
--      payment has been Rejected or Cancelled.
--   4. Allow sub-vendors RLS read access to 'Collected' vendor_gst_recoveries
--      matching Approved/Collected engine rules.
-- ============================================================================

-- 1. Fix fn_sync_quotation_across_app() trigger function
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
  v_received NUMERIC(12, 2);
  v_consumer_no TEXT;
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
    v_received := GREATEST(0, COALESCE(NEW.total_customer_received, 0));

    -- Statutory 70:30 Taxable & GST (paise-rounded per bucket, then summed)
    v_gst := ROUND(
      ROUND(v_total * 0.70 * 5.0 / 105.0, 2) + ROUND(v_total * 0.30 * 18.0 / 118.0, 2),
      2
    );
    v_taxable := ROUND(v_total - v_gst, 2);

    IF NEW.customer_id IS NOT NULL AND v_total > 0 THEN
      SELECT cr.consumer_no INTO v_consumer_no
      FROM public.consumer_records cr
      WHERE cr.id = NEW.customer_id;

      UPDATE public.consumer_records cr
      SET
        total_amount = v_total,
        pending_amount = GREATEST(0, v_total - GREATEST(COALESCE(cr.paid_amount, 0), v_received)),
        payment_status = CASE
          WHEN GREATEST(0, v_total - GREATEST(COALESCE(cr.paid_amount, 0), v_received)) <= 0.01 THEN 'Paid'
          WHEN GREATEST(COALESCE(cr.paid_amount, 0), v_received) > 0.01 THEN 'Partial'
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
         OR (NULLIF(v_consumer_no, '') IS NOT NULL AND cq.consumer_no = v_consumer_no);
    END IF;

    UPDATE public.vendor_settlements vs
    SET
      total_quotation = v_total,
      expected_loan_amount = v_expected_loan,
      loan_difference_amount = v_remaining_10,
      taxable_revenue = v_taxable,
      output_gst_liability = v_gst,
      goods_taxable_70 = ROUND(ROUND(v_total * 0.70, 2) - ROUND(v_total * 0.70 * 5.0 / 105.0, 2), 2),
      goods_gst_5 = ROUND(v_total * 0.70 * 5.0 / 105.0, 2),
      services_taxable_30 = ROUND(ROUND(v_total * 0.30, 2) - ROUND(v_total * 0.30 * 18.0 / 118.0, 2), 2),
      services_gst_18 = ROUND(v_total * 0.30 * 18.0 / 118.0, 2),
      updated_at = NOW()
    WHERE vs.assignment_id = NEW.id
      AND COALESCE(vs.is_approved, FALSE) = FALSE;

  ELSIF TG_TABLE_NAME = 'consumer_records' THEN
    v_total := GREATEST(0, COALESCE(NEW.total_amount, 0));
    IF v_total > 0 THEN
      v_gst := ROUND(
        ROUND(v_total * 0.70 * 5.0 / 105.0, 2) + ROUND(v_total * 0.30 * 18.0 / 118.0, 2),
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
        customer_outstanding = GREATEST(
          0,
          v_total - GREATEST(COALESCE(vsa.total_customer_received, 0), COALESCE(NEW.paid_amount, 0))
        ),
        customer_payment_status = CASE
          WHEN GREATEST(
            0,
            v_total - GREATEST(COALESCE(vsa.total_customer_received, 0), COALESCE(NEW.paid_amount, 0))
          ) <= 0.01 THEN 'Paid'
          WHEN GREATEST(COALESCE(vsa.total_customer_received, 0), COALESCE(NEW.paid_amount, 0)) > 0.01 THEN 'Partial'
          ELSE 'Pending'
        END,
        updated_at = NOW()
      WHERE vsa.customer_id = NEW.id;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

-- 2. Harden get_sub_vendor_central_reconciliation()
DROP FUNCTION IF EXISTS public.get_sub_vendor_central_reconciliation(TEXT);
DROP FUNCTION IF EXISTS public.get_sub_vendor_central_reconciliation(UUID);
CREATE OR REPLACE FUNCTION public.get_sub_vendor_central_reconciliation(
    p_vendor_id UUID DEFAULT NULL
)
RETURNS TABLE (
    vendor_id                       TEXT,
    vendor_name                     TEXT,
    vendor_code                     TEXT,
    site_count                      BIGINT,
    total_site_quotation            NUMERIC(14, 2),
    total_customer_collection       NUMERIC(14, 2),
    total_loan_credited             NUMERIC(14, 2),
    total_site_material_cost        NUMERIC(14, 2),
    total_unallocated_outward_cost  NUMERIC(14, 2),
    total_direct_vendor_payments    NUMERIC(14, 2),
    total_direct_advances_given     NUMERIC(14, 2),
    total_direct_advance_refunds    NUMERIC(14, 2),
    total_vendor_payouts            NUMERIC(14, 2),
    total_siya_charges              NUMERIC(14, 2),
    total_other_expenses            NUMERIC(14, 2),
    material_receivable_balance     NUMERIC(14, 2),
    advance_balance                 NUMERIC(14, 2),
    ledger_total_credit             NUMERIC(14, 2),
    ledger_total_debit              NUMERIC(14, 2),
    ledger_net_balance              NUMERIC(14, 2)
)
LANGUAGE sql
STABLE
SECURITY INVOKER
AS $$
    WITH site_agg AS (
        SELECT
            vsa.vendor_id,
            COUNT(*) FILTER (WHERE COALESCE(vsa.status, 'Assigned') <> 'Cancelled') AS site_count,
            COALESCE(SUM(CASE WHEN COALESCE(vsa.status, 'Assigned') <> 'Cancelled'
                THEN GREATEST(
                    COALESCE(vsa.quotation_total_amount, 0.00),
                    COALESCE(vsa.total_customer_site_amount, 0.00),
                    COALESCE(cr.total_amount, 0.00)
                )
                ELSE 0.00 END), 0.00) AS total_site_quotation,
            COALESCE(SUM(CASE WHEN COALESCE(vsa.status, 'Assigned') <> 'Cancelled'
                THEN GREATEST(COALESCE(vsa.total_customer_received, 0.00), COALESCE(cr.paid_amount, 0.00))
                ELSE 0.00 END), 0.00) AS total_customer_collection,
            COALESCE(SUM(CASE WHEN COALESCE(vsa.status, 'Assigned') <> 'Cancelled'
                THEN COALESCE(vsa.total_loan_credited, 0.00) ELSE 0.00 END), 0.00) AS total_loan_credited,
            COALESCE(SUM(CASE WHEN COALESCE(vsa.status, 'Assigned') <> 'Cancelled'
                THEN COALESCE(vsa.vendor_charges, 0.00) ELSE 0.00 END), 0.00) AS total_siya_charges,
            COALESCE(SUM(CASE WHEN COALESCE(vsa.status, 'Assigned') <> 'Cancelled'
                THEN COALESCE(vsa.other_expenses, 0.00) ELSE 0.00 END), 0.00) AS total_other_expenses
        FROM public.vendor_site_assignments vsa
        LEFT JOIN public.consumer_records cr ON cr.id = vsa.customer_id
        GROUP BY vsa.vendor_id
    ),
    vmt_agg AS (
        SELECT
            t.vendor_id,
            COALESCE(SUM(t.signed_amount), 0.00) AS total_site_material_cost
        FROM (
            SELECT
                vmt.vendor_id,
                CASE
                    WHEN UPPER(COALESCE(vmt.transaction_type, 'ISSUE')) = 'RETURN' THEN -COALESCE(vmt.total_amount, 0.00)
                    ELSE COALESCE(vmt.total_amount, 0.00)
                END AS signed_amount
            FROM public.vendor_material_transactions vmt
            WHERE COALESCE(vmt.status, 'Active') <> 'Cancelled'
              AND UPPER(COALESCE(vmt.transaction_type, 'ISSUE')) IN ('ISSUE', 'RETURN')
              AND UPPER(COALESCE(vmt.entry_kind, '')) <> 'RECEIPT_ACK'
            UNION ALL
            SELECT
                mo.vendor_id,
                COALESCE(mo.total_value, 0.00) AS signed_amount
            FROM public.sub_vendor_material_outwards mo
            WHERE COALESCE(mo.status, 'Active') = 'Active'
              AND mo.assignment_id IS NOT NULL
        ) t
        GROUP BY t.vendor_id
    ),
    mo_agg AS (
        SELECT
            mo.vendor_id,
            COALESCE(SUM(CASE WHEN COALESCE(mo.status, 'Active') = 'Active' AND mo.assignment_id IS NULL THEN COALESCE(mo.total_value, 0.00) ELSE 0.00 END), 0.00) AS total_unallocated_outward_cost
        FROM public.sub_vendor_material_outwards mo
        GROUP BY mo.vendor_id
    ),
    direct_ledger_agg AS (
        SELECT
            l.vendor_id,
            COALESCE(SUM(CASE WHEN l.status = 'Active' AND UPPER(l.transaction_type) = 'MATERIAL_PAYMENT' THEN GREATEST(l.credit_amount, l.debit_amount) ELSE 0.00 END), 0.00) AS total_direct_vendor_payments,
            COALESCE(SUM(CASE WHEN l.status = 'Active' AND UPPER(l.transaction_type) = 'ADVANCE_GIVEN'    THEN GREATEST(l.debit_amount, l.credit_amount) ELSE 0.00 END), 0.00) AS total_direct_advances_given,
            COALESCE(SUM(CASE WHEN l.status = 'Active' AND UPPER(l.transaction_type) = 'ADVANCE_REFUND'   THEN GREATEST(l.credit_amount, l.debit_amount) ELSE 0.00 END), 0.00) AS total_direct_advance_refunds
        FROM public.sub_vendor_account_ledger l
        WHERE COALESCE(l.id::TEXT, '') NOT LIKE 'cp_%'
          AND COALESCE(l.id::TEXT, '') NOT LIKE 'cpt_%'
          AND COALESCE(l.id::TEXT, '') NOT LIKE 'a_coll_%'
          AND COALESCE(l.id::TEXT, '') NOT LIKE 'vp_%'
          AND COALESCE(l.id::TEXT, '') NOT LIKE 'vmt_%'
          AND COALESCE(l.id::TEXT, '') NOT LIKE 'mo_%'
          AND NOT EXISTS (
              SELECT 1 FROM public.sub_vendor_material_outwards mo
              WHERE mo.id = l.reference_id
                 OR (UPPER(COALESCE(l.transaction_type, '')) = 'MATERIAL_OUTWARD'
                     AND mo.vendor_id = l.vendor_id
                     AND NULLIF(TRIM(mo.outward_number), '') IS NOT NULL
                     AND UPPER(TRIM(mo.outward_number)) = UPPER(TRIM(COALESCE(l.reference_number, ''))))
          )
          AND NOT EXISTS (SELECT 1 FROM public.vendor_material_transactions vmt WHERE vmt.id = l.reference_id)
          AND NOT EXISTS (SELECT 1 FROM public.vendor_customer_payments vcp WHERE vcp.id = l.reference_id)
          AND NOT EXISTS (SELECT 1 FROM public.vendor_payouts vp WHERE vp.id = l.reference_id)
          AND NOT EXISTS (SELECT 1 FROM public.vendor_site_assignments vsa WHERE vsa.id = l.reference_id)
        GROUP BY l.vendor_id
    ),
    payout_agg AS (
        SELECT
            vp.vendor_id,
            COALESCE(SUM(CASE WHEN UPPER(COALESCE(vp.status, 'Paid')) IN ('APPROVED', 'PAID') THEN vp.amount ELSE 0.00 END), 0.00) AS total_vendor_payouts
        FROM public.vendor_payouts vp
        GROUP BY vp.vendor_id
    ),
    ledger_agg AS (
        SELECT
            u.vendor_id,
            COALESCE(SUM(CASE WHEN u.status = 'Active' THEN u.credit_amount ELSE 0.00 END), 0.00) AS total_credit,
            COALESCE(SUM(CASE WHEN u.status = 'Active' THEN u.debit_amount  ELSE 0.00 END), 0.00) AS total_debit,
            COALESCE(SUM(CASE WHEN u.status = 'Active' THEN u.credit_amount - u.debit_amount ELSE 0.00 END), 0.00) AS net_balance,
            COALESCE(SUM(CASE WHEN u.status = 'Active' AND u.transaction_type = 'MATERIAL_OUTWARD' THEN u.debit_amount ELSE 0.00 END), 0.00) AS outward_dr,
            COALESCE(SUM(CASE WHEN u.status = 'Active' AND u.transaction_type = 'MATERIAL_PAYMENT' THEN u.credit_amount ELSE 0.00 END), 0.00) AS payment_cr,
            COALESCE(SUM(CASE WHEN u.status = 'Active' AND u.transaction_type = 'ADVANCE_GIVEN'    THEN u.debit_amount ELSE 0.00 END), 0.00) AS advance_dr,
            COALESCE(SUM(CASE WHEN u.status = 'Active' AND u.transaction_type = 'ADVANCE_REFUND'   THEN u.credit_amount ELSE 0.00 END), 0.00) AS refund_cr
        FROM public.v_sub_vendor_unified_ledger u
        GROUP BY u.vendor_id
    )
    SELECT
        sv.id::TEXT                                                         AS vendor_id,
        sv.name                                                             AS vendor_name,
        sv.vendor_code                                                      AS vendor_code,
        COALESCE(sa.site_count, 0)                                          AS site_count,
        ROUND(COALESCE(sa.total_site_quotation, 0.00)::NUMERIC, 2)          AS total_site_quotation,
        ROUND(COALESCE(sa.total_customer_collection, 0.00)::NUMERIC, 2)     AS total_customer_collection,
        ROUND(COALESCE(sa.total_loan_credited, 0.00)::NUMERIC, 2)           AS total_loan_credited,
        ROUND(COALESCE(vm.total_site_material_cost, 0.00)::NUMERIC, 2)      AS total_site_material_cost,
        ROUND(COALESCE(mo.total_unallocated_outward_cost, 0.00)::NUMERIC, 2) AS total_unallocated_outward_cost,
        ROUND(COALESCE(dl.total_direct_vendor_payments, 0.00)::NUMERIC, 2)  AS total_direct_vendor_payments,
        ROUND(COALESCE(dl.total_direct_advances_given, 0.00)::NUMERIC, 2)   AS total_direct_advances_given,
        ROUND(COALESCE(dl.total_direct_advance_refunds, 0.00)::NUMERIC, 2)  AS total_direct_advance_refunds,
        ROUND(COALESCE(pa.total_vendor_payouts, 0.00)::NUMERIC, 2)          AS total_vendor_payouts,
        ROUND(COALESCE(sa.total_siya_charges, 0.00)::NUMERIC, 2)            AS total_siya_charges,
        ROUND(COALESCE(sa.total_other_expenses, 0.00)::NUMERIC, 2)          AS total_other_expenses,
        ROUND((COALESCE(la.outward_dr, 0.00) - COALESCE(la.payment_cr, 0.00))::NUMERIC, 2) AS material_receivable_balance,
        ROUND((COALESCE(la.advance_dr, 0.00) - COALESCE(la.refund_cr, 0.00))::NUMERIC, 2)  AS advance_balance,
        ROUND(COALESCE(la.total_credit, 0.00)::NUMERIC, 2)                  AS ledger_total_credit,
        ROUND(COALESCE(la.total_debit, 0.00)::NUMERIC, 2)                   AS ledger_total_debit,
        ROUND(COALESCE(la.net_balance, 0.00)::NUMERIC, 2)                   AS ledger_net_balance
    FROM public.sub_vendors sv
    LEFT JOIN site_agg sa          ON sa.vendor_id = sv.id
    LEFT JOIN vmt_agg vm           ON vm.vendor_id = sv.id
    LEFT JOIN mo_agg mo            ON mo.vendor_id = sv.id
    LEFT JOIN direct_ledger_agg dl ON dl.vendor_id = sv.id
    LEFT JOIN payout_agg pa        ON pa.vendor_id = sv.id
    LEFT JOIN ledger_agg la        ON la.vendor_id = sv.id::TEXT
    WHERE (p_vendor_id IS NULL OR sv.id = p_vendor_id)
    ORDER BY sv.name;
$$;

GRANT EXECUTE ON FUNCTION public.get_sub_vendor_central_reconciliation(UUID) TO authenticated, service_role;

-- 3. Allow re-entering UTR after Rejected/Cancelled customer payment
DROP INDEX IF EXISTS public.uq_vendor_customer_payments_ref;
CREATE UNIQUE INDEX IF NOT EXISTS uq_vendor_customer_payments_ref
  ON public.vendor_customer_payments (assignment_id, reference_number)
  WHERE reference_number IS NOT NULL
    AND TRIM(reference_number) <> ''
    AND COALESCE(status, 'Approved') NOT IN ('Rejected', 'Cancelled');

-- 4. Allow Sub-Vendor RLS visibility on 'Collected' vendor_gst_recoveries
DROP POLICY IF EXISTS "Sub vendors can view own GST recoveries" ON public.vendor_gst_recoveries;
CREATE POLICY "Sub vendors can view own GST recoveries"
  ON public.vendor_gst_recoveries FOR SELECT
  USING (
    recovery_status IN ('Approved', 'Collected')
    AND EXISTS (
      SELECT 1 FROM public.sub_vendors sv
      WHERE sv.id = vendor_gst_recoveries.vendor_id AND sv.auth_user_id = auth.uid()
    )
  );

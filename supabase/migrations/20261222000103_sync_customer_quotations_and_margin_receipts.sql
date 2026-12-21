-- ============================================================================
-- Migration: 20261222000103_sync_customer_quotations_and_margin_receipts.sql
-- Purpose:
--   Populate missing public.customer_quotations and Loan Margin Money Receipt
--   metadata rows in public.customer_documents from existing active Sub Vendor
--   assigned sites and PM Surya Ghar customers with valid total_amount > 0,
--   without altering any accounting balances or payment records.
-- ============================================================================

-- 1. Backfill missing ref_quotation_no / quotation_total_amount / loan split on vendor_site_assignments (only where NULL/0)
WITH site_base AS (
    SELECT
        vsa.id AS assignment_id,
        cr.id AS customer_id,
        cr.consumer_no,
        COALESCE(NULLIF(vsa.quotation_total_amount, 0), NULLIF(vsa.total_customer_site_amount, 0), cr.total_amount, 0) AS eff_total,
        COALESCE(vsa.quotation_date::timestamptz, vsa.assigned_date::timestamptz, cr.created_at, timezone('utc'::text, now())) AS eff_date,
        (LOWER(COALESCE(vsa.payment_type, '')) LIKE '%loan%' OR LOWER(COALESCE(cr.loan_required, '')) = 'yes') AS is_loan
    FROM public.vendor_site_assignments vsa
    JOIN public.consumer_records cr ON cr.id = vsa.customer_id
    WHERE LOWER(COALESCE(vsa.status, 'active')) <> 'cancelled'
      AND COALESCE(NULLIF(vsa.quotation_total_amount, 0), NULLIF(vsa.total_customer_site_amount, 0), cr.total_amount, 0) > 0
)
UPDATE public.vendor_site_assignments vsa
SET
    ref_quotation_no = COALESCE(
        NULLIF(TRIM(vsa.ref_quotation_no), ''),
        'SIYA-Q-' || TO_CHAR(sb.eff_date, 'YYYY') || '-' || RIGHT(REGEXP_REPLACE(COALESCE(sb.consumer_no, ''), '[^a-zA-Z0-9]', '', 'g'), 4)
    ),
    quotation_total_amount = COALESCE(NULLIF(vsa.quotation_total_amount, 0), sb.eff_total),
    quotation_taxable_amount = COALESCE(NULLIF(vsa.quotation_taxable_amount, 0), ROUND(sb.eff_total / 1.089, 2)),
    quotation_gst_amount = COALESCE(NULLIF(vsa.quotation_gst_amount, 0), ROUND(sb.eff_total - ROUND(sb.eff_total / 1.089, 2), 2)),
    quotation_date = COALESCE(vsa.quotation_date, sb.eff_date::date),
    expected_loan_amount = CASE
        WHEN sb.is_loan THEN COALESCE(NULLIF(vsa.expected_loan_amount, 0), ROUND(sb.eff_total * 0.90, 0))
        ELSE vsa.expected_loan_amount
    END,
    remaining_10_percent = CASE
        WHEN sb.is_loan THEN COALESCE(NULLIF(vsa.remaining_10_percent, 0), ROUND(sb.eff_total - ROUND(sb.eff_total * 0.90, 0), 2))
        ELSE vsa.remaining_10_percent
    END
FROM site_base sb
WHERE vsa.id = sb.assignment_id
  AND (
      NULLIF(TRIM(COALESCE(vsa.ref_quotation_no, '')), '') IS NULL
      OR COALESCE(vsa.quotation_total_amount, 0) = 0
      OR (sb.is_loan AND (COALESCE(vsa.expected_loan_amount, 0) = 0 OR COALESCE(vsa.remaining_10_percent, 0) = 0))
  );

-- 2. Sync missing customer_quotations from active assigned / PM Sub Vendor customers (idempotent)
WITH candidate_quotes AS (
    SELECT DISTINCT ON (cr.id)
        cr.id AS customer_id,
        TRIM(cr.consumer_no) AS consumer_no,
        TRIM(cr.name) AS customer_name,
        COALESCE(cr.address, '') AS address,
        COALESCE(cr.village_city, '') AS village_city,
        COALESCE(cr.district, 'Dhule') AS district,
        COALESCE(cr.mobile, '') AS mobile_no,
        COALESCE(
            NULLIF(TRIM(cr.system_capacity), ''),
            CASE WHEN vsa.site_capacity_kw IS NOT NULL AND vsa.site_capacity_kw > 0 THEN TRIM(TO_CHAR(vsa.site_capacity_kw, 'FM999990.##')) || ' kW' ELSE '3 kW' END
        ) AS system_capacity,
        COALESCE(NULLIF(vsa.quotation_total_amount, 0), NULLIF(vsa.total_customer_site_amount, 0), cr.total_amount) AS grand_total,
        COALESCE(
            NULLIF(TRIM(vsa.ref_quotation_no), ''),
            'SIYA-Q-' || TO_CHAR(COALESCE(vsa.quotation_date::timestamptz, vsa.assigned_date::timestamptz, cr.created_at, now()), 'YYYY') || '-' || RIGHT(REGEXP_REPLACE(cr.consumer_no, '[^a-zA-Z0-9]', '', 'g'), 4)
        ) AS quotation_no,
        COALESCE(vsa.quotation_date::timestamptz, vsa.assigned_date::timestamptz, cr.created_at, timezone('utc'::text, now())) AS eff_date,
        (LOWER(COALESCE(vsa.payment_type, '')) LIKE '%loan%' OR LOWER(COALESCE(cr.loan_required, '')) = 'yes') AS is_loan,
        vsa.loan_bank_name
    FROM public.consumer_records cr
    LEFT JOIN public.vendor_site_assignments vsa
        ON vsa.customer_id = cr.id
       AND LOWER(COALESCE(vsa.status, 'active')) <> 'cancelled'
    LEFT JOIN public.pm_surya_ghar_registrations reg
        ON reg.customer_id = cr.id
       AND reg.is_active = true
       AND reg.sub_vendor_id IS NOT NULL
    WHERE cr.deleted = false
      AND (vsa.id IS NOT NULL OR reg.id IS NOT NULL)
      AND COALESCE(NULLIF(vsa.quotation_total_amount, 0), NULLIF(vsa.total_customer_site_amount, 0), cr.total_amount, 0) > 0
      AND NULLIF(TRIM(COALESCE(cr.consumer_no, '')), '') IS NOT NULL
    ORDER BY cr.id, vsa.assigned_date DESC NULLS LAST
)
INSERT INTO public.customer_quotations (
    customer_id,
    consumer_no,
    quotation_no,
    customer_name,
    address,
    village_city,
    district,
    mobile_no,
    system_capacity,
    system_type,
    total_system_cost,
    gst_amount,
    grand_total,
    bank_loan_amount,
    customer_contribution,
    bank_name,
    file_name,
    metadata,
    created_at
)
SELECT
    cq.customer_id,
    cq.consumer_no,
    cq.quotation_no,
    cq.customer_name,
    cq.address,
    cq.village_city,
    cq.district,
    cq.mobile_no,
    cq.system_capacity,
    'On-Grid Solar System',
    ROUND(cq.grand_total / 1.089, 2),
    ROUND(cq.grand_total - ROUND(cq.grand_total / 1.089, 2), 2),
    cq.grand_total,
    CASE WHEN cq.is_loan THEN ROUND(cq.grand_total * 0.90, 0) ELSE 0.0 END,
    CASE WHEN cq.is_loan THEN ROUND(cq.grand_total - ROUND(cq.grand_total * 0.90, 0), 2) ELSE cq.grand_total END,
    COALESCE(NULLIF(TRIM(cq.loan_bank_name), ''), 'STATE BANK OF INDIA'),
    'Quotation_' || REGEXP_REPLACE(cq.customer_name, '[^a-zA-Z0-9]+', '_', 'g') || '_' || cq.quotation_no || '.pdf',
    jsonb_build_object(
        'status', 'Issued',
        'quotation_type', 'Residential',
        'payment_mode', CASE WHEN cq.is_loan THEN 'Bank Loan' ELSE 'Cash' END,
        'quotation_date', cq.eff_date,
        'source', 'Site Sync'
    ),
    cq.eff_date
FROM candidate_quotes cq
WHERE NOT EXISTS (
    SELECT 1
    FROM public.customer_quotations existing
    WHERE existing.customer_id = cq.customer_id
       OR UPPER(REGEXP_REPLACE(COALESCE(existing.consumer_no, ''), '[^a-zA-Z0-9]', '', 'g')) =
          UPPER(REGEXP_REPLACE(cq.consumer_no, '[^a-zA-Z0-9]', '', 'g'))
);

-- 3. Sync Margin Money Receipt metadata for active Bank Loan Sub Vendor sites (idempotent, pending-safe)
WITH candidate_margins AS (
    SELECT DISTINCT ON (cr.id)
        cr.id AS customer_id,
        TRIM(cr.consumer_no) AS consumer_no,
        TRIM(cr.name) AS customer_name,
        COALESCE(cr.address, '') AS address,
        COALESCE(cr.village_city, '') AS village_city,
        COALESCE(cr.district, 'Dhule') AS district,
        COALESCE(cr.mobile, '') AS mobile_no,
        COALESCE(
            NULLIF(TRIM(cr.system_capacity), ''),
            CASE WHEN vsa.site_capacity_kw IS NOT NULL AND vsa.site_capacity_kw > 0 THEN TRIM(TO_CHAR(vsa.site_capacity_kw, 'FM999990.##')) || ' kW' ELSE '3 kW' END
        ) AS system_capacity,
        COALESCE(NULLIF(vsa.quotation_total_amount, 0), NULLIF(vsa.total_customer_site_amount, 0), cr.total_amount) AS grand_total,
        COALESCE(NULLIF(vsa.expected_loan_amount, 0), ROUND(COALESCE(NULLIF(vsa.quotation_total_amount, 0), NULLIF(vsa.total_customer_site_amount, 0), cr.total_amount) * 0.90, 0)) AS bank_loan_amt,
        COALESCE(NULLIF(vsa.remaining_10_percent, 0), ROUND(COALESCE(NULLIF(vsa.quotation_total_amount, 0), NULLIF(vsa.total_customer_site_amount, 0), cr.total_amount) - ROUND(COALESCE(NULLIF(vsa.quotation_total_amount, 0), NULLIF(vsa.total_customer_site_amount, 0), cr.total_amount) * 0.90, 0), 2)) AS margin_amt,
        COALESCE(vsa.total_cash_received, 0) AS cash_received,
        COALESCE(
            NULLIF(TRIM(vsa.ref_quotation_no), ''),
            'SIYA-Q-' || TO_CHAR(COALESCE(vsa.quotation_date::timestamptz, vsa.assigned_date::timestamptz, cr.created_at, now()), 'YYYY') || '-' || RIGHT(REGEXP_REPLACE(cr.consumer_no, '[^a-zA-Z0-9]', '', 'g'), 4)
        ) AS quotation_no,
        'SIYA-MMR-' || TO_CHAR(COALESCE(vsa.quotation_date::timestamptz, vsa.assigned_date::timestamptz, cr.created_at, now()), 'YYYY') || '-' || RIGHT(REGEXP_REPLACE(cr.consumer_no, '[^a-zA-Z0-9]', '', 'g'), 4) AS receipt_no,
        COALESCE(vsa.quotation_date::timestamptz, vsa.assigned_date::timestamptz, cr.created_at, timezone('utc'::text, now())) AS eff_date,
        COALESCE(NULLIF(TRIM(vsa.loan_bank_name), ''), 'STATE BANK OF INDIA') AS bank_name,
        COALESCE(vsa.loan_application_id, '') AS loan_application_no
    FROM public.vendor_site_assignments vsa
    JOIN public.consumer_records cr ON cr.id = vsa.customer_id
    WHERE cr.deleted = false
      AND LOWER(COALESCE(vsa.status, 'active')) <> 'cancelled'
      AND (LOWER(COALESCE(vsa.payment_type, '')) LIKE '%loan%' OR LOWER(COALESCE(cr.loan_required, '')) = 'yes')
      AND COALESCE(NULLIF(vsa.quotation_total_amount, 0), NULLIF(vsa.total_customer_site_amount, 0), cr.total_amount, 0) > 0
      AND NULLIF(TRIM(COALESCE(cr.consumer_no, '')), '') IS NOT NULL
    ORDER BY cr.id, vsa.assigned_date DESC NULLS LAST
)
INSERT INTO public.customer_documents (
    customer_id,
    consumer_no,
    document_type,
    document_name,
    file_url,
    source,
    is_current,
    verification_status,
    extracted_data,
    created_at
)
SELECT
    cm.customer_id,
    cm.consumer_no,
    'Customer Margin Money Receipt',
    'MarginReceipt_' || REGEXP_REPLACE(cm.customer_name, '[^a-zA-Z0-9]+', '_', 'g') || '_' || cm.receipt_no || '.pdf',
    '',
    'Site Sync',
    true,
    CASE WHEN cm.cash_received > 0 THEN 'Verified' ELSE 'Pending' END,
    jsonb_build_object(
        'id', 'mmr_sync_' || REPLACE(cm.customer_id::text, '-', ''),
        'customer_id', cm.customer_id::text,
        'consumer_no', cm.consumer_no,
        'customer_name', cm.customer_name,
        'address', cm.address,
        'village_city', cm.village_city,
        'district', cm.district,
        'mobile_no', cm.mobile_no,
        'receipt_no', cm.receipt_no,
        'receipt_date', cm.eff_date,
        'quotation_no', cm.quotation_no,
        'quotation_date', cm.eff_date,
        'payment_date', cm.eff_date,
        'system_capacity', cm.system_capacity,
        'system_type', 'On-Grid Solar System',
        'total_system_cost', cm.grand_total,
        'bank_loan_amount', cm.bank_loan_amt,
        'margin_amount', cm.margin_amt,
        'margin_amount_in_words', '',
        'payment_mode', CASE WHEN cm.cash_received > 0 THEN 'Cash' ELSE 'Pending' END,
        'transaction_ref', CASE WHEN cm.cash_received > 0 THEN 'Paid in Cash' ELSE 'Pending' END,
        'bank_name', cm.bank_name,
        'finance_company_name', cm.bank_name,
        'loan_application_no', cm.loan_application_no,
        'branch', 'Betawad',
        'account_no', '40662252403',
        'ifsc_code', 'SBIN0004798',
        'signatory_name', 'Manoj Kshirsagar',
        'signatory_designation', 'Managing Director / Partner',
        'is_loan_doc_only', true
    ),
    cm.eff_date
FROM candidate_margins cm
WHERE cm.margin_amt > 0
  AND NOT EXISTS (
      SELECT 1
      FROM public.customer_documents existing
      WHERE existing.document_type = 'Customer Margin Money Receipt'
        AND COALESCE(existing.is_current, true) = true
        AND (
            existing.customer_id = cm.customer_id
            OR UPPER(REGEXP_REPLACE(COALESCE(existing.consumer_no, ''), '[^a-zA-Z0-9]', '', 'g')) =
               UPPER(REGEXP_REPLACE(cm.consumer_no, '[^a-zA-Z0-9]', '', 'g'))
        )
  );

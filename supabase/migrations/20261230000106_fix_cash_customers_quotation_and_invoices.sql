-- ============================================================================
-- Migration: 20261230000106_fix_cash_customers_quotation_and_invoices.sql
-- Purpose:
--   1. Ensure public.customer_invoices exists in production (was missing despite
--      migration record 20261016000032).
--   2. Clear erroneous loan_sanctioned_amount on Cash customers
--      (loan_required = 'No', e.g., valmik laxman marathe & Yogesh Bhamare).
--   3. Fix Cash customers' customer_quotations & customer_documents mistakenly
--      saved as 'Bank Loan Quotation' with 90% bank_loan_amount.
-- ============================================================================

-- 1. Ensure customer_invoices table exists
CREATE TABLE IF NOT EXISTS public.customer_invoices (
    id TEXT PRIMARY KEY,
    invoice_number TEXT NOT NULL UNIQUE,
    ref_invoice_no TEXT,
    ref_quotation_id TEXT,
    customer_id UUID REFERENCES public.consumer_records(id) ON DELETE SET NULL,
    consumer_no TEXT NOT NULL,
    customer_name TEXT NOT NULL,
    address TEXT,
    village_city TEXT,
    district TEXT,
    mobile_no TEXT,
    invoice_date DATE NOT NULL,
    system_capacity TEXT DEFAULT '3 kW',
    system_type TEXT DEFAULT 'On-Grid Solar System',
    items JSONB DEFAULT '[]'::jsonb,
    taxable_amount NUMERIC(12, 2) NOT NULL DEFAULT 0.00,
    gst_5 NUMERIC(12, 2) NOT NULL DEFAULT 0.00,
    gst_18 NUMERIC(12, 2) NOT NULL DEFAULT 0.00,
    total_gst NUMERIC(12, 2) NOT NULL DEFAULT 0.00,
    grand_total NUMERIC(12, 2) NOT NULL DEFAULT 0.00,
    amount_in_words TEXT,
    total_paid NUMERIC(12, 2) NOT NULL DEFAULT 0.00,
    total_pending NUMERIC(12, 2) NOT NULL DEFAULT 0.00,
    payment_status TEXT NOT NULL DEFAULT 'Pending',
    pdf_file_name TEXT,
    pdf_file_path TEXT,
    file_url TEXT,
    include_stamp_and_signature BOOLEAN DEFAULT false,
    created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE INDEX IF NOT EXISTS idx_customer_invoices_consumer_no ON public.customer_invoices(consumer_no);
CREATE INDEX IF NOT EXISTS idx_customer_invoices_customer_id ON public.customer_invoices(customer_id);
CREATE INDEX IF NOT EXISTS idx_customer_invoices_invoice_no ON public.customer_invoices(invoice_number);
CREATE INDEX IF NOT EXISTS idx_customer_invoices_invoice_date ON public.customer_invoices(invoice_date);

ALTER TABLE public.customer_invoices ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Authenticated full access to customer_invoices" ON public.customer_invoices;
CREATE POLICY "Authenticated full access to customer_invoices"
    ON public.customer_invoices FOR ALL TO authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Anon read access to customer_invoices" ON public.customer_invoices;
CREATE POLICY "Anon read access to customer_invoices"
    ON public.customer_invoices FOR SELECT TO anon USING (true);

-- 2. Reset erroneous loan_sanctioned_amount on Cash customers (loan_required = 'No')
UPDATE public.consumer_records
SET loan_sanctioned_amount = 0.00,
    updated_at = timezone('utc'::text, now())
WHERE deleted = false
  AND LOWER(COALESCE(loan_required, 'no')) = 'no'
  AND COALESCE(loan_sanctioned_amount, 0) > 0;

-- 3. Fix Cash customers' customer_quotations that were saved with Bank Loan splits
UPDATE public.customer_quotations cq
SET bank_loan_amount = 0.00,
    customer_contribution = cq.grand_total,
    metadata = jsonb_set(
        COALESCE(cq.metadata, '{}'::jsonb),
        '{payment_mode}',
        '"Cash"'::jsonb,
        true
    )
FROM public.consumer_records cr
WHERE cr.id = cq.customer_id
  AND cr.deleted = false
  AND LOWER(COALESCE(cr.loan_required, 'no')) = 'no'
  AND COALESCE(cq.bank_loan_amount, 0) > 0;

-- 4. Fix Cash customers' customer_documents classified as 'Bank Loan Quotation'
UPDATE public.customer_documents cd
SET document_type = 'Solar Quotation',
    extracted_data = jsonb_set(
        COALESCE(cd.extracted_data, '{}'::jsonb),
        '{bank_loan_amount}',
        '0'::jsonb,
        true
    )
FROM public.consumer_records cr
WHERE cr.id = cd.customer_id
  AND cr.deleted = false
  AND LOWER(COALESCE(cr.loan_required, 'no')) = 'no'
  AND cd.document_type = 'Bank Loan Quotation';

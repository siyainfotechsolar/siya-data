-- ==============================================================================
-- Migration 074: PM Surya Ghar Prerequisites on Production Supabase
-- ==============================================================================
-- Ensures `customer_tasks`, `customer_documents`, `customer-documents` bucket,
-- `consumer_records.loan_sanctioned_amount`, and
-- `customer_payment_transactions.sync_status` exist cleanly.

CREATE TABLE IF NOT EXISTS public.customer_tasks (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    customer_id UUID REFERENCES public.consumer_records(id) ON DELETE CASCADE,
    customer_name TEXT NOT NULL,
    consumer_no TEXT NOT NULL,
    mobile_number TEXT,
    task_type TEXT NOT NULL DEFAULT 'Customer Document Update',
    title TEXT NOT NULL,
    document_type TEXT NOT NULL DEFAULT 'Other',
    document_name TEXT NOT NULL,
    document_url TEXT,
    file_hash TEXT,
    file_size BIGINT DEFAULT 0,
    source TEXT NOT NULL DEFAULT 'WhatsApp Share',
    status TEXT NOT NULL DEFAULT 'New' CHECK (status IN ('New', 'Document Review', 'Customer Data Update', 'Verification', 'Complete', 'Hold', 'Follow-up', 'Reopen')),
    priority TEXT NOT NULL DEFAULT 'Normal' CHECK (priority IN ('Normal', 'High', 'Urgent')),
    assigned_staff TEXT,
    due_date DATE,
    hold_reason TEXT,
    resolution_remarks TEXT,
    remarks TEXT,
    extracted_data JSONB,
    sync_status TEXT NOT NULL DEFAULT 'Synced',
    created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    created_by_name TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    updated_by_name TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    completed_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    completed_by_name TEXT,
    completed_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS public.customer_documents (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    customer_id UUID NOT NULL REFERENCES public.consumer_records(id) ON DELETE CASCADE,
    consumer_no TEXT NOT NULL,
    document_type TEXT NOT NULL,
    document_name TEXT NOT NULL,
    file_url TEXT NOT NULL,
    file_hash TEXT,
    file_size BIGINT DEFAULT 0,
    source TEXT NOT NULL DEFAULT 'WhatsApp Share',
    task_id UUID REFERENCES public.customer_tasks(id) ON DELETE SET NULL,
    extracted_data JSONB,
    uploaded_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    uploaded_by_name TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

INSERT INTO storage.buckets (id, name, public)
VALUES ('customer-documents', 'customer-documents', true)
ON CONFLICT (id) DO NOTHING;

ALTER TABLE public.consumer_records
    ADD COLUMN IF NOT EXISTS loan_sanctioned_amount NUMERIC(12, 2) NOT NULL DEFAULT 0.00;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'customer_payment_transactions' AND column_name = 'sync_status'
    ) THEN
        ALTER TABLE public.customer_payment_transactions
            ADD COLUMN sync_status TEXT NOT NULL DEFAULT 'Synced'
            CHECK (sync_status IN ('Local', 'Pending', 'Synced', 'Failed'));
    END IF;
END $$;

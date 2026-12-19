-- ==============================================================================
-- Migration 086: Fix notify_role_recipients() 16th Argument Type (UUID vs UUID[])
-- ==============================================================================
-- Fixes PostgreSQL 42883 error when adding/updating PM Surya Ghar customers or
-- uploading PM Surya Ghar documents:
--   function public.notify_role_recipients(..., uuid[], uuid[]) does not exist
-- Root cause:
--   `public.notify_role_recipients` expects `p_vendor_id UUID` (scalar UUID),
--   whereas `trg_pm_reg_after_write()` and `trg_pm_customer_documents_sync()`
--   in migrations 077 & 081 passed `v_vendor_arr` (`UUID[]`).
-- Fix:
--   Pass `NEW.sub_vendor_id` (`UUID`) / `v_reg.sub_vendor_id` (`UUID`) cleanly.

CREATE OR REPLACE FUNCTION public.trg_pm_reg_after_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_actor_id UUID := COALESCE(NEW.updated_by, NEW.created_by, auth.uid());
    v_actor_name TEXT := COALESCE(NULLIF(TRIM(NEW.updated_by_name), ''), NULLIF(TRIM(NEW.created_by_name), ''), 'System');
    v_staff_arr UUID[];
    v_vendor_id UUID := NEW.sub_vendor_id;
    v_cust_name TEXT := '';
BEGIN
    SELECT ARRAY(
        SELECT DISTINCT x FROM unnest(
            ARRAY_REMOVE(ARRAY[NEW.assigned_staff_id, NEW.sales_person_id], NULL)
        ) AS x
        UNION
        SELECT DISTINCT sba.user_id
        FROM public.staff_branch_access sba
        JOIN public.profiles p ON p.id = sba.user_id
        WHERE sba.branch_id = NEW.branch_id
          AND sba.can_view = true
          AND p.is_active = true
          AND LOWER(COALESCE(p.role::text, '')) NOT IN ('sales', 'sales_person', 'sub_vendor', 'vendor')
    ) INTO v_staff_arr;

    SELECT COALESCE(NULLIF(TRIM(name), ''), '') INTO v_cust_name
    FROM public.consumer_records WHERE id = NEW.customer_id LIMIT 1;

    IF TG_OP = 'INSERT' THEN
        INSERT INTO public.pm_registration_status_history (
            registration_id, customer_id, previous_status, new_status, updated_by, updated_by_name, remarks
        ) VALUES (
            NEW.id, NEW.customer_id, NULL, NEW.registration_status, v_actor_id, v_actor_name,
            COALESCE(NULLIF(TRIM(NEW.remarks), ''), 'Customer lead submitted in SIYA ONE')
        );

        PERFORM public.notify_role_recipients(
            'NEW_RECORD'::text, 'pm_surya_ghar'::text,
            format('PM Surya Ghar New Lead: %s', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no)),
            format('New %s lead %s (%s • %s) in %s, %s.',
                COALESCE(NEW.source_type, 'Office'),
                COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no),
                NEW.consumer_no,
                COALESCE(NEW.system_capacity, 'Solar'),
                COALESCE(NULLIF(NEW.village_name, ''), 'Village'),
                COALESCE(NULLIF(NEW.branch_name, ''), 'Branch')
            ),
            'pm_surya_ghar_registration'::text, NEW.id::text, NEW.consumer_no::text, 'pm_surya_ghar'::text,
            jsonb_build_object('registration_id', NEW.id, 'customer_id', NEW.customer_id, 'status', NEW.registration_status, 'source_type', NEW.source_type),
            v_actor_id, v_actor_name,
            'pmsg_ins_' || NEW.id::text,
            true, NULL::text, v_staff_arr, v_vendor_id
        );

    ELSIF TG_OP = 'UPDATE' THEN
        IF OLD.registration_status IS DISTINCT FROM NEW.registration_status THEN
            INSERT INTO public.pm_registration_status_history (
                registration_id, customer_id, previous_status, new_status, updated_by, updated_by_name, remarks
            ) VALUES (
                NEW.id, NEW.customer_id, OLD.registration_status, NEW.registration_status,
                v_actor_id, v_actor_name,
                COALESCE(NULLIF(TRIM(NEW.final_remarks), ''), NULLIF(TRIM(NEW.remarks), ''), 'Status updated')
            );

            IF NEW.registration_status = 'Ready for Registration' THEN
                PERFORM public.notify_role_recipients(
                    'IMPORTANT_ALERT'::text, 'pm_surya_ghar'::text,
                    format('Ready for Registration: %s', NEW.consumer_no),
                    format('Customer %s (%s) is Ready for Registration.', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no), COALESCE(NULLIF(NEW.village_name, ''), 'Branch')),
                    'pm_surya_ghar_registration'::text, NEW.id::text, NEW.consumer_no::text, 'pm_surya_ghar'::text,
                    jsonb_build_object('registration_id', NEW.id, 'customer_id', NEW.customer_id, 'status', NEW.registration_status),
                    v_actor_id, v_actor_name,
                    'pmsg_ready_' || NEW.id::text || '_' || extract(epoch from now())::bigint::text,
                    true, NULL::text, v_staff_arr, v_vendor_id
                );
            ELSIF NEW.registration_status = 'Registration In Progress' THEN
                PERFORM public.notify_role_recipients(
                    'UPDATED_RECORD'::text, 'pm_surya_ghar'::text,
                    format('Registration Started: %s', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no)),
                    format('Office portal registration has started for %s (%s).', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no), NEW.consumer_no),
                    'pm_surya_ghar_registration'::text, NEW.id::text, NEW.consumer_no::text, 'pm_surya_ghar'::text,
                    jsonb_build_object('registration_id', NEW.id, 'customer_id', NEW.customer_id, 'status', NEW.registration_status),
                    v_actor_id, v_actor_name,
                    'pmsg_start_' || NEW.id::text || '_' || extract(epoch from now())::bigint::text,
                    true, NULL::text, v_staff_arr, v_vendor_id
                );
            ELSIF NEW.registration_status IN ('Registered Successfully', 'Registered') THEN
                PERFORM public.notify_role_recipients(
                    'UPDATED_RECORD'::text, 'pm_surya_ghar'::text,
                    format('Registration Completed: %s', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no)),
                    format('PM Surya Ghar registration completed for %s (Portal ID: %s).', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no), COALESCE(NEW.portal_registration_id, 'Recorded')),
                    'pm_surya_ghar_registration'::text, NEW.id::text, NEW.consumer_no::text, 'pm_surya_ghar'::text,
                    jsonb_build_object('registration_id', NEW.id, 'customer_id', NEW.customer_id, 'portal_registration_id', NEW.portal_registration_id),
                    v_actor_id, v_actor_name,
                    'pmsg_done_' || NEW.id::text,
                    true, NULL::text, v_staff_arr, v_vendor_id
                );
            ELSIF NEW.registration_status IN ('Registration Failed', 'Registration Rejected') THEN
                PERFORM public.notify_role_recipients(
                    'IMPORTANT_ALERT'::text, 'pm_surya_ghar'::text,
                    format('Registration Failed: %s', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no)),
                    format('PM Surya Ghar registration failed for %s (%s). %s', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no), NEW.consumer_no, COALESCE(NULLIF(NEW.final_remarks, ''), NULLIF(NEW.remarks, ''), 'Please check details.')),
                    'pm_surya_ghar_registration'::text, NEW.id::text, NEW.consumer_no::text, 'pm_surya_ghar'::text,
                    jsonb_build_object('registration_id', NEW.id, 'customer_id', NEW.customer_id, 'status', NEW.registration_status),
                    v_actor_id, v_actor_name,
                    'pmsg_fail_' || NEW.id::text || '_' || extract(epoch from now())::bigint::text,
                    true, NULL::text, v_staff_arr, v_vendor_id
                );
            ELSIF NEW.registration_status = 'Correction Required' THEN
                PERFORM public.notify_role_recipients(
                    'IMPORTANT_ALERT'::text, 'pm_surya_ghar'::text,
                    format('Correction Required: %s', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no)),
                    format('Customer %s (%s) requires document correction: %s', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no), NEW.consumer_no, COALESCE(NULLIF(NEW.remarks, ''), 'Please upload corrected documents.')),
                    'pm_surya_ghar_registration'::text, NEW.id::text, NEW.consumer_no::text, 'pm_surya_ghar'::text,
                    jsonb_build_object('registration_id', NEW.id, 'customer_id', NEW.customer_id, 'status', NEW.registration_status),
                    v_actor_id, v_actor_name,
                    'pmsg_corr_' || NEW.id::text || '_' || extract(epoch from now())::bigint::text,
                    true, NULL::text, v_staff_arr, v_vendor_id
                );
            ELSIF NEW.registration_status = 'On Hold' THEN
                PERFORM public.notify_role_recipients(
                    'IMPORTANT_ALERT'::text, 'pm_surya_ghar'::text,
                    format('Registration On Hold: %s', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no)),
                    format('PM Surya Ghar lead %s (%s) was placed On Hold: %s', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no), NEW.consumer_no, COALESCE(NULLIF(NEW.final_remarks, ''), NULLIF(NEW.remarks, ''), 'Office review pending.')),
                    'pm_surya_ghar_registration'::text, NEW.id::text, NEW.consumer_no::text, 'pm_surya_ghar'::text,
                    jsonb_build_object('registration_id', NEW.id, 'customer_id', NEW.customer_id, 'status', NEW.registration_status),
                    v_actor_id, v_actor_name,
                    'pmsg_hold_' || NEW.id::text || '_' || extract(epoch from now())::bigint::text,
                    true, NULL::text, v_staff_arr, v_vendor_id
                );
            END IF;
        END IF;

        IF OLD.payment_type IS DISTINCT FROM NEW.payment_type THEN
            INSERT INTO public.pm_payment_type_history (
                registration_id, customer_id, previous_payment_type, new_payment_type, changed_by, changed_by_name, remarks
            ) VALUES (
                NEW.id, NEW.customer_id, OLD.payment_type, NEW.payment_type,
                v_actor_id, v_actor_name,
                COALESCE(NULLIF(TRIM(NEW.cash_payment_remarks), ''), NULLIF(TRIM(NEW.loan_remarks), ''), NULLIF(TRIM(NEW.remarks), ''), 'Payment type changed')
            );
        END IF;

        IF NEW.payment_type = 'Loan' THEN
            IF OLD.loan_application_status IS DISTINCT FROM NEW.loan_application_status
               AND COALESCE(NEW.loan_application_status, '') NOT IN ('', 'Pending', 'Not Applied') THEN
                PERFORM public.notify_role_recipients(
                    'UPDATED_RECORD'::text, 'pm_surya_ghar'::text,
                    format('Loan Application Updated: %s', NEW.consumer_no),
                    format('Loan application status for %s is now %s (%s).', NEW.consumer_no, NEW.loan_application_status, COALESCE(NEW.bank_name, 'Bank')),
                    'pm_surya_ghar_registration'::text, NEW.id::text, NEW.consumer_no::text, 'pm_surya_ghar'::text,
                    jsonb_build_object('registration_id', NEW.id, 'loan_application_status', NEW.loan_application_status),
                    v_actor_id, v_actor_name,
                    'pmsg_loan_app_' || NEW.id::text || '_' || COALESCE(NEW.loan_application_status, '') || '_' || extract(epoch from now())::bigint::text,
                    true, NULL::text, v_staff_arr, v_vendor_id
                );
            END IF;

            IF OLD.loan_sanction_status IS DISTINCT FROM NEW.loan_sanction_status
               AND NEW.loan_sanction_status = 'Sanctioned' THEN
                PERFORM public.notify_role_recipients(
                    'IMPORTANT_ALERT'::text, 'pm_surya_ghar'::text,
                    format('Loan Sanctioned: %s', NEW.consumer_no),
                    format('Loan sanctioned for %s (Sanctioned: Rs. %s).', NEW.consumer_no, COALESCE(NEW.sanctioned_amount, 0)),
                    'pm_surya_ghar_registration'::text, NEW.id::text, NEW.consumer_no::text, 'pm_surya_ghar'::text,
                    jsonb_build_object('registration_id', NEW.id, 'sanctioned_amount', NEW.sanctioned_amount),
                    v_actor_id, v_actor_name,
                    'pmsg_loan_sanc_' || NEW.id::text || '_' || COALESCE(NEW.sanctioned_amount::text, '0'),
                    true, NULL::text, v_staff_arr, v_vendor_id
                );
            END IF;

            IF (OLD.disbursement_status IS DISTINCT FROM NEW.disbursement_status OR OLD.disbursed_amount IS DISTINCT FROM NEW.disbursed_amount)
               AND NEW.disbursement_status IN ('Partially Disbursed', 'Disbursed') THEN
                PERFORM public.notify_role_recipients(
                    'PAYMENT_RECEIVED'::text, 'pm_surya_ghar'::text,
                    format('Loan Disbursed (%s): %s', NEW.disbursement_status, NEW.consumer_no),
                    format('Disbursed Rs. %s for %s (%s).', COALESCE(NEW.disbursed_amount, 0), NEW.consumer_no, NEW.disbursement_status),
                    'pm_surya_ghar_registration'::text, NEW.id::text, NEW.consumer_no::text, 'pm_surya_ghar'::text,
                    jsonb_build_object('registration_id', NEW.id, 'disbursed_amount', NEW.disbursed_amount),
                    v_actor_id, v_actor_name,
                    'pmsg_loan_disb_' || NEW.id::text || '_' || NEW.disbursement_status || '_' || COALESCE(NEW.disbursed_amount::text, '0'),
                    true, NULL::text, v_staff_arr, v_vendor_id
                );
            END IF;
        END IF;
    END IF;

    UPDATE public.consumer_records
    SET village_city = COALESCE(NULLIF(TRIM(NEW.village_name), ''), village_city),
        address = COALESCE(NULLIF(TRIM(NEW.full_address), ''), address),
        system_capacity = COALESCE(NULLIF(TRIM(NEW.system_capacity), ''), system_capacity),
        assigned_staff = COALESCE(NULLIF(TRIM(NEW.assigned_staff_name), ''), assigned_staff),
        loan_required = CASE WHEN NEW.payment_type = 'Loan' THEN 'Yes' WHEN NEW.payment_type = 'Cash' THEN 'No' ELSE loan_required END,
        loan_sanctioned_amount = CASE WHEN NEW.payment_type = 'Loan' THEN COALESCE(NEW.sanctioned_amount, loan_sanctioned_amount) ELSE loan_sanctioned_amount END,
        total_amount = CASE WHEN NEW.payment_type = 'Cash' AND NEW.quotation_amount IS NOT NULL THEN NEW.quotation_amount ELSE total_amount END,
        application_id = COALESCE(NULLIF(TRIM(NEW.portal_registration_id), ''), application_id)
    WHERE id = NEW.customer_id;

    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.trg_pm_customer_documents_sync()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_reg RECORD;
    v_staff_arr UUID[];
    v_vendor_id UUID;
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.module_tag = 'pm_surya_ghar' THEN
            PERFORM public.recalculate_pm_document_completion(OLD.customer_id);
        END IF;
        RETURN OLD;
    END IF;

    IF NEW.module_tag = 'pm_surya_ghar' THEN
        PERFORM public.recalculate_pm_document_completion(NEW.customer_id);

        SELECT * INTO v_reg
        FROM public.pm_surya_ghar_registrations
        WHERE customer_id = NEW.customer_id AND is_active = true
        LIMIT 1;

        IF FOUND THEN
            SELECT ARRAY(
                SELECT DISTINCT x FROM unnest(
                    ARRAY_REMOVE(ARRAY[v_reg.assigned_staff_id, v_reg.sales_person_id], NULL)
                ) AS x
                UNION
                SELECT DISTINCT sba.user_id
                FROM public.staff_branch_access sba
                JOIN public.profiles p ON p.id = sba.user_id
                WHERE sba.branch_id = v_reg.branch_id
                  AND sba.can_view = true
                  AND p.is_active = true
                  AND LOWER(COALESCE(p.role::text, '')) NOT IN ('sales', 'sales_person', 'sub_vendor', 'vendor')
            ) INTO v_staff_arr;

            v_vendor_id := v_reg.sub_vendor_id;

            IF TG_OP = 'INSERT' AND NEW.is_current = true THEN
                PERFORM public.notify_role_recipients(
                    'UPDATED_RECORD'::text, 'pm_surya_ghar'::text,
                    format('Documents Uploaded: %s', v_reg.consumer_no),
                    format('Document "%s" (%s) uploaded for %s.', NEW.document_name, NEW.document_type, v_reg.consumer_no),
                    'customer_document'::text, NEW.id::text, v_reg.consumer_no::text, 'pm_surya_ghar'::text,
                    jsonb_build_object('customer_id', NEW.customer_id, 'document_id', NEW.id),
                    NEW.uploaded_by, COALESCE(NEW.uploaded_by_name, 'Staff'),
                    'pmsg_doc_rcvd_' || NEW.id::text,
                    true, NULL::text, v_staff_arr, v_vendor_id
                );
            ELSIF TG_OP = 'UPDATE' AND OLD.verification_status IS DISTINCT FROM NEW.verification_status
                  AND NEW.verification_status IN ('Rejected', 'Re-upload Required') THEN
                PERFORM public.notify_role_recipients(
                    'IMPORTANT_ALERT'::text, 'pm_surya_ghar'::text,
                    format('Correction Required (%s): %s', NEW.verification_status, v_reg.consumer_no),
                    format('%s (%s) marked %s. %s', NEW.document_type, NEW.document_name, NEW.verification_status, COALESCE(NEW.verification_remarks, '')),
                    'customer_document'::text, NEW.id::text, v_reg.consumer_no::text, 'pm_surya_ghar'::text,
                    jsonb_build_object('customer_id', NEW.customer_id, 'document_id', NEW.id, 'verification_status', NEW.verification_status),
                    NEW.verified_by, COALESCE(NEW.verified_by_name, 'Reviewer'),
                    'pmsg_doc_rej_' || NEW.id::text || '_' || NEW.verification_status || '_' || extract(epoch from now())::bigint::text,
                    true, NULL::text, v_staff_arr, v_vendor_id
                );
            END IF;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

NOTIFY pgrst, 'reload schema';

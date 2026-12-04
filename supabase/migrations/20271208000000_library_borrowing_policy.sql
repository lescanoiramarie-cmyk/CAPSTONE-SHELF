BEGIN;
ALTER TABLE public.libraries ADD COLUMN IF NOT EXISTS borrowing_policy text NOT NULL DEFAULT 'open';
ALTER TABLE public.libraries ADD COLUMN IF NOT EXISTS borrowing_policy_changed_at timestamptz;
ALTER TABLE public.libraries ADD COLUMN IF NOT EXISTS borrowing_policy_changed_by uuid;
ALTER TABLE public.libraries ADD CONSTRAINT libraries_borrowing_policy_check CHECK (borrowing_policy IN ('open', 'members_only'));

CREATE OR REPLACE FUNCTION public.set_library_borrowing_policy(p_policy text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_staff public.staff_profiles%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR auth.jwt()->>'aal' IS DISTINCT FROM 'aal2' THEN RAISE EXCEPTION 'Staff authentication with MFA is required.'; END IF;
  SELECT staff.* INTO v_staff FROM public.staff_profiles staff WHERE staff.id=auth.uid() AND staff.is_active IS TRUE;
  IF NOT FOUND OR v_staff.role <> 'subadmin' OR auth.jwt()->'app_metadata'->>'role' IS DISTINCT FROM 'subadmin' OR v_staff.library_id IS NULL THEN
    RAISE EXCEPTION 'An active sub-admin assigned to a library is required.';
  END IF;
  IF p_policy IS NULL OR p_policy NOT IN ('open', 'members_only') THEN RAISE EXCEPTION 'Invalid borrowing policy.'; END IF;
  UPDATE public.libraries SET borrowing_policy=p_policy, borrowing_policy_changed_at=pg_catalog.now(), borrowing_policy_changed_by=v_staff.id
  WHERE id=v_staff.library_id AND borrowing_policy IS DISTINCT FROM p_policy;
  IF NOT FOUND AND NOT EXISTS (SELECT 1 FROM public.libraries WHERE id=v_staff.library_id) THEN RAISE EXCEPTION 'Assigned library not found.'; END IF;
END; $function$;
ALTER FUNCTION public.set_library_borrowing_policy(text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.set_library_borrowing_policy(text) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.set_library_borrowing_policy(text) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_my_library_borrowing_policy()
RETURNS TABLE(policy text, changed_at timestamptz, changed_by text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_staff public.staff_profiles%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR auth.jwt()->>'aal' IS DISTINCT FROM 'aal2' THEN RAISE EXCEPTION 'Staff authentication with MFA is required.'; END IF;
  SELECT staff.* INTO v_staff FROM public.staff_profiles staff WHERE staff.id=auth.uid() AND staff.is_active IS TRUE;
  IF NOT FOUND OR v_staff.role <> 'subadmin' OR auth.jwt()->'app_metadata'->>'role' IS DISTINCT FROM 'subadmin' OR v_staff.library_id IS NULL THEN
    RAISE EXCEPTION 'An active sub-admin assigned to a library is required.';
  END IF;
  RETURN QUERY SELECT library.borrowing_policy, library.borrowing_policy_changed_at, actor.full_name::text
  FROM public.libraries library LEFT JOIN public.staff_profiles actor ON actor.id=library.borrowing_policy_changed_by
  WHERE library.id=v_staff.library_id;
END; $function$;
ALTER FUNCTION public.get_my_library_borrowing_policy() OWNER TO postgres;
REVOKE ALL ON FUNCTION public.get_my_library_borrowing_policy() FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.get_my_library_borrowing_policy() TO authenticated;

CREATE OR REPLACE FUNCTION shelf_private.enforce_library_borrowing_policy()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_library_id uuid; v_policy text; v_library_name text; v_visitor public.visitors%ROWTYPE;
BEGIN
  IF NEW.status NOT IN ('pending','approved','queued','pending_reservation','scheduled','ready_for_pickup','borrowed','overdue') THEN RETURN NEW; END IF;
  SELECT book.library_id INTO v_library_id FROM public.books book WHERE book.id=NEW.book_id;
  IF v_library_id IS NULL THEN RETURN NEW; END IF;
  SELECT library.borrowing_policy, library.name INTO v_policy, v_library_name FROM public.libraries library WHERE library.id=v_library_id FOR SHARE;
  IF v_policy='members_only' THEN
    SELECT visitor.* INTO v_visitor FROM public.visitors visitor WHERE visitor.id=NEW.visitor_id OR visitor.auth_user_id::text=NEW.visitor_id LIMIT 1;
    IF NOT FOUND OR v_visitor.library_id IS DISTINCT FROM v_library_id OR v_visitor.is_active IS NOT TRUE OR v_visitor.otp_verified IS NOT TRUE OR v_visitor.approval_status IS DISTINCT FROM 'approved' THEN
      RAISE EXCEPTION 'Borrowing and reservations are available only to approved visitors registered with %.', v_library_name;
    END IF;
  END IF;
  RETURN NEW;
END; $function$;
ALTER FUNCTION shelf_private.enforce_library_borrowing_policy() OWNER TO postgres;
REVOKE ALL ON FUNCTION shelf_private.enforce_library_borrowing_policy() FROM PUBLIC, anon, authenticated, service_role;
CREATE TRIGGER enforce_library_borrowing_policy BEFORE INSERT ON public.borrow_requests
FOR EACH ROW EXECUTE FUNCTION shelf_private.enforce_library_borrowing_policy();
NOTIFY pgrst, 'reload schema';
COMMIT;

BEGIN;

-- `RETURNS TABLE` fields are PL/pgSQL variables. The initial Early Out
-- decision routine used unqualified student_id, student_db_id, and
-- attendance_date columns, so PostgreSQL could not determine whether an
-- approved decision referred to a table column or an output variable.
-- Replacing the routine makes every source-table reference explicit while
-- preserving the RPC signature and its service-role-only boundary.
CREATE OR REPLACE FUNCTION public.decide_early_out_request(
  p_request_id bigint,
  p_guidance_id bigint,
  p_status text,
  p_rejection_reason text DEFAULT NULL
)
RETURNS TABLE (
  request_id bigint,
  request_status text,
  student_db_id integer,
  student_id text,
  attendance_date date,
  parent_notification_count integer
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_request public.early_out_requests%ROWTYPE;
  v_student public.students%ROWTYPE;
  v_time_in public.attendance_logs%ROWTYPE;
  v_time_out public.attendance_logs%ROWTYPE;
  v_request_time time;
  v_note text;
  v_parent_count integer := 0;
BEGIN
  IF p_status NOT IN ('Approved', 'Rejected') THEN
    RAISE EXCEPTION 'Early Out decisions must be Approved or Rejected';
  END IF;
  IF p_status = 'Rejected' AND char_length(btrim(COALESCE(p_rejection_reason, ''))) = 0 THEN
    RAISE EXCEPTION 'A rejection reason is required';
  END IF;

  SELECT request_row.* INTO v_request
  FROM public.early_out_requests AS request_row
  WHERE request_row.id = p_request_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Early Out request not found';
  END IF;
  IF v_request.status <> 'Pending' THEN
    RAISE EXCEPTION 'This Early Out request has already been reviewed';
  END IF;

  UPDATE public.early_out_requests AS request_row
  SET status = p_status,
      rejection_reason = CASE WHEN p_status = 'Rejected' THEN btrim(p_rejection_reason) ELSE NULL END,
      reviewed_by_guidance_id = p_guidance_id,
      reviewed_at = timezone('utc', now()),
      updated_at = timezone('utc', now())
  WHERE request_row.id = p_request_id;

  IF p_status = 'Approved' THEN
    SELECT student.* INTO v_student
    FROM public.students AS student
    WHERE student.id = v_request.student_db_id
      AND student.student_id = v_request.student_id
    FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'The request student is no longer available';
    END IF;

    v_request_time := (v_request.created_at AT TIME ZONE 'Asia/Manila')::time;
    v_note := format('Approved Early Out request #%s: %s', v_request.id, v_request.reason);

    SELECT time_in.* INTO v_time_in
    FROM public.attendance_logs AS time_in
    WHERE time_in.student_db_id = v_request.student_db_id
      AND time_in.attendance_date = v_request.attendance_date
      AND time_in.session_type = v_request.session_type
      AND time_in.type = 'Time In'
    ORDER BY time_in.id DESC
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
      INSERT INTO public.attendance_logs (
        student_db_id, student_id, attendance_date, time_logged, type,
        session_type, status, via, remark
      ) VALUES (
        v_request.student_db_id, v_request.student_id, v_request.attendance_date,
        v_request_time, 'Time In', v_request.session_type, 'On Time', 'Manual', v_note
      );
    ELSIF v_time_in.status NOT IN ('Present', 'On Time', 'Late') THEN
      UPDATE public.attendance_logs AS time_in
      SET status = 'On Time',
          via = 'Manual',
          remark = concat_ws(' | ', NULLIF(v_time_in.remark, ''), v_note)
      WHERE time_in.id = v_time_in.id;
    END IF;

    SELECT time_out.* INTO v_time_out
    FROM public.attendance_logs AS time_out
    WHERE time_out.student_db_id = v_request.student_db_id
      AND time_out.attendance_date = v_request.attendance_date
      AND time_out.session_type = v_request.session_type
      AND time_out.type = 'Time Out'
    ORDER BY time_out.id DESC
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
      INSERT INTO public.attendance_logs (
        student_db_id, student_id, attendance_date, time_logged, type,
        session_type, status, via, remark
      ) VALUES (
        v_request.student_db_id, v_request.student_id, v_request.attendance_date,
        v_request_time, 'Time Out', v_request.session_type, 'Present', 'Manual', v_note
      );
    ELSIF v_time_out.status = 'Absent' AND v_time_out.via = 'Auto' THEN
      UPDATE public.attendance_logs AS time_out
      SET time_logged = v_request_time,
          status = 'Present',
          via = 'Manual',
          remark = concat_ws(' | ', NULLIF(v_time_out.remark, ''), v_note)
      WHERE time_out.id = v_time_out.id;
    END IF;
  END IF;

  INSERT INTO public.early_out_notifications (early_out_request_id, recipient_role, recipient_id)
  VALUES (v_request.id, 'Adviser', v_request.adviser_id)
  ON CONFLICT (early_out_request_id, recipient_role, recipient_id) DO NOTHING;

  INSERT INTO public.early_out_notifications (early_out_request_id, recipient_role, recipient_id)
  SELECT v_request.id, 'Parent', recipients.parent_id
  FROM (
    SELECT parent_link.parent_id::integer AS parent_id
    FROM public.parent_student_links AS parent_link
    WHERE parent_link.student_id = v_request.student_id
    UNION
    SELECT parent.id::integer AS parent_id
    FROM public.parents AS parent
    WHERE parent.student_id = v_request.student_id
  ) AS recipients
  ON CONFLICT (early_out_request_id, recipient_role, recipient_id) DO NOTHING;

  SELECT count(*)::integer INTO v_parent_count
  FROM public.early_out_notifications AS notification
  WHERE notification.early_out_request_id = v_request.id
    AND notification.recipient_role = 'Parent';

  RETURN QUERY
  SELECT v_request.id, p_status, v_request.student_db_id, v_request.student_id,
    v_request.attendance_date, v_parent_count;
END;
$$;

REVOKE ALL ON FUNCTION public.decide_early_out_request(bigint, bigint, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.decide_early_out_request(bigint, bigint, text, text) TO service_role;

COMMIT;

-- Safe Delete RPC for Academic Years
-- Depends on 0001_v1_schema.sql, 0006_attendance.sql, 0009_fees_schema.sql

CREATE OR REPLACE FUNCTION public.delete_academic_year(
  p_academic_year_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role             public.user_role := public.get_my_role();
  v_name             TEXT;
  v_is_current       BOOLEAN;
  v_enrollments      INT := 0;
  v_subject_teachers INT := 0;
  v_attendance       INT := 0;
  v_leaves           INT := 0;
  v_fee_items        INT := 0;
  v_student_fees     INT := 0;
  v_payments         INT := 0;
  v_concessions      INT := 0;
  v_transport        INT := 0;
  v_reasons          TEXT[] := ARRAY[]::TEXT[];
BEGIN
  IF v_role NOT IN ('super_admin', 'principal') THEN
    RAISE EXCEPTION 'Unauthorized: only principal or super_admin can delete academic years';
  END IF;

  SELECT name, is_current
  INTO v_name, v_is_current
  FROM public.academic_years
  WHERE id = p_academic_year_id;

  IF v_name IS NULL THEN
    RAISE EXCEPTION 'Academic year not found';
  END IF;

  IF v_is_current THEN
    RAISE EXCEPTION 'Can''t delete "%" because it is the current academic year.', v_name;
  END IF;

  SELECT COUNT(*) INTO v_enrollments
  FROM public.student_enrollments
  WHERE academic_year_id = p_academic_year_id;

  SELECT COUNT(*) INTO v_subject_teachers
  FROM public.class_subject_teachers
  WHERE academic_year_id = p_academic_year_id;

  SELECT COUNT(*) INTO v_attendance
  FROM public.student_attendance
  WHERE academic_year_id = p_academic_year_id;

  SELECT COUNT(*) INTO v_leaves
  FROM public.leave_requests
  WHERE academic_year_id = p_academic_year_id;

  SELECT COUNT(*) INTO v_fee_items
  FROM public.fee_structures fs
  JOIN public.fee_structure_items fsi ON fsi.fee_structure_id = fs.id
  WHERE fs.academic_year_id = p_academic_year_id;

  SELECT COUNT(*) INTO v_student_fees
  FROM public.student_fees
  WHERE academic_year_id = p_academic_year_id;

  SELECT COUNT(*) INTO v_payments
  FROM public.payments
  WHERE academic_year_id = p_academic_year_id;

  SELECT COUNT(*) INTO v_concessions
  FROM public.concessions
  WHERE academic_year_id = p_academic_year_id;

  SELECT COUNT(*) INTO v_transport
  FROM public.student_transport
  WHERE academic_year_id = p_academic_year_id;

  IF v_enrollments > 0 THEN
    v_reasons := array_append(
      v_reasons,
      format('%s student enrollment(s) exist', v_enrollments)
    );
  END IF;

  IF v_subject_teachers > 0 THEN
    v_reasons := array_append(
      v_reasons,
      format('%s subject-teacher mapping(s) exist', v_subject_teachers)
    );
  END IF;

  IF v_attendance > 0 OR v_leaves > 0 THEN
    v_reasons := array_append(v_reasons, 'attendance or leave records exist');
  END IF;

  IF v_fee_items > 0 OR v_student_fees > 0 OR v_payments > 0 OR v_concessions > 0 OR v_transport > 0 THEN
    v_reasons := array_append(v_reasons, 'fee or payment records exist');
  END IF;

  IF array_length(v_reasons, 1) IS NOT NULL THEN
    RAISE EXCEPTION 'Can''t delete %, %.',
      v_name,
      array_to_string(v_reasons, ', ');
  END IF;

  DELETE FROM public.academic_years WHERE id = p_academic_year_id;
END;
$$;

GRANT EXECUTE ON FUNCTION public.delete_academic_year(UUID) TO authenticated;

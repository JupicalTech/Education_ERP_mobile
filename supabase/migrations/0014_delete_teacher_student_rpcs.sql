-- Safe Delete RPCs for Teachers and Students
-- Depends on 0001_v1_schema.sql, 0002_student_admission.sql, 0003_teachers.sql, 0006_attendance.sql, 0009_fees_schema.sql

-- ============================================================================
-- 1. delete_teacher(p_teacher_id UUID)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.delete_teacher(
  p_teacher_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role             public.user_role := public.get_my_role();
  v_profile_id       UUID;
  v_name             TEXT;
  v_class_teacher    INT := 0;
  v_subject_teachers INT := 0;
  v_attendance       INT := 0;
  v_leaves           INT := 0;
  v_reasons          TEXT[] := ARRAY[]::TEXT[];
BEGIN
  IF v_role NOT IN ('super_admin', 'principal') THEN
    RAISE EXCEPTION 'Unauthorized: only principal or super_admin can delete teachers';
  END IF;

  SELECT
    t.profile_id,
    TRIM(CONCAT_WS(' ', p.first_name, NULLIF(p.last_name, '')))
  INTO v_profile_id, v_name
  FROM public.teachers t
  JOIN public.profiles p ON p.id = t.profile_id
  WHERE t.id = p_teacher_id;

  IF v_profile_id IS NULL THEN
    RAISE EXCEPTION 'Teacher not found';
  END IF;

  SELECT COUNT(*) INTO v_class_teacher
  FROM public.sections
  WHERE class_teacher_id = v_profile_id;

  SELECT COUNT(*) INTO v_subject_teachers
  FROM public.class_subject_teachers
  WHERE teacher_id = v_profile_id;

  SELECT COUNT(*) INTO v_attendance
  FROM public.student_attendance
  WHERE marked_by = v_profile_id;

  SELECT COUNT(*) INTO v_leaves
  FROM public.leave_requests
  WHERE reviewed_by = v_profile_id;

  IF v_class_teacher > 0 THEN
    v_reasons := array_append(
      v_reasons,
      format('assigned as class teacher to %s section(s)', v_class_teacher)
    );
  END IF;

  IF v_subject_teachers > 0 THEN
    v_reasons := array_append(
      v_reasons,
      format('%s subject-teacher mapping(s) exist', v_subject_teachers)
    );
  END IF;

  IF v_attendance > 0 THEN
    v_reasons := array_append(v_reasons, 'attendance records marked by this teacher exist');
  END IF;

  IF v_leaves > 0 THEN
    v_reasons := array_append(v_reasons, 'leave review records exist');
  END IF;

  IF array_length(v_reasons, 1) IS NOT NULL THEN
    RAISE EXCEPTION 'Can''t delete %, %.',
      COALESCE(NULLIF(v_name, ''), 'teacher'),
      array_to_string(v_reasons, ', ');
  END IF;

  DELETE FROM public.teachers WHERE id = p_teacher_id;
  UPDATE public.profiles SET is_active = FALSE, updated_at = NOW() WHERE id = v_profile_id;
END;
$$;

GRANT EXECUTE ON FUNCTION public.delete_teacher(UUID) TO authenticated;

-- ============================================================================
-- 2. delete_student(p_student_id UUID)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.delete_student(
  p_student_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role        public.user_role := public.get_my_role();
  v_name        TEXT;
  v_attendance  INT := 0;
  v_leaves      INT := 0;
  v_fees        INT := 0;
  v_payments    INT := 0;
  v_concessions INT := 0;
  v_reasons     TEXT[] := ARRAY[]::TEXT[];
BEGIN
  IF v_role NOT IN ('super_admin', 'principal') THEN
    RAISE EXCEPTION 'Unauthorized: only principal or super_admin can delete students';
  END IF;

  SELECT TRIM(CONCAT_WS(' ', first_name, NULLIF(last_name, '')))
  INTO v_name
  FROM public.students
  WHERE id = p_student_id;

  IF v_name IS NULL THEN
    RAISE EXCEPTION 'Student not found';
  END IF;

  SELECT COUNT(*) INTO v_attendance
  FROM public.student_attendance
  WHERE student_id = p_student_id;

  SELECT COUNT(*) INTO v_leaves
  FROM public.leave_requests
  WHERE student_id = p_student_id;

  SELECT COUNT(*) INTO v_fees
  FROM public.student_fees
  WHERE student_id = p_student_id
    AND paid_amount > 0;

  SELECT COUNT(*) INTO v_payments
  FROM public.payments
  WHERE student_id = p_student_id
    AND status <> 'cancelled';

  IF v_attendance > 0 THEN
    v_reasons := array_append(v_reasons, 'attendance records exist');
  END IF;

  IF v_leaves > 0 THEN
    v_reasons := array_append(v_reasons, 'leave requests exist');
  END IF;

  IF v_fees > 0 OR v_payments > 0 THEN
    v_reasons := array_append(v_reasons, 'paid fee or payment records exist');
  END IF;

  IF array_length(v_reasons, 1) IS NOT NULL THEN
    RAISE EXCEPTION 'Can''t delete %, %.',
      COALESCE(NULLIF(v_name, ''), 'student'),
      array_to_string(v_reasons, ', ');
  END IF;

  DELETE FROM public.students WHERE id = p_student_id;
END;
$$;

GRANT EXECUTE ON FUNCTION public.delete_student(UUID) TO authenticated;

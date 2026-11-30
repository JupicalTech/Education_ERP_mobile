-- RLS & RPC Security Fixes (Single-Institute)
-- Depends on 0001_v1_schema.sql through 0006_attendance.sql
-- Never edit old migrations; all fixes are applied here idempotently.

-- ============================================================================
-- 1. Prevent privilege escalation via profiles_self_update
--    A user updating their own profile must not be able to change role or is_active.
-- ============================================================================

DROP POLICY IF EXISTS profiles_self_update ON public.profiles;

CREATE POLICY profiles_self_update ON public.profiles
  FOR UPDATE
  USING (id = auth.uid())
  WITH CHECK (
    id = auth.uid()
    AND role = public.get_my_role()
    AND is_active = (SELECT p.is_active FROM public.profiles p WHERE p.id = auth.uid())
  );

-- ============================================================================
-- 2. Include guardian.profile_id links in get_my_student_ids()
--    Admissions link students -> student_parents -> guardians(profile_id),
--    so parents whose profile_id is on guardians also resolve their children.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.get_my_student_ids()
RETURNS SETOF UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT student_id
  FROM public.student_parents
  WHERE parent_profile_id = auth.uid()
  UNION
  SELECT sp.student_id
  FROM public.student_parents sp
  JOIN public.guardians g ON g.id = sp.guardian_id
  WHERE g.profile_id = auth.uid()
  UNION
  SELECT id
  FROM public.students
  WHERE profile_id = auth.uid();
$$;

-- ============================================================================
-- 3. Restrict update_student_admission to super_admin & principal only
--    (Removes fee_clerk from update_student_admission per RLS & RPC spec)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.update_student_admission(
  p_student_id UUID,
  payload JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
  v_student JSONB := payload -> 'student';
  v_enrollment JSONB := payload -> 'enrollment';
  v_medical JSONB := payload -> 'medical_info';
  v_admission_number TEXT;
  v_academic_year_id UUID;
  v_class_id UUID;
  v_section_id UUID;
  v_guardian JSONB;
  v_guardian_id UUID;
  v_school JSONB;
  v_doc JSONB;
  v_sibling_ids UUID[];
  v_old_guardian_ids UUID[];
BEGIN
  IF v_role NOT IN ('super_admin', 'principal') THEN
    RAISE EXCEPTION 'Unauthorized: only principal or super_admin can update student admission';
  END IF;

  SELECT ARRAY(
    SELECT jsonb_array_elements_text(COALESCE(v_student->'sibling_ids', '[]'::JSONB))::UUID
  ) INTO v_sibling_ids;

  UPDATE public.students
  SET
    first_name = COALESCE(NULLIF(v_student->>'first_name', ''), first_name),
    middle_name = v_student->>'middle_name',
    last_name = COALESCE(v_student->>'last_name', last_name),
    date_of_birth = (v_student->>'date_of_birth')::DATE,
    gender = v_student->>'gender',
    photo_url = v_student->>'photo_url',
    blood_group = v_student->>'blood_group',
    nationality = COALESCE(NULLIF(v_student->>'nationality', ''), 'Indian'),
    religion = v_student->>'religion',
    mother_tongue = v_student->>'mother_tongue',
    category = v_student->>'category',
    aadhaar_number = v_student->>'aadhaar_number',
    admission_date = COALESCE((v_student->>'admission_date')::DATE, admission_date),
    gr_number = v_student->>'gr_number',
    admission_type = COALESCE(NULLIF(v_student->>'admission_type', ''), admission_type),
    student_type = COALESCE(NULLIF(v_student->>'student_type', ''), student_type),
    medium_of_instruction = COALESCE(NULLIF(v_student->>'medium_of_instruction', ''), medium_of_instruction),
    current_address = v_student->>'current_address',
    permanent_address = v_student->>'permanent_address',
    city = v_student->>'city',
    state = v_student->>'state',
    pincode = v_student->>'pincode',
    phone = v_student->>'phone',
    email = v_student->>'email',
    emergency_contact_name = v_student->>'emergency_contact_name',
    emergency_contact_phone = v_student->>'emergency_contact_phone',
    emergency_contact_relationship = v_student->>'emergency_contact_relationship',
    transport_needed = COALESCE((v_student->>'transport_needed')::BOOLEAN, FALSE),
    transport_route_stop = v_student->>'transport_route_stop',
    special_needs = v_student->>'special_needs',
    sibling_ids = COALESCE(v_sibling_ids, '{}'),
    updated_at = NOW()
  WHERE id = p_student_id
  RETURNING admission_number INTO v_admission_number;

  IF v_admission_number IS NULL THEN
    RAISE EXCEPTION 'Student not found';
  END IF;

  -- Resolve academic year, class, section and upsert enrollment
  SELECT id INTO v_academic_year_id
  FROM public.academic_years
  WHERE (name = v_enrollment->>'academic_year' OR is_current = TRUE)
  ORDER BY (name = v_enrollment->>'academic_year') DESC
  LIMIT 1;

  SELECT id INTO v_class_id
  FROM public.classes
  WHERE name = v_enrollment->>'class_name'
  LIMIT 1;

  SELECT id INTO v_section_id
  FROM public.sections
  WHERE class_id = v_class_id
    AND name = v_enrollment->>'section_name'
  LIMIT 1;

  IF v_academic_year_id IS NOT NULL AND v_class_id IS NOT NULL AND v_section_id IS NOT NULL THEN
    INSERT INTO public.student_enrollments (
      student_id, academic_year_id, class_id, section_id, roll_number
    )
    VALUES (
      p_student_id,
      v_academic_year_id,
      v_class_id,
      v_section_id,
      (v_enrollment->>'roll_number')::INT
    )
    ON CONFLICT (student_id, academic_year_id) DO UPDATE SET
      class_id = EXCLUDED.class_id,
      section_id = EXCLUDED.section_id,
      roll_number = EXCLUDED.roll_number;
  END IF;

  -- Replace guardians & student_parents links
  SELECT ARRAY(
    SELECT guardian_id FROM public.student_parents
    WHERE student_id = p_student_id AND guardian_id IS NOT NULL
  ) INTO v_old_guardian_ids;

  DELETE FROM public.student_parents WHERE student_id = p_student_id;

  IF v_old_guardian_ids IS NOT NULL AND array_length(v_old_guardian_ids, 1) > 0 THEN
    DELETE FROM public.guardians g
    WHERE g.id = ANY(v_old_guardian_ids)
      AND NOT EXISTS (
        SELECT 1 FROM public.student_parents sp WHERE sp.guardian_id = g.id
      );
  END IF;

  FOR v_guardian IN SELECT * FROM jsonb_array_elements(COALESCE(payload->'guardians', '[]'::JSONB))
  LOOP
    INSERT INTO public.guardians (
      name, phone, email, occupation, qualification, annual_income, relationship
    )
    VALUES (
      v_guardian->>'name',
      v_guardian->>'phone',
      v_guardian->>'email',
      v_guardian->>'occupation',
      v_guardian->>'qualification',
      v_guardian->>'annual_income',
      v_guardian->>'relationship'
    )
    RETURNING id INTO v_guardian_id;

    INSERT INTO public.student_parents (
      student_id, guardian_id, relationship, is_primary
    )
    VALUES (
      p_student_id,
      v_guardian_id,
      v_guardian->>'relationship',
      COALESCE((v_guardian->>'is_primary')::BOOLEAN, FALSE)
    );
  END LOOP;

  -- Replace previous schools
  DELETE FROM public.student_previous_schools WHERE student_id = p_student_id;

  FOR v_school IN SELECT * FROM jsonb_array_elements(COALESCE(payload->'previous_schools', '[]'::JSONB))
  LOOP
    INSERT INTO public.student_previous_schools (
      student_id, school_name, board, last_class_attended,
      year_of_passing, percentage_or_grade, reason_for_leaving, tc_number, tc_date
    )
    VALUES (
      p_student_id,
      v_school->>'school_name',
      v_school->>'board',
      v_school->>'last_class_attended',
      v_school->>'year_of_passing',
      v_school->>'percentage_or_grade',
      v_school->>'reason_for_leaving',
      v_school->>'tc_number',
      (v_school->>'tc_date')::DATE
    );
  END LOOP;

  -- Medical info (super_admin & principal only)
  IF v_medical IS NOT NULL AND (
    NULLIF(v_medical->>'allergies', '') IS NOT NULL
    OR NULLIF(v_medical->>'conditions', '') IS NOT NULL
    OR NULLIF(v_medical->>'doctor_contact', '') IS NOT NULL
  ) THEN
    INSERT INTO public.student_medical_info (
      student_id, allergies, conditions, doctor_contact
    )
    VALUES (
      p_student_id,
      v_medical->>'allergies',
      v_medical->>'conditions',
      v_medical->>'doctor_contact'
    )
    ON CONFLICT (student_id) DO UPDATE SET
      allergies = EXCLUDED.allergies,
      conditions = EXCLUDED.conditions,
      doctor_contact = EXCLUDED.doctor_contact,
      updated_at = NOW();
  ELSE
    DELETE FROM public.student_medical_info WHERE student_id = p_student_id;
  END IF;

  -- Replace document records
  DELETE FROM public.student_documents WHERE student_id = p_student_id;

  FOR v_doc IN SELECT * FROM jsonb_array_elements(COALESCE(payload->'documents', '[]'::JSONB))
  LOOP
    INSERT INTO public.student_documents (
      student_id, doc_type, file_name, file_url
    )
    VALUES (
      p_student_id,
      v_doc->>'doc_type',
      v_doc->>'file_name',
      v_doc->>'file_url'
    );
  END LOOP;

  RETURN jsonb_build_object(
    'student_id', p_student_id,
    'admission_number', v_admission_number
  );
END;
$$;

-- ============================================================================
-- 4. Scope get_student_monthly_attendance for teachers to their class-teacher sections
-- ============================================================================

CREATE OR REPLACE FUNCTION public.get_student_monthly_attendance(
  p_student_id UUID,
  p_year INT DEFAULT EXTRACT(YEAR FROM CURRENT_DATE)::INT,
  p_month INT DEFAULT EXTRACT(MONTH FROM CURRENT_DATE)::INT
)
RETURNS TABLE (
  total_days BIGINT,
  present_days BIGINT,
  absent_days BIGINT,
  late_days BIGINT,
  half_day_days BIGINT,
  leave_days BIGINT,
  percentage NUMERIC
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
BEGIN
  IF v_role IN ('super_admin', 'principal') THEN
    NULL;
  ELSIF v_role = 'teacher' THEN
    IF NOT EXISTS (
      SELECT 1
      FROM public.student_enrollments se
      JOIN public.academic_years ay ON ay.id = se.academic_year_id AND ay.is_current = TRUE
      JOIN public.sections s ON s.id = se.section_id
      WHERE se.student_id = p_student_id
        AND s.class_teacher_id = auth.uid()
    ) THEN
      RAISE EXCEPTION 'Unauthorized for this student';
    END IF;
  ELSIF p_student_id NOT IN (SELECT public.get_my_student_ids()) THEN
    RAISE EXCEPTION 'Unauthorized';
  END IF;

  RETURN QUERY
  SELECT
    COUNT(*) AS total_days,
    COUNT(*) FILTER (WHERE status = 'present') AS present_days,
    COUNT(*) FILTER (WHERE status = 'absent') AS absent_days,
    COUNT(*) FILTER (WHERE status = 'late') AS late_days,
    COUNT(*) FILTER (WHERE status = 'half_day') AS half_day_days,
    COUNT(*) FILTER (WHERE status = 'leave') AS leave_days,
    CASE
      WHEN COUNT(*) = 0 THEN 100.0
      ELSE ROUND(
        (
          COUNT(*) FILTER (WHERE status IN ('present', 'late'))
          + COUNT(*) FILTER (WHERE status = 'half_day') * 0.5
        ) * 100.0 / COUNT(*),
        1
      )
    END AS percentage
  FROM public.student_attendance
  WHERE student_id = p_student_id
    AND EXTRACT(YEAR FROM date) = p_year
    AND EXTRACT(MONTH FROM date) = p_month;
END;
$$;

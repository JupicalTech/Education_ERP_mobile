-- Helper: resolve subject by UUID or case-insensitive name (auto-creates if missing)
CREATE OR REPLACE FUNCTION public._resolve_subject_id(p_val TEXT)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uuid_regex CONSTANT TEXT := '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$';
  v_clean TEXT := TRIM(COALESCE(p_val, ''));
  v_id UUID;
BEGIN
  IF v_clean = '' THEN
    RETURN NULL;
  END IF;
  IF v_clean ~ v_uuid_regex THEN
    RETURN v_clean::UUID;
  END IF;
  SELECT id INTO v_id FROM public.subjects WHERE LOWER(TRIM(name)) = LOWER(v_clean) LIMIT 1;
  IF v_id IS NULL THEN
    INSERT INTO public.subjects (name) VALUES (v_clean)
    ON CONFLICT (name) DO NOTHING
    RETURNING id INTO v_id;
    IF v_id IS NULL THEN
      SELECT id INTO v_id FROM public.subjects WHERE LOWER(TRIM(name)) = LOWER(v_clean) LIMIT 1;
    END IF;
  END IF;
  RETURN v_id;
END;
$$;

-- Fix create_teacher RPC to resolve names/labels as well as UUIDs
-- (Matches the flexible resolution already used in update_teacher in 0004_edit_rpcs.sql)

CREATE OR REPLACE FUNCTION public.create_teacher(payload JSONB)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
  v_profile_id UUID;
  v_teacher_id UUID;
  v_employee_id TEXT;
  v_seq INT;
  v_item JSONB;
  v_subj_text TEXT;
  v_subj_id UUID;
  v_year_raw TEXT;
  v_year_id UUID;
  v_sec_id UUID;
  v_reporting_raw TEXT;
  v_reporting_id UUID;
  v_class_teacher_raw TEXT;
  v_class_teacher_section_id UUID;
  v_uuid_regex CONSTANT TEXT := '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$';
BEGIN
  IF v_role NOT IN ('super_admin', 'principal') THEN
    RAISE EXCEPTION 'Unauthorized: only principal or super_admin can create teachers';
  END IF;

  v_profile_id := COALESCE(NULLIF(payload->>'profile_id', '')::UUID, gen_random_uuid());

  -- Generate employee ID: EMP-YYYY-NNN
  SELECT COUNT(*) + 1 INTO v_seq FROM public.teachers;
  v_employee_id := 'EMP-' || TO_CHAR(CURRENT_DATE, 'YYYY') || '-' || LPAD(v_seq::TEXT, 3, '0');

  -- Resolve optional reporting_to UUID safely
  v_reporting_raw := NULLIF(payload->>'reporting_to', '');
  IF v_reporting_raw IS NOT NULL AND v_reporting_raw ~ v_uuid_regex THEN
    v_reporting_id := v_reporting_raw::UUID;
  END IF;

  -- Upsert profile
  INSERT INTO public.profiles (
    id, role, first_name, last_name, phone, avatar_url, is_active
  ) VALUES (
    v_profile_id,
    'teacher',
    payload->>'first_name',
    COALESCE(payload->>'last_name', ''),
    NULLIF(payload->>'phone', ''),
    NULLIF(payload->>'avatar_url', ''),
    COALESCE((payload->>'is_active')::BOOLEAN, TRUE)
  )
  ON CONFLICT (id) DO UPDATE SET
    first_name = EXCLUDED.first_name,
    last_name = EXCLUDED.last_name,
    phone = EXCLUDED.phone,
    avatar_url = EXCLUDED.avatar_url,
    is_active = EXCLUDED.is_active;

  -- Insert teacher row
  INSERT INTO public.teachers (
    profile_id, employee_id, middle_name, date_of_birth, gender,
    blood_group, marital_status, nationality, religion, aadhaar_number, pan_number,
    alternate_phone, email, current_address, permanent_address, city, state, pincode,
    emergency_contact_name, emergency_contact_phone, emergency_contact_relationship,
    designation, department, employment_type, joining_date, probation_end_date,
    reporting_to, status, resignation_date, teaching_license_number
  ) VALUES (
    v_profile_id,
    v_employee_id,
    NULLIF(payload->>'middle_name', ''),
    NULLIF(payload->>'date_of_birth', '')::DATE,
    NULLIF(payload->>'gender', ''),
    NULLIF(payload->>'blood_group', ''),
    NULLIF(payload->>'marital_status', ''),
    COALESCE(NULLIF(payload->>'nationality', ''), 'Indian'),
    NULLIF(payload->>'religion', ''),
    NULLIF(payload->>'aadhaar_number', ''),
    NULLIF(payload->>'pan_number', ''),
    NULLIF(payload->>'alternate_phone', ''),
    payload->>'email',
    NULLIF(payload->>'current_address', ''),
    NULLIF(payload->>'permanent_address', ''),
    NULLIF(payload->>'city', ''),
    NULLIF(payload->>'state', ''),
    NULLIF(payload->>'pincode', ''),
    NULLIF(payload->>'emergency_contact_name', ''),
    NULLIF(payload->>'emergency_contact_phone', ''),
    NULLIF(payload->>'emergency_contact_relationship', ''),
    payload->>'designation',
    NULLIF(payload->>'department', ''),
    COALESCE(NULLIF(payload->>'employment_type', '')::public.teacher_employment_type, 'full_time'),
    COALESCE(NULLIF(payload->>'joining_date', '')::DATE, CURRENT_DATE),
    NULLIF(payload->>'probation_end_date', '')::DATE,
    v_reporting_id,
    COALESCE(NULLIF(payload->>'status', '')::public.teacher_status, 'active'),
    NULLIF(payload->>'resignation_date', '')::DATE,
    NULLIF(payload->>'teaching_license_number', '')
  )
  RETURNING id INTO v_teacher_id;

  -- Qualifications
  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(payload->'qualifications', '[]'::JSONB))
  LOOP
    INSERT INTO public.teacher_qualifications (
      teacher_id, degree, specialization, institution, year_of_passing, percentage_or_grade
    ) VALUES (
      v_teacher_id,
      v_item->>'degree',
      NULLIF(v_item->>'specialization', ''),
      v_item->>'institution',
      NULLIF(v_item->>'year_of_passing', ''),
      NULLIF(v_item->>'percentage_or_grade', '')
    );
  END LOOP;

  -- Previous Experience
  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(payload->'experiences', '[]'::JSONB))
  LOOP
    INSERT INTO public.teacher_experience (
      teacher_id, organization, designation, from_date, to_date, reason_for_leaving
    ) VALUES (
      v_teacher_id,
      v_item->>'organization',
      NULLIF(v_item->>'designation', ''),
      (v_item->>'from_date')::DATE,
      (v_item->>'to_date')::DATE,
      NULLIF(v_item->>'reason_for_leaving', '')
    );
  END LOOP;

  -- Teachable Subjects (accepts UUID or subject name)
  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(payload->'teachable_subject_ids', '[]'::JSONB))
  LOOP
    v_subj_id := public._resolve_subject_id(v_item#>>'{}');

    IF v_subj_id IS NOT NULL THEN
      INSERT INTO public.teacher_subjects (teacher_id, subject_id)
      VALUES (v_teacher_id, v_subj_id)
      ON CONFLICT DO NOTHING;
    END IF;
  END LOOP;

  -- Class-Subject-Teacher Assignments (accepts UUIDs or names, defaults to current year)
  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(payload->'assignments', '[]'::JSONB))
  LOOP
    v_year_raw := NULLIF(v_item->>'academic_year_id', '');
    v_year_id := NULL;
    IF v_year_raw IS NOT NULL AND v_year_raw ~ v_uuid_regex THEN
      v_year_id := v_year_raw::UUID;
    ELSIF v_year_raw IS NOT NULL THEN
      SELECT id INTO v_year_id FROM public.academic_years WHERE name = v_year_raw LIMIT 1;
    END IF;
    IF v_year_id IS NULL THEN
      SELECT id INTO v_year_id FROM public.academic_years WHERE is_current = TRUE LIMIT 1;
    END IF;

    v_sec_id := NULL;
    IF COALESCE(v_item->>'section_id', '') ~ v_uuid_regex THEN
      v_sec_id := (v_item->>'section_id')::UUID;
    ELSE
      SELECT s.id INTO v_sec_id
      FROM public.sections s
      JOIN public.classes c ON c.id = s.class_id
      WHERE LOWER(TRIM(c.name)) = LOWER(TRIM(COALESCE(v_item->>'class_name', '')))
        AND LOWER(TRIM(s.name)) = LOWER(TRIM(COALESCE(v_item->>'section_name', '')))
      LIMIT 1;
    END IF;

    v_subj_id := public._resolve_subject_id(
      COALESCE(NULLIF(v_item->>'subject', ''), v_item->>'subject_id')
    );

    IF v_year_id IS NOT NULL AND v_sec_id IS NOT NULL AND v_subj_id IS NOT NULL THEN
      INSERT INTO public.class_subject_teachers (
        academic_year_id, section_id, subject_id, teacher_id
      ) VALUES (
        v_year_id, v_sec_id, v_subj_id, v_profile_id
      )
      ON CONFLICT DO NOTHING;
    END IF;
  END LOOP;

  -- Optional Class Teacher assignment (accepts UUID or "Class-Section" label)
  v_class_teacher_raw := NULLIF(payload->>'class_teacher_section_id', '');
  IF v_class_teacher_raw IS NOT NULL THEN
    IF v_class_teacher_raw ~ v_uuid_regex THEN
      v_class_teacher_section_id := v_class_teacher_raw::UUID;
    ELSE
      SELECT s.id INTO v_class_teacher_section_id
      FROM public.sections s
      JOIN public.classes c ON c.id = s.class_id
      WHERE (c.name || '-' || s.name) = v_class_teacher_raw
      LIMIT 1;
    END IF;

    IF v_class_teacher_section_id IS NOT NULL THEN
      UPDATE public.sections
      SET class_teacher_id = v_profile_id
      WHERE id = v_class_teacher_section_id;
    END IF;
  END IF;

  -- Documents
  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(payload->'documents', '[]'::JSONB))
  LOOP
    INSERT INTO public.teacher_documents (teacher_id, doc_type, file_name, file_url)
    VALUES (
      v_teacher_id,
      v_item->>'doc_type',
      NULLIF(v_item->>'file_name', ''),
      v_item->>'file_url'
    );
  END LOOP;

  -- Salary & Bank Details
  IF payload ? 'bank_details' AND payload->'bank_details' IS NOT NULL THEN
    INSERT INTO public.teacher_bank_details (
      teacher_id, basic_salary, allowances, deductions,
      bank_name, account_number, ifsc_code, account_holder_name, pf_number, esi_number
    ) VALUES (
      v_teacher_id,
      COALESCE((payload->'bank_details'->>'basic_salary')::NUMERIC, 0),
      COALESCE((payload->'bank_details'->>'allowances')::NUMERIC, 0),
      COALESCE((payload->'bank_details'->>'deductions')::NUMERIC, 0),
      NULLIF(payload->'bank_details'->>'bank_name', ''),
      NULLIF(payload->'bank_details'->>'account_number', ''),
      NULLIF(payload->'bank_details'->>'ifsc_code', ''),
      NULLIF(payload->'bank_details'->>'account_holder_name', ''),
      NULLIF(payload->'bank_details'->>'pf_number', ''),
      NULLIF(payload->'bank_details'->>'esi_number', '')
    );
  END IF;

  RETURN v_teacher_id;
END;
$$;

-- Also update update_teacher to use _resolve_subject_id and case-insensitive class/section matching
CREATE OR REPLACE FUNCTION public.update_teacher(
  p_teacher_id UUID,
  payload JSONB
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
  v_profile_id UUID;
  v_item JSONB;
  v_subj_id UUID;
  v_year_id UUID;
  v_sec_id UUID;
  v_reporting_raw TEXT;
  v_reporting_id UUID;
  v_class_teacher_raw TEXT;
  v_class_teacher_section_id UUID;
  v_uuid_regex CONSTANT TEXT := '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$';
BEGIN
  IF v_role NOT IN ('super_admin', 'principal') THEN
    RAISE EXCEPTION 'Unauthorized: only principal or super_admin can update teachers';
  END IF;

  SELECT profile_id INTO v_profile_id
  FROM public.teachers
  WHERE id = p_teacher_id;

  IF v_profile_id IS NULL THEN
    RAISE EXCEPTION 'Teacher not found';
  END IF;

  v_reporting_raw := NULLIF(payload->>'reporting_to', '');
  IF v_reporting_raw IS NOT NULL AND v_reporting_raw ~ v_uuid_regex THEN
    v_reporting_id := v_reporting_raw::UUID;
  END IF;

  UPDATE public.profiles
  SET
    first_name = COALESCE(NULLIF(payload->>'first_name', ''), first_name),
    last_name = COALESCE(payload->>'last_name', last_name),
    phone = NULLIF(payload->>'phone', ''),
    avatar_url = NULLIF(payload->>'avatar_url', ''),
    is_active = COALESCE((payload->>'is_active')::BOOLEAN, is_active),
    updated_at = NOW()
  WHERE id = v_profile_id;

  UPDATE public.teachers
  SET
    middle_name = NULLIF(payload->>'middle_name', ''),
    date_of_birth = NULLIF(payload->>'date_of_birth', '')::DATE,
    gender = NULLIF(payload->>'gender', ''),
    blood_group = NULLIF(payload->>'blood_group', ''),
    marital_status = NULLIF(payload->>'marital_status', ''),
    nationality = COALESCE(NULLIF(payload->>'nationality', ''), 'Indian'),
    religion = NULLIF(payload->>'religion', ''),
    aadhaar_number = NULLIF(payload->>'aadhaar_number', ''),
    pan_number = NULLIF(payload->>'pan_number', ''),
    alternate_phone = NULLIF(payload->>'alternate_phone', ''),
    email = COALESCE(NULLIF(payload->>'email', ''), email),
    current_address = NULLIF(payload->>'current_address', ''),
    permanent_address = NULLIF(payload->>'permanent_address', ''),
    city = NULLIF(payload->>'city', ''),
    state = NULLIF(payload->>'state', ''),
    pincode = NULLIF(payload->>'pincode', ''),
    emergency_contact_name = NULLIF(payload->>'emergency_contact_name', ''),
    emergency_contact_phone = NULLIF(payload->>'emergency_contact_phone', ''),
    emergency_contact_relationship = NULLIF(payload->>'emergency_contact_relationship', ''),
    designation = COALESCE(NULLIF(payload->>'designation', ''), designation),
    department = NULLIF(payload->>'department', ''),
    employment_type = COALESCE(NULLIF(payload->>'employment_type', '')::public.teacher_employment_type, employment_type),
    joining_date = COALESCE(NULLIF(payload->>'joining_date', '')::DATE, joining_date),
    probation_end_date = NULLIF(payload->>'probation_end_date', '')::DATE,
    reporting_to = v_reporting_id,
    status = COALESCE(NULLIF(payload->>'status', '')::public.teacher_status, status),
    resignation_date = NULLIF(payload->>'resignation_date', '')::DATE,
    teaching_license_number = NULLIF(payload->>'teaching_license_number', ''),
    updated_at = NOW()
  WHERE id = p_teacher_id;

  DELETE FROM public.teacher_qualifications WHERE teacher_id = p_teacher_id;
  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(payload->'qualifications', '[]'::JSONB))
  LOOP
    INSERT INTO public.teacher_qualifications (
      teacher_id, degree, specialization, institution, year_of_passing, percentage_or_grade
    ) VALUES (
      p_teacher_id,
      v_item->>'degree',
      NULLIF(v_item->>'specialization', ''),
      v_item->>'institution',
      NULLIF(v_item->>'year_of_passing', ''),
      NULLIF(v_item->>'percentage_or_grade', '')
    );
  END LOOP;

  DELETE FROM public.teacher_experience WHERE teacher_id = p_teacher_id;
  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(payload->'experiences', '[]'::JSONB))
  LOOP
    INSERT INTO public.teacher_experience (
      teacher_id, organization, designation, from_date, to_date, reason_for_leaving
    ) VALUES (
      p_teacher_id,
      v_item->>'organization',
      NULLIF(v_item->>'designation', ''),
      (v_item->>'from_date')::DATE,
      (v_item->>'to_date')::DATE,
      NULLIF(v_item->>'reason_for_leaving', '')
    );
  END LOOP;

  DELETE FROM public.teacher_subjects WHERE teacher_id = p_teacher_id;
  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(payload->'teachable_subject_ids', '[]'::JSONB))
  LOOP
    v_subj_id := public._resolve_subject_id(v_item#>>'{}');
    IF v_subj_id IS NOT NULL THEN
      INSERT INTO public.teacher_subjects (teacher_id, subject_id)
      VALUES (p_teacher_id, v_subj_id)
      ON CONFLICT DO NOTHING;
    END IF;
  END LOOP;

  SELECT id INTO v_year_id FROM public.academic_years WHERE is_current = TRUE LIMIT 1;
  IF v_year_id IS NULL THEN
    SELECT id INTO v_year_id FROM public.academic_years ORDER BY start_date DESC LIMIT 1;
  END IF;

  IF v_year_id IS NOT NULL THEN
    DELETE FROM public.class_subject_teachers
    WHERE teacher_id = v_profile_id AND academic_year_id = v_year_id;

    FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(payload->'assignments', '[]'::JSONB))
    LOOP
      v_sec_id := NULL;
      IF COALESCE(v_item->>'section_id', '') ~ v_uuid_regex THEN
        v_sec_id := (v_item->>'section_id')::UUID;
      ELSE
        SELECT s.id INTO v_sec_id
        FROM public.sections s
        JOIN public.classes c ON c.id = s.class_id
        WHERE LOWER(TRIM(c.name)) = LOWER(TRIM(COALESCE(v_item->>'class_name', '')))
          AND LOWER(TRIM(s.name)) = LOWER(TRIM(COALESCE(v_item->>'section_name', '')))
        LIMIT 1;
      END IF;

      v_subj_id := public._resolve_subject_id(
        COALESCE(NULLIF(v_item->>'subject', ''), v_item->>'subject_id')
      );

      IF v_sec_id IS NOT NULL AND v_subj_id IS NOT NULL THEN
        INSERT INTO public.class_subject_teachers (
          academic_year_id, section_id, subject_id, teacher_id
        ) VALUES (
          v_year_id, v_sec_id, v_subj_id, v_profile_id
        )
        ON CONFLICT DO NOTHING;
      END IF;
    END LOOP;
  END IF;

  UPDATE public.sections
  SET class_teacher_id = NULL
  WHERE class_teacher_id = v_profile_id;

  v_class_teacher_raw := NULLIF(payload->>'class_teacher_section_id', '');
  IF v_class_teacher_raw IS NOT NULL THEN
    IF v_class_teacher_raw ~ v_uuid_regex THEN
      v_class_teacher_section_id := v_class_teacher_raw::UUID;
    ELSE
      SELECT s.id INTO v_class_teacher_section_id
      FROM public.sections s
      JOIN public.classes c ON c.id = s.class_id
      WHERE LOWER(TRIM(c.name || '-' || s.name)) = LOWER(TRIM(v_class_teacher_raw))
      LIMIT 1;
    END IF;

    IF v_class_teacher_section_id IS NOT NULL THEN
      UPDATE public.sections
      SET class_teacher_id = v_profile_id
      WHERE id = v_class_teacher_section_id;
    END IF;
  END IF;

  DELETE FROM public.teacher_documents WHERE teacher_id = p_teacher_id;
  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(payload->'documents', '[]'::JSONB))
  LOOP
    INSERT INTO public.teacher_documents (teacher_id, doc_type, file_name, file_url)
    VALUES (
      p_teacher_id,
      v_item->>'doc_type',
      NULLIF(v_item->>'file_name', ''),
      v_item->>'file_url'
    );
  END LOOP;

  IF payload ? 'bank_details' AND payload->'bank_details' IS NOT NULL THEN
    INSERT INTO public.teacher_bank_details (
      teacher_id, basic_salary, allowances, deductions,
      bank_name, account_number, ifsc_code, account_holder_name, pf_number, esi_number
    ) VALUES (
      p_teacher_id,
      COALESCE((payload->'bank_details'->>'basic_salary')::NUMERIC, 0),
      COALESCE((payload->'bank_details'->>'allowances')::NUMERIC, 0),
      COALESCE((payload->'bank_details'->>'deductions')::NUMERIC, 0),
      NULLIF(payload->'bank_details'->>'bank_name', ''),
      NULLIF(payload->'bank_details'->>'account_number', ''),
      NULLIF(payload->'bank_details'->>'ifsc_code', ''),
      NULLIF(payload->'bank_details'->>'account_holder_name', ''),
      NULLIF(payload->'bank_details'->>'pf_number', ''),
      NULLIF(payload->'bank_details'->>'esi_number', '')
    )
    ON CONFLICT (teacher_id) DO UPDATE SET
      basic_salary = EXCLUDED.basic_salary,
      allowances = EXCLUDED.allowances,
      deductions = EXCLUDED.deductions,
      bank_name = EXCLUDED.bank_name,
      account_number = EXCLUDED.account_number,
      ifsc_code = EXCLUDED.ifsc_code,
      account_holder_name = EXCLUDED.account_holder_name,
      pf_number = EXCLUDED.pf_number,
      esi_number = EXCLUDED.esi_number,
      updated_at = NOW();
  END IF;

  RETURN p_teacher_id;
END;
$$;

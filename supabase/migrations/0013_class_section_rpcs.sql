-- Transactional Class & Section Save/Delete RPCs with Dependency Safety Checks
-- Depends on 0001_v1_schema.sql, 0006_attendance.sql, 0009_fees_schema.sql

-- ============================================================================
-- 1. Internal helper: verify a section has no linked data before deletion
-- ============================================================================

CREATE OR REPLACE FUNCTION public._assert_section_deletable(
  p_section_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_sec_name         TEXT;
  v_class_teacher_id UUID;
  v_enrollments      INT := 0;
  v_subject_teachers INT := 0;
  v_attendance       INT := 0;
  v_leaves           INT := 0;
  v_fees             INT := 0;
  v_reasons          TEXT[] := ARRAY[]::TEXT[];
BEGIN
  SELECT name, class_teacher_id
  INTO v_sec_name, v_class_teacher_id
  FROM public.sections
  WHERE id = p_section_id;

  IF v_sec_name IS NULL THEN
    RETURN;
  END IF;

  SELECT COUNT(*) INTO v_enrollments
  FROM public.student_enrollments
  WHERE section_id = p_section_id;

  SELECT COUNT(*) INTO v_subject_teachers
  FROM public.class_subject_teachers
  WHERE section_id = p_section_id;

  SELECT COUNT(*) INTO v_attendance
  FROM public.student_attendance
  WHERE section_id = p_section_id;

  SELECT COUNT(*) INTO v_leaves
  FROM public.leave_requests
  WHERE section_id = p_section_id;

  SELECT COUNT(*) INTO v_fees
  FROM public.student_fees sf
  JOIN public.student_enrollments se ON se.id = sf.enrollment_id
  WHERE se.section_id = p_section_id;

  IF v_enrollments > 0 THEN
    v_reasons := array_append(
      v_reasons,
      format(
        '%s %s enrolled',
        v_enrollments,
        CASE WHEN v_enrollments = 1 THEN 'student is' ELSE 'students are' END
      )
    );
  END IF;

  IF v_class_teacher_id IS NOT NULL THEN
    v_reasons := array_append(v_reasons, 'a class teacher is assigned');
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

  IF v_fees > 0 THEN
    v_reasons := array_append(v_reasons, 'fee records exist');
  END IF;

  IF array_length(v_reasons, 1) IS NOT NULL THEN
    RAISE EXCEPTION 'Can''t delete Section %, %.',
      v_sec_name,
      array_to_string(v_reasons, ', ');
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public._assert_section_deletable(UUID) FROM PUBLIC;

-- ============================================================================
-- 2. save_class: create/update class + insert/rename/delete sections atomically
-- ============================================================================
-- p_sections format: [{"id": "<uuid or null>", "name": "<section name>"}]

CREATE OR REPLACE FUNCTION public.save_class(
  p_class_id      UUID DEFAULT NULL,
  p_name          TEXT DEFAULT '',
  p_display_order INT DEFAULT NULL,
  p_sections      JSONB DEFAULT '[]'::jsonb
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role         public.user_role := public.get_my_role();
  v_name         TEXT := TRIM(COALESCE(p_name, ''));
  v_class_id     UUID;
  v_order        INT;
  v_dup_sec      TEXT;
  v_elem         JSONB;
  v_sec_id       UUID;
  v_sec_name     TEXT;
  v_keep_ids     UUID[] := ARRAY[]::UUID[];
  v_del_sec_id   UUID;
BEGIN
  IF v_role NOT IN ('super_admin', 'principal') THEN
    RAISE EXCEPTION 'Unauthorized: only principal or super_admin can manage classes';
  END IF;

  IF v_name = '' THEN
    RAISE EXCEPTION 'Class name is required';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.classes
    WHERE LOWER(TRIM(name)) = LOWER(v_name)
      AND (p_class_id IS NULL OR id <> p_class_id)
  ) THEN
    RAISE EXCEPTION 'Class "%" already exists', v_name;
  END IF;

  IF p_sections IS NULL
     OR jsonb_typeof(p_sections) <> 'array'
     OR jsonb_array_length(p_sections) = 0 THEN
    RAISE EXCEPTION 'At least one section is required';
  END IF;

  -- Validate non-empty section names
  FOR v_elem IN SELECT * FROM jsonb_array_elements(p_sections)
  LOOP
    v_sec_name := TRIM(COALESCE(v_elem->>'name', ''));
    IF v_sec_name = '' THEN
      RAISE EXCEPTION 'Section name cannot be empty';
    END IF;
  END LOOP;

  -- Validate no duplicate section names within the class (case-insensitive)
  SELECT MIN(TRIM(elem->>'name'))
  INTO v_dup_sec
  FROM jsonb_array_elements(p_sections) AS elem
  GROUP BY LOWER(TRIM(elem->>'name'))
  HAVING COUNT(*) > 1
  LIMIT 1;

  IF v_dup_sec IS NOT NULL THEN
    RAISE EXCEPTION 'Duplicate section name "%" in class', v_dup_sec;
  END IF;

  -- Create or update class
  IF p_class_id IS NULL THEN
    SELECT COALESCE(p_display_order, COALESCE(MAX(display_order), 0) + 1)
    INTO v_order
    FROM public.classes;

    INSERT INTO public.classes (name, display_order)
    VALUES (v_name, v_order)
    RETURNING id INTO v_class_id;
  ELSE
    UPDATE public.classes
    SET
      name = v_name,
      display_order = COALESCE(p_display_order, display_order),
      updated_at = NOW()
    WHERE id = p_class_id
    RETURNING id INTO v_class_id;

    IF v_class_id IS NULL THEN
      RAISE EXCEPTION 'Class not found';
    END IF;
  END IF;

  -- Collect existing section IDs to keep/update and verify ownership
  FOR v_elem IN SELECT * FROM jsonb_array_elements(p_sections)
  LOOP
    IF NULLIF(TRIM(COALESCE(v_elem->>'id', '')), '') IS NOT NULL THEN
      v_sec_id := (v_elem->>'id')::UUID;
      IF NOT EXISTS (
        SELECT 1 FROM public.sections
        WHERE id = v_sec_id AND class_id = v_class_id
      ) THEN
        RAISE EXCEPTION 'Section not found in this class';
      END IF;
      v_keep_ids := array_append(v_keep_ids, v_sec_id);
    END IF;
  END LOOP;

  -- Delete removed sections after verifying each has no linked data
  FOR v_del_sec_id IN
    SELECT id
    FROM public.sections
    WHERE class_id = v_class_id
      AND NOT (id = ANY(v_keep_ids))
  LOOP
    PERFORM public._assert_section_deletable(v_del_sec_id);
    DELETE FROM public.sections WHERE id = v_del_sec_id;
  END LOOP;

  -- Temporarily rename updated sections to avoid transient (class_id, name) collisions on swaps
  IF array_length(v_keep_ids, 1) IS NOT NULL THEN
    UPDATE public.sections
    SET name = '__tmp_' || id::text, updated_at = NOW()
    WHERE id = ANY(v_keep_ids);
  END IF;

  -- Apply final names to updated sections and insert new sections
  FOR v_elem IN SELECT * FROM jsonb_array_elements(p_sections)
  LOOP
    v_sec_name := TRIM(v_elem->>'name');
    IF NULLIF(TRIM(COALESCE(v_elem->>'id', '')), '') IS NOT NULL THEN
      v_sec_id := (v_elem->>'id')::UUID;
      UPDATE public.sections
      SET
        name = v_sec_name,
        class_teacher_id = CASE
          WHEN COALESCE((v_elem->>'clear_class_teacher')::BOOLEAN, FALSE) THEN NULL
          ELSE class_teacher_id
        END,
        updated_at = NOW()
      WHERE id = v_sec_id;
    ELSE
      INSERT INTO public.sections (class_id, name)
      VALUES (v_class_id, v_sec_name);
    END IF;
  END LOOP;

  RETURN v_class_id;
END;
$$;

GRANT EXECUTE ON FUNCTION public.save_class(UUID, TEXT, INT, JSONB) TO authenticated;

-- ============================================================================
-- 3. delete_class: delete a class only if no linked data exists
-- ============================================================================

CREATE OR REPLACE FUNCTION public.delete_class(
  p_class_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role             public.user_role := public.get_my_role();
  v_class_name       TEXT;
  v_enrollments      INT := 0;
  v_fee_structures   INT := 0;
  v_class_teachers   INT := 0;
  v_subject_teachers INT := 0;
  v_attendance       INT := 0;
  v_leaves           INT := 0;
  v_reasons          TEXT[] := ARRAY[]::TEXT[];
BEGIN
  IF v_role NOT IN ('super_admin', 'principal') THEN
    RAISE EXCEPTION 'Unauthorized: only principal or super_admin can delete classes';
  END IF;

  SELECT name INTO v_class_name
  FROM public.classes
  WHERE id = p_class_id;

  IF v_class_name IS NULL THEN
    RAISE EXCEPTION 'Class not found';
  END IF;

  SELECT COUNT(*) INTO v_enrollments
  FROM public.student_enrollments
  WHERE class_id = p_class_id;

  SELECT COUNT(DISTINCT fs.id) INTO v_fee_structures
  FROM public.fee_structures fs
  JOIN public.fee_structure_items fsi ON fsi.fee_structure_id = fs.id
  WHERE fs.class_id = p_class_id;

  SELECT COUNT(*) INTO v_class_teachers
  FROM public.sections
  WHERE class_id = p_class_id AND class_teacher_id IS NOT NULL;

  SELECT COUNT(*) INTO v_subject_teachers
  FROM public.class_subject_teachers cst
  JOIN public.sections s ON s.id = cst.section_id
  WHERE s.class_id = p_class_id;

  SELECT COUNT(*) INTO v_attendance
  FROM public.student_attendance sa
  JOIN public.sections s ON s.id = sa.section_id
  WHERE s.class_id = p_class_id;

  SELECT COUNT(*) INTO v_leaves
  FROM public.leave_requests lr
  JOIN public.sections s ON s.id = lr.section_id
  WHERE s.class_id = p_class_id;

  IF v_enrollments > 0 THEN
    v_reasons := array_append(
      v_reasons,
      format(
        '%s %s enrolled',
        v_enrollments,
        CASE WHEN v_enrollments = 1 THEN 'student is' ELSE 'students are' END
      )
    );
  END IF;

  IF v_class_teachers > 0 THEN
    v_reasons := array_append(v_reasons, 'class teacher(s) are assigned');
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

  IF v_fee_structures > 0 THEN
    v_reasons := array_append(
      v_reasons,
      format('%s fee structure(s) exist', v_fee_structures)
    );
  END IF;

  IF array_length(v_reasons, 1) IS NOT NULL THEN
    RAISE EXCEPTION 'Can''t delete %, %.',
      v_class_name,
      array_to_string(v_reasons, ', ');
  END IF;

  DELETE FROM public.classes WHERE id = p_class_id;
END;
$$;

GRANT EXECUTE ON FUNCTION public.delete_class(UUID) TO authenticated;

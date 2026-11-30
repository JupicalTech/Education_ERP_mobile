-- Performance Indexes for Attendance, Leave Requests, Notifications & RLS Lookups
-- Note: 0006_attendance.sql already defines:
--   idx_attendance_section_date (section_id, date)
--   idx_attendance_student_date (student_id, date DESC)
--   idx_attendance_year (academic_year_id)
--   idx_leave_requests_student (student_id, created_at DESC)
--   idx_leave_requests_section_status (section_id, status)
--   idx_notifications_recipient (recipient_id, is_read, created_at DESC)
-- Only non-duplicate, complementary indexes are added below.

-- Yearly per-student attendance aggregation (e.g. get_low_attendance_students)
CREATE INDEX IF NOT EXISTS idx_attendance_student_year
  ON public.student_attendance(student_id, academic_year_id);

-- Approved leave date-range lookups during roster & attendance submission
CREATE INDEX IF NOT EXISTS idx_leave_requests_approved_dates
  ON public.leave_requests(student_id, from_date, to_date)
  WHERE status = 'approved';

-- Principal pending leave queue across all sections
CREATE INDEX IF NOT EXISTS idx_leave_requests_status_created
  ON public.leave_requests(status, created_at DESC);

-- Absence notification deduplication & per-student notification queries
CREATE INDEX IF NOT EXISTS idx_notifications_dedup
  ON public.notifications(recipient_id, student_id, type, created_at DESC);

-- Teacher RLS & attendance section lookups
CREATE INDEX IF NOT EXISTS idx_sections_class_teacher
  ON public.sections(class_teacher_id)
  WHERE class_teacher_id IS NOT NULL;

-- Current-year section enrollment lookups in attendance RPCs
CREATE INDEX IF NOT EXISTS idx_enrollments_year_section
  ON public.student_enrollments(academic_year_id, section_id);

-- Guardian profile lookups in get_my_student_ids() & guardians_parent_self
CREATE INDEX IF NOT EXISTS idx_guardians_profile
  ON public.guardians(profile_id)
  WHERE profile_id IS NOT NULL;

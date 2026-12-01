---
name: education-erp-development
description: Blueprint, architecture decisions, database schema, RLS policies, and setup procedures for the Flutter + Supabase Education ERP project.
---

# Education ERP - Architecture & Implementation Guide

This guide documents the architecture, database schema, Row-Level Security (RLS) rules, setup steps, and current implementation status for the **Education ERP** built with **Flutter** and **Supabase**.

---

## 1. Project Overview & Tech Stack

* **Platform**: Cross-platform Flutter (Mobile for parents, students, and teachers; Responsive Web/Desktop for school management & fee clerks).
* **Backend**: Supabase (PostgreSQL, Auth, Storage, Realtime, Edge Functions).
* **Key Planned Integrations**: FCM (Push Notifications), Razorpay (Online Fee Payments).
* **Architectural Principle**: **Smart Backend, Dumb Client**. Business rules (ID generation, transactional multi-table writes, validation) and security constraints reside in PostgreSQL functions, triggers, and RLS policies rather than the Flutter client.
* **Tenancy Scope (Current)**: **Single-Institute**. Multi-institute (`institutes` / `institute_id`) was intentionally removed so V1 stays simple and focused on one school first.

---

## 2. Roles & Access Matrix

| Role | Primary User Interface | Responsibilities |
| :--- | :--- | :--- |
| **`super_admin`** | Web Dashboard | System configuration and admin oversight. |
| **`principal`** | Web & Mobile | Full academic management, classes & sections, students, teachers, approvals, notices. |
| **`fee_clerk`** | Web Dashboard | Fee structure setup, offline collection, receipts, dues tracking. |
| **`teacher`** | Mobile / Tablet | Section attendance, subject marks, student performance, homework. |
| **`parent`** | Mobile App | Tracking multi-child attendance, fee payments, receipts, notices. |
| **`student`** | Mobile / Web | Viewing personal attendance, report cards, fees, assignments. |

---

## 3. Database Architecture & Migrations

We build the database **incrementally** — tables and RPCs for each module are added only when that module is wired. All SQL migrations live in `supabase/migrations/` and **must be run in order**:

### Migration 1: `supabase/migrations/0001_v1_schema.sql`
Creates the foundational enum, core tables, RLS helper functions, and base RLS policies for **Auth, Classes/Subjects, and Students**:
* **Enum**: `user_role` (`'super_admin'`, `'principal'`, `'fee_clerk'`, `'teacher'`, `'student'`, `'parent'`)
* **Core Tables**:
  1. `academic_years`: Session tracker (`id`, `name`, `start_date`, `end_date`, `is_current`).
  2. `profiles`: Extends `auth.users` (`id -> auth.users.id`, `role`, `first_name`, `last_name`, `phone`, `avatar_url`, `is_active`).
  3. `classes` & `sections`: Academic hierarchy (`classes`: `name`, `display_order`; `sections`: `class_id`, `name`, `class_teacher_id`).
  4. `subjects` & `class_subject_teachers`: Subject definitions and teacher-to-section allocations per academic year.
  5. `students`, `student_enrollments`, `student_parents`: Core student records, yearly class/section enrollments, and parent/guardian links.

*(Attendance, Fees, and Notices tables are not in `0001` yet — they will be added in dedicated migrations when those modules are wired.)*

### Migration 2: `supabase/migrations/0002_student_admission.sql`
Extends student admissions with full demographics and transactional creation:
* Extends `students` with personal, admission, address, emergency contact, transport, and `sibling_ids` fields.
* Adds `guardians` (supports parents without auth profiles at admission time), `student_previous_schools`, `student_documents`, and `student_medical_info` (isolated with stricter RLS excluding `fee_clerk` reads).
* Adds `create_student_admission(payload jsonb)` RPC to insert the student, enrollment, guardians, previous schools, medical info, and documents in a single transaction and auto-generate `ADM-YYYY-NNNN`.

### Migration 3: `supabase/migrations/0003_teachers.sql`
Adds staff/teacher management and transactional RPCs:
* Adds `teacher_employment_type` and `teacher_status` enums.
* Adds `teachers` (1:1 with `profiles`), `teacher_qualifications`, `teacher_experience`, `teacher_documents`, `teacher_subjects`, `teacher_bank_details` (strictly `principal` / `super_admin` only), and `teacher_directory` view.
* Adds `create_teacher(payload jsonb)` RPC (auto-generates `EMP-YYYY-NNN`, upserts `profiles`, creates teacher + related records, and updates `sections.class_teacher_id`) and `set_teacher_active(p_teacher_id, p_is_active)` RPC for soft activation/deactivation.

### Edge Function: `supabase/functions/create-teacher-account/index.ts`
Uses the Supabase Service Role key to create an `auth.users` account for a new teacher and invoke `create_teacher`.

### Migration 4: `supabase/migrations/0004_edit_rpcs.sql`
Adds transactional edit RPCs matching the create flows:
* `update_student_admission(p_student_id, payload)`: Updates `students`, upserts `student_enrollments`, replaces `guardians` / `student_parents`, `student_previous_schools`, `student_documents`, and updates `student_medical_info` (strictly `principal` / `super_admin` only; `fee_clerk` cannot touch medical info).
* `update_teacher(p_teacher_id, payload)`: Strictly `principal` / `super_admin` only; updates `profiles` & `teachers`, replaces `teacher_qualifications`, `teacher_experience`, `teacher_subjects`, `class_subject_teachers`, `teacher_documents`, updates `sections.class_teacher_id`, and upserts `teacher_bank_details`.

### Migration 5: `supabase/migrations/0005_academic_years_and_mappings.sql`
* Enforces at most one current academic year at the DB level via partial unique index `idx_academic_years_single_current` (`WHERE is_current = TRUE`).
* Adds `save_academic_year(p_id, p_name, p_start_date, p_end_date, p_is_current)` and `set_current_academic_year(p_academic_year_id)` RPCs (`principal` / `super_admin` only).
* Adds `assign_section_subject_teacher(p_section_id, p_subject_id, p_teacher_profile_id, p_academic_year_id)` RPC to map subjects & teachers to sections for the current academic year.

### Migration 6: `supabase/migrations/0006_attendance.sql`
Adds daily attendance, leave requests, absence notifications, and reporting RPCs:
* **Enums**: `attendance_status` (`'present'`, `'absent'`, `'late'`, `'half_day'`, `'leave'`), `leave_request_status` (`'pending'`, `'approved'`, `'rejected'`).
* **Tables**: `student_attendance` (unique on `(student_id, date)`, tied to `section_id` and `academic_year_id`), `leave_requests`, and `notifications` (ready for future push/SMS).
* **RLS**: Teachers can read/mark attendance and review leave only for their `class_teacher_id` sections; parents/students read via `get_my_student_ids()`; `principal`/`super_admin` have full access; `fee_clerk` has no attendance access.
* **RPCs**: `get_attendance_sections`, `get_section_attendance_roster`, `submit_section_attendance` (idempotent bulk upsert accepting exceptions + creating absence notifications for linked parents), `submit_leave_request`, `review_leave_request` (auto-marks `'leave'` on approved dates), `get_daily_attendance_summary`, `get_student_monthly_attendance`, `get_low_attendance_students`, and `get_attendance_dashboard_stats`.

### Migration 7: `supabase/migrations/0007_rls_fixes.sql`
* Hardens `profiles_self_update` so non-admins cannot change their own `role` or `is_active`.
* Updates `get_my_student_ids()` to also resolve students linked via `guardians.profile_id`.
* Restricts `update_student_admission` strictly to `super_admin` and `principal`.
* Scopes `get_student_monthly_attendance` for teachers to their `class_teacher_id` sections.

### Migration 8: `supabase/migrations/0008_indexes.sql`
* Adds non-duplicate performance indexes for attendance aggregation, approved leave date-range lookups, pending leave queues, notification deduplication, `sections(class_teacher_id)`, `student_enrollments(academic_year_id, section_id)`, and `guardians(profile_id)`.

### Migration 9: `supabase/migrations/0009_fees_schema.sql`
* **Enums**: `fee_frequency`, `fee_status`, `payment_mode`, `payment_status`, `concession_type`, `concession_value_type`, `concession_status`, `late_fine_type`.
* **Tables**: `school_settings` (single-row school & late fine config), `fee_heads` (seeded with Tuition, Admission, Annual, Transport, Exam, Lab, Activity, Caution Deposit), `fee_structures`, `fee_structure_items`, `transport_routes`, `student_transport`, `student_fees`, `concessions`, `payments` (with nullable Razorpay gateway columns), `payment_items`, and `receipt_counters`.
* **RLS**: `super_admin` / `principal` full access; `fee_clerk` can manage setup/transport/fees, request concessions, and read payments (cannot approve concessions, cancel payments, or edit `school_settings`); `teacher` has zero access; `parent` / `student` have read-only access to their own `student_fees`, `payments`, and `payment_items` via `get_my_student_ids()`. Direct client `UPDATE`/`DELETE` on `payments` is blocked.

### Migration 10: `supabase/migrations/0010_fees_rpcs.sql`
* **RPCs**: `save_fee_structure`, `generate_student_fees` (plus `generate_section_fees`, `generate_class_fees`, and `AFTER INSERT` trigger on `student_enrollments`), `request_concession`, `review_concession` (`principal` / `super_admin` only), `calc_late_fine`, `collect_fee_payment` (row-locked `RC/<year>/NNNNNN` counter + parent notification), `cancel_payment` (`principal` / `super_admin` only), `get_student_fee_summary`, `get_student_fee_ledger`, `get_receipt`, `get_due_list`, `get_daily_collection`, `get_collection_report`, `get_fees_dashboard_stats`, and `send_due_reminders`.

### Migration 11–12: `0011_fix_create_teacher_rpc.sql` & `0012_concession_types.sql`
* Fixes `create_teacher` RPC and adds configurable `concession_types`.

### Migration 13: `supabase/migrations/0013_class_section_rpcs.sql`
* Adds `save_class(p_class_id, p_name, p_display_order, p_sections)` and `delete_class(p_class_id)` (`principal` / `super_admin` only).
* Creates/updates classes and sections atomically, preserves section IDs on rename, supports `clear_class_teacher`, and blocks deleting any class/section with enrolled students, assigned `class_teacher_id`, subject-teacher mappings, attendance/leave records, or active fee structures (`fee_structure_items`).

### Migration 14: `supabase/migrations/0014_delete_teacher_student_rpcs.sql`
* Adds `delete_teacher(p_teacher_id)` and `delete_student(p_student_id)` (`principal` / `super_admin` only) with dependency checks (unpaid auto-generated `student_fees` with `paid_amount = 0` do not block deleting a student).

### Migration 15: `supabase/migrations/0015_delete_academic_year_rpc.sql`
* Adds `delete_academic_year(p_academic_year_id)` (`principal` / `super_admin` only), blocking if `is_current` or linked enrollments, mappings, attendance/leaves, or fee/payment records exist.

### Migration 16: `supabase/migrations/0016_delete_fee_rpcs.sql`
* Adds `delete_fee_structure(p_academic_year_id, p_class_id)` and `delete_student_fee(p_student_fee_id)` (`super_admin` / `principal` / `fee_clerk`), protecting paid fee records while allowing cleanup of unpaid dues and structures.

### Migration 17: `supabase/migrations/0017_admissions_schema.sql`
* Adds `lead_status` enum and `admission_enquiries` table with RLS (`super_admin`, `principal`, `fee_clerk`).

---

## 4. Row-Level Security (RLS) Blueprint

Two `SECURITY DEFINER` helper functions are defined in `0001_v1_schema.sql`:

* `public.get_my_role()`: Returns the logged-in user's `user_role` from `profiles`.
* `public.get_my_student_ids()`: Returns all `student_id`s linked to the logged-in parent via `student_parents`, plus the user's own student record if `students.profile_id = auth.uid()`. Use `student_id IN (SELECT public.get_my_student_ids())` in policies.

### Access Rules Summary
* **Super Admins & Principals**: Full read/write access to all tables (`profiles`, `classes`, `sections`, `subjects`, `students`, `teachers`, etc.).
* **Fee Clerks**: Full CRUD on student admissions (`students`, `guardians`, `student_parents`, `student_previous_schools`, `student_documents`); excluded from reading `student_medical_info` and `teacher_bank_details`.
* **Teachers**: Read-only access to students and their own teacher record.
* **Parents & Students**: Scoped read-only access strictly to records belonging to `get_my_student_ids()`.

---

## 5. Setup & Onboarding Guide (For New Developers)

### A. Flutter App Setup
1. **Environment file**: Create `.env` in the project root with your Supabase credentials (use the base project URL without `/rest/v1/`):
   ```env
   SUPABASE_URL=https://your-project.supabase.co
   SUPABASE_ANON_KEY=your-anon-key
   ```
2. **Startup order** (`lib/main.dart`):
   `WidgetsFlutterBinding.ensureInitialized()` → `dotenv.load()` → `Supabase.initialize()` → `runApp(ProviderScope(child: App()))`.
3. **App root** (`lib/app.dart`): `ConsumerWidget` returning `MaterialApp.router` with `AppTheme.light` / `AppTheme.dark` and `routerProvider`.
4. **Supabase client** (`lib/core/network/supabase_client.dart`): Exposes `supabaseProvider`. All repositories read the client from this provider, never `Supabase.instance` directly.

### B. Folder Structure
```text
lib/
  main.dart, app.dart
  core/
    config/env.dart
    network/supabase_client.dart
    router/app_router.dart
    theme/{app_colors,app_spacing,app_text_styles,app_theme}.dart
    widgets/ (ResponsiveScaffold, AppCard, StatCard, StatusChip, AppButton, AppTextField, etc.)
  features/
    auth/{data,presentation,providers}
    home/{data,providers} + 6 role home screens
    academic_years/{data,presentation,providers}
    classes/{data,presentation,providers}
    subjects/{data,presentation,providers}
    admissions/{data,presentation,providers}
    students/{data,presentation,providers}
    teachers/{data,presentation,providers}
    attendance/{data,presentation,providers}
    fees/{data,presentation,providers}
```

### C. Backend Setup Order (Fresh Supabase Project)
1. In **Supabase SQL Editor**, run all migrations in exact order:
   1. `supabase/migrations/0001_v1_schema.sql`
   2. `supabase/migrations/0002_student_admission.sql`
   3. `supabase/migrations/0003_teachers.sql`
   4. `supabase/migrations/0004_edit_rpcs.sql`
   5. `supabase/migrations/0005_academic_years_and_mappings.sql`
   6. `supabase/migrations/0006_attendance.sql`
   7. `supabase/migrations/0007_rls_fixes.sql`
   8. `supabase/migrations/0008_indexes.sql`
   9. `supabase/migrations/0009_fees_schema.sql`
   10. `supabase/migrations/0010_fees_rpcs.sql`
   11. `supabase/migrations/0011_fix_create_teacher_rpc.sql`
   12. `supabase/migrations/0012_concession_types.sql`
   13. `supabase/migrations/0013_class_section_rpcs.sql`
   14. `supabase/migrations/0014_delete_teacher_student_rpcs.sql`
   15. `supabase/migrations/0015_delete_academic_year_rpc.sql`
   16. `supabase/migrations/0016_delete_fee_rpcs.sql`
   17. `supabase/migrations/0017_admissions_schema.sql`
2. Deploy the Edge Function: `supabase/functions/create-teacher-account/index.ts` (required for creating teacher Auth accounts).
3. *(Optional)* Run `supabase/tests/rls_checks.sql`, `supabase/tests/fees_checks.sql`, and `supabase/tests/class_section_checks.sql` in the SQL Editor to verify RLS and RPC access rules across all roles (each runs inside a transaction and rolls back).
3. **Create your first login user** (no seed/demo data required):
   - Create an Auth user in **Authentication → Users** (with Auto Confirm enabled) and copy their UID.
   - Insert their `profiles` row:
     ```sql
     INSERT INTO public.profiles (id, role, first_name, last_name)
     VALUES ('YOUR_USER_UID_HERE'::UUID, 'principal', 'Admin', 'User');
     ```
   - Log in as Principal and create Classes & Sections directly from the **Classes** tab in the app.

---

## 6. Implementation Status

### Completed Frontend & Architecture
1. `UserRole` enum + `Profile` model matching `user_role` DB enum.
2. `AuthRepository` (`StubAuthRepository` + `SupabaseAuthRepository`) and Riverpod auth providers (`authStateProvider`, `currentProfileProvider`, `loginControllerProvider`).
3. `go_router` (`routerProvider`) with role-based redirect guards (logged out → `/login`, logged in → role home, cross-role routes blocked).
4. Design system (`core/theme/`), shared widgets (`core/widgets/`), and `ResponsiveScaffold` (bottom `NavigationBar` < 900px, `NavigationRail` ≥ 900px).
5. `LoginScreen` (email/password + 5 quick-login role buttons for `Principal`, `Fee Clerk`, `Teacher`, `Student`, `Parent` signing in via `<role>@school.edu` / `password123`) + 6 role home screens.
6. V1 feature UIs: **Academic Years** (create/edit/delete sessions with April–March default or custom dates, set current year), **Classes & Sections** (full-screen create/edit `ClassFormScreen` with quick-fill chips, `display_order`, section rename/add/remove, unassign class teacher, and safe delete), **Subjects & Teacher Mapping** (CRUD subjects + assign section-subject-teacher for current year), **Students** (directory, detail/edit/delete, multi-step admission), **Teachers** (directory, 7-step form, detail/edit/delete, activate/deactivate), **Attendance** (section roll-call), **Fees** (setup/delete structure, dues & collection, delete unpaid dues), **Admissions** (create/edit/delete enquiries).

### Backend Wiring Status
* **Live on Supabase**:
  * **Auth** (`lib/features/auth/providers/auth_providers.dart` → `SupabaseAuthRepository`)
  * **Academic Years** (`lib/features/academic_years/providers/academic_years_providers.dart` → `SupabaseAcademicYearsRepository`)
  * **Classes & Sections** (`lib/features/classes/providers/classes_providers.dart` → `SupabaseClassesRepository`)
  * **Subjects & Section-Teacher Mapping** (`lib/features/subjects/providers/subjects_providers.dart` → `SupabaseSubjectsRepository`)
  * **Students** (`lib/features/students/providers/students_providers.dart` → `SupabaseStudentsRepository`, including `create_student_admission` & `update_student_admission` RPCs)
  * **Teachers** (`lib/features/teachers/providers/teachers_providers.dart` → `SupabaseTeachersRepository`, including `create_teacher`, `update_teacher`, & `set_teacher_active` RPCs)
  * **Attendance** (`lib/features/attendance/providers/attendance_providers.dart` → `SupabaseAttendanceRepository`: section roll-call, leave requests & approvals, parent/student views, principal reports, and home attendance stats)
  * **Fees** (`lib/features/fees/providers/fees_providers.dart` → `SupabaseFeesRepository`: fee setup, transport routes, fee generation, collection, PDF receipts, due list & reminders, concessions, daily/head-wise reports, school/fine settings, parent/student fee ledger, and Principal/Fee Clerk dashboard stats)
  * **Admissions** (`lib/features/admissions/providers/admissions_providers.dart` → `SupabaseAdmissionsRepository`: enquiry CRUD, stage updates, follow-up notes)
* **Still using Stub / Dummy Data**:
  * **Home Dashboard (non-attendance/non-fee stats)** (`features/home/`)
  * **Notices**

### Cleanup Pass Done (Pre-Fees)
* **RLS Audit & Fixes**: Audited `0001`–`0006`, added `supabase/migrations/0007_rls_fixes.sql`, and created `supabase/tests/rls_checks.sql` for role-based RLS/RPC verification.
* **Indexes**: Added complementary attendance, leave, notification, and RLS lookup indexes in `supabase/migrations/0008_indexes.sql` without duplicating `0006` indexes.

### Next Steps
1. Wire **Admissions**, **Home** (remaining non-attendance/non-fee stats), and **Notices** to Supabase.
2. Integrate **Razorpay** online payments (columns already prepared on `payments`) and **FCM** push notifications.

---

## 7. Conventions
* **State management**: Riverpod (`Notifier`, `AsyncNotifier`, `Provider`). No `setState` for app-level state.
* **Navigation**: `go_router`.
* **Structure**: Feature-first folders (`data/`, `providers/`, `presentation/`).
* **Database writes**: Multi-table writes go through PostgreSQL functions called via `.rpc()`, not multiple sequential client inserts.

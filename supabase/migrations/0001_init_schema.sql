-- Music School Management — initial schema
-- Tables: profiles, rooms, recurring_slots, lessons, reschedule_requests, student_notes
-- Plus: teacher_monthly_hours view (payroll report) and RLS policies for all roles.

-- ============================================================================
-- Extensions
-- ============================================================================
create extension if not exists "pgcrypto";

-- ============================================================================
-- Enums
-- ============================================================================
create type public.user_role as enum ('admin', 'teacher', 'student');
create type public.instrument as enum ('drums', 'vocals', 'piano', 'guitar', 'ensemble', 'other');
create type public.experience_level as enum ('beginner', 'intermediate', 'advanced');
create type public.dominant_hand as enum ('left', 'right');
create type public.slot_type as enum ('lesson', 'availability');
create type public.lesson_status as enum (
  'scheduled', 'attended', 'excused_absence', 'no_show', 'cancelled', 'rescheduled'
);
create type public.reschedule_status as enum ('pending', 'approved', 'declined', 'cancelled');

-- Lesson statuses that still occupy a room/teacher (used by the collision engine).
-- 'cancelled' frees up the slot; every other status still holds it.

-- ============================================================================
-- profiles — one row per auth user, role-specific columns are nullable
-- ============================================================================
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  role public.user_role not null,
  full_name text not null,
  email text not null,
  phone text,
  avatar_url text,
  preferred_locale text not null default 'he',

  -- teacher-only
  instruments public.instrument[] not null default '{}',
  hourly_rate numeric(10, 2),

  -- student-only
  date_of_birth date,
  experience_level public.experience_level,
  dominant_hand public.dominant_hand,

  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on column public.profiles.dominant_hand is
  'Critical for drum/guitar setup orientation; relevant to student profiles.';

-- ============================================================================
-- rooms
-- ============================================================================
create table public.rooms (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  supported_instruments public.instrument[] not null default '{}',
  capacity smallint not null default 1,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ============================================================================
-- recurring_slots — weekly template: fixed teacher/student lessons, or a
-- teacher's open availability window for ad-hoc/makeup booking.
-- ============================================================================
create table public.recurring_slots (
  id uuid primary key default gen_random_uuid(),
  slot_type public.slot_type not null default 'lesson',
  teacher_id uuid not null references public.profiles (id) on delete cascade,
  student_id uuid references public.profiles (id) on delete cascade,
  room_id uuid references public.rooms (id) on delete set null,
  instrument public.instrument,
  day_of_week smallint not null check (day_of_week between 0 and 6), -- 0 = Sunday
  start_time time not null,
  end_time time not null,
  duration_minutes smallint not null check (duration_minutes in (30, 45, 60)),
  valid_from date not null default current_date,
  valid_until date,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint recurring_slots_time_order check (end_time > start_time),
  constraint recurring_slots_valid_range check (valid_until is null or valid_until >= valid_from),
  -- a fixed weekly lesson must have its student/room/instrument set;
  -- an open availability window has no student yet.
  constraint recurring_slots_lesson_requires_details check (
    slot_type = 'availability'
    or (student_id is not null and room_id is not null and instrument is not null)
  )
);

create index recurring_slots_teacher_day_idx on public.recurring_slots (teacher_id, day_of_week);
create index recurring_slots_student_idx on public.recurring_slots (student_id);

-- ============================================================================
-- lessons — materialized occurrence of a recurring slot, or a one-off/ad-hoc
-- booking. Overrides/exceptions to the weekly template (different room,
-- rescheduled time, cancellation) live here as rows that diverge from their
-- recurring_slot_id template, flagged by is_exception.
-- ============================================================================
create table public.lessons (
  id uuid primary key default gen_random_uuid(),
  recurring_slot_id uuid references public.recurring_slots (id) on delete set null,
  teacher_id uuid not null references public.profiles (id) on delete cascade,
  student_id uuid not null references public.profiles (id) on delete cascade,
  room_id uuid not null references public.rooms (id) on delete restrict,
  instrument public.instrument not null,
  lesson_date date not null,
  start_time time not null,
  end_time time not null,
  status public.lesson_status not null default 'scheduled',
  is_exception boolean not null default false,
  cancel_reason text,
  cancelled_at timestamptz,
  cancelled_by uuid references public.profiles (id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint lessons_time_order check (end_time > start_time)
);

create index lessons_room_date_idx on public.lessons (room_id, lesson_date);
create index lessons_teacher_date_idx on public.lessons (teacher_id, lesson_date);
create index lessons_student_date_idx on public.lessons (student_id, lesson_date);
create index lessons_recurring_slot_idx on public.lessons (recurring_slot_id);

-- ============================================================================
-- reschedule_requests — student-initiated request to move a lesson into a
-- teacher's published availability (only actionable > 24h before the lesson;
-- enforced in the application layer, which also fronts the < 24h notice to
-- contact the school coordinator instead).
-- ============================================================================
create table public.reschedule_requests (
  id uuid primary key default gen_random_uuid(),
  original_lesson_id uuid not null references public.lessons (id) on delete cascade,
  student_id uuid not null references public.profiles (id) on delete cascade,
  teacher_id uuid not null references public.profiles (id) on delete cascade,
  proposed_recurring_slot_id uuid references public.recurring_slots (id) on delete set null,
  proposed_date date not null,
  proposed_start_time time not null,
  proposed_end_time time not null,
  proposed_room_id uuid references public.rooms (id) on delete set null,
  status public.reschedule_status not null default 'pending',
  student_note text,
  teacher_response_note text,
  requested_at timestamptz not null default now(),
  responded_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint reschedule_requests_time_order check (proposed_end_time > proposed_start_time)
);

create index reschedule_requests_teacher_status_idx on public.reschedule_requests (teacher_id, status);
create index reschedule_requests_student_idx on public.reschedule_requests (student_id);

-- ============================================================================
-- student_notes — teacher's notes on a student, optionally tied to one lesson
-- ============================================================================
create table public.student_notes (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.profiles (id) on delete cascade,
  teacher_id uuid not null references public.profiles (id) on delete cascade,
  lesson_id uuid references public.lessons (id) on delete set null,
  note_text text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index student_notes_student_idx on public.student_notes (student_id);
create index student_notes_teacher_idx on public.student_notes (teacher_id);

-- ============================================================================
-- updated_at trigger
-- ============================================================================
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger set_updated_at before update on public.profiles
  for each row execute function public.set_updated_at();
create trigger set_updated_at before update on public.rooms
  for each row execute function public.set_updated_at();
create trigger set_updated_at before update on public.recurring_slots
  for each row execute function public.set_updated_at();
create trigger set_updated_at before update on public.lessons
  for each row execute function public.set_updated_at();
create trigger set_updated_at before update on public.reschedule_requests
  for each row execute function public.set_updated_at();
create trigger set_updated_at before update on public.student_notes
  for each row execute function public.set_updated_at();

-- ============================================================================
-- Payroll reporting view — total conducted hours vs. cancellations per
-- teacher per month (Role A: Monthly hours report)
-- ============================================================================
create or replace view public.teacher_monthly_hours as
select
  teacher_id,
  date_trunc('month', lesson_date)::date as month,
  count(*) filter (where status = 'attended') as attended_count,
  coalesce(sum(extract(epoch from (end_time - start_time)) / 3600.0)
    filter (where status = 'attended'), 0) as attended_hours,
  count(*) filter (where status = 'excused_absence') as excused_absence_count,
  count(*) filter (where status = 'no_show') as no_show_count,
  count(*) filter (where status = 'cancelled') as cancelled_count
from public.lessons
group by teacher_id, date_trunc('month', lesson_date);

-- ============================================================================
-- Row-Level Security
-- ============================================================================

-- SECURITY DEFINER helper avoids RLS recursion when policies need to read
-- the caller's own role out of `profiles`.
create or replace function public.current_role()
returns public.user_role
language sql
stable
security definer
set search_path = public
as $$
  select role from public.profiles where id = auth.uid();
$$;

alter table public.profiles enable row level security;
alter table public.rooms enable row level security;
alter table public.recurring_slots enable row level security;
alter table public.lessons enable row level security;
alter table public.reschedule_requests enable row level security;
alter table public.student_notes enable row level security;

-- profiles
create policy "profiles_select_admin" on public.profiles
  for select using (public.current_role() = 'admin');
create policy "profiles_select_self" on public.profiles
  for select using (id = auth.uid());
create policy "profiles_select_related" on public.profiles
  -- teachers/students can see profiles of people they share a lesson with
  for select using (
    exists (
      select 1 from public.lessons l
      where (l.teacher_id = auth.uid() and l.student_id = profiles.id)
         or (l.student_id = auth.uid() and l.teacher_id = profiles.id)
    )
  );
create policy "profiles_update_self" on public.profiles
  for update using (id = auth.uid()) with check (id = auth.uid());
create policy "profiles_all_admin" on public.profiles
  for all using (public.current_role() = 'admin') with check (public.current_role() = 'admin');

-- rooms — readable by anyone signed in, writable by admins only
create policy "rooms_select_authenticated" on public.rooms
  for select using (auth.uid() is not null);
create policy "rooms_write_admin" on public.rooms
  for all using (public.current_role() = 'admin') with check (public.current_role() = 'admin');

-- recurring_slots
create policy "recurring_slots_select_admin" on public.recurring_slots
  for select using (public.current_role() = 'admin');
create policy "recurring_slots_select_teacher" on public.recurring_slots
  for select using (teacher_id = auth.uid());
create policy "recurring_slots_select_student" on public.recurring_slots
  -- students may also see teachers' open availability windows to request a reschedule into
  for select using (student_id = auth.uid() or slot_type = 'availability');
create policy "recurring_slots_write_teacher" on public.recurring_slots
  for all using (teacher_id = auth.uid()) with check (teacher_id = auth.uid());
create policy "recurring_slots_write_admin" on public.recurring_slots
  for all using (public.current_role() = 'admin') with check (public.current_role() = 'admin');

-- lessons
create policy "lessons_select_admin" on public.lessons
  for select using (public.current_role() = 'admin');
create policy "lessons_select_teacher" on public.lessons
  for select using (teacher_id = auth.uid());
create policy "lessons_select_student" on public.lessons
  for select using (student_id = auth.uid());
create policy "lessons_write_teacher" on public.lessons
  for all using (teacher_id = auth.uid()) with check (teacher_id = auth.uid());
create policy "lessons_write_admin" on public.lessons
  for all using (public.current_role() = 'admin') with check (public.current_role() = 'admin');

-- reschedule_requests
create policy "reschedule_requests_select_admin" on public.reschedule_requests
  for select using (public.current_role() = 'admin');
create policy "reschedule_requests_select_participant" on public.reschedule_requests
  for select using (student_id = auth.uid() or teacher_id = auth.uid());
create policy "reschedule_requests_insert_student" on public.reschedule_requests
  for insert with check (student_id = auth.uid());
create policy "reschedule_requests_update_teacher" on public.reschedule_requests
  -- teacher accepts/declines
  for update using (teacher_id = auth.uid()) with check (teacher_id = auth.uid());
create policy "reschedule_requests_update_student_cancel" on public.reschedule_requests
  -- student may only withdraw their own pending request
  for update using (student_id = auth.uid() and status = 'pending')
  with check (student_id = auth.uid() and status = 'cancelled');
create policy "reschedule_requests_write_admin" on public.reschedule_requests
  for all using (public.current_role() = 'admin') with check (public.current_role() = 'admin');

-- student_notes — teacher's working notes; visible to the author and admins
create policy "student_notes_select_admin" on public.student_notes
  for select using (public.current_role() = 'admin');
create policy "student_notes_all_teacher" on public.student_notes
  for all using (teacher_id = auth.uid()) with check (teacher_id = auth.uid());

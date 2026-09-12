# Music School Management (MVP)

Mobile-first web app for a music school: admins manage rooms/teachers,
teachers run their schedule and student notes, students book and reschedule
lessons.

**Stack:** Next.js (App Router) + TypeScript, Tailwind CSS + shadcn/ui,
Supabase (Postgres + Auth + RLS), date-fns.

## Status: Step 1 — data model & collision engine

- `supabase/migrations/0001_init_schema.sql` — full Postgres schema
  (`profiles`, `rooms`, `recurring_slots`, `lessons`, `reschedule_requests`,
  `student_notes`), a `teacher_monthly_hours` payroll view, and row-level
  security policies for the admin/teacher/student roles.
- `lib/types/database.ts` — hand-written TypeScript types mirroring the
  schema (swap for generated types once a live Supabase project exists).
- `lib/scheduling/collision.ts` — the room/teacher conflict engine: a pure
  `findCollisions` function plus `checkLessonCollision`, which fetches
  same-day lessons from Supabase and checks a candidate booking against
  them before it's inserted.

### Data model notes

- `recurring_slots` holds the weekly template (fixed lessons, or a teacher's
  open availability windows for ad-hoc/makeup booking).
- `lessons` holds materialized per-date occurrences. Overrides/exceptions to
  the weekly template (a moved room, a rescheduled time, a cancellation) are
  just `lessons` rows that diverge from their `recurring_slot_id`, flagged by
  `is_exception`.
- Collision checks run against `lessons` for a given date — the source of
  truth for what actually occupies a room or teacher.

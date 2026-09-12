import type { SupabaseClient } from '@supabase/supabase-js';
import type { Lesson, LessonStatus } from '@/lib/types/database';

/**
 * Lesson statuses that still hold a room/teacher for their scheduled time.
 * 'cancelled' frees the slot; every other status (including a lesson that was
 * later marked as a no-show) still counts as an occupied booking.
 */
const OCCUPYING_STATUSES: LessonStatus[] = [
  'scheduled',
  'attended',
  'excused_absence',
  'no_show',
  'rescheduled',
];

export interface CollisionCandidate {
  /** 'YYYY-MM-DD' */
  date: string;
  /** 'HH:mm' or 'HH:mm:ss' */
  startTime: string;
  endTime: string;
  roomId: string;
  teacherId: string;
  /** Exclude this lesson from the check (editing/rescheduling an existing lesson). */
  excludeLessonId?: string;
}

export interface OccupiedSlot {
  id: string;
  date: string;
  startTime: string;
  endTime: string;
  roomId: string;
  teacherId: string;
}

export type CollisionType = 'room' | 'teacher';

export interface CollisionConflict {
  type: CollisionType;
  conflictingLessonId: string;
}

export interface CollisionCheckResult {
  hasConflict: boolean;
  conflicts: CollisionConflict[];
}

function toMinutes(time: string): number {
  const parts = time.split(':');
  return Number(parts[0]) * 60 + Number(parts[1]);
}

/** True if [aStart, aEnd) and [bStart, bEnd) overlap at all. */
export function timeRangesOverlap(
  aStart: string,
  aEnd: string,
  bStart: string,
  bEnd: string
): boolean {
  const aStartMin = toMinutes(aStart);
  const aEndMin = toMinutes(aEnd);
  const bStartMin = toMinutes(bStart);
  const bEndMin = toMinutes(bEnd);
  return aStartMin < bEndMin && bStartMin < aEndMin;
}

/**
 * Pure conflict check against an already-fetched set of occupying slots for
 * the candidate's date. Room and teacher conflicts are reported separately
 * since a room double-booking and a teacher double-booking are distinct
 * problems the UI should be able to explain independently.
 */
export function findCollisions(
  candidate: CollisionCandidate,
  existingSlots: OccupiedSlot[]
): CollisionCheckResult {
  const conflicts: CollisionConflict[] = [];

  for (const slot of existingSlots) {
    if (candidate.excludeLessonId && slot.id === candidate.excludeLessonId) continue;
    if (slot.date !== candidate.date) continue;
    if (!timeRangesOverlap(candidate.startTime, candidate.endTime, slot.startTime, slot.endTime)) {
      continue;
    }

    if (slot.roomId === candidate.roomId) {
      conflicts.push({ type: 'room', conflictingLessonId: slot.id });
    }
    if (slot.teacherId === candidate.teacherId) {
      conflicts.push({ type: 'teacher', conflictingLessonId: slot.id });
    }
  }

  return { hasConflict: conflicts.length > 0, conflicts };
}

/**
 * Fetches same-day lessons that occupy the candidate's room or teacher and
 * runs the collision check against them. This is the entry point the
 * booking/reschedule flows should call before inserting or updating a lesson.
 */
export async function checkLessonCollision(
  supabase: SupabaseClient,
  candidate: CollisionCandidate
): Promise<CollisionCheckResult> {
  const { data, error } = await supabase
    .from('lessons')
    .select('id, room_id, teacher_id, lesson_date, start_time, end_time')
    .eq('lesson_date', candidate.date)
    .in('status', OCCUPYING_STATUSES)
    .or(`room_id.eq.${candidate.roomId},teacher_id.eq.${candidate.teacherId}`);

  if (error) {
    throw new Error(`Failed to load lessons for collision check: ${error.message}`);
  }

  const existingSlots: OccupiedSlot[] = (data ?? []).map((row) => ({
    id: row.id,
    date: row.lesson_date,
    startTime: row.start_time,
    endTime: row.end_time,
    roomId: row.room_id,
    teacherId: row.teacher_id,
  }));

  return findCollisions(candidate, existingSlots);
}

/** Convenience mapper from a fetched `Lesson` row to the candidate shape, for editing an existing lesson. */
export function lessonToCandidate(lesson: Lesson): CollisionCandidate {
  return {
    date: lesson.lesson_date,
    startTime: lesson.start_time,
    endTime: lesson.end_time,
    roomId: lesson.room_id,
    teacherId: lesson.teacher_id,
    excludeLessonId: lesson.id,
  };
}

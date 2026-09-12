// Hand-written types mirroring supabase/migrations/0001_init_schema.sql.
// Once a live Supabase project exists, regenerate with `supabase gen types typescript`
// and replace this file.

export type UserRole = 'admin' | 'teacher' | 'student';
export type Instrument = 'drums' | 'vocals' | 'piano' | 'guitar' | 'ensemble' | 'other';
export type ExperienceLevel = 'beginner' | 'intermediate' | 'advanced';
export type DominantHand = 'left' | 'right';
export type SlotType = 'lesson' | 'availability';
export type LessonStatus =
  | 'scheduled'
  | 'attended'
  | 'excused_absence'
  | 'no_show'
  | 'cancelled'
  | 'rescheduled';
export type RescheduleStatus = 'pending' | 'approved' | 'declined' | 'cancelled';

export interface Profile {
  id: string;
  role: UserRole;
  full_name: string;
  email: string;
  phone: string | null;
  avatar_url: string | null;
  preferred_locale: string;
  instruments: Instrument[];
  hourly_rate: number | null;
  date_of_birth: string | null;
  experience_level: ExperienceLevel | null;
  dominant_hand: DominantHand | null;
  created_at: string;
  updated_at: string;
}

export interface Room {
  id: string;
  name: string;
  supported_instruments: Instrument[];
  capacity: number;
  is_active: boolean;
  created_at: string;
  updated_at: string;
}

export interface RecurringSlot {
  id: string;
  slot_type: SlotType;
  teacher_id: string;
  student_id: string | null;
  room_id: string | null;
  instrument: Instrument | null;
  day_of_week: number; // 0 = Sunday .. 6 = Saturday
  start_time: string; // 'HH:mm:ss'
  end_time: string;
  duration_minutes: 30 | 45 | 60;
  valid_from: string;
  valid_until: string | null;
  is_active: boolean;
  created_at: string;
  updated_at: string;
}

export interface Lesson {
  id: string;
  recurring_slot_id: string | null;
  teacher_id: string;
  student_id: string;
  room_id: string;
  instrument: Instrument;
  lesson_date: string; // 'YYYY-MM-DD'
  start_time: string; // 'HH:mm:ss'
  end_time: string;
  status: LessonStatus;
  is_exception: boolean;
  cancel_reason: string | null;
  cancelled_at: string | null;
  cancelled_by: string | null;
  created_at: string;
  updated_at: string;
}

export interface RescheduleRequest {
  id: string;
  original_lesson_id: string;
  student_id: string;
  teacher_id: string;
  proposed_recurring_slot_id: string | null;
  proposed_date: string;
  proposed_start_time: string;
  proposed_end_time: string;
  proposed_room_id: string | null;
  status: RescheduleStatus;
  student_note: string | null;
  teacher_response_note: string | null;
  requested_at: string;
  responded_at: string | null;
  created_at: string;
  updated_at: string;
}

export interface StudentNote {
  id: string;
  student_id: string;
  teacher_id: string;
  lesson_id: string | null;
  note_text: string;
  created_at: string;
  updated_at: string;
}

export interface TeacherMonthlyHours {
  teacher_id: string;
  month: string; // first day of month, 'YYYY-MM-DD'
  attended_count: number;
  attended_hours: number;
  excused_absence_count: number;
  no_show_count: number;
  cancelled_count: number;
}

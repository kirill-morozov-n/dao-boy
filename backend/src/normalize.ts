/** Converts raw WHOOP v2 records into the app's `WhoopSummary` shape (see RingsCore/Whoop.swift). */

interface Scored<T> { score_state?: string; score?: T }
export interface RawCycle extends Scored<{ strain?: number; kilojoule?: number; average_heart_rate?: number; max_heart_rate?: number }> {
  id: number; start: string; end: string | null;
}
export interface RawRecovery extends Scored<{
  user_calibrating?: boolean; recovery_score?: number; resting_heart_rate?: number; hrv_rmssd_milli?: number;
  spo2_percentage?: number; skin_temp_celsius?: number;
}> { cycle_id: number; sleep_id?: string }
export interface RawSleep extends Scored<{
  stage_summary?: Partial<Record<
    'total_in_bed_time_milli' | 'total_awake_time_milli' | 'total_light_sleep_time_milli' |
    'total_slow_wave_sleep_time_milli' | 'total_rem_sleep_time_milli', number>>;
  sleep_needed?: Partial<Record<'baseline_milli' | 'need_from_sleep_debt_milli' | 'need_from_recent_strain_milli' | 'need_from_recent_nap_milli', number>>;
  respiratory_rate?: number; sleep_performance_percentage?: number; sleep_efficiency_percentage?: number;
  sleep_consistency_percentage?: number;
}> { id: string; cycle_id?: number; start: string; end: string; nap?: boolean }
export interface RawWorkout extends Scored<{
  strain?: number; average_heart_rate?: number; max_heart_rate?: number;
  zone_durations?: Partial<Record<'zone_zero_milli' | 'zone_one_milli' | 'zone_two_milli' | 'zone_three_milli' | 'zone_four_milli' | 'zone_five_milli', number>>;
}> { id: string; start: string; end: string; sport_name?: string }

export interface RawData {
  cycles: unknown[]; recoveries: unknown[]; sleeps: unknown[]; workouts: unknown[];
  body: unknown;
}

export interface Day {
  date: string;
  cycle: { start: string; end: string | null; strain: number | null; kilojoule: number | null; averageHeartRate: number | null; maxHeartRate: number | null; scored: boolean } | null;
  recovery: { score: number | null; hrvRmssd: number | null; restingHeartRate: number | null; spo2: number | null; skinTempCelsius: number | null; calibrating: boolean } | null;
  sleep: { start: string; end: string; inBedMs: number | null; awakeMs: number | null; lightMs: number | null; deepMs: number | null; remMs: number | null;
    performancePct: number | null; efficiencyPct: number | null; respiratoryRate: number | null; needMs: number | null;
    consistencyPct: number | null } | null;
  workouts: { id: string; start: string; end: string; sport: string | null; strain: number | null; averageHeartRate: number | null; maxHeartRate: number | null; zoneMs: number[] }[];
}

export interface Summary {
  connected: boolean;
  maxHeartRate: number | null;
  days: Day[];
}

/** A cycle starts around sleep onset; shifting by 6 h lands it on the day it actually covers. */
const CYCLE_SHIFT_MS = 6 * 3600 * 1000;
const ZONE_KEYS = ['zone_zero_milli', 'zone_one_milli', 'zone_two_milli', 'zone_three_milli', 'zone_four_milli', 'zone_five_milli'] as const;

export function localDate(date: Date, tz: string): string {
  // en-CA formats as YYYY-MM-DD
  return new Intl.DateTimeFormat('en-CA', { timeZone: tz, year: 'numeric', month: '2-digit', day: '2-digit' }).format(date);
}

export function isValidTimeZone(tz: string): boolean {
  try {
    new Intl.DateTimeFormat('en-CA', { timeZone: tz });
    return true;
  } catch {
    return false;
  }
}

const num = (v: unknown): number | null => (typeof v === 'number' && Number.isFinite(v) ? v : null);
const scored = (r: Scored<unknown>) => r.score_state === 'SCORED' && r.score != null;

export function normalize(raw: RawData, range: { from: string; to: string; tz: string }): Summary {
  const days = new Map<string, Day>();
  const inRange = (key: string) => key >= range.from && key <= range.to;
  const day = (key: string): Day => {
    let d = days.get(key);
    if (!d) {
      d = { date: key, cycle: null, recovery: null, sleep: null, workouts: [] };
      days.set(key, d);
    }
    return d;
  };

  const cycleDay = new Map<number, string>();
  for (const c of raw.cycles as RawCycle[]) {
    const key = localDate(new Date(Date.parse(c.start) + CYCLE_SHIFT_MS), range.tz);
    cycleDay.set(c.id, key);
    if (!inRange(key)) continue;
    const ok = scored(c);
    day(key).cycle = {
      start: c.start, end: c.end ?? null,
      strain: ok ? num(c.score?.strain) : null,
      kilojoule: ok ? num(c.score?.kilojoule) : null,
      averageHeartRate: ok ? num(c.score?.average_heart_rate) : null,
      maxHeartRate: ok ? num(c.score?.max_heart_rate) : null,
      scored: ok,
    };
  }

  const recoverySleep = new Map<string, string>(); // sleep_id → day
  for (const r of raw.recoveries as RawRecovery[]) {
    const key = cycleDay.get(r.cycle_id);
    if (!key || !inRange(key) || !scored(r)) continue;
    if (r.sleep_id) recoverySleep.set(r.sleep_id, key);
    day(key).recovery = {
      score: num(r.score?.recovery_score),
      hrvRmssd: num(r.score?.hrv_rmssd_milli),
      restingHeartRate: num(r.score?.resting_heart_rate),
      spo2: num(r.score?.spo2_percentage),
      skinTempCelsius: num(r.score?.skin_temp_celsius),
      calibrating: r.score?.user_calibrating === true,
    };
  }

  for (const s of raw.sleeps as RawSleep[]) {
    if (s.nap) continue;
    const key = recoverySleep.get(s.id) ?? (s.cycle_id != null ? cycleDay.get(s.cycle_id) : undefined) ?? localDate(new Date(s.end), range.tz);
    if (!inRange(key)) continue;
    const target = day(key);
    if (target.sleep && !recoverySleep.has(s.id)) continue; // keep the sleep linked to recovery
    const stages = s.score?.stage_summary ?? {};
    const need = s.score?.sleep_needed;
    const needMs = need
      ? (num(need.baseline_milli) ?? 0) + (num(need.need_from_sleep_debt_milli) ?? 0) +
        (num(need.need_from_recent_strain_milli) ?? 0) + (num(need.need_from_recent_nap_milli) ?? 0)
      : null;
    const ok = scored(s);
    target.sleep = {
      start: s.start, end: s.end,
      inBedMs: num(stages.total_in_bed_time_milli),
      awakeMs: num(stages.total_awake_time_milli),
      lightMs: num(stages.total_light_sleep_time_milli),
      deepMs: num(stages.total_slow_wave_sleep_time_milli),
      remMs: num(stages.total_rem_sleep_time_milli),
      performancePct: ok ? num(s.score?.sleep_performance_percentage) : null,
      efficiencyPct: ok ? num(s.score?.sleep_efficiency_percentage) : null,
      respiratoryRate: ok ? num(s.score?.respiratory_rate) : null,
      needMs,
      consistencyPct: ok ? num(s.score?.sleep_consistency_percentage) : null, // 起居有常 (Su Wen 1)
    };
  }

  for (const w of raw.workouts as RawWorkout[]) {
    const key = localDate(new Date(w.start), range.tz);
    if (!inRange(key)) continue;
    const zones = w.score?.zone_durations ?? {};
    day(key).workouts.push({
      id: w.id, start: w.start, end: w.end, sport: w.sport_name ?? null,
      strain: num(w.score?.strain),
      averageHeartRate: num(w.score?.average_heart_rate),
      maxHeartRate: num(w.score?.max_heart_rate),
      zoneMs: ZONE_KEYS.map((k) => num(zones[k]) ?? 0),
    });
  }

  const sorted = [...days.values()].sort((a, b) => a.date.localeCompare(b.date));
  for (const d of sorted) d.workouts.sort((a, b) => a.start.localeCompare(b.start));
  const body = raw.body as { max_heart_rate?: number } | null;
  return { connected: true, maxHeartRate: num(body?.max_heart_rate), days: sorted };
}

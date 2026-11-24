import { beforeEach, describe, expect, it } from 'vitest';
import { handleCallback, handleConnect, handleInstallCreate, handleSummary } from '../src/handlers.js';
import { normalize } from '../src/normalize.js';
import { AUTH, INSTALL_ID, INSTALL_SECRET, makeDeps, request } from './helpers.js';

const cycles = [
  { id: 93845, user_id: 10129, start: '2026-11-11T20:10:00.000Z', end: null, timezone_offset: '+03:00', score_state: 'SCORED',
    score: { strain: 13.6, kilojoule: 9000, average_heart_rate: 72, max_heart_rate: 171 } },
  { id: 93844, user_id: 10129, start: '2026-11-10T20:30:00.000Z', end: '2026-11-11T20:10:00.000Z', timezone_offset: '+03:00', score_state: 'SCORED',
    score: { strain: 9.2, kilojoule: 7000, average_heart_rate: 65, max_heart_rate: 150 } },
  { id: 93843, user_id: 10129, start: '2026-11-09T21:00:00.000Z', end: '2026-11-10T20:30:00.000Z', timezone_offset: '+03:00', score_state: 'PENDING_SCORE' },
];
const recoveries = [
  { cycle_id: 93845, sleep_id: 'sleep-1', user_id: 10129, score_state: 'SCORED',
    score: { user_calibrating: false, recovery_score: 80, resting_heart_rate: 54, hrv_rmssd_milli: 58.2, spo2_percentage: 96, skin_temp_celsius: 33.4 } },
];
const sleeps = [
  { id: 'sleep-1', cycle_id: 93845, start: '2026-11-11T20:10:00.000Z', end: '2026-11-12T04:00:00.000Z', nap: false, score_state: 'SCORED',
    score: {
      stage_summary: { total_in_bed_time_milli: 28_200_000, total_awake_time_milli: 1_080_000, total_no_data_time_milli: 0,
        total_light_sleep_time_milli: 14_000_000, total_slow_wave_sleep_time_milli: 6_000_000, total_rem_sleep_time_milli: 7_120_000,
        sleep_cycle_count: 4, disturbance_count: 7 },
      sleep_needed: { baseline_milli: 27_000_000, need_from_sleep_debt_milli: 600_000, need_from_recent_strain_milli: 300_000, need_from_recent_nap_milli: -100_000 },
      respiratory_rate: 15.2, sleep_performance_percentage: 86, sleep_consistency_percentage: 90, sleep_efficiency_percentage: 96 } },
  { id: 'nap-1', cycle_id: 93845, start: '2026-11-12T11:00:00.000Z', end: '2026-11-12T11:30:00.000Z', nap: true, score_state: 'SCORED',
    score: { stage_summary: { total_in_bed_time_milli: 1_800_000, total_awake_time_milli: 0 }, sleep_performance_percentage: 10 } },
];
const workouts = [
  { id: 'w-1', start: '2026-11-12T06:00:00.000Z', end: '2026-11-12T07:00:00.000Z', sport_name: 'running', sport_id: 0, score_state: 'SCORED',
    score: { strain: 9.1, average_heart_rate: 150, max_heart_rate: 175, kilojoule: 2000, percent_recorded: 100,
      zone_durations: { zone_zero_milli: 0, zone_one_milli: 2_520_000, zone_two_milli: 1_680_000, zone_three_milli: 840_000, zone_four_milli: 360_000, zone_five_milli: 120_000 } } },
];

describe('normalize', () => {
  const result = normalize({ cycles, recoveries, sleeps, workouts, body: { max_heart_rate: 192 } },
    { from: '2026-11-10', to: '2026-11-12', tz: 'Europe/Moscow' });

  it('assigns a cycle to the local day it mostly covers (start + 6 h)', () => {
    // 23:10 MSK on Nov 11 → day Nov 12; 23:30 MSK Nov 10 → Nov 11; 00:00 MSK Nov 10 → Nov 10
    expect(result.days.map((d) => d.date)).toEqual(['2026-11-10', '2026-11-11', '2026-11-12']);
  });

  it('maps cycle strain and unscored cycles', () => {
    const today = result.days.find((d) => d.date === '2026-11-12')!;
    expect(today.cycle).toMatchObject({ strain: 13.6, averageHeartRate: 72, maxHeartRate: 171, scored: true, end: null });
    const pending = result.days.find((d) => d.date === '2026-11-10')!;
    expect(pending.cycle).toMatchObject({ strain: null, scored: false });
  });

  it('joins recovery and the main (non-nap) sleep by cycle', () => {
    const today = result.days.find((d) => d.date === '2026-11-12')!;
    expect(today.recovery).toEqual({ score: 80, hrvRmssd: 58.2, restingHeartRate: 54, spo2: 96, skinTempCelsius: 33.4, calibrating: false });
    expect(today.sleep).toMatchObject({
      inBedMs: 28_200_000, awakeMs: 1_080_000, lightMs: 14_000_000, deepMs: 6_000_000, remMs: 7_120_000,
      performancePct: 86, efficiencyPct: 96, respiratoryRate: 15.2, needMs: 27_800_000, consistencyPct: 90,
    });
  });

  it('maps workouts with zone milliseconds in zone order 0…5', () => {
    const today = result.days.find((d) => d.date === '2026-11-12')!;
    expect(today.workouts).toEqual([{
      id: 'w-1', start: '2026-11-12T06:00:00.000Z', end: '2026-11-12T07:00:00.000Z', sport: 'running',
      strain: 9.1, averageHeartRate: 150, maxHeartRate: 175, zoneMs: [0, 2_520_000, 1_680_000, 840_000, 360_000, 120_000],
    }]);
  });

  it('exposes max heart rate from body measurements', () => {
    expect(result.maxHeartRate).toBe(192);
    expect(result.connected).toBe(true);
  });

  it('drops days outside the requested range', () => {
    const narrow = normalize({ cycles, recoveries, sleeps, workouts, body: null }, { from: '2026-11-12', to: '2026-11-12', tz: 'Europe/Moscow' });
    expect(narrow.days.map((d) => d.date)).toEqual(['2026-11-12']);
    expect(narrow.maxHeartRate).toBeNull();
  });
});

describe('GET /api/v1/whoop/summary', () => {
  let env: ReturnType<typeof makeDeps>;
  const url = '/api/v1/whoop/summary?from=2026-11-11&to=2026-11-12&tz=Europe/Moscow';

  beforeEach(async () => {
    env = makeDeps();
    env.whoop.data = { cycles, recoveries, sleeps, workouts, body: { max_heart_rate: 192 } };
    await handleInstallCreate(request('/api/v1/install', { method: 'POST', body: JSON.stringify({ installId: INSTALL_ID, secret: INSTALL_SECRET }) }), env.deps);
    const res = await handleConnect(request('/api/v1/whoop/connect', { method: 'POST', headers: AUTH }), env.deps);
    const state = new URL((await res.json() as { url: string }).url).searchParams.get('state')!;
    await handleCallback(request(`/api/v1/whoop/callback?code=good-code&state=${state}`), env.deps);
  });

  const dataCalls = () => env.whoop.calls.filter((c) => c.url.includes('/developer/v2/')).length;

  it('returns normalized days, following pagination', async () => {
    const res = await handleSummary(request(url, { headers: AUTH }), env.deps);
    expect(res.status).toBe(200);
    const body = await res.json() as { days: { date: string }[]; maxHeartRate: number };
    expect(body.days.map((d) => d.date)).toEqual(['2026-11-11', '2026-11-12']);
    expect(body.maxHeartRate).toBe(192);
    // 3 cycles at 2 per page → 2 cycle requests
    expect(env.whoop.calls.filter((c) => c.url.includes('/developer/v2/cycle')).length).toBe(2);
  });

  it('serves repeat requests from the 10-minute cache', async () => {
    await handleSummary(request(url, { headers: AUTH }), env.deps);
    const before = dataCalls();
    env.clock.now = new Date(env.clock.now.getTime() + 5 * 60 * 1000);
    await handleSummary(request(url, { headers: AUTH }), env.deps);
    expect(dataCalls()).toBe(before);
    env.clock.now = new Date(env.clock.now.getTime() + 6 * 60 * 1000);
    env.whoop.accessToken = 'access-0'; // still valid token
    await handleSummary(request(url, { headers: AUTH }), env.deps);
    expect(dataCalls()).toBeGreaterThan(before);
  });

  it('falls back to stale cache when WHOOP rate-limits', async () => {
    await handleSummary(request(url, { headers: AUTH }), env.deps);
    env.clock.now = new Date(env.clock.now.getTime() + 20 * 60 * 1000);
    env.whoop.rateLimited = true;
    const res = await handleSummary(request(url, { headers: AUTH }), env.deps);
    expect(res.status).toBe(200);
    expect(await res.json()).toMatchObject({ stale: true });
  });

  it('returns 503 when rate-limited without cache', async () => {
    env.whoop.rateLimited = true;
    const res = await handleSummary(request(url, { headers: AUTH }), env.deps);
    expect(res.status).toBe(503);
  });

  it('refreshes an expired token, rotating the refresh token', async () => {
    env.clock.now = new Date(env.clock.now.getTime() + 2 * 3600 * 1000);
    const res = await handleSummary(request(url, { headers: AUTH }), env.deps);
    expect(res.status).toBe(200);
    expect(env.whoop.refreshToken).toBe('refresh-1');
    const refreshCall = env.whoop.calls.find((c) => new URLSearchParams(c.body).get('grant_type') === 'refresh_token')!;
    expect(new URLSearchParams(refreshCall.body).get('scope')).toBe('offline');
    // the next refresh must use the rotated token
    env.clock.now = new Date(env.clock.now.getTime() + 2 * 3600 * 1000);
    const again = await handleSummary(request(url, { headers: AUTH }), env.deps);
    expect(again.status).toBe(200);
    expect(env.whoop.refreshToken).toBe('refresh-2');
  });

  it('refreshes only once when requests race (refresh tokens are single-use)', async () => {
    env.clock.now = new Date(env.clock.now.getTime() + 2 * 3600 * 1000);
    env.whoop.refreshDelayMs = 30;
    env.deps.sleep = (ms) => new Promise((r) => setTimeout(r, Math.min(ms, 10)));
    const urls = ['2026-11-12', '2026-11-11', '2026-11-10'].map((d) => `/api/v1/whoop/summary?from=${d}&to=${d}&tz=Europe/Moscow`);
    const results = await Promise.all(urls.map((u) => handleSummary(request(u, { headers: AUTH }), env.deps)));
    expect(results.map((r) => r.status)).toEqual([200, 200, 200]);
    const refreshes = env.whoop.calls.filter((c) => new URLSearchParams(c.body).get('grant_type') === 'refresh_token');
    expect(refreshes.length).toBe(1);
  });

  it('asks the app to reconnect when the refresh token is rejected', async () => {
    env.clock.now = new Date(env.clock.now.getTime() + 2 * 3600 * 1000);
    env.whoop.refreshToken = 'revoked-elsewhere';
    const res = await handleSummary(request(url, { headers: AUTH }), env.deps);
    expect(res.status).toBe(409);
    expect(await res.json()).toMatchObject({ connected: false, reason: 'reauth' });
    expect(await env.repo.getTokens(INSTALL_ID)).toBeNull();
  });

  it('reports not connected without calling WHOOP', async () => {
    await env.repo.deleteTokens(INSTALL_ID);
    const res = await handleSummary(request(url, { headers: AUTH }), env.deps);
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({ connected: false, maxHeartRate: null, days: [] });
  });

  it('validates query parameters', async () => {
    const bad = await handleSummary(request('/api/v1/whoop/summary?from=yesterday&to=2026-11-12&tz=Mars/Base', { headers: AUTH }), env.deps);
    expect(bad.status).toBe(400);
    const tooLong = await handleSummary(request('/api/v1/whoop/summary?from=2026-01-01&to=2026-11-12&tz=UTC', { headers: AUTH }), env.deps);
    expect(tooLong.status).toBe(400);
  });
});

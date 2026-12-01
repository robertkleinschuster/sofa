// The optional hard cap on player requests (youtube.ts takes one per /player request).
import type { StateStore } from './store.ts';
import { parseJson, records } from './json.ts';
import type { JsonObject } from './json.ts';
import { YouTubeError } from './playerinfo.ts';

/**
 * Optional hard cap on player requests (safety net against loops): at most `max` requests within
 * `windowS` seconds (windowS = 0: lifetime of the counter file). Persisted, survives restarts.
 */
interface BudgetEntry {
  at: string;      // ISO time of the request
  why: string;
}

export const BUDGET_KEY = 'player-requests.json';

export class PlayerBudget {
  store: StateStore | null;
  max: number;
  windowS: number;
  mem: BudgetEntry[];

  constructor({ store = null, max = Infinity, windowS = 3600 }: { store?: StateStore | null; max?: number; windowS?: number } = {}) {
    this.store = store; this.max = max; this.windowS = windowS; this.mem = [];
  }

  load(): BudgetEntry[] {
    if (!this.store) return this.mem;
    const raw = this.store.get(BUDGET_KEY);
    if (raw === null) return [];
    return records(parseJson(raw)).filter((e): e is JsonObject & BudgetEntry => typeof e.at === 'string' && typeof e.why === 'string');
  }

  take(why: string): number {
    const now = Date.now();
    let b = this.load();
    if (this.windowS > 0) b = b.filter((e) => now - Date.parse(e.at) < this.windowS * 1000);
    if (b.length >= this.max) {
      throw new YouTubeError(`player-request budget exhausted (${b.length}/${this.max}) - refusing (${why})`);
    }
    b.push({ at: new Date(now).toISOString(), why });
    this.mem = b;
    this.store?.set(BUDGET_KEY, JSON.stringify(b, null, 1));
    return b.length;
  }
}


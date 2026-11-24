import { loadConfig } from './config.js';
import type { Deps } from './handlers.js';
import { PgRepo } from './pgRepo.js';
import { WhoopApi } from './whoopApi.js';

let cached: Deps | undefined;

export function getDeps(): Deps {
  if (!cached) {
    const config = loadConfig();
    cached = {
      repo: new PgRepo(config.databaseUrl),
      config,
      whoop: new WhoopApi(config),
      now: () => new Date(),
      sleep: (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
    };
  }
  return cached;
}

/** Wraps a handler so configuration errors become a 500 instead of a crash. */
export function route(handler: (req: Request, deps: Deps) => Promise<Response> | Response) {
  return async (req: Request): Promise<Response> => {
    try {
      return await handler(req, getDeps());
    } catch (error) {
      console.error(error instanceof Error ? error.message : error);
      return new Response(JSON.stringify({ error: 'server_error' }), { status: 500, headers: { 'content-type': 'application/json' } });
    }
  };
}

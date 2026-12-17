export interface Env {
  DB: D1Database;
  PHOTOS: R2Bucket;
  ENVIRONMENT: string;
}

const NOW = "strftime('%Y-%m-%dT%H:%M:%fZ','now')";

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);

    if (url.pathname === "/health") {
      const row = await env.DB.prepare("SELECT 1 AS ok").first<{ ok: number }>();
      return Response.json({ status: "ok", environment: env.ENVIRONMENT, db: row?.ok === 1 });
    }

    return Response.json(
      { error: { code: "not_found", message: "Not found" } },
      { status: 404 },
    );
  },

  // Daily Cron Trigger: expire approved listings past their expiry date.
  async scheduled(_event: ScheduledController, env: Env): Promise<void> {
    await env.DB.prepare(
      `UPDATE listings SET status = 'expired', updated_at = ${NOW}
       WHERE status = 'approved' AND expires_at < ${NOW}`,
    ).run();
  },
};

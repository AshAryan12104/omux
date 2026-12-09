import { createClient } from "npm:@supabase/supabase-js@2";
import { GoogleAuth } from "npm:google-auth-library@10";

const root = Deno.env.get("SUPABASE_URL")!;
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const publicKey = Deno.env.get("SUPABASE_ANON_KEY")!;
const admin = createClient(root, serviceKey, { auth: { persistSession: false } });
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const statuses = new Set(["blocked", "done", "error"]);
const codexActions = new Set(["question", "permission", "auth"]);
const rawCredentials = Deno.env.get("OMUX_FIREBASE_SERVICE_ACCOUNT");
const credentials = rawCredentials ? JSON.parse(rawCredentials) : null;
const googleAuth = credentials && new GoogleAuth({
  credentials,
  scopes: ["https://www.googleapis.com/auth/firebase.messaging"],
});

const reply = (status: number) => new Response(null, { status });

const MAX_REQUEST_BYTES = 8 * 1024;

async function boundedJSON(request: Request): Promise<unknown> {
  const reader = request.body?.getReader();
  if (!reader) return null;
  const buffer = new Uint8Array(MAX_REQUEST_BYTES);
  let length = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (value.byteLength > buffer.length - length) {
        await reader.cancel();
        return null;
      }
      buffer.set(value, length);
      length += value.byteLength;
    }
    return JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(buffer.subarray(0, length)));
  } catch {
    return null;
  } finally {
    reader.releaseLock();
  }
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return reply(405);
  const match = /^Bearer ([^\s]+)$/.exec(request.headers.get("Authorization") ?? "");
  if (!match) return reply(401);
  const userClient = createClient(root, publicKey, { auth: { persistSession: false } });
  const { data: { user }, error: authError } = await userClient.auth.getUser(match[1]);
  if (authError || !user) return reply(401);

  const payload = await boundedJSON(request);
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) return reply(400);
  const body = payload as Record<string, unknown>;
  try {
    if (body.action === "register" || body.action === "unregister") {
      if (typeof body.token !== "string" || !/^[!-~]{20,4096}$/.test(body.token)) return reply(400);
      if (body.action === "register" && !googleAuth) return reply(503);
      if (body.action === "register") {
        const { data, error } = await admin.rpc("omux_register_push", { p_owner: user.id, p_token: body.token });
        return reply(error ? 503 : data === true ? 204 : 409);
      }
      const { error } = await admin.from("omux_push_registrations")
        .delete().eq("owner_id", user.id).eq("token", body.token);
      return reply(error ? 503 : 204);
    }
    if (body.action !== "send" || ![body.device, body.terminal, body.event]
        .every((value) => typeof value === "string" && uuid.test(value)) || typeof body.status !== "string" || !statuses.has(body.status)) {
      return reply(400);
    }
    if (!googleAuth) return reply(503);

    const { data: registrations, error } = await admin.rpc("omux_claim_push", {
      p_owner: user.id, p_device: body.device, p_event: body.event,
    });
    if (error) return reply(503);
    if (registrations?.length === 0) return reply(204);
    const accessToken = await googleAuth.getAccessToken();
    if (!accessToken) return reply(503);
    const endpoint = `https://fcm.googleapis.com/v1/projects/${credentials.project_id}/messages:send`;
    const codexAction = body.status === "blocked" && typeof body.codexAction === "string" && codexActions.has(body.codexAction) ? body.codexAction : null;
    const results = await Promise.allSettled((registrations ?? []).map(async ({ token }: { token: string }) => {
      const response = await fetch(endpoint, {
        method: "POST",
        headers: { Authorization: `Bearer ${accessToken}`, "Content-Type": "application/json" },
        body: JSON.stringify({ message: {
          token,
          data: {
            owner: user.id, device: body.device, terminal: body.terminal,
            event: body.event, status: body.status,
            ...(codexAction === null ? {} : { codexAction }),
          },
          android: { priority: "high", ttl: "300s" },
        } }),
        signal: AbortSignal.timeout(8000),
      });
      if (response.ok) return;
      const error = await response.json().catch(() => null);
      if (error?.error?.details?.some((item: { errorCode?: string }) => item.errorCode === "UNREGISTERED")) {
        await admin.from("omux_push_registrations").delete().eq("token", token).eq("owner_id", user.id);
        return;
      }
      throw new Error("FCM delivery failed");
    }));
    return reply(results.some((item) => item.status === "rejected") ? 502 : 204);
  } catch {
    // Neither notification tokens nor credentials belong in the function logs.
    return reply(503);
  }
});

// Edge Function 공통: service_role 클라이언트와 앱 소유자 확인
import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2";

/** service_role 키: 레거시 JWT 키 우선, 없으면 새 방식 secret 키(SUPABASE_SECRET_KEYS)를 쓴다. */
export function serviceKey(): string {
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (legacy) return legacy;
  const raw = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (raw) {
    try {
      const parsed = JSON.parse(raw);
      const first = Array.isArray(parsed) ? parsed[0] : Object.values(parsed)[0];
      if (typeof first === "string") return first;
      if (first && typeof first.api_key === "string") return first.api_key;
    } catch {
      if (raw.startsWith("sb_secret_")) return raw;
    }
  }
  throw new Error("service role key not configured");
}

export function admin(): SupabaseClient {
  return createClient(Deno.env.get("SUPABASE_URL")!, serviceKey(), {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

/** Supabase 사용자 access token이 app_owner에 등록된 사용자의 것인지 확인한다. */
export async function isAppOwnerToken(db: SupabaseClient, token: string): Promise<boolean> {
  const { data, error } = await db.auth.getUser(token);
  if (error || !data.user) return false;
  const { data: owner, error: ownerErr } = await db
    .from("app_owner")
    .select("user_id")
    .eq("user_id", data.user.id)
    .maybeSingle();
  if (ownerErr) throw ownerErr;
  return owner !== null;
}

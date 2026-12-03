// Edge Function `intake`: 공유 확장/앱의 예약 등록 (구 FastAPI `POST /queue`의 대체, docs/api.md 규칙 동일)
//
// 인증 (verify_jwt = false, 함수 안에서 직접 검사)
//   (a) Authorization: Bearer <INTAKE_TOKEN>  — 공유 확장용 정적 토큰 (상수 시간 비교)
//   (b) Authorization: Bearer <Supabase 사용자 access token> — app_owner에 등록된 사용자만
// DB 접근은 service_role 클라이언트로 한다.
import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2";
import {
  bearerToken,
  canonicalUrl,
  type ParsedYoutubeUrl,
  IntakeError,
  isUniqueViolation,
  looksLikeJwt,
  planIntake,
  type ShareKind,
  type ShareRequestRow,
  timingSafeEqual,
  toQueueItem,
  validateBody,
} from "./logic.ts";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, content-type, apikey, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Max-Age": "86400",
};

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json; charset=utf-8" },
  });
}

function errorResponse(status: number, code: string, message: string): Response {
  return json(status, { error: { code, message } });
}

/** service_role 키: 레거시 JWT 키 우선, 없으면 새 방식 secret 키(SUPABASE_SECRET_KEYS)를 쓴다. */
function serviceKey(): string {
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

function admin(): SupabaseClient {
  return createClient(Deno.env.get("SUPABASE_URL")!, serviceKey(), {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

/** 인증 통과 여부. 환경 설정 오류는 예외로 올린다. */
async function authorize(req: Request, db: SupabaseClient): Promise<boolean> {
  const token = bearerToken(req.headers.get("Authorization"));
  if (!token) return false;

  const intakeToken = Deno.env.get("INTAKE_TOKEN");
  if (intakeToken && timingSafeEqual(token, intakeToken)) return true;

  if (!looksLikeJwt(token)) return false;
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

interface Preview {
  title: string | null;
  thumbnail_url: string | null;
  author_name: string | null;
}

/** oEmbed 미리보기 (5초 제한). 실패해도 등록을 막지 않으므로 null을 돌려준다. */
async function fetchPreview(videoId: string): Promise<Preview | null> {
  try {
    const u = new URL("https://www.youtube.com/oembed");
    u.searchParams.set("url", `https://www.youtube.com/watch?v=${videoId}`);
    u.searchParams.set("format", "json");
    const resp = await fetch(u, { signal: AbortSignal.timeout(5000), redirect: "follow" });
    if (!resp.ok) return null;
    const d = await resp.json();
    if (typeof d !== "object" || d === null) return null;
    return {
      title: typeof d.title === "string" ? d.title : null,
      thumbnail_url: typeof d.thumbnail_url === "string" ? d.thumbnail_url : null,
      author_name: typeof d.author_name === "string" ? d.author_name : null,
    };
  } catch {
    return null;
  }
}

async function findActive(
  db: SupabaseClient,
  kind: ShareKind,
  match: { youtube_video_id?: string; url?: string },
): Promise<ShareRequestRow | null> {
  let q = db.from("share_requests").select("*").eq("kind", kind).in("status", ["pending", "processing"]);
  q = match.youtube_video_id ? q.eq("youtube_video_id", match.youtube_video_id) : q.eq("url", match.url!);
  const { data, error } = await q.order("created_at", { ascending: true }).limit(1);
  if (error) throw error;
  return (data?.[0] as ShareRequestRow | undefined) ?? null;
}

async function insertRequest(
  db: SupabaseClient,
  row: { kind: ShareKind; url: string; youtube_video_id: string | null; title: string | null; thumbnail_url: string | null },
) {
  return await db.from("share_requests").insert(row).select("*").single();
}

type Result = { result: "queued" | "already_queued" | "already_summarized"; item: ShareRequestRow | null; video_id?: string };

async function enqueueSummarize(db: SupabaseClient, parsed: ParsedYoutubeUrl): Promise<Result> {
  const videoId = parsed.videoId!;
  const { data: existing, error } = await db
    .from("videos")
    .select("id,title,status")
    .eq("youtube_video_id", videoId)
    .maybeSingle();
  if (error) throw error;

  if (existing?.status === "done") {
    const { data: summary, error: sErr } = await db
      .from("summaries")
      .select("video_id")
      .eq("video_id", existing.id)
      .maybeSingle();
    if (sErr) throw sErr;
    if (summary) return { result: "already_summarized", item: null, video_id: existing.id };
  }

  const active = await findActive(db, "summarize", { youtube_video_id: videoId });
  if (active) return { result: "already_queued", item: toQueueItem(active) };

  const pv = await fetchPreview(videoId);
  const ins = await insertRequest(db, {
    kind: "summarize",
    url: canonicalUrl(parsed),
    youtube_video_id: videoId,
    title: pv?.title ?? existing?.title ?? null,
    thumbnail_url: pv?.thumbnail_url ?? null,
  });
  if (ins.error) {
    if (isUniqueViolation(ins.error)) { // 동시에 같은 영상이 들어온 경쟁 상태 (부분 unique 인덱스)
      const again = await findActive(db, "summarize", { youtube_video_id: videoId });
      return { result: "already_queued", item: again ? toQueueItem(again) : null };
    }
    throw ins.error;
  }
  return { result: "queued", item: toQueueItem(ins.data as ShareRequestRow) };
}

/** ilike 와일드카드 이스케이프 (핸들의 `_`는 와일드카드이므로) */
function escapeLike(s: string): string {
  return s.replace(/[\\%_]/g, (c) => "\\" + c);
}

async function enqueueSubscribe(db: SupabaseClient, parsed: ParsedYoutubeUrl): Promise<Result> {
  let title: string | null = null;
  let thumbnail: string | null = null;
  let videoId: string | null = null;

  if (parsed.kind === "video") {
    videoId = parsed.videoId!;
    // 이미 아는 영상이면 그 채널이 구독 중인지 바로 확인
    const { data: known, error } = await db
      .from("videos")
      .select("channel_id")
      .eq("youtube_video_id", videoId)
      .maybeSingle();
    if (error) throw error;
    if (known?.channel_id) {
      const { data: ch, error: cErr } = await db
        .from("channels")
        .select("id")
        .eq("id", known.channel_id)
        .maybeSingle();
      if (cErr) throw cErr;
      if (ch) return { result: "already_queued", item: null };
    }
    const pv = await fetchPreview(videoId);
    if (pv) { // oEmbed의 author_name = 채널명 (구독 대상 표시용)
      title = pv.author_name;
      thumbnail = pv.thumbnail_url;
    }
  } else {
    const q = db.from("channels").select("id");
    const { data, error } = parsed.channelId
      ? await q.eq("youtube_channel_id", parsed.channelId).limit(1)
      : await q.ilike("handle", escapeLike(parsed.handle ?? "")).limit(1);
    if (error) throw error;
    if (data && data.length > 0) return { result: "already_queued", item: null };
    title = parsed.handle ?? null;
  }

  const url = canonicalUrl(parsed);
  const active = await findActive(db, "subscribe", { url });
  if (active) return { result: "already_queued", item: toQueueItem(active) };

  const ins = await insertRequest(db, {
    kind: "subscribe",
    url,
    youtube_video_id: videoId,
    title,
    thumbnail_url: thumbnail,
  });
  if (ins.error) throw ins.error;
  return { result: "queued", item: toQueueItem(ins.data as ShareRequestRow) };
}

export async function handler(req: Request): Promise<Response> {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS_HEADERS });
  if (req.method !== "POST") {
    return errorResponse(405, "method_not_allowed", "POST만 지원합니다.");
  }
  try {
    const db = admin();
    if (!(await authorize(req, db))) {
      return errorResponse(401, "unauthorized", "인증이 필요합니다.");
    }

    let body: unknown;
    try {
      body = await req.json();
    } catch {
      throw new IntakeError(422, "invalid_request", "요청 본문이 올바른 JSON이 아닙니다");
    }
    const { text, kind } = validateBody(body);
    const parsed = planIntake(text, kind);
    const res = kind === "summarize" ? await enqueueSummarize(db, parsed) : await enqueueSubscribe(db, parsed);
    return json(201, {
      result: res.result,
      item: res.item,
      video_id: res.video_id ?? null,
    });
  } catch (e) {
    if (e instanceof IntakeError) return errorResponse(e.status, e.code, e.message);
    console.error("intake error", e instanceof Error ? e.message : e);
    return errorResponse(500, "internal", "서버 오류가 발생했습니다.");
  }
}

if (import.meta.main) Deno.serve(handler);

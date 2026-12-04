// Edge Function `youtube`: YouTube Data API v3 프록시 (앱 전용)
//
//   action=search_channels  채널 검색            (search.list 1회 + channels.list 1 unit)
//   action=channel_videos   채널 업로드 영상 목록 (페이지마다 playlistItems 1 + videos 1 unit)
//   action=add_channel      채널을 바로 등록      (channels.list 1 unit) — 자동 수집 여부 선택
//
// 인증 (verify_jwt = false, 함수 안에서 직접 검사): app_owner에 등록된 사용자의 access token만.
// API 키(YOUTUBE_API_KEY)는 함수 시크릿에만 두고 앱에는 넣지 않는다.
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { admin, isAppOwnerToken } from "../_shared/admin.ts";
import { bearerToken, looksLikeJwt } from "../intake/logic.ts";
import {
  buildSearchItems,
  buildVideoItems,
  bestThumb,
  type ChannelVideoItem,
  type KnownVideo,
  mapYoutubeError,
  MAX_PAGES,
  parseAction,
  type RegisteredChannel,
  TARGET_ITEMS,
  playlistIdFor,
  type VideoFilter,
  type YtChannel,
  YoutubeFnError,
  type YtVideo,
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

const API = "https://www.googleapis.com/youtube/v3";

/** YouTube Data API GET. 키는 로그·오류 메시지에 남기지 않는다. */
async function yt<T>(path: string, params: Record<string, string>): Promise<T> {
  const key = Deno.env.get("YOUTUBE_API_KEY");
  if (!key) throw new YoutubeFnError(500, "not_configured", "YouTube API 키가 설정되지 않았습니다");
  const u = new URL(`${API}/${path}`);
  for (const [k, v] of Object.entries(params)) u.searchParams.set(k, v);
  u.searchParams.set("key", key);
  let resp: Response;
  try {
    resp = await fetch(u, { signal: AbortSignal.timeout(10000) });
  } catch {
    throw new YoutubeFnError(504, "youtube_timeout", "YouTube API 응답이 없습니다");
  }
  const body = await resp.json().catch(() => null);
  if (!resp.ok) {
    const err = mapYoutubeError(resp.status, body);
    console.error(`youtube ${path} ${resp.status}`, JSON.stringify(body?.error?.errors ?? null));
    throw err;
  }
  return body as T;
}

async function registeredChannels(db: SupabaseClient, ids: string[]): Promise<RegisteredChannel[]> {
  if (ids.length === 0) return [];
  const { data, error } = await db
    .from("channels")
    .select("id,youtube_channel_id,is_active")
    .in("youtube_channel_id", ids);
  if (error) throw error;
  return data ?? [];
}

// ───────────────── 채널 검색 ─────────────────

async function searchChannels(db: SupabaseClient, q: string) {
  const search = await yt<{ items?: { id?: { channelId?: string } }[] }>("search", {
    part: "snippet",
    type: "channel",
    q,
    maxResults: "10",
    regionCode: "KR",
    relevanceLanguage: "ko",
  });
  const ids = (search.items ?? []).map((i) => i.id?.channelId).filter((x): x is string => !!x);
  if (ids.length === 0) return { items: [] };
  const detail = await yt<{ items?: YtChannel[] }>("channels", {
    part: "snippet,statistics",
    id: ids.join(","),
    maxResults: "50",
  });
  return { items: buildSearchItems(ids, detail.items ?? [], await registeredChannels(db, ids)) };
}

// ───────────────── 채널 영상 목록 ─────────────────

async function channelInfo(db: SupabaseClient, channelId: string) {
  const res = await yt<{ items?: YtChannel[] }>("channels", { part: "snippet", id: channelId });
  const c = res.items?.[0];
  if (!c) throw new YoutubeFnError(404, "not_found", "채널을 찾을 수 없습니다");
  const reg = (await registeredChannels(db, [channelId]))[0];
  return {
    youtube_channel_id: channelId,
    title: c.snippet?.title ?? channelId,
    handle: c.snippet?.customUrl || null,
    thumbnail_url: bestThumb(c.snippet?.thumbnails),
    registered: reg ? { id: reg.id, is_active: reg.is_active } : null,
  };
}

async function dbStates(db: SupabaseClient, ids: string[]) {
  if (ids.length === 0) return { known: [] as KnownVideo[], queued: new Set<string>() };
  const { data: vids, error } = await db
    .from("videos")
    .select("id,youtube_video_id,status,summaries(video_id)")
    .in("youtube_video_id", ids);
  if (error) throw error;
  const known: KnownVideo[] = (vids ?? []).map((v: Record<string, unknown>) => {
    const s = v.summaries;
    return {
      id: v.id as string,
      youtube_video_id: v.youtube_video_id as string,
      status: v.status as string,
      has_summary: Array.isArray(s) ? s.length > 0 : s != null,
    };
  });
  const { data: reqs, error: rErr } = await db
    .from("share_requests")
    .select("youtube_video_id")
    .eq("kind", "summarize")
    .in("status", ["pending", "processing"])
    .in("youtube_video_id", ids);
  if (rErr) throw rErr;
  return { known, queued: new Set((reqs ?? []).map((r) => r.youtube_video_id as string)) };
}

async function channelVideos(
  db: SupabaseClient,
  channelId: string,
  filter: VideoFilter,
  pageToken: string | null,
) {
  const playlistId = playlistIdFor(channelId, filter);
  const items: ChannelVideoItem[] = [];
  let token = pageToken;
  let pages = 0;
  // 필터(일반/라이브)에 맞는 영상이 충분히 모일 때까지 최대 MAX_PAGES 페이지를 훑는다
  do {
    let page: { items?: { contentDetails?: { videoId?: string } }[]; nextPageToken?: string };
    try {
      page = await yt("playlistItems", {
        part: "contentDetails",
        playlistId,
        maxResults: "50",
        ...(token ? { pageToken: token } : {}),
      });
    } catch (e) {
      // 라이브·일반 영상이 하나도 없는 채널은 자동 목록이 없다 → 빈 목록
      if (e instanceof YoutubeFnError && e.status === 404 && filter !== "all") {
        return { items, next_page_token: null };
      }
      throw e;
    }
    pages++;
    token = page.nextPageToken ?? null;
    const ids = (page.items ?? []).map((i) => i.contentDetails?.videoId).filter((x): x is string => !!x);
    if (ids.length === 0) continue;
    const detail = await yt<{ items?: YtVideo[] }>("videos", {
      part: "snippet,contentDetails,liveStreamingDetails",
      id: ids.join(","),
      maxResults: "50",
    });
    const { known, queued } = await dbStates(db, ids);
    items.push(...buildVideoItems(ids, detail.items ?? [], filter, known, queued));
  } while (token && pages < MAX_PAGES && items.length < TARGET_ITEMS);
  return { items, next_page_token: token };
}

// ───────────────── 채널 등록 ─────────────────

async function addChannel(db: SupabaseClient, channelId: string, autoCollect: boolean) {
  const existing = (await registeredChannels(db, [channelId]))[0];
  if (existing) {
    // 이미 있으면 자동 수집을 켜는 경우만 반영한다 (끄는 건 채널 화면에서)
    if (autoCollect && !existing.is_active) {
      const { error } = await db.from("channels").update({ is_active: true }).eq("id", existing.id);
      if (error) throw error;
      return { result: "activated", channel_id: existing.id };
    }
    return { result: "exists", channel_id: existing.id };
  }
  const res = await yt<{ items?: YtChannel[] }>("channels", { part: "snippet", id: channelId });
  const c = res.items?.[0];
  if (!c) throw new YoutubeFnError(404, "not_found", "채널을 찾을 수 없습니다");
  const { data, error } = await db
    .from("channels")
    .upsert(
      {
        youtube_channel_id: channelId,
        title: c.snippet?.title ?? channelId,
        handle: c.snippet?.customUrl || null,
        thumbnail_url: bestThumb(c.snippet?.thumbnails),
        is_active: autoCollect,
      },
      { onConflict: "youtube_channel_id", ignoreDuplicates: false },
    )
    .select("id")
    .single();
  if (error) throw error;
  return { result: "added", channel_id: data.id as string };
}

// ───────────────── 진입점 ─────────────────

export async function handler(req: Request): Promise<Response> {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS_HEADERS });
  if (req.method !== "POST") {
    return json(405, { error: { code: "method_not_allowed", message: "POST만 지원합니다." } });
  }
  try {
    const db = admin();
    const token = bearerToken(req.headers.get("Authorization"));
    if (!token || !looksLikeJwt(token) || !(await isAppOwnerToken(db, token))) {
      return json(401, { error: { code: "unauthorized", message: "인증이 필요합니다." } });
    }
    let body: unknown;
    try {
      body = await req.json();
    } catch {
      throw new YoutubeFnError(422, "invalid_request", "요청 본문이 올바른 JSON이 아닙니다");
    }
    const a = parseAction(body);
    switch (a.action) {
      case "search_channels":
        return json(200, await searchChannels(db, a.q));
      case "channel_videos": {
        const [channel, videos] = await Promise.all([
          a.page_token ? Promise.resolve(null) : channelInfo(db, a.channel_id),
          channelVideos(db, a.channel_id, a.filter, a.page_token),
        ]);
        return json(200, { channel, ...videos });
      }
      case "add_channel":
        const r = await addChannel(db, a.channel_id, a.auto_collect);
        // 새로 만든 경우만 201, 이미 있거나 켜기만 했으면 200
        return json(r.result === "added" ? 201 : 200, r);
    }
  } catch (e) {
    if (e instanceof YoutubeFnError) {
      return json(e.status, { error: { code: e.code, message: e.message } });
    }
    console.error("youtube fn error", e instanceof Error ? e.message : e);
    return json(500, { error: { code: "internal", message: "서버 오류가 발생했습니다." } });
  }
}

if (import.meta.main) Deno.serve(handler);

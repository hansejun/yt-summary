// Edge Function `youtube`의 순수 로직 (네트워크·DB 없이 테스트 가능)

export class YoutubeFnError extends Error {
  constructor(readonly status: number, readonly code: string, message: string) {
    super(message);
  }
}

export type VideoFilter = "all" | "video" | "live";
export type VideoKind = "video" | "live" | "short";
/** 앱에 보여줄 처리 상태 */
export type VideoState = "new" | "queued" | "processing" | "summarized" | "skipped" | "failed";

/** Shorts 판정 기준 (worker `SHORTS_MAX_SEC`와 같게 유지) */
export const SHORTS_MAX_SEC = 60;
/** 한 번 응답에 모을 목표 개수와 훑을 최대 페이지 수 (페이지당 2 unit) */
export const TARGET_ITEMS = 20;
export const MAX_PAGES = 4;

const CHANNEL_ID_RE = /^UC[0-9A-Za-z_-]{22}$/;

export type Action =
  | { action: "search_channels"; q: string }
  | { action: "channel_videos"; channel_id: string; filter: VideoFilter; page_token: string | null }
  | { action: "add_channel"; channel_id: string; auto_collect: boolean };

/** 요청 본문 검증 */
export function parseAction(body: unknown): Action {
  if (typeof body !== "object" || body === null) {
    throw new YoutubeFnError(422, "invalid_request", "요청 본문이 올바르지 않습니다");
  }
  const b = body as Record<string, unknown>;
  switch (b.action) {
    case "search_channels": {
      const q = typeof b.q === "string" ? b.q.trim() : "";
      if (!q) throw new YoutubeFnError(422, "invalid_request", "검색어를 입력하세요");
      if (q.length > 100) throw new YoutubeFnError(422, "invalid_request", "검색어가 너무 깁니다");
      return { action: "search_channels", q };
    }
    case "channel_videos": {
      const channel_id = requireChannelId(b.channel_id);
      const filter = b.filter ?? "all";
      if (filter !== "all" && filter !== "video" && filter !== "live") {
        throw new YoutubeFnError(422, "invalid_request", "filter는 all, video, live 중 하나여야 합니다");
      }
      const token = b.page_token;
      if (token !== undefined && token !== null && (typeof token !== "string" || token.length > 200)) {
        throw new YoutubeFnError(422, "invalid_request", "page_token이 올바르지 않습니다");
      }
      return { action: "channel_videos", channel_id, filter, page_token: (token as string | null) ?? null };
    }
    case "add_channel": {
      const channel_id = requireChannelId(b.channel_id);
      if (typeof b.auto_collect !== "boolean") {
        throw new YoutubeFnError(422, "invalid_request", "auto_collect(true/false)가 필요합니다");
      }
      return { action: "add_channel", channel_id, auto_collect: b.auto_collect };
    }
    default:
      throw new YoutubeFnError(422, "invalid_request", "action이 올바르지 않습니다");
  }
}

function requireChannelId(v: unknown): string {
  if (typeof v !== "string" || !CHANNEL_ID_RE.test(v)) {
    throw new YoutubeFnError(422, "invalid_request", "channel_id(UC로 시작하는 채널 ID)가 올바르지 않습니다");
  }
  return v;
}

/** 채널 ID → 업로드 재생목록 ID (UCxxxx → UUxxxx). channels.list 호출을 아낀다. */
export function uploadsPlaylistId(channelId: string): string {
  return "UU" + channelId.slice(2);
}

/**
 * 필터별 재생목록. YouTube가 채널마다 자동으로 만드는 목록을 쓴다.
 *   all → UU(전체 업로드), video → UULF(일반 영상, Shorts·라이브 제외), live → UULV(라이브 다시보기)
 * Data API에는 Shorts 여부 필드가 없어서 길이만으로는 1~3분 Shorts를 가를 수 없기 때문.
 * 해당 종류의 영상이 없는 채널은 목록이 없어 404가 나므로 빈 목록으로 처리한다.
 */
export function playlistIdFor(channelId: string, filter: VideoFilter): string {
  const suffix = channelId.slice(2);
  switch (filter) {
    case "video":
      return "UULF" + suffix;
    case "live":
      return "UULV" + suffix;
    default:
      return "UU" + suffix;
  }
}

/** ISO 8601 기간(PT1H2M3S, P1DT2H 등) → 초. 해석할 수 없으면 null. */
export function parseIsoDuration(s: string | null | undefined): number | null {
  if (!s) return null;
  const m = /^P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$/.exec(s);
  if (!m) return null;
  const [, d, h, mi, se] = m;
  return (Number(d ?? 0) * 86400) + (Number(h ?? 0) * 3600) + (Number(mi ?? 0) * 60) + Number(se ?? 0);
}

// ───────────────── YouTube API 응답 (필요한 필드만) ─────────────────

export interface YtThumbs {
  default?: { url?: string };
  medium?: { url?: string };
  high?: { url?: string };
}

export interface YtChannel {
  id: string;
  snippet?: { title?: string; description?: string; customUrl?: string; thumbnails?: YtThumbs };
  statistics?: { subscriberCount?: string; videoCount?: string; hiddenSubscriberCount?: boolean };
}

export interface YtVideo {
  id: string;
  snippet?: {
    title?: string;
    publishedAt?: string;
    thumbnails?: YtThumbs;
    liveBroadcastContent?: string;
    channelId?: string;
  };
  contentDetails?: { duration?: string };
  liveStreamingDetails?: { actualStartTime?: string; actualEndTime?: string; scheduledStartTime?: string };
}

export function bestThumb(t: YtThumbs | undefined): string | null {
  return t?.high?.url ?? t?.medium?.url ?? t?.default?.url ?? null;
}

// ───────────────── 앱 응답 ─────────────────

export interface RegisteredChannel {
  id: string;
  youtube_channel_id: string;
  is_active: boolean;
}

export interface ChannelSearchItem {
  youtube_channel_id: string;
  title: string;
  handle: string | null;
  description: string | null;
  thumbnail_url: string | null;
  subscriber_count: number | null;
  video_count: number | null;
  /** 이미 등록된 채널이면 앱의 채널 id와 자동 수집 여부 */
  registered: { id: string; is_active: boolean } | null;
}

/** search.list 순서를 유지하며 channels.list 상세와 등록 여부를 합친다. */
export function buildSearchItems(
  orderedIds: string[],
  channels: YtChannel[],
  registered: RegisteredChannel[],
): ChannelSearchItem[] {
  const byId = new Map(channels.map((c) => [c.id, c]));
  const reg = new Map(registered.map((r) => [r.youtube_channel_id, r]));
  const out: ChannelSearchItem[] = [];
  for (const id of orderedIds) {
    const c = byId.get(id);
    if (!c) continue;
    const stats = c.statistics;
    const r = reg.get(id);
    out.push({
      youtube_channel_id: id,
      title: c.snippet?.title ?? id,
      handle: c.snippet?.customUrl || null,
      description: c.snippet?.description?.trim() || null,
      thumbnail_url: bestThumb(c.snippet?.thumbnails),
      subscriber_count: stats?.hiddenSubscriberCount || stats?.subscriberCount == null
        ? null
        : Number(stats.subscriberCount),
      video_count: stats?.videoCount == null ? null : Number(stats.videoCount),
      registered: r ? { id: r.id, is_active: r.is_active } : null,
    });
  }
  return out;
}

export interface VideoClass {
  kind: VideoKind;
  /** 진행 중·예정 라이브는 아직 요약할 수 없다 */
  available: boolean;
}

/** 영상 종류 판정: 라이브(다시보기 포함) / Shorts / 일반 */
export function classifyVideo(v: YtVideo): VideoClass {
  const lbc = v.snippet?.liveBroadcastContent ?? "none";
  const live = v.liveStreamingDetails;
  if (lbc === "live" || lbc === "upcoming") return { kind: "live", available: false };
  if (live && (live.actualStartTime || live.scheduledStartTime)) {
    return { kind: "live", available: true };
  }
  const sec = parseIsoDuration(v.contentDetails?.duration);
  if (sec !== null && sec > 0 && sec <= SHORTS_MAX_SEC) return { kind: "short", available: true };
  return { kind: "video", available: true };
}

export function matchesFilter(kind: VideoKind, filter: VideoFilter): boolean {
  if (filter === "all") return true;
  if (filter === "live") return kind === "live";
  return kind === "video";
}

/** DB에 저장된 영상 상태 */
export interface KnownVideo {
  id: string;
  youtube_video_id: string;
  status: string;
  has_summary: boolean;
}

export function videoState(known: KnownVideo | undefined, queued: boolean): VideoState {
  if (known?.has_summary) return "summarized";
  if (queued) return "queued";
  if (!known) return "new";
  switch (known.status) {
    case "processing":
      return "processing";
    case "pending":
      return "queued";
    case "failed":
      return "failed";
    case "skipped":
      return "skipped";
    default:
      return "new";
  }
}

export interface ChannelVideoItem {
  youtube_video_id: string;
  title: string;
  url: string;
  thumbnail_url: string | null;
  published_at: string | null;
  duration_sec: number | null;
  kind: VideoKind;
  available: boolean;
  state: VideoState;
  /** 요약이 있으면 앱의 영상 id (상세 화면 이동용) */
  video_id: string | null;
  /** 채널 멤버십 회원 전용 영상 */
  members_only: boolean;
}

/** 재생목록 순서대로 영상 상세·필터·DB 상태를 합친다. */
export function buildVideoItems(
  orderedIds: string[],
  videos: YtVideo[],
  filter: VideoFilter,
  known: KnownVideo[],
  queuedIds: Set<string>,
  entries: Map<string, PlaylistEntry> = new Map(),
): ChannelVideoItem[] {
  const byId = new Map(videos.map((v) => [v.id, v]));
  const k = new Map(known.map((x) => [x.youtube_video_id, x]));
  const out: ChannelVideoItem[] = [];
  for (const id of orderedIds) {
    const e = entries.get(id);
    const members = e?.members ?? false;
    const v = byId.get(id) ?? (members ? entryAsVideo(e!, filter) : undefined);
    if (!v) continue; // 비공개·삭제된 영상은 videos.list에 나오지 않는다
    const cls = classifyVideo(v);
    if (!matchesFilter(cls.kind, filter)) continue;
    const kv = k.get(id);
    out.push({
      youtube_video_id: id,
      title: v.snippet?.title ?? id,
      url: `https://www.youtube.com/watch?v=${id}`,
      thumbnail_url: bestThumb(v.snippet?.thumbnails),
      published_at: v.snippet?.publishedAt ?? null,
      duration_sec: parseIsoDuration(v.contentDetails?.duration),
      kind: cls.kind,
      available: cls.available,
      state: videoState(kv, queuedIds.has(id)),
      video_id: kv?.has_summary ? kv.id : null,
      members_only: members,
    });
  }
  return out;
}

// ───────────────── 공개 + 회원 전용 병합 ─────────────────

/** 재생목록 한 항목 (병합·정렬용). */
export interface PlaylistEntry {
  id: string;
  /** 영상 게시 시각 (playlistItems.contentDetails.videoPublishedAt) */
  at: string | null;
  members: boolean;
  title?: string | null;
  thumbnails?: YtThumbs;
}

/** 각 목록에서 다음에 읽을 위치. null이면 그 목록은 끝. */
export interface SourceCursor {
  t: string | null; // playlistItems pageToken (null = 첫 페이지)
  o: number; // 그 페이지 안에서 이미 보여 준 개수
}

export interface VideoSource {
  playlistId: string;
  members: boolean;
}

/**
 * 탭(필터)별로 읽을 자동 재생목록: 공개 목록 + 같은 종류의 회원 전용 목록.
 * - 일반 영상: UULF + UUMF (쇼츠·라이브 제외)
 * - 라이브: UULV + UUMV
 * - 전체: UU + UUMO
 */
export function sourcesFor(channelId: string, filter: VideoFilter): VideoSource[] {
  const suffix = channelId.slice(2);
  const [pub, mem] = filter === "video" ? ["UULF", "UUMF"] : filter === "live" ? ["UULV", "UUMV"] : ["UU", "UUMO"];
  return [
    { playlistId: pub + suffix, members: false },
    { playlistId: mem + suffix, members: true },
  ];
}

/** 커서 → page_token 문자열 (모든 목록이 끝났으면 null). */
export function encodeCursor(states: (SourceCursor | null)[]): string | null {
  if (states.every((s) => s === null)) return null;
  const raw = JSON.stringify({ v: 1, s: states });
  return btoa(raw).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}

/** page_token → 커서. 토큰이 없으면 모든 목록의 처음. */
export function decodeCursor(token: string | null, n: number): (SourceCursor | null)[] {
  if (!token) return Array.from({ length: n }, () => ({ t: null, o: 0 }));
  try {
    const b64 = token.replaceAll("-", "+").replaceAll("_", "/");
    const obj = JSON.parse(atob(b64 + "=".repeat((4 - (b64.length % 4)) % 4)));
    const s = obj?.s;
    if (obj?.v !== 1 || !Array.isArray(s) || s.length !== n) throw new Error("shape");
    return s.map((x: unknown) => {
      if (x === null) return null;
      const c = x as SourceCursor;
      if ((c.t !== null && typeof c.t !== "string") || !Number.isInteger(c.o) || c.o < 0) {
        throw new Error("cursor");
      }
      return { t: c.t, o: c.o };
    });
  } catch {
    throw new YoutubeFnError(422, "invalid_request", "page_token이 올바르지 않습니다");
  }
}

/**
 * 목록들을 게시 시각 최신순으로 합쳐 최대 target개를 고른다.
 * 다음 페이지가 남은 목록의 버퍼가 비면 거기서 멈춘다 (그 목록의 다음 항목이 더 최신일 수 있으므로).
 * 반환: 고른 항목과 목록별로 소비한 개수.
 */
export function mergeByDate(
  bufs: { items: PlaylistEntry[]; more: boolean }[],
  target: number,
): { picked: PlaylistEntry[]; taken: number[] } {
  const taken = bufs.map(() => 0);
  const picked: PlaylistEntry[] = [];
  const key = (e: PlaylistEntry) => (e.at ? Date.parse(e.at) || 0 : 0);
  while (picked.length < target) {
    let best = -1;
    let stop = false;
    for (let i = 0; i < bufs.length; i++) {
      const rest = bufs[i].items.length - taken[i];
      if (rest <= 0) {
        if (bufs[i].more) stop = true;
        continue;
      }
      if (best < 0 || key(bufs[i].items[taken[i]]) > key(bufs[best].items[taken[best]])) best = i;
    }
    if (stop || best < 0) break;
    picked.push(bufs[best].items[taken[best]]);
    taken[best]++;
  }
  return { picked, taken };
}

/** 회원 전용 영상이 videos.list에 없을 때 재생목록 정보로 최소한의 영상 정보를 만든다. */
function entryAsVideo(e: PlaylistEntry, filter: VideoFilter): YtVideo | undefined {
  const title = e.title ?? "";
  if (!title || title === "Private video" || title === "Deleted video") return undefined;
  return {
    id: e.id,
    snippet: {
      title,
      publishedAt: e.at ?? undefined,
      thumbnails: e.thumbnails,
      liveBroadcastContent: "none",
    },
    ...(filter === "live" ? { liveStreamingDetails: { actualStartTime: e.at ?? undefined } } : {}),
  } as YtVideo;
}

/** YouTube API 오류 응답 → 앱 오류 */
export function mapYoutubeError(status: number, body: unknown): YoutubeFnError {
  const reason = (body as { error?: { errors?: { reason?: string }[] } })?.error?.errors?.[0]?.reason;
  if (reason === "quotaExceeded" || reason === "rateLimitExceeded" || status === 429) {
    return new YoutubeFnError(429, "quota_exceeded", "오늘 YouTube API 한도를 다 썼어요. 내일(태평양 시간 자정) 다시 시도하세요.");
  }
  if (reason === "playlistNotFound" || reason === "channelNotFound" || status === 404) {
    return new YoutubeFnError(404, "not_found", "채널 또는 영상 목록을 찾을 수 없습니다");
  }
  if (status === 400 || status === 403) {
    return new YoutubeFnError(502, "youtube_error", "YouTube API 요청이 거부되었습니다 (키·권한 확인 필요)");
  }
  return new YoutubeFnError(502, "youtube_error", "YouTube API 호출에 실패했습니다");
}

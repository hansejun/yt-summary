// intake 순수 로직 (네트워크/DB 비의존). 기존 worker의 ytsum.youtube.url / services.queue 규칙을 그대로 옮겼다.

export type ShareKind = "summarize" | "subscribe";

export interface ParsedYoutubeUrl {
  kind: "video" | "channel";
  videoId?: string;
  channelId?: string;
  handle?: string; // '@' 포함
}

const VIDEO_ID_RE = /^[A-Za-z0-9_-]{11}$/;
const CHANNEL_ID_RE = /^UC[A-Za-z0-9_-]{22}$/;
const HANDLE_RE = /^@[\p{L}\p{N}_.\-]{1,100}$/u;

// 텍스트 속 URL 후보: 스킴이 있거나, 스킴 없이 youtube.com / youtu.be 로 시작하는 토큰
const URL_CANDIDATE_RE =
  /(?:https?:\/\/[^\s<>"']+)|(?:(?:www\.|m\.|music\.)?(?:youtube\.com|youtu\.be)\/[^\s<>"']+)/gi;
const TRAILING_PUNCT = ".,;:!?)]}>'\"。、，";

const YOUTUBE_HOSTS = new Set([
  "youtube.com",
  "www.youtube.com",
  "m.youtube.com",
  "music.youtube.com",
]);
const VIDEO_PATH_PREFIXES = new Set(["live", "shorts", "embed", "v"]);

function stripTrailing(s: string): string {
  let end = s.length;
  while (end > 0 && TRAILING_PUNCT.includes(s[end - 1])) end--;
  return s.slice(0, end);
}

function video(id: string): ParsedYoutubeUrl | null {
  return VIDEO_ID_RE.test(id) ? { kind: "video", videoId: id } : null;
}

function safeDecode(s: string): string {
  try {
    return decodeURIComponent(s);
  } catch {
    return s;
  }
}

/** URL 하나를 파싱한다. YouTube URL이 아니거나 형식을 모르면 null. */
export function parseYoutubeUrl(url: string): ParsedYoutubeUrl | null {
  let raw = stripTrailing(url.trim());
  if (!raw) return null;
  if (!raw.includes("://")) raw = "https://" + raw;
  let parsed: URL;
  try {
    parsed = new URL(raw);
  } catch {
    return null;
  }
  const host = parsed.hostname.toLowerCase();
  const segments = parsed.pathname.split("/").filter((s) => s.length > 0);

  if (host === "youtu.be") {
    return segments.length ? video(segments[0]) : null;
  }
  if (!YOUTUBE_HOSTS.has(host)) return null;
  if (!segments.length) return null;

  const first = safeDecode(segments[0]);
  if (first === "watch") {
    const v = parsed.searchParams.get("v");
    return v ? video(v) : null;
  }
  if (VIDEO_PATH_PREFIXES.has(first) && segments.length >= 2) {
    return video(segments[1]);
  }
  if (first === "channel" && segments.length >= 2) {
    return CHANNEL_ID_RE.test(segments[1]) ? { kind: "channel", channelId: segments[1] } : null;
  }
  if (first.startsWith("@") && HANDLE_RE.test(first)) {
    return { kind: "channel", handle: first };
  }
  return null;
}

/** 임의의 텍스트에서 첫 번째로 파싱되는 YouTube URL을 찾는다 (11자 영상 ID 단독 입력도 허용). */
export function findYoutubeUrl(text: string): ParsedYoutubeUrl | null {
  const stripped = text.trim();
  if (VIDEO_ID_RE.test(stripped)) return video(stripped);
  for (const m of text.matchAll(URL_CANDIDATE_RE)) {
    const r = parseYoutubeUrl(m[0]);
    if (r) return r;
  }
  return null;
}

export function canonicalUrl(p: ParsedYoutubeUrl): string {
  if (p.kind === "video") return `https://www.youtube.com/watch?v=${p.videoId}`;
  if (p.channelId) return `https://www.youtube.com/channel/${p.channelId}`;
  return `https://www.youtube.com/${p.handle}`;
}

// ───────────── 요청 검증 / 계획 ─────────────

export class IntakeError extends Error {
  constructor(
    public status: number,
    public code: string,
    message: string,
  ) {
    super(message);
  }
}

export const NO_URL_MESSAGE = "YouTube URL을 찾을 수 없습니다";
export const NOT_VIDEO_MESSAGE = "영상 URL이 아닙니다";

/** 요청 본문 검증 → 공유 텍스트와 kind. 잘못되면 IntakeError(422). */
export function validateBody(body: unknown): { text: string; kind: ShareKind } {
  if (typeof body !== "object" || body === null) {
    throw new IntakeError(422, "invalid_request", "요청 본문이 올바르지 않습니다");
  }
  const { url, kind } = body as Record<string, unknown>;
  if (typeof url !== "string" || !url.trim()) {
    throw new IntakeError(422, "invalid_request", "url이 필요합니다");
  }
  if (kind !== undefined && kind !== null && kind !== "summarize" && kind !== "subscribe") {
    throw new IntakeError(422, "invalid_request", "kind는 summarize 또는 subscribe여야 합니다");
  }
  return { text: url, kind: (kind as ShareKind | undefined) ?? "summarize" };
}

/** 텍스트에서 URL을 찾고 kind 규칙을 검사한다. summarize + 채널 URL, URL 없음은 422. */
export function planIntake(text: string, kind: ShareKind): ParsedYoutubeUrl {
  const parsed = findYoutubeUrl(text);
  if (!parsed) throw new IntakeError(422, "invalid_request", NO_URL_MESSAGE);
  if (kind === "summarize" && (parsed.kind !== "video" || !parsed.videoId)) {
    throw new IntakeError(422, "invalid_request", NOT_VIDEO_MESSAGE);
  }
  return parsed;
}

// ───────────── 응답 변환 ─────────────

export interface ShareRequestRow {
  id: string;
  kind: string;
  url: string;
  youtube_video_id: string | null;
  title: string | null;
  thumbnail_url: string | null;
  status: string;
  video_id: string | null;
  error: string | null;
  created_at: string;
  handled_at: string | null;
}

/** DB 행 → docs/api.md의 QueueItem (필드 고정). */
export function toQueueItem(r: ShareRequestRow): ShareRequestRow {
  return {
    id: r.id,
    kind: r.kind,
    url: r.url,
    youtube_video_id: r.youtube_video_id ?? null,
    title: r.title ?? null,
    thumbnail_url: r.thumbnail_url ?? null,
    status: r.status,
    video_id: r.video_id ?? null,
    error: r.error ?? null,
    created_at: r.created_at,
    handled_at: r.handled_at ?? null,
  };
}

/** Postgres 고유 제약 위반(23505) 여부 — 부분 unique 인덱스 경쟁 상태 처리용. */
export function isUniqueViolation(err: { code?: string } | null | undefined): boolean {
  return err?.code === "23505";
}

/** 상수 시간 문자열 비교 (길이가 달라도 전체를 순회). */
export function timingSafeEqual(a: string, b: string): boolean {
  const enc = new TextEncoder();
  const x = enc.encode(a);
  const y = enc.encode(b);
  let diff = x.length ^ y.length;
  const n = Math.max(x.length, y.length);
  for (let i = 0; i < n; i++) diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return diff === 0;
}

/** Authorization 헤더에서 Bearer 토큰 추출. */
export function bearerToken(header: string | null): string | null {
  if (!header) return null;
  const m = /^Bearer\s+(.+)$/i.exec(header.trim());
  return m ? m[1].trim() : null;
}

/** JWT처럼 보이는지(점 2개) — INTAKE_TOKEN 비교 후 사용자 토큰 검증 경로를 탈지 판단. */
export function looksLikeJwt(token: string): boolean {
  return token.split(".").length === 3;
}

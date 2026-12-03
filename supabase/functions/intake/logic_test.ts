import { assert, assertEquals, assertThrows } from "jsr:@std/assert@1";
import {
  bearerToken,
  canonicalUrl,
  findYoutubeUrl,
  IntakeError,
  isUniqueViolation,
  looksLikeJwt,
  parseYoutubeUrl,
  planIntake,
  timingSafeEqual,
  toQueueItem,
  validateBody,
} from "./logic.ts";

const VID = "dQw4w9WgXcQ";
const CHAN = "UCuAXFkgsw1L7xaCfnd5JJOw";

for (
  const url of [
    `https://www.youtube.com/watch?v=${VID}`,
    `https://youtube.com/watch?v=${VID}&t=42s&si=abc`,
    `https://m.youtube.com/watch?v=${VID}`,
    `https://youtu.be/${VID}`,
    `https://youtu.be/${VID}?si=xyz&t=10`,
    `https://www.youtube.com/live/${VID}?si=a`,
    `https://www.youtube.com/shorts/${VID}`,
    `https://www.youtube.com/embed/${VID}`,
    `youtube.com/watch?v=${VID}`,
    `https://www.youtube.com/watch?feature=share&v=${VID}`,
    `https://music.youtube.com/watch?v=${VID}`,
  ]
) {
  Deno.test(`영상 URL 파싱: ${url}`, () => {
    const p = parseYoutubeUrl(url);
    assertEquals(p, { kind: "video", videoId: VID });
  });
}

Deno.test("채널 URL 파싱", () => {
  assertEquals(parseYoutubeUrl(`https://www.youtube.com/channel/${CHAN}`), {
    kind: "channel",
    channelId: CHAN,
  });
  assertEquals(parseYoutubeUrl("https://www.youtube.com/@some.handle?si=1"), {
    kind: "channel",
    handle: "@some.handle",
  });
  assertEquals(parseYoutubeUrl("https://www.youtube.com/@한글채널"), {
    kind: "channel",
    handle: "@한글채널",
  });
});

for (
  const url of [
    "https://example.com/watch?v=" + VID,
    "https://notyoutube.com/watch?v=" + VID,
    "https://www.youtube.com/",
    "https://youtu.be/short",
    "https://www.youtube.com/watch",
    "https://www.youtube.com/channel/UCshort",
    "",
  ]
) {
  Deno.test(`잘못된 URL은 null: "${url}"`, () => {
    assertEquals(parseYoutubeUrl(url), null);
  });
}

Deno.test("공유 문구에서 첫 YouTube URL을 찾는다", () => {
  const text = `이 영상 좀 보세요 https://example.com/a 그리고 https://youtu.be/${VID}?si=abc 끝.`;
  assertEquals(findYoutubeUrl(text)?.videoId, VID);
});

Deno.test("URL 끝 문장부호 무시", () => {
  assertEquals(findYoutubeUrl(`(https://www.youtube.com/watch?v=${VID}).`)?.videoId, VID);
  assertEquals(findYoutubeUrl(`보세요 https://youtu.be/${VID}!`)?.videoId, VID);
});

Deno.test("영상 ID 단독 입력 허용", () => {
  assertEquals(findYoutubeUrl(VID)?.videoId, VID);
  assertEquals(findYoutubeUrl(`  ${VID}\n`)?.videoId, VID);
});

Deno.test("스킴 없는 URL이 텍스트에 섞여도 찾는다", () => {
  assertEquals(findYoutubeUrl(`링크: youtu.be/${VID}`)?.videoId, VID);
});

Deno.test("URL이 없으면 null", () => {
  assertEquals(findYoutubeUrl("안녕하세요 링크 없음"), null);
  assertEquals(findYoutubeUrl(""), null);
});

Deno.test("canonicalUrl", () => {
  assertEquals(canonicalUrl({ kind: "video", videoId: VID }), `https://www.youtube.com/watch?v=${VID}`);
  assertEquals(
    canonicalUrl({ kind: "channel", channelId: CHAN }),
    `https://www.youtube.com/channel/${CHAN}`,
  );
  assertEquals(canonicalUrl({ kind: "channel", handle: "@abc" }), "https://www.youtube.com/@abc");
});

Deno.test("validateBody: 기본 kind는 summarize", () => {
  assertEquals(validateBody({ url: "x" }), { text: "x", kind: "summarize" });
  assertEquals(validateBody({ url: "x", kind: "subscribe" }).kind, "subscribe");
});

Deno.test("validateBody: 잘못된 입력은 422", () => {
  for (const bad of [null, "str", {}, { url: "" }, { url: 3 }, { url: "x", kind: "foo" }]) {
    const e = assertThrows(() => validateBody(bad), IntakeError);
    assertEquals(e.status, 422);
    assertEquals(e.code, "invalid_request");
  }
});

Deno.test("planIntake: URL 없음 → 422", () => {
  const e = assertThrows(() => planIntake("링크 없음", "summarize"), IntakeError);
  assertEquals([e.status, e.message], [422, "YouTube URL을 찾을 수 없습니다"]);
});

Deno.test("planIntake: summarize + 채널 URL → 422 영상 URL이 아닙니다", () => {
  const e = assertThrows(() => planIntake("https://www.youtube.com/@abc", "summarize"), IntakeError);
  assertEquals([e.status, e.message], [422, "영상 URL이 아닙니다"]);
});

Deno.test("planIntake: subscribe는 채널/영상 URL 모두 허용", () => {
  assertEquals(planIntake("https://www.youtube.com/@abc", "subscribe").handle, "@abc");
  assertEquals(planIntake(`https://youtu.be/${VID}`, "subscribe").videoId, VID);
});

Deno.test("toQueueItem: 필드 고정 및 null 보정", () => {
  const item = toQueueItem({
    id: "i",
    kind: "summarize",
    url: "u",
    youtube_video_id: null,
    title: null,
    thumbnail_url: null,
    status: "pending",
    video_id: null,
    error: null,
    created_at: "t",
    handled_at: null,
    extra: 1,
  } as never);
  assertEquals(Object.keys(item).sort(), [
    "created_at", "error", "handled_at", "id", "kind", "status",
    "thumbnail_url", "title", "url", "video_id", "youtube_video_id",
  ]);
});

Deno.test("isUniqueViolation", () => {
  assert(isUniqueViolation({ code: "23505" }));
  assert(!isUniqueViolation({ code: "42P01" }));
  assert(!isUniqueViolation(null));
});

Deno.test("timingSafeEqual", () => {
  assert(timingSafeEqual("abc", "abc"));
  assert(!timingSafeEqual("abc", "abd"));
  assert(!timingSafeEqual("abc", "abcd"));
  assert(!timingSafeEqual("", "a"));
  assert(timingSafeEqual("", ""));
});

Deno.test("bearerToken / looksLikeJwt", () => {
  assertEquals(bearerToken("Bearer abc"), "abc");
  assertEquals(bearerToken("bearer   abc "), "abc");
  assertEquals(bearerToken("Basic abc"), null);
  assertEquals(bearerToken(null), null);
  assert(looksLikeJwt("a.b.c"));
  assert(!looksLikeJwt("abcdef"));
});

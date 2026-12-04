import { assert, assertEquals, assertThrows } from "jsr:@std/assert@1";
import {
  buildSearchItems,
  buildVideoItems,
  decodeCursor,
  encodeCursor,
  mergeByDate,
  sourcesFor,
  classifyVideo,
  mapYoutubeError,
  parseAction,
  parseIsoDuration,
  playlistIdFor,
  uploadsPlaylistId,
  videoState,
  type YtVideo,
  YoutubeFnError,
} from "./logic.ts";

const CHAN = "UCYO_jab_esuFRV4b17AJtAw";

Deno.test("parseAction: 채널 검색", () => {
  assertEquals(parseAction({ action: "search_channels", q: "  3blue1brown " }), {
    action: "search_channels",
    q: "3blue1brown",
  });
  assertThrows(() => parseAction({ action: "search_channels", q: "  " }), YoutubeFnError);
  assertThrows(() => parseAction({ action: "search_channels", q: "x".repeat(101) }), YoutubeFnError);
});

Deno.test("parseAction: 채널 영상 목록 기본값과 검증", () => {
  assertEquals(parseAction({ action: "channel_videos", channel_id: CHAN }), {
    action: "channel_videos",
    channel_id: CHAN,
    filter: "all",
    page_token: null,
  });
  assertEquals(parseAction({ action: "channel_videos", channel_id: CHAN, filter: "live", page_token: "EAAa" }), {
    action: "channel_videos",
    channel_id: CHAN,
    filter: "live",
    page_token: "EAAa",
  });
  assertThrows(() => parseAction({ action: "channel_videos", channel_id: "UCshort" }), YoutubeFnError);
  assertThrows(() => parseAction({ action: "channel_videos", channel_id: CHAN, filter: "shorts" }), YoutubeFnError);
  assertThrows(() => parseAction({ action: "channel_videos", channel_id: CHAN, page_token: 3 }), YoutubeFnError);
});

Deno.test("parseAction: 채널 추가는 자동 수집 여부가 필수", () => {
  assertEquals(parseAction({ action: "add_channel", channel_id: CHAN, auto_collect: false }), {
    action: "add_channel",
    channel_id: CHAN,
    auto_collect: false,
  });
  assertThrows(() => parseAction({ action: "add_channel", channel_id: CHAN }), YoutubeFnError);
  assertThrows(() => parseAction({ action: "nope" }), YoutubeFnError);
  assertThrows(() => parseAction(null), YoutubeFnError);
});

Deno.test("uploadsPlaylistId / playlistIdFor", () => {
  assertEquals(uploadsPlaylistId(CHAN), "UUYO_jab_esuFRV4b17AJtAw");
  assertEquals(playlistIdFor(CHAN, "all"), "UUYO_jab_esuFRV4b17AJtAw");
  assertEquals(playlistIdFor(CHAN, "video"), "UULFYO_jab_esuFRV4b17AJtAw");
  assertEquals(playlistIdFor(CHAN, "live"), "UULVYO_jab_esuFRV4b17AJtAw");
});

Deno.test("parseIsoDuration", () => {
  assertEquals(parseIsoDuration("PT46M13S"), 2773);
  assertEquals(parseIsoDuration("PT3H43M10S"), 13390);
  assertEquals(parseIsoDuration("PT59S"), 59);
  assertEquals(parseIsoDuration("P1DT1S"), 86401);
  assertEquals(parseIsoDuration("P0D"), 0);
  assertEquals(parseIsoDuration("garbage"), null);
  assertEquals(parseIsoDuration(undefined), null);
});

const vid = (id: string, extra: Partial<YtVideo> = {}): YtVideo => ({
  id,
  snippet: { title: `t-${id}`, publishedAt: "2026-11-01T00:00:00Z", liveBroadcastContent: "none" },
  contentDetails: { duration: "PT10M" },
  ...extra,
});

Deno.test("classifyVideo: 일반·Shorts·라이브 다시보기·진행 중 라이브", () => {
  assertEquals(classifyVideo(vid("a")), { kind: "video", available: true });
  assertEquals(classifyVideo(vid("b", { contentDetails: { duration: "PT45S" } })), {
    kind: "short",
    available: true,
  });
  assertEquals(
    classifyVideo(vid("c", { liveStreamingDetails: { actualStartTime: "x", actualEndTime: "y" } })),
    { kind: "live", available: true },
  );
  assertEquals(
    classifyVideo(vid("d", {
      snippet: { liveBroadcastContent: "upcoming" },
      liveStreamingDetails: { scheduledStartTime: "x" },
    })),
    { kind: "live", available: false },
  );
  assertEquals(classifyVideo(vid("e", { snippet: { liveBroadcastContent: "live" } })), {
    kind: "live",
    available: false,
  });
  // 길이를 모르는 일반 영상(P0D)은 Shorts로 보지 않는다
  assertEquals(classifyVideo(vid("f", { contentDetails: { duration: "P0D" } })).kind, "video");
});

Deno.test("videoState: 요약 > 예약 > DB 상태", () => {
  assertEquals(videoState(undefined, false), "new");
  assertEquals(videoState(undefined, true), "queued");
  const base = { id: "u1", youtube_video_id: "a", has_summary: false };
  assertEquals(videoState({ ...base, status: "skipped" }, false), "skipped");
  assertEquals(videoState({ ...base, status: "skipped" }, true), "queued");
  assertEquals(videoState({ ...base, status: "pending" }, false), "queued");
  assertEquals(videoState({ ...base, status: "processing" }, false), "processing");
  assertEquals(videoState({ ...base, status: "failed" }, false), "failed");
  assertEquals(videoState({ ...base, status: "done", has_summary: true }, true), "summarized");
  // 요약을 지운 영상은 skipped → 다시 예약 가능
  assertEquals(videoState({ ...base, status: "done" }, false), "new");
});

Deno.test("buildVideoItems: 순서 유지·필터·비공개 제외·상태 합치기", () => {
  const ids = ["a", "gone", "live1", "s1", "b"];
  const videos = [
    vid("b"),
    vid("a"),
    vid("live1", { liveStreamingDetails: { actualStartTime: "x" } }),
    vid("s1", { contentDetails: { duration: "PT30S" } }),
  ];
  const known = [
    { id: "uuid-a", youtube_video_id: "a", status: "done", has_summary: true },
    { id: "uuid-b", youtube_video_id: "b", status: "skipped", has_summary: false },
  ];
  const all = buildVideoItems(ids, videos, "all", known, new Set(["live1"]));
  assertEquals(all.map((x) => x.youtube_video_id), ["a", "live1", "s1", "b"]);
  assertEquals(all[0].state, "summarized");
  assertEquals(all[0].video_id, "uuid-a");
  assertEquals(all[1].state, "queued");
  assertEquals(all[3].state, "skipped");
  assertEquals(all[3].video_id, null);
  assertEquals(all[0].duration_sec, 600);
  assertEquals(all[0].url, "https://www.youtube.com/watch?v=a");

  assertEquals(buildVideoItems(ids, videos, "video", known, new Set()).map((x) => x.youtube_video_id), ["a", "b"]);
  assertEquals(buildVideoItems(ids, videos, "live", known, new Set()).map((x) => x.youtube_video_id), ["live1"]);
});

Deno.test("buildSearchItems: 검색 순서·구독자 숨김·등록 여부", () => {
  const items = buildSearchItems(
    ["c2", "c1", "missing"],
    [
      {
        id: "c1",
        snippet: { title: "One", customUrl: "@one", description: " hi ", thumbnails: { medium: { url: "m" } } },
        statistics: { subscriberCount: "1200", videoCount: "30" },
      },
      { id: "c2", snippet: { title: "Two" }, statistics: { hiddenSubscriberCount: true, subscriberCount: "0" } },
    ],
    [{ id: "uuid-1", youtube_channel_id: "c1", is_active: false }],
  );
  assertEquals(items.map((i) => i.youtube_channel_id), ["c2", "c1"]);
  assertEquals(items[0].subscriber_count, null);
  assertEquals(items[0].registered, null);
  assertEquals(items[1].handle, "@one");
  assertEquals(items[1].description, "hi");
  assertEquals(items[1].thumbnail_url, "m");
  assertEquals(items[1].subscriber_count, 1200);
  assertEquals(items[1].registered, { id: "uuid-1", is_active: false });
});

Deno.test("mapYoutubeError: 한도 초과·없음·거부", () => {
  const quota = mapYoutubeError(403, { error: { errors: [{ reason: "quotaExceeded" }] } });
  assertEquals([quota.status, quota.code], [429, "quota_exceeded"]);
  assertEquals(mapYoutubeError(404, { error: { errors: [{ reason: "playlistNotFound" }] } }).status, 404);
  const denied = mapYoutubeError(403, { error: { errors: [{ reason: "forbidden" }] } });
  assertEquals([denied.status, denied.code], [502, "youtube_error"]);
  assert(!denied.message.includes("key="));
});

// ───────── 공개 + 회원 전용 병합 ─────────

Deno.test("sourcesFor: 탭별 공개·회원 전용 목록", () => {
  const s = (f: "all" | "video" | "live") => sourcesFor(CHAN, f).map((x) => `${x.playlistId.slice(0, 4)}:${x.members}`);
  assertEquals(s("video"), ["UULF:false", "UUMF:true"]);
  assertEquals(s("live"), ["UULV:false", "UUMV:true"]);
  assertEquals(s("all"), ["UUYO:false", "UUMO:true"]);
});

Deno.test("커서: 왕복·모두 끝나면 null·잘못된 토큰은 422", () => {
  const states = [{ t: "CDIQAA", o: 7 }, null];
  assertEquals(decodeCursor(encodeCursor(states), 2), states);
  assertEquals(encodeCursor([null, null]), null);
  assertEquals(decodeCursor(null, 2), [{ t: null, o: 0 }, { t: null, o: 0 }]);
  for (const bad of ["@@@", encodeCursor([{ t: null, o: 1 }])!]) {
    try {
      decodeCursor(bad, 2);
      throw new Error("통과하면 안 됨");
    } catch (e) {
      assertEquals((e as YoutubeFnError).status, 422);
    }
  }
});

Deno.test("mergeByDate: 최신순 병합, 다음 페이지가 남은 목록이 비면 멈춤", () => {
  const e = (id: string, at: string, members = false) => ({ id, at, members });
  const pub = [e("p1", "2026-12-03T00:00:00Z"), e("p2", "2026-11-01T00:00:00Z")];
  const mem = [e("m1", "2026-12-01T00:00:00Z", true), e("m2", "2026-10-01T00:00:00Z", true)];
  const r = mergeByDate([{ items: pub, more: false }, { items: mem, more: false }], 10);
  assertEquals(r.picked.map((x) => x.id), ["p1", "m1", "p2", "m2"]);
  assertEquals(r.taken, [2, 2]);
  // 공개 목록에 다음 페이지가 있으면, 공개 목록을 다 쓴 순간 멈춘다
  const r2 = mergeByDate([{ items: pub, more: true }, { items: mem, more: false }], 10);
  assertEquals(r2.picked.map((x) => x.id), ["p1", "m1", "p2"]);
  assertEquals(r2.taken, [2, 1]);
  // target 제한
  assertEquals(mergeByDate([{ items: pub, more: false }, { items: mem, more: false }], 1).taken, [1, 0]);
});

Deno.test("buildVideoItems: 회원 전용 표시·videos.list에 없으면 재생목록 정보로", () => {
  const entries = new Map([
    ["m1", { id: "m1", at: "2026-12-01T00:00:00Z", members: true, title: "회원 라이브", thumbnails: { high: { url: "h" } } }],
    ["m2", { id: "m2", at: null, members: true, title: "Private video" }],
    ["p1", { id: "p1", at: null, members: false, title: "공개" }],
  ]);
  const items = buildVideoItems(["m1", "m2", "p1"], [], "live", [], new Set(), entries);
  assertEquals(items.map((x) => [x.youtube_video_id, x.members_only, x.kind]), [["m1", true, "live"]]);
  assertEquals(items[0].thumbnail_url, "h");
  const withDetail = buildVideoItems(["p1"], [{ id: "p1", snippet: { title: "공개" } }], "all", [], new Set(), entries);
  assertEquals(withDetail[0].members_only, false);
});

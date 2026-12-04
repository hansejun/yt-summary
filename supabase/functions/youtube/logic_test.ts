import { assert, assertEquals, assertThrows } from "jsr:@std/assert@1";
import {
  buildSearchItems,
  buildVideoItems,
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

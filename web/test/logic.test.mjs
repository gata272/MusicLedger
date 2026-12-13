import assert from "node:assert";
import { createBuilder, addEntry, finalizeBuilder, periodStats, artistStats, computeEras, itunesRetryDelay } from "../src/core.js";

const b = createBuilder();
const entry = (ts, track, artist, ms, extra = {}) => ({
  ts, master_metadata_track_name: track, master_metadata_album_artist_name: artist,
  master_metadata_album_album_name: "アルバム", ms_played: ms, ...extra
});
addEntry(b, entry("2025-01-10T12:00:00Z", "曲A", "Ado", 180000));
addEntry(b, entry("2025-01-11T12:00:00Z", "曲A", "Ado", 60000, { skipped: true }));
addEntry(b, entry("2025-02-01T12:00:00Z", "曲B", "ヨルシカ", 240000));
addEntry(b, entry("2026-01-01T12:00:00Z", "曲C", "Ado", 120000));
const agg = finalizeBuilder(b, "test");
assert.equal(agg.total, 4);

// 期間集計
const p = periodStats(agg, "2025-01-01", "2025-01-31");
assert.equal(p.total, 2);
assert.equal(p.artists[0].name, "Ado");

// アーティスト集計
const a = artistStats(agg, "Ado", "0000-01-01", "9999-12-31");
assert.equal(a.total, 3);
assert.equal(a.tracks[0].t, "曲A");

// 時代区分（エラーなく配列）
assert.ok(Array.isArray(computeEras(agg)));

// 制覇率の土台: 聴いた曲の導出に使う tracks が保持される
assert.ok(agg.tracks.some(t => t.t === "曲B" && t.a === "ヨルシカ"));

// リトライ判定
assert.equal(itunesRetryDelay(429, 0), 10000);
assert.equal(itunesRetryDelay(403, 2), 40000);
assert.equal(itunesRetryDelay(429, 3), null);
assert.equal(itunesRetryDelay(500, 0), null);

console.log("logic tests passed");

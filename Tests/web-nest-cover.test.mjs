import test from "node:test";
import assert from "node:assert/strict";
import { coverImageSource, maxCoverBytes, prepareCoverPhoto, coverLayout, coverFrame, panCover } from "../web/nest-cover.mjs";

test("saved crop layouts round-trip while legacy covers default to centered and unzoomed", () => {
  const layout = { position_x: 0.1, position_y: 0.9, zoom: 2.5 };
  assert.deepEqual(coverLayout(JSON.parse(JSON.stringify({ layout }))), layout);
  assert.deepEqual(coverLayout({}), { position_x: 0.5, position_y: 0.5, zoom: 1 });
  for (const invalid of [
    { ...layout, zoom: 0.9 }, { ...layout, zoom: 4.1 }, { ...layout, zoom: NaN },
    { ...layout, position_x: -0.1 }, { ...layout, position_y: 1.1 },
    { ...layout, position_x: "0.5" }, {}, null,
  ]) assert.throws(() => coverLayout({ layout: invalid }), /layout is invalid/);
});

test("dragging and zoom keep the image covering the frame, clamp edges and preserve proportions on resize", () => {
  const layout = coverLayout({});
  const top = panCover(layout, 1000, 1000, 600, 1200, 400, 100);
  const bottom = panCover(layout, -1000, -1000, 600, 1200, 400, 100);
  assert.equal(top.position_x, 0.5);
  assert.equal(top.position_y, 0);
  assert.equal(bottom.position_y, 1);
  const panorama = panCover(layout, 1000, 1000, 2400, 400, 400, 100);
  assert.equal(panorama.position_x, 0);
  assert.equal(panorama.position_y, 0.5);
  assert(Math.abs(coverFrame(top, 600, 1200, 400, 100).y) < 0.00001);
  const zoomed = { position_x: 0.2, position_y: 0.8, zoom: 2 };
  const desktop = coverFrame(zoomed, 600, 1200, 800, 200);
  const mobile = coverFrame(zoomed, 600, 1200, 320, 80);
  for (const key of ["width", "height", "x", "y"]) {
    assert(Math.abs(mobile[key] / desktop[key] - 0.4) < 0.00001);
  }
  for (const delta of [-100000, 100000]) {
    const panned = panCover(zoomed, delta, delta, 1600, 400, 400, 100);
    const frame = coverFrame(panned, 1600, 400, 400, 100);
    assert(frame.x <= 0 && frame.y <= 0);
    assert(frame.x + frame.width >= 400 && frame.y + frame.height >= 100);
  }
});

test("cover documents reject external URLs, non-JPEG data, malformed base64 and oversized photos", () => {
  const oversized = Buffer.alloc(maxCoverBytes + 1);
  oversized.set([0xFF, 0xD8, 0xFF]);
  for (const cover of [
    { content_type: "image/jpeg", image_base64: "https://example.com/photo.jpg" },
    { content_type: "image/svg+xml", image_base64: "/9j/AA==" },
    { content_type: "image/jpeg", image_base64: "/9j/<script>" },
    { content_type: "image/jpeg", image_base64: "/9j/A" },
    { content_type: "image/jpeg", image_base64: oversized.toString("base64") },
  ]) {
    assert.throws(() => coverImageSource(cover));
  }
  assert.equal(coverImageSource({ content_type: "image/jpeg", image_base64: "/9j/AA==" }), "data:image/jpeg;base64,/9j/AA==");
  const atLimit = oversized.subarray(0, maxCoverBytes).toString("base64");
  assert.equal(coverImageSource({ content_type: "image/jpeg", image_base64: atLimit }), `data:image/jpeg;base64,${atLimit}`);
});

test("upload validation rejects non-photos, empty files and oversized originals before decoding", async () => {
  for (const file of [
    null,
    { type: "image/jpeg", size: 0 },
    { type: "text/plain", size: 10 },
    { type: "image/jpeg", size: 15 * 1024 * 1024 + 1 },
  ]) {
    await assert.rejects(prepareCoverPhoto(file), /Choose a photo/);
  }
});

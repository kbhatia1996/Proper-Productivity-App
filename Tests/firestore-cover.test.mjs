import test from "node:test";
import assert from "node:assert/strict";

const host = process.env.FIRESTORE_EMULATOR_HOST;
const project = "demo-nest-cover";
const database = `projects/${project}/databases/(default)`;
const nestId = `cover-test-${Date.now()}`;
const coverPath = `nests/${nestId}/private/cover`;
const encode = (value) => Buffer.from(JSON.stringify(value)).toString("base64url");
function token(uid) {
  const now = Math.floor(Date.now() / 1000);
  return `${encode({ alg: "none", typ: "JWT" })}.${encode({
    sub: uid, user_id: uid, aud: project, iss: `https://securetoken.google.com/${project}`,
    iat: now, exp: now + 3600, firebase: { sign_in_provider: "custom", identities: {} },
  })}.`;
}

test("nest covers are member-only, size-limited, and editable/removable by either member", {
  skip: !host && "Set FIRESTORE_EMULATOR_HOST to run against an isolated Firestore emulator.",
}, async () => {
  // Never send the synthetic tokens or test documents to a live Firebase project.
  assert.match(host, /^(127\.0\.0\.1|localhost):\d+$/);
  const base = `http://${host}/v1/${database}/documents`;
  async function request(path, uid, method = "GET", body) {
    return fetch(`${base}${path}`, {
      method,
      headers: { ...(uid && { Authorization: `Bearer ${uid === "owner" ? "owner" : token(uid)}` }), "Content-Type": "application/json" },
      ...(body && { body: JSON.stringify(body) }),
    });
  }
  async function save(uid, fields = {}, withTimestamp = true) {
    return request(":commit", uid, "POST", { writes: [{
      update: { name: `${database}/documents/${coverPath}`, fields: {
        image_base64: { stringValue: "/9j/AA==" },
        content_type: { stringValue: "image/jpeg" },
        updated_by: { stringValue: uid },
        ...fields,
      } },
      ...(withTimestamp && { updateTransforms: [{ fieldPath: "updated_at", setToServerValue: "REQUEST_TIME" }] }),
    }] });
  }
  async function expectStatus(response, expected) {
    assert.equal(response.status, expected, await response.text());
  }
  await expectStatus(await request(`/nests/${nestId}`, "owner", "PATCH", { fields: {
    pigeons: { arrayValue: { values: [{ stringValue: "member-a" }, { stringValue: "member-b" }] } },
  } }), 200);
  try {
    await expectStatus(await request(`/${coverPath}`, null), 403);
    await expectStatus(await request(`/${coverPath}`, "outsider"), 403);
    await expectStatus(await save("outsider"), 403);
    await expectStatus(await save("member-a"), 200);
    await expectStatus(await request(`/${coverPath}`, "member-b"), 200);
    await expectStatus(await request(`/${coverPath}`, "outsider"), 403);
    await expectStatus(await request(`/${coverPath}`, "outsider", "DELETE"), 403);
    await expectStatus(await request(`/nests/${nestId}/private`, "member-a"), 403);
    await expectStatus(await save("member-b", { image_base64: { stringValue: "/9j/AQ==" } }), 200);
    await expectStatus(await save("member-a", { image_base64: { stringValue: "/9j/" + "A".repeat(245756) } }), 200);
    const layout = (x, y, zoom) => ({ mapValue: { fields: {
      position_x: { doubleValue: x }, position_y: { doubleValue: y }, zoom: { doubleValue: zoom },
    } } });
    await expectStatus(await save("member-b", { layout: layout(0.1, 0.9, 2.5) }), 200);
    const persisted = await (await request(`/${coverPath}`, "member-a")).json();
    assert.equal(persisted.fields.layout.mapValue.fields.zoom.doubleValue, 2.5);
    for (const invalid of [layout(-0.1, 0.5, 1), layout(0.5, 1.1, 1), layout(0.5, 0.5, 0.9), layout(0.5, 0.5, 4.1),
      { stringValue: "invalid" }, { mapValue: { fields: { zoom: { integerValue: "2" } } } }]) {
      await expectStatus(await save("member-a", { layout: invalid }), 403);
    }
    await expectStatus(await save("member-a", { image_base64: { stringValue: "/9j/" + "A".repeat(245760) } }), 403);
    await expectStatus(await save("member-a", { content_type: { stringValue: "image/svg+xml" } }), 403);
    await expectStatus(await save("member-a", { updated_by: { stringValue: "member-b" } }), 403);
    await expectStatus(await save("member-a", { image_base64: { stringValue: "https://example.com/photo" } }), 403);
    await expectStatus(await save("member-a", { extra: { stringValue: "unexpected" } }), 403);
    await expectStatus(await save("member-a", { updated_at: { timestampValue: "2020-01-01T00:00:00Z" } }, false), 403);
    await expectStatus(await request(`/${coverPath}`, "member-b", "DELETE"), 200);
    await expectStatus(await request(`/${coverPath}`, "member-a"), 404);
  } finally {
    await request(`/${coverPath}`, "owner", "DELETE");
    await request(`/nests/${nestId}`, "owner", "DELETE");
  }
});

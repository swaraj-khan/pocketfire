import assert from "node:assert/strict";
import { DatabaseSync } from "node:sqlite";
import { beforeEach, test } from "node:test";
import { OPEN_FORM, PANEL, QUESTIONS, SUBMIT_FORM, isEmail } from "../src/discord.js";
import { handle } from "../src/handler.js";
import { LedgerStore } from "../src/ledger.js";

const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
const hex = (buffer) => Buffer.from(buffer).toString("hex");
const env = {
  DISCORD_PUBLIC_KEY: hex(await crypto.subtle.exportKey("raw", keys.publicKey)),
  DISCORD_BOT_TOKEN: "test-token",
  OWNER_ID: "1",
  MAX_TESTERS: "2",
};

function newStore() {
  const db = new DatabaseSync(":memory:");
  return new LedgerStore({
    exec(query, ...values) {
      const rows = db.prepare(query).all(...values);
      return { toArray: () => rows };
    },
  });
}

let store, calls, failDM;
beforeEach(() => {
  store = newStore();
  calls = [];
  failDM = false;
  globalThis.fetch = async (url, { method, headers, body }) => {
    const path = url.replace("https://discord.com/api/v10", "");
    calls.push({ path, method, headers, body: body && JSON.parse(body) });
    if (path === "/channels/dm/messages" && failDM) return Response.json({ code: 50007 }, { status: 403 });
    return Response.json({ id: "dm" });
  };
});

async function send(interaction, { tamper = false } = {}) {
  const body = JSON.stringify(interaction);
  const timestamp = "1700000000";
  const signature = await crypto.subtle.sign("Ed25519", keys.privateKey, new TextEncoder().encode(timestamp + body));
  const pending = [];
  const response = await handle(
    new Request("https://bot.test/", {
      method: "POST",
      headers: { "X-Signature-Ed25519": hex(signature), "X-Signature-Timestamp": timestamp },
      body: tamper ? body + " " : body,
    }),
    env,
    { waitUntil: (promise) => pending.push(promise) },
    store,
  );
  await Promise.all(pending);
  return response;
}

const submission = (id, answers = {}) => ({
  type: 5,
  application_id: "app",
  token: "reply-token",
  member: { user: { id, username: `user${id}` } },
  data: {
    custom_id: SUBMIT_FORM,
    components: Object.entries({
      email: "sam@example.com", device: "iPhone 16, iOS 27", use: "Notes", feedback: "Yes", ...answers,
    }).map(([custom_id, value]) => ({ type: 18, component: { type: 4, custom_id, value } })),
  },
});
const dms = () => calls.filter((c) => c.path === "/channels/dm/messages");
const lastReply = () => calls.at(-1).body.content;

test("answers Discord's ping", async () => {
  assert.deepEqual(await (await send({ type: 1 })).json(), { type: 1 });
});

test("refuses altered or unsigned requests", async () => {
  assert.equal((await send({ type: 1 }, { tamper: true })).status, 401);
  const unsigned = new Request("https://bot.test/", { method: "POST", body: '{"type":1}' });
  assert.equal((await handle(unsigned, env, {}, store)).status, 401);
});

test("the button opens a form within Discord's limits", async () => {
  assert.equal(PANEL.components[0].components[0].custom_id, OPEN_FORM);
  const { type, data } = await (await send({ type: 3, data: { custom_id: OPEN_FORM } })).json();
  assert.equal(type, 9);
  assert.equal(data.components.length, 4);
  assert.ok(data.title.length <= 45);
  for (const q of QUESTIONS) {
    assert.ok(q.label.length <= 45, q.label);
    assert.ok((q.description ?? "").length <= 100);
    assert.ok(q.placeholder.length <= 100);
    assert.ok(q.max <= 1000, "must fit in an embed field");
  }
});

test("sends the answers to the owner only and confirms privately", async () => {
  const response = await (await send(submission("10"))).json();
  assert.deepEqual(response, { type: 5, data: { flags: 64 } });
  assert.deepEqual(calls[0].body, { recipient_id: "1" });
  assert.equal(calls[0].headers.Authorization, "Bot test-token");
  assert.match(JSON.stringify(dms()[0].body), /sam@example\.com.*iPhone 16.*Notes.*Yes.*<@10>/);
  assert.equal(calls.at(-1).path, "/webhooks/app/reply-token/messages/@original");
  assert.equal(calls.at(-1).headers.Authorization, undefined);
  assert.match(lastReply(), /on the list/);
});

test("rejects a bad email without using a place", async () => {
  const { data } = await (await send(submission("10", { email: "sam at example" }))).json();
  assert.equal(data.flags, 64);
  assert.equal(calls.length, 0);
  assert.equal(store.count(), 0);
  for (const bad of ["a@b", "a b@c.com", "a`@c.com", "a@c..com", "@c.com"]) assert.ok(!isEmail(bad), bad);
  for (const good of ["a.b+tag@mail.example.co.uk", "x_y@privaterelay.appleid.com"]) assert.ok(isEmail(good), good);
});

test("what people type can't break out of its box", async () => {
  await send(submission("10", { use: "``` @everyone [click](https://bad.test)" }));
  const { body } = dms()[0];
  assert.deepEqual(body.allowed_mentions, { parse: [] });
  assert.equal(body.embeds[0].fields[2].value.match(/```/g).length, 2);
});

test("corrections use no extra place, up to three sends", async () => {
  for (let i = 0; i < 4; i++) await send(submission("10"));
  assert.equal(dms().length, 3);
  assert.equal(store.count(), 1);
  assert.match(dms()[1].body.embeds[0].title, /Updated/);
  assert.match(lastReply(), /already/);
});

test("stops at the limit, but still lets existing people correct theirs", async () => {
  await send(submission("10"));
  await send(submission("11"));
  await send(submission("12"));
  assert.match(lastReply(), /full/);
  assert.equal(dms().length, 2);
  await send(submission("10"));
  assert.match(lastReply(), /updated/);
});

test("gives the place back and says so if the message can't be delivered", async (t) => {
  t.mock.method(console, "error", () => {});
  failDM = true;
  await send(submission("10"));
  assert.match(lastReply(), /wasn't sent/);
  assert.equal(store.count(), 0);
});

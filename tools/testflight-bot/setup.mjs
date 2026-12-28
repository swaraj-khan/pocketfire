// One-time setup: deploys the bot, connects it to Discord and posts the request button.
// Safe to run again: it updates the existing message instead of posting a second one.
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline/promises";
import { Writable } from "node:stream";
import { PANEL, api, sendDM } from "./src/discord.js";

const CHANNEL = "testflight-access";
// View Channels, Send Messages, Embed Links, Read Message History
const PERMISSIONS = 1024 + 2048 + 16384 + 65536;

async function ask(question, { hidden = false } = {}) {
  // readline clears the current line, so it has to print the last line of a visible question itself.
  if (hidden) process.stdout.write(question);
  const output = hidden ? new Writable({ write: (_chunk, _encoding, done) => done() }) : process.stdout;
  const prompt = createInterface({ input: process.stdin, output, terminal: true });
  prompt.on("SIGINT", () => process.exit(130));
  const answer = await prompt.question(hidden ? "" : question);
  prompt.close();
  if (hidden) process.stdout.write("\n");
  return answer.trim();
}

function wrangler(args, { input, env } = {}) {
  const result = spawnSync("npx", ["wrangler", ...args], {
    input,
    stdio: [input === undefined ? "inherit" : "pipe", "inherit", "inherit"],
    env: { ...process.env, ...env },
  });
  if (result.status !== 0) throw new Error(`"wrangler ${args.join(" ")}" failed.`);
}

function deploy() {
  const folder = mkdtempSync(join(tmpdir(), "testflight-bot-"));
  try {
    const log = join(folder, "deploy.ndjson");
    wrangler(["deploy"], { env: { WRANGLER_OUTPUT_FILE_PATH: log } });
    const entries = readFileSync(log, "utf8").trim().split("\n").map((line) => JSON.parse(line));
    const url = entries.find((entry) => entry.type === "deploy")?.targets?.find((t) => t.includes("workers.dev"));
    if (!url) throw new Error("Deployed, but couldn't find the workers.dev address.");
    return url;
  } finally {
    rmSync(folder, { recursive: true });
  }
}

async function retry(action, message) {
  for (;;) {
    try {
      return await action();
    } catch (error) {
      if (error.status !== 403 && error.status !== 404) throw error;
      await ask(`\n${message}\nThen press Return to try again. `);
    }
  }
}

async function findChannel(token) {
  for (;;) {
    for (const guild of await api("/users/@me/guilds", { token })) {
      const channel = (await api(`/guilds/${guild.id}/channels`, { token })).find((c) => c.name === CHANNEL);
      if (channel) return channel;
    }
    await ask(`\nThe bot can't find #${CHANNEL} yet. Add the bot to your server, then press Return. `);
  }
}

async function main() {
  const token = await ask("Paste your Discord bot token (it stays hidden), then press Return: ", { hidden: true });
  const app = await api("/applications/@me", { token }).catch((error) => {
    throw error.status === 401 ? new Error("Discord didn't accept that token. Reset it and try again.") : error;
  });
  if (app.team) throw new Error("This app belongs to a Discord team. Create it under your own account so the bot knows who to message.");
  console.log(`\nConnected to "${app.name}". Requests will be sent to ${app.owner.username}.\n`);

  const url = deploy();
  wrangler(["secret", "bulk"], {
    input: JSON.stringify({ DISCORD_BOT_TOKEN: token, DISCORD_PUBLIC_KEY: app.verify_key, OWNER_ID: app.owner.id }),
  });

  // Discord tests the address before it accepts it, and a new one can take a little while to come up.
  for (let attempt = 1; ; attempt++) {
    try {
      await api("/applications/@me", { method: "PATCH", token, body: { interactions_endpoint_url: url } });
      break;
    } catch (error) {
      if (error.status !== 400) throw error;
      if (attempt === 20) {
        throw new Error(`Discord still won't accept ${url}:\n${JSON.stringify(error.details, null, 2)}\nWait a few minutes, then run setup again.`);
      }
      console.log("Waiting for Discord to reach the new address… (this can take 5 minutes)");
      await new Promise((done) => setTimeout(done, 15_000));
    }
  }

  console.log(`\nAdd the bot to your server:\nhttps://discord.com/oauth2/authorize?client_id=${app.id}&scope=bot&permissions=${PERMISSIONS}`);
  await ask("\nPress Return once it's added. ");
  const channel = await findChannel(token);

  await retry(
    () => sendDM(app.owner.id, { content: "TestFlight requests will arrive here. 🔥" }, token),
    "The bot couldn't message you. In Discord, open your server's menu ▸ Privacy Settings and allow direct messages.",
  );

  await retry(
    async () => {
      const messages = await api(`/channels/${channel.id}/messages?limit=100`, { token });
      const panel = messages.find((m) => m.author.id === app.id && m.components.length > 0);
      if (panel) await api(`/channels/${channel.id}/messages/${panel.id}`, { method: "PATCH", token, body: PANEL });
      else await api(`/channels/${channel.id}/messages`, { method: "POST", token, body: PANEL });
    },
    `The bot can't post in #${CHANNEL}. Open Edit Channel ▸ Permissions, add the bot's role, and allow\n` +
      "View Channel, Send Messages, Embed Links and Read Message History.",
  );
  console.log(`\nDone. The request button is live in #${CHANNEL}. Press it yourself to test it.`);
}

main().catch((error) => {
  console.error(`\n${error.message}`);
  process.exit(1);
});

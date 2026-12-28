// Talking to Discord: signature checks, API calls, and the messages the bot shows.

export const OPEN_FORM = "testflight:open";
export const SUBMIT_FORM = "testflight:submit";

const EPHEMERAL = 64;
const ORANGE = 0xff6b2c;

/** The questions. A Discord form allows at most five. */
export const QUESTIONS = [
  {
    id: "email",
    label: "Email for your TestFlight invite",
    description: "Apple sends the invite here. Only the developer sees it.",
    placeholder: "you@example.com",
    max: 254,
  },
  {
    id: "device",
    label: "Your iPhone model and iOS version",
    description: "Pocketfire needs iOS 18 or later.",
    placeholder: "iPhone 16 Pro, iOS 27.2",
    max: 100,
  },
  {
    id: "use",
    label: "What would you use on-device AI for?",
    placeholder: "Drafting notes on flights, translating signs…",
    max: 500,
    long: true,
  },
  {
    id: "feedback",
    label: "Will you share bugs in #beta-feedback?",
    placeholder: "Yes / Maybe / Just want to try it",
    max: 200,
  },
];

export const PANEL = {
  embeds: [
    {
      title: "🔥 Test Pocketfire before everyone else",
      description:
        "Pocketfire is a private AI chat app that runs fully on your iPhone.\n\n" +
        "**How to join**\n" +
        "1. Press the button and answer 4 quick questions.\n" +
        "2. Your answers go privately to the developer.\n" +
        "3. Watch your email for a TestFlight invite.\n\n" +
        "You need an iPhone on iOS 18 or later. Your email is only used for the invite. Please don't post it in a channel.",
      color: ORANGE,
    },
  ],
  components: [
    {
      type: 1,
      components: [{ type: 2, style: 1, label: "Request access", emoji: { name: "🚀" }, custom_id: OPEN_FORM }],
    },
  ],
};

export function formResponse() {
  return {
    type: 9,
    data: {
      custom_id: SUBMIT_FORM,
      title: "Request TestFlight access",
      components: QUESTIONS.map((q) => ({
        type: 18,
        label: q.label,
        description: q.description,
        component: {
          type: 4,
          custom_id: q.id,
          style: q.long ? 2 : 1,
          placeholder: q.placeholder,
          min_length: 2,
          max_length: q.max,
          required: true,
        },
      })),
    },
  };
}

export function readAnswers(interaction) {
  const answers = {};
  for (const { component } of interaction.data.components) {
    answers[component.custom_id] = component.value.trim();
  }
  return answers;
}

/** Catches typos, not every invalid address. Also keeps out characters that would break the message. */
export function isEmail(text) {
  return text.length <= 254 && /^[A-Za-z0-9.!#$%&'*+/=?^_{|}~-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$/.test(text);
}

export const privateReply = (content) => ({ type: 4, data: { content, flags: EPHEMERAL } });
export const privateLoading = () => ({ type: 5, data: { flags: EPHEMERAL } });

/** Shows what someone typed literally, so it can't add links, mentions or formatting. */
const literal = (text) => "```\n" + text.replaceAll("`", "ˋ") + "\n```";

export function requestMessage({ user, answers, claim, max }) {
  return {
    allowed_mentions: { parse: [] },
    embeds: [
      {
        title: claim.status === "updated" ? "✏️ Updated TestFlight request" : "🚀 New TestFlight request",
        color: ORANGE,
        fields: [
          { name: "Email", value: literal(answers.email) },
          { name: "iPhone and iOS", value: literal(answers.device) },
          { name: "Would use it for", value: literal(answers.use) },
          { name: "Will share bugs", value: literal(answers.feedback) },
          { name: "Discord", value: `<@${user.id}> (${literalInline(user.username)})` },
        ],
        footer: { text: `${claim.count} of ${max} places requested` },
      },
    ],
  };
}

const literalInline = (text) => "`" + text.replaceAll("`", "ˋ") + "`";

const fromHex = (hex) => Uint8Array.from(hex.match(/../g) ?? [], (byte) => parseInt(byte, 16));

/** Discord signs every request. Anything unsigned or altered must be refused. */
export async function isFromDiscord(request, body, publicKey) {
  const signature = request.headers.get("X-Signature-Ed25519") ?? "";
  const timestamp = request.headers.get("X-Signature-Timestamp") ?? "";
  if (!/^[0-9a-f]{128}$/i.test(signature) || !timestamp) return false;
  const key = await crypto.subtle.importKey("raw", fromHex(publicKey), { name: "Ed25519" }, false, ["verify"]);
  return crypto.subtle.verify("Ed25519", key, fromHex(signature), new TextEncoder().encode(timestamp + body));
}

export async function api(path, { method = "GET", token, body } = {}) {
  const response = await fetch(`https://discord.com/api/v10${path}`, {
    method,
    headers: {
      "User-Agent": "DiscordBot (https://discord.com, 1.0)",
      ...(token && { Authorization: `Bot ${token}` }),
      ...(body && { "Content-Type": "application/json" }),
    },
    body: body && JSON.stringify(body),
  });
  if (!response.ok) {
    // The message has Discord's error code only: `details` can quote what someone typed, so don't log it.
    const { code, errors: details } = await response.json().catch(() => ({}));
    throw Object.assign(new Error(`Discord ${method} failed: HTTP ${response.status}, code ${code}`), {
      status: response.status,
      code,
      details,
    });
  }
  return response.status === 204 ? null : response.json();
}

export async function sendDM(userId, message, token) {
  const channel = await api("/users/@me/channels", { method: "POST", token, body: { recipient_id: userId } });
  await api(`/channels/${channel.id}/messages`, { method: "POST", token, body: message });
}

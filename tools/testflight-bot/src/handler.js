// Decides what each button press or submitted form does.
import {
  OPEN_FORM, SUBMIT_FORM, api, formResponse, isEmail, isFromDiscord,
  privateLoading, privateReply, readAnswers, requestMessage, sendDM,
} from "./discord.js";

const DONE = {
  new: "You're on the list! 🔥 Watch your email for a TestFlight invite. Typo in your email? Just send the form again.",
  updated: "Got it, I've sent your updated details. Watch your email for a TestFlight invite.",
  limit: "You've already sent this a few times, so your request is in. If something is still wrong, message a moderator.",
  full: "The beta is full right now. Keep an eye on #announcements in case more places open up.",
};

/** `ledger` has async `claim(userId, max)` and `release(userId)`. */
export async function handle(request, env, ctx, ledger) {
  if (request.method !== "POST") return new Response("Not found", { status: 404 });
  const body = await request.text();
  if (!(await isFromDiscord(request, body, env.DISCORD_PUBLIC_KEY))) {
    return new Response("Bad signature", { status: 401 });
  }

  const interaction = JSON.parse(body);
  if (interaction.type === 1) return Response.json({ type: 1 });

  const action = interaction.data?.custom_id;
  if (interaction.type === 3 && action === OPEN_FORM) return Response.json(formResponse());
  if (interaction.type === 5 && action === SUBMIT_FORM) {
    const answers = readAnswers(interaction);
    if (!isEmail(answers.email)) {
      return Response.json(privateReply("That email doesn't look right. Press the button and try again."));
    }
    // Discord wants an answer within 3 seconds, so the sending happens after this reply.
    ctx.waitUntil(submit(interaction, answers, env, ledger));
    return Response.json(privateLoading());
  }
  return Response.json(privateReply("I don't know that button."));
}

async function submit(interaction, answers, env, ledger) {
  const user = interaction.member?.user ?? interaction.user;
  const max = Number(env.MAX_TESTERS);
  let reply;
  try {
    const claim = await ledger.claim(user.id, max);
    if (claim.status === "new" || claim.status === "updated") {
      try {
        await sendDM(env.OWNER_ID, requestMessage({ user, answers, claim, max }), env.DISCORD_BOT_TOKEN);
      } catch (error) {
        await ledger.release(user.id);
        throw error;
      }
    }
    reply = DONE[claim.status];
  } catch (error) {
    console.error(error.message);
    reply = "Something went wrong and your request wasn't sent. Please try again in a few minutes.";
  }
  await api(`/webhooks/${interaction.application_id}/${interaction.token}/messages/@original`, {
    method: "PATCH",
    body: { content: reply },
  });
}

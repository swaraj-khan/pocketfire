# TestFlight request bot

Puts a **Request access** button in the Discord channel #testflight-access. People answer four questions in a private
form, and the bot sends their answers to the owner of the Discord app as a direct message.

It runs on Cloudflare Workers, so no computer has to stay on.

## Set up

You need Node.js 24 or later, a free [Cloudflare account](https://dash.cloudflare.com/sign-up) and a Discord app:

1. In the [Discord Developer Portal](https://discord.com/developers/applications), click **New Application** and name it.
   Its name and picture are what people see in the channel.
2. Open **Bot**, click **Reset Token** and copy the token. Treat it like a password.
3. Run:

   ```sh
   npm install
   npx wrangler login
   npm run setup
   ```

Setup asks for the token, deploys the bot, gives you a link to add it to your server, and posts the button.
Run `npm run setup` again after changing the text in `src/discord.js`; it updates the message already in the channel.

## Good to know

- **Limit:** it stops at `MAX_TESTERS` people (in `wrangler.jsonc`), then says the beta is full. Run `npm run deploy` after
  changing it. It counts requests, not accepted invites.
- **Corrections:** someone can send the form up to three times. That uses only one place.
- **Privacy:** the bot stores Discord user IDs, to count people. Emails and answers exist only in the direct messages.
- **Problems:** `npx wrangler tail` shows errors as they happen.

`npm test` runs the tests.

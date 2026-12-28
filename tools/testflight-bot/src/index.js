// Pocketfire's TestFlight request bot: a Cloudflare Worker that Discord calls when someone uses it.
import { DurableObject } from "cloudflare:workers";
import { handle } from "./handler.js";
import { LedgerStore } from "./ledger.js";

export class Ledger extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.store = new LedgerStore(ctx.storage.sql);
  }
  claim(userId, max) {
    return this.store.claim(userId, max);
  }
  release(userId) {
    this.store.release(userId);
  }
}

export default {
  fetch: (request, env, ctx) => handle(request, env, ctx, env.LEDGER.get(env.LEDGER.idFromName("main"))),
};

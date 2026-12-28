// Who has asked for access. Holds Discord user IDs and counts only, never emails or answers.

export const MAX_SUBMISSIONS = 3;

/** `sql` is a Durable Object's `ctx.storage.sql`. */
export class LedgerStore {
  constructor(sql) {
    this.sql = sql;
    sql.exec("CREATE TABLE IF NOT EXISTS requests (user_id TEXT PRIMARY KEY, submissions INTEGER NOT NULL)");
  }

  count() {
    return this.sql.exec("SELECT COUNT(*) AS n FROM requests").toArray()[0].n;
  }

  /** Takes a place for this person. Sending the form again corrects their request and uses no extra place. */
  claim(userId, max) {
    const row = this.sql.exec("SELECT submissions FROM requests WHERE user_id = ?", userId).toArray()[0];
    if (row) {
      if (row.submissions >= MAX_SUBMISSIONS) return { status: "limit" };
      this.sql.exec("UPDATE requests SET submissions = submissions + 1 WHERE user_id = ?", userId);
      return { status: "updated", count: this.count() };
    }
    if (this.count() >= max) return { status: "full" };
    this.sql.exec("INSERT INTO requests (user_id, submissions) VALUES (?, 1)", userId);
    return { status: "new", count: this.count() };
  }

  /** Undoes one claim, for when the request couldn't be delivered. */
  release(userId) {
    this.sql.exec("UPDATE requests SET submissions = submissions - 1 WHERE user_id = ?", userId);
    this.sql.exec("DELETE FROM requests WHERE user_id = ? AND submissions <= 0", userId);
  }
}

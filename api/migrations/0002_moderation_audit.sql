-- Moderation audit trail and data-integrity safeguards

-- Who approved, rejected or removed which listing, and when.
-- listings.reviewed_by only holds the latest admin; this table keeps every action.
-- No ON DELETE CASCADE: audit rows must survive.
CREATE TABLE moderation_log (
  id          TEXT PRIMARY KEY,
  listing_id  TEXT NOT NULL REFERENCES listings(id),
  admin_id    TEXT NOT NULL REFERENCES admin_users(id),
  action      TEXT NOT NULL CHECK (action IN ('approve', 'reject', 'remove')),
  reason      TEXT,                                   -- e.g. 'seller_blocked' for bulk removals
  created_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX idx_modlog_listing ON moderation_log (listing_id, created_at);
CREATE INDEX idx_modlog_admin   ON moderation_log (admin_id, created_at);

-- Listings are never hard-deleted. Removal means status = 'removed'.
CREATE TRIGGER listings_no_delete
BEFORE DELETE ON listings
BEGIN
  SELECT RAISE(ABORT, 'listings are never deleted; set status to removed');
END;

-- A blocked seller's listings can never become approved, even if the API has a bug.
CREATE TRIGGER listings_no_approve_blocked
BEFORE UPDATE OF status ON listings
WHEN NEW.status = 'approved'
 AND (SELECT verification_status FROM sellers WHERE id = NEW.seller_id) = 'blocked'
BEGIN
  SELECT RAISE(ABORT, 'seller is blocked');
END;

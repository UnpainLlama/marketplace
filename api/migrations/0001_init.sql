-- Bugesera Market: initial schema (Cloudflare D1 / SQLite)
-- Conventions:
--   * IDs are UUIDs generated in the Worker (crypto.randomUUID()), stored as TEXT
--   * Timestamps are UTC ISO 8601 text, e.g. 2026-12-17T08:30:00.000Z
--   * Prices are whole RWF (integer). Rental prices are per month.
--   * Photos live in R2; D1 stores object keys only

-- ---------------------------------------------------------------
-- admin_users (login handled by Cloudflare Access; this is the allow-list)
-- ---------------------------------------------------------------
CREATE TABLE admin_users (
  id          TEXT PRIMARY KEY,
  email       TEXT NOT NULL UNIQUE,
  role        TEXT NOT NULL DEFAULT 'moderator'
              CHECK (role IN ('admin', 'moderator')),
  is_active   INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  created_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

-- ---------------------------------------------------------------
-- sellers
-- ---------------------------------------------------------------
CREATE TABLE sellers (
  id                  TEXT PRIMARY KEY,
  phone               TEXT NOT NULL UNIQUE,            -- E.164, e.g. +250788123456
  name                TEXT NOT NULL,
  verification_status TEXT NOT NULL DEFAULT 'unverified'
                      CHECK (verification_status IN ('unverified', 'verified', 'blocked')),
  session_token_hash  TEXT,                            -- hash of device session token, never the raw token
  verified_at         TEXT,
  verified_by         TEXT REFERENCES admin_users(id),
  created_at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

-- ---------------------------------------------------------------
-- listings
-- ---------------------------------------------------------------
CREATE TABLE listings (
  id               TEXT PRIMARY KEY,
  seller_id        TEXT NOT NULL REFERENCES sellers(id),
  category         TEXT NOT NULL
                   CHECK (category IN ('land_sale', 'rental', 'motorbike')),
  title            TEXT NOT NULL,
  description      TEXT NOT NULL,
  price_rwf        INTEGER NOT NULL CHECK (price_rwf > 0),
  sector           TEXT NOT NULL,                      -- validated against fixed sector list in the API
  cell             TEXT,
  status           TEXT NOT NULL DEFAULT 'pending'
                   CHECK (status IN ('pending', 'approved', 'rejected', 'expired', 'removed')),
  rejection_reason TEXT,
  reviewed_by      TEXT REFERENCES admin_users(id),
  approved_at      TEXT,
  expires_at       TEXT,                               -- set on approval: approved_at + 30 days
  created_at       TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at       TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

-- Public browse: status + category + sector, newest first
CREATE INDEX idx_listings_browse
  ON listings (status, category, sector, approved_at DESC);

-- Price filter and sort within approved listings
CREATE INDEX idx_listings_price
  ON listings (status, category, price_rwf);

-- Daily expiry job
CREATE INDEX idx_listings_expiry
  ON listings (status, expires_at);

-- Seller's own listings
CREATE INDEX idx_listings_seller
  ON listings (seller_id, status);

-- ---------------------------------------------------------------
-- photos (max 5 per listing, enforced by position 1-5 + unique)
-- ---------------------------------------------------------------
CREATE TABLE photos (
  id          TEXT PRIMARY KEY,
  listing_id  TEXT NOT NULL REFERENCES listings(id) ON DELETE CASCADE,
  r2_key      TEXT NOT NULL UNIQUE,
  position    INTEGER NOT NULL CHECK (position BETWEEN 1 AND 5),
  created_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  UNIQUE (listing_id, position)
);

-- ---------------------------------------------------------------
-- reports (submitted by buyers, no account needed)
-- ---------------------------------------------------------------
CREATE TABLE reports (
  id             TEXT PRIMARY KEY,
  listing_id     TEXT NOT NULL REFERENCES listings(id) ON DELETE CASCADE,
  reason         TEXT NOT NULL
                 CHECK (reason IN ('scam', 'already_sold', 'wrong_info', 'inappropriate', 'other')),
  note           TEXT,
  reporter_hash  TEXT NOT NULL,                        -- hashed device/IP, used only to limit spam
  status         TEXT NOT NULL DEFAULT 'open'
                 CHECK (status IN ('open', 'resolved', 'dismissed')),
  resolved_by    TEXT REFERENCES admin_users(id),
  resolved_at    TEXT,
  created_at     TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX idx_reports_status  ON reports (status, created_at DESC);
CREATE INDEX idx_reports_listing ON reports (listing_id);

-- ---------------------------------------------------------------
-- contact_events (sixth table, optional)
-- Logged when a buyer taps Call or WhatsApp. This is the only way to
-- measure the MVP success test: "listings with at least one inquiry".
-- Also lets the API rate-limit phone number reveals.
-- ---------------------------------------------------------------
CREATE TABLE contact_events (
  id             TEXT PRIMARY KEY,
  listing_id     TEXT NOT NULL REFERENCES listings(id) ON DELETE CASCADE,
  channel        TEXT NOT NULL CHECK (channel IN ('call', 'whatsapp')),
  requester_hash TEXT NOT NULL,
  created_at     TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX idx_contact_listing ON contact_events (listing_id, created_at);
CREATE INDEX idx_contact_time    ON contact_events (created_at);

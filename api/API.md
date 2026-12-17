# Bugesera Market API, v1 (MVP)

Cloudflare Worker. JSON in and out. All timestamps UTC ISO 8601. Prices are whole RWF.

## Conventions

- **Base paths:** `/v1/...` (app) and `/admin/v1/...` (admin panel)
- **Seller auth:** `Authorization: Bearer <session_token>`, issued once at registration, stored as a hash
- **Admin auth:** the admin panel sits behind Cloudflare Access. The Worker verifies the Access JWT and checks the email against `admin_users` (`is_active = 1`)
- **Device header:** the app sends `X-Device-Id` (random UUID created at install). `requester_hash = HASH(ip + device_id + server_salt)` is used for rate limits and de-duplication
- **Pagination:** cursor based, `?limit=20&cursor=...`, response includes `next_cursor` (null at the end)
- **Errors:** `{ "error": { "code": "...", "message": "..." } }` with the usual HTTP status codes

## Public endpoints (no account)

| Method | Path | Purpose |
|---|---|---|
| GET | `/v1/meta` | Categories, sectors, limits (so the app has no hard-coded lists) |
| GET | `/v1/listings` | Browse and search approved, unexpired listings |
| GET | `/v1/listings/:id` | Listing detail with photos |
| POST | `/v1/listings/:id/contact` | Reveal seller phone for Call or WhatsApp |
| POST | `/v1/listings/:id/report` | Report a listing |

**GET /v1/listings** filters: `category`, `sector`, `cell`, `min_price`, `max_price`, `q` (title search), `sort` (`newest` default, `price_asc`, `price_desc`).
Only `status = 'approved' AND expires_at > now`. Response items: id, category, title, price_rwf, sector, cell, first photo URL, seller verified flag. **No phone number, ever.**

**GET /v1/listings/:id** adds description, all photo URLs in position order, seller first name and verified flag. Still no phone.

**POST /v1/listings/:id/contact** body `{ "channel": "call" | "whatsapp" }`
- Returns `{ "phone": "+2507..." }` and writes a `contact_events` row
- Rate limits: 10 reveals per hour and 40 per day per `requester_hash`. A repeat reveal of the same listing by the same requester within 24h returns the phone but is logged only once
- Returns 429 when exceeded. Returns 404 if the listing is not approved

**POST /v1/listings/:id/report** body `{ "reason": "scam|already_sold|wrong_info|inappropriate|other", "note"?: "..." }`
- One report per requester per listing. Max 10 reports per hour per requester

## Seller endpoints (bearer token)

| Method | Path | Purpose |
|---|---|---|
| POST | `/v1/sellers` | Register (no token needed) |
| GET | `/v1/me` | Seller profile and verification status |
| GET | `/v1/me/listings` | Seller's own listings, any status, with rejection reasons |
| POST | `/v1/listings` | Create a listing (goes to `pending`) |
| PATCH | `/v1/listings/:id` | Edit own listing |
| DELETE | `/v1/listings/:id` | Withdraw own listing (sets `removed`) |
| POST | `/v1/listings/:id/renew` | Renew an expired listing |
| POST | `/v1/listings/:id/photos/upload-url` | Get a short-lived R2 upload URL |
| POST | `/v1/listings/:id/photos` | Confirm an uploaded photo |
| DELETE | `/v1/listings/:id/photos/:photoId` | Remove a photo |

**POST /v1/sellers** body `{ "name", "phone" }`
- Phone must be a valid Rwandan number, stored as E.164
- Returns `{ "seller", "session_token" }`. The token is shown once
- If the phone already exists: 409. No automatic takeover. A reinstall is handled by an admin reissuing the token
- Max 5 registrations per day per IP

**POST /v1/listings** body: category, title, description, price_rwf, sector, cell?
- Sector must be in the fixed list. Price must be > 0. Title and description length limits enforced
- Blocked sellers get 403
- Unverified sellers may hold at most 3 pending or approved listings until verified

**PATCH /v1/listings/:id**
- Only the owner. Blocked sellers get 403
- Any change to an `approved` or `expired` listing sets it back to `pending` (no editing an approved listing into something that skipped review)
- `rejected` listings may be edited and resubmitted (back to `pending`)
- `removed` listings cannot be edited

**POST /v1/listings/:id/renew** (locked renewal rule)

| Condition | Result |
|---|---|
| Listing is `expired`, seller `verified`, nothing edited | `approved`, `expires_at = now + 30 days` |
| Listing was edited while expired | Already `pending` via PATCH, so renew is refused (409) |
| Listing is `rejected` or `removed` | 409, cannot renew directly |
| Seller is `blocked` | 403 |
| Seller is `unverified` | 403, "awaiting verification" |
| Listing is not expired | 409 |

**Photos (two steps, keeps large files out of the Worker)**
1. `POST .../photos/upload-url` body `{ "position": 1-5, "content_type": "image/jpeg" }` returns `{ "upload_url", "r2_key", "expires_in" }`. Rejects if position is taken or the listing already has 5. Key format: `listings/<listing_id>/<uuid>.jpg`
2. App compresses on the phone, then uploads straight to R2
3. `POST .../photos` body `{ "r2_key", "position" }`. The Worker checks the object exists and is under the size cap (suggest 400 KB), then inserts the `photos` row
- Photo changes on an approved listing follow the same rule as edits: back to `pending`

## Admin endpoints (Cloudflare Access)

| Method | Path | Purpose |
|---|---|---|
| GET | `/admin/v1/listings?status=pending` | Moderation queue (oldest first) |
| GET | `/admin/v1/listings/:id` | Full detail including seller phone |
| POST | `/admin/v1/listings/:id/approve` | Sets `approved`, `approved_at`, `expires_at = +30d`, `reviewed_by`. Returns 409 if the seller is blocked. Writes `moderation_log` |
| POST | `/admin/v1/listings/:id/reject` | Body `{ "reason" }` (required). Writes `moderation_log` |
| POST | `/admin/v1/listings/:id/remove` | Sets `removed` (row is kept). Writes `moderation_log` |
| GET | `/admin/v1/sellers?status=unverified` | Seller list |
| GET | `/admin/v1/sellers/:id` | Seller with their listings and report history |
| POST | `/admin/v1/sellers/:id/verify` | Sets `verified`, `verified_at`, `verified_by` |
| POST | `/admin/v1/sellers/:id/block` | Blocks seller, sets their approved listings to `removed` (one `moderation_log` row each, reason `seller_blocked`). Pending listings stay pending but cannot be approved while the seller is blocked |
| POST | `/admin/v1/sellers/:id/unblock` | Back to `unverified` |
| POST | `/admin/v1/sellers/:id/reissue-token` | New session token for reinstalls |
| GET | `/admin/v1/reports?status=open` | Report queue |
| POST | `/admin/v1/reports/:id/resolve` | Body `{ "outcome": "resolved" \| "dismissed" }` |
| GET | `/admin/v1/stats` | MVP success metrics |

**GET /admin/v1/stats** returns: pending listings, approved listings, open reports, contacts this week, and **approved listings with at least one contact**. These are the two success-test numbers.

Admin user management is not an endpoint in v1. Admins are added by SQL through `wrangler d1 execute`.

## Scheduled job (Cron Trigger, daily)

```
UPDATE listings
SET status = 'expired', updated_at = now
WHERE status = 'approved' AND expires_at < now;
```

## Public query guardrails

- Every public listing query includes `status = 'approved' AND expires_at > now`, even if the cron job is late
- The seller `phone` column is selected only by the contact endpoint and the admin endpoints
- Never log phone numbers or session tokens

## Audit rules

- Listings are never deleted. A database trigger blocks `DELETE` on `listings`
- Every approve, reject and remove writes a `moderation_log` row with the admin id, action, reason and time
- A database trigger refuses to set a listing to `approved` if its seller is blocked, as a backstop to the API check
- Photos of removed listings stay in R2 for audit. Review a purge policy later

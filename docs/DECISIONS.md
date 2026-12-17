# Locked product and API decisions (v1)

These rules are locked for v1. The API contract and database migrations remain authoritative: `api/API.md` and `api/migrations/` are the source of truth. This document is a concise product-level index, not a replacement for either.

## Listings and renewal

- A verified seller renewing an expired, unedited listing returns it to `approved` and sets `expires_at = now + 30 days`.
- If an expired listing was edited, it is `pending`; renewal is refused.
- Rejected and removed listings cannot be renewed.
- Blocked and unverified sellers cannot renew.
- Editing an approved listing sends it back to `pending` for moderation.
- Unverified sellers may hold at most 3 listings in `pending` or `approved` status.
- Listings expire after 30 days. A daily cron job marks expired listings.

## Seller blocking and moderation

- Blocking a seller removes their approved listings.
- A blocked seller's pending listings remain pending but can never be approved. The API returns HTTP 409 on an approval attempt, and a database trigger enforces the rule as a backstop.
- Listings are never hard-deleted. Removal changes status to `removed`; a database trigger blocks deletion.
- Every approve, reject, and remove action is recorded in `moderation_log` with the admin identity.

## Contact privacy and photos

- Contact reveal is rate-limited to 10 per hour and 40 per day per requester.
- Seller phone numbers never appear in public search or listing-detail responses. Phone reveal is limited to the contact endpoint.
- A listing may have at most 5 photos.

## Verification and scope

- No SMS OTP. Sellers are verified manually by an admin.
- Excluded from v1: paid listings, in-app chat, payments, offline mode, other categories, ratings, push notifications, and iOS.

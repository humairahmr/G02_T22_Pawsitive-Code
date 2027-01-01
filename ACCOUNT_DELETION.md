# Customer account deletion (QA-62)

## Before enabling in production

Obtain studio approval for the proposed retention policy and update the privacy notice. The studio keeps booking references, session dates, financial totals, payment transitions and receipt files. Receipts and their paths may identify customers. Public reviews remain unchanged. The server keeps a closure record keyed by UID with status and timestamps to deny old sessions and retry cleanup. No retention expiry has been defined.

For a cancelled booking with collected funds, studio staff must verify settlement before an administrator sets settlementResolved to true on the booking in Firestore. There is no new admin control for this step. Pending receipt verification still blocks closure.

## Staging checklist

1. Build functions with npm run build in functions. Deploy Firestore and Storage rules before deploying deleteCustomerAccount, retryCustomerClosures and suggestAvailableDays to staging. Confirm scheduled retries run every 15 minutes.
2. Use disposable customer accounts. Check active sessions, unpaid balances, pending receipts and unresolved cancellations. Each must show the booking reference and stop deletion. Repeat with a new booking created between preflight and confirmation.
3. Test an incorrect password, cancellation at final confirmation, an expired authentication token and an admin account. Verify profiles remain intact.
4. Confirm deletion for a completed, paid booking. Verify sign-out, cleared profile and saved items, denied old sessions including receipts, failed old sign-in and removal of the notification token. Check admin booking references, masked names, payment totals and receipts.
5. Interrupt cleanup in staging. Check that the pending job completes on retry without duplicate bookings or financial changes. Investigate jobs that remain pending after retries.

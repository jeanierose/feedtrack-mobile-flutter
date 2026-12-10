# FeedTrack Phase 4 implementation plan

1. Build account-scoped snapshot and operation stores. SQLite applies to supported native platforms, with persistent origin storage on Chrome. Exercise restart, scope isolation, and database errors through the store interface.
2. Attach snapshot caching to existing reads. Persist the last authenticated profile in secure storage and use it only during a connection failure. Scope widget providers to the account and invalidate the visible session after an authorization failure.
3. Add a single synchronization manager. Probe Laravel on connectivity changes and app resume, validate the session before sending, persist the precise original payload, and schedule bounded retries only for transient failures.
4. Extend Laravel's API transaction replay handling without changing stock calculations. A transaction ledger compares the request fingerprint, atomically stores the outcome with the existing write, and protects against concurrent retries. Lock and check prices, units, and stock for offline sale and order drafts before applying business logic.
5. Add draft saving and a shared sync panel to the production, cashier, and customer screens. Display conflicts with explicit review and keep receipts and confirmed references tied to Laravel responses.
6. Run targeted Flutter and Laravel tests at each boundary. Finish with full suites and a Flutter web build. Test Chrome offline persistence, reconnection, and authorization using a disposable database.

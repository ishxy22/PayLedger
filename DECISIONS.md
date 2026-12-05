# Architecture Decision Records (DECISIONS.md)

A running log of key engineering choices made while building PayLedger—what was chosen, what was rejected, and why.

---

### ADR-001: Modular Monolith for Core Payments + Separate Python Fraud Service
- **Chosen:** One Spring Boot application owning Users, Accounts, Transfers, and the Ledger, paired with one standalone FastAPI microservice for ML fraud scoring.
- **Rejected:** Splitting core money logic into 4–5 separate Spring Boot microservices.
- **Why:** Splitting debit and credit operations across multiple databases breaks native ACID transactions and forces slow, fragile distributed transactions (2PC/Saga). Real payment cores keep the ledger inside a single strongly-consistent boundary, while isolating only the Python ML scorer where Python's ML ecosystem adds clear value.

### ADR-002: PostgreSQL over NoSQL (MongoDB)
- **Chosen:** PostgreSQL.
- **Rejected:** Document/NoSQL databases.
- **Why:** Financial ledgers require strict ACID guarantees, multi-row transactions, foreign key integrity, and deterministic row-level locking (`SELECT ... FOR UPDATE`).

### ADR-003: Storing Money as `BIGINT` in Paise instead of Floating-Point Decimals
- **Chosen:** `long` (Java) / `BIGINT` (PostgreSQL) storing paise (`₹1.00 = 100`).
- **Rejected:** `double` / `float`.
- **Why:** Binary floating-point math introduces rounding errors (e.g., `0.1 + 0.2 != 0.3`). Integer arithmetic is 100% exact across millions of transactions.

### ADR-004: Hybrid Ledger + Cached Account Balance
- **Chosen:** Append-only `ledger_entries` table **plus** a `balance_paise` column on `accounts` updated in the same transaction, audited by a reconciliation job.
- **Rejected:** Only storing a mutable `balance` column (loses audit history) OR computing balances on every request via `SUM(ledger_entries)` (degrades to $O(N)$ latency as history grows).
- **Why:** Gives $O(1)$ balance reads under load while maintaining an immutable financial audit trail verified continuously by reconciliation.

### ADR-005: Flyway Migrations + `ddl-auto=validate` over `ddl-auto=update`
- **Chosen:** Versioned SQL migrations via Flyway (`V1`, `V2`, ...) paired with `spring.jpa.hibernate.ddl-auto=validate`.
- **Rejected:** Letting Hibernate auto-alter tables using `ddl-auto=update`.
- **Why:** In a financial ledger, schema changes must be explicit, version-controlled, and strictly constrained (`CHECK`, `UNIQUE`, `FK`). Using `validate` guarantees the app fails fast at startup if any Java Entity drifts from the PostgreSQL schema, and `V2` ensures every fresh database or Testcontainer automatically starts with the `SYSTEM_FUNDING` account.
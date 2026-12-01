# PayLedger — Fault-Tolerant Payments & Double-Entry Wallet Engine

PayLedger is a production-style payments and wallet backend built with **Java, Spring Boot, PostgreSQL, Redis, Kafka, and FastAPI**. Instead of naively overwriting account balances, it is engineered to stay mathematically consistent under double-taps, network timeouts, server crashes, concurrent transfers, and deadlocks.

---

## The 5 Failure Scenarios PayLedger Solves

| # | Failure Scenario | What Breaks in a Naive App | How PayLedger Solves It |
| :--- | :--- | :--- | :--- |
| **1** | **Double Tap** | User taps "Pay" twice on slow internet and gets charged twice. | **Idempotency Keys:** Client sends a unique `Idempotency-Key` header per payment screen; duplicate taps return the original result. |
| **2** | **Crash Mid-Transfer** | Server crashes after debiting Sender and before crediting Receiver; money vanishes. | **ACID Transactions (`@Transactional`):** Both ledger entries and balance updates commit together or roll back completely. |
| **3** | **Simultaneous Transfers (Double Spend)** | Two devices spend the same ₹500 at the exact same millisecond; balance goes negative. | **Pessimistic Row Locking (`SELECT ... FOR UPDATE`):** Concurrent transfers touching the same account wait in line one at a time. |
| **4** | **Retry After Network Timeout** | Money moves on the server, Wi-Fi drops before the response reaches the phone, and the phone auto-retries. | **Stored Idempotency Receipts:** The response JSON is saved inside the same DB transaction as the transfer and replayed on retry. |
| **5** | **Opposite Transfers (`A→B` & `B→A`)** | Thread 1 locks A waiting for B; Thread 2 locks B waiting for A (Deadlock). | **Deterministic Lock Ordering:** Transfers always lock the smaller `account_id` first (`Math.min(fromId, toId)`). |

---

## Core Design Principles

1. **Double-Entry Immutable Ledger:** Every transfer writes two permanent rows (`DEBIT` and `CREDIT`) in `ledger_entries`. Rows are never updated or deleted. Across the entire database, `SUM(amount_paise)` is always `0`.
2. **System Funding Account:** External wallet top-ups debit a dedicated `SYSTEM_FUNDING` account and credit the user's account so the zero-sum invariant never breaks.
3. **Integer Currency (Paise):** All monetary values are stored as 64-bit integers (`long` / `BIGINT`) in paise (`₹500.00 = 50000`) to eliminate binary floating-point rounding errors.

---

## Database Schema (ER Diagram)

```mermaid
erDiagram
    USERS ||--o{ ACCOUNTS : owns
    ACCOUNTS ||--o{ LEDGER_ENTRIES : records
    TRANSACTIONS ||--|{ LEDGER_ENTRIES : creates
    IDEMPOTENCY_KEYS ||--o| TRANSACTIONS : guards

    USERS {
        bigint id PK
        varchar email UK
        varchar password_hash
        varchar role
        timestamp created_at
    }

    ACCOUNTS {
        bigint id PK
        bigint user_id FK
        varchar status
        bigint balance_paise
        int version
        timestamp created_at
    }

    TRANSACTIONS {
        bigint id PK
        varchar idempotency_key UK
        bigint from_account_id FK
        bigint to_account_id FK
        bigint amount_paise
        varchar status
        decimal risk_score
        timestamp created_at
    }

    LEDGER_ENTRIES {
        bigint id PK
        bigint transaction_id FK
        bigint account_id FK
        varchar entry_type
        bigint amount_paise
        timestamp created_at
    }

    IDEMPOTENCY_KEYS {
        varchar key PK
        bigint user_id FK
        varchar request_hash
        varchar status
        int response_code
        jsonb response_body
        timestamp created_at
    }

    OUTBOX_EVENTS {
        bigint id PK
        varchar aggregate_type
        bigint aggregate_id
        jsonb payload
        varchar status
        timestamp created_at
    }
```

---

## Transfer Execution Flow

```mermaid
sequenceDiagram
    actor Client
    participant API as Spring Boot (@Transactional)
    participant DB as PostgreSQL

    Client->>API: POST /api/transfers (Idempotency-Key, from, to, amount_paise)
    API->>DB: BEGIN TRANSACTION
    API->>DB: Check/Insert Idempotency-Key (IN_PROGRESS + request_hash)
    Note over API,DB: If COMPLETED + same hash -> return saved response<br/>If hash differs -> 422 | If IN_PROGRESS -> 409
    API->>DB: SELECT * FROM accounts WHERE id IN (from, to) ORDER BY id ASC FOR UPDATE
    DB-->>API: Locked account rows (lowest ID locked first)
    API->>API: Validate status & sufficient balance
    API->>DB: INSERT transaction + 2 ledger_entries (DEBIT & CREDIT)
    API->>DB: UPDATE account balances
    API->>DB: UPDATE idempotency_key -> COMPLETED + store JSON response
    API->>DB: COMMIT TRANSACTION
    API-->>Client: 200 OK (Transfer Receipt)
```

---

## Build Roadmap

- [x] **Phase 0:** Domain Design, Failure Scenarios, ER & Sequence Diagrams, Initial ADRs
- [ ] **Phase 1:** Docker Compose (PostgreSQL), Flyway Migrations, JWT Auth, Accounts & Top-Up
- [ ] **Phase 2:** Double-Entry Transfer Core + Zero-Sum Invariant Tests
- [ ] **Phase 3:** Idempotency Engine + Request Hash Verification
- [ ] **Phase 4:** Concurrency Stress Tests (100 Threads), Pessimistic vs. Optimistic Locking, Deadlock Prevention
- [ ] **Phase 5:** Scheduled Ledger Reconciliation Job + Crash/Rollback Tests (Testcontainers)
- [ ] **Phase 6:** Transactional Outbox + Kafka + Redis Velocity Checks + FastAPI ML Fraud Service
- [ ] **Phase 7:** GitHub Actions CI, k6 Load Testing, Minimal React Dashboard
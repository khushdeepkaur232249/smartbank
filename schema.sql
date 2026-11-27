-- SmartBank database schema (PostgreSQL 16)
-- BISY3008 Task 2: System Architecture, Data Modelling & Toolchain
-- Run once on an empty database:  psql -d smartbank -f schema.sql

BEGIN;

-- 1. Roles and users (FR1, RBAC) -------------------------------------------
CREATE TABLE roles (
    role_id    INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    role_name  VARCHAR(20) NOT NULL UNIQUE
               CHECK (role_name IN ('customer', 'admin'))
);

CREATE TABLE users (
    user_id        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    role_id        INT          NOT NULL REFERENCES roles(role_id) ON DELETE RESTRICT,
    full_name      VARCHAR(100) NOT NULL,
    email          VARCHAR(255) NOT NULL UNIQUE,
    password_hash  VARCHAR(255) NOT NULL,          -- bcrypt hash, never plain text
    is_active      BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at     TIMESTAMPTZ  NOT NULL DEFAULT now()
);

-- 2. Accounts and virtual cards (FR2, FR3) ---------------------------------
CREATE TABLE accounts (
    account_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id         BIGINT        NOT NULL REFERENCES users(user_id) ON DELETE RESTRICT,
    account_number  VARCHAR(12)   NOT NULL UNIQUE,
    balance         NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (balance >= 0),
    status          VARCHAR(10)   NOT NULL DEFAULT 'active'
                    CHECK (status IN ('active', 'closed')),
    created_at      TIMESTAMPTZ   NOT NULL DEFAULT now()
);

CREATE TABLE virtual_cards (
    card_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    account_id   BIGINT      NOT NULL REFERENCES accounts(account_id) ON DELETE RESTRICT,
    card_last4   CHAR(4)     NOT NULL,              -- full card number is never stored
    expiry_date  DATE        NOT NULL,
    status       VARCHAR(10) NOT NULL DEFAULT 'active'
                 CHECK (status IN ('active', 'frozen')),
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 3. Transactions (FR2, FR6) -----------------------------------------------
-- pending_review = flagged and held; no money moves until an admin approves.
CREATE TABLE transactions (
    transaction_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    from_account_id  BIGINT        NOT NULL REFERENCES accounts(account_id) ON DELETE RESTRICT,
    to_account_id    BIGINT        NOT NULL REFERENCES accounts(account_id) ON DELETE RESTRICT,
    card_id          BIGINT        REFERENCES virtual_cards(card_id) ON DELETE RESTRICT,
    amount           NUMERIC(12,2) NOT NULL CHECK (amount > 0),
    description      VARCHAR(140),
    status           VARCHAR(15)   NOT NULL DEFAULT 'completed'
                     CHECK (status IN ('completed', 'pending_review', 'blocked')),
    created_at       TIMESTAMPTZ   NOT NULL DEFAULT now(),
    CHECK (from_account_id <> to_account_id)
);

-- 4. Fraud rules and flags (FR4, FR5) --------------------------------------
CREATE TABLE fraud_rules (
    rule_id          INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    rule_name        VARCHAR(60)   NOT NULL UNIQUE,
    description      VARCHAR(255),
    threshold_value  NUMERIC(12,2) NOT NULL,
    window_minutes   INT,                           -- used by the rapid-transfer rule
    is_active        BOOLEAN       NOT NULL DEFAULT TRUE,
    updated_at       TIMESTAMPTZ   NOT NULL DEFAULT now()
);

CREATE TABLE fraud_flags (
    flag_id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    transaction_id  BIGINT       NOT NULL REFERENCES transactions(transaction_id) ON DELETE RESTRICT,
    rule_id         INT          NOT NULL REFERENCES fraud_rules(rule_id) ON DELETE RESTRICT,
    reason          VARCHAR(255) NOT NULL,
    flagged_at      TIMESTAMPTZ  NOT NULL DEFAULT now(),
    UNIQUE (transaction_id, rule_id)
);

-- 5. Review decisions = audit log (FR6, FR7) -------------------------------
CREATE TABLE review_decisions (
    decision_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    transaction_id  BIGINT       NOT NULL UNIQUE
                    REFERENCES transactions(transaction_id) ON DELETE RESTRICT,
    admin_id        BIGINT       NOT NULL REFERENCES users(user_id) ON DELETE RESTRICT,
    outcome         VARCHAR(10)  NOT NULL CHECK (outcome IN ('approved', 'blocked')),
    comment         VARCHAR(255),
    decided_at      TIMESTAMPTZ  NOT NULL DEFAULT now()
);

-- Audit entries are insert-only: block any UPDATE or DELETE.
CREATE FUNCTION prevent_audit_change() RETURNS trigger AS $$
BEGIN
    RAISE EXCEPTION 'review_decisions is an audit log: % is not allowed', TG_OP;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER review_decisions_immutable
    BEFORE UPDATE OR DELETE ON review_decisions
    FOR EACH ROW EXECUTE FUNCTION prevent_audit_change();

-- 6. Customer notifications (FR4) ------------------------------------------
CREATE TABLE notifications (
    notification_id  BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id          BIGINT       NOT NULL REFERENCES users(user_id) ON DELETE RESTRICT,
    transaction_id   BIGINT       NOT NULL REFERENCES transactions(transaction_id) ON DELETE RESTRICT,
    message          VARCHAR(255) NOT NULL,
    sent_at          TIMESTAMPTZ  NOT NULL DEFAULT now(),
    is_read          BOOLEAN      NOT NULL DEFAULT FALSE
);

-- 7. Indexes ----------------------------------------------------------------
CREATE INDEX idx_transactions_sender_time
    ON transactions (from_account_id, created_at DESC);
CREATE INDEX idx_transactions_pending
    ON transactions (status) WHERE status = 'pending_review';
CREATE INDEX idx_fraud_flags_transaction
    ON fraud_flags (transaction_id);
CREATE INDEX idx_notifications_user_unread
    ON notifications (user_id, is_read);
CREATE INDEX idx_review_decisions_admin_time
    ON review_decisions (admin_id, decided_at);

-- 8. Reference data ---------------------------------------------------------
INSERT INTO roles (role_name) VALUES ('customer'), ('admin');

-- Example thresholds; admins can adjust these without changing code.
INSERT INTO fraud_rules (rule_name, description, threshold_value, window_minutes) VALUES
    ('High-value transfer',  'Single transfer above the amount limit',           5000.00, NULL),
    ('Rapid transfers',      'More than N transfers within the time window',        3.00, 10),
    ('New recipient, large', 'First transfer to a recipient above the amount',   1000.00, NULL);

COMMIT;

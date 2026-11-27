-- SmartBank sample data for development and testing (run after schema.sql)
-- Password hashes are placeholders: generate real bcrypt hashes in the API's seed script.

BEGIN;

INSERT INTO users (role_id, full_name, email, password_hash)
SELECT r.role_id, v.full_name, v.email, v.password_hash
FROM (VALUES
    ('admin',    'Sample Admin',      'admin@smartbank.test',  '$2b$12$REPLACE_WITH_REAL_BCRYPT_HASH_ADMIN'),
    ('customer', 'Alice Customer',    'alice@smartbank.test',  '$2b$12$REPLACE_WITH_REAL_BCRYPT_HASH_ALICE'),
    ('customer', 'Bob Customer',      'bob@smartbank.test',    '$2b$12$REPLACE_WITH_REAL_BCRYPT_HASH_BOB')
) AS v(role_name, full_name, email, password_hash)
JOIN roles r ON r.role_name = v.role_name;

INSERT INTO accounts (user_id, account_number, balance)
SELECT u.user_id, v.account_number, v.balance
FROM (VALUES
    ('alice@smartbank.test', '100000000001', 12000.00),
    ('bob@smartbank.test',   '100000000002',  3500.00)
) AS v(email, account_number, balance)
JOIN users u ON u.email = v.email;

INSERT INTO virtual_cards (account_id, card_last4, expiry_date)
SELECT account_id, '4242', DATE '2029-12-31'
FROM accounts WHERE account_number = '100000000001';

-- One normal transfer and one that the high-value rule would hold for review.
INSERT INTO transactions (from_account_id, to_account_id, amount, description, status)
SELECT a.account_id, b.account_id, 120.00, 'Lunch', 'completed'
FROM accounts a, accounts b
WHERE a.account_number = '100000000001' AND b.account_number = '100000000002';

INSERT INTO transactions (from_account_id, to_account_id, amount, description, status)
SELECT a.account_id, b.account_id, 7500.00, 'Large payment', 'pending_review'
FROM accounts a, accounts b
WHERE a.account_number = '100000000001' AND b.account_number = '100000000002';

INSERT INTO fraud_flags (transaction_id, rule_id, reason)
SELECT t.transaction_id, r.rule_id, 'Amount 7500.00 is above the 5000.00 limit'
FROM transactions t, fraud_rules r
WHERE t.status = 'pending_review' AND r.rule_name = 'High-value transfer';

INSERT INTO notifications (user_id, transaction_id, message)
SELECT u.user_id, t.transaction_id, 'Your transfer of 7500.00 is held for review.'
FROM users u, transactions t
WHERE u.email = 'alice@smartbank.test' AND t.status = 'pending_review';

COMMIT;

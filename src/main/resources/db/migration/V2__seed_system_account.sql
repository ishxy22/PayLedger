WITH inserted_system_user AS (
    INSERT INTO users (id, email, password_hash, role)
    VALUES (nextval('users_id_seq'), 'system@payledger.internal', 'SYSTEM_LOCKED', 'SYSTEM')
    RETURNING id
)
INSERT INTO accounts (id, user_id, status, balance_paise, version)
SELECT nextval('accounts_id_seq'), id, 'ACTIVE', 0, 0
FROM inserted_system_user;

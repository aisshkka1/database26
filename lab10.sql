DROP TABLE IF EXISTS accounts CASCADE;
DROP TABLE IF EXISTS products CASCADE;
DROP TABLE IF EXISTS sells CASCADE;

CREATE TABLE accounts (
    id SERIAL PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    balance DECIMAL(10, 2) DEFAULT 0.00
);

CREATE TABLE products (
    id SERIAL PRIMARY KEY,
    shop VARCHAR(100) NOT NULL,
    product VARCHAR(100) NOT NULL,
    price DECIMAL(10, 2) NOT NULL
);

INSERT INTO accounts (name, balance) VALUES
    ('Alice', 1000.00),
    ('Bob', 500.00),
    ('Wally', 750.00);

INSERT INTO products (shop, product, price) VALUES
    ('Joe''s Shop', 'Coke', 2.50),
    ('Joe''s Shop', 'Pepsi', 3.00);

SELECT * FROM accounts;
SELECT * FROM products;

-- 3.2 Task 1: Basic Transaction with COMMIT
BEGIN;
UPDATE accounts SET balance = balance - 100.00
WHERE name = 'Alice';
UPDATE accounts SET balance = balance + 100.00
WHERE name = 'Bob';
COMMIT;

SELECT * FROM accounts;

-- 3.3 Task 2: Using ROLLBACK

BEGIN;
UPDATE accounts SET balance = balance - 500.00
WHERE name = 'Alice';
SELECT * FROM accounts WHERE name = 'Alice';
-- Oops! Wrong amount, let's undo
ROLLBACK;
SELECT * FROM accounts WHERE name = 'Alice';

-- 3.4 Task 3: Working with SAVEPOINTS
BEGIN;
UPDATE accounts SET balance = balance - 100.00
WHERE name = 'Alice';
SAVEPOINT my_savepoint;

UPDATE accounts SET balance = balance + 100.00
WHERE name = 'Bob';
-- Oops, should transfer to Wally instead
ROLLBACK TO my_savepoint;

UPDATE accounts SET balance = balance + 100.00
WHERE name = 'Wally';
COMMIT;

SELECT * FROM accounts;

-- 3.5 Task 4: Isolation Level Demonstration (Two Sessions)
-- Scenario A: READ COMMITTED
-- [Terminal 1]
BEGIN TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- (Wait for Terminal 2 to COMMIT)
SELECT * FROM products WHERE shop = 'Joe''s Shop';
COMMIT;
-- [Terminal 2 - run concurrently while Terminal 1 is open]
/*
BEGIN;
DELETE FROM products WHERE shop = 'Joe''s Shop';
INSERT INTO products (shop, product, price)
VALUES ('Joe''s Shop', 'Fanta', 3.50);
COMMIT;
*/

-- Scenario B: SERIALIZABLE
-- [Terminal 1]
BEGIN TRANSACTION ISOLATION LEVEL SERIALIZABLE;
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- (Wait for Terminal 2 to COMMIT)
SELECT * FROM products WHERE shop = 'Joe''s Shop';
COMMIT;

-- [Terminal 2 - run concurrently while Terminal 1 is open]
/*
BEGIN;
DELETE FROM products WHERE shop = 'Joe''s Shop';
INSERT INTO products (shop, product, price)
VALUES ('Joe''s Shop', 'Sprite', 4.00);
COMMIT;
*/

-- 3.6 Task 5: Phantom Read Demonstration (Two Sessions)
-- [Terminal 1]
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;
SELECT MAX(price), MIN(price) FROM products
WHERE shop = 'Joe''s Shop';
-- (Wait for Terminal 2 to COMMIT)
SELECT MAX(price), MIN(price) FROM products
WHERE shop = 'Joe''s Shop';
COMMIT;

-- [Terminal 2 - run concurrently]
/*
BEGIN;
INSERT INTO products (shop, product, price)
VALUES ('Joe''s Shop', 'Sprite', 4.00);
COMMIT;
*/

-- 3.7 Task 6: Dirty Read Demonstration (Two Sessions)
-- [Terminal 1]
BEGIN TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- (Wait for Terminal 2 to UPDATE without committing)
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- (Wait for Terminal 2 to ROLLBACK)
SELECT * FROM products WHERE shop = 'Joe''s Shop';
COMMIT;

-- [Terminal 2 - run concurrently]
/*
BEGIN;
UPDATE products SET price = 99.99
WHERE product = 'Fanta';
-- Wait here (don't commit yet), let Terminal 1 read, then:
ROLLBACK;
*/

-- 4. Independent Exercises
-- Exercise 1: Transfer $200 from Bob to Wally only if Bob has sufficient funds
DO $$
DECLARE
    v_bob_balance DECIMAL(10, 2);
BEGIN
    SELECT balance INTO v_bob_balance
    FROM accounts
    WHERE name = 'Bob'
    FOR UPDATE;

    IF v_bob_balance IS NULL THEN
        RAISE EXCEPTION 'Account Bob does not exist.';
    ELSIF v_bob_balance < 200.00 THEN
        RAISE EXCEPTION 'Insufficient funds for Bob. Current balance: %, required: 200.00', v_bob_balance;
    ELSE
        UPDATE accounts SET balance = balance - 200.00 WHERE name = 'Bob';
        UPDATE accounts SET balance = balance + 200.00 WHERE name = 'Wally';
        RAISE NOTICE 'Transfer of $200.00 from Bob to Wally completed successfully.';
    END IF;
EXCEPTION
    WHEN OTHERS THEN
        RAISE NOTICE 'Transaction aborted and rolled back: %', SQLERRM;
        RAISE;
END $$;

SELECT * FROM accounts;

-- Exercise 2: Transaction with multiple savepoints
BEGIN;
    INSERT INTO products (shop, product, price)
    VALUES ('Joe''s Shop', 'Mountain Dew', 3.25);
    SAVEPOINT sp_after_insert;

    UPDATE products
    SET price = 3.75
    WHERE shop = 'Joe''s Shop' AND product = 'Mountain Dew';
    SAVEPOINT sp_after_update;

    DELETE FROM products
    WHERE shop = 'Joe''s Shop' AND product = 'Mountain Dew';

    -- Roll back both the DELETE and the UPDATE, returning to the state right after INSERT
    ROLLBACK TO sp_after_insert;
COMMIT;

SELECT * FROM products WHERE shop = 'Joe''s Shop';

-- Exercise 3: Concurrent withdrawal scenario under different isolation levels
-- Setup account for concurrent withdrawal test:
INSERT INTO accounts (name, balance) VALUES ('SharedAccount', 500.00);

-- Demonstration A: Under READ COMMITTED (vulnerable to race condition / lost update without FOR UPDATE)
-- [Session 1]                                      -- [Session 2]
-- BEGIN ISOLATION LEVEL READ COMMITTED;            -- BEGIN ISOLATION LEVEL READ COMMITTED;
-- SELECT balance FROM accounts                     -- SELECT balance FROM accounts
-- WHERE name = 'SharedAccount'; -- sees 500.00     -- WHERE name = 'SharedAccount'; -- sees 500.00
-- UPDATE accounts SET balance = balance - 400.00
-- WHERE name = 'SharedAccount';
-- COMMIT; -- balance becomes 100.00
                                                    -- UPDATE accounts SET balance = balance - 400.00
                                                    -- WHERE name = 'SharedAccount';
                                                    -- COMMIT; -- balance becomes -300.00 (overdraft!)

-- Demonstration B: Under SERIALIZABLE (prevents anomaly via serialization failure)
-- [Session 1]                                      -- [Session 2]
-- BEGIN ISOLATION LEVEL SERIALIZABLE;              -- BEGIN ISOLATION LEVEL SERIALIZABLE;
-- SELECT balance FROM accounts                     -- SELECT balance FROM accounts
-- WHERE name = 'SharedAccount';                    -- WHERE name = 'SharedAccount';
-- UPDATE accounts SET balance = balance - 400.00
-- WHERE name = 'SharedAccount';
-- COMMIT; -- succeeds
                                                    -- UPDATE accounts SET balance = balance - 400.00
                                                    -- WHERE name = 'SharedAccount';
                                                    -- ERROR: could not serialize access due to concurrent update
                                                    -- ROLLBACK; (Application retries transaction safely)

-- Exercise 4: Sells(shop, product, price) — Sally sees MAX < MIN without proper transactions
CREATE TABLE sells (
    shop VARCHAR(100),
    product VARCHAR(100),
    price DECIMAL(10, 2)
);

INSERT INTO sells VALUES
    ('Joe''s Shop', 'Coke', 2.50),
    ('Joe''s Shop', 'Pepsi', 3.00);

-- Part A: Problem demonstration (Auto-commit / separate statements without transaction isolation)
-- [Joe (auto-commit)]                              -- [Sally (auto-commit, no transaction block)]
-- DELETE FROM sells WHERE shop = 'Joe''s Shop';
                                                    -- Query 1:
                                                    -- SELECT MAX(price) FROM sells WHERE shop = 'Joe''s Shop';
                                                    -- (Suppose Joe inserted Fanta=3.50 just before Query 1 -> MAX = 3.50,
                                                    --  or if Joe hasn't inserted yet -> NULL;
                                                    --  Alternatively: Joe starts with Coke(2.50), Pepsi(3.00).
                                                    --  Sally runs SELECT MAX(price) -> gets 3.00.
                                                    --  Joe deletes old items and inserts Sprite(4.00) and Water(3.50).
                                                    --  Sally runs SELECT MIN(price) -> gets 3.50.
                                                    --  Result: Sally sees MAX = 3.00 and MIN = 3.50, so MAX < MIN!)

-- Part B: Fix using explicit transactions with REPEATABLE READ (or SERIALIZABLE)
-- [Joe's Atomic Update Transaction]
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;
DELETE FROM sells WHERE shop = 'Joe''s Shop';
INSERT INTO sells VALUES ('Joe''s Shop', 'Sprite', 4.00);
INSERT INTO sells VALUES ('Joe''s Shop', 'Water', 3.50);
COMMIT;

-- [Sally's Consistent Read Transaction]
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;
SELECT MAX(price) AS max_price FROM sells WHERE shop = 'Joe''s Shop';
SELECT MIN(price) AS min_price FROM sells WHERE shop = 'Joe''s Shop';
COMMIT;

/*
ANSWERS TO TASK QUESTIONS (3.2 - 3.7)

Task 1: Basic Transaction with COMMIT
a) After the transaction commits, Alice's balance is 900.00 (1000.00 - 100.00) and Bob's balance is 600.00 (500.00 + 100.00).
b) Grouping both UPDATE statements in a single transaction guarantees Atomicity and Consistency: a money transfer is a single logical operation where debiting one account and crediting another must either both succeed or both fail so no money is created or lost.
c) If the system crashed between the two UPDATE statements without a transaction (in auto-commit mode), the first UPDATE would already be permanently saved while the second would never run—Alice would lose $100.00, Bob would receive nothing, and $100.00 would vanish from the database.

Task 2: Using ROLLBACK
a) After the UPDATE (which subtracted 500.00 from Alice's balance of 900.00 after Task 1) and before ROLLBACK, the SELECT inside the same transaction showed Alice's balance as 400.00.
b) After ROLLBACK, Alice's balance was restored to 900.00 (its state prior to BEGIN).
c) In a real application, ROLLBACK is used when validation or business logic fails mid-process (e.g., insufficient inventory or funds), when a database constraint violation or runtime error occurs, or when a user cancels a multi-step operation before final confirmation.

Task 3: Working with SAVEPOINTS
a) After COMMIT, Alice's balance is 800.00 (900.00 - 100.00), Bob's balance remains 600.00 (unchanged), and Wally's balance is 850.00 (750.00 + 100.00).
b) Bob's account was temporarily incremented within the uncommitted transaction state, but it was never permanently credited because ROLLBACK TO my_savepoint undid the UPDATE on Bob's row before the transaction committed.
c) Using a SAVEPOINT allows you to undo only a failed or mistaken sub-step of a complex transaction while preserving all valid work performed earlier in that same transaction, avoiding the overhead and repetition of aborting and restarting from scratch.

Task 4: Isolation Level Demonstration
a) In Scenario A (READ COMMITTED), before Terminal 2 commits, Terminal 1 sees the original rows ('Coke' at 2.50 and 'Pepsi' at 3.00). After Terminal 2 commits, the second SELECT in Terminal 1 sees the new committed data ('Fanta' at 3.50), demonstrating a non-repeatable read.
b) In Scenario B (SERIALIZABLE), Terminal 1 sees the exact same snapshot ('Fanta' at 3.50, or whatever existed when Terminal 1's snapshot was taken) both before and after Terminal 2 commits—Terminal 2's committed changes are not visible to Terminal 1 until Terminal 1 finishes.
c) READ COMMITTED takes a fresh snapshot for every individual SQL statement inside the transaction, allowing it to see data committed by other sessions mid-transaction. SERIALIZABLE (as well as REPEATABLE READ in PostgreSQL) freezes a single transaction-level snapshot at the start of
the transaction and enforces strict serializability checks so concurrent transactions appear to execute one after another.

Task 5: Phantom Read Demonstration
a) In PostgreSQL, Terminal 1 does NOT see the new 'Sprite' row inserted by Terminal 2—both queries return the same MAX and MIN prices because PostgreSQL's REPEATABLE READ implementation uses MVCC snapshot isolation, which also prevents phantom reads. (Under the strict ANSI SQL standard,
REPEATABLE READ theoretically permits phantom reads.)
b) A phantom read occurs when a transaction re-executes a query returning a set of rows matching a search condition and finds newly inserted (or deleted) rows committed by another concurrent transaction since the first query ran.
c) According to the SQL standard, SERIALIZABLE is the isolation level designed to prevent phantom reads (and in PostgreSQL, both REPEATABLE READ and SERIALIZABLE prevent them).

Task 6: Dirty Read Demonstration
a) In PostgreSQL, Terminal 1 did NOT see the uncommitted price of 99.99 (PostgreSQL treats READ UNCOMMITTED identically to READ COMMITTED and never allows dirty reads). In DBMS engines that do permit dirty reads, Terminal 1 would see 99.99, which is problematic because after Terminal 2
executes ROLLBACK, Terminal 1 has read and potentially acted upon phantom/invalid data that never officially existed.
b) A dirty read occurs when one transaction reads data that has been modified by another concurrent transaction that has not yet committed.
c) READ UNCOMMITTED should be avoided in almost all applications because reading uncommitted changes compromises data integrity, causes cascading calculation errors if the modifying transaction rolls back, and violates basic consistency guarantees.

============================================================================
DOCUMENTATION FOR INDEPENDENT EXERCISES (4.1 - 4.4)

Exercise 1 Summary:
Uses a PL/pgSQL block with SELECT ... FOR UPDATE to lock Bob's row against concurrent modifications, checks whether Bob has at least $200.00, and raises an exception (automatically rolling back all changes in the block) if funds are insufficient.

Exercise 2 Summary:
Final state of the products table for Joe's Shop:
- 'Fanta' (3.50) [or earlier products from previous tasks]
- 'Mountain Dew' with price 3.25
Explanation: The INSERT of 'Mountain Dew' at 3.25 occurred before sp_after_insert, whereas both the UPDATE to 3.75 and the DELETE occurred after sp_after_insert. Rolling back to sp_after_insert undid both the deletion and the price increase, leaving the newly inserted product at its initial price of 3.25 upon COMMIT.

Exercise 3 Summary:
Under READ COMMITTED without explicit row locking, two concurrent withdrawals reading the same initial balance of $500.00 can both pass an application-level balance check and deduct $400.00 each, resulting in a -$300.00 overdraft. Under SERIALIZABLE, PostgreSQL detects the read-write dependency conflict when the second
session attempts to update the row modified by the first committed session and aborts the second transaction with SQLSTATE 40001 ("could not serialize access due to concurrent update"), forcing a safe retry.

Exercise 4 Summary:
Without explicit transactions (or when running separate queries in auto-commit mode), Sally's MAX(price) query can execute before Joe replaces cheap items with expensive ones (returning 3.00), while her MIN(price) query executes after Joe finishes (returning 3.50), creating the impossible result MAX (3.00) < MIN (3.50).
Wrapping Joe's DELETE + INSERT statements in a single transaction ensures his inventory update is atomic, and wrapping Sally's MAX and MIN queries in a REPEATABLE READ transaction guarantees both queries read from the exact same consistent snapshot.

============================================================================
5. QUESTIONS FOR SELF-ASSESSMENT

1. Explain each ACID property with a practical example.
- Atomicity: All operations in a transaction succeed together or fail together. Example: Transferring $100 from Alice to Bob debits Alice and credits Bob; if crediting Bob fails, Alice's debit is automatically undone.
- Consistency: A transaction brings the database from one valid state to another while obeying all rules, constraints, and triggers. Example: A CHECK (balance >= 0) constraint prevents a withdrawal transaction from leaving an account with a negative balance.
- Isolation: Concurrent transactions execute without interfering with each other, appearing as if run sequentially. Example: While Joe updates product prices in a transaction, Sally's concurrent read sees either all old prices or all new prices, never a half-updated mix.
- Durability: Once a transaction is committed, its changes survive power outages or system crashes. Example: Once a flight booking transaction commits, the reservation remains recorded in write-ahead logs and disk storage even if the server reboots seconds later.

2. What is the difference between COMMIT and ROLLBACK?
COMMIT permanently saves all changes made during the current transaction to the database and makes them visible to other sessions, releasing locks held by the transaction. ROLLBACK discards all uncommitted changes made since BEGIN, restoring the database to its exact state before the transaction started.

3. When would you use a SAVEPOINT instead of a full ROLLBACK?
Use a SAVEPOINT when a transaction has multiple steps and you want to recover from an error or change direction in a later step without losing the valid work already completed in earlier steps (for example, processing a multi-item order where one optional item is out of stock).

4. Compare and contrast the four SQL isolation levels.
- READ UNCOMMITTED: Lowest isolation; allows dirty reads, non-repeatable reads, and phantom reads (in PostgreSQL, behaves like READ COMMITTED).
- READ COMMITTED: Sees only committed data; prevents dirty reads, but separate queries in the same transaction may see newly committed updates or inserts (allows non-repeatable and phantom reads).
- REPEATABLE READ: Guarantees that repeated reads of the same rows return identical values within a transaction; prevents dirty and non-repeatable reads (in PostgreSQL, also prevents phantom reads via MVCC).
- SERIALIZABLE: Highest isolation; guarantees an outcome equivalent to executing transactions strictly one after another, preventing dirty reads, non-repeatable reads, phantom reads, and serialization anomalies at the cost of higher lock/retry overhead.

5. What is a dirty read and which isolation level allows it?
A dirty read happens when a transaction reads uncommitted changes written by another active transaction that might later roll back. According to the SQL standard, READ UNCOMMITTED is the isolation level that allows dirty reads.

6. What is a non-repeatable read? Give an example scenario.
A non-repeatable read occurs when a transaction reads the same row twice and gets different values because another transaction modified or deleted that row and committed in between. Example: Transaction A checks the stock of a laptop and sees 1 unit left; Transaction B buys that laptop and commits; Transaction A re-reads the same row and now sees 0 units left.

7. What is a phantom read? Which isolation levels prevent it?
A phantom read occurs when a transaction runs the same range/filter query twice and receives a different set of rows because another transaction inserted or deleted matching rows and committed in between. In the SQL standard, SERIALIZABLE prevents phantom reads (while in PostgreSQL, both REPEATABLE READ and SERIALIZABLE prevent them).

8. Why might you choose READ COMMITTED over SERIALIZABLE in a high-traffic application?
READ COMMITTED offers significantly higher concurrency and throughput because it does not abort transactions due to serialization conflicts, avoiding the latency and application complexity of catching serialization errors and retrying failed transactions under heavy load.

9. Explain how transactions help maintain database consistency during concurrent access.
Transactions group dependent operations into atomic units and use concurrency control mechanisms—such as row-level locks and Multi-Version Concurrency Control (MVCC) snapshots—so concurrent users do not overwrite each other's updates or observe partially completed state transitions.

10. What happens to uncommitted changes if the database system crashes?
Any uncommitted changes are automatically rolled back during crash recovery using the database's Write-Ahead Log (WAL), ensuring that partial transactions never persist and the database restarts in a clean, consistent state.

============================================================================
6. CONCLUSION
============================================================================
In this laboratory work, I learned how SQL transactions preserve data integrity through the ACID properties using BEGIN, COMMIT, ROLLBACK, and SAVEPOINT statements. By testing concurrent sessions across different isolation levels (READ UNCOMMITTED, READ COMMITTED, REPEATABLE READ, and SERIALIZABLE), I observed how snapshot isolation prevents dirty,
non-repeatable, and phantom reads in PostgreSQL, and how combining proper isolation levels with explicit row locking protects applications against race conditions and inconsistent multi-step updates.
*/
-- Get the free cloud database instance this script expects: https://freebase.cloud
-- Community tool library: members borrow drills, ladders and hedge trimmers.
--
--   mysql -h HOST -P 3306 -u USER -p toollib < examples/tool_library.sql
--
-- Targets MySQL 8.0.36. Uses InnoDB, a generated column, a CTE, a window
-- function and JSON_TABLE, so it exercises the 8.0 feature set rather than
-- syntax that would also run on 5.7.

SET NAMES utf8mb4;

DROP TABLE IF EXISTS reservations;
DROP TABLE IF EXISTS loans;
DROP TABLE IF EXISTS items;
DROP TABLE IF EXISTS members;

CREATE TABLE members (
    member_id     INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    display_name  VARCHAR(80)  NOT NULL,
    joined_on     DATE         NOT NULL,
    postcode_area VARCHAR(8)   NOT NULL,
    deposit_paid  DECIMAL(6,2) NOT NULL DEFAULT 0.00,
    UNIQUE KEY members_name_uq (display_name)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE items (
    item_id        INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    catalogue_ref  VARCHAR(16)  NOT NULL,
    description    VARCHAR(120) NOT NULL,
    category       ENUM('garden','power','hand','access','measure') NOT NULL,
    replacement_gbp DECIMAL(7,2) NOT NULL,
    loan_days      TINYINT UNSIGNED NOT NULL DEFAULT 7,
    service_log    JSON NULL,
    UNIQUE KEY items_ref_uq (catalogue_ref),
    KEY items_category_idx (category)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE loans (
    loan_id        BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    item_id        INT UNSIGNED NOT NULL,
    member_id      INT UNSIGNED NOT NULL,
    checked_out_at DATETIME NOT NULL,
    due_on         DATE     NOT NULL,
    returned_at    DATETIME NULL,
    condition_note VARCHAR(200) NULL,
    -- generated, so "is it overdue" is never computed inconsistently by callers
    is_open        TINYINT AS (returned_at IS NULL) STORED,
    CONSTRAINT loans_item_fk   FOREIGN KEY (item_id)   REFERENCES items(item_id),
    CONSTRAINT loans_member_fk FOREIGN KEY (member_id) REFERENCES members(member_id),
    KEY loans_open_idx (is_open, due_on)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE reservations (
    reservation_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    item_id        INT UNSIGNED NOT NULL,
    member_id      INT UNSIGNED NOT NULL,
    requested_at   DATETIME NOT NULL,
    fulfilled      TINYINT(1) NOT NULL DEFAULT 0,
    CONSTRAINT res_item_fk   FOREIGN KEY (item_id)   REFERENCES items(item_id),
    CONSTRAINT res_member_fk FOREIGN KEY (member_id) REFERENCES members(member_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- ------------------------------------------------------------------ seed

INSERT INTO members (display_name, joined_on, postcode_area, deposit_paid) VALUES
    ('Aduke B.',    '2023-04-02', 'NE6', 20.00),
    ('Ferran C.',   '2024-01-19', 'NE6', 20.00),
    ('Marit H.',    '2024-06-30', 'NE2', 10.00),
    ('Oskar P.',    '2025-02-11', 'NE4', 20.00),
    ('Sunniva T.',  '2025-09-05', 'NE2',  0.00),
    ('Wren D.',     '2026-01-23', 'NE6', 10.00);

INSERT INTO items (catalogue_ref, description, category, replacement_gbp, loan_days, service_log) VALUES
    ('GRD-014','Petrol hedge trimmer 60cm','garden', 289.00, 3,
     JSON_ARRAY(JSON_OBJECT('on','2025-05-04','by','workshop','action','blade sharpen'),
                JSON_OBJECT('on','2026-03-18','by','workshop','action','carburettor clean'))),
    ('GRD-021','Cylinder mower','garden', 210.00, 7, JSON_ARRAY()),
    ('PWR-003','SDS rotary hammer','power', 175.00, 3,
     JSON_ARRAY(JSON_OBJECT('on','2026-02-02','by','oskar','action','chuck replaced'))),
    ('PWR-009','Random orbital sander','power', 68.00, 7, JSON_ARRAY()),
    ('ACC-002','Triple extension ladder 3.5m','access', 240.00, 2,
     JSON_ARRAY(JSON_OBJECT('on','2025-11-11','by','workshop','action','rung inspection'))),
    ('HND-017','Socket set 1/2 inch','hand', 55.00, 14, JSON_ARRAY()),
    ('MSR-005','Damp meter','measure', 42.00, 14, JSON_ARRAY());

INSERT INTO loans (item_id, member_id, checked_out_at, due_on, returned_at, condition_note) VALUES
    (1, 1, '2026-05-02 09:15:00', '2026-05-05', '2026-05-05 17:40:00', NULL),
    (1, 3, '2026-06-13 10:00:00', '2026-06-16', '2026-06-20 12:05:00', 'returned late, fuel low'),
    (1, 4, '2026-08-10 08:30:00', '2026-08-13', NULL, NULL),
    (2, 2, '2026-04-20 14:00:00', '2026-04-27', '2026-04-26 11:00:00', NULL),
    (3, 2, '2026-07-01 16:20:00', '2026-07-04', '2026-07-03 09:10:00', NULL),
    (3, 5, '2026-08-05 09:00:00', '2026-08-08', NULL, NULL),
    (4, 6, '2026-06-02 11:45:00', '2026-06-09', '2026-06-08 15:30:00', NULL),
    (5, 1, '2026-03-14 08:00:00', '2026-03-16', '2026-03-16 18:00:00', NULL),
    (5, 4, '2026-07-22 09:30:00', '2026-07-24', '2026-07-29 10:15:00', 'stile scuffed'),
    (6, 3, '2026-05-30 13:00:00', '2026-06-13', '2026-06-11 09:45:00', NULL),
    (7, 5, '2026-08-01 10:10:00', '2026-08-15', NULL, NULL);

INSERT INTO reservations (item_id, member_id, requested_at, fulfilled) VALUES
    (1, 2, '2026-08-11 19:02:00', 0),
    (1, 6, '2026-08-12 07:41:00', 0),
    (3, 1, '2026-08-06 20:15:00', 0),
    (5, 3, '2026-07-25 08:00:00', 1);

-- ------------------------------------------------------------------ queries

-- 1. Currently out, and how far past due.
SELECT i.catalogue_ref,
       i.description,
       m.display_name,
       l.due_on,
       DATEDIFF(CURDATE(), l.due_on) AS days_overdue
FROM loans l
JOIN items   i USING (item_id)
JOIN members m USING (member_id)
WHERE l.is_open = 1
ORDER BY days_overdue DESC;

-- 2. Average held duration per item, with the queue length beside it.
WITH completed AS (
    SELECT item_id,
           TIMESTAMPDIFF(HOUR, checked_out_at, returned_at) / 24.0 AS held_days
    FROM loans
    WHERE returned_at IS NOT NULL
),
queue AS (
    SELECT item_id, COUNT(*) AS waiting
    FROM reservations
    WHERE fulfilled = 0
    GROUP BY item_id
)
SELECT i.catalogue_ref,
       i.description,
       i.loan_days                       AS allowed_days,
       ROUND(AVG(c.held_days), 1)        AS mean_held_days,
       COUNT(c.item_id)                  AS completed_loans,
       COALESCE(q.waiting, 0)            AS waiting
FROM items i
LEFT JOIN completed c USING (item_id)
LEFT JOIN queue     q USING (item_id)
GROUP BY i.item_id, i.catalogue_ref, i.description, i.loan_days, q.waiting
ORDER BY mean_held_days DESC;

-- 3. Each member's borrowing sequence, using a window function.
SELECT m.display_name,
       i.catalogue_ref,
       l.checked_out_at,
       ROW_NUMBER() OVER (PARTITION BY l.member_id ORDER BY l.checked_out_at) AS nth_loan,
       LAG(i.category) OVER (PARTITION BY l.member_id ORDER BY l.checked_out_at) AS previous_category
FROM loans l
JOIN members m USING (member_id)
JOIN items   i USING (item_id)
ORDER BY m.display_name, l.checked_out_at;

-- 4. Flatten the JSON service log with JSON_TABLE.
SELECT i.catalogue_ref, s.serviced_on, s.engineer, s.action
FROM items i,
     JSON_TABLE(i.service_log, '$[*]' COLUMNS (
         serviced_on DATE         PATH '$.on',
         engineer    VARCHAR(40)  PATH '$.by',
         action      VARCHAR(120) PATH '$.action'
     )) AS s
ORDER BY s.serviced_on DESC;

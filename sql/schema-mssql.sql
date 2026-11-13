
-- Gather Azure SQL Database
-- Initial schema for a new database
-- Existing tables and data are never deleted.

SET XACT_ABORT ON;

-- Verify the target database
IF DB_NAME() <> N'gatherdb'
BEGIN
    THROW 51000,
        N'Wrong database: select gatherdb before initialization.',
        1;
END;

-- Prevent reinitialization
IF EXISTS (
    SELECT 1
    FROM sys.tables
    WHERE schema_id = SCHEMA_ID(N'dbo')
      AND name IN (
          N'users',
          N'events',
          N'bookings',
          N'payments',
          N'notifications'
      )
)
BEGIN
    THROW 51001,
        N'Gather tables already exist. Use versioned migrations.',
        1;
END;

BEGIN TRANSACTION;

-- ============================================
-- Users
-- ============================================

CREATE TABLE users (
    id UNIQUEIDENTIFIER PRIMARY KEY,
    name NVARCHAR(255) NOT NULL,
    email NVARCHAR(255) NOT NULL UNIQUE,
    password_hash NVARCHAR(255) NOT NULL,
    security_question NVARCHAR(255) NOT NULL,
    security_answer_hash NVARCHAR(255) NOT NULL,
    created_at DATETIME NOT NULL DEFAULT GETUTCDATE(),
    deleted_at DATETIME,
    origin_cloud NVARCHAR(10) NOT NULL DEFAULT 'azure'
);

-- ============================================
-- Events
-- ============================================

CREATE TABLE events (
    id UNIQUEIDENTIFIER PRIMARY KEY,
    user_id UNIQUEIDENTIFIER NOT NULL,
    title NVARCHAR(255) NOT NULL,
    event_date DATETIME NOT NULL,
    location NVARCHAR(255) NOT NULL,
    capacity INT NOT NULL DEFAULT 0,
    price DECIMAL(10, 2) NOT NULL DEFAULT 0,
    cancelled_at DATETIME,
    origin_cloud NVARCHAR(10) NOT NULL DEFAULT 'azure',

    CONSTRAINT FK_events_users
        FOREIGN KEY (user_id)
        REFERENCES users(id)
);

-- ============================================
-- Bookings
-- ============================================

CREATE TABLE bookings (
    id UNIQUEIDENTIFIER PRIMARY KEY,
    user_id UNIQUEIDENTIFIER NOT NULL,
    event_id UNIQUEIDENTIFIER NOT NULL,
    attendee_name NVARCHAR(255) NOT NULL,
    attendee_email NVARCHAR(255) NOT NULL,
    cancelled_at DATETIME,
    created_at DATETIME NOT NULL DEFAULT GETUTCDATE(),
    origin_cloud NVARCHAR(10) NOT NULL DEFAULT 'azure',

    CONSTRAINT FK_bookings_events
        FOREIGN KEY (event_id)
        REFERENCES events(id),

    CONSTRAINT FK_bookings_users
        FOREIGN KEY (user_id)
        REFERENCES users(id)
);

-- ============================================
-- Payments
-- ============================================

CREATE TABLE payments (
    id UNIQUEIDENTIFIER PRIMARY KEY,
    booking_id UNIQUEIDENTIFIER NOT NULL,
    amount DECIMAL(10, 2) NOT NULL,
    currency NVARCHAR(3) NOT NULL DEFAULT 'USD',
    card_last4 NVARCHAR(4) NOT NULL,
    status NVARCHAR(20) NOT NULL,
    created_at DATETIME NOT NULL DEFAULT GETUTCDATE(),
    origin_cloud NVARCHAR(10) NOT NULL DEFAULT 'azure',

    CONSTRAINT FK_payments_bookings
        FOREIGN KEY (booking_id)
        REFERENCES bookings(id)
);

-- ============================================
-- Notifications
-- ============================================

CREATE TABLE notifications (
    id UNIQUEIDENTIFIER PRIMARY KEY,
    recipient_email NVARCHAR(255) NOT NULL,
    subject NVARCHAR(255) NOT NULL,
    body NVARCHAR(MAX) NOT NULL,
    related_booking_id UNIQUEIDENTIFIER,
    status NVARCHAR(20) NOT NULL DEFAULT 'sent',
    created_at DATETIME NOT NULL DEFAULT GETUTCDATE(),
    origin_cloud NVARCHAR(10) NOT NULL DEFAULT 'azure'
);

COMMIT TRANSACTION;

-- ============================================
-- Verify tables
-- ============================================

SELECT name AS created_table
FROM sys.tables
WHERE schema_id = SCHEMA_ID(N'dbo')
  AND name IN (
      N'users',
      N'events',
      N'bookings',
      N'payments',
      N'notifications'
  )
ORDER BY name;

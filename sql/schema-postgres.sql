-- Gather AWS PostgreSQL first-time initialization (from schema-postgres.sql)
-- For a NEW EMPTY database only. Does NOT drop data.
-- Run in psql; all table creations are one transaction.
-- Do not use this script as an ongoing schema migration mechanism.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path TO public;

DO $$
BEGIN
  IF to_regclass('public.users') IS NOT NULL
     OR to_regclass('public.events') IS NOT NULL
     OR to_regclass('public.bookings') IS NOT NULL
     OR to_regclass('public.payments') IS NOT NULL
     OR to_regclass('public.notifications') IS NOT NULL THEN
    RAISE EXCEPTION 'Gather tables already exist: refusing to reinitialize';
  END IF;
END;
$$;

-- UUIDs instead of SERIAL - two clouds writing independently would
-- eventually generate the same auto-increment ID for different rows.


CREATE TABLE users (
  id UUID PRIMARY KEY,
  name VARCHAR(255) NOT NULL,
  email VARCHAR(255) NOT NULL UNIQUE,
  password_hash VARCHAR(255) NOT NULL,
  security_question VARCHAR(255) NOT NULL,
  security_answer_hash VARCHAR(255) NOT NULL,
  created_at TIMESTAMP NOT NULL DEFAULT NOW(),
  deleted_at TIMESTAMP,
  origin_cloud VARCHAR(10) NOT NULL DEFAULT 'aws'
);

-- cancelled_at is a soft delete: hard-deleting an event with bookings
-- against it would violate the foreign keys, and a cancellation is then
-- just another field to replicate.
CREATE TABLE events (
  id UUID PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES users(id),
  title VARCHAR(255) NOT NULL,
  event_date TIMESTAMP NOT NULL,
  location VARCHAR(255) NOT NULL,
  capacity INTEGER NOT NULL DEFAULT 0,
  price NUMERIC(10, 2) NOT NULL DEFAULT 0,
  cancelled_at TIMESTAMP,
  origin_cloud VARCHAR(10) NOT NULL DEFAULT 'aws'
);

CREATE TABLE bookings (
  id UUID PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES users(id),
  event_id UUID NOT NULL REFERENCES events(id),
  attendee_name VARCHAR(255) NOT NULL,
  attendee_email VARCHAR(255) NOT NULL,
  cancelled_at TIMESTAMP,
  created_at TIMESTAMP NOT NULL DEFAULT NOW(),
  origin_cloud VARCHAR(10) NOT NULL DEFAULT 'aws'
);

CREATE TABLE payments (
  id UUID PRIMARY KEY,
  booking_id UUID NOT NULL REFERENCES bookings(id),
  amount NUMERIC(10, 2) NOT NULL,
  currency VARCHAR(3) NOT NULL DEFAULT 'USD',
  card_last4 VARCHAR(4) NOT NULL,
  status VARCHAR(20) NOT NULL,
  created_at TIMESTAMP NOT NULL DEFAULT NOW(),
  origin_cloud VARCHAR(10) NOT NULL DEFAULT 'aws'
);

-- activity log shown on the account page. not replicated - it records what
-- happened on this cloud, it isn't shared state.
CREATE TABLE notifications (
  id UUID PRIMARY KEY,
  recipient_email VARCHAR(255) NOT NULL,
  subject VARCHAR(255) NOT NULL,
  body TEXT NOT NULL,
  related_booking_id UUID REFERENCES bookings(id),
  status VARCHAR(20) NOT NULL DEFAULT 'sent',
  created_at TIMESTAMP NOT NULL DEFAULT NOW(),
  origin_cloud VARCHAR(10) NOT NULL DEFAULT 'aws'
);

COMMIT;

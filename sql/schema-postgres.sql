-- Initialize a new, empty Gather database with psql in one transaction.
-- Refuses existing Gather tables; use migrations for an existing database.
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

-- UUIDs avoid collisions between independent cloud writers.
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

-- Replicate cancellations without breaking booking foreign keys.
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

-- Account activity is local to each cloud and is not replicated.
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

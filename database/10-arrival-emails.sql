-- ==========================================================================
-- 10-arrival-emails.sql
-- Send the private /arrival/{token} link 48 hours before check-in.
--
-- HOW IT WORKS
--   queue_arrival_emails() finds confirmed reservations whose arrival moment
--   (check-in date + the property's house_rules.checkIn.start, Pacific time)
--   is 48 hours away or less, and INSERTs one outbound_emails row for each.
--   scripts/send-email.mjs calls it on every loop (every 30 seconds) when
--   ARRIVAL_EMAILS_ENABLED=true, then drains the outbox as usual. Nothing in
--   here sends mail; it only queues.
--
--   Two kinds:
--     arrival_details       to the guest, when we hold a real address for them.
--     owner_arrival_manual  to the owner (site_config.contact_email), when we
--                           do not: Airbnb and Vrbo guests have no address on
--                           file, or only a platform relay that strips links.
--                           The mail carries the link to paste into the
--                           platform's message thread.
--
-- ONCE PER RESERVATION
--   outbound_emails.reservation_id plus a unique index on
--   (reservation_id, kind) makes queueing idempotent: re-running the function
--   every 30 seconds queues each reservation once, ever. To send again (say
--   after rotating the token), delete that reservation's row or set it back to
--   'queued'.
--
-- WINDOW
--   now() >= arrival - 48h AND now() < arrival. A booking made inside the
--   window is mailed straight away; one whose arrival has passed is not.
--   Only status 'confirmed', never calendar blocks.
--
-- Additive and idempotent. Apply with:
--   docker exec -i wcl-database psql -U wolfcreek -d wolfcreek < database\10-arrival-emails.sql
-- ==========================================================================

BEGIN;

ALTER TABLE outbound_emails DROP CONSTRAINT IF EXISTS outbound_emails_kind_check;
ALTER TABLE outbound_emails ADD CONSTRAINT outbound_emails_kind_check
    CHECK (kind IN ('request_received', 'request_waitlisted', 'owner_new_request',
                    'dates_available', 'promotion', 'contact_message',
                    'arrival_details', 'owner_arrival_manual'));

ALTER TABLE outbound_emails
    ADD COLUMN IF NOT EXISTS reservation_id UUID REFERENCES reservations(id);

CREATE UNIQUE INDEX IF NOT EXISTS idx_outbound_emails_reservation_kind
    ON outbound_emails (reservation_id, kind)
 WHERE reservation_id IS NOT NULL;

-- The arrival moment for a reservation, as a real instant. house_rules
-- carries check-in as text ("3:00 PM"); anything that is not a clock time
-- ("Flexible", missing) falls back to 15:00.
CREATE OR REPLACE FUNCTION reservation_arrival_at(_check_in DATE, _house_rules JSONB)
RETURNS TIMESTAMPTZ AS $$
  SELECT (_check_in + CASE
            WHEN _house_rules->'checkIn'->>'start' ~* '^\s*\d{1,2}(:\d{2})?\s*(am|pm)?\s*$'
            THEN (_house_rules->'checkIn'->>'start')::time
            ELSE time '15:00'
          END) AT TIME ZONE 'America/Los_Angeles';
$$ LANGUAGE sql STABLE;

-- Queues what is due and returns how many rows it queued.
CREATE OR REPLACE FUNCTION queue_arrival_emails(_lead INTERVAL DEFAULT interval '48 hours')
RETURNS INTEGER AS $$
DECLARE
  _owner TEXT;
  _n     INTEGER;
BEGIN
  SELECT coalesce(nullif(contact_email, ''), 'wolfcreeklodge@outlook.com')
    INTO _owner FROM site_config WHERE id = 1;
  _owner := coalesce(_owner, 'wolfcreeklodge@outlook.com');

  WITH due AS (
    SELECT r.id, r.guest_id, r.check_in, r.check_out, r.num_guests,
           r.booking_channel, r.channel_conf_code, r.arrival_token,
           p.title AS property_title,
           coalesce(p.house_rules->'checkIn'->>'start', '3:00 PM') AS check_in_time,
           p.house_rules->>'checkOut' AS check_out_time,
           g.first_name, g.last_name,
           nullif(trim(g.email), '') AS email
      FROM reservations r
      JOIN properties p ON p.id = r.property_id
      LEFT JOIN guests g ON g.id = r.guest_id AND g.deleted_at IS NULL
     WHERE r.status = 'confirmed'
       AND NOT r.is_calendar_block
       AND r.arrival_token IS NOT NULL
       AND now() >= reservation_arrival_at(r.check_in, p.house_rules) - _lead
       AND now() <  reservation_arrival_at(r.check_in, p.house_rules)
  ), routed AS (
    SELECT due.*,
           -- A platform relay address is not a way to deliver a link.
           (email IS NOT NULL
            AND email ~ '@'
            AND email !~* '@([a-z0-9-]+\.)*(airbnb|vrbo|homeaway|booking)\.com$') AS mailable
      FROM due
  ), ins AS (
    INSERT INTO outbound_emails (kind, to_email, guest_id, reservation_id, payload)
    SELECT CASE WHEN mailable THEN 'arrival_details' ELSE 'owner_arrival_manual' END,
           CASE WHEN mailable THEN email ELSE _owner END,
           guest_id,
           id,
           jsonb_build_object(
             'propertyTitle', property_title,
             'checkIn',       to_char(check_in, 'YYYY-MM-DD'),
             'checkOut',      to_char(check_out, 'YYYY-MM-DD'),
             'nights',        check_out - check_in,
             'numGuests',     num_guests,
             'checkInTime',   check_in_time,
             'checkOutTime',  check_out_time,
             'arrivalToken',  arrival_token,
             'guestName',     trim(coalesce(first_name, '') || ' ' || coalesce(last_name, '')),
             'channel',       booking_channel,
             'channelCode',   channel_conf_code,
             'hasRelayOnly',  (email IS NOT NULL AND NOT mailable)
           )
      FROM routed
    ON CONFLICT (reservation_id, kind) WHERE reservation_id IS NOT NULL DO NOTHING
    RETURNING 1
  )
  SELECT count(*) INTO _n FROM ins;
  RETURN _n;
END;
$$ LANGUAGE plpgsql;

COMMIT;

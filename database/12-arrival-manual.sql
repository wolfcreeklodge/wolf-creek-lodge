-- ==========================================================================
-- 12-arrival-manual.sql
-- Arrival emails become a manual step; a reminder goes out 72 hours ahead.
--
-- Replaces the automatic guest mailing from 10-arrival-emails.sql (which
-- was never switched on). Now:
--
--   * The CRM reservation page has a "Send arrival email" button. It queues
--     an arrival_details row for that reservation. Pressing it again sends
--     again (the CRM asks first), so arrival_details is no longer limited to
--     one per reservation.
--
--   * queue_arrival_reminders(_to) queues ONE owner_arrival_reminder per
--     confirmed reservation, to _to, once its arrival is 72 hours away or
--     less. The reminder says whether the guest can be emailed (press the
--     button) or not (it carries the link to paste into Airbnb/Vrbo).
--     scripts/send-email.mjs calls it every loop with ARRIVAL_REMINDER_TO;
--     an empty ARRIVAL_REMINDER_TO means no reminders.
--
-- Additive except for dropping queue_arrival_emails() and the old unique
-- index, both of which only migration 10 used. Idempotent. Apply with
--   docker exec -i wcl-database psql -U wolfcreek -d wolfcreek < database\12-arrival-manual.sql
-- ==========================================================================

BEGIN;

ALTER TABLE outbound_emails DROP CONSTRAINT IF EXISTS outbound_emails_kind_check;
ALTER TABLE outbound_emails ADD CONSTRAINT outbound_emails_kind_check
    CHECK (kind IN ('request_received', 'request_waitlisted', 'owner_new_request',
                    'dates_available', 'promotion', 'contact_message',
                    'arrival_details', 'owner_arrival_manual', 'owner_arrival_reminder'));

DROP FUNCTION IF EXISTS queue_arrival_emails(INTERVAL);
DROP INDEX IF EXISTS idx_outbound_emails_reservation_kind;

-- Once per reservation for the reminder only.
CREATE UNIQUE INDEX IF NOT EXISTS idx_outbound_emails_arrival_reminder
    ON outbound_emails (reservation_id)
 WHERE kind = 'owner_arrival_reminder';

CREATE INDEX IF NOT EXISTS idx_outbound_emails_reservation
    ON outbound_emails (reservation_id)
 WHERE reservation_id IS NOT NULL;

-- True when a guest address can carry the arrival link. Platform relays
-- (Airbnb, Vrbo, HomeAway, Booking.com) strip links, so they do not count.
-- One definition, used by the reminder and by the CRM button.
CREATE OR REPLACE FUNCTION arrival_email_mailable(_email TEXT)
RETURNS BOOLEAN AS $$
  SELECT coalesce(trim(_email), '') ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'
     AND trim(_email) !~* '@([a-z0-9-]+\.)*(airbnb|vrbo|homeaway|booking)\.com$';
$$ LANGUAGE sql IMMUTABLE;

-- The payload both arrival_details and the reminder render from.
CREATE OR REPLACE FUNCTION arrival_payload(_reservation_id UUID)
RETURNS JSONB AS $$
  SELECT jsonb_build_object(
           'reservationId', r.id,
           'propertyTitle', p.title,
           'checkIn',       to_char(r.check_in, 'YYYY-MM-DD'),
           'checkOut',      to_char(r.check_out, 'YYYY-MM-DD'),
           'nights',        r.check_out - r.check_in,
           'numGuests',     r.num_guests,
           'checkInTime',   coalesce(p.house_rules->'checkIn'->>'start', '3:00 PM'),
           'checkOutTime',  p.house_rules->>'checkOut',
           'arrivalToken',  r.arrival_token,
           'firstName',     g.first_name,
           'guestName',     trim(coalesce(g.first_name, '') || ' ' || coalesce(g.last_name, '')),
           'channel',       r.booking_channel,
           'channelCode',   r.channel_conf_code,
           'mailable',      arrival_email_mailable(g.email),
           'hasRelayOnly',  (nullif(trim(g.email), '') IS NOT NULL AND NOT arrival_email_mailable(g.email))
         )
    FROM reservations r
    JOIN properties p ON p.id = r.property_id
    LEFT JOIN guests g ON g.id = r.guest_id
   WHERE r.id = _reservation_id;
$$ LANGUAGE sql STABLE;

-- Queues what is due and returns how many reminders it queued.
CREATE OR REPLACE FUNCTION queue_arrival_reminders(_to TEXT, _lead INTERVAL DEFAULT interval '72 hours')
RETURNS INTEGER AS $$
DECLARE
  _n INTEGER;
BEGIN
  IF coalesce(trim(_to), '') = '' THEN
    RETURN 0;
  END IF;

  WITH ins AS (
    INSERT INTO outbound_emails (kind, to_email, reservation_id, payload)
    SELECT 'owner_arrival_reminder', trim(_to), r.id, arrival_payload(r.id)
      FROM reservations r
      JOIN properties p ON p.id = r.property_id
     WHERE r.status = 'confirmed'
       AND NOT r.is_calendar_block
       AND r.arrival_token IS NOT NULL
       AND now() >= reservation_arrival_at(r.check_in, p.house_rules) - _lead
       AND now() <  reservation_arrival_at(r.check_in, p.house_rules)
    ON CONFLICT (reservation_id) WHERE kind = 'owner_arrival_reminder' DO NOTHING
    RETURNING 1
  )
  SELECT count(*) INTO _n FROM ins;
  RETURN _n;
END;
$$ LANGUAGE plpgsql;

COMMIT;

-- ==========================================================================
-- 13-christmas-gap-2026.sql
-- Last-minute rate and minimum stay for an orphaned Christmas window.
--
-- WHY THIS EXISTS
--   A cancellation on 2026-12-13 left the House free for the nights of
--   Dec 20-25 (check-out Dec 26), seven days out. The Apartment is free for
--   the same nights, so the Retreat is sellable too. The House and the Retreat
--   are both booked from Dec 26.
--
--   Two problems with the rates as they stood:
--   1. Minimum stay. The night of Dec 25 belongs to holiday-corridor-2026,
--      which requires 4 nights, so the stays most likely to book this late --
--      Dec 23-26 and Dec 24-26 -- were refused. That rule protects long
--      holiday bookings from being broken up, but the nights after Dec 26 are
--      already sold, so here it protects nothing.
--   2. Price. Set months ago for planned demand, not for a week a week away.
--
--   This season outranks both (priority 60 > 50 > 20) for those six nights
--   only, sets a 2-night minimum, and takes 15% off the House and the Retreat
--   on the owner's instruction. The Apartment keeps its existing rates: it
--   needs a row here only because resolve_nightly_rate falls back to flat
--   pricing for any property without one in the active season.
--
--   Rates are base (Airbnb parity); the site adds DIRECT_MARKUP as usual. The
--   same numbers must be set by hand on Airbnb and Vrbo.
--
--   Weekday/weekend mapping: the only weekend night in the window is Fri Dec
--   25, so weekend_rate carries the discounted holiday rate and weekday_rate
--   the discounted pre-Christmas rate.
--
--   House:   749 -> 637 (Dec 20-24), 1095 -> 931 (Dec 25)
--   Retreat: 890 -> 757 (Dec 20-24), 1411 -> 1199 (Dec 25)
--   Apartment unchanged: 229 (Dec 20-24), 345 (Dec 25)
--
--   Rollback: DELETE FROM property_rates WHERE season_id='christmas-gap-2026';
--             DELETE FROM rate_seasons   WHERE id='christmas-gap-2026';
--   After Dec 26 it is inert and can be left in place as a record.
--
-- IDEMPOTENT: safe to run more than once.
-- ==========================================================================

BEGIN;

INSERT INTO rate_seasons
    (id, label, tier, starts_on, ends_on, priority, min_nights, min_nights_on_arrival, notes)
VALUES
    ('christmas-gap-2026', 'Christmas Week, Just Opened', 'holiday',
     '2026-12-20', '2026-12-25', 60, 2, NULL,
     'Opened by a cancellation on 2026-12-13. 15% off the House and the Retreat, 2-night minimum. Nights after Dec 26 already sold.')
ON CONFLICT (id) DO UPDATE SET
    label      = EXCLUDED.label,
    tier       = EXCLUDED.tier,
    starts_on  = EXCLUDED.starts_on,
    ends_on    = EXCLUDED.ends_on,
    priority   = EXCLUDED.priority,
    min_nights = EXCLUDED.min_nights,
    min_nights_on_arrival = EXCLUDED.min_nights_on_arrival,
    notes      = EXCLUDED.notes;

INSERT INTO property_rates (property_id, season_id, weekday_rate, weekend_rate, min_nights)
VALUES
    ('wolf-creek-lodge',         'christmas-gap-2026',  637,  931, NULL),
    ('wolf-creek-retreat-combo', 'christmas-gap-2026',  757, 1199, NULL),
    ('wolf-creek-apartment',     'christmas-gap-2026',  229,  345, NULL)
ON CONFLICT (property_id, season_id) DO UPDATE SET
    weekday_rate = EXCLUDED.weekday_rate,
    weekend_rate = EXCLUDED.weekend_rate,
    min_nights   = EXCLUDED.min_nights;

COMMIT;

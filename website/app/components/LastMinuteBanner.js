import Link from 'next/link';
import { checkStay, todayPacific } from '../../lib/booking.js';

// ---------------------------------------------------------------------------
// Last-minute opening banner for the home page.
//
// Driven by live data, not by hand: each offer is checked with the same
// checkStay() the request form uses, so the price shown is the price quoted
// and an offer drops out by itself the moment its dates are taken. Once every
// offer is gone, or its check-in date arrives, the banner renders nothing,
// so leaving it mounted after the window closes is harmless.
//
// To run another one, change OPENING. The discount itself lives in the rate
// calendar (see database/13-christmas-gap-2026.sql), not here.
// ---------------------------------------------------------------------------
const OPENING = {
  label: 'Christmas week just opened',
  checkIn: '2026-12-20',
  checkOut: '2026-12-26',
  note: '15% off, and stays from two nights -- arrive on Christmas Eve if you like.',
  offers: [
    { propertyId: 'wolf-creek-lodge', name: 'The House', sleeps: 9 },
    { propertyId: 'wolf-creek-retreat-combo', name: 'The Retreat (both units)', sleeps: 10 },
  ],
};

function fmt(iso) {
  const [y, m, d] = iso.split('-').map(Number);
  return new Date(Date.UTC(y, m - 1, d)).toLocaleDateString('en-US', {
    month: 'short', day: 'numeric', timeZone: 'UTC',
  });
}

export default async function LastMinuteBanner() {
  if (todayPacific() >= OPENING.checkIn) return null;

  const results = await Promise.all(
    OPENING.offers.map(async (o) => {
      try {
        const r = await checkStay({
          propertyId: o.propertyId,
          checkIn: OPENING.checkIn,
          checkOut: OPENING.checkOut,
        });
        return r && r.available ? { ...o, total: r.quote?.displayTotal } : null;
      } catch {
        return null;
      }
    })
  );
  const open = results.filter(Boolean);
  if (open.length === 0) return null;

  const qs = `?checkIn=${OPENING.checkIn}&checkOut=${OPENING.checkOut}`;

  return (
    <section className="lastminute" aria-label={OPENING.label}>
      <div className="container lastminute-inner">
        <div>
          <p className="section-label">{OPENING.label}</p>
          <h2 className="lastminute-title">
            {fmt(OPENING.checkIn)} &ndash; {fmt(OPENING.checkOut)}, on the trail for Christmas
          </h2>
          <p className="lastminute-note">{OPENING.note}</p>
        </div>
        <div className="lastminute-offers">
          {open.map((o) => (
            <Link
              key={o.propertyId}
              href={`/listings/${o.propertyId}${qs}#request-dates`}
              className="lastminute-offer"
              data-umami-event="check-dates"
              data-umami-event-placement="lastminute-banner"
            >
              <span className="lastminute-offer__name">{o.name}</span>
              <span className="lastminute-offer__meta">
                Sleeps {o.sleeps}
                {o.total ? <> &middot; ${o.total.toLocaleString('en-US')} for all six nights, before tax</> : null}
              </span>
              <span className="lastminute-offer__cta">Check these dates &rarr;</span>
            </Link>
          ))}
        </div>
      </div>
    </section>
  );
}

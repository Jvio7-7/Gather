'use client';

import { Suspense, useEffect, useState } from 'react';
import { useRouter, useSearchParams } from 'next/navigation';
import { API_BASE_URL, useAuth } from '@/lib/auth-context';

interface EventRecord {
  id: string;
  title: string;
  event_date: string;
  location: string;
  capacity: number;
  price: number;
  booking_count: number;
}

function BookForm() {
  const router = useRouter();
  const searchParams = useSearchParams();
  const eventId = searchParams.get('eventId') || '';
  const { user, token, loading: authLoading } = useAuth();

  const [event, setEvent] = useState<EventRecord | null>(null);
  const [eventLoading, setEventLoading] = useState(true);
  const [eventError, setEventError] = useState('');
  const [reloadKey, setReloadKey] = useState(0);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(false);
  const selectedEvent = event?.id === eventId ? event : null;
  const full = selectedEvent ? selectedEvent.booking_count >= selectedEvent.capacity : false;

  useEffect(() => {
    if (!authLoading && !user) {
      router.push('/login');
    }
  }, [authLoading, user, router]);

  useEffect(() => {
    setEvent(null);
    setEventLoading(true);
    setEventError('');
    setError('');
    if (!API_BASE_URL || !eventId) {
      setEventError(!eventId
        ? 'No event selected. Head back to the events page and choose an event.'
        : 'Booking is temporarily unavailable. Please try again later.');
      setEventLoading(false);
      return;
    }

    const controller = new AbortController();
    async function loadEvent() {
      try {
        const res = await fetch(`${API_BASE_URL}/events`, { signal: controller.signal });
        if (!res.ok) throw new Error('Could not load event details.');
        const data = await res.json();
        if (controller.signal.aborted) return;
        if (!Array.isArray(data)) throw new Error('Invalid events response.');
        const found = data.find((candidate: EventRecord) => candidate?.id === eventId);
        if (!found) {
          setEventError('This event is no longer available. Please choose another event.');
          return;
        }

        const values = [found.price, found.capacity, found.booking_count];
        if (values.some((value) => (
          (typeof value !== 'number' && typeof value !== 'string')
          || String(value).trim() === ''
          || !Number.isFinite(Number(value))
        ))) {
          throw new Error('Invalid event details.');
        }
        const price = Number(found.price);
        const capacity = Number(found.capacity);
        const bookingCount = Number(found.booking_count);
        if (price < 0 || capacity < 1 || bookingCount < 0) throw new Error('Invalid event details.');
        setEvent({ ...found, price, capacity, booking_count: bookingCount });
      } catch {
        if (!controller.signal.aborted) {
          setEventError('Could not load this event. Please try again.');
        }
      } finally {
        if (!controller.signal.aborted) setEventLoading(false);
      }
    }
    void loadEvent();
    return () => controller.abort();
  }, [eventId, reloadKey]);

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (loading) return;
    setError('');

    if (!API_BASE_URL) {
      setError('Booking is temporarily unavailable. Please try again later.');
      return;
    }
    if (!eventId) {
      setError('No event selected - head back and pick one from the events page.');
      return;
    }
    if (!token || !user) {
      setError('You need to be logged in to book a spot.');
      return;
    }
    if (eventLoading || !selectedEvent) {
      setError(eventLoading ? 'Please wait for the event details to load.' : 'Load an available event before booking.');
      return;
    }
    if (full) {
      setError('This event is full.');
      return;
    }

    setLoading(true);
    try {
      const res = await fetch(`${API_BASE_URL}/bookings`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
        body: JSON.stringify({
          eventId,
          attendeeName: user.name,
          attendeeEmail: user.email,
        }),
      });
      const data = await res.json();
      if (!res.ok) {
        setError(data.error || 'Something went wrong. Try again.');
        return;
      }
      if (typeof data?.id !== 'string' || !data.id) {
        setError('Your booking was submitted, but its confirmation could not be read. Check your account before trying again.');
        return;
      }
      // free events skip the payment step entirely - nothing to charge
      if (selectedEvent.price > 0) {
        router.push(`/payment?bookingId=${encodeURIComponent(data.id)}&amount=${selectedEvent.price}`);
      } else {
        router.push('/account');
      }
    } catch (err) {
      setError('Network error - check your connection and try again.');
    } finally {
      setLoading(false);
    }
  }

  if (authLoading || !user) {
    return <div className="shellNarrow" />;
  }

  return (
    <div className="shellNarrow">
      <form className="card" onSubmit={handleSubmit}>
        <h1 className="formTitle">Book your spot</h1>
        <p className="formSub">A couple of details and you&apos;re in.</p>

        {eventLoading && <p className="fieldHint" role="status">Loading event details...</p>}
        {eventError && (
          <div className="alert alertError" role="alert">
            {eventError}
            {API_BASE_URL && eventId && (
              <button className="linkQuiet" type="button" onClick={() => setReloadKey((value) => value + 1)} style={{ display: 'block', marginTop: 8 }}>
                Try again
              </button>
            )}
          </div>
        )}

        {selectedEvent && (
          <div className="summaryBox">
            <p className="summaryLabel">Booking for</p>
            <p className="summaryValue">{selectedEvent.title}</p>
            <p className="fieldHint" style={{ marginTop: 6 }}>
              {selectedEvent.booking_count} / {selectedEvent.capacity} spots taken &middot;{' '}
              {selectedEvent.price > 0 ? `$${selectedEvent.price.toFixed(2)}` : 'Free'}
            </p>
          </div>
        )}

        {error && <div className="alert alertError">{error}</div>}
        {full && <div className="alert alertError">This event is full.</div>}

        {/* name/email come from the logged-in account and aren't
            editable here on purpose - a booking should always reflect
            who actually made it */}
        <div className="field">
          <label>Your name</label>
          <div className="summaryBox" style={{ marginBottom: 0 }}>
            {user.name}
          </div>
        </div>

        <div className="field">
          <label>Email</label>
          <div className="summaryBox" style={{ marginBottom: 0 }}>
            {user.email}
          </div>
        </div>

        <button className="btn btnPrimary btnFull" type="submit" disabled={loading || eventLoading || !selectedEvent || full} style={{ marginTop: 18 }}>
          {loading ? 'Booking...' : eventLoading ? 'Loading event...' : full ? 'Event full' : 'Confirm booking'}
        </button>
      </form>
    </div>
  );
}

export default function BookPage() {
  return (
    <Suspense fallback={<div className="shellNarrow" />}>
      <BookForm />
    </Suspense>
  );
}

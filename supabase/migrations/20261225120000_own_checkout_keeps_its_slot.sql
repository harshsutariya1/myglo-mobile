-- A client's own unpaid checkout no longer hides the time it holds from them.
--
-- Paying by card creates the booking first (awaiting_payment), which holds
-- the slot while the client pays. That also moved the provider's
-- availability, so the client's app fetched the times again, found its own
-- time gone and told them it was "no longer available", whichever time they
-- picked.
--
-- create_booking already closes the caller's unfinished checkouts before it
-- checks the slot, so such a hold never stops them booking that time. The
-- times they are shown now say the same. Everyone else still sees the slot
-- as taken, and bookings_no_overlap still guards the table itself.
--
-- Only the bookings condition changes (the b.client_id line).

CREATE OR REPLACE FUNCTION private.available_slots(
    p_provider_id      uuid,
    p_duration_minutes integer,
    p_from             date,
    p_to               date)
RETURNS TABLE (slot_start timestamptz)
LANGUAGE sql
STABLE
SET search_path TO ''
AS $function$
    WITH settings AS (
        SELECT s.time_zone,
               s.slot_interval_minutes,
               s.buffer_minutes,
               now() + make_interval(mins => s.min_notice_minutes) AS earliest,
               -- Start of the first local day past the booking window.
               (((now() AT TIME ZONE s.time_zone)::date + s.max_advance_days + 1)::timestamp
                   AT TIME ZONE s.time_zone) AS latest
        FROM public.provider_booking_settings s
        WHERE s.provider_id = p_provider_id
          AND s.accepts_bookings AND NOT private.is_unlisted(s.provider_id)
    ),
    windows AS (
        SELECT st.*,
               (d.local_day::date + h.opens_at) AT TIME ZONE st.time_zone AS window_start,
               (d.local_day::date + h.closes_at) AT TIME ZONE st.time_zone AS window_end
        FROM settings st
        CROSS JOIN generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') AS d(local_day)
        JOIN public.provider_working_hours h
          ON h.provider_id = p_provider_id
         AND h.weekday = extract(isodow FROM d.local_day)::smallint
    ),
    candidates AS (
        SELECT w.earliest,
               w.latest,
               w.buffer_minutes,
               c.slot_start
        FROM windows w
        CROSS JOIN LATERAL generate_series(
            w.window_start,
            w.window_end - make_interval(mins => p_duration_minutes),
            make_interval(mins => w.slot_interval_minutes)
        ) AS c(slot_start)
    )
    SELECT c.slot_start
    FROM candidates c
    WHERE c.slot_start >= c.earliest
      AND c.slot_start < c.latest
      AND NOT EXISTS (
          SELECT 1
          FROM public.bookings b
          WHERE b.provider_id = p_provider_id
            AND b.status IN ('awaiting_payment', 'pending', 'confirmed')
            -- The caller's own unpaid checkout doesn't block them.
            AND (b.status <> 'awaiting_payment' OR b.client_id IS DISTINCT FROM (SELECT auth.uid()))
            AND tstzrange(b.starts_at, b.blocked_until, '[)')
                && tstzrange(c.slot_start, c.slot_start + make_interval(mins => p_duration_minutes + c.buffer_minutes), '[)')
      )
      AND NOT EXISTS (
          SELECT 1
          FROM public.provider_time_off t
          WHERE t.provider_id = p_provider_id
            AND tstzrange(t.starts_at, t.ends_at, '[)')
                && tstzrange(c.slot_start, c.slot_start + make_interval(mins => p_duration_minutes), '[)')
      )
    ORDER BY c.slot_start;
$function$;

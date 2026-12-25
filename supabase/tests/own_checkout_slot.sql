-- Checks for 20261225120000_own_checkout_keeps_its_slot: an unpaid checkout
-- hides its time from everyone but the client who is paying for it.
--
-- Run inside a transaction that is rolled back (see supabase/tests/jobs.sql).
-- Needs two clients and a provider with services, working hours and a studio
-- address (the seed data has them).

CREATE FUNCTION pg_temp.act_as(p_uid uuid)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('request.jwt.claims', jsonb_build_object(
        'sub', p_uid, 'role', 'authenticated', 'aal', 'aal1')::text, true);
    PERFORM set_config('role', 'authenticated', true);
END;
$$;

CREATE FUNCTION pg_temp.as_owner()
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('role', 'postgres', true);
    PERFORM set_config('request.jwt.claims', '', true);
END;
$$;

-- Whether p_uid is offered p_slot.
CREATE FUNCTION pg_temp.sees(p_uid uuid, p_provider uuid, p_service uuid, p_slot timestamptz)
RETURNS boolean LANGUAGE plpgsql AS $$
DECLARE
    v_day  date := (p_slot AT TIME ZONE 'Australia/Brisbane')::date;
    v_sees boolean;
BEGIN
    PERFORM pg_temp.act_as(p_uid);
    v_sees := EXISTS (SELECT 1 FROM public.get_available_slots(p_provider, ARRAY[p_service], v_day, v_day) s
                      WHERE s.starts_at = p_slot);
    PERFORM pg_temp.as_owner();
    RETURN v_sees;
END;
$$;

DO $test$
DECLARE
    v_provider uuid;
    v_client   uuid;
    v_rival    uuid;
    v_service  uuid;
    v_price    integer;
    v_duration integer;
    v_slot     timestamptz;
    v_first    public.bookings;
    v_second   public.bookings;
    v_today    date := (now() AT TIME ZONE 'Australia/Brisbane')::date;
BEGIN
    SELECT p.id INTO v_provider
    FROM public.profiles p
    JOIN public.provider_booking_settings s ON s.provider_id = p.id
    WHERE p.role = 'provider' AND s.accepts_bookings AND s.offers_studio AND p.address_text IS NOT NULL
      AND NOT private.is_unlisted(p.id)
      AND NOT EXISTS (SELECT 1 FROM private.provider_payout_accounts a WHERE a.provider_id = p.id)
      AND EXISTS (SELECT 1 FROM public.provider_working_hours h WHERE h.provider_id = p.id)
      AND EXISTS (SELECT 1 FROM public.services sv WHERE sv.provider_id = p.id AND sv.price > 0)
    ORDER BY (SELECT count(*) FROM public.provider_working_hours h WHERE h.provider_id = p.id) DESC, p.id
    LIMIT 1;
    SELECT p.id INTO v_client FROM public.profiles p
    WHERE p.role = 'customer'
      AND NOT EXISTS (SELECT 1 FROM public.bookings b WHERE b.client_id = p.id AND b.status IN ('awaiting_payment', 'pending', 'confirmed'))
    ORDER BY p.created_at LIMIT 1;
    SELECT p.id INTO v_rival FROM public.profiles p
    WHERE p.role = 'customer' AND p.id <> v_client
      AND NOT EXISTS (SELECT 1 FROM public.bookings b WHERE b.client_id = p.id AND b.status IN ('awaiting_payment', 'pending', 'confirmed'))
    ORDER BY p.created_at LIMIT 1;
    SELECT sv.id, round(sv.price * 100)::integer, sv.duration_minutes INTO v_service, v_price, v_duration
    FROM public.services sv
    WHERE sv.provider_id = v_provider AND sv.price > 0 AND sv.duration_minutes > 0
    ORDER BY sv.duration_minutes, sv.id LIMIT 1;
    IF v_client IS NULL OR v_rival IS NULL OR v_provider IS NULL OR v_service IS NULL THEN
        RAISE EXCEPTION 'needs two free clients and a bookable provider without a payout account';
    END IF;

    UPDATE public.provider_booking_settings
    SET requires_approval = true, accepts_cash = true, accepts_card = true, max_advance_days = 60
    WHERE provider_id = v_provider;
    PERFORM public.save_connect_account(v_provider, 'acct_TestOwnSlot1');
    PERFORM public.apply_connect_account_state('acct_TestOwnSlot1', 'active', true, '{}', '{}', NULL, NULL);

    SELECT a.slot_start INTO v_slot
    FROM private.available_slots(v_provider, v_duration, v_today + 2, v_today + 14) a
    ORDER BY a.slot_start LIMIT 1;

    -- The client's unpaid checkout: they still see the time, nobody else does.
    PERFORM pg_temp.act_as(v_client);
    v_first := public.create_booking(gen_random_uuid(), v_provider, ARRAY[v_service], v_slot, 'studio',
                                     '0412345678', v_price, 'card');
    PERFORM pg_temp.as_owner();
    IF v_first.status <> 'awaiting_payment' THEN
        RAISE EXCEPTION 'FAIL: new card booking is %', v_first.status;
    END IF;
    IF NOT pg_temp.sees(v_client, v_provider, v_service, v_slot) THEN
        RAISE EXCEPTION 'FAIL: the client''s own checkout hides their time from them';
    END IF;
    IF pg_temp.sees(v_rival, v_provider, v_service, v_slot) THEN
        RAISE EXCEPTION 'FAIL: another client is offered a time that is being paid for';
    END IF;
    BEGIN
        PERFORM pg_temp.act_as(v_rival);
        PERFORM public.create_booking(gen_random_uuid(), v_provider, ARRAY[v_service], v_slot, 'studio',
                                      '0412345679', v_price, 'cash');
        RAISE EXCEPTION 'FAIL: another client booked a time that is being paid for';
    EXCEPTION WHEN OTHERS THEN
        IF SQLERRM <> 'slot_unavailable' THEN RAISE; END IF;
    END;
    PERFORM pg_temp.as_owner();

    -- Booking the same time again replaces the unpaid checkout.
    PERFORM pg_temp.act_as(v_client);
    v_second := public.create_booking(gen_random_uuid(), v_provider, ARRAY[v_service], v_slot, 'studio',
                                      '0412345678', v_price, 'card');
    PERFORM pg_temp.as_owner();
    IF v_second.status <> 'awaiting_payment'
       OR (SELECT status FROM public.bookings WHERE id = v_first.id) <> 'checkout_expired' THEN
        RAISE EXCEPTION 'FAIL: a new attempt should replace the unpaid one';
    END IF;

    -- Once the card is held it's a real booking, and the time is gone for both.
    PERFORM public.record_payment_intent(v_second.id, 'pi_TestOwnSlot1');
    PERFORM public.apply_payment_intent_state('pi_TestOwnSlot1', 'requires_capture', v_price, 0, 0,
        'ch_TestOwnSlot1', now() + interval '7 days');
    IF (SELECT status FROM public.bookings WHERE id = v_second.id) <> 'pending' THEN
        RAISE EXCEPTION 'FAIL: a held card should make the request';
    END IF;
    IF pg_temp.sees(v_client, v_provider, v_service, v_slot) OR pg_temp.sees(v_rival, v_provider, v_service, v_slot) THEN
        RAISE EXCEPTION 'FAIL: a booked time is still offered';
    END IF;

    RAISE NOTICE 'own checkout slot: all checks passed';
END;
$test$;

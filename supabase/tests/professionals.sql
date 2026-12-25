-- Checks for professionals (20261225140000_professionals).
--
-- Run inside a transaction that is rolled back (see supabase/tests/jobs.sql).
-- Makes its own salon and clients, so it doesn't depend on any seed data.
--
-- One session can't show two requests racing for the row lock. It does check
-- that a taken time is refused, and that the table refuses an overlap by
-- itself.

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

-- Runs p_sql as p_uid and checks it fails with p_expected as the message.
CREATE FUNCTION pg_temp.expect_error(p_uid uuid, p_sql text, p_expected text, p_label text)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    PERFORM pg_temp.act_as(p_uid);
    EXECUTE p_sql;
    RAISE EXCEPTION 'FAIL %: expected "%" but it succeeded', p_label, p_expected;
EXCEPTION
    WHEN OTHERS THEN
        IF SQLERRM LIKE 'FAIL %' THEN RAISE; END IF;
        IF SQLERRM NOT LIKE p_expected THEN
            RAISE EXCEPTION 'FAIL %: expected "%" got "%"', p_label, p_expected, SQLERRM;
        END IF;
END;
$$;

CREATE FUNCTION pg_temp.new_user(p_role text, p_first text, p_last text)
RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE
    v_id    uuid := gen_random_uuid();
    v_email text := 'pro-' || v_id || '@example.test';
BEGIN
    INSERT INTO auth.users (id, instance_id, aud, role, email)
    VALUES (v_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', v_email);
    INSERT INTO public.profiles (id, role, email, first_name, last_name, phone_number)
    VALUES (v_id, p_role, v_email, p_first, p_last, '0412345678');
    RETURN v_id;
END;
$$;

CREATE FUNCTION pg_temp.new_service(p_provider uuid, p_name text, p_price numeric, p_minutes integer)
RETURNS uuid LANGUAGE sql AS $$
    INSERT INTO public.services (id, provider_id, name, description, price, duration_minutes)
    VALUES (gen_random_uuid(), p_provider, p_name, '', p_price, p_minutes)
    RETURNING id;
$$;

-- p_client asks for p_slot, with p_professional or anyone (null).
CREATE FUNCTION pg_temp.book(p_client uuid, p_provider uuid, p_services uuid[], p_slot timestamptz, p_professional uuid)
RETURNS public.bookings LANGUAGE plpgsql AS $$
DECLARE
    v_booking public.bookings;
    v_total   integer;
BEGIN
    SELECT sum(round(s.price * 100))::integer INTO v_total FROM public.services s WHERE s.id = ANY (p_services);
    PERFORM pg_temp.act_as(p_client);
    v_booking := public.create_booking(gen_random_uuid(), p_provider, p_services, p_slot, 'studio', '0412345678', v_total,
                                       p_professional_id => p_professional);
    PERFORM pg_temp.as_owner();
    RETURN v_booking;
END;
$$;

CREATE FUNCTION pg_temp.book_sql(p_provider uuid, p_services uuid[], p_slot timestamptz, p_professional uuid)
RETURNS text LANGUAGE sql AS $$
    SELECT format('SELECT public.create_booking(gen_random_uuid(), %L, %L::uuid[], %L::timestamptz, ''studio'', ''0412345678'', %s, p_professional_id => %L::uuid)',
                  p_provider, p_services, p_slot,
                  (SELECT sum(round(s.price * 100))::integer FROM public.services s WHERE s.id = ANY (p_services)), p_professional);
$$;

-- Whether p_client is offered p_slot.
CREATE FUNCTION pg_temp.sees(p_client uuid, p_provider uuid, p_services uuid[], p_slot timestamptz, p_professional uuid)
RETURNS boolean LANGUAGE plpgsql AS $$
DECLARE
    v_day  date := (p_slot AT TIME ZONE 'Australia/Brisbane')::date;
    v_sees boolean;
BEGIN
    PERFORM pg_temp.act_as(p_client);
    v_sees := EXISTS (SELECT 1 FROM public.get_available_slots(p_provider, p_services, v_day, v_day, p_professional) s
                      WHERE s.starts_at = p_slot);
    PERFORM pg_temp.as_owner();
    RETURN v_sees;
END;
$$;

DO $test$
DECLARE
    v_salon    uuid;
    v_other    uuid;
    v_a        uuid;
    v_b        uuid;
    v_c        uuid;
    v_cut      uuid;
    v_colour   uuid;
    v_nails    uuid;
    v_foreign  uuid;
    v_owner    public.professionals;
    v_mia      uuid := gen_random_uuid();
    v_zoe      uuid := gen_random_uuid();
    v_day      date := (now() AT TIME ZONE 'Australia/Brisbane')::date + 3;
    v_weekday  integer := extract(isodow FROM (now() AT TIME ZONE 'Australia/Brisbane')::date + 3);
    v_ten      timestamptz;
    v_two      timestamptz;
    v_first    public.bookings;
    v_second   public.bookings;
    v_solo     public.bookings;
    v_version  bigint;
    v_row      record;
    v_text     text;
    v_count    integer;
BEGIN
    v_ten := (v_day + time '10:00') AT TIME ZONE 'Australia/Brisbane';
    v_two := (v_day + time '14:00') AT TIME ZONE 'Australia/Brisbane';

    -- ---------------------------------------------------------------- set-up
    IF EXISTS (SELECT 1 FROM public.profiles p WHERE p.role = 'provider'
               AND (SELECT count(*) FROM public.professionals pr WHERE pr.provider_id = p.id AND pr.is_owner) <> 1) THEN
        RAISE EXCEPTION 'FAIL backfill: a provider has no owner professional';
    END IF;
    IF EXISTS (SELECT 1 FROM public.bookings b WHERE b.provider_id IS NOT NULL AND b.professional_id IS NULL
               AND b.status IN ('awaiting_payment', 'pending', 'confirmed')) THEN
        RAISE EXCEPTION 'FAIL backfill: an active booking has no professional';
    END IF;
    IF has_table_privilege('authenticated', 'public.professionals', 'INSERT')
       OR has_table_privilege('authenticated', 'public.professionals', 'UPDATE')
       OR has_table_privilege('authenticated', 'public.professional_services', 'INSERT')
       OR has_table_privilege('authenticated', 'public.professional_working_hours', 'DELETE')
       OR has_table_privilege('anon', 'public.professionals', 'SELECT')
       OR has_function_privilege('anon', 'public.create_booking(uuid, uuid, uuid[], timestamptz, text, text, integer, text, jsonb, double precision, double precision, text, text, uuid)', 'EXECUTE')
       OR has_function_privilege('anon', 'public.save_professional(uuid, text, text, text, boolean, boolean, uuid[], boolean, jsonb)', 'EXECUTE')
       OR has_function_privilege('authenticated', 'private.professional_slots(uuid, integer, date, date, uuid[])', 'EXECUTE') THEN
        RAISE EXCEPTION 'FAIL privileges: the team can be reached by the wrong role';
    END IF;

    -- Becoming a provider makes the owner, who follows the profile...
    v_salon := pg_temp.new_user('provider', NULL, NULL);
    SELECT * INTO v_owner FROM public.professionals WHERE provider_id = v_salon;
    IF v_owner.name <> 'Owner' OR NOT v_owner.is_owner OR NOT v_owner.all_services OR NOT v_owner.uses_salon_hours THEN
        RAISE EXCEPTION 'FAIL owner: %', v_owner;
    END IF;
    UPDATE public.profiles
    SET first_name = 'Olive', last_name = 'Owens', provider_name = 'Test Salon', address_text = '1 Test St, Southport QLD 4215',
        profile_pic = 'https://x.test/olive.jpg'
    WHERE id = v_salon;
    SELECT * INTO v_owner FROM public.professionals WHERE provider_id = v_salon;
    IF v_owner.name <> 'Olive Owens' OR v_owner.photo_url <> 'https://x.test/olive.jpg' THEN
        RAISE EXCEPTION 'FAIL owner follows profile: %', v_owner;
    END IF;

    v_other := pg_temp.new_user('provider', 'Otto', 'Other');
    v_a := pg_temp.new_user('customer', 'Ann', 'Able');
    v_b := pg_temp.new_user('customer', 'Bea', 'Baker');
    v_c := pg_temp.new_user('customer', 'Cat', 'Cole');
    v_cut := pg_temp.new_service(v_salon, 'Cut', 50, 60);
    v_colour := pg_temp.new_service(v_salon, 'Colour', 100, 90);
    v_nails := pg_temp.new_service(v_salon, 'Nails', 40, 30);
    v_foreign := pg_temp.new_service(v_other, 'Massage', 90, 60);
    UPDATE public.provider_booking_settings
    SET slot_interval_minutes = 30, buffer_minutes = 0, min_notice_minutes = 0, max_advance_days = 60
    WHERE provider_id = v_salon;
    INSERT INTO public.provider_working_hours (provider_id, weekday, opens_at, closes_at)
    SELECT v_salon, d, '09:00', '17:00' FROM generate_series(1, 7) d;

    -- ------------------------------------------- working alone: as before
    -- (Called the way installed apps do, without a professional.)
    PERFORM pg_temp.act_as(v_a);
    v_solo := public.create_booking(gen_random_uuid(), v_salon, ARRAY[v_cut], v_two, 'studio', '0412345678', 5000, 'cash');
    PERFORM pg_temp.as_owner();
    IF v_solo.professional_id <> v_owner.id OR v_solo.professional_name IS NOT NULL OR v_solo.professional_requested THEN
        RAISE EXCEPTION 'FAIL solo booking: % % %', v_solo.professional_id, v_solo.professional_name, v_solo.professional_requested;
    END IF;
    IF pg_temp.sees(v_b, v_salon, ARRAY[v_cut], v_two, NULL) THEN
        RAISE EXCEPTION 'FAIL solo: a taken time is still offered';
    END IF;
    PERFORM pg_temp.expect_error(v_b, pg_temp.book_sql(v_salon, ARRAY[v_cut], v_two, NULL), 'slot_unavailable', 'solo double booking');
    SELECT body INTO v_text FROM public.notifications WHERE booking_id = v_solo.id AND recipient_id = v_salon;
    IF v_text NOT LIKE 'Ann Able requested Cut on %' THEN
        RAISE EXCEPTION 'FAIL solo message: %', v_text;
    END IF;

    -- ------------------------------------------------------------ the team
    PERFORM pg_temp.expect_error(v_a, format('SELECT public.save_professional(%L, ''X'', NULL, NULL, true, true, NULL, true, NULL)', v_mia),
        'providers_only', 'client adds a professional');
    PERFORM pg_temp.expect_error(v_salon, format('SELECT public.save_professional(%L, ''  '', NULL, NULL, true, true, NULL, true, NULL)', v_mia),
        'professional_name_invalid', 'blank name');
    PERFORM pg_temp.expect_error(v_salon, format('SELECT public.save_professional(%L, ''Mia'', NULL, NULL, true, false, ''{}'', true, NULL)', v_mia),
        'professional_services_required', 'no services');
    PERFORM pg_temp.expect_error(v_salon, format('SELECT public.save_professional(%L, ''Mia'', NULL, NULL, true, false, ARRAY[%L]::uuid[], true, NULL)', v_mia, v_foreign),
        'invalid_services', 'someone else''s service');
    PERFORM pg_temp.expect_error(v_salon, format('SELECT public.save_professional(%L, ''Mia'', NULL, ''https://evil.test/a.jpg'', true, true, NULL, true, NULL)', v_mia),
        'invalid_request', 'photo from elsewhere');
    PERFORM pg_temp.expect_error(v_salon, format('SELECT public.save_professional(%L, ''Mia'', NULL, NULL, true, true, NULL, false, ''[]'')', v_mia),
        'working_hours_invalid', 'own hours missing');
    PERFORM pg_temp.expect_error(v_salon, format('SELECT public.save_professional(%L, ''Mia'', NULL, NULL, true, true, NULL, false, %L)', v_mia,
        '[{"weekday":1,"opens_at":"09:00","closes_at":"12:00"},{"weekday":1,"opens_at":"11:00","closes_at":"13:00"}]'),
        'working_hours_overlap', 'own hours overlap');
    PERFORM pg_temp.as_owner();
    IF (SELECT count(*) FROM public.professionals WHERE provider_id = v_salon) <> 1 THEN
        RAISE EXCEPTION 'FAIL atomic save: a refused save left something behind';
    END IF;

    SELECT availability_version INTO v_version FROM public.provider_booking_settings WHERE provider_id = v_salon;
    -- Mia: cuts and nails, 12:00 to 20:00 (the salon closes at 17:00).
    PERFORM pg_temp.act_as(v_salon);
    PERFORM public.save_professional(v_mia, '  Mia   Moss ', 'Stylist', NULL, true, false, ARRAY[v_cut, v_nails], false,
        jsonb_build_array(jsonb_build_object('weekday', v_weekday, 'opens_at', '12:00', 'closes_at', '20:00')));
    PERFORM pg_temp.as_owner();
    IF (SELECT name FROM public.professionals WHERE id = v_mia) <> 'Mia Moss' THEN
        RAISE EXCEPTION 'FAIL save: name not tidied';
    END IF;
    IF (SELECT availability_version FROM public.provider_booking_settings WHERE provider_id = v_salon) <= v_version THEN
        RAISE EXCEPTION 'FAIL signal: clients aren''t told the team changed';
    END IF;
    -- The booking made while Olive worked alone now says it's with her.
    IF (SELECT professional_name FROM public.bookings WHERE id = v_solo.id) IS DISTINCT FROM 'Olive Owens' THEN
        RAISE EXCEPTION 'FAIL naming: earlier bookings don''t say who they''re with';
    END IF;

    -- ------------------------------------------------- times per professional
    IF pg_temp.sees(v_b, v_salon, ARRAY[v_cut], v_ten, v_mia) OR NOT pg_temp.sees(v_b, v_salon, ARRAY[v_cut], v_ten, v_owner.id) THEN
        RAISE EXCEPTION 'FAIL hours: Mia starts at 12:00, Olive at 9:00';
    END IF;
    IF pg_temp.sees(v_b, v_salon, ARRAY[v_cut], v_two, v_owner.id) OR NOT pg_temp.sees(v_b, v_salon, ARRAY[v_cut], v_two, v_mia)
       OR NOT pg_temp.sees(v_b, v_salon, ARRAY[v_cut], v_two, NULL) THEN
        RAISE EXCEPTION 'FAIL busy: Olive is booked at 14:00, Mia isn''t';
    END IF;
    IF pg_temp.sees(v_b, v_salon, ARRAY[v_cut], v_two + interval '3 hours', v_mia)
       OR NOT pg_temp.sees(v_b, v_salon, ARRAY[v_cut], v_two + interval '2 hours', v_mia) THEN
        RAISE EXCEPTION 'FAIL salon hours: own hours only count while the salon is open';
    END IF;
    IF pg_temp.sees(v_b, v_salon, ARRAY[v_cut], v_two + interval '1 day', v_mia) THEN
        RAISE EXCEPTION 'FAIL own days: Mia works one day a week';
    END IF;
    -- Services: Mia doesn't colour, so only Olive counts for it.
    IF pg_temp.sees(v_b, v_salon, ARRAY[v_colour], v_two + interval '1 hour', v_mia)
       OR pg_temp.sees(v_b, v_salon, ARRAY[v_cut, v_colour], v_two, NULL) THEN
        RAISE EXCEPTION 'FAIL services: offered with someone who doesn''t do them';
    END IF;

    -- ------------------------------------------------------------- booking
    PERFORM pg_temp.expect_error(v_b, pg_temp.book_sql(v_salon, ARRAY[v_colour], v_two + interval '1 hour', v_mia),
        'professional_unavailable', 'service they don''t do');
    PERFORM pg_temp.expect_error(v_b, pg_temp.book_sql(v_salon, ARRAY[v_cut], v_ten, gen_random_uuid()),
        'professional_unavailable', 'unknown professional');
    PERFORM pg_temp.expect_error(v_b, pg_temp.book_sql(v_salon, ARRAY[v_cut], v_two, v_owner.id),
        'slot_unavailable', 'busy professional');
    PERFORM pg_temp.as_owner();

    -- Anyone: Olive is busy at 14:00, so it's Mia. Same salon, same time.
    v_first := pg_temp.book(v_b, v_salon, ARRAY[v_cut], v_two, NULL);
    IF v_first.professional_id <> v_mia OR v_first.professional_name <> 'Mia Moss' OR v_first.professional_requested THEN
        RAISE EXCEPTION 'FAIL anyone: went to %', v_first.professional_name;
    END IF;
    SELECT body INTO v_text FROM public.notifications WHERE booking_id = v_first.id AND recipient_id = v_salon;
    IF v_text NOT LIKE 'Bea Baker requested Cut with Mia Moss on %' THEN
        RAISE EXCEPTION 'FAIL message: %', v_text;
    END IF;
    -- Now nobody is free then.
    IF pg_temp.sees(v_c, v_salon, ARRAY[v_cut], v_two, NULL) THEN
        RAISE EXCEPTION 'FAIL full: the time is still offered with everyone booked';
    END IF;
    PERFORM pg_temp.expect_error(v_c, pg_temp.book_sql(v_salon, ARRAY[v_cut], v_two, NULL), 'slot_unavailable', 'everyone busy');
    PERFORM pg_temp.expect_error(v_c, pg_temp.book_sql(v_salon, ARRAY[v_cut], v_two + interval '30 minutes', v_mia), 'slot_unavailable', 'overlap');
    PERFORM pg_temp.as_owner();

    -- The table refuses an overlap whatever writes it, and a booking with
    -- nobody, or with someone from another salon.
    BEGIN
        UPDATE public.bookings SET professional_id = v_mia WHERE id = v_solo.id;
        RAISE EXCEPTION 'FAIL constraint: two bookings for Mia at once';
    EXCEPTION WHEN exclusion_violation THEN NULL;
    END;
    BEGIN
        INSERT INTO public.bookings SELECT (jsonb_populate_record(b, jsonb_build_object(
            'id', gen_random_uuid(), 'reference', 'MG-TEST01', 'professional_id', NULL,
            'starts_at', b.starts_at + interval '9 days', 'ends_at', b.ends_at + interval '9 days',
            'blocked_until', b.blocked_until + interval '9 days'))).* FROM public.bookings b WHERE b.id = v_solo.id;
        RAISE EXCEPTION 'FAIL trigger: a booking with nobody';
    EXCEPTION WHEN OTHERS THEN
        IF SQLERRM <> 'professional_unavailable' THEN RAISE; END IF;
    END;

    -- Asked for by name.
    v_second := pg_temp.book(v_c, v_salon, ARRAY[v_nails], v_two + interval '1 hour', v_mia);
    IF v_second.professional_id <> v_mia OR NOT v_second.professional_requested THEN
        RAISE EXCEPTION 'FAIL requested: % %', v_second.professional_name, v_second.professional_requested;
    END IF;

    -- Zoe joins on salon hours. Olive has a booking that day and Zoe has
    -- none, so "anyone" at 10:00 goes to Zoe.
    PERFORM pg_temp.act_as(v_salon);
    PERFORM public.save_professional(v_zoe, 'Zoe', NULL, NULL, true, true, NULL, true, NULL);
    PERFORM pg_temp.as_owner();
    v_first := pg_temp.book(v_a, v_salon, ARRAY[v_colour], v_ten, NULL);
    IF v_first.professional_id <> v_zoe THEN
        RAISE EXCEPTION 'FAIL least busy: went to %', v_first.professional_name;
    END IF;
    -- One client can't see two people at once.
    PERFORM pg_temp.expect_error(v_b, pg_temp.book_sql(v_salon, ARRAY[v_nails], v_two + interval '30 minutes', v_zoe),
        'client_overlap', 'client in two places');

    -- ------------------------------------------------------------ time off
    INSERT INTO public.provider_time_off (provider_id, professional_id, starts_at, ends_at)
    VALUES (v_salon, v_owner.id, v_ten, v_ten + interval '1 hour');
    IF pg_temp.sees(v_b, v_salon, ARRAY[v_cut], v_ten, NULL) THEN
        RAISE EXCEPTION 'FAIL time off: Olive is off and Zoe is booked';
    END IF;
    IF NOT pg_temp.sees(v_b, v_salon, ARRAY[v_cut], v_ten - interval '1 hour', v_owner.id) THEN
        RAISE EXCEPTION 'FAIL time off: more than the hour is blocked';
    END IF;
    BEGIN
        INSERT INTO public.provider_time_off (provider_id, professional_id, starts_at, ends_at)
        VALUES (v_other, v_owner.id, v_ten, v_ten + interval '1 hour');
        RAISE EXCEPTION 'FAIL time off: for another provider''s professional';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    INSERT INTO public.provider_time_off (provider_id, starts_at, ends_at)
    VALUES (v_salon, v_two + interval '2 hours', v_two + interval '3 hours');
    IF pg_temp.sees(v_b, v_salon, ARRAY[v_nails], v_two + interval '2 hours', NULL) THEN
        RAISE EXCEPTION 'FAIL salon time off: it closes the salon for everyone';
    END IF;

    -- ------------------------------------------------- moving to someone else
    PERFORM pg_temp.act_as(v_salon);
    SELECT * INTO v_row FROM public.get_booking_professional_options(v_first.id) o WHERE o.professional_id = v_mia;
    IF v_row.does_services OR NOT v_row.is_free OR v_row.is_working THEN
        RAISE EXCEPTION 'FAIL options for Mia: %', v_row;
    END IF;
    SELECT * INTO v_row FROM public.get_booking_professional_options(v_first.id) o WHERE o.professional_id = v_owner.id;
    IF NOT v_row.does_services OR NOT v_row.is_free OR v_row.is_working THEN
        RAISE EXCEPTION 'FAIL options for Olive (off then): %', v_row;
    END IF;
    PERFORM pg_temp.expect_error(v_salon, format('SELECT public.assign_booking_professional(%L, %L)', v_first.id, v_mia),
        'professional_lacks_services', 'moved to someone who doesn''t do it');
    PERFORM pg_temp.expect_error(v_salon, format('SELECT public.assign_booking_professional(%L, %L)', v_solo.id, v_mia),
        'professional_busy', 'moved to someone busy');
    PERFORM pg_temp.expect_error(v_a, format('SELECT public.assign_booking_professional(%L, %L)', v_first.id, v_owner.id),
        'professional_unavailable', 'client moves a booking');
    PERFORM pg_temp.expect_error(v_other, format('SELECT * FROM public.get_booking_professional_options(%L)', v_first.id),
        'booking_not_found', 'another provider looks');
    PERFORM pg_temp.act_as(v_salon);
    v_first := public.assign_booking_professional(v_first.id, v_owner.id);
    PERFORM pg_temp.as_owner();
    IF v_first.professional_id <> v_owner.id OR v_first.professional_name <> 'Olive Owens' THEN
        RAISE EXCEPTION 'FAIL move: %', v_first.professional_name;
    END IF;
    SELECT body INTO v_text FROM public.notifications WHERE booking_id = v_first.id AND kind = 'booking_updated' AND recipient_id = v_a;
    IF v_text IS NULL OR v_text NOT LIKE 'Olive Owens will look after your % appointment at Test Salon.' THEN
        RAISE EXCEPTION 'FAIL move message: %', v_text;
    END IF;

    -- --------------------------------------------- pausing, renaming, leaving
    PERFORM pg_temp.act_as(v_salon);
    PERFORM public.save_professional(v_zoe, 'Zoe', NULL, NULL, false, true, NULL, true, NULL);
    PERFORM public.save_professional(v_mia, 'Mia M', 'Stylist', NULL, true, false, ARRAY[v_cut, v_nails], true, NULL);
    PERFORM pg_temp.as_owner();
    IF (SELECT professional_name FROM public.bookings WHERE id = v_second.id) <> 'Mia M'
       OR EXISTS (SELECT 1 FROM public.professional_working_hours WHERE professional_id = v_mia) THEN
        RAISE EXCEPTION 'FAIL rename: the upcoming booking or old hours weren''t updated';
    END IF;
    IF pg_temp.sees(v_b, v_salon, ARRAY[v_colour], v_two + interval '1 hour', v_zoe) THEN
        RAISE EXCEPTION 'FAIL paused: still bookable';
    END IF;
    PERFORM pg_temp.act_as(v_a);
    IF EXISTS (SELECT 1 FROM public.professionals WHERE id = v_zoe)
       OR (SELECT count(*) FROM public.professionals WHERE provider_id = v_salon) <> 2
       OR (SELECT count(*) FROM public.professional_services WHERE professional_id = v_mia) <> 2 THEN
        RAISE EXCEPTION 'FAIL visibility: clients see active professionals and what they do';
    END IF;
    PERFORM pg_temp.act_as(v_salon);
    IF NOT EXISTS (SELECT 1 FROM public.professionals WHERE id = v_zoe) THEN
        RAISE EXCEPTION 'FAIL visibility: the salon sees its paused professionals';
    END IF;

    PERFORM pg_temp.expect_error(v_salon, format('SELECT public.delete_professional(%L)', v_mia), 'professional_has_bookings', 'leaves with bookings');
    PERFORM pg_temp.expect_error(v_other, format('SELECT public.delete_professional(%L)', v_zoe), 'professional_not_found', 'someone else''s professional');
    PERFORM pg_temp.act_as(v_salon);
    PERFORM public.delete_professional(v_zoe);
    PERFORM public.cancel_booking(v_second.id, 'Closed');
    PERFORM public.cancel_booking(b.id, 'Closed') FROM public.bookings b
        WHERE b.professional_id = v_mia AND b.status = 'pending';
    PERFORM public.delete_professional(v_mia);
    PERFORM pg_temp.as_owner();
    SELECT * INTO v_second FROM public.bookings WHERE id = v_second.id;
    IF v_second.professional_id IS NOT NULL OR v_second.professional_name <> 'Mia M' THEN
        RAISE EXCEPTION 'FAIL history: a past booking forgot who it was with';
    END IF;
    UPDATE public.bookings SET status = 'cancelled' WHERE professional_id = v_owner.id AND id <> v_solo.id;
    UPDATE public.bookings SET status = 'completed' WHERE id = v_solo.id;
    PERFORM pg_temp.expect_error(v_salon, format('SELECT public.delete_professional(%L)', v_owner.id), 'last_professional', 'nobody left');
    PERFORM pg_temp.as_owner();

    -- ------------------------------------------------- from the service's side
    PERFORM pg_temp.act_as(v_salon);
    PERFORM public.save_professional(v_mia, 'Mia', NULL, NULL, true, false, ARRAY[v_cut], true, NULL);
    PERFORM public.set_service_professionals(v_nails, ARRAY[v_mia]);
    PERFORM public.set_service_professionals(v_cut, '{}');
    SELECT count(*) INTO v_count FROM public.professional_services WHERE professional_id = v_mia;
    IF v_count <> 1 OR NOT EXISTS (SELECT 1 FROM public.professional_services WHERE professional_id = v_mia AND service_id = v_nails) THEN
        RAISE EXCEPTION 'FAIL service professionals: %', v_count;
    END IF;
    PERFORM pg_temp.expect_error(v_other, format('SELECT public.set_service_professionals(%L, ''{}'')', v_nails), 'invalid_services', 'someone else''s service list');
    PERFORM pg_temp.as_owner();
    -- Nobody does all of it: an empty calendar, and a clear refusal.
    UPDATE public.professionals SET is_active = false WHERE id = v_owner.id;
    IF pg_temp.sees(v_b, v_salon, ARRAY[v_cut, v_nails], v_two, NULL) THEN
        RAISE EXCEPTION 'FAIL combination: offered though nobody does both';
    END IF;
    PERFORM pg_temp.expect_error(v_b, pg_temp.book_sql(v_salon, ARRAY[v_cut, v_nails], v_ten, NULL),
        'no_professional_for_services', 'nobody does both');
    PERFORM pg_temp.as_owner();

    -- ------------------------------------------------------ closing the account
    -- A past appointment never marked done doesn't stop it.
    UPDATE public.bookings
    SET status = 'confirmed', starts_at = now() - interval '3 days', ends_at = now() - interval '71 hours',
        blocked_until = now() - interval '71 hours', professional_name = 'Olive Owens'
    WHERE id = v_solo.id;
    PERFORM public.delete_account(v_salon);
    SELECT * INTO v_solo FROM public.bookings WHERE id = v_solo.id;
    IF v_solo.professional_id IS NOT NULL OR v_solo.professional_name IS NOT NULL OR v_solo.provider_id IS NOT NULL
       OR EXISTS (SELECT 1 FROM public.professionals WHERE provider_id = v_salon) THEN
        RAISE EXCEPTION 'FAIL account closure: the team was left behind';
    END IF;

    RAISE NOTICE 'professionals: all checks passed';
END;
$test$;

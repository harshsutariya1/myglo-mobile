-- Salons have professionals, and clients book one of them.
--
-- Until now a provider account was one bookable calendar: one set of hours
-- and one appointment at a time. Now each provider has a team:
--
-- * Every provider has at least one professional. The first is the owner,
--   made from the profile when the account becomes a provider, so a provider
--   who works alone carries on exactly as before.
-- * A professional does every service, or only the ones they're given.
-- * A professional works the salon's hours, or their own weekly hours. Own
--   hours only count while the salon is open: closing the salon closes it
--   for everyone.
-- * Time off belongs to the whole salon or to one professional.
-- * Every booking is with one professional. Clients pick someone, or take
--   anyone who is free and the least busy professional is chosen.
--
-- Double booking is prevented per professional, in three layers:
--   1. create_booking locks the rows of the professionals who could take the
--      booking (SELECT ... FOR UPDATE, always in id order), so two requests
--      for the same person run one after the other;
--   2. the time is checked again under that lock;
--   3. bookings_no_overlap refuses overlapping bookings for a professional
--      whatever wrote them.
--
-- Installed versions of the app don't send a professional: they keep working
-- and get "anyone who is free".

-- ---------------------------------------------------------------------------
-- 1. Tables.
-- ---------------------------------------------------------------------------

CREATE TABLE public.professionals (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    provider_id      uuid NOT NULL REFERENCES public.profiles (id) ON DELETE CASCADE,
    name             text NOT NULL,
    title            text,
    photo_url        text,
    is_active        boolean NOT NULL DEFAULT true,
    is_owner         boolean NOT NULL DEFAULT false,
    all_services     boolean NOT NULL DEFAULT true,
    uses_salon_hours boolean NOT NULL DEFAULT true,
    created_at       timestamptz NOT NULL DEFAULT now(),
    updated_at       timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT professionals_name CHECK (name = btrim(name) AND char_length(name) BETWEEN 1 AND 60),
    CONSTRAINT professionals_title CHECK (title IS NULL OR (title = btrim(title) AND char_length(title) BETWEEN 1 AND 60)),
    CONSTRAINT professionals_photo_url CHECK (photo_url IS NULL OR char_length(photo_url) <= 600),
    -- Lets time off point at a professional of the same provider.
    CONSTRAINT professionals_id_provider_key UNIQUE (id, provider_id)
);

COMMENT ON TABLE public.professionals IS
    'The people clients book at a provider. Every provider has at least one. Written through save_professional and delete_professional.';
COMMENT ON COLUMN public.professionals.is_active IS
    'Takes new bookings. Bookings already made are unaffected.';
COMMENT ON COLUMN public.professionals.is_owner IS
    'Made from the provider''s profile; follows the profile''s name and photo until the provider changes them here.';
COMMENT ON COLUMN public.professionals.all_services IS
    'Does every service, including ones added later. Otherwise only those in professional_services.';
COMMENT ON COLUMN public.professionals.uses_salon_hours IS
    'Works whenever the salon is open. Otherwise the hours in professional_working_hours, while the salon is open.';

CREATE INDEX professionals_provider_idx ON public.professionals (provider_id, created_at);
CREATE UNIQUE INDEX professionals_one_owner ON public.professionals (provider_id) WHERE is_owner;

CREATE TABLE public.professional_services (
    professional_id uuid NOT NULL REFERENCES public.professionals (id) ON DELETE CASCADE,
    service_id      uuid NOT NULL REFERENCES public.services (id) ON DELETE CASCADE,
    PRIMARY KEY (professional_id, service_id)
);

COMMENT ON TABLE public.professional_services IS
    'What a professional does when they don''t do every service (professionals.all_services).';

CREATE INDEX professional_services_service_idx ON public.professional_services (service_id);

CREATE TABLE public.professional_working_hours (
    professional_id uuid NOT NULL REFERENCES public.professionals (id) ON DELETE CASCADE,
    weekday         smallint NOT NULL,
    opens_at        time NOT NULL,
    closes_at       time NOT NULL,
    PRIMARY KEY (professional_id, weekday, opens_at),
    CONSTRAINT prwh_weekday CHECK (weekday BETWEEN 1 AND 7),
    CONSTRAINT prwh_order CHECK (closes_at > opens_at),
    CONSTRAINT prwh_no_overlap EXCLUDE USING gist (
        professional_id WITH =,
        weekday WITH =,
        tsrange('2000-01-03'::date + opens_at, '2000-01-03'::date + closes_at, '[)') WITH &&)
);

COMMENT ON TABLE public.professional_working_hours IS
    'A professional''s own weekly hours (ISO weekday, salon-local time) when they don''t work the salon''s hours.';

-- Time off: null is the whole salon.
ALTER TABLE public.provider_time_off
    ADD COLUMN professional_id uuid,
    ADD CONSTRAINT provider_time_off_professional_fkey
        FOREIGN KEY (professional_id, provider_id) REFERENCES public.professionals (id, provider_id) ON DELETE CASCADE;

COMMENT ON COLUMN public.provider_time_off.professional_id IS 'Who is off; null for the whole salon.';

CREATE INDEX provider_time_off_professional_idx ON public.provider_time_off (professional_id)
    WHERE professional_id IS NOT NULL;

ALTER TABLE public.bookings
    ADD COLUMN professional_id uuid REFERENCES public.professionals (id) ON DELETE SET NULL,
    ADD COLUMN professional_name text,
    ADD COLUMN professional_requested boolean NOT NULL DEFAULT false;

COMMENT ON COLUMN public.bookings.professional_id IS
    'Who does the appointment. Null only once they have left the salon (delete_professional refuses while they have bookings to do).';
COMMENT ON COLUMN public.bookings.professional_name IS
    'Their name, kept with the booking. Null when the salon has only one professional: there is nobody to tell apart.';
COMMENT ON COLUMN public.bookings.professional_requested IS
    'The client asked for this professional rather than taking anyone who was free.';

-- ---------------------------------------------------------------------------
-- 2. Every provider has an owner professional.
-- ---------------------------------------------------------------------------

-- How the owner appears in their own team.
CREATE FUNCTION private.owner_professional_name(p_profile public.profiles)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path TO ''
AS $function$
    SELECT btrim(left(coalesce(
        nullif(btrim(concat_ws(' ', btrim(p_profile.first_name), btrim(p_profile.last_name))), ''),
        nullif(btrim(p_profile.provider_name), ''),
        'Owner'), 60));
$function$;

CREATE FUNCTION private.sync_owner_professional()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
    IF NEW.role IS DISTINCT FROM 'provider' THEN
        RETURN NULL;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM public.professionals p WHERE p.provider_id = NEW.id) THEN
        INSERT INTO public.professionals (provider_id, name, photo_url, is_owner)
        VALUES (NEW.id, private.owner_professional_name(NEW), nullif(btrim(NEW.profile_pic), ''), true);
    ELSIF TG_OP = 'UPDATE' THEN
        -- Follow the profile only where the provider hasn't changed it here.
        UPDATE public.professionals p
        SET name = CASE WHEN p.name = private.owner_professional_name(OLD)
                        THEN private.owner_professional_name(NEW) ELSE p.name END,
            photo_url = CASE WHEN p.photo_url IS NOT DISTINCT FROM nullif(btrim(OLD.profile_pic), '')
                             THEN nullif(btrim(NEW.profile_pic), '') ELSE p.photo_url END,
            updated_at = now()
        WHERE p.provider_id = NEW.id
          AND p.is_owner
          AND ((p.name = private.owner_professional_name(OLD)
                AND p.name <> private.owner_professional_name(NEW))
               OR (p.photo_url IS NOT DISTINCT FROM nullif(btrim(OLD.profile_pic), '')
                   AND p.photo_url IS DISTINCT FROM nullif(btrim(NEW.profile_pic), '')));
    END IF;
    RETURN NULL;
END;
$function$;

INSERT INTO public.professionals (provider_id, name, photo_url, is_owner)
SELECT p.id, private.owner_professional_name(p), nullif(btrim(p.profile_pic), ''), true
FROM public.profiles p
WHERE p.role = 'provider';

UPDATE public.bookings b
SET professional_id = p.id
FROM public.professionals p
WHERE p.provider_id = b.provider_id AND p.is_owner;

CREATE TRIGGER profiles_sync_owner_professional
    AFTER INSERT OR UPDATE OF role, first_name, last_name, provider_name, profile_pic ON public.profiles
    FOR EACH ROW EXECUTE FUNCTION private.sync_owner_professional();

-- ---------------------------------------------------------------------------
-- 3. One appointment at a time per professional (it was per provider).
-- ---------------------------------------------------------------------------

ALTER TABLE public.bookings
    DROP CONSTRAINT bookings_no_overlap,
    ADD CONSTRAINT bookings_no_overlap EXCLUDE USING gist (
        professional_id WITH =,
        tstzrange(starts_at, blocked_until, '[)') WITH &&)
        WHERE (status IN ('awaiting_payment', 'pending', 'confirmed'));

CREATE INDEX bookings_professional_starts_idx ON public.bookings (professional_id, starts_at);

-- An exclusion constraint skips nulls, so a new booking must always say whose
-- time it takes, and that has to be someone at this provider. (Null is left
-- for bookings kept after the provider's account, and team, are gone.)
CREATE OR REPLACE FUNCTION private.check_booking_parties()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
    IF private.is_suspended(NEW.client_id) THEN
        RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
    END IF;
    IF private.is_unlisted(NEW.provider_id) OR private.is_blocked_between(NEW.client_id, NEW.provider_id) THEN
        RAISE EXCEPTION 'provider_not_accepting' USING ERRCODE = 'P0001';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.professionals p
                   WHERE p.id = NEW.professional_id AND p.provider_id = NEW.provider_id) THEN
        RAISE EXCEPTION 'professional_unavailable' USING ERRCODE = 'P0001';
    END IF;
    RETURN NEW;
END;
$function$;

-- Moving a booking to someone else changes two people's free times.
CREATE OR REPLACE FUNCTION private.signal_availability_from_booking_changes()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
    PERFORM private.bump_availability(ARRAY(
        SELECT DISTINCT n.provider_id
        FROM new_rows n
        JOIN old_rows o ON o.id = n.id
        WHERE n.provider_id IS NOT NULL
          AND (n.status, n.starts_at, n.blocked_until, n.professional_id)
              IS DISTINCT FROM (o.status, o.starts_at, o.blocked_until, o.professional_id)));
    RETURN NULL;
END;
$function$;

-- ---------------------------------------------------------------------------
-- 4. Who can see and change what.
-- ---------------------------------------------------------------------------

ALTER TABLE public.professionals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.professional_services ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.professional_working_hours ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.professionals, public.professional_services, public.professional_working_hours
    FROM PUBLIC, anon, authenticated;
-- Read only: every change goes through the functions below.
GRANT SELECT ON public.professionals, public.professional_services, public.professional_working_hours TO authenticated;

CREATE POLICY "Active professionals are visible to signed-in users" ON public.professionals
    FOR SELECT TO authenticated
    USING (is_active OR provider_id = (SELECT auth.uid()));

-- Both follow the professional's own visibility (its policy applies here).
CREATE POLICY "Professional services follow the professional" ON public.professional_services
    FOR SELECT TO authenticated
    USING (EXISTS (SELECT 1 FROM public.professionals p WHERE p.id = professional_services.professional_id));

CREATE POLICY "Professional hours follow the professional" ON public.professional_working_hours
    FOR SELECT TO authenticated
    USING (EXISTS (SELECT 1 FROM public.professionals p WHERE p.id = professional_working_hours.professional_id));

CREATE TRIGGER professionals_block_suspended
    BEFORE INSERT OR UPDATE ON public.professionals
    FOR EACH ROW EXECUTE FUNCTION private.block_suspended_writes();

-- Any change to the team moves availability_version, which is how clients
-- choosing a time find out. Services and hours are saved together with the
-- professional's row, so these cover them too.
CREATE TRIGGER professionals_signal_insert
    AFTER INSERT ON public.professionals
    REFERENCING NEW TABLE AS new_rows
    FOR EACH STATEMENT EXECUTE FUNCTION private.signal_availability_from_new_rows();
CREATE TRIGGER professionals_signal_update
    AFTER UPDATE ON public.professionals
    REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows
    FOR EACH STATEMENT EXECUTE FUNCTION private.signal_availability_from_changed_rows();
CREATE TRIGGER professionals_signal_delete
    AFTER DELETE ON public.professionals
    REFERENCING OLD TABLE AS old_rows
    FOR EACH STATEMENT EXECUTE FUNCTION private.signal_availability_from_old_rows();

-- Upcoming bookings carry their professional's current name once the salon has
-- a team: the ones made while the owner worked alone get it when the second
-- person joins, and renaming someone renames them there too.
CREATE FUNCTION private.name_upcoming_bookings()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
    UPDATE public.bookings b
    SET professional_name = p.name
    FROM public.professionals p
    WHERE p.provider_id = NEW.provider_id
      AND b.professional_id = p.id
      AND b.status IN ('awaiting_payment', 'pending', 'confirmed')
      AND b.professional_name IS DISTINCT FROM p.name
      AND (SELECT count(*) FROM public.professionals t WHERE t.provider_id = NEW.provider_id) > 1;
    RETURN NULL;
END;
$function$;

CREATE TRIGGER professionals_name_bookings
    AFTER INSERT OR UPDATE OF name ON public.professionals
    FOR EACH ROW EXECUTE FUNCTION private.name_upcoming_bookings();

-- ---------------------------------------------------------------------------
-- 5. Photos: a public bucket, each provider in their own folder.
-- ---------------------------------------------------------------------------

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('professional-photos', 'professional-photos', true, 5242880,
        ARRAY['image/jpeg', 'image/png', 'image/webp', 'image/heic'])
ON CONFLICT (id) DO NOTHING;

-- Security definer: a policy on storage.objects can't count its own table.
CREATE FUNCTION public.can_upload_professional_photo()
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
    -- Providers only, with a cap so their folder can't grow without bound
    -- (the largest team plus room for in-flight replacements).
    SELECT EXISTS (
               SELECT 1 FROM public.profiles pr
               WHERE pr.id = (SELECT auth.uid()) AND pr.role = 'provider')
           AND (SELECT count(*) FROM storage.objects o
                WHERE o.bucket_id = 'professional-photos'
                  AND (storage.foldername(o.name))[1] = (SELECT auth.uid())::text) < 45;
$function$;

REVOKE ALL ON FUNCTION public.can_upload_professional_photo() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_upload_professional_photo() TO authenticated;

CREATE POLICY "Provider can view own Professional Photos" ON storage.objects
    FOR SELECT TO authenticated
    USING (bucket_id = 'professional-photos' AND (storage.foldername(name))[1] = (SELECT auth.uid())::text);
CREATE POLICY "Provider can upload Professional Photos" ON storage.objects
    FOR INSERT TO authenticated
    WITH CHECK (
        bucket_id = 'professional-photos'
        AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
        AND (SELECT public.can_upload_professional_photo()));
CREATE POLICY "Provider can delete own Professional Photos" ON storage.objects
    FOR DELETE TO authenticated
    USING (bucket_id = 'professional-photos' AND owner_id = (SELECT auth.uid())::text);

-- ---------------------------------------------------------------------------
-- 6. Free times, per professional.
-- ---------------------------------------------------------------------------

-- The weekly hours a provider's active professionals can be booked in: the
-- salon's, narrowed to their own when they keep their own.
CREATE FUNCTION private.professional_shifts(p_provider_id uuid)
RETURNS TABLE (professional_id uuid, weekday smallint, opens_at time, closes_at time)
LANGUAGE sql
STABLE
SET search_path TO ''
AS $function$
    SELECT p.id, h.weekday, h.opens_at, h.closes_at
    FROM public.professionals p
    JOIN public.provider_working_hours h ON h.provider_id = p.provider_id
    WHERE p.provider_id = p_provider_id AND p.is_active AND p.uses_salon_hours
    UNION ALL
    SELECT p.id, h.weekday, greatest(h.opens_at, o.opens_at), least(h.closes_at, o.closes_at)
    FROM public.professionals p
    JOIN public.professional_working_hours o ON o.professional_id = p.id
    JOIN public.provider_working_hours h
      ON h.provider_id = p.provider_id
     AND h.weekday = o.weekday
     AND h.opens_at < o.closes_at
     AND o.opens_at < h.closes_at
    WHERE p.provider_id = p_provider_id AND p.is_active AND NOT p.uses_salon_hours;
$function$;

-- Active professionals who do every one of these services.
CREATE FUNCTION private.professionals_for(p_provider_id uuid, p_service_ids uuid[])
RETURNS TABLE (professional_id uuid)
LANGUAGE sql
STABLE
SET search_path TO ''
AS $function$
    SELECT p.id
    FROM public.professionals p
    WHERE p.provider_id = p_provider_id
      AND p.is_active
      AND (p.all_services
           OR NOT EXISTS (
               SELECT 1 FROM unnest(p_service_ids) AS wanted(service_id)
               WHERE NOT EXISTS (
                   SELECT 1 FROM public.professional_services ps
                   WHERE ps.professional_id = p.id AND ps.service_id = wanted.service_id)));
$function$;

-- Every start time that fits p_duration_minutes, and who could take it.
-- p_professional_ids limits it to those professionals (null for the team).
CREATE FUNCTION private.professional_slots(
    p_provider_id      uuid,
    p_duration_minutes integer,
    p_from             date,
    p_to               date,
    p_professional_ids uuid[] DEFAULT NULL)
RETURNS TABLE (professional_id uuid, slot_start timestamptz)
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
               sh.professional_id,
               (d.local_day::date + sh.opens_at) AT TIME ZONE st.time_zone AS window_start,
               (d.local_day::date + sh.closes_at) AT TIME ZONE st.time_zone AS window_end
        FROM settings st
        CROSS JOIN generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') AS d(local_day)
        JOIN private.professional_shifts(p_provider_id) sh
          ON sh.weekday = extract(isodow FROM d.local_day)::smallint
        WHERE p_professional_ids IS NULL OR sh.professional_id = ANY (p_professional_ids)
    ),
    candidates AS (
        SELECT w.professional_id,
               w.earliest,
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
    SELECT c.professional_id, c.slot_start
    FROM candidates c
    WHERE c.slot_start >= c.earliest
      AND c.slot_start < c.latest
      AND NOT EXISTS (
          SELECT 1
          FROM public.bookings b
          WHERE b.professional_id = c.professional_id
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
            AND (t.professional_id IS NULL OR t.professional_id = c.professional_id)
            AND tstzrange(t.starts_at, t.ends_at, '[)')
                && tstzrange(c.slot_start, c.slot_start + make_interval(mins => p_duration_minutes), '[)')
      );
$function$;

-- Start times when at least one of them is free.
DROP FUNCTION private.available_slots(uuid, integer, date, date);
CREATE FUNCTION private.available_slots(
    p_provider_id      uuid,
    p_duration_minutes integer,
    p_from             date,
    p_to               date,
    p_professional_ids uuid[] DEFAULT NULL)
RETURNS TABLE (slot_start timestamptz)
LANGUAGE sql
STABLE
SET search_path TO ''
AS $function$
    SELECT DISTINCT s.slot_start
    FROM private.professional_slots(p_provider_id, p_duration_minutes, p_from, p_to, p_professional_ids) s
    ORDER BY s.slot_start;
$function$;

-- Dropped rather than replaced: a second version with another parameter would
-- make calls that leave it out ambiguous.
DROP FUNCTION public.get_available_slots(uuid, uuid[], date, date);
CREATE FUNCTION public.get_available_slots(
    p_provider_id     uuid,
    p_service_ids     uuid[],
    p_from            date,
    p_to              date,
    p_professional_id uuid DEFAULT NULL)
RETURNS TABLE (starts_at timestamptz, local_date date, local_time time)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
    v_duration      integer;
    v_tz            text;
    v_professionals uuid[];
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'not_authenticated' USING ERRCODE = '42501';
    END IF;
    IF p_provider_id IS NULL OR p_from IS NULL OR p_to IS NULL OR p_to < p_from OR p_to - p_from > 62 THEN
        RAISE EXCEPTION 'invalid_request' USING ERRCODE = '22023',
            DETAIL = 'Ask for at most 62 days of availability at a time.';
    END IF;

    SELECT sum(r.duration_minutes) INTO v_duration
    FROM private.resolve_services(p_provider_id, p_service_ids) r;

    SELECT s.time_zone INTO v_tz
    FROM public.provider_booking_settings s
    WHERE s.provider_id = p_provider_id;
    IF v_tz IS NULL THEN
        RETURN;
    END IF;

    -- One person does the whole booking, so only those who do all of it.
    v_professionals := ARRAY(
        SELECT f.professional_id FROM private.professionals_for(p_provider_id, p_service_ids) f
        WHERE p_professional_id IS NULL OR f.professional_id = p_professional_id);

    RETURN QUERY
    SELECT a.slot_start,
           (a.slot_start AT TIME ZONE v_tz)::date,
           (a.slot_start AT TIME ZONE v_tz)::time
    FROM private.available_slots(p_provider_id, v_duration, p_from, p_to, v_professionals) a;
END;
$function$;

REVOKE ALL ON FUNCTION public.get_available_slots(uuid, uuid[], date, date, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_available_slots(uuid, uuid[], date, date, uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 7. Booking.
-- ---------------------------------------------------------------------------

DROP FUNCTION public.create_booking(uuid, uuid, uuid[], timestamptz, text, text, integer, text, jsonb,
                                    double precision, double precision, text, text);

CREATE FUNCTION public.create_booking(
    p_booking_id           uuid,
    p_provider_id          uuid,
    p_service_ids          uuid[],
    p_starts_at            timestamptz,
    p_location_type        text,
    p_client_phone         text,
    p_expected_total_cents integer,
    p_payment_method       text DEFAULT 'cash',
    p_address              jsonb DEFAULT NULL,
    p_latitude             double precision DEFAULT NULL,
    p_longitude            double precision DEFAULT NULL,
    p_access_notes         text DEFAULT NULL,
    p_client_notes         text DEFAULT NULL,
    p_professional_id      uuid DEFAULT NULL)
RETURNS public.bookings
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
    v_uid          uuid := auth.uid();
    v_existing     public.bookings%ROWTYPE;
    v_booking      public.bookings%ROWTYPE;
    v_client       public.profiles%ROWTYPE;
    v_provider     public.profiles%ROWTYPE;
    v_settings     public.provider_booking_settings%ROWTYPE;
    v_platform     private.platform_settings%ROWTYPE;
    v_professional public.professionals%ROWTYPE;
    v_locked       uuid[];
    v_candidates   uuid[];
    v_fee_free_from timestamptz;
    v_duration     integer;
    v_subtotal     integer;
    v_fee          integer := 0;
    v_fee_percent  numeric(5,2) := 0;
    v_method       text := coalesce(p_payment_method, '');
    v_card         boolean;
    v_approval     boolean;
    v_late_fee_pct smallint;
    v_local_day    date;
    v_day_start    timestamptz;
    v_day_end      timestamptz;
    v_ends_at      timestamptz;
    v_address_text text;
    v_address      jsonb;
    v_point        public.geography;
    v_distance     numeric;
    v_phone        text;
    v_client_name  text;
    v_access_notes text := nullif(btrim(p_access_notes), '');
    v_client_notes text := nullif(btrim(p_client_notes), '');
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'not_authenticated' USING ERRCODE = '42501';
    END IF;
    IF p_booking_id IS NULL OR p_provider_id IS NULL OR p_starts_at IS NULL THEN
        RAISE EXCEPTION 'invalid_request' USING ERRCODE = '22023';
    END IF;

    -- Retried request: hand back what the first attempt created.
    SELECT * INTO v_existing FROM public.bookings WHERE id = p_booking_id;
    IF FOUND THEN
        IF v_existing.client_id = v_uid THEN
            RETURN v_existing;
        END IF;
        RAISE EXCEPTION 'invalid_request' USING ERRCODE = '22023';
    END IF;

    -- Locks, always taken in this order: the client, the provider, then
    -- professionals by id. The client's row makes one client's requests run
    -- one at a time, so they can't book two people for the same time by
    -- asking twice at once. (NO KEY UPDATE: other rows can still refer to the
    -- profile meanwhile.)
    SELECT * INTO v_client FROM public.profiles WHERE id = v_uid FOR NO KEY UPDATE;
    IF NOT FOUND OR v_client.role <> 'customer' THEN
        RAISE EXCEPTION 'clients_only' USING ERRCODE = '42501';
    END IF;

    -- Shared: only keeps the account from being deleted half-way through.
    SELECT * INTO v_provider FROM public.profiles WHERE id = p_provider_id AND role = 'provider' FOR KEY SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'provider_not_found' USING ERRCODE = 'P0002';
    END IF;

    -- Everyone who could take this booking: the professional asked for, or
    -- all who do these services. Their rows stay locked until this booking is
    -- committed or refused, so another request for the same person waits here
    -- and then sees this booking in the checks below.
    v_locked := ARRAY(
        SELECT p.id
        FROM public.professionals p
        WHERE p.provider_id = p_provider_id
          AND (p_professional_id IS NULL OR p.id = p_professional_id)
          AND p.id IN (SELECT f.professional_id FROM private.professionals_for(p_provider_id, p_service_ids) f)
        ORDER BY p.id
        FOR UPDATE);

    -- A retry that raced its own original (e.g. after a timeout) finds the
    -- booking here rather than seeing its own slot as taken.
    SELECT * INTO v_existing FROM public.bookings WHERE id = p_booking_id;
    IF FOUND THEN
        IF v_existing.client_id = v_uid THEN
            RETURN v_existing;
        END IF;
        RAISE EXCEPTION 'invalid_request' USING ERRCODE = '22023';
    END IF;

    -- Starting a new booking abandons any checkout the client didn't finish
    -- (they changed their mind, or went back to change something), so it
    -- never blocks their own new booking.
    FOR v_existing IN
        SELECT * FROM public.bookings b
        WHERE b.client_id = v_uid AND b.status = 'awaiting_payment'
        ORDER BY b.id
        FOR UPDATE
    LOOP
        PERFORM private.close_checkout(v_existing, 'client', 'replaced');
    END LOOP;

    SELECT * INTO v_settings FROM public.provider_booking_settings WHERE provider_id = p_provider_id;
    IF NOT FOUND OR NOT v_settings.accepts_bookings OR private.is_unlisted(p_provider_id) OR private.is_blocked_between(auth.uid(), p_provider_id) THEN
        RAISE EXCEPTION 'provider_not_accepting' USING ERRCODE = 'P0001';
    END IF;
    SELECT * INTO v_platform FROM private.platform_settings WHERE id;

    -- Cash is taken unless the provider turned it off and can take cards;
    -- cards once their payout account works and they haven't turned cards off.
    v_card := v_method = 'card';
    IF v_method NOT IN ('cash', 'card')
       OR (v_card AND NOT private.provider_takes_card(v_settings))
       OR (NOT v_card AND NOT private.provider_takes_cash(v_settings)) THEN
        RAISE EXCEPTION 'payment_method_unavailable' USING ERRCODE = 'P0001';
    END IF;

    -- Cash bookings are always requests the provider accepts, and never carry
    -- a late-cancellation / no-show fee. The provider's approval and fee
    -- settings apply to bookings paid in the app.
    v_approval := NOT v_card OR v_settings.requires_approval;
    v_late_fee_pct := CASE WHEN v_card THEN v_settings.cancellation_fee_percent ELSE 0 END;

    -- Price and length come from the database, never from the client.
    SELECT sum(r.duration_minutes), sum(r.price_cents)
    INTO v_duration, v_subtotal
    FROM private.resolve_services(p_provider_id, p_service_ids) r;

    IF p_expected_total_cents IS DISTINCT FROM v_subtotal THEN
        RAISE EXCEPTION 'price_changed' USING ERRCODE = 'P0001',
            DETAIL = jsonb_build_object('expected_cents', p_expected_total_cents, 'actual_cents', v_subtotal)::text;
    END IF;

    -- Asked again now the rows are locked: the team may have changed while
    -- this request waited. Only people it has locked can be booked.
    v_candidates := ARRAY(
        SELECT f.professional_id FROM private.professionals_for(p_provider_id, p_service_ids) f
        WHERE f.professional_id = ANY (v_locked));
    IF cardinality(v_candidates) = 0 THEN
        IF p_professional_id IS NOT NULL THEN
            RAISE EXCEPTION 'professional_unavailable' USING ERRCODE = 'P0001';
        END IF;
        RAISE EXCEPTION 'no_professional_for_services' USING ERRCODE = 'P0001';
    END IF;

    -- Timing rules, then the slot itself, re-verified under the lock.
    IF p_starts_at < now() + make_interval(mins => v_settings.min_notice_minutes) THEN
        RAISE EXCEPTION 'too_soon' USING ERRCODE = 'P0001',
            DETAIL = jsonb_build_object('min_notice_minutes', v_settings.min_notice_minutes)::text;
    END IF;
    v_local_day := (p_starts_at AT TIME ZONE v_settings.time_zone)::date;
    IF v_local_day > (now() AT TIME ZONE v_settings.time_zone)::date + v_settings.max_advance_days THEN
        RAISE EXCEPTION 'too_far_ahead' USING ERRCODE = 'P0001',
            DETAIL = jsonb_build_object('max_advance_days', v_settings.max_advance_days)::text;
    END IF;
    -- Stripe can hold card funds for a limited time, so card payments are
    -- for appointments within card_max_advance_days.
    IF v_card AND p_starts_at > now() + make_interval(days => v_platform.card_max_advance_days) THEN
        RAISE EXCEPTION 'card_too_far_ahead' USING ERRCODE = 'P0001',
            DETAIL = jsonb_build_object('max_days', v_platform.card_max_advance_days)::text;
    END IF;

    -- Who takes it: the professional asked for, or whoever is free then with
    -- the least booked that day (then the fewest bookings ahead of them).
    v_day_start := v_local_day::timestamp AT TIME ZONE v_settings.time_zone;
    v_day_end := (v_local_day + 1)::timestamp AT TIME ZONE v_settings.time_zone;
    SELECT p.* INTO v_professional
    FROM private.professional_slots(p_provider_id, v_duration, v_local_day, v_local_day, v_candidates) s
    JOIN public.professionals p ON p.id = s.professional_id
    WHERE s.slot_start = p_starts_at
    ORDER BY (SELECT coalesce(sum(b.duration_minutes), 0) FROM public.bookings b
              WHERE b.professional_id = p.id
                AND b.starts_at >= v_day_start AND b.starts_at < v_day_end
                AND b.status IN ('awaiting_payment', 'pending', 'confirmed', 'completed')),
             (SELECT count(*) FROM public.bookings b
              WHERE b.professional_id = p.id
                AND b.starts_at >= now()
                AND b.status IN ('awaiting_payment', 'pending', 'confirmed')),
             p.id
    LIMIT 1;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'slot_unavailable' USING ERRCODE = 'P0001';
    END IF;
    v_ends_at := p_starts_at + make_interval(mins => v_duration);

    -- A client can't be in two places at once, and can't hoard a calendar.
    IF EXISTS (
        SELECT 1 FROM public.bookings b
        WHERE b.client_id = v_uid
          AND b.status IN ('awaiting_payment', 'pending', 'confirmed')
          AND tstzrange(b.starts_at, b.ends_at, '[)') && tstzrange(p_starts_at, v_ends_at, '[)')) THEN
        RAISE EXCEPTION 'client_overlap' USING ERRCODE = 'P0001';
    END IF;
    IF (SELECT count(*) FROM public.bookings b
        WHERE b.client_id = v_uid
          AND b.provider_id = p_provider_id
          AND b.status IN ('awaiting_payment', 'pending', 'confirmed')
          AND b.starts_at > now()) >= 5 THEN
        RAISE EXCEPTION 'too_many_bookings' USING ERRCODE = 'P0001';
    END IF;

    -- Where the appointment happens.
    IF p_location_type = 'studio' THEN
        v_address_text := nullif(btrim(v_provider.address_text), '');
        IF NOT v_settings.offers_studio OR v_address_text IS NULL THEN
            RAISE EXCEPTION 'studio_unavailable' USING ERRCODE = 'P0001';
        END IF;
    ELSIF p_location_type = 'client' THEN
        IF NOT v_settings.offers_mobile THEN
            RAISE EXCEPTION 'mobile_unavailable' USING ERRCODE = 'P0001';
        END IF;
        v_address_text := private.format_client_address(p_address);
        v_address := jsonb_build_object(
            'line1', btrim(p_address ->> 'line1'),
            'unit', nullif(btrim(coalesce(p_address ->> 'unit', '')), ''),
            'suburb', btrim(p_address ->> 'suburb'),
            'state', upper(btrim(p_address ->> 'state')),
            'postcode', btrim(p_address ->> 'postcode'));
        IF p_latitude IS NULL OR p_longitude IS NULL
           OR p_latitude NOT BETWEEN -90 AND 90 OR p_longitude NOT BETWEEN -180 AND 180 THEN
            RAISE EXCEPTION 'address_invalid' USING ERRCODE = '22023';
        END IF;
        v_point := public.st_setsrid(public.st_makepoint(p_longitude, p_latitude), 4326)::public.geography;
        IF v_provider.coordinates IS NOT NULL THEN
            v_distance := round((public.st_distance(v_provider.coordinates, v_point) / 1000.0)::numeric, 2);
        END IF;
        IF v_settings.travel_radius_km IS NOT NULL THEN
            IF v_distance IS NULL THEN
                RAISE EXCEPTION 'service_area_unavailable' USING ERRCODE = 'P0001';
            END IF;
            IF v_distance > v_settings.travel_radius_km THEN
                RAISE EXCEPTION 'outside_service_area' USING ERRCODE = 'P0001',
                    DETAIL = jsonb_build_object('distance_km', v_distance, 'radius_km', v_settings.travel_radius_km)::text;
            END IF;
        END IF;
    ELSE
        RAISE EXCEPTION 'invalid_request' USING ERRCODE = '22023';
    END IF;

    v_phone := private.normalize_phone(p_client_phone);
    IF char_length(v_client_notes) > 500 OR char_length(v_access_notes) > 300 THEN
        RAISE EXCEPTION 'notes_too_long' USING ERRCODE = '22023';
    END IF;
    v_client_name := nullif(btrim(concat_ws(' ', btrim(v_client.first_name), btrim(v_client.last_name))), '');

    -- Myglo's commission, charged to the provider (never the client) on
    -- bookings paid in the app only. Each provider's fee-free period starts
    -- when their card payments were first enabled.
    IF v_card AND v_platform.platform_fee_percent > 0 THEN
        SELECT a.first_enabled_at INTO v_fee_free_from
        FROM private.provider_payout_accounts a WHERE a.provider_id = p_provider_id;
        IF now() >= coalesce(v_fee_free_from, now()) + make_interval(days => v_platform.fee_free_days) THEN
            v_fee_percent := v_platform.platform_fee_percent;
            v_fee := round(v_subtotal * v_fee_percent / 100.0)::integer;
        END IF;
    END IF;

    INSERT INTO public.bookings (
        id, reference, client_id, provider_id, professional_id, professional_name, professional_requested,
        status, starts_at, ends_at, blocked_until, time_zone,
        duration_minutes, buffer_minutes, location_type, address_text, address, access_notes, location,
        distance_km, provider_name, client_name, client_phone, client_notes, subtotal_cents,
        platform_fee_cents, platform_fee_percent, total_cents, payment_method, payment_status,
        requires_approval, cancellation_window_hours, cancellation_fee_percent, hold_expires_at)
    VALUES (
        p_booking_id, private.new_booking_reference(), v_uid, p_provider_id, v_professional.id,
        CASE WHEN (SELECT count(*) FROM public.professionals t WHERE t.provider_id = p_provider_id) > 1
             THEN v_professional.name END,
        p_professional_id IS NOT NULL,
        CASE WHEN v_card THEN 'awaiting_payment' WHEN v_approval THEN 'pending' ELSE 'confirmed' END,
        p_starts_at, v_ends_at, v_ends_at + make_interval(mins => v_settings.buffer_minutes), v_settings.time_zone,
        v_duration, v_settings.buffer_minutes, p_location_type, v_address_text, v_address,
        CASE WHEN p_location_type = 'client' THEN v_access_notes END, v_point, v_distance,
        coalesce(nullif(btrim(v_provider.provider_name), ''),
                 nullif(btrim(concat_ws(' ', btrim(v_provider.first_name), btrim(v_provider.last_name))), ''),
                 'Provider'),
        coalesce(v_client_name, 'Client'), v_phone, v_client_notes, v_subtotal,
        v_fee, v_fee_percent, v_subtotal, v_method,
        CASE WHEN v_card THEN 'requires_payment' ELSE 'pending' END,
        v_approval, v_settings.cancellation_window_hours, v_late_fee_pct,
        CASE WHEN v_card THEN now() + make_interval(mins => v_platform.checkout_hold_minutes) END)
    RETURNING * INTO v_booking;

    INSERT INTO public.booking_items (booking_id, service_id, position, service_name, category, duration_minutes, price_cents)
    SELECT v_booking.id, r.service_id, r.ord, r.service_name, r.category, r.duration_minutes, r.price_cents
    FROM private.resolve_services(p_provider_id, p_service_ids) r;

    INSERT INTO public.booking_payments (booking_id, method, status, amount_cents, platform_fee_cents, capture_method)
    VALUES (v_booking.id, v_method, 'pending', v_booking.total_cents, v_booking.platform_fee_cents,
            CASE WHEN v_card THEN CASE WHEN v_approval THEN 'manual' ELSE 'automatic' END END);

    -- A card booking only becomes a booking (and is announced) once it's
    -- paid; until then it's recorded as a checkout.
    PERFORM private.on_booking_event(
        v_booking,
        CASE WHEN v_card THEN 'checkout_started' WHEN v_booking.status = 'pending' THEN 'requested' ELSE 'booked' END,
        'client',
        NULL,
        jsonb_build_object('payment_method', v_method, 'payment_status', v_booking.payment_status,
                           'total_cents', v_booking.total_cents));

    RETURN v_booking;
EXCEPTION
    -- Belt and braces: the exclusion constraint caught an overlap the check
    -- above should already have rejected.
    WHEN exclusion_violation THEN
        RAISE EXCEPTION 'slot_unavailable' USING ERRCODE = 'P0001';
END;
$function$;

REVOKE ALL ON FUNCTION public.create_booking(uuid, uuid, uuid[], timestamptz, text, text, integer, text, jsonb,
    double precision, double precision, text, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_booking(uuid, uuid, uuid[], timestamptz, text, text, integer, text, jsonb,
    double precision, double precision, text, text, uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 8. Moving a booking to another professional.
-- ---------------------------------------------------------------------------

-- The caller's team against one of their bookings, for choosing who takes it.
CREATE FUNCTION public.get_booking_professional_options(p_booking_id uuid)
RETURNS TABLE (professional_id uuid, name text, title text, photo_url text,
               does_services boolean, is_free boolean, is_working boolean)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
    v_uid     uuid := auth.uid();
    v_booking public.bookings%ROWTYPE;
    v_starts  timestamp;
    v_ends    timestamp;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'not_authenticated' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_booking FROM public.bookings b WHERE b.id = p_booking_id;
    IF NOT FOUND OR v_booking.provider_id IS DISTINCT FROM v_uid
       OR v_booking.status IN ('awaiting_payment', 'checkout_expired') THEN
        RAISE EXCEPTION 'booking_not_found' USING ERRCODE = 'P0002';
    END IF;
    v_starts := v_booking.starts_at AT TIME ZONE v_booking.time_zone;
    v_ends := v_booking.ends_at AT TIME ZONE v_booking.time_zone;

    RETURN QUERY
    SELECT p.id, p.name, p.title, p.photo_url,
           p.id IN (SELECT f.professional_id FROM private.professionals_for(v_uid, ARRAY(
                        SELECT i.service_id FROM public.booking_items i
                        WHERE i.booking_id = p_booking_id AND i.service_id IS NOT NULL)) f),
           NOT EXISTS (
               SELECT 1 FROM public.bookings b
               WHERE b.professional_id = p.id
                 AND b.id <> p_booking_id
                 AND b.status IN ('awaiting_payment', 'pending', 'confirmed')
                 AND tstzrange(b.starts_at, b.blocked_until, '[)')
                     && tstzrange(v_booking.starts_at, v_booking.blocked_until, '[)')),
           EXISTS (
               SELECT 1 FROM private.professional_shifts(v_uid) sh
               WHERE sh.professional_id = p.id
                 AND sh.weekday = extract(isodow FROM v_starts)::smallint
                 AND v_starts::date + sh.opens_at <= v_starts
                 AND v_starts::date + sh.closes_at >= v_ends)
           AND NOT EXISTS (
               SELECT 1 FROM public.provider_time_off t
               WHERE t.provider_id = v_uid
                 AND (t.professional_id IS NULL OR t.professional_id = p.id)
                 AND tstzrange(t.starts_at, t.ends_at, '[)') && tstzrange(v_booking.starts_at, v_booking.ends_at, '[)'))
    FROM public.professionals p
    WHERE p.provider_id = v_uid AND p.is_active
    ORDER BY p.is_owner DESC, p.created_at, p.id;
END;
$function$;

-- Gives one of the caller's bookings to another professional and tells the
-- client. They must do the services and be free; working outside their usual
-- hours is the salon's call.
CREATE FUNCTION public.assign_booking_professional(p_booking_id uuid, p_professional_id uuid)
RETURNS public.bookings
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
    v_uid          uuid := auth.uid();
    v_booking      public.bookings%ROWTYPE;
    v_professional public.professionals%ROWTYPE;
    v_from         text;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'not_authenticated' USING ERRCODE = '42501';
    END IF;

    -- The same lock create_booking takes, in the same order (professional,
    -- then booking), so this can't cross with a client booking them.
    SELECT * INTO v_professional FROM public.professionals p
    WHERE p.id = p_professional_id AND p.provider_id = v_uid AND p.is_active
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'professional_unavailable' USING ERRCODE = 'P0001';
    END IF;

    SELECT * INTO v_booking FROM public.bookings b WHERE b.id = p_booking_id FOR UPDATE;
    IF NOT FOUND OR v_booking.provider_id IS DISTINCT FROM v_uid
       OR v_booking.status IN ('awaiting_payment', 'checkout_expired') THEN
        RAISE EXCEPTION 'booking_not_found' USING ERRCODE = 'P0002';
    END IF;
    IF v_booking.status NOT IN ('pending', 'confirmed') THEN
        RAISE EXCEPTION 'booking_not_assignable' USING ERRCODE = 'P0001';
    END IF;
    IF v_booking.professional_id = p_professional_id THEN
        RETURN v_booking;
    END IF;

    IF p_professional_id NOT IN (
        SELECT f.professional_id FROM private.professionals_for(v_uid, ARRAY(
            SELECT i.service_id FROM public.booking_items i
            WHERE i.booking_id = p_booking_id AND i.service_id IS NOT NULL)) f) THEN
        RAISE EXCEPTION 'professional_lacks_services' USING ERRCODE = 'P0001';
    END IF;

    v_from := v_booking.professional_name;
    -- bookings_no_overlap refuses this if they're busy.
    UPDATE public.bookings b
    SET professional_id = v_professional.id,
        professional_name = v_professional.name,
        professional_requested = false,
        updated_at = now()
    WHERE b.id = p_booking_id
    RETURNING * INTO v_booking;

    PERFORM private.on_booking_event(v_booking, 'reassigned', 'provider', v_booking.status,
        jsonb_build_object('from', v_from, 'to', v_professional.name));
    RETURN v_booking;
EXCEPTION
    WHEN exclusion_violation THEN
        RAISE EXCEPTION 'professional_busy' USING ERRCODE = 'P0001';
END;
$function$;

-- ---------------------------------------------------------------------------
-- 9. Managing the team.
-- ---------------------------------------------------------------------------

-- Adds or updates one of the caller's professionals with their services and
-- hours, all or nothing. The app makes the id, so sending it again after a
-- lost reply updates the same person.
CREATE FUNCTION public.save_professional(
    p_id               uuid,
    p_name             text,
    p_title            text,
    p_photo_url        text,
    p_is_active        boolean,
    p_all_services     boolean,
    p_service_ids      uuid[],
    p_uses_salon_hours boolean,
    p_hours            jsonb)
RETURNS public.professionals
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
    v_uid     uuid := auth.uid();
    v_profile public.profiles%ROWTYPE;
    v_current public.professionals%ROWTYPE;
    v_saved   public.professionals%ROWTYPE;
    v_name    text := btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g'));
    v_title   text := nullif(btrim(regexp_replace(coalesce(p_title, ''), '\s+', ' ', 'g')), '');
    v_photo   text := nullif(btrim(p_photo_url), '');
    v_folder  text := '/storage/v1/object/public/professional-photos/' || v_uid::text || '/';
    v_services uuid[] := coalesce(p_service_ids, '{}'::uuid[]);
BEGIN
    SELECT * INTO v_profile FROM public.profiles WHERE id = v_uid AND role = 'provider';
    IF v_uid IS NULL OR NOT FOUND THEN
        RAISE EXCEPTION 'providers_only' USING ERRCODE = '42501';
    END IF;
    IF p_id IS NULL OR p_is_active IS NULL OR p_all_services IS NULL OR p_uses_salon_hours IS NULL
       OR char_length(v_title) > 60 THEN
        RAISE EXCEPTION 'invalid_request' USING ERRCODE = '22023';
    END IF;
    IF char_length(v_name) NOT BETWEEN 1 AND 60 THEN
        RAISE EXCEPTION 'professional_name_invalid' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO v_current FROM public.professionals WHERE id = p_id FOR UPDATE;
    IF FOUND AND v_current.provider_id <> v_uid THEN
        RAISE EXCEPTION 'professional_not_found' USING ERRCODE = 'P0002';
    END IF;
    IF v_current.id IS NULL
       AND (SELECT count(*) FROM public.professionals p WHERE p.provider_id = v_uid) >= 30 THEN
        RAISE EXCEPTION 'team_full' USING ERRCODE = 'P0001', DETAIL = jsonb_build_object('max', 30)::text;
    END IF;

    -- A photo is a file the provider uploaded for their team, or what was
    -- there already (the owner starts with their profile photo).
    IF v_photo IS NOT NULL
       AND v_photo IS DISTINCT FROM v_current.photo_url
       AND v_photo IS DISTINCT FROM v_profile.profile_pic
       AND (char_length(v_photo) > 600
            OR v_photo !~ '^https://[^/?#]+/'
            OR strpos(v_photo, v_folder) = 0
            OR split_part(substr(v_photo, strpos(v_photo, v_folder) + char_length(v_folder)), '?', 1) !~ '^[A-Za-z0-9._-]+$') THEN
        RAISE EXCEPTION 'invalid_request' USING ERRCODE = '22023';
    END IF;

    IF NOT p_all_services THEN
        IF cardinality(v_services) = 0 THEN
            RAISE EXCEPTION 'professional_services_required' USING ERRCODE = '22023';
        END IF;
        IF cardinality(v_services) > 500 OR EXISTS (
            SELECT 1 FROM unnest(v_services) AS u(id)
            WHERE NOT EXISTS (SELECT 1 FROM public.services s WHERE s.id = u.id AND s.provider_id = v_uid)) THEN
            RAISE EXCEPTION 'invalid_services' USING ERRCODE = '22023';
        END IF;
    END IF;
    IF NOT p_uses_salon_hours
       AND (p_hours IS NULL OR jsonb_typeof(p_hours) <> 'array' OR jsonb_array_length(p_hours) NOT BETWEEN 1 AND 21) THEN
        RAISE EXCEPTION 'working_hours_invalid' USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.professionals AS p
        (id, provider_id, name, title, photo_url, is_active, all_services, uses_salon_hours)
    VALUES (p_id, v_uid, v_name, v_title, v_photo, p_is_active, p_all_services, p_uses_salon_hours)
    ON CONFLICT (id) DO UPDATE
    SET name = excluded.name,
        title = excluded.title,
        photo_url = excluded.photo_url,
        is_active = excluded.is_active,
        all_services = excluded.all_services,
        uses_salon_hours = excluded.uses_salon_hours,
        updated_at = now()
    WHERE p.provider_id = v_uid
    RETURNING * INTO v_saved;
    IF v_saved.id IS NULL THEN
        RAISE EXCEPTION 'professional_not_found' USING ERRCODE = 'P0002';
    END IF;

    DELETE FROM public.professional_services ps WHERE ps.professional_id = p_id;
    IF NOT p_all_services THEN
        INSERT INTO public.professional_services (professional_id, service_id)
        SELECT DISTINCT p_id, u.id FROM unnest(v_services) AS u(id);
    END IF;

    DELETE FROM public.professional_working_hours h WHERE h.professional_id = p_id;
    IF NOT p_uses_salon_hours THEN
        BEGIN
            INSERT INTO public.professional_working_hours (professional_id, weekday, opens_at, closes_at)
            SELECT p_id, (e ->> 'weekday')::smallint, (e ->> 'opens_at')::time, (e ->> 'closes_at')::time
            FROM jsonb_array_elements(p_hours) AS e;
        EXCEPTION
            WHEN exclusion_violation OR unique_violation THEN
                RAISE EXCEPTION 'working_hours_overlap' USING ERRCODE = '22023';
            WHEN check_violation OR not_null_violation OR data_exception THEN
                RAISE EXCEPTION 'working_hours_invalid' USING ERRCODE = '22023';
        END;
    END IF;

    RETURN v_saved;
END;
$function$;

-- Removes one of the caller's professionals. Refused while they have bookings
-- to do (move or cancel those first), and for the last one: a provider
-- without anyone couldn't be booked at all.
CREATE FUNCTION public.delete_professional(p_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
    v_uid      uuid := auth.uid();
    v_team     uuid[];
    v_bookings integer;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'not_authenticated' USING ERRCODE = '42501';
    END IF;

    -- The whole team, so two removals at once can't leave nobody, and no new
    -- booking can be made with them meanwhile.
    v_team := ARRAY(
        SELECT p.id FROM public.professionals p WHERE p.provider_id = v_uid ORDER BY p.id FOR UPDATE);
    IF NOT coalesce(p_id = ANY (v_team), false) THEN
        RAISE EXCEPTION 'professional_not_found' USING ERRCODE = 'P0002';
    END IF;

    SELECT count(*) INTO v_bookings
    FROM public.bookings b
    WHERE b.professional_id = p_id AND b.status IN ('awaiting_payment', 'pending', 'confirmed');
    IF v_bookings > 0 THEN
        RAISE EXCEPTION 'professional_has_bookings' USING ERRCODE = 'P0001',
            DETAIL = jsonb_build_object('count', v_bookings)::text;
    END IF;
    IF cardinality(v_team) = 1 THEN
        RAISE EXCEPTION 'last_professional' USING ERRCODE = 'P0001';
    END IF;

    DELETE FROM public.professionals p WHERE p.id = p_id;
END;
$function$;

-- Sets which of the caller's professionals do one service, from the service's
-- side. People who do every service always do; the rest do it if listed.
CREATE FUNCTION public.set_service_professionals(p_service_id uuid, p_professional_ids uuid[])
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
    v_uid     uuid := auth.uid();
    v_wanted  uuid[] := coalesce(p_professional_ids, '{}'::uuid[]);
    v_changed uuid[];
BEGIN
    IF v_uid IS NULL OR NOT EXISTS (
        SELECT 1 FROM public.services s WHERE s.id = p_service_id AND s.provider_id = v_uid) THEN
        RAISE EXCEPTION 'invalid_services' USING ERRCODE = '22023';
    END IF;

    v_changed := ARRAY(
        SELECT p.id
        FROM public.professionals p
        WHERE p.provider_id = v_uid
          AND NOT p.all_services
          AND (p.id = ANY (v_wanted)) IS DISTINCT FROM EXISTS (
              SELECT 1 FROM public.professional_services ps
              WHERE ps.professional_id = p.id AND ps.service_id = p_service_id)
        ORDER BY p.id
        FOR UPDATE);
    IF cardinality(v_changed) = 0 THEN
        RETURN;
    END IF;

    DELETE FROM public.professional_services ps
    WHERE ps.service_id = p_service_id AND ps.professional_id = ANY (v_changed)
      AND NOT (ps.professional_id = ANY (v_wanted));
    INSERT INTO public.professional_services (professional_id, service_id)
    SELECT c.id, p_service_id FROM unnest(v_changed) AS c(id) WHERE c.id = ANY (v_wanted)
    ON CONFLICT DO NOTHING;
    -- Moves availability_version.
    UPDATE public.professionals p SET updated_at = now() WHERE p.id = ANY (v_changed);
END;
$function$;

REVOKE ALL ON FUNCTION public.get_booking_professional_options(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.assign_booking_professional(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.save_professional(uuid, text, text, text, boolean, boolean, uuid[], boolean, jsonb) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delete_professional(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.set_service_professionals(uuid, uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_booking_professional_options(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.assign_booking_professional(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.save_professional(uuid, text, text, text, boolean, boolean, uuid[], boolean, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delete_professional(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_service_professionals(uuid, uuid[]) TO authenticated;

REVOKE ALL ON FUNCTION private.owner_professional_name(public.profiles) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.sync_owner_professional() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.name_upcoming_bookings() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.professional_shifts(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.professionals_for(uuid, uuid[]) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.professional_slots(uuid, integer, date, date, uuid[]) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.available_slots(uuid, integer, date, date, uuid[]) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 10. Reading bookings: who they're with.
-- ---------------------------------------------------------------------------

CREATE OR REPLACE VIEW public.booking_details WITH (security_invoker = true) AS
SELECT b.id,
       b.reference,
       b.client_id,
       b.provider_id,
       CASE WHEN b.status = 'pending' AND coalesce(b.respond_by, b.starts_at) <= now() THEN 'expired'
            ELSE b.status END AS status,
       b.starts_at,
       b.ends_at,
       b.time_zone,
       (b.starts_at AT TIME ZONE b.time_zone) AS starts_at_local,
       (b.ends_at AT TIME ZONE b.time_zone) AS ends_at_local,
       b.duration_minutes,
       b.location_type,
       b.address_text,
       b.address,
       b.access_notes,
       public.st_y(b.location::public.geometry) AS latitude,
       public.st_x(b.location::public.geometry) AS longitude,
       b.distance_km,
       b.provider_name,
       pp.profile_pic AS provider_avatar_url,
       b.client_name,
       cp.profile_pic AS client_avatar_url,
       b.client_phone,
       b.client_notes,
       b.subtotal_cents,
       b.total_cents,
       b.currency,
       b.payment_method,
       b.payment_status,
       b.requires_approval,
       b.cancellation_window_hours,
       b.cancellation_fee_percent,
       b.starts_at - make_interval(hours => b.cancellation_window_hours::integer) AS free_cancellation_until,
       b.decline_reason,
       b.responded_at,
       b.cancelled_by,
       b.cancellation_reason,
       b.cancelled_at,
       b.late_cancellation,
       b.cancellation_fee_cents,
       b.completed_at,
       b.created_at,
       b.updated_at,
       coalesce((
           SELECT jsonb_agg(jsonb_build_object(
                      'service_id', i.service_id,
                      'name', i.service_name,
                      'category', i.category,
                      'duration_minutes', i.duration_minutes,
                      'price_cents', i.price_cents) ORDER BY i.position)
           FROM public.booking_items i
           WHERE i.booking_id = b.id), '[]'::jsonb) AS items,
       CASE WHEN b.provider_id = (SELECT auth.uid()) THEN b.platform_fee_cents END AS platform_fee_cents,
       rv.id AS review_id,
       rv.rating AS review_rating,
       b.hold_expires_at,
       coalesce(b.respond_by, CASE WHEN b.status = 'pending' THEN b.starts_at END) AS respond_by,
       pay.card_brand,
       pay.card_last4,
       pay.wallet,
       coalesce(pay.amount_refunded_cents, 0) AS amount_refunded_cents,
       pay.authorization_expires_at,
       coalesce((SELECT sum(r.amount_cents) FROM public.booking_refunds r
                 WHERE r.booking_id = b.id AND r.status = 'pending'), 0)::integer AS refund_pending_cents,
       CASE WHEN b.provider_id = (SELECT auth.uid()) THEN st.status END AS settlement_status,
       CASE WHEN b.provider_id = (SELECT auth.uid()) THEN st.transfer_cents - st.reversed_cents END AS payout_cents,
       b.professional_id,
       b.professional_name,
       pro.photo_url AS professional_photo_url,
       b.professional_requested
FROM public.bookings b
LEFT JOIN public.public_profiles pp ON pp.id = b.provider_id
LEFT JOIN public.public_profiles cp ON cp.id = b.client_id
LEFT JOIN public.reviews rv ON rv.booking_id = b.id
LEFT JOIN public.booking_settlements st ON st.booking_id = b.id
LEFT JOIN public.professionals pro ON pro.id = b.professional_id
LEFT JOIN LATERAL (
    SELECT p.card_brand, p.card_last4, p.wallet, p.amount_refunded_cents, p.authorization_expires_at
    FROM public.booking_payments p
    WHERE p.booking_id = b.id
    ORDER BY p.created_at DESC
    LIMIT 1) pay ON true;

-- ---------------------------------------------------------------------------
-- 11. Notifications say who the booking is with.
-- ---------------------------------------------------------------------------

ALTER TABLE public.notifications
    DROP CONSTRAINT notifications_kind,
    ADD CONSTRAINT notifications_kind CHECK (kind IN (
        'booking_request', 'booking_new', 'booking_requested', 'booking_confirmed', 'booking_declined',
        'booking_cancelled', 'booking_expired', 'booking_completed', 'booking_no_show', 'booking_reminder',
        'booking_request_reminder', 'booking_updated', 'review_received', 'review_updated', 'review_thanks',
        'review_reply', 'payments_ready', 'payments_action_needed', 'payment_refunded', 'payout_paid',
        'payout_failed', 'booking_disputed'));

CREATE FUNCTION pg_temp.patch_function(p_function regprocedure, p_from text, p_to text)
RETURNS void
LANGUAGE plpgsql
AS $function$
DECLARE
    v_def   text := pg_get_functiondef(p_function);
    v_count integer := (length(v_def) - length(replace(v_def, p_from, ''))) / length(p_from);
BEGIN
    IF v_count <> 1 THEN
        RAISE EXCEPTION 'patch of % matched % times', p_function, v_count;
    END IF;
    EXECUTE replace(v_def, p_from, p_to);
END;
$function$;

-- v_with: ' with Mia', for messages about the booking; v_salon: 'Mia at Glow
-- Studio', where a message says who the client is seeing. Both read as before
-- when the salon has one professional.
SELECT pg_temp.patch_function('private.on_booking_event(public.bookings, text, text, text, jsonb)',
$from$    v_by       text;
$from$,
$to$    v_by       text;
    v_with     text := coalesce(' with ' || p_booking.professional_name, '');
    v_salon    text := coalesce(p_booking.professional_name || ' at ', '') || p_booking.provider_name;
$to$);
SELECT pg_temp.patch_function('private.on_booking_event(public.bookings, text, text, text, jsonb)',
    $from$format('%s requested %s on %s. ', p_booking.client_name, v_services, v_when)$from$,
    $to$format('%s requested %s%s on %s. ', p_booking.client_name, v_services, v_with, v_when)$to$);
SELECT pg_temp.patch_function('private.on_booking_event(public.bookings, text, text, text, jsonb)',
$from$format('%s will confirm your %s appointment soon. We''ll let you know as soon as they reply.',
                       p_booking.provider_name, v_when)$from$,
$to$format('%s will confirm your %s appointment%s soon. We''ll let you know as soon as they reply.',
                       p_booking.provider_name, v_when, v_with)$to$);
SELECT pg_temp.patch_function('private.on_booking_event(public.bookings, text, text, text, jsonb)',
    $from$format('%s booked %s on %s.', p_booking.client_name, v_services, v_when)$from$,
    $to$format('%s booked %s%s on %s.', p_booking.client_name, v_services, v_with, v_when)$to$);
SELECT pg_temp.patch_function('private.on_booking_event(public.bookings, text, text, text, jsonb)',
    $from$format('%s with %s on %s. ', v_services, p_booking.provider_name, v_when)$from$,
    $to$format('%s with %s on %s. ', v_services, v_salon, v_when)$to$);
SELECT pg_temp.patch_function('private.on_booking_event(public.bookings, text, text, text, jsonb)',
    $from$format('%s accepted your request for %s. ', p_booking.provider_name, v_when)$from$,
    $to$format('%s accepted your request for %s%s. ', p_booking.provider_name, v_when, v_with)$to$);
SELECT pg_temp.patch_function('private.on_booking_event(public.bookings, text, text, text, jsonb)',
    $from$format('%s cancelled %s on %s.', p_booking.client_name, v_services, v_when)$from$,
    $to$format('%s cancelled %s%s on %s.', p_booking.client_name, v_services, v_with, v_when)$to$);
SELECT pg_temp.patch_function('private.on_booking_event(public.bookings, text, text, text, jsonb)',
    $from$format('%s with %s on %s.', v_services, p_booking.provider_name, v_when)$from$,
    $to$format('%s with %s on %s.', v_services, v_salon, v_when)$to$);
SELECT pg_temp.patch_function('private.on_booking_event(public.bookings, text, text, text, jsonb)',
    $from$format('%s with %s at %s.', v_services, p_booking.provider_name,$from$,
    $to$format('%s with %s at %s.', v_services, v_salon,$to$);
SELECT pg_temp.patch_function('private.on_booking_event(public.bookings, text, text, text, jsonb)',
$from$        WHEN 'completed' THEN
$from$,
$to$        WHEN 'reassigned' THEN
            IF p_booking.starts_at > now() THEN
                PERFORM private.notify(p_booking.client_id, v_actor, 'booking_updated', 'Change to your booking',
                    format('%s will look after your %s appointment at %s.',
                           p_booking.professional_name, v_when, p_booking.provider_name),
                    p_booking.id, true, v_data);
            END IF;

        WHEN 'completed' THEN
$to$);

SELECT pg_temp.patch_function('public.claim_notification_deliveries(uuid[], integer)',
    $from$'client_name', b.client_name,$from$,
    $to$'client_name', b.client_name,
               'professional_name', b.professional_name,$to$);

-- ---------------------------------------------------------------------------
-- 12. Closing an account.
-- ---------------------------------------------------------------------------

-- The team goes with the profile. Clients keep their receipts, without the
-- names of the people who worked there. The bookings let go of the team
-- before it's deleted: this function has already changed those rows, and
-- Postgres re-checks the foreign keys of a row changed twice in one
-- transaction, which would find the professional gone.
SELECT pg_temp.patch_function('public.delete_account(uuid, boolean)',
$from$    -- Other people's notifications that name this user.
$from$,
$to$    UPDATE public.bookings b
    SET professional_id = NULL, professional_name = NULL
    WHERE b.provider_id = p_user_id AND b.professional_id IS NOT NULL;
    UPDATE public.bookings b
    SET professional_name = NULL
    WHERE b.provider_id = p_user_id AND b.professional_name IS NOT NULL;

    -- Other people's notifications that name this user.
$to$);
SELECT pg_temp.patch_function('public.list_deleted_account_files(uuid, integer)',
    $from$('post-media', 'service-images', 'cover-photos')$from$,
    $to$('post-media', 'service-images', 'cover-photos', 'professional-photos')$to$);

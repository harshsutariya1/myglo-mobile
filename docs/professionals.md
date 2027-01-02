# Professionals

A salon (provider account) has a team, and every booking is with one of its
professionals. This is how that works and where it lives.

## The rules

- **Everyone has a team of at least one.** The first professional is the
  owner, made from the profile when the account becomes a provider. While
  they're the only one, nothing about the app changes: clients aren't asked
  who they want, and bookings don't name anyone.
- **Services.** A professional does every service (including ones added
  later) or only the ones ticked for them. One person does a whole booking,
  so services that nobody does together have to be booked separately.
- **Hours.** A professional works the salon's hours or their own weekly
  hours. Own hours only count while the salon is open, so closing the salon
  for a day closes it for everyone.
- **Time off** is for the whole salon or for one professional.
- **Choosing.** Clients pick someone or "Anyone" on a step of its own, after
  the services. People who don't do all of them are listed last, with what
  they don't do. For "Anyone", the server chooses whoever is free at that
  time with the least booked that day.
- **Changing who does it.** The provider can give a pending or confirmed
  booking to someone else who does the services and is free. The client is
  told in the app, by push and by email.
- **Leaving.** Someone with bookings still to do can't be removed, nor can
  the last person. Pausing them ("Takes bookings" off) stops new bookings
  only. Past bookings keep the name.
- Professionals don't have logins. The salon's account manages everything.

## The booking steps

Services → Professional → Date & time → Review → Payment. The professional
step is skipped (and not counted) when only one person takes bookings. Where
the appointment takes place is chosen on the review, as it doesn't change the
times on offer: a choice when the provider has a studio and travels,
otherwise just the one they offer. A home-visit address is checked against
the travel area there, and again by `create_booking`.

## No double booking

`create_booking` protects each professional's time in three layers:

1. It locks their row in `professionals` (`SELECT ... FOR UPDATE`) until the
   booking is saved or refused. For "Anyone" it locks everyone who does the
   services, always in id order so two requests can't deadlock. A second
   request for the same person waits, then sees the first booking.
2. It checks the time again while it holds the lock.
3. The `bookings_no_overlap` exclusion constraint refuses overlapping
   bookings for a professional, whatever wrote them.

It also locks the client's own row, so one client can't get two overlapping
bookings by sending two requests at once. `assign_booking_professional`
(changing who does a booking) takes the same lock.

## Where things are

| What | Where |
| --- | --- |
| Tables | `professionals`, `professional_services`, `professional_working_hours`; `provider_time_off.professional_id` (null = whole salon); `bookings.professional_id`, `professional_name`, `professional_requested` |
| Changes (RPC only) | `save_professional`, `delete_professional`, `set_service_professionals`, `assign_booking_professional` |
| Free times | `get_available_slots(..., p_professional_id)`, built on `private.professional_slots` |
| Photos | `professional-photos` storage bucket, one folder per provider |
| Checks | `supabase/tests/professionals.sql` |
| App, provider | `lib/src/features/providers/team/`; who does a booking: `providers/home/views/widgets/assign_professional_sheet.dart` |
| App, client | `customers/booking/controllers/booking_team_controller.dart`, `views/select_professional_screen.dart`, `views/widgets/professional_option_tile.dart` |

App versions from before this don't send a professional. They keep working:
the parameter is optional and means "Anyone".

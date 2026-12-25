import 'package:myglo/src/features/shared/bookings/models/working_hours.dart';
import 'package:myglo/src/features/shared/professionals/models/professional.dart';

/// The owner, who does everything during salon hours.
const olive = Professional(id: 'pro-olive', providerId: 'prov-1', name: 'Olive Owens', isOwner: true);

/// Does one service, on Mondays and Tuesdays until 8 pm.
final mia = Professional(
  id: 'pro-mia',
  providerId: 'prov-1',
  name: 'Mia Moss',
  title: 'Lash artist',
  allServices: false,
  serviceIds: const {'svc-1'},
  hours: WeeklySchedule(const [
    WorkingHoursRange(weekday: 1, opensMinutes: 12 * 60, closesMinutes: 20 * 60),
    WorkingHoursRange(weekday: 2, opensMinutes: 12 * 60, closesMinutes: 20 * 60),
  ]),
);

/// Does everything, but isn't taking bookings.
const pausedZoe = Professional(id: 'pro-zoe', providerId: 'prov-1', name: 'Zoe', isActive: false);

import 'package:freezed_annotation/freezed_annotation.dart';

import '../../bookings/models/working_hours.dart';

part 'professional.freezed.dart';

/// Someone clients can book at a provider (`professionals`). Every provider
/// has at least one: the owner, made from their profile.
@freezed
abstract class Professional with _$Professional {
  const Professional._();

  const factory Professional({
    required String id,
    required String providerId,
    required String name,

    /// e.g. `Senior stylist`.
    String? title,
    String? photoUrl,

    /// Takes new bookings. Clients only ever see active professionals.
    @Default(true) bool isActive,
    @Default(false) bool isOwner,

    /// Does every service, including ones added later. Otherwise only
    /// [serviceIds].
    @Default(true) bool allServices,
    @Default(<String>{}) Set<String> serviceIds,

    /// Their own weekly hours, or null when they work whenever the salon is
    /// open. Own hours only count while the salon is open too.
    WeeklySchedule? hours,
  }) = _Professional;

  /// Longest name and title the server accepts.
  static const int maxNameLength = 60;
  static const int maxTitleLength = 60;

  /// Columns, with what they do and their hours, for [Professional.fromRow].
  static const String columns =
      'id, provider_id, name, title, photo_url, is_active, is_owner, all_services, uses_salon_hours, '
      'professional_services(service_id), professional_working_hours(weekday, opens_at, closes_at)';

  factory Professional.fromRow(Map<String, dynamic> row) {
    List<Map<String, dynamic>> nested(String key) => [
          for (final item in row[key] as List? ?? const []) Map<String, dynamic>.from(item as Map),
        ];
    return Professional(
      id: row['id'] as String,
      providerId: row['provider_id'] as String,
      name: row['name'] as String,
      title: row['title'] as String?,
      photoUrl: row['photo_url'] as String?,
      isActive: row['is_active'] as bool? ?? true,
      isOwner: row['is_owner'] as bool? ?? false,
      allServices: row['all_services'] as bool? ?? true,
      serviceIds: {for (final item in nested('professional_services')) item['service_id'] as String},
      hours: row['uses_salon_hours'] as bool? ?? true
          ? null
          : WeeklySchedule(nested('professional_working_hours').map(WorkingHoursRange.fromJson)),
    );
  }

  /// `Mia`, for sentences about them.
  String get firstName => name.split(' ').first;

  /// Whether they do [serviceId].
  bool does(String serviceId) => allServices || serviceIds.contains(serviceId);

  /// Whether they do every one of [ids]: one person does a whole booking.
  bool doesAll(Iterable<String> ids) => allServices || ids.every(serviceIds.contains);

  /// When they can be booked, given the salon's opening hours.
  WeeklySchedule hoursWithin(WeeklySchedule salon) => hours?.within(salon) ?? salon;
}

/// One of the provider's professionals considered for a booking
/// (`get_booking_professional_options`).
class ProfessionalOption {
  const ProfessionalOption({
    required this.id,
    required this.name,
    this.title,
    this.photoUrl,
    required this.doesServices,
    required this.isFree,
    required this.isWorking,
  });

  final String id;
  final String name;
  final String? title;
  final String? photoUrl;

  /// Does everything on the booking.
  final bool doesServices;

  /// Has no other booking then.
  final bool isFree;

  /// The booking is inside their hours and outside any time off. The
  /// provider may still choose them if not.
  final bool isWorking;

  /// The server accepts moving the booking to them.
  bool get canTake => doesServices && isFree;

  factory ProfessionalOption.fromRow(Map<String, dynamic> row) => ProfessionalOption(
        id: row['professional_id'] as String,
        name: row['name'] as String,
        title: row['title'] as String?,
        photoUrl: row['photo_url'] as String?,
        doesServices: row['does_services'] as bool,
        isFree: row['is_free'] as bool,
        isWorking: row['is_working'] as bool,
      );
}

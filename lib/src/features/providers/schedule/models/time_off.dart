/// A block of time the salon, or one professional, can't take bookings
/// (holiday, errand, appointment booked outside Myglo). Private to the
/// provider.
class TimeOffBlock {
  const TimeOffBlock({required this.id, required this.startsAt, required this.endsAt, this.reason, this.professionalId});

  final String id;

  /// Instants (UTC).
  final DateTime startsAt;
  final DateTime endsAt;
  final String? reason;

  /// Who is off; null for the whole salon.
  final String? professionalId;

  factory TimeOffBlock.fromJson(Map<String, dynamic> json) => TimeOffBlock(
        id: json['id'] as String,
        startsAt: DateTime.parse(json['starts_at'] as String).toUtc(),
        endsAt: DateTime.parse(json['ends_at'] as String).toUtc(),
        reason: json['reason'] as String?,
        professionalId: json['professional_id'] as String?,
      );

  /// Whether [professionalId] is off then: they are, or the whole salon is.
  bool appliesTo(String professionalId) => this.professionalId == null || this.professionalId == professionalId;

  /// Whether this block covers [instant].
  bool covers(DateTime instant) => !instant.isBefore(startsAt) && instant.isBefore(endsAt);

  /// Whether it overlaps the range [start, end).
  bool overlaps(DateTime start, DateTime end) => startsAt.isBefore(end) && start.isBefore(endsAt);
}

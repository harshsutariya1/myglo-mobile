import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

/// What a notification is about. Mirrors `notifications.kind`.
enum NotificationKind {
  bookingRequest('booking_request', Icons.mark_email_unread_outlined),

  /// Provider reminder about a request they haven't answered yet.
  bookingRequestReminder('booking_request_reminder', Icons.pending_actions_rounded),
  bookingNew('booking_new', Icons.event_available_rounded),
  bookingRequested('booking_requested', Icons.outgoing_mail),
  bookingConfirmed('booking_confirmed', Icons.check_circle_outline_rounded),
  bookingDeclined('booking_declined', Icons.block_rounded),
  bookingCancelled('booking_cancelled', Icons.event_busy_rounded),
  bookingExpired('booking_expired', Icons.timer_off_outlined),
  bookingCompleted('booking_completed', Icons.favorite_border_rounded),
  bookingNoShow('booking_no_show', Icons.person_off_outlined),
  bookingReminder('booking_reminder', Icons.alarm_rounded),

  /// Client: the salon gave the booking to another professional.
  bookingUpdated('booking_updated', Icons.swap_horiz_rounded),

  /// Provider: a client reviewed one of their bookings.
  reviewReceived('review_received', Icons.star_rounded),

  /// Provider: a client changed their rating.
  reviewUpdated('review_updated', Icons.star_half_rounded),

  /// Client: their own review was posted (also emailed).
  reviewThanks('review_thanks', Icons.rate_review_outlined),

  /// Client: the provider replied to their review.
  reviewReply('review_reply', Icons.reply_rounded),

  /// Provider: their Stripe account can take card payments.
  paymentsReady('payments_ready', Icons.credit_score_rounded),

  /// Provider: Stripe needs more details to keep card payments on.
  paymentsActionNeeded('payments_action_needed', Icons.assignment_late_outlined),

  /// Client: a refund for a booking paid in the app went through.
  paymentRefunded('payment_refunded', Icons.currency_exchange_rounded),

  /// Provider: a payout left for their bank account.
  payoutPaid('payout_paid', Icons.account_balance_outlined),

  /// Provider: a payout couldn't reach their bank.
  payoutFailed('payout_failed', Icons.money_off_csred_outlined),

  /// Provider: a client disputed a payment with their bank.
  bookingDisputed('booking_disputed', Icons.gavel_rounded),
  unknown('unknown', Icons.notifications_none_rounded);

  const NotificationKind(this.key, this.icon);

  final String key;
  final IconData icon;

  static NotificationKind fromKey(String? key) =>
      values.firstWhere((kind) => kind.key == key, orElse: () => unknown);

  /// About the provider's card payments and payouts rather than a booking.
  bool get isAboutPayments =>
      this == paymentsReady || this == paymentsActionNeeded || this == payoutPaid || this == payoutFailed;

  Color color(ColorScheme scheme) => switch (this) {
        bookingNew || bookingConfirmed || bookingCompleted => AppTheme.success,
        bookingRequest || bookingRequestReminder || bookingRequested => AppTheme.warning,
        bookingDeclined || bookingCancelled || bookingNoShow => AppTheme.destructive,
        bookingReminder || bookingUpdated || reviewReply => scheme.primary,
        paymentsReady || payoutPaid || paymentRefunded => AppTheme.success,
        paymentsActionNeeded || bookingDisputed => AppTheme.warning,
        payoutFailed => AppTheme.destructive,
        reviewReceived || reviewUpdated || reviewThanks => AppTheme.warning,
        bookingExpired || unknown => scheme.onSurface.withValues(alpha: 0.55),
      };
}

/// One item in the in-app inbox (`notifications`).
class AppNotification {
  const AppNotification({
    required this.id,
    required this.recipientId,
    required this.kind,
    required this.title,
    required this.body,
    required this.createdAt,
    this.actorId,
    this.bookingId,
    this.readAt,
  });

  final String id;
  final String recipientId;

  /// Who caused it; null for the system (reminders, expiries).
  final String? actorId;
  final NotificationKind kind;
  final String title;
  final String body;
  final String? bookingId;
  final DateTime? readAt;
  final DateTime createdAt;

  bool get isRead => readAt != null;

  factory AppNotification.fromJson(Map<String, dynamic> json) => AppNotification(
        id: json['id'] as String,
        recipientId: json['recipient_id'] as String,
        actorId: json['actor_id'] as String?,
        kind: NotificationKind.fromKey(json['kind'] as String?),
        title: json['title'] as String? ?? '',
        body: json['body'] as String? ?? '',
        bookingId: json['booking_id'] as String?,
        readAt: json['read_at'] == null ? null : DateTime.parse(json['read_at'] as String),
        createdAt: DateTime.parse(json['created_at'] as String),
      );

  AppNotification markedRead(DateTime at) => AppNotification(
        id: id,
        recipientId: recipientId,
        actorId: actorId,
        kind: kind,
        title: title,
        body: body,
        bookingId: bookingId,
        readAt: readAt ?? at,
        createdAt: createdAt,
      );
}

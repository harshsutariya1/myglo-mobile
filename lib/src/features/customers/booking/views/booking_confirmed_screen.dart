import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/skeleton/skeletons.dart';
import '../../../shared/bookings/controllers/booking_controllers.dart';
import '../../../shared/bookings/models/booking.dart';
import '../../../shared/bookings/models/booking_enums.dart';
import '../../../shared/bookings/views/widgets/booking_overview.dart';
import '../../../shared/bookings/views/widgets/booking_pills.dart';
import '../../../shared/bookings/views/widgets/booking_summary.dart';
import '../../../shared/notifications/push/push_prompt_card.dart';
import '../../provider_profile/views/widgets/section_states.dart';

/// Shown after a booking is placed: what happens next, the reference, a
/// summary, and ways to keep it (calendar) or move on.
///
/// [initial] is the booking just created, so nothing loads in between; the
/// screen still refreshes live (e.g. a request accepted while it's open).
class BookingConfirmedScreen extends ConsumerWidget {
  const BookingConfirmedScreen({super.key, required this.bookingId, this.initial});

  final String bookingId;
  final Booking? initial;

  void _home(BuildContext context) => context.goNamed(AppRoute.customerHome.name);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = context.colorScheme;
    final async = ref.watch(bookingDetailsProvider(bookingId));
    final booking = async.value ?? initial;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _home(context);
      },
      child: Scaffold(
        backgroundColor: scheme.surface,
        body: SafeArea(
          child: switch (booking) {
            final booking? => _Confirmation(booking: booking, onHome: () => _home(context)),
            null when async.hasError => Center(
                child: SingleChildScrollView(
                  child: SectionErrorView(
                    title: "We couldn't load your booking",
                    message: describeLoadError(async.error!, subject: 'your booking'),
                    onRetry: () => ref.invalidate(bookingDetailsProvider(bookingId)),
                  ),
                ),
              ),
            null when async.hasValue => Center(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      const SectionEmptyView(
                        icon: Icons.search_off_rounded,
                        title: 'Booking not found',
                        message: "This booking isn't available on your account.",
                      ),
                      FilledButton(onPressed: () => _home(context), child: const Text('Back to home')),
                    ],
                  ),
                ),
              ),
            null => const Shimmer(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Column(
                    children: [
                      SizedBox(height: 40),
                      SkeletonBox.circle(size: 112),
                      SizedBox(height: 24),
                      SkeletonText(style: TextStyle(fontSize: 28), widthFactor: 0.6),
                      SizedBox(height: 28),
                      SkeletonBox(height: 300, borderRadius: 20),
                    ],
                  ),
                ),
              ),
          },
        ),
      ),
    );
  }
}

class _Confirmation extends StatelessWidget {
  const _Confirmation({required this.booking, required this.onHome});

  final Booking booking;
  final VoidCallback onHome;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final pending = booking.status == BookingStatus.pending;
    final confirming = booking.status == BookingStatus.awaitingPayment;
    final total = Formatters.audCents(booking.totalCents);
    final held = booking.paymentStatus == PaymentStatus.authorized;
    final paid = booking.paymentStatus == PaymentStatus.paid && booking.paidInApp;
    final title = switch (booking.status) {
      BookingStatus.awaitingPayment => 'Confirming your payment',
      BookingStatus.checkoutExpired => 'Payment not completed',
      BookingStatus.pending => 'Request sent!',
      BookingStatus.confirmed => "You're booked!",
      _ => 'Booking ${booking.status.label.toLowerCase()}',
    };
    final message = switch (booking.status) {
      BookingStatus.awaitingPayment =>
        "Your bank is confirming the payment. This usually takes a few seconds, and this page updates by itself.",
      BookingStatus.checkoutExpired =>
        "The payment didn't go through in time, so nothing was charged and the time was released. "
            'You can book again from ${booking.providerName}\'s profile.',
      BookingStatus.pending =>
        "${booking.providerName} confirms bookings personally. We'll notify you as soon as they reply. "
            '${held ? '$total is held on your card, not charged, until they accept.' : 'Your time is held in the meantime.'}',
      BookingStatus.confirmed =>
        "${booking.providerName} is expecting you.${paid ? ' You paid $total.' : ''} You'll find this booking under "
            "Bookings, and we'll remind you before your appointment.",
      _ => 'This booking was updated since you made it. See the latest details below.',
    };

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          sliver: SliverList.list(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  tooltip: 'Close',
                  onPressed: onHome,
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
              const SizedBox(height: 4),
              Center(
                child: confirming
                    ? const SizedBox.square(dimension: 128, child: Center(child: CircularProgressIndicator()))
                    : _StatusBadge(status: booking.status),
              ),
              const SizedBox(height: 22),
              Semantics(
                header: true,
                liveRegion: true,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: -0.5, color: scheme.onSurface),
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, height: 1.5, color: scheme.onSurface.withValues(alpha: 0.65)),
                ),
              ),
              const SizedBox(height: 26),
              BookingOverviewCard(booking: booking),
              const SizedBox(height: 14),
              BookingPriceCard(booking: booking),
              if (booking.status.isActive) const PushPromptCard.booking(margin: EdgeInsets.only(top: 14)),
              if (pending) ...[
                const SizedBox(height: 14),
                const BookingNotice(
                  icon: Icons.notifications_active_outlined,
                  color: AppTheme.warning,
                  title: 'Keep an eye on your notifications',
                  body: "If the provider can't take this time, you'll be told straight away so you can pick another.",
                ),
              ],
            ],
          ),
        ),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (booking.status.isActive) ...[
                  AddToCalendarButton(booking: booking),
                  const SizedBox(height: 10),
                ],
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    onPressed: () => context.goNamed(AppRoute.bookings.name),
                    style: FilledButton.styleFrom(
                      backgroundColor: scheme.onSurface,
                      foregroundColor: scheme.surface,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      textStyle: const TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: const Text('View my bookings'),
                  ),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: onHome,
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.onSurface.withValues(alpha: 0.7),
                    textStyle: const TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: const Text('Back to home'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Animated badge with soft rings: a check once booked, an hourglass while a
/// request waits, or the status's own icon and colour when the booking
/// changed since it was made (declined, cancelled, expired, not paid).
class _StatusBadge extends StatefulWidget {
  const _StatusBadge({required this.status});

  final BookingStatus status;

  @override
  State<_StatusBadge> createState() => _StatusBadgeState();
}

class _StatusBadgeState extends State<_StatusBadge> with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (_controller.isDismissed) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final style = bookingStatusStyle(widget.status, scheme);
    final (colors, icon) = switch (widget.status) {
      BookingStatus.confirmed || BookingStatus.completed => ([scheme.primary, scheme.secondary], Icons.check_rounded),
      BookingStatus.pending ||
      BookingStatus.awaitingPayment => ([AppTheme.warning, AppTheme.burntOrange], Icons.hourglass_top_rounded),
      _ => ([style.color, Color.lerp(style.color, Colors.black, 0.25)!], style.icon),
    };
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = Curves.easeOutBack.transform(_controller.value.clamp(0.0, 1.0));
          final ring = Curves.easeOut.transform(_controller.value);
          return SizedBox.square(
            dimension: 128,
            child: Stack(
              alignment: Alignment.center,
              children: [
                for (final (scale, alpha) in [(1.0, 0.10), (0.78, 0.16)])
                  Transform.scale(
                    scale: scale * (0.6 + 0.4 * ring),
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.first.withValues(alpha: alpha * ring),
                      ),
                    ),
                  ),
                Transform.scale(
                  scale: math.max(0, t) * 0.62,
                  child: Container(
                    width: 128,
                    height: 128,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: colors,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: colors.first.withValues(alpha: 0.4),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Icon(
                      icon,
                      size: 64,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/config/remote_app_config.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/snackbar_utils.dart';
import '../../../providers/provider_profiles/controllers/provider_services_controller.dart';
import '../../../shared/authentication/controllers/user_profile_provider.dart';
import '../../../shared/bookings/controllers/booking_controllers.dart';
import '../../../shared/bookings/models/booking_enums.dart';
import '../../../shared/bookings/models/booking_failure.dart';
import '../../../shared/bookings/models/booking_settings.dart';
import '../../../shared/bookings/models/booking_terms.dart';
import '../../../shared/bookings/models/cancellation_policy.dart';
import '../../../shared/bookings/views/widgets/booking_summary.dart';
import '../../../shared/professionals/controllers/professionals_controllers.dart';
import '../../provider_profile/controllers/public_provider_profile_controller.dart';
import '../../provider_profile/views/widgets/provider_profile_header.dart';
import '../controllers/availability_controller.dart';
import '../controllers/booking_draft_controller.dart';
import '../controllers/booking_team_controller.dart';
import '../controllers/checkout_controller.dart';
import '../controllers/service_selection_controller.dart';
import '../models/service_selection.dart';
import 'booking_flow_navigation.dart';
import 'widgets/booking_flow_scaffold.dart';
import 'widgets/payment_option_tile.dart';

/// Which ways to pay this booking can use, from the provider's settings and
/// how far ahead it is.
class PaymentChoices {
  const PaymentChoices({required this.cash, required this.card, required this.cardTooFarAhead});

  factory PaymentChoices.of(
    ProviderBookingSettings? settings, {
    required DateTime? startsAt,
    required int cardMaxAdvanceDays,
    required DateTime now,
  }) {
    // Until settings load, offer cash only: the server decides either way.
    if (settings == null) return const PaymentChoices(cash: true, card: false, cardTooFarAhead: false);
    final tooFar = startsAt != null && startsAt.isAfter(now.add(Duration(days: cardMaxAdvanceDays)));
    return PaymentChoices(
      cash: settings.takesCash,
      card: settings.takesCard && !tooFar,
      cardTooFarAhead: settings.takesCard && tooFar,
    );
  }

  /// The provider takes cash at the appointment.
  final bool cash;

  /// The client can pay in the app for this booking.
  final bool card;

  /// The provider takes card, but not this far ahead.
  final bool cardTooFarAhead;

  bool allows(PaymentMethod method) => method.isCash ? cash : method == PaymentMethod.card && card;

  /// The method to fall back on when [method] can't be used.
  PaymentMethod? fallbackFor(PaymentMethod method) {
    if (allows(method)) return null;
    if (card) return PaymentMethod.card;
    if (cash) return PaymentMethod.cash;
    return null;
  }
}

/// Last step: choose how to pay, check the price and place the booking.
///
/// Clients pay in the app (card, Apple Pay or Google Pay through Stripe's
/// payment sheet) or in cash at the appointment, as the provider allows.
/// A cash booking is always a request with no fees; a booking paid in the
/// app follows the provider's own rules: charged now for instant bookings,
/// or held on the card until a request is accepted (see [BookingTerms]).
/// Placing the booking re-checks everything server-side in one transaction
/// (the time, prices, travel area); if something changed, the client is taken
/// straight to the step that needs attention with their other choices intact.
class BookingPaymentScreen extends ConsumerWidget {
  const BookingPaymentScreen({super.key, required this.providerId});

  final String providerId;

  /// Wallet shown for this platform.
  static PaymentMethod walletFor(TargetPlatform platform) =>
      platform == TargetPlatform.iOS || platform == TargetPlatform.macOS
      ? PaymentMethod.applePay
      : PaymentMethod.googlePay;

  Future<void> _confirm(BuildContext context, WidgetRef ref) async {
    HapticFeedback.mediumImpact();
    final draft = ref.read(bookingDraftProvider(providerId));
    final selection = ref.read(serviceSelectionProvider(providerId));
    // The review step stores the confirmed number; the profile is a fallback
    // (the server validates it either way).
    final phone = draft.phone ?? (await ref.read(userProfileProvider.future))?.profile.phoneNumber ?? '';
    if (!context.mounted) return;
    final booking = await ref
        .read(checkoutControllerProvider(providerId).notifier)
        .submit(selection: selection, draft: draft, phone: phone);
    if (!context.mounted) return;
    if (booking != null) {
      HapticFeedback.heavyImpact();
      context.goNamed(AppRoute.bookingConfirmed.name, pathParameters: {'bookingId': booking.id}, extra: booking);
      return;
    }
    final failure = ref.read(checkoutControllerProvider(providerId)).failure;
    if (failure != null) await _handleFailure(context, ref, failure);
  }

  Future<void> _handleFailure(BuildContext context, WidgetRef ref, BookingFailure failure) async {
    HapticFeedback.heavyImpact();
    switch (failure.code) {
      case BookingFailureCode.slotUnavailable || BookingFailureCode.tooSoon || BookingFailureCode.tooFarAhead:
        final go = await _explain(
          context,
          icon: Icons.event_busy_rounded,
          title: 'That time is no longer available',
          message: failure.code == BookingFailureCode.slotUnavailable
              ? 'Someone else booked it moments ago, or the provider just changed their availability. '
                    "Everything else you've chosen is saved."
              : failure.message,
          action: 'Choose another time',
        );
        if (!context.mounted) return;
        ref.read(bookingDraftProvider(providerId).notifier).clearSlot();
        ref.invalidate(availableSlotsProvider);
        if (go) popBookingFlowTo(context, AppRoute.selectDateTime);
      case BookingFailureCode.professionalUnavailable || BookingFailureCode.noProfessionalForServices:
        final go = await _explain(
          context,
          icon: Icons.person_off_outlined,
          title: failure.code == BookingFailureCode.professionalUnavailable
              ? 'Choose someone else'
              : 'Nobody does all of these together',
          message: failure.message,
          action: failure.code == BookingFailureCode.professionalUnavailable
              ? 'See who is available'
              : 'Change services',
        );
        if (!context.mounted) return;
        final unavailable = failure.code == BookingFailureCode.professionalUnavailable;
        final asksWho = ref.read(bookingAsksWhoProvider(providerId));
        if (unavailable) ref.read(bookingDraftProvider(providerId).notifier).selectProfessional(null);
        ref.invalidate(teamProvider(providerId));
        ref.invalidate(availableSlotsProvider);
        if (go) {
          if (unavailable && asksWho) {
            returnToProfessionalStep(context, providerId);
          } else {
            popBookingFlowTo(context, unavailable ? AppRoute.selectDateTime : AppRoute.selectServices);
          }
        }
      case BookingFailureCode.priceChanged || BookingFailureCode.invalidServices:
        final go = await _explain(
          context,
          icon: Icons.sell_outlined,
          title: failure.code == BookingFailureCode.priceChanged ? 'Prices have changed' : 'Services have changed',
          message: failure.message,
          action: 'Review services',
        );
        if (!context.mounted) return;
        ref.invalidate(providerServicesProvider(providerId));
        if (go) popBookingFlowTo(context, AppRoute.selectServices);
      case BookingFailureCode.outsideServiceArea ||
          BookingFailureCode.mobileUnavailable ||
          BookingFailureCode.studioUnavailable ||
          BookingFailureCode.addressInvalid ||
          BookingFailureCode.serviceAreaUnavailable:
        final go = await _explain(
          context,
          icon: Icons.wrong_location_outlined,
          title: 'Check the location',
          message: failure.message,
          action: 'Change location',
        );
        if (!context.mounted) return;
        ref.read(bookingDraftProvider(providerId).notifier).requireAddressCheck();
        if (go) popBookingFlowTo(context, AppRoute.bookingReview);
      case BookingFailureCode.phoneInvalid || BookingFailureCode.notesTooLong:
        context.showAppSnackBar(failure.message, isError: true);
        popBookingFlowTo(context, AppRoute.bookingReview);
      case BookingFailureCode.providerNotAccepting || BookingFailureCode.providerNotFound:
        final go = await _explain(
          context,
          icon: Icons.storefront_outlined,
          title: 'Booking unavailable',
          message: failure.message,
          action: 'Back to profile',
        );
        if (go && context.mounted) popBookingFlowTo(context, AppRoute.publicProviderProfile);
      case BookingFailureCode.clientOverlap || BookingFailureCode.tooManyBookings:
        final go = await _explain(
          context,
          icon: Icons.event_repeat_rounded,
          title: 'You already have a booking',
          message: failure.message,
          action: 'View my bookings',
        );
        if (go && context.mounted) leaveBookingFlowForBookings(context);
      case BookingFailureCode.paymentMethodUnavailable || BookingFailureCode.cardTooFarAhead:
        await _explain(
          context,
          icon: Icons.credit_card_off_outlined,
          title: 'Choose another way to pay',
          message: failure.message,
          action: 'OK',
        );
        if (!context.mounted) return;
        // The provider's settings may have just changed: refresh them.
        ref.invalidate(bookingSettingsProvider(providerId));
      default:
        context.showAppSnackBar(failure.message, isError: true);
    }
    if (!context.mounted) return;
    ref.read(checkoutControllerProvider(providerId).notifier).reset();
  }

  /// Bottom sheet explaining what happened. Returns whether the client took
  /// the suggested action.
  Future<bool> _explain(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String message,
    required String action,
  }) async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: context.colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheetContext) {
        final scheme = sheetContext.colorScheme;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(color: scheme.primary.withValues(alpha: 0.12), shape: BoxShape.circle),
                    child: Icon(icon, size: 30, color: scheme.secondary),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: scheme.onSurface),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14.5, height: 1.45, color: scheme.onSurface.withValues(alpha: 0.65)),
                ),
                const SizedBox(height: 22),
                SizedBox(
                  height: 52,
                  child: FilledButton(
                    onPressed: () => Navigator.of(sheetContext).pop(true),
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
                    child: Text(action),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = context.colorScheme;
    final selection = ref.watch(serviceSelectionProvider(providerId));
    final draft = ref.watch(bookingDraftProvider(providerId));
    final settings = ref.watch(bookingSettingsProvider(providerId)).value;
    final provider = ref.watch(publicProviderProfileProvider(providerId)).value;
    final config = ref.watch(remoteAppConfigProvider).value ?? const RemoteAppConfig();
    final checkout = ref.watch(checkoutControllerProvider(providerId));
    final providerName = provider == null ? 'the provider' : providerDisplayName(provider);
    final total = Formatters.audCents(selection.totalCents);
    final slot = draft.slot;

    final choices = PaymentChoices.of(
      settings,
      startsAt: slot?.startsAt,
      cardMaxAdvanceDays: config.cardMaxAdvanceDays,
      now: DateTime.now(),
    );
    // A provider who only takes one way of paying gets it pre-selected.
    final fallback = settings == null ? null : choices.fallbackFor(draft.paymentMethod);
    if (fallback != null && !checkout.busy) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) ref.read(bookingDraftProvider(providerId).notifier).selectPaymentMethod(fallback);
      });
    }
    final method = draft.paymentMethod;
    final payNow = !method.isCash;
    final terms = settings == null ? null : BookingTerms.of(settings, method);
    final cardTerms = settings == null ? null : BookingTerms.of(settings, PaymentMethod.card);
    // Until settings load, assume a request: the server decides either way.
    final requiresApproval = terms?.requiresApproval ?? true;
    final ready = selection.isNotEmpty && draft.hasSlot && draft.hasLocation && choices.allows(method);
    final wallet = walletFor(defaultTargetPlatform);
    // Only what the provider takes is listed. Card stays when the appointment
    // is too far ahead for it, so the client knows an earlier date would do.
    final showsCard = choices.card || choices.cardTooFarAhead;

    final actionLabel = switch ((payNow, requiresApproval)) {
      (false, _) => 'Send request',
      (true, true) => 'Hold $total & send request',
      (true, false) => 'Pay $total',
    };

    void select(PaymentMethod method) =>
        ref.read(bookingDraftProvider(providerId).notifier).selectPaymentMethod(method);

    return PopScope(
      // Don't let a half-sent booking or an open payment be abandoned mid-way.
      canPop: !checkout.busy,
      child: BookingFlowScaffold(
        providerId: providerId,
        step: BookingStep.payment,
        title: 'Payment',
        subtitle: provider == null ? null : providerName,
        footer: BookingFooter(
          actionLabel: actionLabel,
          icon: Icons.lock_outline_rounded,
          busy: checkout.busy,
          onAction: ready ? () => _confirm(context, ref) : null,
          summary: BookingFooterSummary(
            // Short: the hold button beside it is wide.
            caption: !payNow ? 'Pay on the day' : (requiresApproval ? 'Card hold' : 'Pay now'),
            value: total,
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            if (showsCard && choices.cash) ...[
              Text(
                'How would you like to pay?',
                style: TextStyle(
                  fontSize: 22,
                  height: 1.25,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 18),
            ],
            if (showsCard) ...[
              PaymentOptionTile(
                icon: Icons.credit_card_rounded,
                title: 'Card or ${wallet.label}',
                subtitle: choices.cardTooFarAhead
                    ? 'Available for appointments up to ${config.cardMaxAdvanceDays} days ahead'
                    : cardTerms?.requiresApproval ?? false
                    ? 'Held on your card, charged only if $providerName accepts'
                    : 'Visa, Mastercard and Amex',
                selected: payNow,
                available: choices.card,
                unavailableLabel: 'Unavailable',
                onTap: () {
                  if (choices.card) select(PaymentMethod.card);
                },
              ),
              if (choices.cash) const SizedBox(height: 12),
            ],
            if (choices.cash)
              PaymentOptionTile(
                icon: Icons.payments_outlined,
                title: 'Cash',
                subtitle: 'Pay at your appointment',
                selected: !payNow,
                onTap: () => select(PaymentMethod.cash),
              ),
            if (checkout.paymentMessage case final message? when payNow) ...[
              const SizedBox(height: 18),
              Semantics(
                liveRegion: true,
                child: BookingNotice(
                  icon: Icons.error_outline_rounded,
                  color: AppTheme.destructive,
                  title: "Your payment didn't go through",
                  body: message,
                ),
              ),
            ],
            if (selection.isNotEmpty) ...[
              const SizedBox(height: 22),
              _PriceSection(
                selection: selection,
                // Not while the booking is being placed for this price.
                onEditServices: checkout.busy ? null : () => popBookingFlowTo(context, AppRoute.selectServices),
              ),
            ],
            if (terms != null && slot != null) ...[
              const SizedBox(height: 22),
              BookingNotice(
                icon: Icons.event_available_outlined,
                title: 'Cancellation policy',
                body: CancellationPolicy.forBooking(
                  freeUntilLocal: slot.local.subtract(Duration(hours: terms.cancellationWindowHours)),
                  windowHours: terms.cancellationWindowHours,
                  feePercent: terms.cancellationFeePercent,
                  totalCents: selection.totalCents,
                ),
              ),
            ],
            if (payNow) ...[
              const SizedBox(height: 16),
              Text(
                'By continuing you agree to this cancellation policy. Payments are processed by Stripe. Debit cards '
                'with two networks (such as eftpos and Visa) may be processed on either.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, height: 1.45, color: scheme.onSurface.withValues(alpha: 0.5)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// What the booking costs, service by service.
class _PriceSection extends StatelessWidget {
  const _PriceSection({required this.selection, required this.onEditServices});

  final ServiceSelection selection;
  final VoidCallback? onEditServices;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BookingSectionLabel(
          'Price',
          trailing: TextButton(
            onPressed: onEditServices,
            style: TextButton.styleFrom(
              foregroundColor: context.colorScheme.secondary,
              visualDensity: VisualDensity.compact,
              textStyle: const TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: const Text('Edit services'),
          ),
        ),
        BookingSectionCard(
          child: PriceBreakdown(
            lines: [
              for (final service in selection.services)
                (
                  label: service.name,
                  detail: Formatters.duration(service.durationMinutes),
                  cents: (service.price * 100).round(),
                ),
            ],
            totalCents: selection.totalCents,
          ),
        ),
      ],
    );
  }
}

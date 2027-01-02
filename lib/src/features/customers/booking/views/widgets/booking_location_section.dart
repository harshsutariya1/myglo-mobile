import 'package:flutter/material.dart';

import '../../../../../core/location/geo_point.dart';
import '../../../../../core/theme/app_theme.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../../shared/bookings/models/booking_enums.dart';
import '../../../../shared/bookings/models/client_address.dart';
import '../../../../shared/bookings/views/widgets/booking_summary.dart';
import '../../controllers/booking_location_controller.dart';
import 'address_form.dart';
import 'location_option_card.dart';
import 'location_preview.dart';

/// Where the appointment takes place: at the provider's studio or at the
/// client's place. A choice when the provider offers both, otherwise just the
/// one they offer.
class BookingLocationSection extends StatelessWidget {
  const BookingLocationSection({
    super.key,
    required this.choices,
    required this.selected,
    required this.onSelected,
    required this.providerName,
    required this.studioPoint,
    required this.travelRadiusKm,
    required this.recentAddresses,
    required this.onUseRecent,
    required this.addressFormKey,
    required this.address,
    required this.onAddressChanged,
    required this.check,
    required this.problemKey,
  });

  final LocationChoices choices;

  /// Null when the provider offers nowhere.
  final BookingLocationType? selected;
  final ValueChanged<BookingLocationType> onSelected;
  final String providerName;
  final GeoPoint? studioPoint;

  /// Null when the provider travels any distance.
  final double? travelRadiusKm;
  final List<ClientAddress> recentAddresses;
  final ValueChanged<ClientAddress> onUseRecent;
  final GlobalKey<FormState> addressFormKey;
  final AddressFormControllers address;
  final VoidCallback onAddressChanged;
  final AddressCheck check;

  /// On the address problem, to scroll to it.
  final Key problemKey;

  static const _studioIcon = Icons.storefront_outlined;
  static const _homeIcon = Icons.home_outlined;
  static const _homeTitle = 'At your place';

  String get _studioTitle => "At $providerName's studio";

  String get _homeSubtitle => travelRadiusKm == null
      ? '$providerName travels to you'
      : '$providerName travels up to ${Formatters.distanceKm(travelRadiusKm!)}';

  @override
  Widget build(BuildContext context) {
    final studioMap = LocationPreview(label: choices.studioAddress, point: studioPoint, height: 120);
    if (choices.hasChoice) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LocationOptionCard(
            icon: _studioIcon,
            title: _studioTitle,
            subtitle: choices.studioAddress,
            selected: selected == BookingLocationType.studio,
            enabled: !check.checking,
            onSelected: () => onSelected(BookingLocationType.studio),
            child: studioMap,
          ),
          const SizedBox(height: 12),
          LocationOptionCard(
            icon: _homeIcon,
            title: _homeTitle,
            subtitle: _homeSubtitle,
            selected: selected == BookingLocationType.client,
            enabled: !check.checking,
            onSelected: () => onSelected(BookingLocationType.client),
            child: _buildAddress(context),
          ),
        ],
      );
    }
    return switch (selected) {
      BookingLocationType.studio => BookingSectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BookingDetailRow(icon: _studioIcon, title: _studioTitle, subtitle: choices.studioAddress),
              const SizedBox(height: 14),
              studioMap,
            ],
          ),
        ),
      BookingLocationType.client => BookingSectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BookingDetailRow(icon: _homeIcon, title: _homeTitle, subtitle: _homeSubtitle),
              const SizedBox(height: 16),
              _buildAddress(context),
            ],
          ),
        ),
      null => BookingNotice(
          icon: Icons.wrong_location_outlined,
          title: "$providerName hasn't said where they work yet",
          body: "You can't book until they do. Contact them directly to find out more.",
        ),
    };
  }

  Widget _buildAddress(BuildContext context) {
    final scheme = context.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (recentAddresses.isNotEmpty) ...[
          Text(
            'Recent addresses',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: scheme.onSurface.withValues(alpha: 0.6)),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final recent in recentAddresses)
                ActionChip(
                  avatar: Icon(Icons.history_rounded, size: 16, color: scheme.secondary),
                  label: Text(recent.formatted, overflow: TextOverflow.ellipsis),
                  onPressed: check.checking ? null : () => onUseRecent(recent),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  side: BorderSide(color: scheme.onSurface.withValues(alpha: 0.12)),
                  backgroundColor: scheme.surface,
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        AddressForm(
          formKey: addressFormKey,
          controllers: address,
          onChanged: onAddressChanged,
          enabled: !check.checking,
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: check.problem == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  key: problemKey,
                  padding: const EdgeInsets.only(top: 14),
                  child: _AddressProblem(message: check.problem!),
                ),
        ),
        const SizedBox(height: 10),
        Text(
          'Only $providerName sees your address, and only for this booking.',
          style: TextStyle(fontSize: 12.5, height: 1.4, color: scheme.onSurface.withValues(alpha: 0.5)),
        ),
      ],
    );
  }
}

class _AddressProblem extends StatelessWidget {
  const _AddressProblem({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.destructive.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.wrong_location_outlined, size: 20, color: AppTheme.destructive),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: TextStyle(fontSize: 13.5, height: 1.45, color: context.colorScheme.onSurface),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_avatar.dart';
import '../../../../core/widgets/skeleton/skeletons.dart';
import '../../../customers/provider_profile/views/widgets/section_states.dart';
import '../../../shared/bookings/views/widgets/booking_summary.dart';
import '../../../shared/professionals/controllers/professionals_controllers.dart';
import '../../../shared/professionals/models/professional.dart';
import '../../provider_profiles/controllers/provider_services_controller.dart';
import '../../provider_profiles/views/widgets/settings_widgets.dart';
import '../../schedule/controllers/provider_schedule_controller.dart';
import '../../schedule/views/widgets/schedule_widgets.dart';
import '../controllers/team_controllers.dart';

/// The people clients can book: who they are, what they do and when they
/// work. Always has at least one person, the owner to begin with.
class TeamScreen extends ConsumerWidget {
  const TeamScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(teamProvider);
    final providerId = ref.read(currentProviderIdProvider);
    if (providerId != null) ref.invalidate(providerServicesProvider(providerId));
    try {
      await ref.read(ownTeamProvider.future);
    } catch (_) {
      // Shown inline.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = context.colorScheme;
    final async = ref.watch(ownTeamProvider);
    final team = async.value;
    final providerId = ref.watch(currentProviderIdProvider);
    final services = providerId == null ? null : ref.watch(providerServicesProvider(providerId)).value;
    final uncovered = team == null || services == null ? const [] : servicesNobodyDoes(team, services);

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        title: const Text('Team'),
      ),
      bottomNavigationBar: SaveBar(
        label: 'Add professional',
        onPressed: team == null ? null : () => context.pushNamed(AppRoute.addProfessional.name),
      ),
      body: RefreshIndicator(
        color: scheme.primary,
        onRefresh: () => _refresh(ref),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          children: [
            if (team == null && async.hasError)
              SectionErrorView(
                title: "Your team didn't load",
                message: describeLoadError(async.error!, subject: 'your team'),
                onRetry: () => ref.invalidate(teamProvider),
              )
            else if (team == null)
              const Shimmer(
                child: Column(
                  children: [
                    SkeletonBox(height: 92, borderRadius: 20),
                    SizedBox(height: 12),
                    SkeletonBox(height: 92, borderRadius: 20),
                  ],
                ),
              )
            else ...[
              if (!team.any((person) => person.isActive)) ...[
                const BookingNotice(
                  icon: Icons.pause_circle_outline_rounded,
                  color: AppTheme.warning,
                  title: 'Nobody is taking bookings',
                  body: "Clients can't book you until someone on your team takes bookings.",
                ),
                const SizedBox(height: 14),
              ] else if (uncovered.isNotEmpty) ...[
                BookingNotice(
                  icon: Icons.person_search_outlined,
                  color: AppTheme.warning,
                  title: uncovered.length == 1 ? "Nobody does this service, so it can't be booked" : "Nobody does these services, so they can't be booked",
                  body: uncovered.map((service) => service.name).join(', '),
                ),
                const SizedBox(height: 14),
              ],
              for (final person in team) ...[
                _ProfessionalCard(
                  professional: person,
                  serviceCount: services?.length,
                  onTap: () => context.pushNamed(
                    AppRoute.editProfessional.name,
                    pathParameters: {'professionalId': person.id},
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// `All services`, `1 service` or `3 of 8 services`.
String professionalServicesSummary(Professional professional, {int? serviceCount}) {
  if (professional.allServices) return 'All services';
  final count = professional.serviceIds.length;
  if (count == 0) return 'No services';
  if (serviceCount == null || serviceCount < count) return count == 1 ? '1 service' : '$count services';
  return '$count of $serviceCount services';
}

/// `Salon hours`, or their own days (`Mon–Wed · 9:00 am – 5:00 pm`).
String professionalHoursSummary(Professional professional) {
  final hours = professional.hours;
  return hours == null ? 'Salon hours' : hours.summary ?? 'No hours';
}

class _ProfessionalCard extends StatelessWidget {
  const _ProfessionalCard({required this.professional, required this.serviceCount, required this.onTap});

  final Professional professional;
  final int? serviceCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final muted = scheme.onSurface.withValues(alpha: 0.6);
    final title = professional.title;

    Widget fact(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Row(
            children: [
              Icon(icon, size: 15, color: muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: muted),
                ),
              ),
            ],
          ),
        );

    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.onSurface.withValues(alpha: 0.08)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
          child: Row(
            children: [
              Opacity(
                opacity: professional.isActive ? 1 : 0.5,
                child: AppAvatar(name: professional.name, url: professional.photoUrl, size: 56),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            professional.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: scheme.onSurface),
                          ),
                        ),
                        if (!professional.isActive) ...[
                          const SizedBox(width: 8),
                          const StatusPill(label: 'Paused', color: AppTheme.warning),
                        ],
                      ],
                    ),
                    if (title != null)
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, color: muted),
                      ),
                    fact(
                      Icons.design_services_outlined,
                      professionalServicesSummary(professional, serviceCount: serviceCount),
                    ),
                    fact(Icons.schedule_rounded, professionalHoursSummary(professional)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: scheme.onSurface.withValues(alpha: 0.3)),
            ],
          ),
        ),
      ),
    );
  }
}

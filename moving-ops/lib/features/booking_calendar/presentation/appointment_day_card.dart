import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/dual_date_text.dart';
import '../domain/availability.dart';

/// Fix 06 — the appointment card shown under the truck board for the selected date. Same content and
/// buttons as the card on the Appointments list (number · customer, status, dual date, pickup,
/// destination, price, job, Confirm), plus where it stands on the truck board:
///   🚚 AA-3-12345 · Morning      — on a truck
///   ⚠ Not on a truck yet [Assign truck] — was invisible on the calendar before Fix 06
/// If your app already has an AppointmentCard widget, render THAT here and add only the truck line.
class AppointmentDayCard extends StatelessWidget {
  const AppointmentDayCard({super.key, required this.appointment, this.onConfirm, this.onAssignTruck, this.onOpenJob, this.onOpen, this.locale = 'en'});
  final DayAppointment appointment;
  final VoidCallback? onConfirm, onAssignTruck, onOpenJob, onOpen;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final a = appointment;
    final t = Theme.of(context).textTheme;
    final brand = context.brand;
    final muted = a.isClosed;
    return Opacity(
      opacity: muted ? 0.6 : 1,
      child: Card(
        key: Key('appt-card-${a.number}'),
        margin: const EdgeInsets.symmetric(vertical: 6),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Text('${a.number} · ${a.customer}', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                const SizedBox(width: 8),
                _StatusChip(a.status),
              ]),
              const SizedBox(height: 6),
              DualDateText(a.start, locale: locale),
              if (a.continuesFromEarlierDay) Text('Continues from an earlier day', style: t.bodySmall),
              // Fix 08: the day passed and the system closed it
              if (a.autoClosed != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(key: const Key('auto-closed'), children: [
                    const Icon(Icons.schedule, size: 16),
                    const SizedBox(width: 6),
                    Expanded(child: Text(switch (a.autoClosed) {
                      'AUTO_CANCELLED_NOT_STARTED' => 'Cancelled automatically — the day passed and it was not started',
                      'AUTO_CONFIRMED_DAY_PASSED' => 'Confirmed automatically — the day passed',
                      _ => 'Completed automatically — it was started and the day passed',
                    }, style: t.bodySmall?.copyWith(fontStyle: FontStyle.italic))),
                  ]),
                ),
              const Divider(height: 20),
              Text('Pickup: ${a.pickup}', style: t.bodyMedium),
              Text('Destination: ${a.destination}', style: t.bodyMedium),
              const SizedBox(height: 4),
              Text('Price: ${a.price.format(locale: locale)}', style: t.bodyMedium),
              const SizedBox(height: 8),
              // ---- where it stands on the truck board ------------------------------------------
              if (a.trucks.isNotEmpty)
                for (final tr in a.trucks)
                  Row(children: [
                    const Icon(Icons.local_shipping_outlined, size: 18),
                    const SizedBox(width: 6),
                    Expanded(child: Text('${tr.registration} · ${tr.name} · ${tr.part.labelEn()}', style: t.bodySmall?.copyWith(fontWeight: FontWeight.w600))),
                  ])
              else if (a.needsTruck)
                Container(
                  key: const Key('needs-truck'),
                  padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
                  decoration: BoxDecoration(color: brand.accent.withValues(alpha: .12), borderRadius: BorderRadius.circular(8)),
                  // Wrap: the button moves under the text on narrow phones / large text
                  child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.warning_amber_rounded, size: 18, color: brand.accent),
                      const SizedBox(width: 6),
                      Flexible(child: Text('Not on a truck yet', style: t.bodySmall?.copyWith(fontWeight: FontWeight.w600))),
                    ]),
                    if (onAssignTruck != null) TextButton(key: Key('assign-${a.number}'), onPressed: onAssignTruck, child: const Text('Assign truck')),
                  ]),
                ),
              const SizedBox(height: 8),
              // ---- actions (same as the Appointments list) ------------------------------------
              Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8, children: [
                if (a.jobNumber != null)
                  onOpenJob == null
                      ? Chip(avatar: const Icon(Icons.local_shipping, size: 18), label: Text(a.jobNumber!))
                      : OutlinedButton.icon(onPressed: onOpenJob, icon: const Icon(Icons.local_shipping), label: Text(a.jobNumber!)),
                if (a.canConfirm && onConfirm != null)
                  FilledButton.icon(key: Key('confirm-${a.number}'), onPressed: onConfirm, icon: const Icon(Icons.check), label: const Text('Confirm')),
                if (a.isClosed) Text('Closed', style: t.bodyMedium),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip(this.status);
  final String status;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(border: Border.all(color: Colors.black26), borderRadius: BorderRadius.circular(8)),
        child: Text(status.replaceAll('_', ' '), style: Theme.of(context).textTheme.labelMedium),
      );
}

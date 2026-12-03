import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/backend/providers.dart';
import '../../../core/gps/location_tracking_service.dart';
import '../../../core/widgets/dual_date_text.dart';
import '../../../l10n/app_localizations.dart';
import '../../moving_jobs/domain/job_status.dart';
import '../../moving_jobs/domain/moving_job.dart';
import '../../completion/presentation/finish_job_screen.dart';
import '../../task_logs/presentation/crew_task_bar.dart';
import '../../gps_tracking/presentation/share_live_sheet.dart';
import '../../../core/widgets/account_menu.dart';
import '../../ledger/presentation/driver_expense_screen.dart';
import 'job_map_screen.dart';
import '../../../core/widgets/friendly_error.dart';

final myJobsProvider = FutureProvider.autoDispose<List<MovingJob>>((ref) => ref.watch(jobRepositoryProvider).myJobs());

/// Simplified home for drivers / crew: assigned jobs, one big "next step" button, navigation,
/// call customer, GPS status and sync status. No money, no other employees' data.
class DriverHomeScreen extends ConsumerWidget {
  const DriverHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final jobs = ref.watch(myJobsProvider);
    final pending = ref.watch(pendingSyncCountProvider).valueOrNull ?? 0;
    final session = ref.watch(sessionProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l.myJobs), actions: [
        // Fix 09: the driver records fuel / engine oil / repair for his truck
        if (session?.can('expenses.record.vehicle') ?? false)
          IconButton(key: const Key('truck-expense'), tooltip: 'Truck expense', icon: const Icon(Icons.local_gas_station_outlined),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DriverExpenseScreen()))),
        const AccountMenuButton(), // Fix 09: Log out
      ]),
      body: Column(children: [
        if (pending > 0)
          // Fix 09: tap to see what is waiting and why
          Material(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: ListTile(
              key: const Key('sync-banner'),
              leading: const Icon(Icons.cloud_upload_outlined),
              title: Text(l.pendingSync(pending)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showSyncDetails(context),
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => ref.refresh(myJobsProvider.future),
            child: jobs.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ListView(children: [FriendlyError(e, onRetry: () => ref.invalidate(myJobsProvider))]),
              data: (list) {
                // Fix 09: jobs to do first; finished and cancelled ones folded at the bottom
                final open = list.where((j) => !j.status.isClosed).toList()..sort((a, b) => a.scheduledStart.compareTo(b.scheduledStart));
                final closed = list.where((j) => j.status.isClosed).toList()..sort((a, b) => b.scheduledStart.compareTo(a.scheduledStart));
                return ListView(padding: const EdgeInsets.all(12), children: [
                  if (open.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No jobs to do right now'))),
                  for (final j in open) Padding(padding: const EdgeInsets.only(bottom: 12), child: _JobCard(job: j)),
                  if (closed.isNotEmpty)
                    ExpansionTile(
                      key: const Key('closed-jobs'),
                      title: Text('Finished and cancelled (${closed.length})'),
                      children: [for (final j in closed.take(20)) Padding(padding: const EdgeInsets.only(bottom: 12), child: _JobCard(job: j))],
                    ),
                ]);
              },
            ),
          ),
        ),
      ]),
    );
  }
}

class _JobCard extends ConsumerWidget {
  const _JobCard({required this.job});
  final MovingJob job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final next = job.status.nextFieldStep;
    final session = ref.watch(sessionProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(job.title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          DualDateText(job.scheduledStart),
          const Divider(),
          _place(Icons.trip_origin, job.pickup),
          _place(Icons.flag, job.destination),
          if (job.vehicleLabel != null) Text('🚚 ${job.vehicleLabel}'),
          const SizedBox(height: 8),
          Chip(label: Text(job.status.labelEn())),
          // Fix 11: the driver SEES whether the office map gets his truck, and can turn it on
          if (job.status.isActiveFieldWork && (session?.can('gps.self.report') ?? false)) _SharingStatus(job: job),
          Row(children: [
            IconButton.filledTonal(icon: const Icon(Icons.call), onPressed: () => launchUrl(Uri.parse('tel:${job.customerPhone}'))),
            const SizedBox(width: 8),
            IconButton.filledTonal(icon: const Icon(Icons.navigation), onPressed: () => _navigate(job.status.index < JobStatus.inTransit.index ? job.pickup : job.destination)),
            // Fix 10: the driver's map — his truck, stop 1 (pickup) → stop 2 (destination), route, Navigate
            if (!job.status.isClosed) ...[
              const SizedBox(width: 8),
              IconButton.filled(key: Key('route-map-${job.number}'), tooltip: 'Route map', icon: const Icon(Icons.map),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => JobMapScreen(job: job)))),
            ],
            // Fix 08: send the customer a live-location link (like Telegram), ends when the job is finished
            if (job.status.index >= JobStatus.confirmed.index && job.status.index < JobStatus.pendingApproval.index) ...[
              const SizedBox(width: 8),
              IconButton.filledTonal(tooltip: 'Share live location', icon: const Icon(Icons.share_location), onPressed: () => showShareLiveSheet(context, jobId: job.id, title: job.title)),
            ],
          ]),
          // Fix 09: the next step, and — once started — "Finish job" at ANY step (the office reviews it)
          if ((session?.can('jobs.status.update') ?? false) && (next != null || job.status.isActiveFieldWork)) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.end, children: [
              if (job.status.isActiveFieldWork && next != JobStatus.completed && (session?.can('jobs.complete.submit') ?? false))
                OutlinedButton.icon(
                  key: Key('finish-${job.number}'),
                  icon: const Icon(Icons.flag),
                  label: const Text('Finish job'),
                  onPressed: () => finishJob(context, ref, job),
                ),
              if (next != null)
                FilledButton.icon(
                  key: Key('next-${job.number}'),
                  icon: Icon(next == JobStatus.completed ? Icons.flag : (next == JobStatus.teamEnRoute && job.vehicleId == null ? Icons.local_shipping_outlined : Icons.arrow_forward)),
                  label: Text(next == JobStatus.completed ? 'Finish job' : (next == JobStatus.teamEnRoute ? (job.vehicleId == null ? 'Select truck' : 'Start job') : next.labelEn())),
                  onPressed: () => next == JobStatus.teamEnRoute && job.vehicleId == null ? _selectTruck(context, ref) : advanceJob(context, ref, job),
                ),
            ]),
          ],
          // Fix 05: optional "I started packing at …" — never blocks the steps above.
          if (session?.employeeId != null && session!.can('jobs.tasks.log') && job.status != JobStatus.cancelled && job.status != JobStatus.completed)
            CrewTaskBar(jobId: job.id, employeeId: session.employeeId!),
        ]),
      ),
    );
  }

  Widget _place(IconData icon, Place p) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [Icon(icon, size: 18), const SizedBox(width: 6), Expanded(child: Text(p.address + (p.floor != null ? ' · floor ${p.floor}${p.hasElevator ? ' (lift)' : ''}' : '')))]),
      );

  Future<void> _navigate(Place p) async {
    final uri = p.lat != null
        ? Uri.parse('google.navigation:q=${p.lat},${p.lng}')
        : Uri.parse('https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(p.address)}');
    if (!await launchUrl(uri)) await launchUrl(Uri.parse('geo:0,0?q=${Uri.encodeComponent(p.address)}'));
  }

  Future<void> _selectTruck(BuildContext context, WidgetRef ref) async {
    final dio = ref.read(apiClientProvider).dio;
    try {
      final r = await dio.get<Map<String, dynamic>>('/jobs/${job.id}/available-vehicles');
      final vehicles = ((r.data!['vehicles'] as List?) ?? const []).cast<Map<String, dynamic>>();
      final free = vehicles.where((v) => v['available'] == true).toList();
      if (!context.mounted) return;
      if (free.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No truck is free for this time. Ask the dispatcher.')));
        return;
      }
      final chosen = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (c) => SafeArea(
          child: ListView(shrinkWrap: true, children: [
            const ListTile(title: Text('Choose a truck for this job'), subtitle: Text('Only free trucks can be selected. The dispatcher can also assign one.')),
            for (final v in vehicles)
              ListTile(
                key: Key('truck-${v['id']}'),
                enabled: v['available'] == true,
                leading: const Icon(Icons.local_shipping_outlined),
                title: Text('${v['registrationNumber']} · ${v['name']}'),
                subtitle: v['available'] == true ? const Text('Free') : Text('${v['reason']}'),
                onTap: v['available'] == true ? () => Navigator.pop(c, v['id'] as String) : null,
              ),
          ]),
        ),
      );
      if (chosen == null) return;
      await dio.post<Map<String, dynamic>>('/jobs/${job.id}/select-vehicle', data: {'vehicleId': chosen});
      ref.invalidate(myJobsProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Truck selected. Tap Start job when the crew is ready.')));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(FriendlyError.messageOf(e))));
      }
    }
  }
}

/// Fix 10: shared by the job card and the driver's route map.
Future<void> finishJob(BuildContext context, WidgetRef ref, MovingJob job) async {
  // Fix 01: finishing = map pin + evidence, reviewed by the dispatcher (not a plain status change).
  final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => FinishJobScreen(job: job)));
  if (sent == true) {
    await ref.read(locationTrackingProvider).stop();
    ref.invalidate(myJobsProvider);
  }
}

/// Fix 11 — start sharing the truck's location for [job] (after the notice; no silent tracking).
/// Used by "Start job" and by "Share location" when a started job is not shared (the job was started
/// on an older app, location was switched off, or the driver turned sharing off).
/// The sharing belongs to the job: it continues after log-out and ends when the job is finished.
Future<bool> shareLocation(BuildContext context, WidgetRef ref, MovingJob job, {String? title}) async {
  final l = AppLocalizations.of(context);
  final tracking = ref.read(locationTrackingProvider);
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title ?? 'Share location'),
      content: Text('${l.trackingNotice}\n\nIt stays on until ${job.number} is finished, also if you log out. The notification shows it.'),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), FilledButton(key: const Key('share-ok'), onPressed: () => Navigator.pop(c, true), child: const Text('OK'))],
    ),
  );
  if (ok != true) return false;
  final perm = await tracking.ensurePermissions();
  if (perm == TrackingStatus.permissionDenied || perm == TrackingStatus.serviceDisabled) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Location is required to start the job. Enable GPS and allow location.')));
    return false;
  }
  try {
    final r = await ref.read(apiClientProvider).dio.post<Map<String, dynamic>>('/gps/sessions', data: {'jobId': job.id, 'consentAt': DateTime.now().toUtc().toIso8601String()});
    await tracking.start(sessionId: r.data!['id'] as String, uploadToken: r.data!['uploadToken'] as String?, jobId: job.id, jobNumber: job.number);
    return true;
  } catch (_) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not start sharing. Check the internet and try again.')));
    return false;
  }
}

/// The next field step (Start job → … → Arrived at destination → Unloading); Finish opens the pin screen.
Future<void> advanceJob(BuildContext context, WidgetRef ref, MovingJob job) async {
  final next = job.status.nextFieldStep;
  if (next == null) return;
  if (next == JobStatus.completed) return finishJob(context, ref, job);
  if (next == JobStatus.teamEnRoute && job.vehicleId == null) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Choose a truck for this job before starting.')));
    }
    return;
  }
  final l = AppLocalizations.of(context);

  if (next == JobStatus.teamEnRoute && !await shareLocation(context, ref, job, title: l.startJob)) return;

  Position? pos;
  try {
    pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(timeLimit: Duration(seconds: 8)));
  } catch (_) {/* status change must not be blocked by a missing fix */}
  await ref.read(jobRepositoryProvider).updateStatus(job, next, lat: pos?.latitude, lng: pos?.longitude);
  ref.invalidate(myJobsProvider);
}

/// Fix 11 — "Location shared with the office" (green) or "not shared" + Share location (amber).
class _SharingStatus extends ConsumerWidget {
  const _SharingStatus({required this.job});
  final MovingJob job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.watch(activeTrackingProvider).valueOrNull;
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    if (a != null && a.jobId == job.id && a.running) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(key: Key('sharing-on-${job.number}'), children: [
          Icon(Icons.share_location, size: 18, color: scheme.primary),
          const SizedBox(width: 6),
          Expanded(child: Text('Location shared with the office', style: t.bodySmall?.copyWith(color: scheme.primary, fontWeight: FontWeight.w600))),
        ]),
      );
    }
    return Container(
      key: Key('sharing-off-${job.number}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
      decoration: BoxDecoration(color: scheme.errorContainer.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(10)),
      child: Row(children: [
        Icon(Icons.location_off, color: scheme.error),
        const SizedBox(width: 8),
        Expanded(child: Text('Your location is not shared. The office cannot see the truck on the map.', style: t.bodySmall)),
        const SizedBox(width: 6),
        FilledButton.tonal(key: Key('share-location-${job.number}'), onPressed: () => shareLocation(context, ref, job), child: const Text('Share location')),
      ]),
    );
  }
}

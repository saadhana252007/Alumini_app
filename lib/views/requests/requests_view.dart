import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants.dart';
import '../../core/widgets/common.dart';
import '../../data/models/booking.dart';
import '../../viewmodels/request_viewmodel.dart';
import '../../viewmodels/session_viewmodel.dart';
import 'request_tile.dart';

/// Incoming requests: Pending + Awaiting Approval.
class RequestsView extends ConsumerStatefulWidget {
  const RequestsView({super.key, this.initialStatus});
  final String? initialStatus;

  @override
  ConsumerState<RequestsView> createState() => _RequestsViewState();
}

class _RequestsViewState extends ConsumerState<RequestsView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _applyStatus(widget.initialStatus);
    });
  }

  @override
  void didUpdateWidget(covariant RequestsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialStatus != oldWidget.initialStatus) {
      _applyStatus(widget.initialStatus);
    }
  }

  void _applyStatus(String? s) {
    final notifier = ref.read(incomingFilterProvider.notifier);
    final u = (s ?? '').toUpperCase();
    if (u == 'PENDING' || u == 'AWAITING_APPROVAL_EDC' || u == 'PENDING_EDC') {
      notifier.setStatuses(['AWAITING_APPROVAL_EDC', 'pending_edc', 'submitted', 'pending']);
    } else if (u == 'PENDING_DEAN' || u == 'AWAITING') {
      notifier.setStatuses(['PENDING_DEAN', 'pending_dean', 'awaiting_approval']);
    } else if (u == 'DEAN_APPROVED' || u == 'APPROVED_BY_DEAN') {
      notifier.setStatuses(['APPROVED_BY_DEAN', 'dean_approved']);
    } else {
      notifier.setStatuses([
        'AWAITING_APPROVAL_EDC',
        'pending_edc',
        'submitted',
        'pending',
        'PENDING_DEAN',
        'pending_dean',
        'awaiting_approval',
        'APPROVED_BY_DEAN',
        'dean_approved',
      ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(incomingRequestsProvider);
    final notifier = ref.read(incomingFilterProvider.notifier);
    final filter = ref.watch(incomingFilterProvider);

    return PageScaffold(
      title: 'Incoming requests',
      subtitle: 'Requisitions pending or awaiting approval',
      actions: [
        if (ref.can(Perm.requestCreate))
          FilledButton.icon(
            onPressed: () => context.go('/requests/new'),
            icon: const Icon(Icons.add),
            label: const Text('New requisition'),
          ),
      ],
      child: Column(children: [
        Wrap(spacing: 10, runSpacing: 10, children: [
          SizedBox(
            width: 280,
            child: TextField(
              decoration: const InputDecoration(
                  hintText: 'Search name, reference, organisation',
                  prefixIcon: Icon(Icons.search)),
              onChanged: notifier.setQuery,
            ),
          ),
          SizedBox(
            width: 200,
            child: DropdownButtonFormField<String?>(
              value: filter.roomType,
              decoration: const InputDecoration(labelText: 'Room type'),
              items: [
                const DropdownMenuItem(value: null, child: Text('All')),
                for (final e in roomTypes.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: notifier.setRoomType,
            ),
          ),
          SizedBox(
            width: 220,
            child: DropdownButtonFormField<String>(
              value: () {
                if (filter.statuses.isEmpty) return 'all';
                final first = filter.statuses.first.toUpperCase();
                if (first == 'AWAITING_APPROVAL_EDC' || first == 'PENDING_EDC' || first == 'PENDING') return 'pending_edc';
                if (first == 'PENDING_DEAN' || first == 'AWAITING_APPROVAL') return 'pending_dean';
                if (first == 'APPROVED_BY_DEAN' || first == 'DEAN_APPROVED') return 'dean_approved';
                return 'all';
              }(),
              decoration: const InputDecoration(labelText: 'Stage'),
              items: const [
                DropdownMenuItem(value: 'all', child: Text('All open')),
                DropdownMenuItem(value: 'pending_edc', child: Text('Pending EDC')),
                DropdownMenuItem(value: 'pending_dean', child: Text('Pending Dean')),
                DropdownMenuItem(value: 'dean_approved', child: Text('Dean Approved')),
              ],
              onChanged: (v) => notifier.setStatuses(switch (v) {
                'pending_edc' => const ['AWAITING_APPROVAL_EDC', 'pending_edc', 'submitted', 'pending'],
                'pending_dean' => const ['PENDING_DEAN', 'pending_dean', 'awaiting_approval'],
                'dean_approved' => const ['APPROVED_BY_DEAN', 'dean_approved'],
                _ => const [
                  'AWAITING_APPROVAL_EDC',
                  'pending_edc',
                  'submitted',
                  'pending',
                  'PENDING_DEAN',
                  'pending_dean',
                  'awaiting_approval',
                  'APPROVED_BY_DEAN',
                  'dean_approved',
                ],
              }),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        Expanded(
            child: _RequestList(
                value: list,
                onRetry: () => ref.invalidate(incomingRequestsProvider))),
      ]),
    );
  }
}

class _RequestList extends StatelessWidget {
  const _RequestList({required this.value, required this.onRetry});
  final AsyncValue<List<BookingRequest>> value;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return AsyncBody<List<BookingRequest>>(
      value: value,
      onRetry: onRetry,
      isEmpty: (l) => l.isEmpty,
      emptyMessage: 'No requests to review.',
      emptyIcon: Icons.fact_check_outlined,
      data: (l) => ListView.builder(
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: l.length,
        itemBuilder: (_, i) => RequestTile(request: l[i]),
      ),
    );
  }
}

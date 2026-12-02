import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../../data/models/booking.dart';

class RequestTile extends StatelessWidget {
  const RequestTile({super.key, required this.request});
  final BookingRequest request;

  @override
  Widget build(BuildContext context) {
    final r = request;
    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: AppColors.line)),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => context.go('/requests/${r.id}'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: r.isSah
                              ? const Color(0xFFC9A24B).withAlpha(40)
                              : const Color(0xFF0B2545).withAlpha(25),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: r.isSah
                                ? const Color(0xFFC9A24B)
                                : const Color(0xFF0B2545),
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          r.isSah ? 'SAH' : 'EDC',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 10,
                            color: r.isSah
                                ? const Color(0xFF8E6A1B)
                                : const Color(0xFF0B2545),
                          ),
                        ),
                      ),
                      Text(
                        r.reference,
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, color: AppColors.navy),
                      ),
                      if (r.isBookedForSomeoneElse)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3EFE6),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                                color: const Color(0xFFC9A24B), width: 0.8),
                          ),
                          child: const Text(
                            'Guest Stay',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 9.5,
                              color: Color(0xFF0B2545),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  flex: 0,
                  child: StatusChip(r.status),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              r.isBookedForSomeoneElse
                  ? '${r.guestName} (Guest) · Booked by ${r.visitorName}'
                  : r.visitorName,
              style:
                  const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
            ),
            if ((r.organization ?? '').isNotEmpty)
              Text(r.organization!,
                  style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 8),
            Wrap(spacing: 16, runSpacing: 4, children: [
              _meta(Icons.category_outlined, 'Category ${r.categoryLabel}'),
              _meta(Icons.bed_outlined,
                  '${roomTypes[r.roomType]} x${r.numRooms}'),
              _meta(Icons.login, fmtDateTime(r.arrivalAt)),
              _meta(Icons.logout, fmtDateTime(r.departureAt)),
              if (r.allottedRoomNo != null)
                _meta(Icons.meeting_room_outlined, 'Room ${r.allottedRoomNo}'),
              if (r.estimatedAmount != null)
                _meta(Icons.payments_outlined, fmtMoney(r.estimatedAmount)),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _meta(IconData i, String t) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(i, size: 15, color: AppColors.muted),
        const SizedBox(width: 4),
        Text(t, style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
      ]);
}

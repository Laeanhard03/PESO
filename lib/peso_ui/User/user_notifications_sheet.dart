import 'package:flutter/material.dart';

import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_theme.dart';

/// The applicant's notifications: application status, sending to PESO and
/// residency. "New" items first, each with an icon, colour and time.
class UserNotificationsSheet extends StatelessWidget {
  const UserNotificationsSheet({
    super.key,
    required this.notifications,
    required this.onOpen,
    required this.onMarkAllRead,
    required this.onViewAll,
  });

  final List<Map<String, dynamic>> notifications;
  final ValueChanged<Map<String, dynamic>> onOpen;
  final VoidCallback? onMarkAllRead;
  final VoidCallback onViewAll;

  @override
  Widget build(BuildContext context) {
    final fresh = notifications.where((n) => n['read'] != true).toList();
    final earlier = notifications.where((n) => n['read'] == true).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Notifications',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: context.pesoTextPrimary,
                      ),
                    ),
                    Text(
                      fresh.isEmpty
                          ? 'You are all caught up'
                          : '${fresh.length} new',
                      style: TextStyle(color: context.pesoTextSecondary),
                    ),
                  ],
                ),
              ),
              if (fresh.isNotEmpty)
                TextButton.icon(
                  key: const Key('user-notifications-mark-all'),
                  onPressed: onMarkAllRead,
                  icon: const Icon(Icons.done_all_rounded, size: 18),
                  label: const Text('Mark all as read'),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Flexible(
          child: notifications.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.notifications_none_rounded,
                        size: 44,
                        color: context.pesoTextSecondary,
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'No updates yet. Apply for a job and its updates will show here.',
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                )
              : ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  children: [
                    if (fresh.isNotEmpty) _heading(context, 'New'),
                    for (final item in fresh) _tile(context, item),
                    if (earlier.isNotEmpty) _heading(context, 'Earlier'),
                    for (final item in earlier) _tile(context, item),
                  ],
                ),
        ),
        const Divider(height: 1),
        TextButton(
          onPressed: onViewAll,
          child: const Text('View all applications in Outcomes'),
        ),
      ],
    );
  }

  Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 11.5,
        letterSpacing: 0.8,
        fontWeight: FontWeight.w800,
        color: context.pesoTextSecondary,
      ),
    ),
  );

  Widget _tile(BuildContext context, Map<String, dynamic> item) {
    final read = item['read'] == true;
    final tone = switch (item['tone']) {
      'success' => PesoTone.success,
      'danger' => PesoTone.danger,
      'warning' => PesoTone.warning,
      _ => PesoTone.info,
    };
    final colors = PesoToneColors.of(context, tone);
    final icon = switch (item['kind']) {
      'peso_submission' => item['status'] == 'sent'
          ? Icons.mark_email_read_outlined
          : Icons.error_outline_rounded,
      'residency' => Icons.home_work_outlined,
      'concern' => Icons.forum_outlined,
      _ => switch (item['status']) {
        'accepted' => Icons.celebration_outlined,
        'matched' => Icons.verified_outlined,
        'rejected' => Icons.cancel_outlined,
        'action_required' => Icons.assignment_late_outlined,
        'under_review' => Icons.hourglass_top_rounded,
        _ => Icons.assignment_turned_in_outlined,
      },
    };
    final when = userNotificationAge(item['createdAt']);
    return Material(
      color: read ? Colors.transparent : colors.background.withValues(alpha: 0.35),
      child: InkWell(
        key: ValueKey('user-notification-${item['id']}'),
        onTap: () => onOpen(item),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 19,
                backgroundColor: colors.background,
                child: Icon(icon, size: 20, color: colors.foreground),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item['title']?.toString() ?? 'Update',
                      style: TextStyle(
                        fontWeight: read ? FontWeight.w600 : FontWeight.w800,
                        color: context.pesoTextPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item['message']?.toString() ?? '',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: context.pesoTextSecondary),
                    ),
                    if (when.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        when,
                        style: TextStyle(
                          fontSize: 12,
                          color: context.pesoTextSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (!read)
                Padding(
                  padding: const EdgeInsets.only(left: 8, top: 6),
                  child: Icon(Icons.circle, size: 9, color: colors.foreground),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String userNotificationAge(Object? value, {DateTime? now}) {
  final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
  if (date == null) return '';
  final diff = (now ?? DateTime.now()).difference(date);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  if (diff.inDays < 7) return '${diff.inDays} day${diff.inDays == 1 ? '' : 's'} ago';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${months[date.month - 1]} ${date.day}, ${date.year}';
}

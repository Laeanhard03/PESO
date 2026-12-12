import 'dart:async';

import 'package:flutter/material.dart';

import '../../peso_services/peso_api_client.dart';

typedef AdminNotificationLoader = Future<Map<String, dynamic>> Function();
typedef AdminNotificationMarker = Future<Map<String, dynamic>> Function({
  List<String> ids,
  bool all,
});
typedef AdminNotificationDeleter = Future<Map<String, dynamic>> Function({
  List<String> ids,
  bool allRead,
});

/// Bell in the Admin top bar: new registrations, new applications and
/// applications sent to PESO. Unread count, list, mark as read, history.
class AdminNotificationBell extends StatefulWidget {
  const AdminNotificationBell({
    super.key,
    this.onOpen,
    this.loader,
    this.marker,
    this.deleter,
    this.refreshEvery = const Duration(seconds: 20),
    this.showPopups = true,
  });

  /// Called with the tapped notification so Admin can open the right page.
  final ValueChanged<Map<String, dynamic>>? onOpen;
  final AdminNotificationLoader? loader;
  final AdminNotificationMarker? marker;
  final AdminNotificationDeleter? deleter;
  final Duration refreshEvery;

  /// Show a short message at the bottom of the screen when something new
  /// arrives (a new registration, a concern, an application). It goes away
  /// by itself; the bell keeps the full list.
  final bool showPopups;

  @override
  State<AdminNotificationBell> createState() => _AdminNotificationBellState();
}

class _AdminNotificationBellState extends State<AdminNotificationBell> {
  List<Map<String, dynamic>> _items = const [];
  int _unread = 0;
  Timer? _timer;
  bool _loading = false;
  String? _error;
  final Set<String> _seenIds = <String>{};
  bool _firstLoadDone = false;

  AdminNotificationLoader get _load =>
      widget.loader ?? () => PesoApiClient.adminListNotifications();
  AdminNotificationMarker get _mark =>
      widget.marker ?? PesoApiClient.adminMarkNotificationsRead;
  AdminNotificationDeleter get _delete =>
      widget.deleter ?? PesoApiClient.adminDeleteNotifications;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    _timer = Timer.periodic(widget.refreshEvery, (_) => unawaited(_refresh()));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading) return;
    _loading = true;
    try {
      final data = await _load();
      if (!mounted) return;
      final raw = data['notifications'];
      setState(() {
        _items = raw is List
            ? raw
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList()
            : const [];
        _unread = (data['unreadCount'] as num?)?.toInt() ?? 0;
        _error = null;
      });
      _announceNew();
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _error = error is PesoApiException
            ? error.message
            : 'Notifications could not be loaded.',
      );
    } finally {
      _loading = false;
    }
  }

  /// Pops up the notifications that appeared since the last refresh. The
  /// first load only remembers what is already there, so opening Admin does
  /// not replay old notifications.
  void _announceNew() {
    final fresh = <Map<String, dynamic>>[];
    for (final item in _items) {
      final id = item['id']?.toString() ?? '';
      if (id.isEmpty || !_seenIds.add(id)) continue;
      if (_firstLoadDone && item['read'] != true) fresh.add(item);
    }
    _firstLoadDone = true;
    if (!widget.showPopups || fresh.isEmpty) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    final newest = fresh.first;
    final title = newest['title']?.toString().trim() ?? '';
    final message = newest['message']?.toString().trim() ?? '';
    final more = fresh.length > 1 ? ' (+${fresh.length - 1} more)' : '';
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('admin-notification-popup'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 6),
          content: Row(
            children: [
              const Icon(
                Icons.notifications_active_outlined,
                color: Colors.white,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  [
                        if (title.isNotEmpty) title,
                        if (message.isNotEmpty) message,
                      ].join(' — ') +
                      more,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          action: widget.onOpen == null
              ? null
              : SnackBarAction(
                  label: 'View',
                  onPressed: () => widget.onOpen?.call(newest),
                ),
        ),
      );
  }

  Future<void> _markRead({
    List<String> ids = const [],
    bool all = false,
  }) async {
    try {
      final result = await _mark(ids: ids, all: all);
      if (!mounted) return;
      setState(() {
        _unread = (result['unreadCount'] as num?)?.toInt() ?? _unread;
        _items = [
          for (final item in _items)
            all || ids.contains(item['id']) ? {...item, 'read': true} : item,
        ];
      });
    } catch (_) {
      // The bell keeps the item unread; the next refresh shows the truth.
    }
  }

  /// Delete one notification, or every notification already read.
  Future<void> _deleteItems({
    List<String> ids = const [],
    bool allRead = false,
  }) async {
    try {
      final result = await _delete(ids: ids, allRead: allRead);
      if (!mounted) return;
      setState(() {
        _unread = (result['unreadCount'] as num?)?.toInt() ?? _unread;
        _items = [
          for (final item in _items)
            if (!(allRead ? item['read'] == true : ids.contains(item['id'])))
              item,
        ];
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not delete. Please try again.');
      }
    }
  }

  Future<void> _openPanel() async {
    await _refresh();
    if (!mounted) return;
    final wide = MediaQuery.sizeOf(context).width >= 600;
    final panel = StatefulBuilder(
      builder: (context, setPanel) {
        Future<void> run(Future<void> Function() action) async {
          await action();
          setPanel(() {});
        }

        return _NotificationPanel(
          items: _items,
          unread: _unread,
          error: _error,
          onRefresh: () => run(_refresh),
          onMarkAll: _unread == 0
              ? null
              : () => run(() => _markRead(all: true)),
          onClearRead: _items.any((item) => item['read'] == true)
              ? () => run(() => _deleteItems(allRead: true))
              : null,
          onDelete: (item) {
            final id = item['id']?.toString() ?? '';
            if (id.isEmpty) return;
            unawaited(run(() => _deleteItems(ids: [id])));
          },
          onTap: (item) async {
            final id = item['id']?.toString() ?? '';
            if (item['read'] != true && id.isNotEmpty) {
              await _markRead(ids: [id]);
            }
            if (!context.mounted) return;
            Navigator.of(context).pop();
            widget.onOpen?.call(item);
          },
        );
      },
    );
    await showDialog<void>(
      context: context,
      builder: (_) => wide
          ? Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.only(top: 72, right: 16),
                child: Material(
                  elevation: 8,
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: SizedBox(width: 400, height: 520, child: panel),
                ),
              ),
            )
          : Dialog.fullscreen(child: panel),
    );
  }

  @override
  Widget build(BuildContext context) {
    final label = _unread > 99 ? '99+' : '$_unread';
    return IconButton(
      key: const Key('admin-notification-bell'),
      tooltip: _unread == 0 ? 'Notifications' : '$_unread unread notifications',
      onPressed: _openPanel,
      icon: Badge(
        isLabelVisible: _unread > 0,
        label: Text(label, key: const Key('admin-notification-count')),
        child: const Icon(Icons.notifications_none_rounded),
      ),
    );
  }
}

class _NotificationPanel extends StatelessWidget {
  const _NotificationPanel({
    required this.items,
    required this.unread,
    required this.error,
    required this.onRefresh,
    required this.onMarkAll,
    required this.onClearRead,
    required this.onDelete,
    required this.onTap,
  });

  final List<Map<String, dynamic>> items;
  final int unread;
  final String? error;
  final VoidCallback onRefresh;
  final VoidCallback? onMarkAll;
  final VoidCallback? onClearRead;
  final ValueChanged<Map<String, dynamic>> onDelete;
  final ValueChanged<Map<String, dynamic>> onTap;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(
          unread == 0 ? 'Notifications' : 'Notifications ($unread new)',
        ),
        actions: [
          TextButton(
            key: const Key('admin-notifications-mark-all'),
            onPressed: onMarkAll,
            child: const Text('Mark all as read'),
          ),
          IconButton(
            key: const Key('admin-notifications-clear-read'),
            tooltip: 'Delete all read notifications',
            onPressed: onClearRead,
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
          IconButton(
            tooltip: 'Close',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => onRefresh(),
        child: items.isEmpty
            ? ListView(
                children: [
                  const SizedBox(height: 80),
                  Icon(
                    error == null
                        ? Icons.notifications_off_outlined
                        : Icons.cloud_off_rounded,
                    size: 40,
                    color: Colors.grey,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    error ?? 'No notifications yet.',
                    textAlign: TextAlign.center,
                  ),
                ],
              )
            : ListView.separated(
                itemCount: items.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final item = items[index];
                  final read = item['read'] == true;
                  final (icon, color) = switch (item['kind']) {
                    'registration' => (
                      Icons.person_add_alt_1_rounded,
                      const Color(0xFF1F7A9C),
                    ),
                    'peso_submission' => (
                      Icons.mark_email_read_outlined,
                      const Color(0xFF006D37),
                    ),
                    'concern' => (
                      Icons.forum_outlined,
                      const Color(0xFF6B4FA0),
                    ),
                    _ => (Icons.work_outline_rounded, const Color(0xFFB7791F)),
                  };
                  return ListTile(
                    key: ValueKey('admin-notification-${item['id']}'),
                    tileColor: read ? null : const Color(0xFFF0F8F3),
                    leading: CircleAvatar(
                      backgroundColor: color.withValues(alpha: 0.12),
                      child: Icon(icon, color: color, size: 20),
                    ),
                    title: Text(
                      item['title']?.toString() ?? '',
                      style: TextStyle(
                        fontWeight: read ? FontWeight.w500 : FontWeight.w800,
                      ),
                    ),
                    subtitle: Text(
                      '${item['message'] ?? ''}\n${adminNotificationAge(item['createdAt'])}',
                    ),
                    isThreeLine: true,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!read)
                          const Icon(
                            Icons.circle,
                            size: 10,
                            color: Color(0xFF006D37),
                          ),
                        IconButton(
                          key: ValueKey(
                            'admin-notification-delete-${item['id']}',
                          ),
                          tooltip: 'Delete',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => onDelete(item),
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                      ],
                    ),
                    onTap: () => onTap(item),
                  );
                },
              ),
      ),
    );
  }
}

/// "Just now", "5 min ago", "3 h ago", "2 days ago", or the date.
String adminNotificationAge(Object? value, {DateTime? now}) {
  final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
  if (date == null) return '';
  final diff = (now ?? DateTime.now()).difference(date);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  if (diff.inDays < 7) {
    return '${diff.inDays} day${diff.inDays == 1 ? '' : 's'} ago';
  }
  return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

import 'package:flutter/material.dart';

import '../../peso_models/peso_desk.dart';
import '../../peso_services/app_toast.dart';
import '../../peso_services/peso_api_client.dart';
import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_theme.dart';

/// Loads and saves the desk details (injectable for tests).
abstract class PesoDeskApi {
  Future<PesoDeskInfo> load();
  Future<PesoDeskInfo> save(PesoDeskInfo desk);
}

class PesoServerDeskApi implements PesoDeskApi {
  const PesoServerDeskApi();

  @override
  Future<PesoDeskInfo> load() async =>
      PesoDeskInfo.fromJson((await PesoApiClient.adminGetPesoDesk())['desk']);

  @override
  Future<PesoDeskInfo> save(PesoDeskInfo desk) async => PesoDeskInfo.fromJson(
    (await PesoApiClient.adminSavePesoDesk(desk.toJson()))['desk'],
  );
}

/// Admin → Job Postings → PESO Desk: the Walk-in & LRA Desk details that job
/// seekers see in the Job Feed and in Settings.
class PesoDeskSection extends StatefulWidget {
  const PesoDeskSection({super.key, this.api = const PesoServerDeskApi()});

  final PesoDeskApi api;

  @override
  State<PesoDeskSection> createState() => _PesoDeskSectionState();
}

class _PesoDeskSectionState extends State<PesoDeskSection> {
  static const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _modes = {
    'schedule': 'Follow the schedule',
    'open': 'Open now',
    'closed': 'Closed now',
  };

  final _name = TextEditingController();
  final _location = TextEditingController();
  final _notice = TextEditingController();
  PesoDeskInfo _saved = PesoDeskInfo.fallback;
  List<int> _days = const [];
  String _opensAt = '08:00';
  String _closesAt = '17:00';
  String _mode = 'schedule';
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  String? _formError;

  @override
  void initState() {
    super.initState();
    for (final controller in [_name, _location, _notice]) {
      controller.addListener(() => setState(() {}));
    }
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _location.dispose();
    _notice.dispose();
    super.dispose();
  }

  void _fill(PesoDeskInfo desk) {
    _saved = desk;
    _name.text = desk.name;
    _location.text = desk.location;
    _notice.text = desk.notice;
    _days = [...desk.days];
    _opensAt = desk.opensAt;
    _closesAt = desk.closesAt;
    _mode = desk.mode;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final desk = await widget.api.load();
      if (mounted) setState(() => _fill(desk));
    } catch (error) {
      if (mounted) {
        setState(
          () => _loadError = error is PesoApiException
              ? error.message
              : 'The desk details could not be loaded from the PESO API.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  PesoDeskInfo get _draft => PesoDeskInfo(
    name: _name.text.trim(),
    location: _location.text.trim(),
    days: [..._days]..sort(),
    opensAt: _opensAt,
    closesAt: _closesAt,
    mode: _mode,
    notice: _notice.text.trim(),
  );

  bool get _changed => _draft != _saved;

  String? get _problem {
    if (_name.text.trim().isEmpty) return 'Enter the desk name.';
    if (_location.text.trim().isEmpty) return 'Enter where the desk is.';
    if (_days.isEmpty) return 'Choose at least one open day.';
    if (_closesAt.compareTo(_opensAt) <= 0) {
      return 'Closing time must be later than opening time.';
    }
    return null;
  }

  Future<void> _pickTime({required bool opening}) async {
    final current = opening ? _opensAt : _closesAt;
    final parts = current.split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.parse(parts[0]),
        minute: int.parse(parts[1]),
      ),
    );
    if (picked == null || !mounted) return;
    final value =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    setState(() => opening ? _opensAt = value : _closesAt = value);
  }

  Future<void> _save() async {
    final problem = _problem;
    if (problem != null) {
      setState(() => _formError = problem);
      return;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      final saved = await widget.api.save(_draft);
      if (!mounted) return;
      setState(() => _fill(saved));
      // Job seekers on this device see the change right away.
      PesoDeskStore.current.value = saved;
      AppToast.success(
        context,
        'Desk details saved. Job seekers see them now.',
      );
    } catch (error) {
      if (mounted) {
        setState(
          () => _formError = error is PesoApiException
              ? error.message
              : 'The desk details could not be saved. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadError != null) {
      return PesoErrorState(
        title: 'Desk details could not be loaded',
        message: _loadError!,
        onRetry: _load,
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 900;
          final form = _buildForm(context);
          final preview = _buildPreview(context);
          if (!wide) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [form, const SizedBox(height: 16), preview],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: form),
              const SizedBox(width: 20),
              Expanded(flex: 2, child: preview),
            ],
          );
        },
      ),
    );
  }

  Widget _buildForm(BuildContext context) {
    return PesoCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PesoSectionHeader(
            title: 'Walk-in & LRA Desk',
            subtitle: 'Shown to job seekers in the Job Feed and in Settings.',
            icon: Icons.support_agent_rounded,
          ),
          const SizedBox(height: 18),
          TextField(
            key: const ValueKey('desk-name'),
            controller: _name,
            maxLength: 80,
            decoration: pesoInputDecoration(context, label: 'Desk name'),
          ),
          const SizedBox(height: 4),
          TextField(
            key: const ValueKey('desk-location'),
            controller: _location,
            maxLength: 160,
            decoration: pesoInputDecoration(
              context,
              label: 'Location',
              icon: Icons.place_outlined,
            ),
          ),
          const SizedBox(height: 8),
          Text('Open days', style: PesoType.label(context)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var day = 1; day <= 7; day++)
                FilterChip(
                  key: ValueKey('desk-day-$day'),
                  label: Text(_dayNames[day - 1]),
                  selected: _days.contains(day),
                  onSelected: (on) => setState(
                    () => _days = on
                        ? [..._days, day]
                        : _days.where((item) => item != day).toList(),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _timeButton(context, 'Opens', _opensAt, opening: true),
              _timeButton(context, 'Closes', _closesAt, opening: false),
            ],
          ),
          const SizedBox(height: 18),
          Text('Open status', style: PesoType.label(context)),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            key: const ValueKey('desk-mode'),
            showSelectedIcon: false,
            segments: [
              for (final entry in _modes.entries)
                ButtonSegment(value: entry.key, label: Text(entry.value)),
            ],
            selected: {_mode},
            onSelectionChanged: (value) => setState(() => _mode = value.first),
          ),
          const SizedBox(height: 6),
          Text(
            _mode == 'schedule'
                ? 'Shows Open during the hours above (Philippine time), Closed otherwise.'
                : 'Overrides the schedule until you change it back, for example on holidays.',
            style: PesoType.caption(context),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('desk-notice'),
            controller: _notice,
            maxLength: 160,
            decoration: pesoInputDecoration(
              context,
              label: 'Notice (optional)',
              hintText: 'e.g. Closed on Dec 8 for the holiday',
              icon: Icons.campaign_outlined,
            ),
          ),
          if (_formError != null) ...[
            const SizedBox(height: 8),
            PesoNotice(message: _formError!, tone: PesoTone.danger),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 10,
              runSpacing: 10,
              children: [
                PesoButton(
                  key: const ValueKey('desk-reset'),
                  label: 'Discard changes',
                  variant: PesoButtonVariant.text,
                  onPressed: _changed && !_saving
                      ? () => setState(() {
                          _fill(_saved);
                          _formError = null;
                        })
                      : null,
                ),
                PesoButton(
                  key: const ValueKey('desk-save'),
                  label: 'Save desk details',
                  icon: Icons.save_outlined,
                  loading: _saving,
                  onPressed: _changed && !_saving ? _save : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _timeButton(
    BuildContext context,
    String label,
    String value, {
    required bool opening,
  }) {
    return OutlinedButton.icon(
      key: ValueKey(opening ? 'desk-opens' : 'desk-closes'),
      onPressed: () => _pickTime(opening: opening),
      icon: const Icon(Icons.schedule_rounded, size: 18),
      label: Text('$label ${PesoDeskInfo.formatTime(value)}'),
    );
  }

  Widget _buildPreview(BuildContext context) {
    final desk = _draft;
    final valid = _problem == null;
    final open = desk.isOpenAt(DateTime.now());
    final colors = Theme.of(context).colorScheme;
    return PesoCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('What job seekers see', style: PesoType.label(context)),
          const SizedBox(height: 12),
          Container(
            key: const ValueKey('desk-preview'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.pesoSurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.pesoBorder),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.support_agent_rounded, color: context.pesoAccent),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        desk.name.isEmpty ? 'Desk name' : desk.name,
                        style: PesoType.label(context)
                            .copyWith(color: context.pesoTextPrimary),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        valid
                            ? '${desk.location} · ${desk.hoursLabel}'
                            : desk.location,
                        style: PesoType.caption(context),
                      ),
                      if (desk.notice.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          desk.notice,
                          style: PesoType.caption(context).copyWith(
                            color: context.pesoTextPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                PesoStatusChip(
                  label: open ? 'Open' : 'Closed',
                  tone: open ? PesoTone.success : PesoTone.neutral,
                  dense: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _changed ? 'Not saved yet.' : 'This is what job seekers see now.',
            style: PesoType.caption(context)
                .copyWith(color: _changed ? colors.tertiary : null),
          ),
        ],
      ),
    );
  }
}

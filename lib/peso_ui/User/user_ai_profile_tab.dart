import 'dart:async';

import 'package:flutter/material.dart';

import 'user_job_feed_tab.dart'; // Imports FadeSlideEntrance
import 'profile_document_dialog.dart';
import 'nsrp_entries_editor.dart';
import '../Reusable_Designs/design_tokens.dart';
import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_premium_ui.dart';
import '../Reusable_Designs/peso_theme.dart';

class UserAiProfileTab extends StatelessWidget {
  final TextEditingController nameController;
  final TextEditingController titleController;
  final TextEditingController bioController;
  final List<String> userSkills;
  final Map<String, dynamic> aiProfileData;
  final bool aiExtractionUnavailable;
  final bool sourcesSaved;
  final bool retryingAi;
  final Future<void> Function()? onRetryAi;
  final Map<String, dynamic> resumeData;
  final Map<String, dynamic> pesoFormData;
  final List<Map<String, dynamic>> artifacts;
  final Future<bool> Function(String category)? onReplacePdf;
  final Future<void> Function(Map<String, dynamic>)? onSaveNsrp;
  final VoidCallback? onRebuildNsrp;
  final String Function(String) translate;
  final Future<void> Function()? onSavePersonalDetails;
  final VoidCallback? onEditQualifications;
  final Color primary;
  final Color textDark;
  final Color textLight;

  const UserAiProfileTab({
    super.key,
    required this.nameController,
    required this.titleController,
    required this.bioController,
    required this.userSkills,
    required this.aiProfileData,
    this.aiExtractionUnavailable = false,
    this.sourcesSaved = true,
    this.retryingAi = false,
    this.onRetryAi,
    required this.resumeData,
    required this.pesoFormData,
    required this.artifacts,
    this.onReplacePdf,
    this.onSaveNsrp,
    this.onRebuildNsrp,
    required this.translate,
    this.onSavePersonalDetails,
    this.onEditQualifications,
    required this.primary,
    required this.textDark,
    required this.textLight,
  });

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final compact = screenWidth < 600;
    final medium = screenWidth < 1024;
    final personalAnchor = GlobalKey();
    final documentsAnchor = GlobalKey();
    final backgroundAnchor = GlobalKey();
    final formAnchor = GlobalKey();
    final resumeAnchor = GlobalKey();
    Widget jumpChip(String label, IconData icon, GlobalKey anchor) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(
        avatar: Icon(icon, color: context.pesoAccent, size: 17),
        label: Text(label),
        labelStyle: TextStyle(
          color: context.pesoTextPrimary,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        backgroundColor: context.pesoSurface,
        side: BorderSide(color: context.pesoBorder),
        shape: const StadiumBorder(),
        onPressed: () {
          final target = anchor.currentContext;
          if (target == null) return;
          Scrollable.ensureVisible(
            target,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
            alignment: 0.05,
          );
        },
      ),
    );
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        compact ? 16 : (medium ? 24 : 40),
        compact ? 16 : (medium ? 24 : 32),
        compact ? 16 : (medium ? 24 : 40),
        40,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FadeSlideEntrance(
                delay: 0,
                child: PesoPageHeader(
                  title: translate(
                    aiExtractionUnavailable
                        ? 'Saved Profile & Forms'
                        : 'AI Extracted Profile',
                  ),
                  description: translate(
                    aiExtractionUnavailable
                        ? 'Review your submitted resume and saved NSRP Form 1. AI extraction can be retried.'
                        : 'Review your AI-extracted background, submitted resume, and saved NSRP Form 1 details below.',
                  ),
                  eyebrow: 'A clearer picture of your strengths',
                  icon: Icons.auto_awesome_rounded,
                ),
              ),
              const SizedBox(height: 16),
              FadeSlideEntrance(
                delay: 120,
                child: _buildSummaryCard(context, compact),
              ),
              if (aiExtractionUnavailable) ...[
                const SizedBox(height: 16),
                _buildAiPendingBanner(context),
              ],
              const SizedBox(height: 16),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    jumpChip(
                      'My details',
                      Icons.person_outline,
                      personalAnchor,
                    ),
                    jumpChip(
                      'Saved documents',
                      Icons.folder_open_outlined,
                      documentsAnchor,
                    ),
                    if (_hasAiBackground)
                      jumpChip(
                        'AI background',
                        Icons.auto_awesome_outlined,
                        backgroundAnchor,
                      ),
                    if (_formEntries.isNotEmpty)
                      jumpChip(
                        'NSRP entries',
                        Icons.assignment_outlined,
                        formAnchor,
                      ),
                    if (_resumeFields.isNotEmpty)
                      jumpChip(
                        'Resume content',
                        Icons.description_outlined,
                        resumeAnchor,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              FadeSlideEntrance(
                delay: 240,
                child: Container(
                  key: personalAnchor,
                  child: _buildPersonalSection(context),
                ),
              ),
              Container(
                key: documentsAnchor,
                child: _buildDocumentsSection(context),
              ),
              if (_hasAiBackground)
                Container(
                  key: backgroundAnchor,
                  child: _buildAiBackgroundSection(context),
                ),
              if (_formEntries.isNotEmpty)
                Container(
                  key: formAnchor,
                  child: _buildNsrpDetailsSection(context),
                ),
              if (_resumeFields.isNotEmpty ||
                  (resumeData['plainText']?.toString().trim().isNotEmpty ??
                      false))
                Container(
                  key: resumeAnchor,
                  child: _buildResumeDetailsSection(context),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- summary

  Widget _buildSummaryCard(BuildContext context, bool compact) {
    return PesoCard(
      padding: EdgeInsets.all(compact ? 16 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListenableBuilder(
            listenable: Listenable.merge([nameController, titleController]),
            builder: (context, _) {
              final name = nameController.text.trim();
              final title = titleController.text.trim();
              return Row(
                children: [
                  _InitialsAvatar(name: name, size: compact ? 56 : 68),
                  SizedBox(width: compact ? 14 : 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name.isEmpty ? 'Your name' : name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: name.isEmpty
                                ? context.pesoTextMuted
                                : context.pesoTextPrimary,
                            fontSize: compact ? 19 : 23,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          title.isEmpty ? 'Add a professional title' : title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.pesoTextSecondary,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              // Honest status labels: these only say what is saved on the
              // jobseeker's profile, never that PESO has verified anything.
              PesoStatusChip(
                label: _hasResumeSource ? 'Resume saved' : 'No resume yet',
                tone: _hasResumeSource ? PesoTone.success : PesoTone.neutral,
                icon: _hasResumeSource
                    ? Icons.check_circle_outline_rounded
                    : Icons.description_outlined,
              ),
              PesoStatusChip(
                label: _hasNsrpSource
                    ? 'NSRP Form 1 saved'
                    : 'NSRP Form 1 not saved',
                tone: _hasNsrpSource ? PesoTone.success : PesoTone.warning,
                icon: _hasNsrpSource
                    ? Icons.check_circle_outline_rounded
                    : Icons.assignment_late_outlined,
              ),
              PesoStatusChip(
                label: aiExtractionUnavailable
                    ? 'AI extraction pending'
                    : 'AI profile ready',
                tone: aiExtractionUnavailable
                    ? PesoTone.warning
                    : PesoTone.info,
                icon: Icons.auto_awesome_outlined,
              ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final tiles = [
                PesoStatTile(
                  value: aiExtractionUnavailable ? '—' : '${userSkills.length}',
                  label: aiExtractionUnavailable
                      ? 'Skills pending'
                      : 'Skills found',
                  icon: Icons.stars_outlined,
                  tone: PesoTone.brand,
                ),
                PesoStatTile(
                  key: const Key('ai-profile-documents-tile'),
                  value: '${artifacts.length}',
                  label: 'Documents',
                  icon: Icons.folder_copy_outlined,
                  onTap: () => unawaited(_showDocumentsSheet(context)),
                  tone: PesoTone.gold,
                ),
                PesoStatTile(
                  value: '${_formEntries.length}',
                  label: 'NSRP fields',
                  icon: Icons.assignment_outlined,
                  tone: PesoTone.info,
                ),
              ];
              const gap = 10.0;
              if (constraints.maxWidth < 420) {
                // Three narrow tiles would squeeze the labels on phones.
                return Column(
                  children: [
                    Row(
                      children: [
                        Expanded(child: tiles[0]),
                        const SizedBox(width: gap),
                        Expanded(child: tiles[1]),
                      ],
                    ),
                    const SizedBox(height: gap),
                    tiles[2],
                  ],
                );
              }
              return Row(
                children: [
                  for (var i = 0; i < tiles.length; i++) ...[
                    if (i > 0) const SizedBox(width: gap),
                    Expanded(child: tiles[i]),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildAiPendingBanner(BuildContext context) {
    final tone = PesoToneColors.of(context, PesoTone.warning);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tone.background,
        borderRadius: BorderRadius.circular(PesoTokens.radiusLG),
        border: Border.all(color: tone.foreground.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, color: tone.foreground),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  sourcesSaved
                      ? 'Your source forms are saved. AI extraction and matching are unavailable or pending.'
                      : 'Your source forms are available here but saving failed. Please save them again when connected.',
                  style: TextStyle(
                    color: context.pesoTextPrimary,
                    fontSize: 14,
                    height: 1.45,
                  ),
                ),
                if (onRetryAi != null) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: retryingAi ? null : onRetryAi,
                    icon: retryingAi
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded),
                    label: Text(
                      retryingAi
                          ? 'Retrying AI extraction...'
                          : 'Retry AI extraction',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- details

  Widget _buildPersonalSection(BuildContext context) {
    return SectionWrapper(
      title: 'My details',
      subtitle: 'Taken from your resume. You can correct anything here.',
      icon: Icons.person_outline_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 600;
              final fields = [
                _buildDesignerTextField(
                  context,
                  'Full Name',
                  'Name from Resume',
                  icon: Icons.badge_outlined,
                  controller: nameController,
                ),
                _buildDesignerTextField(
                  context,
                  'Professional Title',
                  'Title from Resume',
                  icon: Icons.work_outline_rounded,
                  controller: titleController,
                ),
              ];
              return narrow
                  ? Column(
                      children: [
                        fields[0],
                        const SizedBox(height: 16),
                        fields[1],
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: fields[0]),
                        const SizedBox(width: 20),
                        Expanded(child: fields[1]),
                      ],
                    );
            },
          ),
          const SizedBox(height: 20),
          _FieldLabel(
            aiExtractionUnavailable
                ? 'Biography (not AI generated)'
                : 'AI Generated Bilingual Bio',
          ),
          const SizedBox(height: 8),
          TextField(
            controller: bioController,
            minLines: 4,
            maxLines: 8,
            style: TextStyle(
              color: context.pesoTextPrimary,
              fontSize: 15,
              height: 1.5,
            ),
            decoration: _inputDecoration(context, hint: 'A short bio'),
          ),
          if (onSavePersonalDetails != null) ...[
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: const Key('save-ai-profile-edits'),
                onPressed: onSavePersonalDetails,
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save my profile changes'),
              ),
            ),
          ],
          const SizedBox(height: 24),
          Divider(color: context.pesoBorder, height: 1),
          const SizedBox(height: 20),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              _FieldLabel(
                aiExtractionUnavailable
                    ? 'Skills pending AI extraction'
                    : 'AI Extracted Skills',
              ),
              if (onEditQualifications != null)
                TextButton.icon(
                  onPressed: onEditQualifications,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Edit my source qualifications'),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'AI-extracted qualifications must be verified from your submitted sources.',
            style: TextStyle(color: context.pesoTextMuted, fontSize: 13),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: userSkills.isNotEmpty
                ? userSkills
                      .map((skill) => _buildSkillChip(context, skill))
                      .toList()
                : [
                    _buildSkillChip(
                      context,
                      'No skills extracted',
                      muted: true,
                    ),
                  ],
          ),
        ],
      ),
    );
  }

  bool get _hasAiBackground =>
      !aiExtractionUnavailable &&
      (_stringList('education').isNotEmpty ||
          _stringList('employmentHistory').isNotEmpty ||
          _stringList('certifications').isNotEmpty ||
          (aiProfileData['yearsExperience'] is num &&
              (aiProfileData['yearsExperience'] as num) > 0));

  List<String> _stringList(String key) {
    final raw = aiProfileData[key];
    if (raw is! List) return <String>[];
    return raw
        .map((value) => value.toString().trim())
        .where((value) => value.isNotEmpty)
        .toList();
  }

  Widget _buildAiBackgroundSection(BuildContext context) {
    final years = aiProfileData['yearsExperience'];
    return SectionWrapper(
      title: 'AI Extracted Background',
      subtitle: 'What the AI read from your resume and NSRP form.',
      icon: Icons.auto_awesome_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (years is num && years > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: PesoStatusChip(
                label:
                    'Estimated experience: ${years.toInt()} year${years == 1 ? '' : 's'}',
                tone: PesoTone.brand,
                icon: Icons.timeline_rounded,
              ),
            ),
          _buildExtractedList(
            context,
            'Education',
            _stringList('education'),
            Icons.school_outlined,
          ),
          _buildExtractedList(
            context,
            'Employment history',
            _stringList('employmentHistory'),
            Icons.work_outline,
          ),
          _buildExtractedList(
            context,
            'Certifications',
            _stringList('certifications'),
            Icons.workspace_premium_outlined,
          ),
        ],
      ),
    );
  }

  Widget _buildExtractedList(
    BuildContext context,
    String title,
    List<String> values,
    IconData icon,
  ) {
    if (values.isEmpty) return const SizedBox.shrink();
    return _InfoRow(
      icon: icon,
      label: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final value in values)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                value,
                style: TextStyle(
                  color: context.pesoTextPrimary,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  height: 1.45,
                ),
              ),
            ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------- documents

  bool get _hasResumeSource {
    final fileName = resumeData['fileName']?.toString().trim() ?? '';
    final plainText = resumeData['plainText']?.toString().trim() ?? '';
    final fields = resumeData['fields'];
    return fileName.isNotEmpty ||
        plainText.isNotEmpty ||
        (fields is List && fields.isNotEmpty);
  }

  bool get _hasNsrpSource =>
      (pesoFormData['documentType']?.toString().isNotEmpty ?? false) ||
      _formEntries.isNotEmpty;

  bool get _hasSubmittedResumeOrForm => _hasResumeSource || _hasNsrpSource;

  List<Map<String, dynamic>> get _formEntries {
    final raw = pesoFormData['entries'];
    if (raw is! List) return <Map<String, dynamic>>[];
    return raw
        .whereType<Map>()
        .map((value) => Map<String, dynamic>.from(value))
        .where(
          (value) => (value['value']?.toString().trim().isNotEmpty ?? false),
        )
        .toList();
  }

  List<Map<String, dynamic>> get _resumeFields {
    final raw = resumeData['fields'];
    if (raw is! List) return <Map<String, dynamic>>[];
    return raw
        .whereType<Map>()
        .map((value) => Map<String, dynamic>.from(value))
        .where(
          (value) => (value['value']?.toString().trim().isNotEmpty ?? false),
        )
        .toList();
  }

  /// Tapping the "Documents" count lists the resume and NSRP Form 1 the
  /// job seeker saved; each one opens in the PDF preview.
  Future<void> _showDocumentsSheet(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            key: const Key('ai-profile-documents-sheet'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('My documents', style: PesoType.sectionTitle(sheetContext)),
              const SizedBox(height: 4),
              Text(
                'Tap a document to view it.',
                style: PesoType.caption(sheetContext),
              ),
              const SizedBox(height: 12),
              if (artifacts.isEmpty && _hasSubmittedResumeOrForm)
                _buildMissingPdfNotice(sheetContext)
              else if (artifacts.isEmpty)
                const PesoEmptyState(
                  icon: Icons.folder_off_outlined,
                  title: 'No saved documents yet',
                  message:
                      'Make your resume and NSRP Form 1 to see them here.',
                )
              else
                for (final artifact in artifacts)
                  _buildArtifactTile(sheetContext, artifact),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDocumentsSection(BuildContext context) {
    return SectionWrapper(
      title: 'Saved Resumes & Forms',
      subtitle:
          'Your documents are linked to your account and stored privately.',
      icon: Icons.folder_open_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Your submitted documents and form details are associated with your account. Original files are stored privately through the PESO API in MongoDB GridFS when the backend is configured.',
            style: TextStyle(
              color: context.pesoTextSecondary,
              fontSize: 13.5,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 16),
          if (artifacts.isEmpty && _hasSubmittedResumeOrForm)
            _buildMissingPdfNotice(context)
          else if (artifacts.isEmpty)
            const PesoEmptyState(
              icon: Icons.folder_off_outlined,
              title: 'No saved document files yet',
              message: 'Complete onboarding with a resume and the NSRP form to add them here.',
            )
          else
            for (final artifact in artifacts)
              _buildArtifactTile(context, artifact),
        ],
      ),
    );
  }

  Widget _buildMissingPdfNotice(BuildContext context) {
    final tone = PesoToneColors.of(context, PesoTone.warning);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tone.background,
        borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
        border: Border.all(color: tone.foreground.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_hasResumeSource)
            _InfoRow(
              icon: Icons.picture_as_pdf_outlined,
              label: 'Resume submitted',
              value: resumeData['fileName']?.toString().isNotEmpty == true
                  ? resumeData['fileName'].toString()
                  : 'Resume Builder fields are saved to your profile',
            ),
          if (_hasNsrpSource)
            _InfoRow(
              icon: Icons.assignment_outlined,
              label: 'NSRP Form 1 submitted',
              value:
                  '${_formEntries.length} form entries saved to your profile',
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: 18,
                color: tone.foreground,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'The structured details were saved, but the original PDF is not available to open yet. Check the PESO API and MongoDB GridFS configuration, then upload or submit the document again.',
                  style: TextStyle(
                    color: context.pesoTextPrimary,
                    fontSize: 13.5,
                    height: 1.45,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildArtifactTile(
    BuildContext context,
    Map<String, dynamic> artifact,
  ) {
    final category = artifact['category']?.toString() ?? '';
    final title = switch (category) {
      'resume_upload' => 'Uploaded Resume',
      'resume_builder' => 'Resume Builder PDF',
      'nsrp_form' => 'NSRP Form 1 PDF',
      _ => 'Profile Document',
    };
    final sizeBytes = artifact['sizeBytes'] is num
        ? (artifact['sizeBytes'] as num).toInt()
        : 0;
    final fileName = artifact['fileName']?.toString() ?? 'Document';
    final isNsrp = category == 'nsrp_form';

    final actions = <Widget>[
      if (isNsrp && onRebuildNsrp != null)
        IconButton(
          tooltip: 'Edit full NSRP Form 1 and regenerate PDF',
          icon: Icon(Icons.description_outlined, color: context.pesoAccent),
          onPressed: onRebuildNsrp,
        ),
      if (isNsrp && onSaveNsrp != null)
        IconButton(
          tooltip: 'Edit NSRP form details',
          icon: Icon(Icons.edit_note_rounded, color: context.pesoAccent),
          onPressed: () => _editNsrp(context),
        ),
      IconButton(
        tooltip: 'Preview document',
        icon: Icon(Icons.visibility_outlined, color: context.pesoAccent),
        onPressed: () => _openArtifact(context, artifact),
      ),
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PesoCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        onTap: () => _openArtifact(context, artifact),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stacked = constraints.maxWidth < 380 && actions.length > 1;
            final info = Row(
              children: [
                PesoIconBadge(
                  icon: isNsrp
                      ? Icons.assignment_outlined
                      : Icons.picture_as_pdf_outlined,
                  tone: isNsrp ? PesoTone.info : PesoTone.brand,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: context.pesoTextPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$fileName${sizeBytes > 0 ? ' · ${_formatSize(sizeBytes)}' : ''}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.pesoTextSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!stacked) ...actions,
              ],
            );
            if (!stacked) return info;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                info,
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: actions,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildNsrpDetailsSection(BuildContext context) {
    return SectionWrapper(
      title: 'NSRP Form 1 — Saved Entries',
      subtitle: 'Personal and employment information captured from your form.',
      icon: Icons.assignment_outlined,
      actionWidget: onRebuildNsrp == null
          ? null
          : OutlinedButton.icon(
              onPressed: onRebuildNsrp,
              icon: const Icon(Icons.edit_document),
              label: const Text('Edit full Form 1 and regenerate PDF'),
            ),
      child: _EntriesPanel(
        title: '${_formEntries.length} completed fields',
        subtitle: 'Tap to show every saved answer',
        trailing: onSaveNsrp == null
            ? null
            : IconButton(
                tooltip: 'Edit NSRP form details',
                icon: Icon(Icons.edit_note_outlined, color: context.pesoAccent),
                onPressed: () => _editNsrp(context),
              ),
        children: [
          for (final entry in _formEntries)
            if ((entry['label']?.toString().trim().isNotEmpty ?? false) ||
                (entry['value']?.toString().trim().isNotEmpty ?? false))
              _EntryRow(
                label: entry['label']?.toString().trim().isNotEmpty == true
                    ? entry['label'].toString().trim()
                    : 'Form field',
                value: entry['value']?.toString().trim() ?? '',
              ),
        ],
      ),
    );
  }

  Widget _buildResumeDetailsSection(BuildContext context) {
    return SectionWrapper(
      title: 'Resume Builder — Saved Content',
      subtitle:
          'Template: ${resumeData['template']?.toString() ?? 'Uploaded resume'}',
      icon: Icons.description_outlined,
      child: _EntriesPanel(
        title: '${_resumeFields.length} saved resume fields',
        subtitle: 'Tap to show every saved resume detail',
        children: [
          for (final field in _resumeFields)
            _EntryRow(
              label:
                  '${field['section']?.toString() ?? 'Resume'} · ${field['label']?.toString() ?? 'Resume detail'}',
              value: field['value']?.toString() ?? '',
            ),
        ],
      ),
    );
  }

  Future<void> _editNsrp(BuildContext context) async {
    if (onSaveNsrp == null) return;
    await showDialog<void>(
      context: context,
      builder: (_) => NsrpEntriesEditor(
        formData: Map<String, dynamic>.from(pesoFormData),
        onSave: onSaveNsrp!,
      ),
    );
  }

  Future<void> _openArtifact(
    BuildContext context,
    Map<String, dynamic> artifact,
  ) async {
    final category = artifact['category']?.toString() ?? '';
    await showDialog<void>(
      context: context,
      builder: (_) => ProfileDocumentDialog(
        artifact: artifact,
        onReplacePdf: () => onReplacePdf == null
            ? Future<bool>.value(false)
            : onReplacePdf!(category),
        onEditNsrp: category == 'nsrp_form' && onRebuildNsrp != null
            ? onRebuildNsrp
            : null,
      ),
    );
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  InputDecoration _inputDecoration(
    BuildContext context, {
    required String hint,
    IconData? icon,
  }) {
    final radius = BorderRadius.circular(PesoTokens.radiusMD);
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: context.pesoTextMuted),
      prefixIcon: icon != null
          ? Icon(icon, color: context.pesoTextMuted, size: 20)
          : null,
      filled: true,
      fillColor: context.pesoInputSurface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: context.pesoBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: context.pesoBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: context.pesoAccent, width: 1.8),
      ),
    );
  }

  Widget _buildDesignerTextField(
    BuildContext context,
    String label,
    String hint, {
    IconData? icon,
    TextEditingController? controller,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FieldLabel(label),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          style: TextStyle(color: context.pesoTextPrimary, fontSize: 15),
          decoration: _inputDecoration(context, hint: hint, icon: icon),
        ),
      ],
    );
  }

  Widget _buildSkillChip(
    BuildContext context,
    String label, {
    bool muted = false,
  }) {
    final tone = PesoToneColors.of(
      context,
      muted ? PesoTone.neutral : PesoTone.brand,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: tone.background,
        borderRadius: BorderRadius.circular(PesoTokens.radiusFull),
        border: Border.all(color: tone.foreground.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            muted ? Icons.hourglass_empty_rounded : Icons.check_rounded,
            size: 16,
            color: tone.foreground,
          ),
          const SizedBox(width: 6),
          Flexible(
            fit: FlexFit.loose,
            child: Text(
              label,
              softWrap: true,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: tone.foreground,
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ pieces

class _InitialsAvatar extends StatelessWidget {
  const _InitialsAvatar({required this.name, required this.size});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final parts = name
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    final initials = parts.isEmpty
        ? ''
        : (parts.first[0] + (parts.length > 1 ? parts.last[0] : ''))
              .toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [PesoTokens.brandGreenDark, PesoTokens.brandGreen],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: initials.isEmpty
          ? Icon(Icons.person_rounded, color: Colors.white, size: size * 0.5)
          : Text(
              initials,
              style: TextStyle(
                color: Colors.white,
                fontSize: size * 0.36,
                fontWeight: FontWeight.w700,
              ),
            ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        color: context.pesoTextPrimary,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

/// Icon tile + small label + value, as in the profile mockup.
class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    this.value,
    this.child,
  });

  final IconData icon;
  final String label;
  final String? value;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PesoIconBadge(icon: icon, tone: PesoTone.brand, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: context.pesoTextMuted,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                if (value != null)
                  Text(
                    value!,
                    style: TextStyle(
                      color: context.pesoTextPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                    ),
                  ),
                ?child,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Collapsible list of saved label/value answers.
class _EntriesPanel extends StatelessWidget {
  const _EntriesPanel({
    required this.title,
    required this.subtitle,
    required this.children,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.pesoInputSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
        side: BorderSide(color: context.pesoBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          title: Text(
            title,
            style: TextStyle(
              color: context.pesoTextPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            subtitle,
            style: TextStyle(color: context.pesoTextMuted, fontSize: 13),
          ),
          trailing: trailing,
          children: children,
        ),
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.pesoBorder)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(color: context.pesoTextMuted, fontSize: 12.5),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              color: context.pesoTextPrimary,
              fontSize: 14.5,
              fontWeight: FontWeight.w500,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared card section for the profile screen: icon, title, optional
/// subtitle and action, then content. Follows light and dark themes.
class SectionWrapper extends StatelessWidget {
  const SectionWrapper({
    super.key,
    required this.title,
    required this.child,
    this.actionWidget,
    this.subtitle,
    this.icon = Icons.layers_outlined,
  });

  final String title;
  final Widget child;
  final Widget? actionWidget;
  final String? subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    return PesoGlassSurface(
      elevated: true,
      radius: PesoTokens.radiusXL,
      margin: EdgeInsets.only(bottom: compact ? 16 : 20),
      padding: EdgeInsets.all(compact ? 18 : 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PesoIconBadge(icon: icon, tone: PesoTone.brand, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: compact ? 17 : 20,
                        fontWeight: FontWeight.w700,
                        color: context.pesoTextPrimary,
                        letterSpacing: -0.3,
                        height: 1.25,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: context.pesoTextSecondary,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (actionWidget != null) ...[
            const SizedBox(height: 14),
            Align(alignment: Alignment.centerLeft, child: actionWidget!),
          ],
          const SizedBox(height: 18),
          Divider(color: context.pesoBorder, height: 1),
          const SizedBox(height: 18),
          child,
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../peso_services/app_toast.dart';

import 'package:url_launcher/url_launcher.dart';

import '../../peso_services/peso_api_client.dart';
import '../../peso_models/job_posting.dart';
import '../Reusable_Designs/design_tokens.dart';
import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_theme.dart';

/// Registers trusted, publicly accessible PDF links for admin review.
/// Does not present simulated ingestion or matching metrics.
class AdminPdfLinkIngestionSection extends StatefulWidget {
  const AdminPdfLinkIngestionSection({super.key});

  @override
  State<AdminPdfLinkIngestionSection> createState() =>
      _AdminPdfLinkIngestionSectionState();
}

class _AdminPdfLinkIngestionSectionState
    extends State<AdminPdfLinkIngestionSection> {
  final _titleController = TextEditingController();
  final _urlController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  List<Map<String, dynamic>> _sources = [];
  bool _loading = true;
  bool _saving = false;
  String? _message;
  String? _error;
  String? _sourceCategory;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await PesoApiClient.adminListPdfLinks();
      final records = response['sources'] is List
          ? (response['sources'] as List)
                .whereType<Map>()
                .map((row) => Map<String, dynamic>.from(row))
                .toList()
          : <Map<String, dynamic>>[];
      if (mounted) setState(() => _sources = records);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is PesoApiException
              ? error.message
              : 'Could not load linked PDFs from the PESO API.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _saving) return;
    setState(() {
      _saving = true;
      _message = null;
      _error = null;
    });
    try {
      final result = await PesoApiClient.adminAddPdfLink(
        title: _titleController.text,
        url: _urlController.text,
        category: _sourceCategory!,
      );
      if (!mounted) return;
      setState(() {
        _message = result['updated'] == true
            ? 'PDF source category updated. Review it before publishing vacancies.'
            : result['existing'] == true
            ? 'This categorized PDF is already in the review queue.'
            : 'PDF link categorized and attached for review. No vacancy was published automatically.';
        _titleController.clear();
        _urlController.clear();
        _sourceCategory = null;
      });
      await _fetch();
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is PesoApiException
              ? error.message
              : 'The link could not be checked or attached.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 620;
    return SingleChildScrollView(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 970),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Online PDF Job Sources',
                style: PesoType.pageTitle(context, compact: compact),
              ),
              const SizedBox(height: 8),
              Text(
                'Add a public recruitment PDF link to the PESO review queue. '
                'The server verifies the URL and saves it; an admin must review '
                'the document and publish job listings separately. '
                'Historical compilation PDFs (including the July 2020 Walk-in '
                'and LRA documents) are reference sources, not confirmed current '
                'vacancies. Verify dates before posting; new LRA postings '
                'expire from the applicant feed after 24 hours.',
                style: PesoType.body(context),
              ),
              const SizedBox(height: 24),
              PesoCard(
                padding: EdgeInsets.all(compact ? 16 : 28),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const PesoSectionHeader(
                        title: 'Attach an online PDF',
                        icon: Icons.picture_as_pdf_outlined,
                      ),
                      const SizedBox(height: 24),
                      TextFormField(
                        controller: _titleController,
                        maxLength: 180,
                        decoration: pesoInputDecoration(
                          context,
                          label: 'Source title',
                          hintText: 'e.g. October Recruitment Bulletin',
                          icon: Icons.title,
                        ),
                        validator: (value) => (value ?? '').trim().isEmpty
                            ? 'Give this document a title.'
                            : null,
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        key: ValueKey(
                          'pdf-source-category-${_sourceCategory ?? 'unset'}',
                        ),
                        initialValue: _sourceCategory,
                        isExpanded: true,
                        dropdownColor: context.pesoSurface,
                        decoration: pesoInputDecoration(
                          context,
                          label: 'Recruitment source type',
                          icon: Icons.category_outlined,
                        ),
                        items: PesoJobCategories.choices
                            .map(
                              (category) => DropdownMenuItem(
                                value: category,
                                child: Text(
                                  PesoJobCategories.labelWithShortName(
                                    category,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: _saving
                            ? null
                            : (value) =>
                                  setState(() => _sourceCategory = value),
                        validator: (value) => value == null
                            ? 'Select Walk-in or Local Recruitment Activity.'
                            : null,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _urlController,
                        keyboardType: TextInputType.url,
                        maxLines: compact ? 2 : 1,
                        decoration: pesoInputDecoration(
                          context,
                          label: 'Direct public HTTPS .pdf link',
                          hintText: 'https://example.gov.ph/jobs/bulletin.pdf',
                          icon: Icons.link,
                        ),
                        validator: (value) {
                          final uri = Uri.tryParse((value ?? '').trim());
                          return uri == null ||
                                  uri.scheme != 'https' ||
                                  !uri.path.toLowerCase().endsWith('.pdf')
                              ? 'Enter a direct HTTPS .pdf document URL.'
                              : null;
                        },
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Supported: public government PDF sources, plus hosts approved '
                        'in the PESO server configuration. Private cloud links, '
                        'webpage viewers, or restricted PDFs need an approved source.',
                        style: PesoType.caption(context)
                            .copyWith(fontSize: 13, height: 1.5),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        PesoNotice(message: _error!, tone: PesoTone.danger),
                      ],
                      if (_message != null) ...[
                        const SizedBox(height: 12),
                        PesoNotice(message: _message!, tone: PesoTone.success),
                      ],
                      const SizedBox(height: 24),
                      Align(
                        alignment: Alignment.centerRight,
                        child: PesoButton(
                          label: _saving
                              ? 'Checking PDF...'
                              : 'Verify and attach PDF',
                          icon: Icons.add_link,
                          loading: _saving,
                          onPressed: _saving ? null : _submit,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 32),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Attached source documents',
                      style: PesoType.sectionTitle(context),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh attached PDFs',
                    onPressed: _loading ? null : _fetch,
                    icon: Icon(Icons.refresh, color: context.pesoTextMuted),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_loading)
                const Column(
                  children: [
                    PesoSkeleton(height: 96, radius: PesoTokens.radiusLG),
                    SizedBox(height: 12),
                    PesoSkeleton(height: 96, radius: PesoTokens.radiusLG),
                  ],
                )
              else if (_sources.isEmpty)
                const PesoCard(
                  child: PesoEmptyState(
                    icon: Icons.picture_as_pdf_outlined,
                    title: 'No linked PDFs yet',
                    message: 'Add a verified source above.',
                  ),
                )
              else
                ..._sources.map(
                  (source) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: PesoCard(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const PesoIconBadge(
                            icon: Icons.description_outlined,
                            size: 40,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  source['title']?.toString() ?? 'PDF',
                                  style: PesoType.label(context).copyWith(
                                    color: context.pesoTextPrimary,
                                    fontSize: 15,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                PesoStatusBadge(
                                  label: source['category'] == null
                                      ? 'Category not set — needs review'
                                      : PesoJobCategories.labelWithShortName(
                                          source['category']?.toString(),
                                        ),
                                  tone: source['category'] == null
                                      ? PesoTone.warning
                                      : PesoTone.brand,
                                  icon: Icons.sell_outlined,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  source['url']?.toString() ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: PesoType.caption(context),
                                ),
                                const SizedBox(height: 8),
                                const PesoStatusBadge(
                                  label: 'Verified link · Awaiting review · No job imported yet',
                                  tone: PesoTone.warning,
                                  icon: Icons.hourglass_top_rounded,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Open PDF for admin review',
                            icon: Icon(
                              Icons.open_in_new_rounded,
                              color: context.pesoLink,
                            ),
                            onPressed: () async {
                              final uri = Uri.tryParse(
                                source['url']?.toString() ?? '',
                              );
                              if (uri == null || uri.scheme != 'https') return;
                              final opened = await launchUrl(
                                uri,
                                mode: LaunchMode.platformDefault,
                                webOnlyWindowName: '_blank',
                              );
                              if (!opened && context.mounted) {
                                AppToast.warning(
                                  context,
                                  'The PDF could not open in a new tab. Check your browser popup settings and try again.',
                                );
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}

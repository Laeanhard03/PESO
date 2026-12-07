import 'package:flutter/material.dart';

import '../../peso_services/peso_api_client.dart';
import 'peso_theme.dart';

/// The logo to show for a job: the saved logo URL, else a company logo
/// confirmed by an admin in the Facebook Job Importer (served by the PESO API).
/// Empty when there is none, so the card falls back to initials.
String pesoJobLogoUrl(Map<String, dynamic> job) {
  final saved = job['logoUrl']?.toString().trim() ?? '';
  if (saved.isNotEmpty) return saved;
  final path = job['companyLogoPath']?.toString().trim() ?? '';
  if (!RegExp(r'^/api/public/company-logos/[a-fA-F0-9]{24}$').hasMatch(path)) {
    return '';
  }
  return '${PesoApiClient.baseUrl}$path';
}

/// Official, locally bundled employer marks used when a saved job has no logo URL.
/// A saved employer-provided URL always takes precedence in the UI.
class PesoEmployerBranding {
  PesoEmployerBranding._();

  static const jcrccLogoAsset = 'lib/assets/peso_employer_jcrcc.png';
  static const puregoldLogoAsset = 'lib/assets/peso_employer_puregold.png';

  static String? logoAssetForCompany(String? company) {
    final normalized = (company ?? '')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim();
    if (normalized.isEmpty) return null;

    if (normalized.contains('jcrcc') ||
        normalized.contains('j c rodriguez construction corporation') ||
        normalized.contains('j c rodriguez construction') ||
        normalized.contains('rodriguez construction corporation')) {
      return jcrccLogoAsset;
    }
    if (normalized.contains('puregold')) return puregoldLogoAsset;
    return null;
  }

  static String? logoAssetForJob(Map<String, dynamic> job) {
    final company = job['company']?.toString().trim();
    final title = job['title']?.toString().trim();
    return logoAssetForCompany(company?.isNotEmpty == true ? company : title);
  }
}

/// Renders a saved employer logo first, then the locally bundled official logo
/// for known employers, then a neutral business icon. No demo brand is invented.
class PesoEmployerLogo extends StatelessWidget {
  const PesoEmployerLogo({
    super.key,
    required this.company,
    this.logoUrl,
    this.size = 28,
    this.fit = BoxFit.contain,
  });

  final String? company;
  final String? logoUrl;
  final double size;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final asset = PesoEmployerBranding.logoAssetForCompany(company);
    final url = logoUrl?.trim() ?? '';
    final name = company?.trim() ?? '';
    if (url.isNotEmpty) {
      return Image.network(
        url,
        fit: fit,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded) return child;
          if (frame == null) return _fallback(context, asset, name);
          return AnimatedOpacity(
            opacity: 1,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            child: child,
          );
        },
        errorBuilder: (context, error, stackTrace) =>
            _fallback(context, asset, name),
      );
    }
    return _fallback(context, asset, name);
  }

  Widget _fallback(BuildContext context, String? asset, String name) {
    if (asset == null) return _initialsFallback(context, name);
    return Image.asset(
      asset,
      fit: fit,
      errorBuilder: (context, error, stackTrace) =>
          _initialsFallback(context, name),
    );
  }

  Widget _initialsFallback(BuildContext context, String name) {
    final words = name
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    final initials = words.length > 1
        ? '${words.first[0]}${words[1][0]}'.toUpperCase()
        : words.isEmpty
        ? 'EM'
        : words.first
              .substring(0, words.first.length > 2 ? 2 : words.first.length)
              .toUpperCase();

    return Semantics(
      label: name.isEmpty ? 'Employer initials' : '$name initials',
      image: true,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: context.pesoSoftGreen,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          initials,
          maxLines: 1,
          style: TextStyle(
            color: context.pesoAccent,
            fontSize: size * 0.55,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.2,
          ),
        ),
      ),
    );
  }
}

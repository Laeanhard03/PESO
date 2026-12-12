import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../peso_services/app_toast.dart';
import 'design_tokens.dart';
import 'peso_theme.dart';

/// Facebook hosts a PESO Facebook source link may point to.
const Set<String> _facebookHosts = <String>{
  'facebook.com',
  'www.facebook.com',
  'm.facebook.com',
  'web.facebook.com',
  'fb.watch',
};

/// True for jobs an admin approved through the Facebook Job Importer.
bool isFacebookSourcedJob(Map<String, dynamic> job) =>
    job['sourceType']?.toString() == 'facebook';

/// The post link, only when it is an https Facebook link.
Uri? facebookSourceUri(Object? value) {
  final uri = Uri.tryParse(value?.toString().trim() ?? '');
  if (uri == null ||
      uri.scheme != 'https' ||
      !_facebookHosts.contains(uri.host.toLowerCase())) {
    return null;
  }
  return uri;
}

Future<void> openFacebookSource(BuildContext context, Object? value) async {
  final uri = facebookSourceUri(value);
  if (uri == null) return;
  var opened = false;
  try {
    opened = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
      webOnlyWindowName: '_blank',
    );
  } catch (_) {
    opened = false;
  }
  if (!opened && context.mounted) {
    AppToast.warning(
      context,
      'The Facebook post could not open. Check your browser pop-up settings and try again.',
    );
  }
}

/// "Source: PESO Montalban Facebook" with a link to the original post.
/// Renders nothing for jobs that did not come from Facebook.
class FacebookSourceBadge extends StatelessWidget {
  const FacebookSourceBadge({
    super.key,
    required this.job,
    this.compact = false,
  });

  final Map<String, dynamic> job;

  /// Icon-only pill for small job cards.
  final bool compact;

  static const String label = 'Source: PESO Montalban Facebook';

  @override
  Widget build(BuildContext context) {
    if (!isFacebookSourcedJob(job)) return const SizedBox.shrink();
    final link = facebookSourceUri(job['sourceUrl']);
    final dark = context.isPesoDark;
    final foreground = dark
        ? PesoTokens.brandGreenBright
        : PesoTokens.brandGreen;
    final background = dark ? const Color(0xFF12301F) : const Color(0xFFE8F5EC);
    final pill = Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 10,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: foreground.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.facebook_rounded,
            size: compact ? 12 : 15,
            color: foreground,
          ),
          if (!compact) ...[
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: foreground,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (link != null) ...[
              const SizedBox(width: 4),
              Icon(Icons.open_in_new_rounded, size: 13, color: foreground),
            ],
          ],
        ],
      ),
    );
    return Semantics(
      link: link != null,
      label: link != null ? '$label. Open the Facebook post.' : label,
      excludeSemantics: true,
      child: Tooltip(
        message: link != null ? 'Open the original Facebook post' : label,
        child: link == null
            ? pill
            : Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: const ValueKey<String>('facebook-source-badge'),
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => openFacebookSource(context, link.toString()),
                  child: pill,
                ),
              ),
      ),
    );
  }
}

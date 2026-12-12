import 'package:flutter/material.dart';

import '../Login_register_pages/privacy_notice.dart';
import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_theme.dart';

/// The required first setup of a job seeker, one step at a time:
/// `consent` → `resume` → `nsrp`. It cannot be dismissed or skipped; the
/// only other way out is Log out. Pops with `consent`, `build`, `upload`,
/// `nsrp` or `logout`.
class RequiredSetupDialog extends StatefulWidget {
  const RequiredSetupDialog({
    super.key,
    required this.step,
    required this.resumeDone,
    required this.nsrpDone,
  });

  final String step;
  final bool resumeDone;
  final bool nsrpDone;

  @override
  State<RequiredSetupDialog> createState() => _RequiredSetupDialogState();
}

class _RequiredSetupDialogState extends State<RequiredSetupDialog> {
  bool _agreed = false;

  Widget _stepRow(int number, String label, bool done, bool current) {
    final success = PesoToneColors.of(context, PesoTone.success);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          CircleAvatar(
            radius: 12,
            backgroundColor: done
                ? success.background
                : current
                ? context.pesoSoftGreen
                : context.pesoBorder,
            child: done
                ? Icon(Icons.check_rounded, size: 16, color: success.foreground)
                : Text(
                    '$number',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: context.pesoTextPrimary,
                    ),
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: current ? FontWeight.w700 : FontWeight.w500,
                color: context.pesoTextPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final step = widget.step;
    final consentDone = step != 'consent';
    final body = switch (step) {
      'consent' => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Bago gumawa ng resume at NSRP Form 1, basahin at sang-ayunan '
            'ang Privacy Notice.',
            style: TextStyle(height: 1.4),
          ),
          const SizedBox(height: 10),
          Container(
            height: MediaQuery.sizeOf(context).height < 700 ? 110 : 160,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              border: Border.all(color: context.pesoBorder),
              borderRadius: BorderRadius.circular(10),
            ),
            child: SingleChildScrollView(
              child: Text(
                pesoPrivacyNoticeText,
                style: PesoType.caption(context),
              ),
            ),
          ),
          CheckboxListTile(
            key: const Key('required-setup-agree'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _agreed,
            onChanged: (v) => setState(() => _agreed = v ?? false),
            title: const Text(
              'I agree to the Terms and Privacy Notice, and I consent to '
              'processing the information I submit, including sensitive '
              'information in NSRP Form 1.',
              style: TextStyle(fontSize: 13.5),
            ),
          ),
        ],
      ),
      'resume' => const Text(
        'Gumawa o mag-upload ng resume. Babasahin ito ng AI at '
        'pupunan na ang NSRP Form 1 para sa iyo. Hindi ito puwedeng laktawan.',
        style: TextStyle(height: 1.4),
      ),
      _ => const Text(
        'Tapusin ang NSRP Form 1. Napunan na ang mga nakuha sa resume mo; '
        'i-check lang at kumpletuhin ang kulang.',
        style: TextStyle(height: 1.4),
      ),
    };
    final actions = <Widget>[
      TextButton(
        key: const Key('required-setup-logout'),
        onPressed: () => Navigator.pop(context, 'logout'),
        child: const Text('Log out'),
      ),
      if (step == 'consent')
        FilledButton(
          key: const Key('required-setup-consent'),
          onPressed: _agreed ? () => Navigator.pop(context, 'consent') : null,
          child: const Text('I agree'),
        )
      else if (step == 'resume') ...[
        OutlinedButton.icon(
          key: const Key('required-setup-upload'),
          onPressed: () => Navigator.pop(context, 'upload'),
          icon: const Icon(Icons.upload_file_rounded, size: 18),
          label: const Text('Upload resume'),
        ),
        FilledButton.icon(
          key: const Key('required-setup-build'),
          onPressed: () => Navigator.pop(context, 'build'),
          icon: const Icon(Icons.edit_document, size: 18),
          label: const Text('Create resume'),
        ),
      ] else
        FilledButton.icon(
          key: const Key('required-setup-nsrp'),
          onPressed: () => Navigator.pop(context, 'nsrp'),
          icon: const Icon(Icons.assignment_outlined, size: 18),
          label: const Text('Open NSRP Form 1'),
        ),
    ];
    return PopScope(
      canPop: false,
      child: AlertDialog(
        key: const Key('required-setup-dialog'),
        title: const Text('Complete your JobKonek profile'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _stepRow(1, 'Privacy Notice', consentDone, step == 'consent'),
                _stepRow(2, 'Resume', widget.resumeDone, step == 'resume'),
                _stepRow(3, 'NSRP Form 1', widget.nsrpDone, step == 'nsrp'),
                const SizedBox(height: 12),
                body,
              ],
            ),
          ),
        ),
        actionsOverflowButtonSpacing: 8,
        actions: actions,
      ),
    );
  }
}

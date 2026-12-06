import 'dart:async';
import 'dart:convert';

import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/widgets/cached_image.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:material_ui/material_ui.dart';

/// Re-runs an interactive sign-in for a library that is already connected.
///
/// The setup page draws the same QR step inline; a connected library's own
/// page opens this dialog instead, so a session that expired can be renewed
/// without removing the library and adding it again. The adapter stays the
/// same declarative contract: this widget only knows [LoginStep]'s shapes.
class LibrarySignInDialog extends StatefulWidget {
  const LibrarySignInDialog({
    super.key,
    required this.adapter,
    required this.baseUrl,
    required this.title,
  });

  final InteractiveLoginAdapter adapter;
  final String baseUrl;
  final String title;

  /// Shows the dialog and returns the fresh config, or null when cancelled.
  static Future<SourceConfig?> show(
    BuildContext context, {
    required InteractiveLoginAdapter adapter,
    required String baseUrl,
    required String title,
  }) => showDialog<SourceConfig>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        LibrarySignInDialog(adapter: adapter, baseUrl: baseUrl, title: title),
  );

  @override
  State<LibrarySignInDialog> createState() => _LibrarySignInDialogState();
}

class _LibrarySignInDialogState extends State<LibrarySignInDialog> {
  List<LoginStep> _steps = const [];
  StreamSubscription<int>? _poll;
  String? _code;
  int? _state;
  String? _error;
  bool _busy = true;
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    final steps = widget.adapter.loginSteps(widget.baseUrl);
    setState(() {
      _steps = steps;
      _error = null;
      _busy = true;
    });
    final qr = steps.whereType<QrLoginStep>().firstOrNull;
    if (qr == null) return;
    try {
      final code = await qr.prepare();
      if (!mounted) return;
      setState(() {
        _code = code;
        _busy = false;
      });
      _poll = qr.poll().listen(
        (state) {
          if (!mounted) return;
          setState(() => _state = state);
          if (state == 803) _complete();
        },
        onError: (Object error) {
          if (!mounted) return;
          setState(() {
            _error = describeServerError(error);
            _busy = false;
          });
        },
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = describeServerError(error);
        _busy = false;
      });
    }
  }

  Future<void> _complete() async {
    if (_completed) return;
    _completed = true;
    await _poll?.cancel();
    try {
      final config = await widget.adapter.completeLogin(widget.baseUrl, _steps);
      if (!mounted) return;
      Navigator.of(context).pop(config);
    } catch (error) {
      if (!mounted) return;
      _completed = false;
      setState(() => _error = describeServerError(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final qr = _steps.whereType<QrLoginStep>().firstOrNull;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 280,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (qr != null) ...[
              Container(
                padding: const EdgeInsets.all(SolSpace.md),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFFFF),
                  borderRadius: BorderRadius.circular(SolRadius.md),
                ),
                child: SizedBox(
                  width: 200,
                  height: 200,
                  child: switch (_code) {
                    final String code when code.startsWith('data:') =>
                      Image.memory(base64Decode(code.split(',').last)),
                    final String code => CachedNetworkImage(
                      url: code,
                      size: 200,
                      fit: BoxFit.contain,
                    ),
                    _ => const Center(child: CircularProgressIndicator()),
                  },
                ),
              ),
              const SizedBox(height: SolSpace.md),
              Text(
                _state == 802 ? 'setupQrScanned'.tr() : qr.prompt,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ] else if (_busy)
              const Padding(
                padding: EdgeInsets.all(SolSpace.lg),
                child: CircularProgressIndicator(),
              ),
            if (_error != null) ...[
              const SizedBox(height: SolSpace.md),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (_error != null)
          TextButton(
            onPressed: _busy ? null : _start,
            child: Text('commonTryAgain'.tr()),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('commonCancel'.tr()),
        ),
      ],
    );
  }
}

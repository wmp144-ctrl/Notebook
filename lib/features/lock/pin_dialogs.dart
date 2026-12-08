import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_providers.dart';

/// Asks for a new PIN twice and returns it, or null when cancelled.
Future<String?> showCreatePinDialog(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (BuildContext context) => const _CreatePinDialog(),
  );
}

class _CreatePinDialog extends StatefulWidget {
  const _CreatePinDialog();

  @override
  State<_CreatePinDialog> createState() => _CreatePinDialogState();
}

class _CreatePinDialogState extends State<_CreatePinDialog> {
  final TextEditingController _first = TextEditingController();
  final TextEditingController _second = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  void _submit() {
    final String pin = _first.text.trim();
    if (pin.length < 4) {
      setState(() => _error = 'رمز باید حداقل ۴ رقم باشد.');
      return;
    }
    if (pin != _second.text.trim()) {
      setState(() => _error = 'دو رمز یکسان نیستند.');
      return;
    }
    Navigator.of(context).pop(pin);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AlertDialog(
      title: Text('ساخت رمز قفل', style: theme.textTheme.titleLarge),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            controller: _first,
            keyboardType: TextInputType.number,
            obscureText: true,
            autofocus: true,
            inputFormatters: <TextInputFormatter>[FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(labelText: 'رمز جدید'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _second,
            keyboardType: TextInputType.number,
            obscureText: true,
            inputFormatters: <TextInputFormatter>[FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(labelText: 'تکرار رمز'),
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            'رمز فقط روی همین دستگاه ذخیره می‌شود (به‌صورت هش) و قابل بازیابی نیست.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('انصراف'),
        ),
        FilledButton(onPressed: _submit, child: const Text('ذخیره رمز')),
      ],
    );
  }
}

/// Returns true when the correct PIN was entered.
Future<bool> showVerifyPinDialog(
  BuildContext context,
  WidgetRef ref, {
  String title = 'ورود با رمز',
}) async {
  final bool? result = await showDialog<bool>(
    context: context,
    builder: (BuildContext context) => _VerifyPinDialog(title: title),
  );
  return result ?? false;
}

class _VerifyPinDialog extends ConsumerStatefulWidget {
  const _VerifyPinDialog({required this.title});

  final String title;

  @override
  ConsumerState<_VerifyPinDialog> createState() => _VerifyPinDialogState();
}

class _VerifyPinDialogState extends ConsumerState<_VerifyPinDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;
  int _attempts = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final bool ok =
        ref.read(settingsControllerProvider.notifier).verifyPin(_controller.text.trim());
    if (ok) {
      Navigator.of(context).pop(true);
      return;
    }
    _attempts++;
    setState(() {
      _error = 'رمز نادرست است.';
      _controller.clear();
    });
    if (_attempts >= 5) {
      Navigator.of(context).pop(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AlertDialog(
      title: Text(widget.title, style: theme.textTheme.titleLarge),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            controller: _controller,
            keyboardType: TextInputType.number,
            obscureText: true,
            autofocus: true,
            inputFormatters: <TextInputFormatter>[FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: 'رمز',
              errorText: _error,
            ),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('انصراف'),
        ),
        FilledButton(onPressed: _submit, child: const Text('بازکردن')),
      ],
    );
  }
}

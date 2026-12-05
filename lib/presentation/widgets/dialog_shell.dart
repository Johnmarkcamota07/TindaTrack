import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/toast_helper.dart';

/// Maximum dialog width with responsive constraints.
double dialogWidth(BuildContext context) =>
    (MediaQuery.of(context).size.width - 32).clamp(280.0, 480.0);

/// A stateless layout wrapper for consistent dialog styling across the app.
/// Use this for simple dialogs that don't need form validation or submission state.
class DialogShell extends StatelessWidget {
  final String title;
  final Widget content;
  final List<Widget>? actions;
  final Widget? leading;
  final String? subtitle;

  const DialogShell({
    super.key,
    required this.title,
    required this.content,
    this.actions,
    this.leading,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // ignore: use_null_aware_elements
          if (leading != null) leading!,
          Text(title),
          if (subtitle != null) ...[
            const Gap(4),
            Text(
              subtitle!,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ],
      ),
      content: SizedBox(
        width: dialogWidth(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [content],
        ),
      ),
      actions: actions,
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
    );
  }
}

/// A stateful form & submission wrapper with validation, loading state,
/// shake animation on error, and PopScope protection during async saves.
class FormDialogShell extends StatefulWidget {
  final String title;
  final Widget Function(BuildContext context, bool isSubmitting) builder;
  final Future<void> Function() onSave;
  final String saveLabel;
  final String cancelLabel;
  final Widget? leading;
  final String? subtitle;

  /// Provides the value the dialog is popped with on a successful save.
  /// Defaults to `true`. Callbacks must never pop the dialog themselves —
  /// the shell owns the only pop after [onSave] completes.
  final Object? Function()? popResult;

  /// Set false for dialogs that stay open across repeated saves
  /// (errors still toast and shake through the shell).
  final bool closeOnSave;

  const FormDialogShell({
    super.key,
    required this.title,
    required this.builder,
    required this.onSave,
    this.saveLabel = 'Save',
    this.cancelLabel = 'Cancel',
    this.leading,
    this.subtitle,
    this.popResult,
    this.closeOnSave = true,
  });

  @override
  State<FormDialogShell> createState() => _FormDialogShellState();
}

class _FormDialogShellState extends State<FormDialogShell> {
  final _formKey = GlobalKey<FormState>();
  bool _isSubmitting = false;
  int _shakeTrigger = 0;

  Future<void> _handleSave() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      setState(() => _shakeTrigger++);
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      await widget.onSave();
      if (widget.closeOnSave && mounted) {
        Navigator.of(context).pop(widget.popResult?.call() ?? true);
      } else if (mounted) {
        setState(() => _isSubmitting = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _shakeTrigger++;
        });
        AppToast.error(e.toString().replaceFirst('Exception: ', ''));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isSubmitting,
      child: AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // ignore: use_null_aware_elements
            if (widget.leading != null) widget.leading!,
            Text(widget.title),
            if (widget.subtitle != null) ...[
              const Gap(4),
              Text(
                widget.subtitle!,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ],
        ),
        content: SizedBox(
          width: dialogWidth(context),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                widget.builder(context, _isSubmitting),
                const Gap(8),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _isSubmitting
                ? null
                : () => Navigator.of(context).pop(false),
            child: Text(widget.cancelLabel),
          ),
          FilledButton(
            onPressed: _isSubmitting ? null : _handleSave,
            child: _isSubmitting
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(widget.saveLabel),
          ),
        ],
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      ).animate(key: ValueKey(_shakeTrigger)).shakeX(
            amount: _shakeTrigger == 0 ? 0 : 6,
            hz: 5,
            duration: 300.ms,
          ),
    );
  }
}

/// Convenience static helpers for common dialog patterns.

/// Shows a confirmation dialog. Returns true if confirmed, false if cancelled or dismissed.
/// Dismissing the barrier (tap outside) returns false, never null.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  String cancelLabel = 'Cancel',
  bool isDestructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) => DialogShell(
      title: title,
      subtitle: message,
      content: const SizedBox.shrink(),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: isDestructive
              ? FilledButton.styleFrom(
                  backgroundColor: Theme.of(dialogContext).colorScheme.error,
                  foregroundColor: Theme.of(dialogContext).colorScheme.onError,
                )
              : null,
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Shows a single-field input dialog. Returns the entered value on save, null on cancel/dismiss.
Future<String?> showInputDialog(
  BuildContext context, {
  required String title,
  String? initialValue,
  String? label,
  String? hint,
  String saveLabel = 'Save',
  String cancelLabel = 'Cancel',
  FormFieldValidator<String>? validator,
  Future<void> Function(String value)? onSave,
}) async {
  final controller = TextEditingController(text: initialValue ?? '');
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => _InputDialogWidget(
      title: title,
      label: label,
      hint: hint,
      saveLabel: saveLabel,
      cancelLabel: cancelLabel,
      validator: validator,
      onSave: onSave,
      controller: controller,
    ),
  ).whenComplete(controller.dispose);
}

/// Internal widget for InputDialog using HookWidget for controller lifecycle management.
class _InputDialogWidget extends HookWidget {
  final String title;
  final String? label;
  final String? hint;
  final String saveLabel;
  final String cancelLabel;
  final FormFieldValidator<String>? validator;
  final Future<void> Function(String value)? onSave;
  final TextEditingController controller;

  const _InputDialogWidget({
    required this.title,
    this.label,
    this.hint,
    required this.saveLabel,
    required this.cancelLabel,
    this.validator,
    this.onSave,
    required this.controller,
  });

  @override
  Widget build(BuildContext context) {
    final focusNode = useFocusNode();

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (focusNode.canRequestFocus) focusNode.requestFocus();
      });
      return null;
    }, []);

    Future<void> handleSave() async {
      if (onSave != null) {
        await onSave!(controller.text);
      }
    }

    return FormDialogShell(
      title: title,
      saveLabel: saveLabel,
      cancelLabel: cancelLabel,
      popResult: () => controller.text,
      builder: (context, isSubmitting) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: controller,
            focusNode: focusNode,
            enabled: !isSubmitting,
            decoration: InputDecoration(
              labelText: label,
              hintText: hint,
            ),
            validator: validator,
            onFieldSubmitted: (_) => handleSave(),
          ),
        ],
      ),
      onSave: handleSave,
    );
  }
}

/// Shows a selection dialog from a list of options. Returns the selected option on save, null on cancel/dismiss.
Future<T?> showSelectionDialog<T>(
  BuildContext context, {
  required String title,
  required List<T> options,
  required T selected,
  required String Function(T) labelBuilder,
  String saveLabel = 'Select',
  String cancelLabel = 'Cancel',
}) async {
  return showDialog<T>(
    context: context,
    builder: (dialogContext) => _SelectionDialogWidget<T>(
      title: title,
      options: options,
      selected: selected,
      labelBuilder: labelBuilder,
      saveLabel: saveLabel,
      cancelLabel: cancelLabel,
    ),
  );
}

/// Internal widget for SelectionDialog using HookWidget for state management.
class _SelectionDialogWidget<T> extends HookWidget {
  final String title;
  final List<T> options;
  final T selected;
  final String Function(T) labelBuilder;
  final String saveLabel;
  final String cancelLabel;

  const _SelectionDialogWidget({
    required this.title,
    required this.options,
    required this.selected,
    required this.labelBuilder,
    required this.saveLabel,
    required this.cancelLabel,
  });

  @override
  Widget build(BuildContext context) {
    final selection = useState<T>(selected);

    return DialogShell(
      title: title,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final option in options)
            _RadioTile<T>(
              value: option,
              groupValue: selection.value,
              label: labelBuilder(option),
              onChanged: (value) {
                if (value != null) selection.value = value;
              },
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop<T?>(null),
          child: Text(cancelLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(selection.value),
          child: Text(saveLabel),
        ),
      ],
    );
  }
}

class _RadioTile<T> extends StatelessWidget {
  final T value;
  final T groupValue;
  final String label;
  final void Function(T?) onChanged;

  const _RadioTile({
    required this.value,
    required this.groupValue,
    required this.label,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final isSelected = value == groupValue;
    final colorScheme = Theme.of(context).colorScheme;

    return InkWell(
      onTap: () => onChanged(value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected ? colorScheme.primary : colorScheme.outline,
                  width: 2,
                ),
              ),
              child: isSelected
                  ? Center(
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colorScheme.primary,
                        ),
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
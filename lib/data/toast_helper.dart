import 'package:material_ui/material_ui.dart';
import 'package:toastification/toastification.dart';

/// Global toast notification helper using toastification package.
/// Provides static methods for success, error, warning, and info toasts
/// that render above all content including modals and bottom sheets.
class AppToast {
  /// Show a toast notification with optional description.
  static void show({
    required String title,
    String? description,
    ToastificationType type = ToastificationType.info,
    Alignment alignment = Alignment.topCenter,
    Duration duration = const Duration(seconds: 3),
  }) {
    final isTop = alignment.y <= 0;

    toastification.show(
      type: type,
      style: ToastificationStyle.fillColored,
      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      description: description != null ? Text(description) : null,
      alignment: alignment,
      autoCloseDuration: duration,
      animationDuration: const Duration(milliseconds: 300),
      borderRadius: BorderRadius.circular(12),
      showProgressBar: true,
      closeOnClick: true,
      dragToClose: true,
      animationBuilder: (context, animation, alignment, child) {
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: Offset(0, isTop ? -0.35 : 0.35),
              end: Offset.zero,
            ).animate(
              CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
            ),
            child: child,
          ),
        );
      },
    );
  }

  /// Show a success toast notification.
  static void success(String title, {String? description}) => show(
        title: title,
        description: description,
        type: ToastificationType.success,
      );

  /// Show an error toast notification.
  static void error(String title, {String? description}) => show(
        title: title,
        description: description,
        type: ToastificationType.error,
      );

  /// Show a warning toast notification.
  static void warning(String title, {String? description}) => show(
        title: title,
        description: description,
        type: ToastificationType.warning,
      );

  /// Show an info toast notification.
  static void info(String title, {String? description}) => show(
        title: title,
        description: description,
        type: ToastificationType.info,
      );
}

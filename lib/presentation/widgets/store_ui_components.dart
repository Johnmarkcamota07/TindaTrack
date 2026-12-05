import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';

/// Shared spacing and list/card primitives for the store screens.
Widget pad(Widget child) =>
    Padding(padding: const EdgeInsets.all(AppTheme.pageInset), child: child);

Widget heading(String title, {Widget? trailing}) => Row(
  crossAxisAlignment: CrossAxisAlignment.center,
  children: [
    Expanded(
      child: Text(
        title,
        style: TextStyle(
          fontFamily: AppTheme.headingFont,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          color: AppTheme.ink,
        ),
      ),
    ),
    if (trailing != null) ...[const SizedBox(width: 8), trailing],
  ],
);

/// One surface for a short collection of records, with dividers between rows.
/// Use a scrolling ListView for long collections instead.
class StoreListGroup extends StatelessWidget {
  const StoreListGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var index = 0; index < children.length; index++) {
      if (index > 0) {
        rows.add(const Divider(height: 1, indent: 16, endIndent: 16));
      }
      rows.add(children[index]);
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(mainAxisSize: MainAxisSize.min, children: rows),
    );
  }
}

class MetricCard extends StatelessWidget {
  const MetricCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.valueColor,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 148,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: AppTheme.border),
          borderRadius: BorderRadius.circular(18),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final labelHeight = constraints.maxHeight - 30;
            final labelFontSize = MediaQuery.sizeOf(context).width < 400
                ? 11.0
                : 12.0;
            return Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: labelHeight,
                  child: ClipRect(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CircleAvatar(
                          radius: 16,
                          backgroundColor: AppTheme.mintLight,
                          foregroundColor: AppTheme.deepGreen,
                          child: Icon(icon, size: 18),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Wrap(
                            spacing: 4,
                            children: [
                              for (final word in label.split(RegExp(r'\s+')))
                                Text(
                                  word,
                                  maxLines: 1,
                                  softWrap: false,
                                  style: TextStyle(
                                    color: AppTheme.muted,
                                    fontSize: labelFontSize,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 26,
                  child: _MetricAmountMarquee(
                    text: value,
                    style: TextStyle(
                      fontFamily: AppTheme.headingFont,
                      color: valueColor ?? AppTheme.ink,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _MetricAmountMarquee extends StatefulWidget {
  const _MetricAmountMarquee({required this.text, required this.style});

  final String text;
  final TextStyle style;

  @override
  State<_MetricAmountMarquee> createState() => _MetricAmountMarqueeState();
}

class _MetricAmountMarqueeState extends State<_MetricAmountMarquee> {
  final ScrollController _controller = ScrollController();
  int _generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  @override
  void didUpdateWidget(covariant _MetricAmountMarquee oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text || oldWidget.style != widget.style) {
      _schedule();
    }
  }

  void _schedule() {
    final generation = ++_generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && generation == _generation) {
        unawaited(_animate(generation));
      }
    });
  }

  Future<void> _animate(int generation) async {
    if (!_controller.hasClients) return;
    final distance = _controller.position.maxScrollExtent;
    if (distance <= 1) return;
    final duration = Duration(
      milliseconds: (distance * 32).round().clamp(1600, 7000),
    );
    while (mounted && generation == _generation && _controller.hasClients) {
      await Future<void>.delayed(const Duration(milliseconds: 650));
      if (!mounted || generation != _generation || !_controller.hasClients) {
        return;
      }
      await _controller.animateTo(
        distance,
        duration: duration,
        curve: Curves.linear,
      );
      if (!mounted || generation != _generation) return;
      await Future<void>.delayed(const Duration(milliseconds: 650));
      if (!mounted || generation != _generation || !_controller.hasClients) {
        return;
      }
      await _controller.animateTo(0, duration: duration, curve: Curves.linear);
    }
  }

  @override
  void dispose() {
    _generation++;
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: SingleChildScrollView(
      controller: _controller,
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      child: Text(
        widget.text,
        maxLines: 1,
        softWrap: false,
        style: widget.style,
      ),
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 30,
            backgroundColor: AppTheme.mintLight,
            foregroundColor: AppTheme.deepGreen,
            child: Icon(icon, size: 28),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            body,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: AppTheme.muted),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 20),
            ElevatedButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    ),
  );
}

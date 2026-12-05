import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';

/// Navigation owns its layout space so the center POS action never covers page
/// controls and stays visible on every tab.
class AppNavigationBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  const AppNavigationBar({
    super.key,
    required this.selectedIndex,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).height < 500;
    // Below 360 logical px each item's share of the bar is too narrow for any
    // label, so the whole bar goes icon-only instead of shrinking text.
    final showLabels = MediaQuery.sizeOf(context).width >= 360;
    final barHeight = compact ? 60.0 : 78.0;
    final buttonSize = compact ? 58.0 : 72.0;
    final navHeight = compact ? 70.0 : 89.0;
    return SafeArea(
      top: false,
      child: SizedBox(
        height: navHeight,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: barHeight,
              child: ClipPath(
                clipper: _PosNotchClipper(
                  notchWidth: buttonSize + 16,
                  notchDepth: compact ? 20 : 26,
                ),
                child: Container(
                  height: barHeight,
                  color: AppTheme.deepGreen,
                  child: Row(
                    children: [
                      _AppNavItem(
                        label: 'Home',
                        icon: Icons.home_outlined,
                        selectedIcon: Icons.home_rounded,
                        selected: selectedIndex == 0,
                        onTap: () => onSelect(0),
                        showLabel: showLabels,
                      ),
                      _AppNavItem(
                        label: 'Chat',
                        icon: Icons.chat_bubble_outline,
                        selectedIcon: Icons.chat_bubble,
                        selected: selectedIndex == 1,
                        onTap: () => onSelect(1),
                        showLabel: showLabels,
                      ),
                      _AppNavItem(
                        label: 'Products',
                        icon: Icons.inventory_2_outlined,
                        selectedIcon: Icons.inventory_2,
                        selected: selectedIndex == 2,
                        onTap: () => onSelect(2),
                        showLabel: showLabels,
                      ),
                      Expanded(flex: 2, child: SizedBox(height: barHeight)),
                      _AppNavItem(
                        label: 'Credits',
                        icon: Icons.account_balance_wallet_outlined,
                        selectedIcon: Icons.account_balance_wallet,
                        selected: selectedIndex == 4,
                        onTap: () => onSelect(4),
                        showLabel: showLabels,
                      ),
                      _AppNavItem(
                        label: 'Reports',
                        icon: Icons.bar_chart_outlined,
                        selectedIcon: Icons.bar_chart,
                        selected: selectedIndex == 5,
                        onTap: () => onSelect(5),
                        showLabel: showLabels,
                      ),
                      _AppNavItem(
                        label: 'Settings',
                        icon: Icons.settings_outlined,
                        selectedIcon: Icons.settings,
                        selected: selectedIndex == 6,
                        onTap: () => onSelect(6),
                        showLabel: showLabels,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: compact ? 16 : 22,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: SizedBox(
                  width: buttonSize,
                  height: buttonSize,
                  child: FloatingActionButton(
                    heroTag: 'center-pos-navigation',
                    tooltip: 'POS',
                    shape: const CircleBorder(),
                    elevation: 8,
                    backgroundColor: selectedIndex == 3
                        ? AppTheme.posSelected
                        : AppTheme.mint,
                    foregroundColor: selectedIndex == 3
                        ? Colors.white
                        : AppTheme.nearBlackGreen,
                    onPressed: () => onSelect(3),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.point_of_sale_rounded,
                          size: compact ? 20 : 24,
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'POS',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PosNotchClipper extends CustomClipper<Path> {
  const _PosNotchClipper({required this.notchWidth, required this.notchDepth});

  final double notchWidth;
  final double notchDepth;

  @override
  Path getClip(Size size) {
    final center = size.width / 2;
    final halfNotch = notchWidth / 2;
    return Path()
      ..moveTo(0, 0)
      ..lineTo(center - halfNotch, 0)
      ..cubicTo(
        center - halfNotch * .62,
        0,
        center - halfNotch * .56,
        notchDepth,
        center,
        notchDepth,
      )
      ..cubicTo(
        center + halfNotch * .56,
        notchDepth,
        center + halfNotch * .62,
        0,
        center + halfNotch,
        0,
      )
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(covariant _PosNotchClipper oldClipper) =>
      notchWidth != oldClipper.notchWidth ||
      notchDepth != oldClipper.notchDepth;
}

class _AppNavItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final bool showLabel;
  final VoidCallback onTap;

  const _AppNavItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.showLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Expanded(
    child: Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: double.infinity,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                selected ? selectedIcon : icon,
                size: 22,
                color: selected ? AppTheme.mint : AppTheme.navItemForeground,
              ),
              if (showLabel) ...[
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      color: selected
                          ? AppTheme.mint
                          : AppTheme.navItemForeground,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

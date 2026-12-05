import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';

class TindaLoadingScreen extends StatelessWidget {
  const TindaLoadingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppTheme.deepGreen, AppTheme.heroGradientEnd],
          ),
        ),
        child: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                top: 24,
                left: 24,
                right: 24,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .10),
                      borderRadius: BorderRadius.circular(40),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: .16),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.storefront_rounded,
                          size: 16,
                          color: AppTheme.mint,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'OFFLINE-FIRST STORE TOOLS',
                          style: textTheme.labelSmall?.copyWith(
                            color: Colors.white.withValues(alpha: .92),
                            fontWeight: FontWeight.w700,
                            letterSpacing: .6,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image.asset(
                        'assets/icons/tindatrack_app_icon.png',
                        width: 120,
                        height: 120,
                        fit: BoxFit.contain,
                        semanticLabel: 'TindaTrack storefront logo',
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'TindaTrack',
                        style: textTheme.headlineLarge?.copyWith(
                          fontFamily: AppTheme.headingFont,
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'POS, customer credit, and inventory\nfor your sari-sari store',
                        textAlign: TextAlign.center,
                        style: textTheme.bodyMedium?.copyWith(
                          color: Colors.white.withValues(alpha: .82),
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                bottom: 24,
                left: 24,
                right: 24,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 280),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: LinearProgressIndicator(
                            minHeight: 6,
                            backgroundColor: Colors.white.withValues(
                              alpha: .16,
                            ),
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              AppTheme.mint,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Preparing your store…',
                          textAlign: TextAlign.center,
                          style: textTheme.labelSmall?.copyWith(
                            color: AppTheme.mintLight,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

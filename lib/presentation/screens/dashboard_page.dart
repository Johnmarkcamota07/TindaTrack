import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/di/service_locator.dart';
import '../../core/theme/app_theme.dart';
import '../../data/recommendation_engine.dart' show BestSeller;
import '../../data/store_service.dart';
import '../widgets/store_ui_components.dart';
import 'store_dialogs.dart';
import 'store_helpers.dart';
import '../../data/toast_helper.dart';

class Dashboard extends StatefulWidget {
  final VoidCallback onChanged;
  final VoidCallback onNewSale;
  final VoidCallback onOpenReports;
  final VoidCallback onOpenCredits;
  final VoidCallback onOpenProducts;
  final StoreService? service;
  const Dashboard({
    super.key,
    required this.onChanged,
    required this.onNewSale,
    required this.onOpenReports,
    required this.onOpenCredits,
    required this.onOpenProducts,
    this.service,
  });

  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  StoreService get _service => widget.service ?? sl<StoreService>();
  late Future<List<Object?>> _dashboardFuture;
  late Future<List<Map<String, Object?>>> _recentSalesFuture;
  bool _isDisposed = false;

  @override
  void initState() {
    super.initState();
    _dashboardFuture = _loadDashboard().catchError((_) => <Object?>[]);
    _recentSalesFuture = _service
        .recentSalesDetailed(limit: 5)
        .catchError((_) => <Map<String, Object?>>[]);
  }

  @override
  void didUpdateWidget(covariant Dashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service != widget.service) {
      _dashboardFuture = _loadDashboard().catchError((_) => <Object?>[]);
      _recentSalesFuture = _service
          .recentSalesDetailed(limit: 5)
          .catchError((_) => <Map<String, Object?>>[]);
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }

  Future<List<Object?>> _loadDashboard() async {
    try {
      return await Future.wait<Object?>([
        _service.salesToday(),
        _service.totalCredit(),
        _service.lowStockCount(),
        _service.activeNotifications(),
        _service.isAIEnabled,
        _service.salesCountToday(),
        _service.salesLast7DaysBeforeToday(),
        _service.profitLast7Days(),
        _service.getBestSellers(days: 7, limit: 1),
      ], eagerError: false);
    } catch (_) {
      return [];
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _dashboardFuture,
    builder: (context, s) {
      if (_isDisposed) return const SizedBox.shrink();
      if (s.hasError) {
        final err = s.error?.toString() ?? '';
        if (err.contains('database has already been closed') ||
            err.contains('database is already closed') ||
            err.contains('already been closed')) {
          return const SizedBox.shrink();
        }
        return Center(child: Text('Could not load store summary: ${s.error}'));
      }
      if (!s.hasData) return const Center(child: CircularProgressIndicator());
      final v = s.data!;
      final aiEnabled = v[4] as bool;
      final txCountToday = v[5] as int;
      final lastWeekTotal = v[6] as int;
      final profit7d = v[7] as int;
      final bestSellers = v[8] as List<BestSeller>;
      final todayTotal = v[0] as int;
      final percentDelta = lastWeekTotal > 0
          ? ((todayTotal - lastWeekTotal) / lastWeekTotal * 100).round()
          : 0;
      final deltaText = lastWeekTotal == 0
          ? 'First day of tracking'
          : '${percentDelta >= 0 ? '↑' : '↓'} ${percentDelta.abs()}% vs last week';
      final bestSeller = bestSellers.isNotEmpty ? bestSellers.first : null;
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
        children: [
          heading('Today at your store'),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppTheme.deepGreen, AppTheme.heroGradientEnd],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'CASH SALES TODAY',
                  style: TextStyle(
                    color: AppTheme.mint,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  dashboardAmount(todayTotal),
                  maxLines: 2,
                  softWrap: true,
                  style: const TextStyle(
                    fontFamily: AppTheme.headingFont,
                    color: Colors.white,
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '$deltaText · $txCountToday transactions',
                  softWrap: true,
                  maxLines: 2,
                  style: const TextStyle(
                    color: AppTheme.mintLight,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 16),
                const Divider(color: Color(0x5577CDB8), height: 1),
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: widget.onOpenReports,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      alignment: Alignment.centerLeft,
                      minimumSize: const Size.fromHeight(48),
                      padding: EdgeInsets.zero,
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.bar_chart_rounded),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'View sales report',
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                fontFamily: AppTheme.headingFont,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const Spacer(),
                        const Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _DashboardKpiTile(
                  label: 'Credits',
                  value: dashboardAmount(v[1] as int),
                  icon: Icons.account_balance_wallet_rounded,
                  onTap: widget.onOpenCredits,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _DashboardKpiTile(
                  label: 'Low stock',
                  value: '${v[2]} items',
                  icon: Icons.inventory_2_rounded,
                  onTap: widget.onOpenProducts,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _DashboardKpiTile(
                  label: 'Best seller',
                  value: bestSeller?.productName ?? '—',
                  icon: Icons.emoji_events_rounded,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _DashboardKpiTile(
                  label: 'Est. profit (7d)',
                  value: dashboardAmount(profit7d),
                  icon: Icons.trending_up_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Card(
            color: AppTheme.mintLight,
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: AppTheme.mint,
                foregroundColor: AppTheme.nearBlackGreen,
                child: Icon(Icons.auto_awesome_rounded),
              ),
              title: const Text(
                'AI purchase insight',
                style: TextStyle(
                  fontFamily: AppTheme.headingFont,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                aiEnabled
                    ? 'View forecast charts, product demand, and the on-device AI analysis.'
                    : 'View store trends and forecasts. Enable on-device AI for a written explanation.',
              ),
              trailing: const Icon(Icons.arrow_forward_rounded),
              onTap: widget.onOpenReports,
            ),
          ),
          const SizedBox(height: 24),
          heading('Quick actions'),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _DashboardActionTile(
                  icon: Icons.point_of_sale_rounded,
                  label: 'New sale',
                  onTap: widget.onNewSale,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _DashboardActionTile(
                  icon: Icons.inventory_2_outlined,
                  label: 'Products',
                  onTap: widget.onOpenProducts,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _DashboardActionTile(
                  icon: Icons.person_add_alt_1,
                  label: 'Customer',
                  onTap: () => showCustomerDialog(context, widget.onChanged),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          heading(
            'Recent sales',
            trailing: TextButton(
              onPressed: widget.onOpenReports,
              child: const Text('See full report'),
            ),
          ),
          const SizedBox(height: 8),
          FutureBuilder(
            future: _recentSalesFuture,
            builder: (c, r) {
              if (_isDisposed) return const SizedBox.shrink();
              if (r.hasError || !r.hasData) {
                return const SizedBox.shrink();
              }
              if (r.data!.isEmpty) {
                return const Text('Completed sales will appear here.');
              }
              return StoreListGroup(
                children: r.data!.take(5).map((x) {
                  final isCredit = x['payment_type'] == 'credit';
                  return ListTile(
                    dense: true,
                    title: Text(
                      x['receipt_number'] as String,
                      style: const TextStyle(
                        fontFamily: AppTheme.headingFont,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.ink,
                      ),
                    ),
                    subtitle: Text(
                      '${DateFormat('h:mm a').format(DateTime.parse(x['created_at'] as String))}'
                      ' · ${x['item_count'] as int} items'
                      '${isCredit && x['customer_name'] != null ? ' · ${x['customer_name']}' : ''}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.muted,
                      ),
                    ),
                    trailing: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 112),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          isCredit
                              ? '${dashboardAmount(x['total_amount_cents'] as int)} · Utang'
                              : dashboardAmount(x['total_amount_cents'] as int),
                          style: TextStyle(
                            fontFamily: AppTheme.headingFont,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: isCredit
                                ? AppTheme.accentOrange
                                : AppTheme.ink,
                          ),
                        ),
                      ),
                    ),
                    onTap: () => showSaleReceipt(c, x['id'] as int),
                    onLongPress: () async {
                      final confirmed = await confirmRecordDeletion(
                        c,
                        title: 'Delete transaction?',
                        message:
                            'Receipt ${x['receipt_number']} and its related return records will be removed from active sales. A full snapshot will be saved to the archive and stock or credit balances will be corrected.',
                      );
                      if (!confirmed || !c.mounted) return;
                      try {
                        await sl<StoreService>().archiveAndDeleteSale(
                          x['id'] as int,
                        );
                        if (!mounted) return;
                        setState(() {
                          _recentSalesFuture = _service.recentSalesDetailed(
                            limit: 5,
                          );
                          _dashboardFuture = _loadDashboard();
                        });
                        widget.onChanged();
                        if (c.mounted) {
                          AppToast.success('Transaction moved to archive.');
                        }
                      } catch (error) {
                        if (c.mounted) {
                          AppToast.error('Could not delete transaction', description: error.toString());
                        }
                      }
                    },
                  );
                }).toList(),
              );
            },
          ),
        ],
      );
    },
  );
}

class _DashboardKpiTile extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final VoidCallback? onTap;

  const _DashboardKpiTile({
    required this.label,
    required this.value,
    required this.icon,
    this.onTap,
  });

  static const _valueStyle = TextStyle(
    fontFamily: AppTheme.headingFont,
    color: AppTheme.ink,
    fontSize: 18,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.2,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final tileHeight = width < 360 ? 152.0 : 140.0;
    final avatar = CircleAvatar(
      radius: 22,
      backgroundColor: AppTheme.mintLight,
      foregroundColor: AppTheme.deepGreen,
      child: Icon(icon, size: 22),
    );
    final valueWidget = label == 'Best seller'
        ? _BestSellerMarquee(text: value, style: _valueStyle)
        : Text(value, maxLines: 1, softWrap: false, style: _valueStyle);

    return Material(
      color: Colors.white,
      elevation: 2,
      shadowColor: const Color(0x14062F2A),
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          width: double.infinity,
          height: tileHeight,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppTheme.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  avatar,
                  const SizedBox(width: 10),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                height: 28,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: valueWidget,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BestSellerMarquee extends StatefulWidget {
  const _BestSellerMarquee({required this.text, required this.style});

  final String text;
  final TextStyle style;

  @override
  State<_BestSellerMarquee> createState() => _BestSellerMarqueeState();
}

class _BestSellerMarqueeState extends State<_BestSellerMarquee> {
  final ScrollController _scrollController = ScrollController();
  int _generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleMarquee();
  }

  @override
  void didUpdateWidget(covariant _BestSellerMarquee oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text || oldWidget.style != widget.style) {
      _scheduleMarquee();
    }
  }

  void _scheduleMarquee() {
    final generation = ++_generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && generation == _generation) {
        unawaited(_runMarquee(generation));
      }
    });
  }

  Future<void> _runMarquee(int generation) async {
    if (!_scrollController.hasClients) return;
    final maxScroll = _scrollController.position.maxScrollExtent;
    if (maxScroll <= 1) return;

    final duration = Duration(
      milliseconds: (maxScroll * 32).round().clamp(1600, 7000),
    );
    while (mounted &&
        generation == _generation &&
        _scrollController.hasClients) {
      await Future<void>.delayed(const Duration(milliseconds: 650));
      if (!mounted ||
          generation != _generation ||
          !_scrollController.hasClients) {
        return;
      }
      await _scrollController.animateTo(
        maxScroll,
        duration: duration,
        curve: Curves.linear,
      );
      if (!mounted || generation != _generation) return;
      await Future<void>.delayed(const Duration(milliseconds: 650));
      if (!mounted ||
          generation != _generation ||
          !_scrollController.hasClients) {
        return;
      }
      await _scrollController.animateTo(
        0,
        duration: duration,
        curve: Curves.linear,
      );
    }
  }

  @override
  void dispose() {
    _generation++;
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: SingleChildScrollView(
      controller: _scrollController,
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

class _DashboardActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _DashboardActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Material(
    color: AppTheme.mintLight,
    borderRadius: BorderRadius.circular(18),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
        child: Column(
          children: [
            Icon(icon, color: AppTheme.deepGreen, size: 30),
            const SizedBox(height: 8),
            Text(
              label,
              style: const TextStyle(
                fontFamily: AppTheme.headingFont,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

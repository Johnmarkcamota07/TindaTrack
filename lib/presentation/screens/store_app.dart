import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../core/di/service_locator.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money_utils.dart';
import '../../data/ai_interpreter.dart';
import 'store_helpers.dart';
import 'app_navigation.dart';
import 'settings_screen.dart';
import 'chat_page.dart';
import 'credit_page.dart';
import 'dashboard_page.dart';
import 'pos_page.dart';
import 'products_page.dart';
import 'reports_page.dart';
export '../widgets/store_ui_components.dart';
export 'recommendation_card.dart';

class StoreApp extends StatefulWidget {
  const StoreApp({super.key});
  @override
  State<StoreApp> createState() => _StoreAppState();
}

class _StoreAppState extends State<StoreApp> with WidgetsBindingObserver {
  int tab = 0;
  int revision = 0;
  final Set<int> _visitedTabs = {0};
  final Map<int, Widget> _pageCache = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    MoneyUtils.currencySymbolListenable.addListener(_currencyChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    MoneyUtils.currencySymbolListenable.removeListener(_currencyChanged);
    super.dispose();
  }

  @override
  void didHaveMemoryPressure() {
    sl<AIInterpreter>().releaseForMemoryPressure();
  }

  void _currencyChanged() {
    if (!mounted) return;
    setState(() {
      revision++;
      _updateCachedPages();
    });
  }

  void _selectTab(int index) {
    setState(() {
      tab = index;
      _visitedTabs.add(index);
      final chatPage = _pageCache[1];
      if (chatPage is ChatPage && chatPage.isActive != (index == 1)) {
        _pageCache[1] = ChatPage(isActive: index == 1);
      }
    });
  }

  void refresh() {
    setState(() {
      revision++;
      _updateCachedPages();
    });
  }

  void _updateCachedPages() {
    for (final index in _pageCache.keys.toList()) {
      _pageCache[index] = _buildPage(index);
    }
  }

  Widget _page(int index) {
    if (!_visitedTabs.contains(index)) {
      return SizedBox.shrink(key: ValueKey('unvisited-$index'));
    }
    return _pageCache.putIfAbsent(index, () => _buildPage(index));
  }

  Widget _buildPage(int index) => switch (index) {
    0 => Dashboard(
      key: ValueKey('home-$revision'),
      onChanged: refresh,
      onNewSale: () => _selectTab(3),
      onOpenReports: () => _selectTab(5),
      onOpenCredits: () => _selectTab(4),
      onOpenProducts: () => _selectTab(2),
    ),
    1 => ChatPage(isActive: tab == 1),
    2 => ProductsPage(onChanged: refresh, refreshRevision: revision),
    3 => PosPage(onChanged: refresh, refreshRevision: revision),
    4 => CreditPage(onChanged: refresh),
    5 => ReportsPage(key: ValueKey('reports-$revision')),
    6 => const SettingsPage(),
    _ => const SizedBox.shrink(),
  };

  @override
  Widget build(BuildContext context) {
    final homeHeaderSubtitle =
        '${dashboardGreeting(sl<AIInterpreter>().responseLanguage)} · '
        '${DateFormat('EEEE · MMM d').format(DateTime.now())}';
    final titles = [
      'Home',
      'TindaTrack Chat',
      'Products',
      'Point of sale',
      'Credits',
      'Reports',
      'Settings',
    ];
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: Image.asset(
                'assets/icons/tindatrack_app_icon.png',
                width: 36,
                height: 36,
                fit: BoxFit.cover,
                semanticLabel: 'TindaTrack logo',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: tab == 0
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('TindaTrack'),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            homeHeaderSubtitle,
                            maxLines: 1,
                            softWrap: false,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.mintLight,
                            ),
                          ),
                        ),
                      ],
                    )
                  : Text(
                      titles[tab],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
            ),
          ],
        ),
        actions: [
          if (tab == 0)
            IconButton(
              onPressed: refresh,
              icon: const Icon(Icons.refresh),
              tooltip: 'Refresh home',
            ),
        ],
      ),
      resizeToAvoidBottomInset: true,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: IndexedStack(
            index: tab,
            children: List<Widget>.generate(7, _page),
          ),
        ),
      ),
      bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
          ? const SizedBox.shrink()
          : AppNavigationBar(selectedIndex: tab, onSelect: _selectTab),
    );
  }
}

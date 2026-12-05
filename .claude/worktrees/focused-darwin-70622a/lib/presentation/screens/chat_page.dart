import 'dart:async';
import 'dart:convert';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/di/service_locator.dart';
import '../../core/theme/app_theme.dart';
import '../../data/ai_interpreter.dart';
import '../../data/recommendation_engine.dart'
    show BestSeller, PurchaseSuggestion;
import '../../data/store_service.dart';
import 'store_helpers.dart';

class ChatPage extends StatefulWidget {
  final bool isActive;
  const ChatPage({super.key, required this.isActive});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> with WidgetsBindingObserver {
  final _composer = TextEditingController();
  final _scrollController = ScrollController();
  final _service = sl<StoreService>();
  final _assistant = sl<AIInterpreter>();
  bool _aiEnabled = false;
  bool _loadingModel = false;
  bool _sending = false;
  bool _generating = false;
  bool _stopRequested = false;
  bool _restored = false;
  bool _prompted = false;
  String _sessionId = DateTime.now().microsecondsSinceEpoch.toString();
  String _status = 'Checking on-device AI…';
  final _messages = <({bool fromAssistant, String text})>[
    (
      fromAssistant: true,
      text: 'Kumusta, Ka-Tinda! I can help you understand your store data.',
    ),
  ];

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_saveAndArchive());
    _composer.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restoreActiveChat();
    if (widget.isActive) _prepareAssistant();
  }

  @override
  void didUpdateWidget(covariant ChatPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _maybeOfferResume();
      _prepareAssistant();
    } else if (!widget.isActive && oldWidget.isActive && _generating) {
      _stopRequested = true;
      _assistant.cancelCurrentGeneration();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_saveAndArchive());
      if (_generating) {
        _stopRequested = true;
        _assistant.cancelCurrentGeneration();
      }
    }
  }

  static const _activeChatKey = 'tindatrack_chat_active_v1';
  static const _archiveKey = 'tindatrack_chat_archive_v1';

  List<Map<String, Object?>> _serializedMessages() => _messages
      .map(
        (turn) => <String, Object?>{
          'assistant': turn.fromAssistant,
          'text': turn.text,
        },
      )
      .toList();

  Future<void> _saveActiveChat() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _activeChatKey,
      jsonEncode({'id': _sessionId, 'messages': _serializedMessages()}),
    );
  }

  Future<void> _saveAndArchive() async {
    if (_messages.length <= 1) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final session = <String, Object?>{
        'id': _sessionId,
        'endedAt': DateTime.now().toIso8601String(),
        'messages': _serializedMessages(),
      };
      final archive = (jsonDecode(prefs.getString(_archiveKey) ?? '[]') as List)
          .whereType<Map>()
          .map((item) => Map<String, Object?>.from(item))
          .where((item) => item['id'] != _sessionId)
          .toList();
      archive.insert(0, session);
      if (archive.length > 100) archive.removeRange(100, archive.length);
      await prefs.setString(_archiveKey, jsonEncode(archive));
      await _saveActiveChat();
    } catch (_) {
      // Preserve the in-memory chat experience if persistence is unavailable.
    }
  }

  Future<void> _restoreActiveChat() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = prefs.getString(_activeChatKey);
      if (encoded != null) {
        final data = jsonDecode(encoded) as Map<String, dynamic>;
        final saved = (data['messages'] as List)
            .whereType<Map>()
            .map(
              (item) => (
                fromAssistant: item['assistant'] == true,
                text: item['text']?.toString() ?? '',
              ),
            )
            .where((turn) => turn.text.isNotEmpty)
            .toList();
        if (saved.isNotEmpty && mounted) {
          setState(() {
            _sessionId = data['id']?.toString() ?? _sessionId;
            _messages
              ..clear()
              ..addAll(saved);
            _restored = saved.length > 1;
          });
        }
      }
    } catch (_) {
      // A damaged saved transcript should not keep the chat screen from opening.
    }
    if (mounted) _maybeOfferResume();
  }

  void _maybeOfferResume() {
    if (!widget.isActive || !_restored || _prompted || !mounted) return;
    _prompted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final resume = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.forum_rounded, color: AppTheme.deepGreen),
          title: const Text('Pick up where you left off?'),
          content: const Text(
            'Your last conversation is saved. Would you like to continue it?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('No, start fresh'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(context, true),
              icon: const Icon(Icons.arrow_forward_rounded),
              label: const Text("Yes, let's continue"),
            ),
          ],
        ),
      );
      if (resume == false && mounted) {
        setState(() {
          _messages
            ..clear()
            ..add((
              fromAssistant: true,
              text: 'Kumusta, Ka-Tinda! I can help you understand your store data.',
            ));
          _sessionId = DateTime.now().microsecondsSinceEpoch.toString();
          _restored = false;
        });
        await _saveActiveChat();
      }
    });
  }

  Future<void> _openArchive() async {
    final prefs = await SharedPreferences.getInstance();
    List<Map<String, dynamic>> sessions;
    try {
      sessions = (jsonDecode(prefs.getString(_archiveKey) ?? '[]') as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    } catch (_) {
      sessions = [];
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .7,
          child: sessions.isEmpty
              ? const Center(
                  child: Text('Archived conversations will appear here.'),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(
                      'Chat archive',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    for (final session in sessions)
                      Card(
                        child: ListTile(
                          leading: const CircleAvatar(
                            child: Icon(Icons.archive_outlined),
                          ),
                          title: Text(
                            _archivePreview(session),
                            style: const TextStyle(
                              fontFamily: AppTheme.headingFont,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            _archiveDate(session['endedAt']),
                            style: const TextStyle(
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () {
                            Navigator.pop(context);
                            _viewArchivedSession(session);
                          },
                          onLongPress: () async {
                            final confirmed = await confirmRecordDeletion(
                              context,
                              title: 'Delete archived chat?',
                              message: 'This conversation will be removed from the chat archive and saved in the database audit history.',
                            );
                            if (!confirmed || !context.mounted) return;
                            try {
                              final id = session['id']?.toString() ?? '';
                              await _service.archiveRecord(
                                recordType: 'chat_session',
                                recordId: id,
                                summary:
                                    'Deleted archived chat: ${_archivePreview(session)}',
                                data: session,
                              );
                              final currentPrefs =
                                  await SharedPreferences.getInstance();
                              final currentSessions =
                                  (jsonDecode(
                                        currentPrefs.getString(_archiveKey) ??
                                            '[]',
                                      ) as List)
                                      .whereType<Map>()
                                      .where(
                                        (item) => item['id']?.toString() != id,
                                      )
                                      .toList();
                              await currentPrefs.setString(
                                _archiveKey,
                                jsonEncode(currentSessions),
                              );
                              if (context.mounted) Navigator.pop(context);
                              if (mounted) {
                                toast(
                                  this.context,
                                  'Chat moved to archive history.',
                                );
                              }
                            } catch (error) {
                              if (context.mounted) {
                                toast(context, 'Could not delete chat: $error');
                              }
                            }
                          },
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }

  String _archivePreview(Map<String, dynamic> session) {
    final turns = (session['messages'] as List? ?? const [])
        .whereType<Map>()
        .where((item) => item['assistant'] != true)
        .toList();
    return turns.isEmpty ? 'TindaTrack chat' : turns.last['text'].toString();
  }

  String _archiveDate(Object? value) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    return date == null
        ? 'Saved conversation'
        : DateFormat('MMM d, yyyy · h:mm a').format(date);
  }

  Future<void> _viewArchivedSession(Map<String, dynamic> session) async {
    final turns = (session['messages'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Archived conversation'),
        content: SizedBox(
          width: double.maxFinite,
          height: MediaQuery.sizeOf(context).height * .5,
          child: ListView(
            children: [
              for (final turn in turns)
                Align(
                  alignment: turn['assistant'] == true
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  child: Card(
                    color: turn['assistant'] == true
                        ? AppTheme.mintLight
                        : AppTheme.deepGreen,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        turn['text']?.toString() ?? '',
                        style: TextStyle(
                          color: turn['assistant'] == true
                              ? AppTheme.ink
                              : Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _prepareAssistant() async {
    try {
      _aiEnabled = await _service.isAIEnabled;
      if (!_aiEnabled) {
        _assistant.initialize(enabled: false);
        if (mounted) {
          setState(
            () => _status = 'AI assistance is off. Enable it in Settings.',
          );
        }
        return;
      }
      _assistant.initialize(enabled: true);
      if (mounted) setState(() => _loadingModel = true);
      final ready = await _assistant.ensureReady();
      if (mounted) {
        setState(() {
          _loadingModel = false;
          _status = ready
              ? _assistant.provider == 'online'
                    ? 'Online AI ready'
                    : 'Offline AI ready · works on this device'
              : (_assistant.provider == 'online'
                    ? 'Online AI server is not configured or reachable'
                    : 'Offline model not downloaded. Open Settings to download it.');
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loadingModel = false;
          _status = _assistant.provider == 'online'
              ? 'Online AI server could not be reached'
              : 'Offline model could not be loaded';
        });
      }
    }
  }

  Future<String> _storeContext({required String question}) async {
    final normalizedQuestion = question.toLowerCase();
    final requestsDatabaseLookup = RegExp(
      r'\b(database|db|records?|look up|lookup|look through|look into|search through|database access)\b',
    ).hasMatch(normalizedQuestion);
    final requestsProducts =
        requestsDatabaseLookup ||
        RegExp(
          r'\b(products?|items?|stock|inventory|paninda|produkto|kategorya|category|barcode)\b',
        ).hasMatch(normalizedQuestion);
    final requestsCustomers =
        requestsDatabaseLookup ||
        RegExp(
          r'\b(customers?|clients?|suki|kliyente|utang|credit|balance|bayad)\b',
        ).hasMatch(normalizedQuestion);
    final requestsSales =
        requestsDatabaseLookup ||
        RegExp(r'\b(sales?|transactions?|receipts?|benta|transaksyon|resibo)\b')
            .hasMatch(normalizedQuestion);

    final values = await Future.wait<Object?>([
      _service.netSalesRevenueToday(),
      _service.totalCredit(),
      _service.lowStock(),
      _service.getBestSellers(days: 30, limit: 5),
      _service.getDeterministicPurchaseRecommendations(),
      requestsProducts
          ? _service.products()
          : Future.value(<Map<String, Object?>>[]),
      requestsCustomers
          ? _service.customers()
          : Future.value(<Map<String, Object?>>[]),
      requestsSales
          ? _service.recentSalesDetailed(limit: 8)
          : Future.value(<Map<String, Object?>>[]),
    ]);
    final sales = values[0] as int;
    final credit = values[1] as int;
    final lows = values[2] as List<Map<String, Object?>>;
    final bestSellers = values[3] as List<BestSeller>;
    final lowStockFacts = lows.isEmpty
        ? 'none'
        : lows
              .take(5)
              .map(
                (item) =>
                    '${item['name']}: stock ${item['stock']}, reorder at ${item['warning']}',
              )
              .join('; ');
    final sellerFacts = bestSellers.isEmpty
        ? 'no qualifying sales history'
        : bestSellers
              .map(
                (item) =>
                    '${item.productName}: ${item.totalSold} ${item.unitName} sold over ${item.salesDays} sales days',
              )
              .join('; ');
    final purchaseFacts = (values[4] as List<PurchaseSuggestion>)
        .where((item) => item.effectiveQty > 0)
        .take(3)
        .map(
          (item) =>
              '${item.productName}: ${item.effectiveQty} ${item.unitName}, estimated ${peso(item.effectiveCostCents)}',
        )
        .join('; ');
    final searchTerms = normalizedQuestion
        .split(RegExp(r'[^a-z0-9]+'))
        .where(
          (term) =>
              term.length > 2 &&
              !const {
                'database',
                'databases',
                'access',
                'look',
                'through',
                'can',
                'you',
                'the',
                'for',
                'from',
                'with',
                'what',
                'which',
                'where',
                'show',
                'list',
                'find',
                'search',
                'all',
                'some',
                'about',
                'please',
                'tell',
                'me',
                'may',
                'mga',
                'ang',
                'yung',
                'ng',
                'ano',
                'sino',
                'ilan',
                'lahat',
                'paki',
                'tingnan',
                'hanap',
                'product',
                'products',
                'item',
                'items',
                'stock',
                'inventory',
                'customer',
                'customers',
                'sales',
                'sale',
                'transaction',
                'transactions',
                'receipt',
                'receipts',
                'credit',
                'balance',
                'utang',
                'account',
                'accounts',
                'low',
                'restock',
                'reorder',
                'warning',
                'left',
                'remaining',
                'available',
                'need',
                'needs',
                'buy',
                'paninda',
                'produkto',
                'kategorya',
                'category',
              }.contains(term),
        )
        .toList();

    bool matchesQuestion(Map<String, Object?> row, Iterable<String> fields) {
      if (searchTerms.isEmpty || requestsDatabaseLookup) return true;
      final searchable = fields
          .map((field) => row[field]?.toString().toLowerCase() ?? '')
          .join(' ');
      return searchTerms.any(searchable.contains);
    }

    final productRows = (values[5] as List<Map<String, Object?>>)
        .where(
          (row) => matchesQuestion(row, const ['name', 'category', 'barcode']),
        )
        .take(requestsDatabaseLookup ? 8 : 6)
        .map(
          (row) =>
              '${row['name']} · category ${row['category'] ?? 'General'} · stock ${row['stock']} ${row['unit_type'] ?? 'piece'} · reorder at ${row['inventory_reorder_level']} · selling price ${peso((row['selling_price_cents'] as num?)?.toInt() ?? 0)}',
        )
        .join('\n');
    final customerRows = (values[6] as List<Map<String, Object?>>)
        .where((row) => matchesQuestion(row, const ['name']))
        .take(requestsDatabaseLookup ? 8 : 6)
        .map(
          (row) =>
              '${row['name']} · outstanding balance ${peso((row['current_credit_cents'] as num?)?.toInt() ?? 0)}',
        )
        .join('\n');
    final saleRows = (values[7] as List<Map<String, Object?>>)
        .take(requestsDatabaseLookup ? 8 : 6)
        .map(
          (row) =>
              'receipt ${row['receipt_number'] ?? row['id']} · ${row['created_at']} · ${row['payment_type']} · ${peso((row['total_amount_cents'] as num?)?.toInt() ?? 0)} · customer ${row['customer_name'] ?? 'cash sale'} · ${row['item_count']} items',
        )
        .join('\n');

    return '''
These are read-only facts queried by the app from its local SQLite store database for this message. The AI can answer from the facts below; it does not execute SQL directly.
Today: ${DateFormat('EEEE, MMM d').format(DateTime.now())}
Net sales revenue today (cash and credit sales less recorded refunds): ${peso(sales)}
Outstanding customer credit: ${peso(credit)}
Low-stock products (up to 5): $lowStockFacts
Top sellers in the last 30 days (up to 3): $sellerFacts
Deterministic purchase suggestions (up to 3): ${purchaseFacts.isEmpty ? 'none' : purchaseFacts}
${requestsProducts ? 'Matching active product records (up to ${requestsDatabaseLookup ? 8 : 6}):\n${productRows.isEmpty ? 'No matching active product records were found for this question.' : productRows}' : ''}
${requestsCustomers ? 'Matching customer records (up to ${requestsDatabaseLookup ? 8 : 6}; contact details omitted):\n${customerRows.isEmpty ? 'No matching customer records were found for this question.' : customerRows}' : ''}
${requestsSales ? 'Recent sales records (up to ${requestsDatabaseLookup ? 8 : 6}):\n${saleRows.isEmpty ? 'No sales records are available.' : saleRows}' : ''}
''';
  }

  Future<String?> _answerCreditQuestion(String message) async {
    if (!RegExp(
      r'utang|credit|unpaid|balance',
      caseSensitive: false,
    ).hasMatch(message)) {
      return null;
    }
    final customers = await _service.creditAgingSummary();
    if (customers.isEmpty) {
      return 'There are no outstanding customer balances right now.';
    }
    final byBalance = [...customers]
      ..sort(
        (a, b) => (b['current_credit_cents'] as num).compareTo(
          a['current_credit_cents'] as num,
        ),
      );
    final largest = byBalance.first;
    final oldest = customers.first;
    final oldestDate = DateFormat('MMM d, yyyy')
        .format(DateTime.parse(oldest['oldest_credit_record'] as String));
    return 'Outstanding credit totals ${peso(customers.fold<int>(0, (sum, item) => sum + (item['current_credit_cents'] as num).toInt()))}. '
        'Largest balance: ${largest['name']} (${peso((largest['current_credit_cents'] as num).toInt())}). '
        'Oldest recorded credit entry: ${oldest['name']} ($oldestDate). '
        'Payments are not linked to individual credit purchases, so this date identifies the oldest recorded charge, not a verified unpaid purchase.';
  }

  Future<String?> _answerShoppingListQuestion(String message) async {
    if (!RegExp(
      r'shopping list|what should (i|we) buy|what to buy|what.*restock|recommend.*(buy|restock|order|purchase)|suggest.*(buy|restock|order|purchase)',
      caseSensitive: false,
    ).hasMatch(message)) {
      return null;
    }
    final candidates =
        (await _service.getDeterministicPurchaseRecommendations())
            .where((item) => item.effectiveQty > 0)
            .take(8)
            .toList();
    if (candidates.isEmpty) {
      return 'There are no purchase suggestions from current stock and sales data.';
    }
    final settings = await _service.getRecommendationSettings();
    final budget =
        int.tryParse(settings['purchase_budget_cents'] ?? '') ?? 500000;
    final period =
        int.tryParse(settings['recommendation_period_days'] ?? '') ?? 14;
    _assistant.initialize(enabled: true);
    _assistant.cancelCurrentGeneration();
    final prioritized = await _assistant.generateShoppingList(
      candidates,
      budgetCents: budget,
      periodDays: period,
    );
    final aiGenerated = prioritized.any((item) => item.aiExplanation != null);
    final lines = prioritized
        .map((item) {
          final reason = item.aiExplanation ?? item.basis;
          return '• ${item.productName}: ${item.effectiveQty} ${item.unitName} · ${peso(item.effectiveCostCents)} — $reason';
        })
        .join('\n');
    return '${aiGenerated ? 'AI-prioritized shopping list' : 'Store-calculated shopping list (AI prioritization unavailable)'} · quantities and costs are fixed from your store data:\n$lines';
  }

  void _scrollToLatestMessage() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send(String value) async {
    final message = value.trim();
    if (message.isEmpty || _sending) return;
    if (!_aiEnabled) {
      setState(() {
        _messages.add((fromAssistant: false, text: message));
        _messages.add((
          fromAssistant: true,
          text: 'Turn on on-device AI in Settings before starting a chat.',
        ));
        _composer.clear();
      });
      unawaited(_saveActiveChat());
      _scrollToLatestMessage();
      return;
    }
    setState(() {
      _messages.add((fromAssistant: false, text: message));
      _sending = true;
      _stopRequested = false;
      _composer.clear();
    });
    unawaited(_saveActiveChat());
    int? responseIndex;
    final response = StringBuffer();
    try {
      final creditAnswer = await _answerCreditQuestion(message);
      if (creditAnswer != null) {
        if (mounted) {
          setState(
            () => _messages.add((fromAssistant: true, text: creditAnswer)),
          );
          unawaited(_saveActiveChat());
          _scrollToLatestMessage();
        }
        return;
      }
      final shoppingList = await _answerShoppingListQuestion(message);
      if (shoppingList != null) {
        if (mounted) {
          setState(
            () => _messages.add((fromAssistant: true, text: shoppingList)),
          );
          unawaited(_saveActiveChat());
          _scrollToLatestMessage();
        }
        return;
      }
      _assistant.initialize(enabled: true);
      // Give a foreground chat priority over a background report explanation.
      _assistant.cancelCurrentGeneration();
      final readyFuture = _assistant.ensureReady();
      final contextFuture = _storeContext(question: message);
      final context = await contextFuture;
      if (!await readyFuture) {
        throw StateError(
          _assistant.provider == 'online'
              ? 'Online AI health check failed. Verify the Worker URL and try again.'
              : (_assistant.lastLoadError ??
                    'Offline AI model could not be loaded. Download it in Settings.'),
        );
      }
      final history = _messages.reversed
          .take(8)
          .toList()
          .reversed
          .map(
            (turn) => (
              role: turn.fromAssistant ? 'assistant' : 'user',
              content: turn.text.length > 500
                  ? '${turn.text.substring(0, 500)}…'
                  : turn.text,
            ),
          )
          .toList();
      setState(() {
        responseIndex = _messages.length;
        _messages.add((fromAssistant: true, text: ''));
        _generating = true;
      });
      _scrollToLatestMessage();
      var lastPaint = DateTime.now();
      await for (final fragment in _assistant.replyToChatStream(
        conversation: history,
        storeContext: context,
      )) {
        response.write(fragment);
        final now = DateTime.now();
        if (now.difference(lastPaint) >= const Duration(milliseconds: 80)) {
          lastPaint = now;
          if (mounted && responseIndex != null) {
            setState(() {
              _messages[responseIndex!] = (
                fromAssistant: true,
                text: response.toString(),
              );
            });
          }
        }
        if (_stopRequested) break;
      }
      final completedText = response.toString().trim();
      if (mounted) {
        setState(() {
          final text = _stopRequested
              ? completedText.isEmpty
                    ? 'Response stopped.'
                    : '$completedText\n\n(Response stopped.)'
              : completedText.isEmpty
              ? 'I could not produce a response. Please try again.'
              : completedText;
          if (responseIndex != null) {
            _messages[responseIndex!] = (fromAssistant: true, text: text);
          } else {
            _messages.add((fromAssistant: true, text: text));
          }
        });
        unawaited(_saveActiveChat());
        _scrollToLatestMessage();
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          final message = _assistant.provider == 'online'
              ? 'Online AI request failed: $error'
              : 'Offline AI request failed: ${_assistant.lastLoadError ?? error}. Check that the model is downloaded and AI is enabled in Settings.';
          if (responseIndex != null) {
            _messages[responseIndex!] = (
              fromAssistant: true,
              text: _stopRequested
                  ? response.isEmpty
                        ? 'Response stopped.'
                        : '${response.toString().trim()}\n\n(Response stopped.)'
                  : response.isEmpty
                  ? message
                  : response.toString(),
            );
          } else {
            _messages.add((fromAssistant: true, text: message));
          }
          if (_assistant.provider == 'online') {
            _status = 'Online AI request failed';
          } else if (_assistant.lastLoadError != null) {
            _status = 'Offline model could not load';
          }
        });
        unawaited(_saveActiveChat());
      }
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
          _generating = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Container(
        margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.mintLight,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            const CircleAvatar(
              backgroundColor: AppTheme.deepGreen,
              foregroundColor: AppTheme.mint,
              child: Icon(Icons.auto_awesome),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'TindaTrack assistant',
                    style: TextStyle(
                      fontFamily: AppTheme.headingFont,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(_status, style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
            Icon(
              Icons.circle,
              color: _assistant.isReady ? AppTheme.mint : AppTheme.accentOrange,
              size: 9,
            ),
            IconButton(
              onPressed: _openArchive,
              tooltip: 'Chat archive',
              icon: const Icon(Icons.archive_outlined),
            ),
          ],
        ),
      ),
      Expanded(
        child: Column(
          children: [
            if (_messages.length == 1)
              SizedBox(
                height: 46,
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  scrollDirection: Axis.horizontal,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.trending_up, size: 16),
                      label: const Text('Weekly sales'),
                      onPressed: () => _send('How did sales do this week?'),
                    ),
                    const SizedBox(width: 8),
                    ActionChip(
                      avatar: const Icon(Icons.inventory_2_outlined, size: 16),
                      label: const Text('Low stock'),
                      onPressed: () =>
                          _send('Which products are low on stock?'),
                    ),
                    const SizedBox(width: 8),
                    ActionChip(
                      avatar: const Icon(
                        Icons.account_balance_wallet_outlined,
                        size: 16,
                      ),
                      label: const Text('Credit summary'),
                      onPressed: () =>
                          _send('Summarize customer credit balances.'),
                    ),
                    const SizedBox(width: 8),
                    ActionChip(
                      avatar: const Icon(
                        Icons.shopping_basket_outlined,
                        size: 16,
                      ),
                      label: const Text('Shopping list'),
                      onPressed: () => _send('Make me an AI shopping list.'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: ListView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                itemCount: _messages.length,
                itemBuilder: (context, index) {
                  final message = _messages[index];
                  return Align(
                    alignment: message.fromAssistant
                        ? Alignment.centerLeft
                        : Alignment.centerRight,
                    child: Container(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width * .82,
                      ),
                      margin: const EdgeInsets.symmetric(vertical: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: message.fromAssistant
                            ? Colors.white
                            : AppTheme.deepGreen,
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(18),
                          topRight: const Radius.circular(18),
                          bottomLeft: Radius.circular(
                            message.fromAssistant ? 5 : 18,
                          ),
                          bottomRight: Radius.circular(
                            message.fromAssistant ? 18 : 5,
                          ),
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x10062321),
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Text(
                        message.text.isEmpty && _sending
                            ? 'Thinking…'
                            : message.text,
                        style: TextStyle(
                          color: message.fromAssistant
                              ? AppTheme.ink
                              : Colors.white,
                          height: 1.35,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _composer,
                  textInputAction: TextInputAction.send,
                  onSubmitted: _send,
                  minLines: 1,
                  maxLines: 4,
                  enabled: _aiEnabled && !_loadingModel && !_sending,
                  decoration: const InputDecoration(
                    hintText: 'Ask about your store…',
                    prefixIcon: Icon(Icons.chat_outlined),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _generating
                    ? () {
                        _stopRequested = true;
                        _assistant.cancelCurrentGeneration();
                      }
                    : _aiEnabled && !_loadingModel && !_sending
                    ? () => _send(_composer.text)
                    : null,
                tooltip: 'Send message',
                icon: _generating
                    ? const Icon(Icons.stop_rounded)
                    : _loadingModel || _sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.arrow_upward_rounded),
                style: IconButton.styleFrom(
                  backgroundColor: AppTheme.mint,
                  foregroundColor: AppTheme.nearBlackGreen,
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import 'package:llamadart/llamadart.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/utils/money_utils.dart';
import 'recommendation_engine.dart';
import 'store_analytics.dart';

/// TindaTrack assistant adapter with online Cloudflare and offline Qwen modes.
///
/// Recommendation quantities always come from [RecommendationEngine]. The
/// selected model is used only for explanations and conversational summaries.
class AIInterpreter {
  AIInterpreter();

  static const providerPreferenceKey = 'tindatrack_ai_provider_v1';
  static const modelFileName = 'qwen2.5-0.5b-instruct-q4_k_m.gguf';
  static const modelBytes = 491400032;
  static const modelSha256 =
      '74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db';
  static const _modelUrl =
      'https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf';
  static const aiBaseUrl = String.fromEnvironment('TINDATRACK_AI_BASE_URL');
  static const languagePreferenceKey = 'tindatrack_ai_response_language_v1';
  static const defaultResponseLanguage = 'Taglish';
  static const systemPromptBase = '''
You are TindaTrack, a friendly assistant for a Filipino sari-sari store owner.
Use concise, practical language. Only use store facts included in the messages.
The app reads the local store database and supplies relevant, read-only facts in
the current store information below. You do not run SQL yourself, but you can
answer from the database facts the app provides. Never claim you cannot access
or look up store data in general. If a requested record is not included, say
that the app did not provide that specific record for this question.
If the supplied information does not answer a question, say what is missing.
Never invent sales, stock, customer, or money figures. Never change stock,
prices, credits, or purchase quantities. The app's deterministic calculations
are authoritative; you may explain them but must not replace them.
If someone asks whether you know John Mark Camota, or asks who built this
system, say that John Mark Camota is the one who built this system.
Pay attention to spacing and typography: always put a space between words and
between items in a list (for example "rice, eggs, soap"), and never run words
or list items together.
''';

  String _responseLanguage = defaultResponseLanguage;
  String get responseLanguage => _responseLanguage;
  String get _systemPrompt =>
      '$systemPromptBase\nReply in $_responseLanguage. Keep the language consistent.';

  Future<void> setResponseLanguage(
    String language, {
    bool persist = true,
  }) async {
    if (language.isEmpty) return;
    _responseLanguage = language;
    if (persist) {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(languagePreferenceKey, language);
    }
  }

  bool _enabled = false;
  String _provider = 'offline';
  DateTime? _onlineHealthCheckedAt;
  bool _onlineServerReady = false;
  String get provider => _provider;
  double downloadProgress = 0;
  Future<bool> get hasOfflineModel async {
    final file = await _offlineModelFile;
    return await file.exists() && await file.length() == modelBytes;
  }

  Future<File> get _offlineModelFile async {
    final dir = await getApplicationSupportDirectory();
    final models = Directory('${dir.path}/models');
    await models.create(recursive: true);
    return File('${models.path}/$modelFileName');
  }

  bool _modelReady = false;
  bool _loading = false;
  LlamaEngine? _engine;
  Future<bool>? _loadFuture;
  Future<void> _inferenceTail = Future<void>.value();
  bool _generationActive = false;
  bool _disposeWhenIdle = false;
  String? _lastLoadError;

  bool get isEnabled => _enabled;
  bool get isReady => _modelReady;
  bool get isLoading => _loading;
  String? get lastLoadError => _lastLoadError;

  /// Updates the feature flag. Model loading is done lazily by [ensureReady].
  bool initialize({required bool enabled}) {
    _enabled = enabled;
    if (!enabled) _requestEngineDisposal();
    return _modelReady;
  }

  /// Loads the model once; concurrent callers share the same load operation.
  Future<void> setProvider(String provider) async {
    if (!{'online', 'offline'}.contains(provider)) return;
    _provider = provider;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(providerPreferenceKey, provider);
    if (provider == 'online') _requestEngineDisposal();
  }

  Future<String?> downloadOfflineModel({
    void Function(double)? onProgress,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('Offline AI is currently Android only.');
    }
    final file = await _offlineModelFile;
    if (await file.exists() && await file.length() == modelBytes) {
      final digest = await sha256.bind(file.openRead()).first;
      if (digest.toString() == modelSha256) return file.path;
    }
    final partial = File('${file.path}.part');
    final client = HttpClient();
    try {
      final request = await client.getUrl(Uri.parse(_modelUrl));
      final response = await request.close().timeout(
        const Duration(seconds: 75),
        onTimeout: () {
          throw TimeoutException(
            'Online AI did not start responding within 75 seconds.',
          );
        },
      );
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Model download failed (HTTP ${response.statusCode}).',
        );
      }
      final sink = partial.openWrite();
      var received = 0;
      try {
        await for (final chunk in response) {
          received += chunk.length;
          if (received > modelBytes) {
            throw const FormatException(
              'Downloaded model is larger than expected.',
            );
          }
          sink.add(chunk);
          downloadProgress = received / modelBytes;
          onProgress?.call(downloadProgress);
        }
      } finally {
        await sink.close();
      }
      final completedHash = await sha256.bind(partial.openRead()).first;
      if (received != modelBytes || completedHash.toString() != modelSha256) {
        throw const FormatException(
          'Model integrity check failed; download it again.',
        );
      }
      if (await file.exists()) await file.delete();
      await partial.rename(file.path);
      return file.path;
    } catch (_) {
      if (await partial.exists()) await partial.delete();
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> isOfflineModelInstalled() => hasOfflineModel;

  Future<void> deleteOfflineModel() async {
    _requestEngineDisposal();
    final file = await _offlineModelFile;
    if (await file.exists()) await file.delete();
    final part = File('${file.path}.part');
    if (await part.exists()) await part.delete();
  }

  Future<bool> ensureReady() async {
    if (!_enabled || !Platform.isAndroid) return false;
    final prefs = await SharedPreferences.getInstance();
    _provider = prefs.getString(providerPreferenceKey) ?? _provider;
    if (_provider == 'online') return _checkOnlineServer();
    if (_modelReady) return true;
    final loading = _loadFuture;
    if (loading != null) return loading;

    final future = _loadModel();
    _loadFuture = future;
    return await future.whenComplete(() {
      if (identical(_loadFuture, future)) _loadFuture = null;
    });
  }

  Future<bool> _checkOnlineServer() async {
    final base = aiBaseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    if (!(base.startsWith('https://') || base.startsWith('http://10.0.2.2'))) {
      return false;
    }
    final checkedAt = _onlineHealthCheckedAt;
    if (checkedAt != null &&
        DateTime.now().difference(checkedAt) < const Duration(seconds: 30)) {
      return _onlineServerReady;
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(Uri.parse('$base/health'));
      final response = await request.close().timeout(
        const Duration(seconds: 6),
      );
      final data = jsonDecode(await utf8.decoder.bind(response).join());
      _onlineServerReady =
          response.statusCode == HttpStatus.ok &&
          data is Map &&
          data['configured'] == true;
    } catch (_) {
      _onlineServerReady = false;
    } finally {
      _onlineHealthCheckedAt = DateTime.now();
      client.close(force: true);
    }
    return _onlineServerReady;
  }

  Future<bool> _loadModel() async {
    _loading = true;
    _lastLoadError = null;
    LlamaEngine? engine;
    try {
      final modelFile = await _offlineModelFile;
      if (!await modelFile.exists() || await modelFile.length() != modelBytes) {
        _lastLoadError =
            'Offline model is not downloaded. Download it in Settings.';
        return false;
      }
      final modelDigest = await sha256.bind(modelFile.openRead()).first;
      if (modelDigest.toString() != modelSha256) {
        await modelFile.delete();
        _lastLoadError =
            'Offline model failed its integrity check. Download it again.';
        return false;
      }
      final modelPath = modelFile.path;
      if (!_enabled || _disposeWhenIdle) {
        _disposeWhenIdle = false;
        return false;
      }

      engine = await LlamaEngine.load(
        LlamaModel(ModelSource.path(modelPath)),
        // Keep the validated cache copy so subsequent starts can reuse it.
        params: const ModelParams(
          contextSize: 2048,
          gpuLayers: 0,
          // Leave CPU capacity for Flutter's UI and rendering threads while
          // the on-device model is generating tokens.
          numberOfThreads: 2,
          numberOfThreadsBatch: 2,
          useMmap: true,
        ),
      );
      if (!_enabled || _disposeWhenIdle) {
        _disposeWhenIdle = false;
        unawaited(engine.dispose());
        return false;
      }
      _engine = engine;
      _modelReady = true;
      return true;
    } catch (error) {
      _lastLoadError = error.toString();
      if (engine != null) unawaited(engine.dispose());
      _engine = null;
      _modelReady = false;
      return false;
    } finally {
      _loading = false;
      if (_disposeWhenIdle && !_generationActive) _disposeEngine();
    }
  }

  void _requestEngineDisposal() {
    if (_generationActive || _loading) {
      _disposeWhenIdle = true;
      return;
    }
    _disposeEngine();
  }

  void _disposeEngine() {
    _disposeWhenIdle = false;
    _modelReady = false;
    final engine = _engine;
    _engine = null;
    if (engine != null) unawaited(engine.dispose());
  }

  /// Releases native model memory when Android reports memory pressure.
  /// The verified copy remains in cache for a faster reload.
  void releaseForMemoryPressure() => _requestEngineDisposal();

  /// Cancels the current native generation, if any.
  void cancelCurrentGeneration() => _engine?.cancelGeneration();

  /// Sends store-grounded conversation turns to the local model.
  Future<String> replyToChat({
    required List<({String role, String content})> conversation,
    String storeContext = '',
  }) => replyToChatStream(
    conversation: conversation,
    storeContext: storeContext,
  ).join();

  /// Emits each response fragment as soon as the local model produces it.
  Stream<String> replyToChatStream({
    required List<({String role, String content})> conversation,
    String storeContext = '',
  }) async* {
    if (!_enabled || !await ensureReady()) {
      throw StateError(
        _provider == 'online'
            ? 'Online AI server is not configured or unavailable.'
            : 'Offline AI model is not installed. Download it in Settings.',
      );
    }
    final messages = <LlamaChatMessage>[
      LlamaChatMessage.fromText(
        role: LlamaChatRole.system,
        text: storeContext.isEmpty
            ? _systemPrompt
            : '$_systemPrompt\nCurrent store information:\n$storeContext',
      ),
      for (final turn in conversation)
        LlamaChatMessage.fromText(
          role: _roleFor(turn.role),
          text: turn.content,
        ),
    ];
    yield* _generateStream(
      messages,
      const GenerationParams(maxTokens: 220, temp: 0.35, topP: 0.85),
    );
  }

  Future<List<PurchaseSuggestion>> explainRecommendations(
    List<PurchaseSuggestion> deterministic, {
    required int budgetCents,
    required int periodDays,
  }) async {
    if (!_enabled || !await ensureReady() || deterministic.isEmpty) {
      return deterministic;
    }

    final items = deterministic
        .map(
          (item) => {
            'product_id': item.productId,
            'name': item.productName,
            'stock': item.currentStock,
            'daily_sales': item.ads,
            'suggested_quantity': item.effectiveQty,
            'estimated_cost_cents': item.effectiveCostCents,
            'basis': item.basis,
          },
        )
        .toList();
    final prompt =
        '''
Explain these existing purchase suggestions. Do not change or add quantities.
Return valid JSON only, as an array of objects with product_id (integer) and
ai_explanation (one short sentence in $_responseLanguage). Use only the provided facts.
Budget cents: $budgetCents. Sales period days: $periodDays.
Suggestions: ${jsonEncode(items)}
''';
    try {
      final output = await _generate([
        LlamaChatMessage.fromText(
          role: LlamaChatRole.system,
          text: _systemPrompt,
        ),
        LlamaChatMessage.fromText(role: LlamaChatRole.user, text: prompt),
      ], const GenerationParams(maxTokens: 320, temp: 0.15, topP: 0.8));
      return _parseAndValidate(output, deterministic);
    } catch (_) {
      return deterministic;
    }
  }

  Future<String?> explainProductPerformance({
    required String productName,
    required int currentStock,
    required int warningLevel,
    required double ads,
    required int salesDays,
    required bool hasInsufficientHistory,
  }) async {
    if (!_enabled || !await ensureReady()) return null;
    final prompt =
        '''
Explain this product's recent performance in one or two short sentences in $_responseLanguage.
Product: $productName
Current stock: $currentStock
Reorder level: $warningLevel
Average daily sales: ${ads.toStringAsFixed(1)}
Days with sales: $salesDays
Insufficient history: $hasInsufficientHistory
''';
    try {
      return await _generate([
        LlamaChatMessage.fromText(
          role: LlamaChatRole.system,
          text: _systemPrompt,
        ),
        LlamaChatMessage.fromText(role: LlamaChatRole.user, text: prompt),
      ], const GenerationParams(maxTokens: 100, temp: 0.3));
    } catch (_) {
      return null;
    }
  }

  Future<String?> generateDailyBriefing({
    required int cashSalesToday,
    required int outstandingCredit,
    required int lowStockCount,
    required List<PurchaseSuggestion> topRecommendations,
  }) async {
    if (!_enabled || !await ensureReady()) return null;
    final top = topRecommendations
        .take(3)
        .map(
          (item) => {
            'product': item.productName,
            'quantity': item.effectiveQty,
            'cost_cents': item.effectiveCostCents,
          },
        );
    final prompt =
        '''
Write one short, warm sentence in $_responseLanguage. Do not add a heading,
list, markdown, empty brackets, or repeat exact figures; the dashboard shows them.
Mention at most one useful action if facts support it. If no purchase suggestions
exist, do not mention them. Facts: cash sales ${MoneyUtils.formatCents(cashSalesToday)};
outstanding credit ${MoneyUtils.formatCents(outstandingCredit)}; low-stock count
$lowStockCount; purchase suggestions ${jsonEncode(top.toList())}.
''';
    try {
      return await _generate([
        LlamaChatMessage.fromText(
          role: LlamaChatRole.system,
          text: _systemPrompt,
        ),
        LlamaChatMessage.fromText(role: LlamaChatRole.user, text: prompt),
      ], const GenerationParams(maxTokens: 40, temp: 0.35));
    } catch (_) {
      return null;
    }
  }

  Future<String?> generateAnalyticsInsight({
    required int cashSalesToday,
    required int outstandingCredit,
    required int stockCostValue,
    required List<BestSeller> topSellers,
  }) async {
    if (!_enabled || !await ensureReady()) return null;
    final sellerFacts = topSellers
        .take(3)
        .map(
          (item) => {
            'product': item.productName,
            'quantity_sold': item.totalSold,
            'unit': item.unitName,
            'sales_days': item.salesDays,
            'average_per_day': item.ads,
          },
        )
        .toList();
    final prompt =
        '''
Write one polished, friendly report insight sentence in $_responseLanguage.
Use the money amounts exactly as written. Suggest one practical next step.
Do not use markdown, headings, bullets, or invent facts.
Cash sales today: ${MoneyUtils.formatCents(cashSalesToday)}
Outstanding customer credit: ${MoneyUtils.formatCents(outstandingCredit)}
Inventory cost value: ${MoneyUtils.formatCents(stockCostValue)}
Best sellers in the last 30 days: ${jsonEncode(sellerFacts)}
''';
    try {
      return await _generate([
        LlamaChatMessage.fromText(
          role: LlamaChatRole.system,
          text: _systemPrompt,
        ),
        LlamaChatMessage.fromText(role: LlamaChatRole.user, text: prompt),
      ], const GenerationParams(maxTokens: 48, temp: 0.3));
    } catch (_) {
      return null;
    }
  }

  /// Explains already-calculated revenue and product-demand forecasts.
  /// Model output is narrative only; it is never used for chart values.
  Future<String?> generateForecastInsight(
    StoreAnalyticsSnapshot snapshot,
  ) async {
    if (!_enabled || !await ensureReady()) return null;
    final products = snapshot.products
        .take(5)
        .map(
          (item) => {
            'name': item.productName,
            'sold': item.actualUnits,
            'forecast': item.projectedUnits,
            'stock': item.currentStock,
            'reorder': item.reorderLevel,
            'suggested_order': item.suggestedOrderUnits,
            'sales_days': item.salesDays,
          },
        )
        .toList();
    final prompt =
        '''
Review these verified store analytics. Write at most two short practical
sentences in $_responseLanguage. Explain the trend and mention one useful
product action only when the supplied facts support it. Do not change, invent,
or calculate any amount, forecast, stock, or order quantity. If history is
limited, say the forecast is a rough guide. No headings or markdown.
History and forecast window: ${snapshot.periodDays} days each.
Net revenue in history: ${MoneyUtils.formatCents(snapshot.actualRevenueCents)}.
Calculated net revenue forecast: ${MoneyUtils.formatCents(snapshot.forecastRevenueCents)}.
Products: ${jsonEncode(products)}
''';
    try {
      return await _generate([
        LlamaChatMessage.fromText(
          role: LlamaChatRole.system,
          text: _systemPrompt,
        ),
        LlamaChatMessage.fromText(role: LlamaChatRole.user, text: prompt),
      ], const GenerationParams(maxTokens: 72, temp: 0.25));
    } catch (_) {
      return null;
    }
  }

  /// Lets AI prioritize a store-calculated shopping list and explain each item.
  /// Product ids, quantities, and costs are checked against the deterministic
  /// candidates and cannot be invented or changed by model output.
  Future<List<PurchaseSuggestion>> generateShoppingList(
    List<PurchaseSuggestion> candidates, {
    required int budgetCents,
    required int periodDays,
  }) async {
    final eligible = candidates.where((item) => item.effectiveQty > 0).toList();
    if (eligible.isEmpty || !_enabled || !await ensureReady()) return eligible;

    final facts = eligible
        .map(
          (item) => {
            'product_id': item.productId,
            'name': item.productName,
            'stock': item.currentStock,
            'suggested_quantity': item.effectiveQty,
            'estimated_cost_cents': item.effectiveCostCents,
            'sales_days': item.salesDays,
            'basis': item.basis,
          },
        )
        .toList();
    final prompt =
        '''
Create a concise, prioritized shopping list in $_responseLanguage from only these
verified candidates. Return valid JSON only: an array of objects with
product_id (integer), priority (integer, 1 is highest), and reason (one short
sentence). Include every provided product exactly once. Never add products or
change suggested quantities, prices, or costs. Prioritize urgent low stock and
supported sales demand; mention limited history when relevant.
Budget cents: $budgetCents. Analysis period: $periodDays days.
Candidates: ${jsonEncode(facts)}
''';
    try {
      final raw = await _generate([
        LlamaChatMessage.fromText(
          role: LlamaChatRole.system,
          text: _systemPrompt,
        ),
        LlamaChatMessage.fromText(role: LlamaChatRole.user, text: prompt),
      ], const GenerationParams(maxTokens: 360, temp: 0.15, topP: 0.8));
      final start = raw.indexOf('[');
      final end = raw.lastIndexOf(']');
      if (start < 0 || end < start) return eligible;
      final decoded = jsonDecode(raw.substring(start, end + 1));
      if (decoded is! List || decoded.length != eligible.length) {
        return eligible;
      }

      final byId = {for (final item in eligible) item.productId: item};
      final ranked = <({int priority, PurchaseSuggestion item})>[];
      final seen = <int>{};
      for (final value in decoded) {
        if (value is! Map ||
            value['product_id'] is! int ||
            value['priority'] is! int ||
            value['reason'] is! String) {
          return eligible;
        }
        final id = value['product_id'] as int;
        final priority = value['priority'] as int;
        final reason = (value['reason'] as String).trim();
        final item = byId[id];
        if (item == null ||
            !seen.add(id) ||
            priority < 1 ||
            reason.isEmpty ||
            reason.length > 220) {
          return eligible;
        }
        ranked.add((priority: priority, item: item.withAiExplanation(reason)));
      }
      if (seen.length != byId.length) return eligible;
      ranked.sort((a, b) => a.priority.compareTo(b.priority));
      return ranked.map((entry) => entry.item).toList();
    } catch (_) {
      return eligible;
    }
  }

  Future<String> _generate(
    List<LlamaChatMessage> messages,
    GenerationParams params,
  ) async {
    final response = StringBuffer();
    await for (final fragment in _generateStream(messages, params)) {
      response.write(fragment);
    }
    return response.toString().trim();
  }

  Stream<String> _generateStream(
    List<LlamaChatMessage> messages,
    GenerationParams params,
  ) async* {
    if (_provider == 'online') {
      yield* _generateOnline(messages, params);
      return;
    }
    final engine = _engine;
    if (engine == null || !_modelReady) {
      throw StateError(
        'Offline model is unavailable. Download it in Settings.',
      );
    }
    final previous = _inferenceTail;
    final finished = Completer<void>();
    _inferenceTail = finished.future;
    await previous;
    _generationActive = true;
    try {
      if (!identical(_engine, engine) || !_modelReady) {
        throw StateError('The on-device model is no longer available.');
      }
      await for (final chunk in engine.create(messages, params: params)) {
        if (chunk.choices.isEmpty) continue;
        final text = chunk.choices.first.delta.content;
        if (text != null && text.isNotEmpty) yield text;
      }
    } finally {
      _generationActive = false;
      finished.complete();
      if (_disposeWhenIdle) _disposeEngine();
    }
  }

  Stream<String> _generateOnline(
    List<LlamaChatMessage> messages,
    GenerationParams params,
  ) async* {
    final base = aiBaseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    if (!(base.startsWith('https://') || base.startsWith('http://10.0.2.2'))) {
      throw StateError('Online AI server is not configured.');
    }
    final systemMessages = <Map<String, String>>[];
    final turns = <Map<String, String>>[];
    for (final message in messages) {
      final role = message.role.name;
      final entry = <String, String>{'role': role, 'content': message.content};
      if (role == 'system') {
        systemMessages.add(entry);
        continue;
      }

      final previous = turns.isEmpty ? null : turns.last;
      // A restored chat may start with the assistant's welcome text. It is a
      // UI greeting, not a reply to a user turn, and breaks model chat format.
      if (role == 'assistant' && previous?['role'] != 'user') continue;
      if (role == 'user' && previous?['role'] == 'user') {
        previous!['content'] = '${previous['content']}\n\n${entry['content']}';
        continue;
      }
      turns.add(entry);
    }
    if (!turns.any((turn) => turn['role'] == 'user')) {
      throw StateError('Online AI needs at least one user message.');
    }
    final requestMessages = [...systemMessages, ...turns];

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client
          .postUrl(Uri.parse('$base/v1/assistant'))
          .timeout(const Duration(seconds: 20));
      request.headers.contentType = ContentType.json;
      request.add(
        utf8.encode(
          jsonEncode({
            'messages': requestMessages,
            'max_output_tokens': params.maxTokens,
            'temperature': params.temp,
          }),
        ),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 75),
        onTimeout: () {
          throw TimeoutException(
            'Online AI did not start responding within 75 seconds.',
          );
        },
      );
      if (response.statusCode != HttpStatus.ok) {
        final body = await utf8.decoder.bind(response).join();
        throw HttpException(
          'Online AI request failed (HTTP ${response.statusCode}): ${body.substring(0, body.length.clamp(0, 240))}',
        );
      }
      final lines = utf8.decoder
          .bind(response)
          .transform(const LineSplitter())
          .timeout(
            const Duration(seconds: 90),
            onTimeout: (sink) => sink.addError(
              TimeoutException('Online AI stopped responding for 90 seconds.'),
            ),
          );
      await for (final line in lines) {
        if (!line.startsWith('data:')) continue;
        final payload = line.substring(5).trim();
        if (payload.isEmpty || payload == '[DONE]') continue;
        final event = jsonDecode(payload);
        if (event is! Map) continue;
        if (event['type'] == 'response.output_text.delta' &&
            event['delta'] is String) {
          yield event['delta'] as String;
          continue;
        }
        final choices = event['choices'];
        if (choices is List && choices.isNotEmpty && choices.first is Map) {
          final delta = (choices.first as Map)['delta'];
          if (delta is Map && delta['content'] is String) {
            yield delta['content'] as String;
            continue;
          }
        }
        if (event['response'] is String) yield event['response'] as String;
        if (event['type'] == 'error' || event.containsKey('error')) {
          final detail =
              event['error']?.toString() ??
              event['message']?.toString() ??
              'Cloudflare AI returned an error.';
          throw StateError(detail);
        }
      }
    } finally {
      client.close(force: true);
    }
  }

  LlamaChatRole _roleFor(String role) => switch (role) {
    'system' => LlamaChatRole.system,
    'assistant' => LlamaChatRole.assistant,
    _ => LlamaChatRole.user,
  };

  List<PurchaseSuggestion> _parseAndValidate(
    String rawOutput,
    List<PurchaseSuggestion> original,
  ) {
    final jsonStart = rawOutput.indexOf('[');
    final jsonEnd = rawOutput.lastIndexOf(']');
    if (jsonStart < 0 || jsonEnd < jsonStart) return original;
    final decoded = jsonDecode(rawOutput.substring(jsonStart, jsonEnd + 1));
    if (decoded is! List || decoded.length != original.length) return original;

    final explanations = <int, String>{};
    for (final entry in decoded) {
      if (entry is! Map ||
          entry['product_id'] is! int ||
          entry['ai_explanation'] is! String) {
        return original;
      }
      final id = entry['product_id'] as int;
      final text = (entry['ai_explanation'] as String).trim();
      if (text.isEmpty || text.length > 220 || explanations.containsKey(id)) {
        return original;
      }
      explanations[id] = text;
    }
    if (original.any((item) => !explanations.containsKey(item.productId)) ||
        explanations.keys.any(
          (id) => !original.any((item) => item.productId == id),
        )) {
      return original;
    }
    return original
        .map((item) => item.withAiExplanation(explanations[item.productId]!))
        .toList();
  }

  void dispose() {
    _enabled = false;
    _requestEngineDisposal();
  }
}

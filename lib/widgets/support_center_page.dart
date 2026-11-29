import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/support_api.dart';
import '../services/support_rules.dart';
import '../theme/app_theme.dart';

class RussiaSupportOrderDraft {
  const RussiaSupportOrderDraft({
    required this.merchantOrderId,
    required this.productId,
    required this.amount,
    required this.currencyCode,
    required this.status,
  });

  final String merchantOrderId;
  final String productId;
  final double amount;
  final String currencyCode;
  final String status;
}

/// Customer support entry point. The host owns navigation outside this page.
class SupportCenterPage extends StatefulWidget {
  const SupportCenterPage({
    super.key,
    required this.onBack,
    required this.accent,
    required this.locale,
    required this.onOpenNodes,
    this.onOpenOrders,
    this.initialOrder,
    this.onRefreshMembership,
    this.api,
  });

  final VoidCallback onBack;
  final Color accent;
  final String locale;
  final VoidCallback onOpenNodes;
  final VoidCallback? onOpenOrders;
  final RussiaSupportOrderDraft? initialOrder;
  final Future<void> Function()? onRefreshMembership;
  final SupportApi? api;

  @override
  SupportCenterPageState createState() => SupportCenterPageState();
}

enum _SupportView { home, tickets, create, detail }

class SupportCenterPageState extends State<SupportCenterPage> {
  late final SupportApi _api = widget.api ?? SupportApi();
  late final bool _zh = widget.locale.toLowerCase().startsWith('zh');
  late final bool _ru = widget.locale.toLowerCase().startsWith('ru');
  _SupportView _view = _SupportView.home;
  bool _initializing = true;
  bool _rulesFetchAttempted = false;
  bool _busy = false;
  String? _error;
  Timer? _retryTimer;
  int _retrySeconds = 0;

  final List<Map<String, dynamic>> _tickets = [];
  String? _ticketCursor;
  bool _loadingTicketsMore = false;
  Map<String, dynamic>? _ticket;
  final List<Map<String, dynamic>> _messages = [];
  String? _messageCursor;
  bool _loadingMessagesMore = false;
  final ScrollController _messageScroll = ScrollController();
  final GlobalKey _messageListKey = GlobalKey();
  final Map<int, GlobalKey> _messageKeys = {};
  final Map<String, int> _lastReadByTicket = {};
  final Map<String, int> _failedReadByTicket = {};
  final Set<String> _readInFlight = {};

  final TextEditingController _assistInput = TextEditingController();
  final TextEditingController _subject = TextEditingController();
  final TextEditingController _bodyText = TextEditingController();
  final TextEditingController _orderId = TextEditingController();
  final TextEditingController _reply = TextEditingController();
  String _category = 'connection';
  String? _createRequestId;
  String? _createFingerprint;
  String? _replyRequestId;
  String? _replyFingerprint;
  String? _assistReply;
  String? _assistAction;
  Map<String, dynamic>? _assistDraft;
  List<SupportRule> _supportRules = const [];
  String? _replyAssistText;
  String? _replyManualMessage;
  SupportRule? _replyMatchedRule;

  String get _title => _view == _SupportView.create
      ? _t('New ticket', '新建工单', 'Новое обращение')
      : _view == _SupportView.tickets
      ? _t('My tickets', '我的工单', 'Мои обращения')
      : _view == _SupportView.detail
      ? _t('Ticket details', '工单详情', 'Обращение')
      : _t('Help center', '帮助中心', 'Центр помощи');

  /// Handles system back while this page is showing an internal destination.
  /// Returns false at the help center root so the host can leave the page.
  bool handleBack() {
    if (_view == _SupportView.home) return false;
    final returningFromDetail = _view == _SupportView.detail;
    setState(() {
      _view = _view == _SupportView.detail
          ? _SupportView.tickets
          : _SupportView.home;
      _error = null;
    });
    if (returningFromDetail) unawaited(_loadTickets());
    return true;
  }

  String _t(String en, String zh, String ru) => _zh
      ? zh
      : _ru
      ? ru
      : en;

  @override
  void initState() {
    super.initState();
    final order = widget.initialOrder;
    if (order != null) {
      _view = _SupportView.create;
      _category = 'payment';
      _orderId.text = order.merchantOrderId;
      _subject.text = _t('Question about my order', '订单问题', 'Вопрос о заказе');
      _bodyText.text = _t(
        'Please check this order. Product: ${order.productId}; amount: ${order.amount.toStringAsFixed(2)} ${order.currencyCode}; status: ${order.status}.',
        '请帮我查询此订单。产品：${order.productId}；金额：${order.amount.toStringAsFixed(2)} ${order.currencyCode}；状态：${order.status}。',
        'Пожалуйста, проверьте заказ. Товар: ${order.productId}; сумма: ${order.amount.toStringAsFixed(2)} ${order.currencyCode}; статус: ${order.status}.',
      );
    }
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    try {
      await _api.initialize();
      if (!mounted) return;
      if (!_rulesFetchAttempted) {
        _rulesFetchAttempted = true;
        try {
          final catalog = SupportRuleCatalog.fromJson(
            await _api.getSupportRules(),
          );
          if (!mounted) return;
          setState(() {
            _supportRules = catalog.rules;
          });
          debugPrint('Support rules loaded: count=${catalog.rules.length}');
        } on Object catch (error) {
          if (!mounted) return;
          final category = error is SupportApiException
              ? 'http_${error.statusCode}'
              : error.runtimeType.toString();
          debugPrint('Support rules load failed: $category');
          if (error is SupportApiException && error.statusCode == 401) {
            setState(() => _error = _friendlyError(error));
          }
        }
      }
      setState(() => _initializing = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _error = _friendlyError(e);
      });
    }
  }

  String _friendlyError(Object error) {
    if (error is SupportApiException) {
      if (error.statusCode == 401) {
        return _t(
          'Support access has expired. This installation cannot recover the previous ticket identity. Contact support through another available channel.',
          '工单凭证已失效。此安装无法恢复原工单身份，请通过其他可用渠道联系客服。',
          'Доступ к обращениям истёк. На этом устройстве нельзя восстановить прежнюю учётную запись. Свяжитесь с поддержкой другим способом.',
        );
      }
      if (error.statusCode == 429) {
        _startRetryCountdown(error.retryAfter?.inSeconds ?? 30);
        return _t(
          'Too many requests. Please wait before trying again.',
          '请求过于频繁，请稍后重试。',
          'Слишком много запросов. Подождите и попробуйте снова.',
        );
      }
      return error.message;
    }
    return _t(
      'Could not connect. Check your connection and retry.',
      '连接失败，请检查网络后重试。',
      'Не удалось подключиться. Проверьте сеть и повторите попытку.',
    );
  }

  void _startRetryCountdown(int seconds) {
    _retryTimer?.cancel();
    _retrySeconds = seconds.clamp(1, 3600);
    _retryTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() => _retrySeconds = (_retrySeconds - 1).clamp(0, 3600));
      if (_retrySeconds == 0) {
        timer.cancel();
        if (_view == _SupportView.detail) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _markVisibleRead(),
          );
        }
      }
    });
  }

  bool get _requestsAllowed => _retrySeconds <= 0;

  Future<void> _loadTickets({bool more = false}) async {
    if (!_requestsAllowed ||
        _busy ||
        (more && (_ticketCursor == null || _loadingTicketsMore))) {
      return;
    }
    setState(() {
      if (more) {
        _loadingTicketsMore = true;
      } else {
        _busy = true;
      }
      _error = null;
    });
    try {
      final result = await _api.listTickets(
        limit: 20,
        cursor: more ? _ticketCursor : null,
      );
      if (!mounted) return;
      final items = _maps(result['items']);
      setState(() {
        if (!more) _tickets.clear();
        final knownIds = _tickets
            .map((t) => _str(t['ticketId']))
            .whereType<String>()
            .toSet();
        _tickets.addAll(
          items.where((t) => knownIds.add(_str(t['ticketId']) ?? '')),
        );
        _ticketCursor = _cursor(result['nextCursor']);
        _view = _SupportView.tickets;
      });
    } catch (e) {
      if (mounted) setState(() => _error = _friendlyError(e));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _loadingTicketsMore = false;
        });
      }
    }
  }

  Future<void> _openTicket(Map<String, dynamic> item) async {
    if (!_requestsAllowed) return;
    final id = _str(item['ticketId']);
    if (id == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _replyAssistText = null;
      _replyMatchedRule = null;
      _replyManualMessage = null;
      _reply.clear();
      _replyRequestId = null;
      _replyFingerprint = null;
    });
    try {
      final result = await _api.getTicket(id, limit: 20);
      if (!mounted) return;
      setState(() {
        _ticket = _map(result['ticket']) ?? item;
        _messages
          ..clear()
          ..addAll(_maps(result['messages']));
        _messageCursor = _cursor(result['nextCursor']);
        _messageKeys.clear();
        _view = _SupportView.detail;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _markVisibleRead());
    } catch (e) {
      if (mounted) setState(() => _error = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadOlderMessages() async {
    final id = _str(_ticket?['ticketId']);
    if (!_requestsAllowed ||
        id == null ||
        _messageCursor == null ||
        _loadingMessagesMore) {
      return;
    }
    setState(() => _loadingMessagesMore = true);
    try {
      final result = await _api.getTicket(
        id,
        limit: 20,
        cursor: _messageCursor,
      );
      if (!mounted) return;
      setState(() {
        final existingIds = _messages
            .map((m) => _str(m['messageId']))
            .whereType<String>()
            .toSet();
        final older = _maps(
          result['messages'],
        ).where((m) => existingIds.add(_str(m['messageId']) ?? '')).toList();
        _messages.insertAll(0, older);
        _messageCursor = _cursor(result['nextCursor']);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _markVisibleRead());
    } catch (e) {
      if (mounted) setState(() => _error = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _loadingMessagesMore = false);
    }
  }

  void _markVisibleRead() {
    if (!mounted || !_messageScroll.hasClients) return;
    final viewport = _messageScroll.position;
    int? latestVisible;
    for (final item in _messages) {
      final id = _intValue(item['messageId']);
      if (id == null) continue;
      final key = _messageKeys[id];
      final context = key?.currentContext;
      if (context == null) continue;
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final viewportBox = _messageListKey.currentContext?.findRenderObject();
      if (viewportBox is! RenderBox || !viewportBox.hasSize) continue;
      final top = box.localToGlobal(Offset.zero);
      final viewportTop = viewportBox.localToGlobal(Offset.zero).dy;
      final bottom = top.dy + box.size.height;
      if (bottom > viewportTop &&
          top.dy < viewportTop + viewport.viewportDimension &&
          (latestVisible == null || id > latestVisible)) {
        latestVisible = id;
      }
    }
    final ticketId = _str(_ticket?['ticketId']);
    if (!_requestsAllowed || ticketId == null || latestVisible == null) return;
    if (latestVisible <= (_lastReadByTicket[ticketId] ?? -1) ||
        latestVisible <= (_failedReadByTicket[ticketId] ?? -1)) {
      return;
    }
    final visibleId = latestVisible;
    final readKey = '$ticketId:$visibleId';
    if (!_readInFlight.add(readKey)) return;
    unawaited(
      _api
          .markRead(ticketId, lastMessageId: visibleId)
          .then<void>(
            (_) {
              if (!mounted) return;
              _lastReadByTicket.update(
                ticketId,
                (old) => old > visibleId ? old : visibleId,
                ifAbsent: () => visibleId,
              );
            },
            onError: (Object error) {
              if (error is! SupportApiException || error.statusCode != 429) {
                _failedReadByTicket[ticketId] = visibleId;
              }
              if (mounted) setState(() => _error = _friendlyError(error));
            },
          )
          .whenComplete(() => _readInFlight.remove(readKey)),
    );
  }

  Future<void> _refreshDetail() async {
    if (!_requestsAllowed) return;
    final id = _str(_ticket?['ticketId']);
    if (id == null) return;
    _failedReadByTicket.remove(id);
    try {
      final result = await _api.getTicket(id, limit: 20);
      if (!mounted) return;
      setState(() {
        _ticket = _map(result['ticket']) ?? _ticket;
        _messages
          ..clear()
          ..addAll(_maps(result['messages']));
        _messageCursor = _cursor(result['nextCursor']);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _markVisibleRead());
    } catch (e) {
      if (mounted) setState(() => _error = _friendlyError(e));
    }
  }

  String _fingerprint(Iterable<String> parts) => parts.join('\u0000');

  Future<void> _createTicket() async {
    if (!_requestsAllowed || _busy) return;
    final subject = _subject.text.trim();
    final message = _bodyText.text.trim();
    final order = _orderId.text.trim();
    if (subject.isEmpty || message.isEmpty) {
      setState(
        () => _error = _t(
          'Enter a subject and message.',
          '请填写标题和问题描述。',
          'Укажите тему и описание.',
        ),
      );
      return;
    }
    final fp = _fingerprint([_category, subject, message, order]);
    if (_createFingerprint != fp) {
      _createFingerprint = fp;
      _createRequestId = SupportApi.generateRequestId(prefix: 'ticket-');
    }
    final requestId = _createRequestId!;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final created = await _api.createTicket(
        requestId: requestId,
        category: _category,
        subject: subject,
        message: message,
        merchantOrderId: order.isEmpty ? null : order,
      );
      if (!mounted) return;
      _subject.clear();
      _bodyText.clear();
      _orderId.clear();
      _createRequestId = null;
      _createFingerprint = null;
      await _openTicket(created);
    } catch (e) {
      if (mounted) setState(() => _error = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendReply({bool confirmManual = false}) async {
    if (!_requestsAllowed || _busy) return;
    final ticketId = _str(_ticket?['ticketId']);
    final message = _reply.text.trim();
    if (ticketId == null ||
        _str(_ticket?['status']) == 'closed' ||
        message.isEmpty) {
      return;
    }
    if (!confirmManual) {
      final match = SupportRuleMatcher.match(
        rules: _supportRules,
        message: message,
        locale: widget.locale,
      );
      if (match.rule != null) {
        setState(() {
          _replyAssistText = match.rule!.reply;
          _replyMatchedRule = match.rule;
          _replyManualMessage = null;
        });
        return;
      }
      setState(() {
        _replyAssistText = match.ambiguous
            ? _t(
                'More than one answer matches. You can send this message to support on this ticket.',
                '匹配到多个答案。你可以将此消息发送到当前工单联系客服。',
                'Подходят несколько ответов. Можно отправить сообщение специалисту в этом обращении.',
              )
            : _t(
                'No local answer matched. You can send this message to support on this ticket.',
                '没有匹配到本地答案。你可以将此消息发送到当前工单联系客服。',
                'Локальный ответ не найден. Можно отправить сообщение специалисту в этом обращении.',
              );
        _replyMatchedRule = null;
        _replyManualMessage = message;
      });
      return;
    }
    if (_replyManualMessage != message) return;
    final fp = _fingerprint([ticketId, message]);
    if (_replyFingerprint != fp) {
      _replyFingerprint = fp;
      _replyRequestId = SupportApi.generateRequestId(prefix: 'reply-');
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _api.replyTicket(
        ticketId,
        requestId: _replyRequestId!,
        message: message,
      );
      if (!mounted) return;
      _reply.clear();
      _replyRequestId = null;
      _replyFingerprint = null;
      _replyAssistText = null;
      _replyMatchedRule = null;
      _replyManualMessage = null;
      await _refreshDetail();
      if (_messageScroll.hasClients) {
        await _messageScroll.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _applyReplyRuleAction() {
    final action = _replyMatchedRule?.action;
    switch (action) {
      case 'OPEN_NODE_LIST':
        widget.onOpenNodes();
        break;
      case 'OPEN_ORDERS':
        if (widget.onOpenOrders == null) {
          _showUnavailable();
        } else {
          widget.onOpenOrders!();
        }
        break;
      case 'REFRESH_MEMBERSHIP':
        if (widget.onRefreshMembership == null) {
          _showUnavailable();
        } else {
          unawaited(widget.onRefreshMembership!());
        }
        break;
      case 'CREATE_TICKET':
        setState(() {
          _replyAssistText = _t(
            'A support agent can continue in this existing ticket. Confirm to send your message here.',
            '人工客服可以在当前工单继续处理。确认后会在此工单发送你的消息。',
            'Специалист продолжит работу в этом обращении. Подтвердите отправку сообщения сюда.',
          );
          _replyManualMessage = _reply.text.trim();
        });
        break;
      default:
        _showUnavailable();
    }
  }

  Future<void> _ticketAction(String action) async {
    if (!_requestsAllowed || _busy) return;
    final id = _str(_ticket?['ticketId']);
    if (id == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _api.ticketAction(id, action: action);
      await _refreshDetail();
    } catch (e) {
      if (mounted) setState(() => _error = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _askAssist() async {
    if (!_requestsAllowed || _busy) return;
    final message = _assistInput.text.trim();
    if (message.isEmpty || message.length > 400) return;
    setState(() {
      _busy = true;
      _error = null;
      _assistReply = null;
    });
    final match = SupportRuleMatcher.match(
      rules: _supportRules,
      message: message,
      locale: widget.locale,
    );
    final rule = match.rule;
    final action = rule?.action;
    final knownAction =
        action != null && SupportRuleMatcher.knownActions.contains(action);
    setState(() {
      _assistReply =
          rule?.reply ??
          _t(
            'I could not find a matching answer. You can contact support below.',
            '暂未找到匹配答案，你可以在下方联系人工客服。',
            'Не удалось найти ответ. Ниже можно связаться со специалистом.',
          );
      _assistAction = knownAction && action != 'NONE' ? action : null;
      _assistDraft = action == 'CREATE_TICKET'
          ? {
              'category': rule!.category,
              'subject': _t('Support request', '客服问题', 'Обращение в поддержку'),
              'message': message,
            }
          : null;
      _busy = false;
    });
  }

  void _applyAssistAction() {
    switch (_assistAction) {
      case 'OPEN_NODE_LIST':
        widget.onOpenNodes();
        break;
      case 'OPEN_ORDERS':
        if (widget.onOpenOrders == null) {
          _showUnavailable();
        } else {
          widget.onOpenOrders!();
        }
        break;
      case 'REFRESH_MEMBERSHIP':
        if (widget.onRefreshMembership == null) {
          _showUnavailable();
        } else {
          unawaited(widget.onRefreshMembership!());
        }
        break;
      case 'CREATE_TICKET':
        final draft = _assistDraft ?? const <String, dynamic>{};
        _category = _categoryValues.contains(draft['category'])
            ? draft['category'] as String
            : 'other';
        _subject.text = _str(draft['subject']) ?? '';
        _bodyText.text = _str(draft['message']) ?? _assistInput.text.trim();
        _view = _SupportView.create;
        setState(() {
          _error = null;
          _createRequestId = null;
          _createFingerprint = null;
        });
        break;
      default:
        _showUnavailable(
          message: _t(
            'Choose an action below or create a ticket.',
            '请选择下方操作，或提交人工工单。',
            'Выберите действие ниже или создайте обращение.',
          ),
        );
    }
  }

  void _showUnavailable({String? message}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message ??
              _t(
                'This option is not available here.',
                '此功能当前不可用。',
                'Эта функция сейчас недоступна.',
              ),
        ),
      ),
    );
  }

  static const _categoryValues = {
    'connection',
    'payment',
    'membership',
    'other',
  };
  static const _categories = ['connection', 'payment', 'membership', 'other'];

  @override
  void dispose() {
    _retryTimer?.cancel();
    _messageScroll.dispose();
    _assistInput.dispose();
    _subject.dispose();
    _bodyText.dispose();
    _orderId.dispose();
    _reply.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: colors.surface,
        systemNavigationBarIconBrightness: isDark
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Scaffold(
        backgroundColor: colors.page,
        resizeToAvoidBottomInset: true,
        appBar: AppBar(
          backgroundColor: widget.accent,
          foregroundColor: Colors.white,
          elevation: 0,
          actions: [
            if (_view == _SupportView.tickets || _view == _SupportView.detail)
              IconButton(
                tooltip: _t('Refresh', '刷新', 'Обновить'),
                onPressed: _busy || !_requestsAllowed
                    ? null
                    : () {
                        if (_view == _SupportView.tickets) {
                          unawaited(_loadTickets());
                        } else {
                          unawaited(_refreshDetail());
                        }
                      },
                icon: const Icon(Icons.refresh),
              ),
          ],
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () {
              if (!handleBack()) widget.onBack();
            },
          ),
          title: Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              if (_error != null) _errorPanel(),
              Expanded(
                child: _initializing
                    ? const Center(child: CircularProgressIndicator())
                    : _body(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _errorPanel() => Material(
    color: AppColors.of(context).surfaceVariant,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, color: AppColors.of(context).error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _error!,
              style: TextStyle(color: AppColors.of(context).error),
            ),
          ),
          if (_retrySeconds > 0)
            Text(
              '$_retrySeconds s',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          if (_retrySeconds <= 0)
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: _retryCurrent,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
    ),
  );

  void _retryCurrent() {
    if (_retrySeconds > 0 || _busy) return;
    switch (_view) {
      case _SupportView.tickets:
        unawaited(_loadTickets());
        break;
      case _SupportView.create:
        unawaited(_createTicket());
        break;
      case _SupportView.detail:
        if (_reply.text.trim().isNotEmpty) {
          unawaited(_sendReply());
        } else {
          unawaited(_refreshDetail());
        }
        break;
      case _SupportView.home:
        if (_assistInput.text.trim().isNotEmpty) {
          unawaited(_askAssist());
        } else {
          unawaited(_initialize());
        }
        break;
    }
  }

  Widget _body() => switch (_view) {
    _SupportView.home => _home(),
    _SupportView.tickets => _ticketsPage(),
    _SupportView.create => _createPage(),
    _SupportView.detail => _detailPage(),
  };

  Widget _home() => ListView(
    padding: const EdgeInsets.all(18),
    children: [
      Text(
        _t('Smart help', '智能帮助', 'Умная помощь'),
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      Text(
        _t(
          'Describe your question. You can always send it to a person as a ticket.',
          '描述你的问题。你也可以随时提交工单联系人工客服。',
          'Опишите вопрос. Вы также можете обратиться к специалисту через обращение.',
        ),
        style: TextStyle(height: 1.4, color: AppColors.of(context).ink),
      ),
      const SizedBox(height: 14),
      TextField(
        controller: _assistInput,
        minLines: 2,
        maxLines: 5,
        maxLength: 400,
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          hintText: _t(
            'How can we help?',
            '请告诉我们遇到的问题',
            'Чем мы можем помочь?',
          ),
        ),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: FilledButton(
          onPressed: _busy || _retrySeconds > 0 ? null : _askAssist,
          style: FilledButton.styleFrom(backgroundColor: widget.accent),
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(_t('Ask', '查询', 'Спросить')),
        ),
      ),
      if (_assistReply != null) ...[
        const SizedBox(height: 8),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_assistReply!),
              if (_assistAction != null && _assistAction != 'NONE') ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _applyAssistAction,
                  child: Text(_actionLabel(_assistAction!)),
                ),
              ],
            ],
          ),
        ),
      ],
      const SizedBox(height: 18),
      _actionTile(
        Icons.support_agent,
        _t('Contact support', '联系人工客服', 'Связаться с поддержкой'),
        _t('Create a support ticket', '提交问题并查看回复', 'Создать обращение'),
        () {
          _assistDraft = null;
          setState(() {
            _view = _SupportView.create;
            _error = null;
          });
        },
      ),
      _actionTile(
        Icons.receipt_long_outlined,
        _t('My tickets', '我的工单', 'Мои обращения'),
        _t(
          'View ticket history and replies',
          '查看历史工单和客服回复',
          'История обращений и ответы',
        ),
        () => unawaited(_loadTickets()),
      ),
    ],
  );

  String _actionLabel(String action) => switch (action) {
    'OPEN_NODE_LIST' => _t(
      'Open server list',
      '打开节点列表',
      'Открыть список серверов',
    ),
    'OPEN_ORDERS' => _t('Open orders', '查看订单', 'Открыть заказы'),
    'REFRESH_MEMBERSHIP' => _t(
      'Refresh membership',
      '刷新会员状态',
      'Обновить подписку',
    ),
    'CREATE_TICKET' => _t('Continue to ticket', '转人工工单', 'Перейти к обращению'),
    _ => _t('Contact support', '联系人工客服', 'Связаться с поддержкой'),
  };

  Widget _ticketsPage() {
    if (_tickets.isEmpty && _busy) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_tickets.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_t('No tickets yet', '还没有工单', 'Обращений пока нет')),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => setState(() => _view = _SupportView.create),
              child: Text(_t('Create ticket', '新建工单', 'Создать обращение')),
            ),
          ],
        ),
      );
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.extentAfter < 240 && _ticketCursor != null) {
          unawaited(_loadTickets(more: true));
        }
        return false;
      },
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _tickets.length + (_ticketCursor != null ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          if (index == _tickets.length) {
            return Center(
              child: _loadingTicketsMore
                  ? const CircularProgressIndicator()
                  : TextButton(
                      onPressed: () => _loadTickets(more: true),
                      child: Text(_t('Load more', '加载更多', 'Загрузить ещё')),
                    ),
            );
          }
          final item = _tickets[index];
          return _card(
            child: Material(
              color: AppColors.of(context).surface,
              borderRadius: BorderRadius.circular(10),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  _str(item['subject']) ??
                      _t('Support ticket', '支持工单', 'Обращение'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${_str(item['ticketNo']) ?? ''}  •  ${_status(_str(item['status']) ?? '')}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => unawaited(_openTicket(item)),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _createPage() => ListView(
    padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
    children: [
      DropdownButtonFormField<String>(
        initialValue: _category,
        decoration: InputDecoration(
          labelText: _t('Category', '问题分类', 'Категория'),
          border: const OutlineInputBorder(),
        ),
        items: _categories
            .map(
              (c) => DropdownMenuItem(value: c, child: Text(_categoryLabel(c))),
            )
            .toList(),
        onChanged: _busy
            ? null
            : (v) {
                if (v != null) {
                  setState(() {
                    _category = v;
                    _createRequestId = null;
                    _createFingerprint = null;
                  });
                }
              },
      ),
      const SizedBox(height: 14),
      TextField(
        controller: _subject,
        maxLength: 120,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: _t('Subject', '标题', 'Тема'),
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) {
          _createRequestId = null;
          _createFingerprint = null;
        },
      ),
      const SizedBox(height: 4),
      TextField(
        controller: _bodyText,
        minLines: 5,
        maxLines: 10,
        maxLength: 4000,
        decoration: InputDecoration(
          labelText: _t('Describe the issue', '问题描述', 'Опишите проблему'),
          alignLabelWithHint: true,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) {
          _createRequestId = null;
          _createFingerprint = null;
        },
      ),
      const SizedBox(height: 4),
      TextField(
        controller: _orderId,
        decoration: InputDecoration(
          labelText: _t(
            'Merchant order ID (optional)',
            '商户订单号（选填）',
            'Номер заказа продавца (необязательно)',
          ),
          helperText: _t(
            'This is only a lookup hint, not proof of payment.',
            '订单号仅用于查找线索，不代表支付已验证。',
            'Это только подсказка для поиска, а не подтверждение оплаты.',
          ),
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) {
          _createRequestId = null;
          _createFingerprint = null;
        },
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: _busy || _retrySeconds > 0 ? null : _createTicket,
        style: FilledButton.styleFrom(
          backgroundColor: widget.accent,
          padding: const EdgeInsets.symmetric(vertical: 14),
        ),
        icon: const Icon(Icons.send),
        label: Text(
          _busy
              ? _t('Sending…', '提交中…', 'Отправка…')
              : _t('Submit ticket', '提交工单', 'Отправить обращение'),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        _t(
          'Do not include passwords, card details, or secret diagnostic keys.',
          '请勿填写密码、银行卡信息或诊断密钥。',
          'Не указывайте пароли, данные карты или секретные диагностические ключи.',
        ),
        style: TextStyle(color: AppColors.of(context).muted, fontSize: 12),
      ),
    ],
  );

  Widget _detailPage() {
    final status = _str(_ticket?['status']) ?? '';
    final canReopen = status == 'resolved';
    final canClose = status != 'closed';
    return Column(
      children: [
        if (_ticket != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: _card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _str(_ticket!['subject']) ?? '',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${_str(_ticket!['ticketNo']) ?? ''}  •  ${_status(status)}',
                    style: TextStyle(color: AppColors.of(context).muted),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (canClose)
                        TextButton(
                          onPressed: _busy || !_requestsAllowed
                              ? null
                              : () => _ticketAction('close'),
                          child: Text(_t('Close ticket', '关闭工单', 'Закрыть')),
                        ),
                      if (canReopen)
                        TextButton(
                          onPressed: _busy || !_requestsAllowed
                              ? null
                              : () => _ticketAction('reopen'),
                          child: Text(_t('Reopen', '重新打开', 'Открыть снова')),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.extentAfter < 240 && _messageCursor != null) {
                unawaited(_loadOlderMessages());
              }
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => _markVisibleRead(),
              );
              return false;
            },
            child: ListView.builder(
              key: _messageListKey,
              controller: _messageScroll,
              reverse: true,
              padding: const EdgeInsets.all(14),
              itemCount: _messages.length + (_messageCursor != null ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == _messages.length) {
                  return Center(
                    child: _loadingMessagesMore
                        ? const CircularProgressIndicator()
                        : TextButton(
                            onPressed: _loadOlderMessages,
                            child: Text(
                              _t(
                                'Load earlier messages',
                                '加载更早消息',
                                'Загрузить ранние сообщения',
                              ),
                            ),
                          ),
                  );
                }
                final item = _messages[_messages.length - 1 - index];
                final id = _intValue(item['messageId']);
                final key = id == null
                    ? null
                    : (_messageKeys[id] ??= GlobalKey());
                final own = item['author'] == 'customer';
                return Align(
                  key: key,
                  alignment: own ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * .82,
                    ),
                    margin: const EdgeInsets.symmetric(vertical: 5),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: own
                          ? widget.accent.withValues(alpha: .12)
                          : AppColors.of(context).surfaceVariant,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          own
                              ? _t('You', '我', 'Вы')
                              : _t('Support', '客服', 'Поддержка'),
                          style: TextStyle(
                            fontSize: 12,
                            color: widget.accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(_str(item['message']) ?? ''),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        if (status != 'closed')
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_replyAssistText != null) ...[
                    _card(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_replyAssistText!),
                          if (_replyMatchedRule != null &&
                              _replyMatchedRule!.action != 'NONE') ...[
                            const SizedBox(height: 8),
                            OutlinedButton(
                              onPressed: _applyReplyRuleAction,
                              child: Text(
                                _replyMatchedRule!.action == 'CREATE_TICKET'
                                    ? _t(
                                        'Continue with support on this ticket',
                                        '转人工继续处理此工单',
                                        'Передать специалисту в этом обращении',
                                      )
                                    : _actionLabel(_replyMatchedRule!.action),
                              ),
                            ),
                          ],
                          if (_replyManualMessage != null) ...[
                            const SizedBox(height: 8),
                            FilledButton.tonal(
                              onPressed: _busy || !_requestsAllowed
                                  ? null
                                  : () => _sendReply(confirmManual: true),
                              child: Text(
                                _t(
                                  'Send reply to support',
                                  '确认发送给人工客服',
                                  'Отправить специалисту',
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (_supportRules.isNotEmpty)
                    SizedBox(
                      height: 40,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final rule in SupportRuleMatcher.rulesForLocale(
                            rules: _supportRules,
                            locale: widget.locale,
                          ))
                            for (final keyword in rule.keywords.take(1))
                              if (keyword.trim().isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ActionChip(
                                    label: Text(keyword),
                                    onPressed: _busy || !_requestsAllowed
                                        ? null
                                        : () => setState(() {
                                            _reply.text = keyword;
                                            _replyAssistText = null;
                                            _replyMatchedRule = null;
                                            _replyManualMessage = null;
                                            _replyRequestId = null;
                                            _replyFingerprint = null;
                                          }),
                                  ),
                                ),
                        ],
                      ),
                    ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _reply,
                          minLines: 1,
                          maxLines: 4,
                          maxLength: 4000,
                          decoration: InputDecoration(
                            hintText: _t(
                              'Write a reply',
                              '补充消息',
                              'Написать ответ',
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(22),
                            ),
                          ),
                          onChanged: (_) {
                            _replyRequestId = null;
                            _replyFingerprint = null;
                            if (_replyManualMessage != null ||
                                _replyAssistText != null) {
                              setState(() {
                                _replyManualMessage = null;
                                _replyAssistText = null;
                                _replyMatchedRule = null;
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        tooltip: _t('Check answer', '查询答案', 'Проверить ответ'),
                        onPressed: _busy || !_requestsAllowed
                            ? null
                            : _sendReply,
                        style: IconButton.styleFrom(
                          backgroundColor: widget.accent,
                        ),
                        icon: const Icon(Icons.send),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _actionTile(
    IconData icon,
    String title,
    String subtitle,
    VoidCallback onTap,
  ) => Card(
    color: AppColors.of(context).surface,
    elevation: 0,
    child: ListTile(
      leading: Icon(icon, color: widget.accent),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    ),
  );
  Widget _card({required Widget child}) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.of(context).surface,
      borderRadius: BorderRadius.circular(14),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0f263f5c),
          blurRadius: 9,
          offset: Offset(0, 3),
        ),
      ],
    ),
    child: child,
  );

  String _categoryLabel(String c) => switch (c) {
    'connection' => _t('Connection', '连接问题', 'Подключение'),
    'payment' => _t('Payment and refund', '支付与退款', 'Оплата и возврат'),
    'membership' => _t('Membership', '会员', 'Подписка'),
    _ => _t('Other', '其他', 'Другое'),
  };
  String _status(String s) => switch (s) {
    'waiting_support' => _t(
      'Waiting for support',
      '待客服回复',
      'Ожидает поддержки',
    ),
    'in_progress' => _t('In progress', '处理中', 'В работе'),
    'waiting_customer' => _t(
      'Your reply needed',
      '待你回复',
      'Ожидает вашего ответа',
    ),
    'resolved' => _t('Resolved', '已解决', 'Решено'),
    'closed' => _t('Closed', '已关闭', 'Закрыто'),
    _ => s,
  };
  static String? _str(dynamic value) => value == null ? null : '$value';
  static String? _cursor(dynamic value) {
    final cursor = _str(value);
    return cursor == null || cursor.isEmpty ? null : cursor;
  }

  static int? _intValue(dynamic value) =>
      value is int ? value : int.tryParse('$value');
  static Map<String, dynamic>? _map(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : null;
  static List<Map<String, dynamic>> _maps(dynamic value) => value is List
      ? value.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList()
      : const [];
}

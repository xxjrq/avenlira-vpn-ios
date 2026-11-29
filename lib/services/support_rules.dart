class SupportRule {
  const SupportRule({
    required this.locale,
    required this.keywords,
    required this.priority,
    required this.reply,
    required this.action,
    required this.category,
  });

  final String locale;
  final List<String> keywords;
  final int priority;
  final String reply;
  final String action;
  final String category;

  factory SupportRule.fromJson(Object? value) {
    if (value is! Map ||
        value['locale'] is! String ||
        value['keywords'] is! List ||
        value['priority'] is! int ||
        value['reply'] is! String ||
        value['action'] is! String ||
        value['category'] is! String) {
      throw const FormatException('Invalid support rule.');
    }
    final keywords = (value['keywords'] as List).cast<Object?>();
    final priority = value['priority'] as int;
    if (keywords.isEmpty ||
        keywords.any((item) => item is! String || item.trim().isEmpty) ||
        priority < 0 ||
        priority > 1000 ||
        (value['locale'] as String).trim().isEmpty ||
        (value['reply'] as String).trim().isEmpty ||
        (value['action'] as String).trim().isEmpty ||
        (value['category'] as String).trim().isEmpty) {
      throw const FormatException('Invalid support rule keywords.');
    }
    return SupportRule(
      locale: value['locale'] as String,
      keywords: List.unmodifiable(keywords.cast<String>()),
      priority: priority,
      reply: value['reply'] as String,
      action: value['action'] as String,
      category: value['category'] as String,
    );
  }
}

class SupportRuleCatalog {
  const SupportRuleCatalog({required this.matchVersion, required this.rules});

  final Object? matchVersion;
  final List<SupportRule> rules;

  factory SupportRuleCatalog.fromJson(Map<String, dynamic> value) {
    final rows = value['rules'];
    if (rows is! List) throw const FormatException('Invalid support rules.');
    return SupportRuleCatalog(
      matchVersion: value['matchVersion'],
      rules: List.unmodifiable(rows.map(SupportRule.fromJson)),
    );
  }
}

class SupportRuleMatch {
  const SupportRuleMatch({this.rule, this.ambiguous = false});

  final SupportRule? rule;
  final bool ambiguous;
}

class SupportRuleMatcher {
  static const knownActions = {
    'NONE',
    'OPEN_NODE_LIST',
    'OPEN_ORDERS',
    'REFRESH_MEMBERSHIP',
    'CREATE_TICKET',
  };

  static List<SupportRule> rulesForLocale({
    required List<SupportRule> rules,
    required String locale,
  }) {
    final tiers = _localeTiers(locale);
    return rules
        .where((rule) {
          final normalizedRuleLocale = _normalizeLocale(rule.locale);
          return tiers.contains(normalizedRuleLocale);
        })
        .toList(growable: false);
  }

  static SupportRuleMatch match({
    required List<SupportRule> rules,
    required String message,
    required String locale,
  }) {
    final text = message.trim().toLowerCase();
    if (text.isEmpty) return const SupportRuleMatch();
    final tiers = _localeTiers(locale);

    for (final tier in tiers) {
      final matches = rules.where((rule) {
        if (_normalizeLocale(rule.locale) != tier) {
          return false;
        }
        return rule.keywords.any((keyword) {
          final normalizedKeyword = keyword.trim().toLowerCase();
          return normalizedKeyword.isNotEmpty &&
              text.contains(normalizedKeyword);
        });
      }).toList();
      if (matches.isEmpty) continue;
      final priority = matches
          .map((rule) => rule.priority)
          .reduce((left, right) => left > right ? left : right);
      final winners = matches
          .where((rule) => rule.priority == priority)
          .toList();
      return winners.length == 1
          ? SupportRuleMatch(rule: winners.single)
          : const SupportRuleMatch(ambiguous: true);
    }
    return const SupportRuleMatch();
  }

  static List<String> _localeTiers(String locale) {
    final normalizedLocale = _normalizeLocale(locale);
    final primaryLocale = normalizedLocale.split('-').first;
    return [
      normalizedLocale,
      if (primaryLocale != normalizedLocale) primaryLocale,
      '*',
    ];
  }

  static String _normalizeLocale(String locale) =>
      locale.trim().replaceAll('_', '-').toLowerCase();
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'app_controller.dart';
import 'channel_config.dart';
import 'services/aegis_api.dart';
import 'services/android_openvpn_bridge.dart';
import 'services/russia_payments.dart';
import 'services/notification_settings.dart';
import 'services/reference_ads.dart';
import 'services/vpn_strategy.dart';
import 'widgets/app_bypass_page.dart';
import 'widgets/reference_connection_report.dart';
import 'widgets/support_center_page.dart';
import 'widgets/connect_offer_sheet.dart';
import 'widgets/ios_vpn_home.dart';
import 'widgets/russia_membership_page.dart';
import 'widgets/russia_orders_page.dart';
import 'widgets/subscription_action_button.dart';
import 'theme/app_palette.dart';
import 'theme/app_theme.dart';

const _indigo = AppPalette.primary;
const _cyan = AppPalette.accent;
const _ink = AppPalette.primary;
const _muted = AppPalette.muted;
const _feedbackBlue = _indigo;
const _splashDurationMs = 7000;
const _splashFadeDurationMs = 180;
const _splashFadeDuration = Duration(milliseconds: _splashFadeDurationMs);
const _splashFadeDelay = Duration(
  milliseconds: _splashDurationMs - _splashFadeDurationMs,
);
const _privacyPolicyUrl = String.fromEnvironment(
  'PRIVACY_POLICY_URL',
  defaultValue: 'https://pnsaer.cc/privacy.html',
);
const _iosPrivacyPolicyUrl = String.fromEnvironment(
  'IOS_PRIVACY_POLICY_URL',
  defaultValue: 'https://xxjrq.github.io/avenlira-vpn-ios/privacy.html',
);
const _termsOfUseUrl = String.fromEnvironment(
  'TERMS_OF_USE_URL',
  defaultValue: 'https://pnsaer.cc/terms.html',
);
bool isValidFeedbackEmail(String value) =>
    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value.trim());
final Stopwatch _runtimeClock = Stopwatch()..start();
Duration _monotonicElapsed() => _runtimeClock.elapsed;

const _localDisplayUserIdKey = 'local_display_user_id';

Future<String> loadLocalDisplayUserId({
  SharedPreferences? preferences,
  Random? random,
}) async {
  final prefs = preferences ?? await SharedPreferences.getInstance();
  final existing = prefs.getString(_localDisplayUserIdKey);
  if (existing != null && RegExp(r'^[1-9]\d{7}$').hasMatch(existing)) {
    return existing;
  }
  final generator = random ?? Random.secure();
  final userId = (10000000 + generator.nextInt(90000000)).toString();
  if (!await prefs.setString(_localDisplayUserIdKey, userId)) {
    throw StateError('Could not persist the local display ID');
  }
  return userId;
}

bool get _androidUi =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

Locale? _localeForLanguage(String language) => switch (language) {
  'English (US)' => const Locale('en', 'US'),
  'Français' => const Locale('fr'),
  'Deutsch' => const Locale('de'),
  'Italiano' => const Locale('it'),
  'Русский' => const Locale('ru'),
  'မြန်မာ' => const Locale('my'),
  'فارسی' => const Locale('fa'),
  'العربية' => const Locale('ar'),
  'Português' => const Locale('pt'),
  'Español' => const Locale('es'),
  '繁體中文' => const Locale('zh', 'TW'),
  _ => null,
};

String _uiText(BuildContext context, String english) {
  final language = Localizations.localeOf(context).languageCode;
  final translations = <String, Map<String, String>>{
    'zh': const {
      'Settings': '設定',
      'PRO MEMBERSHIP': 'PRO 會員',
      'Expires on --': '到期日 --',
      'Local User ID: ...': '本機使用者 ID：...',
      'General settings': '一般設定',
      'Language': '語言',
      'Rate us': '為我們評分',
      'Share': '分享',
      'App bypass': 'App 分流',
      'Feedback': '意見回饋',
      'Send Feedback': '意見回饋',
      'About us': '關於我們',
      'Terms of Service': '服務條款',
      'Privacy policy': '隱私權政策',
      'Theme': '主題',
      'Light': '日間',
      'Dark': '夜間',
      'Service Region': '服務地區',
      'Help': '說明',
      'Help & support': '說明與支援',
      'Unavailable': '無法使用',
      'Telegram support is not configured.': '尚未設定 Telegram 客服。',
      'Could not open Telegram.': '無法開啟 Telegram。',
      'No apps found': '找不到應用程式',
      'Saved. This takes effect the next time you connect.': '已儲存。下次連線時生效。',
      'Per-app VPN bypass is not available on iOS.': 'iOS 不支援依應用程式分流。',
      'Follow system': '跟隨系統',
      'Feedback Type': '回饋類型',
      'Internet speed is slow': '網路速度很慢',
      'Cannot connect': '無法連線',
      'Other': '其他',
      'Description': '問題具體描述',
      'Describe the issue': '請詳細描述您遇到的問題',
      'Add image  ·  up to 3 (': '新增 (',
      'Contact Information *': '聯絡資訊',
      'Email address': '電子郵件地址，方便我們回覆您',
      'Submit': '提交',
      'Not now': '暫不',
      'Enjoying Avenlira VPN?': '喜歡 Avenlira VPN 嗎？',
      'Tap a star to rate your experience.': '點選星星為您的使用體驗評分。',
    },
    'fr': const {
      'Settings': 'Paramètres',
      'General settings': 'Paramètres généraux',
      'Language': 'Langue',
      'Rate us': 'Nous noter',
      'Share': 'Partager',
      'App bypass': 'Apps exclues',
      'Feedback': 'Commentaires',
      'Send Feedback': 'Envoyer un commentaire',
      'About us': 'À propos',
      'Terms of Service': 'Conditions d’utilisation',
      'Privacy policy': 'Politique de confidentialité',
      'Theme': 'Thème',
      'Service Region': 'Région du service',
      'Help': 'Aide',
      'Help & support': 'Aide et assistance',
      'Unavailable': 'Indisponible',
      'No apps found': 'Aucune application trouvée',
      'Saved. This takes effect the next time you connect.':
          'Enregistré. Applicable à la prochaine connexion.',
      'Per-app VPN bypass is not available on iOS.':
          'Le contournement par application n’est pas disponible sur iOS.',
      'Follow system': 'Suivre le système',
      'Feedback Type': 'Type de problème',
      'Internet speed is slow': 'La connexion est lente',
      'Cannot connect': 'Impossible de se connecter',
      'Other': 'Autre',
      'Description': 'Description du problème',
      'Describe the issue': 'Décrivez le problème rencontré',
      'Contact Information *': 'Coordonnées *',
      'Email address': 'Votre adresse e-mail pour recevoir une réponse',
      'Submit': 'Envoyer',
      'Not now': 'Plus tard',
      'Enjoying Avenlira VPN?': 'Vous aimez Avenlira VPN ?',
      'Tap a star to rate your experience.':
          'Touchez une étoile pour noter votre expérience.',
    },
    'de': const {
      'Settings': 'Einstellungen',
      'General settings': 'Allgemeine Einstellungen',
      'Language': 'Sprache',
      'Rate us': 'Bewerten',
      'Share': 'Teilen',
      'App bypass': 'App-Ausnahmen',
      'Feedback': 'Feedback',
      'Send Feedback': 'Feedback senden',
      'About us': 'Über uns',
      'Terms of Service': 'Nutzungsbedingungen',
      'Privacy policy': 'Datenschutz',
      'Theme': 'Design',
      'Service Region': 'Dienstregion',
      'Help': 'Hilfe',
      'Help & support': 'Hilfe und Support',
      'Unavailable': 'Nicht verfügbar',
      'No apps found': 'Keine Apps gefunden',
      'Saved. This takes effect the next time you connect.':
          'Gespeichert. Gilt ab der nächsten Verbindung.',
      'Per-app VPN bypass is not available on iOS.':
          'App-Ausnahmen sind unter iOS nicht verfügbar.',
      'Follow system': 'System folgen',
      'Feedback Type': 'Problemtyp',
      'Internet speed is slow': 'Internet ist langsam',
      'Cannot connect': 'Verbindung nicht möglich',
      'Other': 'Sonstiges',
      'Description': 'Problembeschreibung',
      'Describe the issue': 'Beschreiben Sie das Problem',
      'Contact Information *': 'Kontakt *',
      'Email address': 'E-Mail-Adresse für unsere Antwort',
      'Submit': 'Senden',
      'Not now': 'Später',
      'Enjoying Avenlira VPN?': 'Gefällt Ihnen Avenlira VPN?',
      'Tap a star to rate your experience.':
          'Tippen Sie auf einen Stern, um Ihre Erfahrung zu bewerten.',
    },
    'it': const {
      'Settings': 'Impostazioni',
      'General settings': 'Impostazioni generali',
      'Language': 'Lingua',
      'Rate us': 'Valutaci',
      'Share': 'Condividi',
      'App bypass': 'Esclusioni app',
      'Feedback': 'Feedback',
      'Send Feedback': 'Invia feedback',
      'About us': 'Informazioni',
      'Terms of Service': 'Termini di servizio',
      'Privacy policy': 'Informativa sulla privacy',
      'Theme': 'Tema',
      'Service Region': 'Regione del servizio',
      'Help': 'Aiuto',
      'No apps found': 'Nessuna app trovata',
      'Saved. This takes effect the next time you connect.':
          'Salvato. Valido dalla prossima connessione.',
      'Per-app VPN bypass is not available on iOS.':
          'Le esclusioni per app non sono disponibili su iOS.',
      'Follow system': 'Segui il sistema',
      'Feedback Type': 'Tipo di problema',
      'Internet speed is slow': 'Internet è lento',
      'Cannot connect': 'Impossibile connettersi',
      'Other': 'Altro',
      'Description': 'Descrizione del problema',
      'Describe the issue': 'Descrivi il problema riscontrato',
      'Contact Information *': 'Contatto *',
      'Email address': 'Indirizzo email per la risposta',
      'Submit': 'Invia',
      'Not now': 'Non ora',
      'Enjoying Avenlira VPN?': 'Ti piace Avenlira VPN?',
      'Tap a star to rate your experience.':
          'Tocca una stella per valutare la tua esperienza.',
    },
    'ru': const {
      'Settings': 'Настройки',
      'Connect': 'Подключиться',
      'Cancel connection': 'Отменить подключение',
      'Server': 'Сервер',
      'Connect after the server directory and VPN profile load successfully. Connection may stop when the app is force-closed or the operating system suspends the tunnel.':
          'Подключайтесь после загрузки списка серверов и профиля VPN. Подключение может прерваться, если принудительно закрыть приложение или операционная система приостановит VPN-туннель.',
      'OK': 'ОК',
      'This page is currently unavailable.': 'Эта страница сейчас недоступна.',
      'Refresh servers': 'Обновить список серверов',
      'VPN service is unavailable. Refresh the server list and try again.':
          'Сервис VPN недоступен. Обновите список серверов и повторите попытку.',
      'VPN profile is unavailable. Refresh the server directory.':
          'Профиль VPN недоступен. Обновите список серверов.',
      'Could not load the VPN certificate profile.':
          'Не удалось загрузить сертификат VPN.',
      'Could not load VPN service configuration.':
          'Не удалось загрузить конфигурацию VPN.',
      'The service response is missing VPN connection strategies. Please try again later.':
          'В ответе сервиса отсутствуют параметры подключения VPN. Повторите попытку позже.',
      'The VPN certificate is unavailable. Please try again later.':
          'Сертификат VPN недоступен. Повторите попытку позже.',
      'Could not read VPN status.': 'Не удалось получить состояние VPN.',
      'VPN status stream is unavailable.': 'Поток состояния VPN недоступен.',
      'OpenVPN engine is not installed for this platform build.':
          'Движок OpenVPN не установлен в этой сборке.',
      'VPN service did not stop before retry.':
          'Сервис VPN не остановился перед повторной попыткой.',
      'VPN service is still disconnecting. Try again shortly.':
          'VPN ещё отключается. Повторите попытку через несколько секунд.',
      'App Store listing is not configured.':
          'Ссылка на приложение в App Store не настроена.',
      'VPN connection failed.': 'Не удалось подключиться к VPN.',
      'Could not disconnect VPN.': 'Не удалось отключить VPN.',
      'Could not open the image picker.':
          'Не удалось открыть выбор изображений.',
      'Could not save or send feedback.':
          'Не удалось сохранить или отправить отзыв.',
      'Could not save your connection choice. Please try again.':
          'Не удалось сохранить выбор подключения. Повторите попытку.',
      'Feedback sent.': 'Отзыв отправлен.',
      'Share connection': 'Поделиться подключением',
      'Close report': 'Закрыть отчёт',
      'Connection Report:': 'Отчёт о подключении',
      'Country:': 'Сервер:',
      'Duration:': 'Длительность:',
      'Connection Successful': 'Подключение установлено',
      'Invite friends to try Avenlira VPN':
          'Пригласите друзей попробовать Avenlira VPN',
      'Weekly': 'На неделю',
      'Monthly': 'На месяц',
      'Purchases are currently unavailable.': 'Покупки сейчас недоступны.',
      'Plans are currently unavailable.': 'Тарифы сейчас недоступны.',
      'Payment Method': 'Способ оплаты',
      'App Store / Google Play': 'App Store / Google Play',
      'Continue': 'Продолжить',
      'Could not load apps': 'Не удалось загрузить список приложений',
      'Could not save app selection': 'Не удалось сохранить выбор приложений',
      'Could not open Telegram.': 'Не удалось открыть Telegram.',
      'Telegram support is not configured.':
          'Поддержка в Telegram не настроена.',
      'General settings': 'Общие настройки',
      'Notifications': 'Уведомления',
      'Enabled': 'Включены',
      'Disabled': 'Выключены',
      'PRO MEMBERSHIP': 'ПОДПИСКА PRO',
      'Expires on --': 'Срок действия не установлен',
      'Local User ID: ...': 'Локальный ID пользователя: ...',
      'Help & support': 'Помощь и поддержка',
      'Share Avenlira VPN': 'Поделиться Avenlira VPN',
      'Share with your friends': 'Поделитесь с друзьями',
      'Language': 'Язык',
      'Rate us': 'Оценить',
      'Share': 'Поделиться',
      'App bypass': 'Исключения приложений',
      'Feedback': 'Отзывы',
      'Send Feedback': 'Отправить отзыв',
      'About us': 'О приложении',
      'Terms of Service': 'Условия использования',
      'Privacy policy': 'Конфиденциальность',
      'Theme': 'Тема',
      'Service Region': 'Регион сервиса',
      'Help': 'Помощь',
      'No apps found': 'Приложения не найдены',
      'Saved. This takes effect the next time you connect.':
          'Сохранено. Применится при следующем подключении.',
      'Per-app VPN bypass is not available on iOS.':
          'Исключение приложений недоступно на iOS.',
      'Follow system': 'Как в системе',
      'Light': 'Светлая',
      'Dark': 'Тёмная',
      'Auto select': 'Автовыбор',
      'Servers': 'Серверы',
      'Search servers': 'Поиск серверов',
      'Free Location': 'Бесплатные серверы',
      'Premium Location': 'Премиум-серверы',
      'No free servers found': 'Бесплатные серверы не найдены',
      'No premium servers found': 'Премиум-серверы не найдены',
      'Search for country or city': 'Поиск страны или города',
      'No VPN servers are available.': 'Серверы VPN недоступны.',
      'Retry': 'Повторить',
      'Connected': 'Подключено',
      'VPN On': 'VPN включён',
      'VPN Off': 'VPN выключен',
      'VPN Connecting': 'Подключение VPN',
      'VPN Disconnecting': 'Отключение VPN',
      'Connection status': 'Состояние подключения',
      'Connecting': 'Подключение',
      'Connecting...': 'Подключение…',
      'Not Connected': 'Не подключено',
      'Not connected': 'Не подключено',
      'Connected · Tap to disconnect': 'Подключено · нажмите для отключения',
      'Connecting · Tap to cancel': 'Подключение · нажмите для отмены',
      'Not connected · Tap to connect':
          'Не подключено · нажмите для подключения',
      'Tap to disconnect': 'Нажмите для отключения',
      'Tap to cancel': 'Нажмите для отмены',
      'Tap to connect': 'Нажмите для подключения',
      'Daily free time left ': 'Бесплатное время: ',
      'Disconnect current server?': 'Отключить текущий сервер?',
      'Disconnect before selecting ': 'Отключиться перед выбором ',
      'Cancel': 'Отмена',
      'Disconnect': 'Отключить',
      'Could not disconnect current server.':
          'Не удалось отключить текущий сервер.',
      'VPN connected · server unknown': 'VPN подключён · сервер неизвестен',
      'Connecting to VPN…': 'Подключение к VPN…',
      'Disconnecting VPN…': 'Отключение VPN…',
      'Subscription not configured': 'Подписка не настроена',
      'View available plans': 'Посмотреть тарифы',
      'Version 1.0.0': 'Версия 1.0.0',
      'Unavailable': 'Недоступно',
      'Close': 'Закрыть',
      'Could not open this page.': 'Не удалось открыть страницу.',
      'Membership state could not be isolated. Restart the app.':
          'Не удалось изолировать данные подписки. Перезапустите приложение.',
      'Feedback Type': 'Тип проблемы',
      'Internet speed is slow': 'Медленный интернет',
      'Cannot connect': 'Не удаётся подключиться',
      'Other': 'Другое',
      'Description': 'Описание проблемы',
      'Describe the issue': 'Опишите проблему',
      'Contact Information *': 'Контакт *',
      'Email address': 'Ваш адрес электронной почты',
      'Submit': 'Отправить',
      'Not now': 'Не сейчас',
      'Enjoying Avenlira VPN?': 'Вам нравится Avenlira VPN?',
      'Tap a star to rate your experience.':
          'Нажмите на звезду, чтобы оценить приложение.',
    },
    'my': const {
      'Settings': 'ဆက်တင်များ',
      'General settings': 'အထွေထွေ ဆက်တင်များ',
      'Language': 'ဘာသာစကား',
      'Rate us': 'အဆင့်သတ်မှတ်ရန်',
      'Share': 'မျှဝေရန်',
      'App bypass': 'အက်ပ် ချန်လှပ်မှု',
      'Feedback': 'အကြံပြုချက်',
      'Send Feedback': 'အကြံပြုချက် ပေးပို့ရန်',
      'About us': 'အကြောင်း',
      'Terms of Service': 'ဝန်ဆောင်မှု စည်းမျဉ်းများ',
      'Privacy policy': 'ကိုယ်ရေးအချက်အလက် မူဝါဒ',
      'Theme': 'အပြင်အဆင်',
      'Service Region': 'ဝန်ဆောင်မှု ဒေသ',
      'Help': 'အကူအညီ',
      'No apps found': 'အက်ပ်များ မတွေ့ပါ',
      'Saved. This takes effect the next time you connect.':
          'သိမ်းပြီးပါပြီ။ နောက်တစ်ကြိမ်ချိတ်ဆက်ချိန်တွင် အကျိုးသက်ရောက်ပါမည်။',
      'Per-app VPN bypass is not available on iOS.':
          'iOS တွင် အက်ပ်အလိုက် VPN ခွဲခြားမှု မရနိုင်ပါ။',
      'Follow system': 'စနစ်အတိုင်း',
      'Feedback Type': 'ပြဿနာ အမျိုးအစား',
      'Internet speed is slow': 'အင်တာနက်နှေးသည်',
      'Cannot connect': 'ချိတ်ဆက်၍မရပါ',
      'Other': 'အခြား',
      'Description': 'ပြဿနာ ဖော်ပြချက်',
      'Describe the issue': 'ကြုံတွေ့ရသော ပြဿနာကို ဖော်ပြပါ',
      'Contact Information *': 'ဆက်သွယ်ရန် *',
      'Email address': 'အကြောင်းပြန်ရန် အီးမေးလ်လိပ်စာ',
      'Submit': 'တင်သွင်းရန်',
      'Not now': 'ယခုမဟုတ်ပါ',
      'Enjoying Avenlira VPN?': 'Avenlira VPN ကို နှစ်သက်ပါသလား။',
      'Tap a star to rate your experience.':
          'အတွေ့အကြုံကို အဆင့်သတ်မှတ်ရန် ကြယ်တစ်ပွင့်ကို နှိပ်ပါ။',
    },
    'fa': const {
      'Settings': 'تنظیمات',
      'General settings': 'تنظیمات عمومی',
      'Language': 'زبان',
      'Rate us': 'به ما امتیاز دهید',
      'Share': 'اشتراک‌گذاری',
      'App bypass': 'استثنای برنامه‌ها',
      'Feedback': 'بازخورد',
      'Send Feedback': 'ارسال بازخورد',
      'About us': 'درباره ما',
      'Terms of Service': 'شرایط استفاده',
      'Privacy policy': 'حریم خصوصی',
      'Theme': 'پوسته',
      'Service Region': 'منطقه سرویس',
      'Help': 'راهنما',
      'No apps found': 'برنامه‌ای پیدا نشد',
      'Saved. This takes effect the next time you connect.':
          'ذخیره شد. از اتصال بعدی اعمال می‌شود.',
      'Per-app VPN bypass is not available on iOS.':
          'تفکیک VPN بر اساس برنامه در iOS در دسترس نیست.',
      'Follow system': 'پیروی از سیستم',
      'Feedback Type': 'نوع مشکل',
      'Internet speed is slow': 'سرعت اینترنت پایین است',
      'Cannot connect': 'اتصال برقرار نمی‌شود',
      'Other': 'سایر',
      'Description': 'شرح مشکل',
      'Describe the issue': 'مشکل را شرح دهید',
      'Contact Information *': 'اطلاعات تماس *',
      'Email address': 'ایمیل برای پاسخ‌گویی',
      'Submit': 'ارسال',
      'Not now': 'فعلاً نه',
      'Enjoying Avenlira VPN?': 'از Avenlira VPN راضی هستید؟',
      'Tap a star to rate your experience.':
          'برای امتیازدهی یک ستاره را لمس کنید.',
    },
    'ar': const {
      'Settings': 'الإعدادات',
      'General settings': 'الإعدادات العامة',
      'Language': 'اللغة',
      'Rate us': 'قيّمنا',
      'Share': 'مشاركة',
      'App bypass': 'استثناء التطبيقات',
      'Feedback': 'ملاحظات',
      'Send Feedback': 'إرسال ملاحظات',
      'About us': 'معلومات عنا',
      'Terms of Service': 'شروط الخدمة',
      'Privacy policy': 'سياسة الخصوصية',
      'Theme': 'المظهر',
      'Service Region': 'منطقة الخدمة',
      'Help': 'مساعدة',
      'No apps found': 'لم يتم العثور على تطبيقات',
      'Saved. This takes effect the next time you connect.':
          'تم الحفظ. سيُطبّق عند الاتصال التالي.',
      'Per-app VPN bypass is not available on iOS.':
          'تجاوز VPN لكل تطبيق غير متاح على iOS.',
      'Follow system': 'اتباع النظام',
      'Feedback Type': 'نوع المشكلة',
      'Internet speed is slow': 'سرعة الإنترنت بطيئة',
      'Cannot connect': 'تعذّر الاتصال',
      'Other': 'أخرى',
      'Description': 'وصف المشكلة',
      'Describe the issue': 'يرجى وصف المشكلة',
      'Contact Information *': 'معلومات التواصل *',
      'Email address': 'بريدك الإلكتروني للرد عليك',
      'Submit': 'إرسال',
      'Not now': 'ليس الآن',
      'Enjoying Avenlira VPN?': 'هل تستمتع باستخدام Avenlira VPN؟',
      'Tap a star to rate your experience.': 'اضغط على نجمة لتقييم تجربتك.',
    },
    'pt': const {
      'Settings': 'Definições',
      'General settings': 'Definições gerais',
      'Language': 'Idioma',
      'Rate us': 'Avalie-nos',
      'Share': 'Partilhar',
      'App bypass': 'Exceções de apps',
      'Feedback': 'Comentários',
      'Send Feedback': 'Enviar comentário',
      'About us': 'Sobre',
      'Terms of Service': 'Termos de serviço',
      'Privacy policy': 'Privacidade',
      'Theme': 'Tema',
      'Service Region': 'Região do serviço',
      'Help': 'Ajuda',
      'No apps found': 'Nenhuma aplicação encontrada',
      'Saved. This takes effect the next time you connect.':
          'Guardado. Aplicável na próxima ligação.',
      'Per-app VPN bypass is not available on iOS.':
          'A exclusão por aplicação não está disponível no iOS.',
      'Follow system': 'Seguir sistema',
      'Feedback Type': 'Tipo de problema',
      'Internet speed is slow': 'A internet está lenta',
      'Cannot connect': 'Não é possível ligar',
      'Other': 'Outro',
      'Description': 'Descrição do problema',
      'Describe the issue': 'Descreva o problema',
      'Contact Information *': 'Contacto *',
      'Email address': 'Email para receber uma resposta',
      'Submit': 'Enviar',
      'Not now': 'Agora não',
      'Enjoying Avenlira VPN?': 'Está a gostar do Avenlira VPN?',
      'Tap a star to rate your experience.':
          'Toque numa estrela para avaliar a experiência.',
    },
    'es': const {
      'Settings': 'Ajustes',
      'General settings': 'Ajustes generales',
      'Language': 'Idioma',
      'Rate us': 'Califícanos',
      'Share': 'Compartir',
      'App bypass': 'Exclusiones de apps',
      'Feedback': 'Comentarios',
      'Send Feedback': 'Enviar comentarios',
      'About us': 'Acerca de',
      'Terms of Service': 'Términos del servicio',
      'Privacy policy': 'Privacidad',
      'Theme': 'Tema',
      'Service Region': 'Región del servicio',
      'Help': 'Ayuda',
      'No apps found': 'No se encontraron aplicaciones',
      'Saved. This takes effect the next time you connect.':
          'Guardado. Se aplicará en la próxima conexión.',
      'Per-app VPN bypass is not available on iOS.':
          'La exclusión por aplicación no está disponible en iOS.',
      'Follow system': 'Seguir el sistema',
      'Feedback Type': 'Tipo de problema',
      'Internet speed is slow': 'Internet lento',
      'Cannot connect': 'No se puede conectar',
      'Other': 'Otro',
      'Description': 'Descripción del problema',
      'Describe the issue': 'Describe el problema',
      'Contact Information *': 'Contacto *',
      'Email address': 'Correo electrónico para responderte',
      'Submit': 'Enviar',
      'Not now': 'Ahora no',
      'Enjoying Avenlira VPN?': '¿Te gusta Avenlira VPN?',
      'Tap a star to rate your experience.':
          'Toca una estrella para valorar tu experiencia.',
    },
  };
  final localeMap = translations[language] ?? translations['en'];
  final lookup = switch (english) {
    'Specific description of the problem' =>
      language == 'en' ? english : 'Description',
    'Please describe your issue in detail' =>
      language == 'en' ? english : 'Describe the issue',
    'Email address, so that we can reply to you' =>
      language == 'en' ? english : 'Email address',
    _ => english,
  };
  if (language == 'ru' && english.startsWith('Local User ID: ')) {
    return 'Локальный ID пользователя: ${english.substring('Local User ID: '.length)}';
  }
  return (language == 'zh' ? translations['zh'] : localeMap)?[lookup] ??
      (english == 'You can upload up to 3 images'
          ? 'You can upload up to 3 images'
          : english);
}

class _SystemBarBackdrop extends StatelessWidget {
  const _SystemBarBackdrop({
    required this.topColor,
    required this.bodyColor,
    required this.child,
  });

  final Color topColor;
  final Color bodyColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: bodyColor),
        if (topInset > 0)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topInset,
            child: ColoredBox(color: topColor),
          ),
        SafeArea(child: child),
      ],
    );
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = await SharedPreferences.getInstance();
  final savedThemeMode = AppThemeController.modeFromPreference(
    preferences.getString(appThemeModePreferenceKey),
  );
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarBrightness: savedThemeMode == ThemeMode.dark
          ? Brightness.dark
          : Brightness.light,
      statusBarIconBrightness: savedThemeMode == ThemeMode.dark
          ? Brightness.light
          : Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: savedThemeMode == ThemeMode.dark
          ? Brightness.light
          : Brightness.dark,
      systemNavigationBarDividerColor: Colors.transparent,
      systemStatusBarContrastEnforced: false,
      systemNavigationBarContrastEnforced: false,
    ),
  );
  if (Platform.isIOS) {
    runApp(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Avenlira VPN',
        theme: appTheme(ThemeMode.light),
        darkTheme: appTheme(ThemeMode.dark),
        themeMode: savedThemeMode,
        home: IosVpnHome(
          preferences: preferences,
          privacyPolicy: Uri.parse(_iosPrivacyPolicyUrl),
          termsOfUse: Uri.parse(_termsOfUseUrl),
        ),
      ),
    );
    return;
  }
  runApp(FusvobRuntime(initialThemeMode: savedThemeMode));
}

class FusvobRuntime extends StatefulWidget {
  const FusvobRuntime({
    super.key,
    this.clock = _monotonicElapsed,
    this.initialThemeMode = ThemeMode.dark,
  });

  final Duration Function() clock;
  final ThemeMode initialThemeMode;

  @override
  State<FusvobRuntime> createState() => _FusvobRuntimeState();
}

class _FusvobRuntimeState extends State<FusvobRuntime> {
  final ValueNotifier<VerifiedMembershipContext> _membership = ValueNotifier(
    const VerifiedMembershipContext.none(),
  );
  late final AegisApi _api = AegisApi();
  late final AppController _controller = AppController(
    api: _api,
    membership: _membership,
  );
  RussiaPayments? _russiaPayments;
  Timer? _entitlementTimer;
  Future<void> _entitlementSerial = Future<void>.value();
  bool _membershipIsolationReady = false;
  late final ReferenceAds _ads = ReferenceAds(
    config: ReferenceAdsConfig.fromEnvironment(),
    driver: YandexInterstitialDriver(),
  );
  Locale? _selectedLocale;
  late final AppThemeController _themeController = AppThemeController(
    widget.initialThemeMode,
  );

  @override
  void initState() {
    super.initState();
    unawaited(_ads.preload());
    unawaited(_initializeController());
    unawaited(_readSavedLocale());
  }

  @override
  void dispose() {
    _entitlementTimer?.cancel();
    _controller.dispose();
    _membership.dispose();
    _themeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _themeController,
    builder: (context, _) => MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Avenlira VPN',
      locale: _selectedLocale,
      supportedLocales: const [
        Locale('en', 'US'),
        Locale('fr'),
        Locale('de'),
        Locale('it'),
        Locale('ru'),
        Locale('my'),
        Locale('fa'),
        Locale('ar'),
        Locale('pt'),
        Locale('es'),
        Locale('zh', 'TW'),
      ],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: appTheme(ThemeMode.light),
      darkTheme: appTheme(ThemeMode.dark),
      themeMode: _themeController.mode,
      home: _RuntimeHome(
        controller: _controller,
        ads: _ads,
        clock: widget.clock,
        onLocaleChanged: (locale) {
          if (mounted) setState(() => _selectedLocale = locale);
        },
        themeMode: _themeController.mode,
        onThemeChanged: _themeController.setMode,
        isRussiaChannel: isRussiaChannel,
        russiaPayments: _russiaPayments,
        refreshRussiaEntitlement: _refreshRussiaEntitlement,
        membershipIsolationReady: _membershipIsolationReady,
      ),
    ),
  );

  Future<void> _readSavedLocale() async {
    if (isRussiaChannel) {
      if (mounted) setState(() => _selectedLocale = const Locale('ru'));
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(
      () => _selectedLocale = _localeForLanguage(
        prefs.getString('ui_language') ?? 'Follow system',
      ),
    );
  }

  Future<void> _initializeController() async {
    try {
      await AndroidOpenVpnBridge.setRussiaChannel(enabled: isRussiaChannel);
    } catch (error) {
      debugPrint('Could not sync app channel to native controls: $error');
    }
    if (!isRussiaChannel) {
      try {
        await _controller.syncMembershipExpiry(null);
        if (mounted) setState(() => _membershipIsolationReady = true);
      } catch (error) {
        debugPrint('Could not clear Russia membership on GP channel: $error');
      }
    }
    try {
      await _controller.initialize().timeout(const Duration(seconds: 15));
    } catch (error) {
      debugPrint('VPN initialization failed: $error');
    }
    if (isRussiaChannel) unawaited(_initializeRussiaPaymentsSafely());
  }

  Future<void> _initializeRussiaPaymentsSafely() async {
    try {
      await _initializeRussiaPayments();
    } catch (error) {
      debugPrint('Russia payments initialization failed: $error');
    }
  }

  Future<void> _initializeRussiaPayments() async {
    if (!isRussiaChannel || _russiaPayments != null) return;
    final andId = await _api.getAndId();
    if (!mounted) return;
    _russiaPayments = RussiaPayments(
      andId: () => andId,
      appVersion: '1.0.0',
      packageName: 'com.avenlira.network.vpn',
    );
    setState(() {});
    unawaited(_refreshRussiaEntitlementInBackground());
  }

  Future<void> _refreshRussiaEntitlementInBackground() async {
    try {
      await _refreshRussiaEntitlement();
    } catch (error) {
      debugPrint('Background Russia entitlement refresh failed: $error');
    }
  }

  Future<void> _refreshRussiaEntitlement() async {
    if (!isRussiaChannel) return;
    if (_russiaPayments == null) await _initializeRussiaPayments();
    final payments = _russiaPayments;
    if (payments == null) {
      throw StateError('Не удалось инициализировать оплату.');
    }
    final previous = _entitlementSerial;
    final completer = Completer<void>();
    _entitlementSerial = completer.future;
    await previous;
    try {
      final entitlement = await payments.fetchEntitlement(channel: 'rustore');
      if (!mounted) return;
      final remaining = entitlement.vipRemainingSeconds;
      final revision = 'ru-${entitlement.vip}-${entitlement.expireAt}';
      final localExpiry = entitlement.hasVip
          ? DateTime.now().add(Duration(seconds: remaining))
          : null;
      await _controller.syncMembershipExpiry(
        localExpiry?.millisecondsSinceEpoch,
      );
      if (!mounted) return;
      _membership.value = VerifiedMembershipContext(
        revision: revision,
        expiresAt: localExpiry,
        isVerified: true,
      );
      _entitlementTimer?.cancel();
      if (localExpiry != null) {
        final wait = localExpiry.difference(DateTime.now());
        _entitlementTimer = Timer(wait.isNegative ? Duration.zero : wait, () {
          if (!mounted) return;
          _membership.value = VerifiedMembershipContext(
            revision: '$revision-expired',
            expiresAt: localExpiry,
            isVerified: true,
          );
          unawaited(_refreshRussiaEntitlementInBackground());
        });
      }
      if (mounted) setState(() {});
    } catch (error) {
      debugPrint('Russia entitlement refresh failed: $error');
      rethrow;
    } finally {
      completer.complete();
    }
  }
}

class _RuntimeHome extends StatefulWidget {
  const _RuntimeHome({
    required this.controller,
    required this.ads,
    required this.clock,
    required this.onLocaleChanged,
    required this.themeMode,
    required this.onThemeChanged,
    required this.isRussiaChannel,
    required this.russiaPayments,
    required this.refreshRussiaEntitlement,
    required this.membershipIsolationReady,
  });

  final AppController controller;
  final ReferenceAds ads;
  final Duration Function() clock;
  final ValueChanged<Locale?> onLocaleChanged;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final bool isRussiaChannel;
  final RussiaPayments? russiaPayments;
  final Future<void> Function() refreshRussiaEntitlement;
  final bool membershipIsolationReady;

  @override
  State<_RuntimeHome> createState() => _RuntimeHomeState();
}

class _RuntimeHomeState extends State<_RuntimeHome>
    with WidgetsBindingObserver {
  final GlobalKey<_FusvobAppState> _appKey = GlobalKey<_FusvobAppState>();
  bool _showSplash = true;
  bool _splashFading = false;
  bool _assetsPrecached = false;
  bool _externalFlowActive = false;
  bool _externalFlowAtBackground = false;
  Duration? _backgroundStartedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _backgroundStartedAt ??= widget.clock();
      _externalFlowAtBackground =
          _externalFlowAtBackground ||
          _externalFlowActive ||
          widget.ads.isShowing;
      return;
    }
    if (state != AppLifecycleState.resumed || _backgroundStartedAt == null) {
      return;
    }
    final wasLongBackground =
        widget.clock() - _backgroundStartedAt! >= const Duration(seconds: 30);
    final wasExternalFlow = _externalFlowAtBackground;
    final wasNativeAdFlow = ReferenceAds.consumeNativeExternalFlow();
    _backgroundStartedAt = null;
    _externalFlowAtBackground = false;
    if (!wasLongBackground ||
        _showSplash ||
        wasExternalFlow ||
        wasNativeAdFlow ||
        widget.ads.isShowing) {
      return;
    }
    _appKey.currentState?._finishWarmSplash();
    setState(() {
      _showSplash = true;
      _splashFading = false;
    });
  }

  void _setExternalFlowActive(bool active) {
    _externalFlowActive = active;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_assetsPrecached) return;
    _assetsPrecached = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final asset in const [
        'assets/branding/reference/original-vpn-globe.webp',
        'assets/branding/reference/setting-pro.webp',
        'assets/branding/reference/icon_dialog_connect.png',
        'assets/branding/reference/icon_setting.webp',
        'assets/branding/reference/bg_home_share.png',
        'assets/branding/reference/icon_finger.webp',
      ]) {
        unawaited(precacheImage(AssetImage(asset), context).catchError((_) {}));
      }
    });
  }

  void _beginSplashFade() {
    if (!_showSplash || _splashFading) return;
    setState(() => _splashFading = true);
  }

  void _finishSplashFade() {
    if (!_showSplash || !_splashFading) return;
    setState(() {
      _showSplash = false;
    });
    // The route was reset underneath the opaque splash as soon as the warm
    // startup began; revealing it here must not trigger another route change.
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) => Stack(
      fit: StackFit.expand,
      children: [
        FusvobApp(
          key: _appKey,
          nodes: widget.controller.nodes,
          isConnected: widget.controller.isConnected,
          isConnecting: widget.controller.isConnecting,
          connecting: widget.controller.connecting,
          hasMembership: widget.controller.hasMembership,
          loading: widget.controller.loading,
          telegramUrl: widget.controller.telegramUrl,
          connectionElapsed: widget.controller.connectionElapsed,
          dailyFreeTimeRemaining: widget.controller.dailyFreeTimeRemaining,
          getDailyFreeTimeRemaining: () =>
              widget.controller.dailyFreeTimeRemaining,
          selectedNode: _displayNodeLabel(
            widget.controller.nodes,
            widget.controller.selectedNodeHost,
            widget.controller.selectedNode,
          ),
          selectedNodeHost: widget.controller.selectedNodeHost,
          onConnect: widget.controller.connect,
          onDisconnect: widget.controller.disconnect,
          onDisconnectForSwitch: widget.controller.disconnectAndReport,
          onPickNode: widget.controller.selectNode,
          activeNodeHost: widget.controller.activeNodeHost,
          selectingProId: widget.controller.selectingProId,
          proRefreshStatus: widget.controller.proRefreshStatus,
          onPickPro: widget.controller.selectPro,
          onRefresh: widget.controller.refreshDirectory,
          onRestore: widget.controller.restorePurchases,
          ads: widget.ads,
          onExternalFlowChanged: _setExternalFlowActive,
          isRussiaChannel: widget.isRussiaChannel,
          russiaPayments: widget.russiaPayments,
          refreshRussiaEntitlement: widget.refreshRussiaEntitlement,
          configReady:
              widget.controller.configReady &&
              (widget.isRussiaChannel || widget.membershipIsolationReady),
          message:
              widget.controller.message ??
              (!widget.isRussiaChannel && !widget.membershipIsolationReady
                  ? 'Membership state could not be isolated. Restart the app.'
                  : null),
          onLocaleChanged: widget.onLocaleChanged,
          themeMode: widget.themeMode,
          onThemeChanged: widget.onThemeChanged,
        ),
        if (_showSplash)
          AnimatedOpacity(
            opacity: _splashFading ? 0 : 1,
            duration: _splashFadeDuration,
            onEnd: _finishSplashFade,
            child: IgnorePointer(
              ignoring: _splashFading,
              child: _SplashScreen(onReadyToFade: _beginSplashFade),
            ),
          ),
      ],
    ),
  );
}

class _SplashScreen extends StatefulWidget {
  const _SplashScreen({required this.onReadyToFade});

  final VoidCallback onReadyToFade;

  @override
  State<_SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<_SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _androidUi ? 2200 : 1800),
  );
  Timer? _fadeTimer;

  @override
  void initState() {
    super.initState();
    if (_androidUi) {
      _animation.repeat();
    } else {
      _animation.forward();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _fadeTimer = Timer(_splashFadeDelay, () {
        if (!mounted) return;
        _animation.stop();
        widget.onReadyToFade();
      });
    });
  }

  @override
  void dispose() {
    _fadeTimer?.cancel();
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: colors.page,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final logoSize = constraints.maxWidth.clamp(0.0, 120.0);
            const label = 'Avenlira VPN';
            final labelStyle = TextStyle(
              color: colors.ink,
              fontSize: _androidUi ? 24 : 16,
              height: 1.2,
              fontWeight: _androidUi ? FontWeight.w700 : FontWeight.w400,
            );
            final labelLayout = TextPainter(
              text: TextSpan(text: label, style: labelStyle),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              maxLines: 1,
            )..layout();
            final labelWidth = labelLayout.width > constraints.maxWidth
                ? constraints.maxWidth
                : labelLayout.width;
            return Align(
              alignment: _androidUi
                  ? Alignment.center
                  : const Alignment(0, -0.2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    'assets/branding/reference/fusvob-logo.png',
                    width: logoSize,
                    height: logoSize,
                  ),
                  SizedBox(height: _androidUi ? 22 : 10),
                  AnimatedBuilder(
                    animation: _animation,
                    builder: (context, _) {
                      final typingProgress = _androidUi
                          ? (_animation.value / .4).clamp(0.0, 1.0)
                          : _animation.value.clamp(0.0, 1.0);
                      final count = (label.length * typingProgress)
                          .ceil()
                          .clamp(0, label.length);
                      return SizedBox(
                        width: labelWidth,
                        height: labelLayout.height,
                        child: FittedBox(
                          alignment: Alignment.centerLeft,
                          fit: BoxFit.scaleDown,
                          child: SizedBox(
                            width: labelLayout.width,
                            height: labelLayout.height,
                            child: Stack(
                              alignment: Alignment.centerLeft,
                              children: [
                                ExcludeSemantics(
                                  child: Opacity(
                                    opacity: 0,
                                    child: Text(
                                      label,
                                      maxLines: 1,
                                      softWrap: false,
                                      style: labelStyle,
                                    ),
                                  ),
                                ),
                                Text(
                                  label.substring(0, count),
                                  maxLines: 1,
                                  softWrap: false,
                                  style: labelStyle,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class FusvobApp extends StatefulWidget {
  const FusvobApp({
    super.key,
    required this.nodes,
    required this.isConnected,
    required this.isConnecting,
    required this.connecting,
    this.hasMembership = false,
    required this.configReady,
    required this.loading,
    required this.connectionElapsed,
    this.dailyFreeTimeRemaining = const Duration(hours: 8),
    this.getDailyFreeTimeRemaining,
    required this.selectedNode,
    required this.selectedNodeHost,
    this.activeNodeHost,
    required this.onConnect,
    required this.onDisconnect,
    this.onDisconnectForSwitch,
    required this.onPickNode,
    required this.onRefresh,
    required this.onRestore,
    this.onExternalFlowChanged,
    this.onLocaleChanged,
    this.themeMode = ThemeMode.dark,
    this.onThemeChanged,
    this.message,
    this.selectingProId,
    this.proRefreshStatus = '',
    this.onPickPro,
    this.telegramUrl,
    this.ads,
    this.isRussiaChannel = false,
    this.russiaPayments,
    this.refreshRussiaEntitlement,
  });

  final List<VpnNode> nodes;
  final bool isConnected, isConnecting, connecting, configReady, loading;
  final bool hasMembership;
  final String? message;
  final String? selectingProId;
  final String proRefreshStatus;
  final Future<ProSelectionResult> Function(VpnNode preview)? onPickPro;
  final String? telegramUrl;
  final ReferenceAds? ads;
  final bool isRussiaChannel;
  final RussiaPayments? russiaPayments;
  final Future<void> Function()? refreshRussiaEntitlement;
  final Duration connectionElapsed;
  final Duration dailyFreeTimeRemaining;
  final Duration Function()? getDailyFreeTimeRemaining;
  final String selectedNode, selectedNodeHost;
  final String? activeNodeHost;
  final Future<void> Function() onConnect, onDisconnect, onRefresh, onRestore;
  final Future<bool> Function()? onDisconnectForSwitch;
  final Future<void> Function(String host) onPickNode;
  final ValueChanged<bool>? onExternalFlowChanged;
  final ValueChanged<Locale?>? onLocaleChanged;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode>? onThemeChanged;

  @override
  State<FusvobApp> createState() => _FusvobAppState();
}

class _FusvobAppState extends State<FusvobApp> with WidgetsBindingObserver {
  static const _firstFreeConnectStartedKey = 'first_free_connect_started_v1';
  static const _everConnectedKey = 'vpn_ever_connected_v1';
  final Color _accent = _indigo;
  late ThemeMode _themeMode = widget.themeMode;
  String _screen = 'home';
  final List<String> _screenHistory = <String>[];
  bool _routeIsPop = false;
  bool _feedbackSubmitting = false;
  final PageStorageBucket _pageStorageBucket = PageStorageBucket();
  final GlobalKey<SupportCenterPageState> _supportCenterKey =
      GlobalKey<SupportCenterPageState>();
  String _plan = 'Weekly';
  String _language = 'Follow system';
  String _region = 'Automatic';
  bool _connectFlowActive = false;
  bool _disconnectFlowActive = false;
  bool _firstFreeConnectStarted = false;
  bool _everConnected = false;
  RussiaSupportOrderDraft? _supportOrderDraft;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.isConnected) _recordSuccessfulConnection();
    _readTheme();
    _readEverConnected();
    _readFirstFreeConnectState();
    _syncSystemUi();
  }

  Future<void> _readEverConnected() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted &&
        !_everConnected &&
        (prefs.getBool(_everConnectedKey) ?? false)) {
      setState(() => _everConnected = true);
    }
  }

  void _recordSuccessfulConnection() {
    if (_everConnected) return;
    _everConnected = true;
    unawaited(_persistEverConnected());
  }

  Future<void> _persistEverConnected() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_everConnectedKey, true);
  }

  Future<void> _readFirstFreeConnectState() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _firstFreeConnectStarted =
            prefs.getBool(_firstFreeConnectStartedKey) ?? false;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _syncSystemUi();
  }

  bool _hasColoredSystemHeader(String screen) => const {
    'servers',
    'settings',
    'language',
    'region',
    'help',
    'support',
    'feedback',
    'pro',
    'connected',
  }.contains(screen);

  void _syncSystemUi() {
    final coloredHeader = _hasColoredSystemHeader(_screen);
    final darkMode = _themeMode == ThemeMode.dark;
    final lightIcons = coloredHeader || darkMode;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        // The route paints its own inset background; transparent bars let it
        // continue behind both system bars in edge-to-edge mode.
        statusBarColor: Colors.transparent,
        statusBarBrightness: lightIcons ? Brightness.dark : Brightness.light,
        statusBarIconBrightness: lightIcons
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: darkMode
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarDividerColor: Colors.transparent,
        systemStatusBarContrastEnforced: false,
        systemNavigationBarContrastEnforced: false,
      ),
    );
  }

  void _restoreSystemUiAfterFrame() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncSystemUi();
    });
  }

  Future<void> _readTheme() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      final language = widget.isRussiaChannel
          ? 'Русский'
          : (prefs.getString('ui_language') ?? 'Follow system');
      final region = prefs.getString('ui_region') ?? 'Automatic';
      setState(() {
        _language = language;
        _region = region;
      });
    }
  }

  @override
  void didUpdateWidget(covariant FusvobApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.themeMode != oldWidget.themeMode) {
      _themeMode = widget.themeMode;
      _syncSystemUi();
    }
    if (widget.isConnected && !oldWidget.isConnected) {
      _recordSuccessfulConnection();
      _screenHistory.add(_screen);
      _routeIsPop = false;
      setState(() => _screen = 'connected');
      _syncSystemUi();
      final ad = widget.ads;
      if (ad != null) {
        unawaited(
          ad
              .show(ReferenceAdScene.connectSuccess)
              .whenComplete(_restoreSystemUiAfterFrame),
        );
      }
    }
  }

  void _toast(String text) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(_uiText(context, text))));

  void _finishWarmSplash() {
    if (!mounted) return;
    _screenHistory.clear();
    _routeIsPop = true;
    setState(() => _screen = 'home');
    _syncSystemUi();
  }

  Future<void> _share() async {
    widget.onExternalFlowChanged?.call(true);
    try {
      const storePackage = String.fromEnvironment(
        'STORE_PACKAGE',
        defaultValue: 'com.avenlira.network.vpn',
      );
      const appStoreUrl = String.fromEnvironment('APP_STORE_URL');
      final url = _androidUi
          ? 'https://play.google.com/store/apps/details?id=$storePackage'
          : appStoreUrl;
      if (url.isEmpty) {
        _toast(_uiText(context, 'App Store listing is not configured.'));
      } else {
        await SharePlus.instance.share(
          ShareParams(text: 'Try Avenlira VPN: $url'),
        );
      }
    } finally {
      widget.onExternalFlowChanged?.call(false);
      _restoreSystemUiAfterFrame();
    }
  }

  Future<void> _runExternalFlow(Future<void> Function() action) async {
    widget.onExternalFlowChanged?.call(true);
    try {
      await action();
    } finally {
      widget.onExternalFlowChanged?.call(false);
      _restoreSystemUiAfterFrame();
    }
  }

  Future<void> _openTelegram(String? url) async {
    if (url == null) {
      _toast(_uiText(context, 'Telegram support is not configured.'));
      return;
    }
    await _runExternalFlow(() async {
      try {
        final opened = await launchUrl(
          Uri.parse(url),
          mode: LaunchMode.externalApplication,
        );
        if (!opened && mounted) {
          _toast(_uiText(context, 'Could not open Telegram.'));
        }
      } catch (_) {
        if (mounted) _toast(_uiText(context, 'Could not open Telegram.'));
      }
    });
  }

  void _push(String screen) {
    if (screen == _screen) return;
    _screenHistory.add(_screen);
    _routeIsPop = false;
    setState(() => _screen = screen);
    _syncSystemUi();
  }

  void _popRoute() {
    if (_screen == 'home' || (_screen == 'feedback' && _feedbackSubmitting)) {
      return;
    }
    final previous = _screenHistory.isNotEmpty
        ? _screenHistory.removeLast()
        : 'home';
    _routeIsPop = true;
    setState(() => _screen = previous);
    _syncSystemUi();
  }

  Future<void> _returnHome({ReferenceAdScene? scene}) async {
    Future<void> action() async {
      _screenHistory.clear();
      _popRoute();
    }

    final ads = widget.ads;
    if (scene != null && ads != null) {
      await ads.run(scene, action);
    } else {
      await action();
    }
    _restoreSystemUiAfterFrame();
  }

  void _handleSystemBack() {
    if (_screen == 'feedback' && _feedbackSubmitting) return;
    if (_screen == 'support' &&
        (_supportCenterKey.currentState?.handleBack() ?? false)) {
      return;
    }
    if (_screen == 'connected') {
      unawaited(_returnHome(scene: ReferenceAdScene.reportBack));
    } else if (_screen == 'pro') {
      unawaited(_returnHome(scene: ReferenceAdScene.subscribeBack));
    } else if (const {
      'language',
      'region',
      'help',
      'support',
      'feedback',
    }.contains(_screen)) {
      if (_screen == 'support') _supportOrderDraft = null;
      _popRoute();
    } else {
      _popRoute();
    }
  }

  void _openSupport({RussiaSupportOrderDraft? order}) {
    _supportOrderDraft = order;
    _push('support');
  }

  @override
  Widget build(BuildContext context) {
    Widget page;
    switch (_screen) {
      case 'servers':
        page = _ServersPage(
          app: widget,
          accent: _accent,
          onPro: () => _push('pro'),
          onDone: _popRoute,
        );
      case 'settings':
        page = _SettingsPage(
          accent: _accent,
          language: _language,
          isRussiaChannel: widget.isRussiaChannel,
          onBack: _popRoute,
          onTheme: _chooseTheme,
          onLanguage: () {
            if (!widget.isRussiaChannel) _push('language');
          },
          onRegion: () => _push('region'),
          onPro: () => _push('pro'),
          onOrders: () => _push('orders'),
          onShare: _share,
          onHelp: () => _push('help'),
          onSupport: () => _openSupport(),
          telegramAvailable: true,
          onTelegram: () => _openTelegram('https://t.me/ageisSuperNode'),
          onFeedback: () => _push('feedback'),
          onRate: _rateUs,
          onTerms: () => _openLegal(_termsOfUseUrl, 'Terms of Service'),
          onPrivacy: () => _openLegal(_privacyPolicyUrl, 'Privacy policy'),
          onBypass: () => _push('bypass'),
        );
      case 'language':
        if (widget.isRussiaChannel) {
          page = const SizedBox.shrink();
          break;
        }
        page = _ChoicePage(
          title: 'Language',
          accent: _accent,
          selected: _language,
          rows: const [
            ('🌐', 'Follow system'),
            ('🇺🇸', 'English (US)'),
            ('🇫🇷', 'Français'),
            ('🇩🇪', 'Deutsch'),
            ('🇮🇹', 'Italiano'),
            ('🇷🇺', 'Русский'),
            ('🇲🇲', 'မြန်မာ'),
            ('🇮🇷', 'فارسی'),
            ('🇸🇦', 'العربية'),
            ('🇵🇹', 'Português'),
            ('🇪🇸', 'Español'),
            ('🇹🇼', '繁體中文'),
          ],
          onSelect: (value) async {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('ui_language', value);
            widget.onLocaleChanged?.call(_localeForLanguage(value));
            if (mounted) setState(() => _language = value);
          },
          onBack: _popRoute,
        );
      case 'region':
        page = _ChoicePage(
          title: 'Service Region',
          accent: _accent,
          selected: _region,
          rows: const [('🌐', 'Automatic')],
          onSelect: (value) async {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('ui_region', value);
            if (mounted) setState(() => _region = value);
          },
          onBack: _popRoute,
        );
      case 'bypass':
        page = AppBypassPage(
          onBack: _popRoute,
          accent: _accent,
          text: (value) => _uiText(context, value),
        );
      case 'pro':
        page = widget.isRussiaChannel
            ? RussiaMembershipPage(
                payments: widget.russiaPayments,
                hasMembership: widget.hasMembership,
                onBack: () =>
                    _returnHome(scene: ReferenceAdScene.subscribeBack),
                onOrders: () => _push('orders'),
                onPrivacy: () =>
                    _openLegal(_privacyPolicyUrl, 'Privacy policy'),
                onTerms: () => _openLegal(_termsOfUseUrl, 'Terms of Service'),
                onRefreshEntitlement:
                    widget.refreshRussiaEntitlement ?? () async {},
                onExternalFlowChanged: widget.onExternalFlowChanged,
              )
            : _ProPage(
                accent: _accent,
                plan: _plan,
                onPlan: (v) => setState(() => _plan = v),
                onBack: () =>
                    _returnHome(scene: ReferenceAdScene.subscribeBack),
                onRestore: () => _runExternalFlow(widget.onRestore),
                onUnavailable: _toast,
                onPrivacy: () =>
                    _openLegal(_privacyPolicyUrl, 'Privacy policy'),
                onTerms: () => _openLegal(_termsOfUseUrl, 'Terms of Service'),
              );
      case 'orders':
        page = widget.isRussiaChannel
            ? RussiaOrdersPage(
                payments: widget.russiaPayments,
                onBack: _popRoute,
                onCreateTicket: (order) {
                  _openSupport(order: order);
                },
              )
            : _ProPage(
                accent: _accent,
                plan: _plan,
                onPlan: (v) => setState(() => _plan = v),
                onBack: _popRoute,
                onRestore: () => _runExternalFlow(widget.onRestore),
                onUnavailable: _toast,
                onPrivacy: () =>
                    _openLegal(_privacyPolicyUrl, 'Privacy policy'),
                onTerms: () => _openLegal(_termsOfUseUrl, 'Terms of Service'),
              );
      case 'help':
        page = _HelpPage(
          accent: _accent,
          onBack: _popRoute,
          onFeedback: () => _push('feedback'),
        );
      case 'support':
        page = SupportCenterPage(
          key: _supportCenterKey,
          onBack: () {
            _supportOrderDraft = null;
            _popRoute();
          },
          accent: _accent,
          locale: Localizations.localeOf(context).toLanguageTag(),
          onOpenNodes: () => _push('servers'),
          onOpenOrders: () => _push('orders'),
          initialOrder: _supportOrderDraft,
        );
      case 'feedback':
        page = _FeedbackPage(
          accent: _accent,
          onBack: _popRoute,
          onSubmittingChanged: (value) {
            if (_feedbackSubmitting == value || !mounted) return;
            setState(() => _feedbackSubmitting = value);
          },
          onExternalFlow: (active) =>
              widget.onExternalFlowChanged?.call(active),
          onSubmit: (category, email, message, attachments) async {
            final prefs = await SharedPreferences.getInstance();
            final drafts = prefs.getStringList('feedback_drafts') ?? <String>[];
            final dir = await getApplicationSupportDirectory();
            final savedAttachments = <String>[];
            for (var i = 0; i < attachments.length; i++) {
              final source = File(attachments[i]);
              if (!await source.exists()) continue;
              final name = source.uri.pathSegments.isEmpty
                  ? 'attachment-$i.jpg'
                  : source.uri.pathSegments.last;
              final target = File(
                '${dir.path}/feedback-${DateTime.now().microsecondsSinceEpoch}-$i-$name',
              );
              await source.copy(target.path);
              savedAttachments.add(target.path);
            }
            final draft = <String, Object>{
              'category': category,
              'email': email,
              'message': message,
              'attachments': savedAttachments,
              'createdAt': DateTime.now().toUtc().toIso8601String(),
              'status': 'pending',
            };
            drafts.add(jsonEncode(draft));
            await prefs.setStringList('feedback_drafts', drafts);
            const endpoint = String.fromEnvironment('FEEDBACK_ENDPOINT');
            if (endpoint.isNotEmpty) {
              try {
                final imageDatas = <String>[];
                for (final path in savedAttachments) {
                  imageDatas.add(base64Encode(await File(path).readAsBytes()));
                }
                final response = await http
                    .post(
                      Uri.parse(endpoint),
                      headers: const {'Content-Type': 'application/json'},
                      body: jsonEncode({
                        'problemType': category,
                        'contact': email,
                        'problem': message,
                        'imageDatas': imageDatas,
                      }),
                    )
                    .timeout(const Duration(seconds: 25));
                if (response.statusCode >= 200 && response.statusCode < 300) {
                  draft['status'] = 'sent';
                  drafts[drafts.length - 1] = jsonEncode(draft);
                  await prefs.setStringList('feedback_drafts', drafts);
                  _toast('Feedback sent.');
                  return;
                }
              } catch (_) {}
              _toast(
                'Could not send feedback. A retryable draft was saved on this device.',
              );
              return;
            }
            draft['status'] = 'pending_no_endpoint';
            drafts[drafts.length - 1] = jsonEncode(draft);
            await prefs.setStringList('feedback_drafts', drafts);
            _toast(
              'Saved on this device. No feedback service is configured, so it has not been sent.',
            );
          },
        );
      case 'connected':
        page = widget.isConnected
            ? _ConnectedPage(
                accent: _accent,
                nodeName: widget.selectedNode,
                elapsed: widget.dailyFreeTimeRemaining,
                onBack: () => _returnHome(scene: ReferenceAdScene.reportBack),
                onShare: _share,
                onDisconnect: _toggleConnection,
              )
            : _HomePage(
                app: widget,
                accent: _accent,
                everConnected: _everConnected,
                onServers: () => _push('servers'),
                onSettings: () => _push('settings'),
                onPro: () => _push('pro'),
                onToggle: _toggleConnection,
                onRefresh: widget.onRefresh,
                onShare: _share,
              );
      default:
        page = _HomePage(
          app: widget,
          accent: _accent,
          everConnected: _everConnected,
          onServers: () => _push('servers'),
          onSettings: () => _push('settings'),
          onPro: () => _push('pro'),
          onToggle: _toggleConnection,
          onRefresh: widget.onRefresh,
          onShare: _share,
        );
    }
    final darkMode = _themeMode == ThemeMode.dark;
    final coloredHeader = _hasColoredSystemHeader(_screen);
    final lightSystemIcons = coloredHeader || darkMode;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarBrightness: lightSystemIcons
            ? Brightness.dark
            : Brightness.light,
        statusBarIconBrightness: lightSystemIcons
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: darkMode
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarDividerColor: Colors.transparent,
        systemStatusBarContrastEnforced: false,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Theme(
        data: Theme.of(context).copyWith(
          colorScheme: Theme.of(context).colorScheme.copyWith(
            primary: _indigo,
            secondary: _cyan,
            tertiary: AppPalette.ice,
          ),
        ),
        child: PopScope<Object?>(
          canPop: _screen == 'home',
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop && _screen != 'home') _handleSystemBack();
          },
          child: PageStorage(
            bucket: _pageStorageBucket,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 348),
              reverseDuration: const Duration(milliseconds: 338),
              transitionBuilder: (child, animation) {
                return AnimatedBuilder(
                  animation: animation,
                  child: child,
                  builder: (context, child) {
                    final isReversing =
                        animation.status == AnimationStatus.reverse;
                    final progress =
                        (isReversing ? Curves.easeInCubic : Curves.easeOutCubic)
                            .transform(animation.value);
                    final direction = isReversing
                        ? (_routeIsPop ? 1.0 : -1.0)
                        : (_routeIsPop ? -1.0 : 1.0);
                    return FractionalTranslation(
                      translation: Offset(direction * (1 - progress), 0),
                      child: child,
                    );
                  },
                );
              },
              child: KeyedSubtree(key: ValueKey(_screen), child: page),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _toggleConnection() async {
    if (widget.isConnected || widget.isConnecting || widget.connecting) {
      if (_disconnectFlowActive) return;
      _disconnectFlowActive = true;
      final connectFlowAlreadyActive = _connectFlowActive;
      if (!connectFlowAlreadyActive) {
        widget.onExternalFlowChanged?.call(true);
      }
      try {
        await widget.onDisconnect();
      } finally {
        _disconnectFlowActive = false;
        if (!connectFlowAlreadyActive || !_connectFlowActive) {
          widget.onExternalFlowChanged?.call(false);
        }
        _restoreSystemUiAfterFrame();
      }
      return;
    }
    if (_connectFlowActive) return;
    _connectFlowActive = true;
    widget.onExternalFlowChanged?.call(true);
    try {
      if (widget.isConnected || widget.isConnecting || widget.connecting) {
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final firstFreeConnectStarted =
          _firstFreeConnectStarted ||
          (prefs.getBool(_firstFreeConnectStartedKey) ?? false);
      if (!widget.hasMembership &&
          widget.dailyFreeTimeRemaining <= Duration.zero) {
        _push('pro');
        return;
      }
      if (!widget.hasMembership && !firstFreeConnectStarted) {
        final choice = await showReferenceConnectOffer(context);
        if (!mounted || choice == null) return;
        if (choice == ReferenceConnectOfferChoice.premium) {
          _push('pro');
          return;
        }
        if (widget.isConnected || widget.isConnecting || widget.connecting) {
          return;
        }
        if (widget.hasMembership) {
          await _connectAfterFreeAd();
          return;
        }
        if (widget.dailyFreeTimeRemaining <= Duration.zero) {
          _push('pro');
          return;
        }
        if (!widget.configReady) {
          _toast(
            widget.message ??
                'VPN service is unavailable. Refresh the server list and try again.',
          );
          await widget.onRefresh();
          return;
        }
        final ads = widget.ads;
        if (ads == null) {
          await _connectAfterFreeAd(markFirstFreeConnect: true);
        } else {
          await ads.run(
            ReferenceAdScene.connect,
            () => _connectAfterFreeAd(markFirstFreeConnect: true),
          );
        }
        return;
      }
      if (!widget.configReady) {
        _toast(
          widget.message ??
              'VPN service is unavailable. Refresh the server list and try again.',
        );
        await widget.onRefresh();
      } else {
        await widget.onConnect();
        _routeToProIfFreeTimeExpired();
      }
    } finally {
      _connectFlowActive = false;
      widget.onExternalFlowChanged?.call(false);
      _restoreSystemUiAfterFrame();
    }
  }

  Future<void> _connectAfterFreeAd({bool markFirstFreeConnect = false}) async {
    if (!mounted ||
        widget.isConnected ||
        widget.isConnecting ||
        widget.connecting) {
      return;
    }
    if (!widget.hasMembership &&
        widget.dailyFreeTimeRemaining <= Duration.zero) {
      _push('pro');
      return;
    }
    if (!widget.configReady) {
      _toast(
        widget.message ??
            'VPN service is unavailable. Refresh the server list and try again.',
      );
      await widget.onRefresh();
      return;
    }
    if (markFirstFreeConnect && !widget.hasMembership) {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted ||
          widget.isConnected ||
          widget.isConnecting ||
          widget.connecting ||
          widget.hasMembership ||
          !widget.configReady) {
        return;
      }
      if (widget.dailyFreeTimeRemaining <= Duration.zero) {
        _push('pro');
        return;
      }
      if (!await prefs.setBool(_firstFreeConnectStartedKey, true)) {
        _toast('Could not save your connection choice. Please try again.');
        return;
      }
      if (!mounted) {
        await prefs.remove(_firstFreeConnectStartedKey);
        return;
      }
      setState(() => _firstFreeConnectStarted = true);
      if (widget.isConnected ||
          widget.isConnecting ||
          widget.connecting ||
          !widget.configReady) {
        await prefs.remove(_firstFreeConnectStartedKey);
        if (mounted) setState(() => _firstFreeConnectStarted = false);
        return;
      }
      if (!widget.hasMembership &&
          widget.dailyFreeTimeRemaining <= Duration.zero) {
        await prefs.remove(_firstFreeConnectStartedKey);
        if (mounted) {
          setState(() => _firstFreeConnectStarted = false);
          _push('pro');
        }
        return;
      }
    }
    await widget.onConnect();
    _routeToProIfFreeTimeExpired();
  }

  void _routeToProIfFreeTimeExpired() {
    if (!mounted ||
        widget.hasMembership ||
        widget.isConnected ||
        widget.isConnecting ||
        widget.connecting) {
      return;
    }
    final remaining =
        widget.getDailyFreeTimeRemaining?.call() ??
        widget.dailyFreeTimeRemaining;
    if (remaining <= Duration.zero) _push('pro');
  }

  Future<void> _chooseTheme() async {
    var selected = _themeMode;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.of(sheetContext).border,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                _uiText(sheetContext, 'Theme'),
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              for (final mode in [ThemeMode.light, ThemeMode.dark])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  onTap: () {
                    selected = mode;
                    widget.onThemeChanged?.call(mode);
                    setState(() => _themeMode = mode);
                    _syncSystemUi();
                    Navigator.pop(sheetContext);
                  },
                  leading: Icon(
                    mode == ThemeMode.light
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                    color: AppColors.of(sheetContext).icon,
                  ),
                  title: Text(
                    _uiText(
                      sheetContext,
                      mode == ThemeMode.light ? 'Light' : 'Dark',
                    ),
                  ),
                  trailing: selected == mode
                      ? Icon(
                          Icons.check_circle,
                          color: AppColors.of(sheetContext).accent,
                        )
                      : Icon(
                          Icons.circle_outlined,
                          color: AppColors.of(sheetContext).muted,
                        ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _rateUs() async {
    var stars = 0;
    final selected = await showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => Dialog(
          backgroundColor: AppColors.of(dialogContext).surface,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 28,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 304),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _uiText(context, 'Enjoying Avenlira VPN?'),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: Color(0xff252a32),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _uiText(context, 'Tap a star to rate your experience.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 15,
                      color: Color(0xff748095),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var value = 1; value <= 5; value++)
                        SizedBox(
                          width: 42,
                          height: 38,
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 42,
                              height: 38,
                            ),
                            onPressed: () =>
                                setDialogState(() => stars = value),
                            icon: Icon(
                              value <= stars ? Icons.star : Icons.star_border,
                              color: const Color(0xffffbf29),
                              size: 32,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final buttonWidth = ((constraints.maxWidth - 12) / 2)
                          .clamp(88.0, 124.0);
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _RateDialogButton(
                            label: _uiText(context, 'Not now'),
                            filled: false,
                            width: buttonWidth,
                            onPressed: () => Navigator.pop(dialogContext),
                          ),
                          _RateDialogButton(
                            label: _uiText(context, 'Submit'),
                            filled: true,
                            width: buttonWidth,
                            onPressed: () =>
                                Navigator.pop(dialogContext, stars),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (selected == null) return;
    const storePackage = String.fromEnvironment(
      'STORE_PACKAGE',
      defaultValue: 'com.avenlira.network.vpn',
    );
    const appStoreUrl = String.fromEnvironment('APP_STORE_URL');
    final market = Uri.parse('market://details?id=$storePackage');
    final web = Uri.parse(
      'https://play.google.com/store/apps/details?id=$storePackage',
    );
    try {
      if (_androidUi &&
          await canLaunchUrl(market) &&
          await launchUrl(market, mode: LaunchMode.externalApplication)) {
        return;
      }
      if (_androidUi &&
          await launchUrl(web, mode: LaunchMode.externalApplication)) {
        return;
      }
      if (!_androidUi &&
          appStoreUrl.isNotEmpty &&
          await launchUrl(
            Uri.parse(appStoreUrl),
            mode: LaunchMode.externalApplication,
          )) {
        return;
      }
    } catch (_) {
      try {
        if (_androidUi &&
            await launchUrl(web, mode: LaunchMode.externalApplication)) {
          return;
        }
        if (!_androidUi &&
            appStoreUrl.isNotEmpty &&
            await launchUrl(
              Uri.parse(appStoreUrl),
              mode: LaunchMode.externalApplication,
            )) {
          return;
        }
      } catch (_) {}
    }
    _toast(
      _androidUi
          ? 'Could not open the app store listing.'
          : (appStoreUrl.isEmpty
                ? 'App Store listing is not configured.'
                : 'Could not open the app store listing.'),
    );
  }

  Future<void> _openLegal(String url, String title) async {
    if (url.trim().isEmpty) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(title),
          content: Text(
            _uiText(context, 'This page is currently unavailable.'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(_uiText(context, 'OK')),
            ),
          ],
        ),
      );
      return;
    }
    try {
      final opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.inAppBrowserView,
      );
      if (!opened) _toast('Could not open this page.');
    } catch (_) {
      _toast('Could not open this page.');
    }
  }
}

class _HomePage extends StatelessWidget {
  const _HomePage({
    required this.app,
    required this.accent,
    required this.everConnected,
    required this.onServers,
    required this.onSettings,
    required this.onPro,
    required this.onToggle,
    required this.onRefresh,
    required this.onShare,
  });
  final FusvobApp app;
  final Color accent;
  final bool everConnected;
  final VoidCallback onServers, onSettings, onPro;
  final Future<void> Function() onToggle, onRefresh;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: colors.page,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final compact = box.maxHeight < 690;
            final orbSize = _androidUi
                ? 238.0
                : (box.maxWidth * .50).clamp(174.0, 224.0);
            return Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(_androidUi ? 16 : 20, 8, 16, 0),
                  child: Row(
                    children: [
                      ClipOval(
                        child: Image.asset(
                          _androidUi
                              ? 'assets/branding/reference/original-vpn-globe.webp'
                              : 'assets/branding/reference/fusvob-logo.png',
                          width: 34,
                          height: 34,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          'Avenlira VPN',
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: TextStyle(
                            color: colors.ink,
                            fontSize: 18,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: onPro,
                        borderRadius: BorderRadius.circular(10),
                        child: _androidUi
                            ? Container(
                                width: 76,
                                height: 32,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.surfaceVariant,
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(color: colors.border),
                                ),
                                child: Row(
                                  children: [
                                    Image.asset(
                                      'assets/branding/reference/setting-pro.webp',
                                      width: 19,
                                      height: 22,
                                      fit: BoxFit.contain,
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          'PRO',
                                          style: TextStyle(
                                            color: colors.ink,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : Container(
                                height: 34,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 13,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.surfaceVariant,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: colors.border),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.workspace_premium,
                                      color: colors.ink,
                                      size: 18,
                                    ),
                                    SizedBox(width: 4),
                                    Text(
                                      'PRO',
                                      style: TextStyle(
                                        color: colors.ink,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                      const SizedBox(width: 6),
                      SizedBox.square(
                        dimension: 40,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                            width: 40,
                            height: 40,
                          ),
                          onPressed: onSettings,
                          icon: _androidUi
                              ? Image.asset(
                                  'assets/branding/reference/icon_setting.webp',
                                  width: 32,
                                  height: 32,
                                )
                              : Icon(Icons.settings, color: accent),
                          tooltip: _uiText(context, 'Settings'),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: _androidUi
                      ? 50.5
                      : compact
                      ? 18
                      : 34,
                ),
                Center(
                  child: Material(
                    color: _androidUi ? colors.surface : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      onTap: onServers,
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(
                        width: _androidUi ? 230 : null,
                        height: _androidUi ? 50 : 48,
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: _androidUi ? 12 : 14,
                          ),
                          child: Row(
                            mainAxisAlignment: _androidUi
                                ? MainAxisAlignment.start
                                : MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: _androidUi ? 34 : 28,
                                height: _androidUi ? 30 : 28,
                                child: Center(
                                  child: app.selectedNode == 'Auto select'
                                      ? Theme.of(context).brightness ==
                                                Brightness.dark
                                            ? Icon(
                                                Icons.public,
                                                color: colors.icon,
                                                size: 27,
                                              )
                                            : ClipOval(
                                                child: Image.asset(
                                                  'assets/branding/reference/original-vpn-globe.webp',
                                                  width: _androidUi ? 34 : 22,
                                                  height: _androidUi ? 30 : 22,
                                                  fit: BoxFit.cover,
                                                ),
                                              )
                                      : app.selectedNode.startsWith('Free Node')
                                      ? Image.asset(
                                          'assets/branding/reference/fusvob-logo.png',
                                          width: 25,
                                          height: 25,
                                        )
                                      : Text(
                                          _flagForLabel(app.selectedNode),
                                          style: const TextStyle(fontSize: 22),
                                        ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  app.selectedNode == 'Auto select'
                                      ? _uiText(context, 'Auto select')
                                      : app.selectedNode,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: colors.ink,
                                    fontSize: _androidUi ? 18 : 16,
                                    fontWeight: _androidUi
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ),
                              if (!_androidUi) const SizedBox(width: 7),
                              Icon(
                                Icons.chevron_right,
                                color: colors.muted,
                                size: 24,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, area) {
                      final compact = area.maxHeight < 440;
                      final topGap = compact
                          ? (area.maxHeight * .04).clamp(8.0, 18.0)
                          : _androidUi
                          ? (area.maxHeight * .08).clamp(18.0, 48.0)
                          : (area.maxHeight * .13).clamp(18.0, 76.0);
                      const statusGap = 14.0;
                      const countdownGap = 12.0;
                      const statusBlockHeight = 56.0;
                      final reservedHeight =
                          topGap +
                          statusGap +
                          statusBlockHeight +
                          countdownGap +
                          (_androidUi ? 0 : 14);
                      final responsiveOrbSize = compact
                          ? orbSize
                                .clamp(
                                  112.0,
                                  (area.maxHeight - reservedHeight).clamp(
                                    112.0,
                                    orbSize,
                                  ),
                                )
                                .toDouble()
                          : orbSize;
                      return SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: area.maxHeight,
                          ),
                          child: Column(
                            children: [
                              SizedBox(height: topGap),
                              _ConnectionButton(
                                size: responsiveOrbSize,
                                accent: accent,
                                connecting: app.connecting,
                                connected: app.isConnected,
                                isConnecting: app.isConnecting,
                                android: _androidUi,
                                onTap: onToggle,
                              ),
                              const SizedBox(height: statusGap),
                              _HomeConnectionStatusCard(
                                connected: app.isConnected,
                                connecting: app.connecting,
                                disconnecting:
                                    !app.isConnected &&
                                    app.isConnecting &&
                                    !app.connecting,
                                onTap: () => unawaited(onToggle()),
                                showHand: !everConnected,
                              ),
                              const SizedBox(height: countdownGap),
                              Text(
                                '${_uiText(context, 'Daily free time left ')}${_formatElapsed(app.dailyFreeTimeRemaining)}',
                                style: TextStyle(
                                  color:
                                      !app.hasMembership &&
                                          app.isConnected &&
                                          !app.isConnecting &&
                                          !app.connecting &&
                                          app.dailyFreeTimeRemaining >
                                              Duration.zero
                                      ? colors.success
                                      : colors.muted,
                                  fontSize: _androidUi ? 15 : 13,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                              if (app.message != null && !_androidUi)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: 8,
                                    left: 24,
                                    right: 24,
                                  ),
                                  child: Text(
                                    app.message!,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: _muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              if (!app.configReady &&
                                  !app.loading &&
                                  !_androidUi)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: TextButton.icon(
                                    onPressed: onRefresh,
                                    icon: const Icon(Icons.refresh, size: 16),
                                    label: Text(
                                      _uiText(context, 'Refresh servers'),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                if (_androidUi)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(27, 0, 27, 10),
                    child: _HomeShareBanner(
                      stage: app.connecting
                          ? 'connecting'
                          : app.isConnecting
                          ? 'disconnecting'
                          : app.isConnected
                          ? 'connected'
                          : 'disconnected',
                      showHand: everConnected,
                      onTap: onShare,
                    ),
                  )
                else
                  const SizedBox(height: 58),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _HomeConnectionStatusCard extends StatelessWidget {
  const _HomeConnectionStatusCard({
    required this.connected,
    required this.connecting,
    required this.disconnecting,
    required this.onTap,
    this.showHand = false,
  });

  final bool connected;
  final bool connecting;
  final bool disconnecting;
  final VoidCallback onTap;
  final bool showHand;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isPending = connecting || disconnecting;
    final highlighted = connected;
    final heading = connected
        ? 'VPN On'
        : connecting
        ? 'VPN Connecting'
        : disconnecting
        ? 'VPN Disconnecting'
        : 'VPN Off';
    final detail = connected
        ? 'Connected'
        : connecting
        ? 'Connecting'
        : disconnecting
        ? 'Disconnecting VPN…'
        : 'Not connected';

    final cardBackground = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xff202d39)
        : const Color(0xfff1f4f6);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260, minHeight: 56),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(34),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(34),
          child: AnimatedContainer(
            duration: MediaQuery.of(context).disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 220),
            key: const ValueKey('home-connection-status-card'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: highlighted || isPending ? null : cardBackground,
              gradient: highlighted
                  ? const LinearGradient(
                      colors: [Color(0xff197db5), Color(0xff27aab3)],
                    )
                  : null,
              borderRadius: BorderRadius.circular(34),
              border: highlighted
                  ? null
                  : Border.all(
                      color: isPending ? colors.accent : colors.border,
                      width: isPending ? 1.4 : 1,
                    ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 26,
                  height: 26,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Center(
                        child: Icon(
                          Icons.language,
                          size: 26,
                          color: highlighted ? Colors.white : colors.accent,
                        ),
                      ),
                      if (connected)
                        Positioned(
                          right: -1,
                          bottom: -1,
                          child: Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: colors.success,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: const Color(0xff27aab3),
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                      if (isPending)
                        Positioned.fill(
                          child: MediaQuery.of(context).disableAnimations
                              ? Container(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: colors.accent,
                                      width: 2,
                                    ),
                                  ),
                                )
                              : CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: colors.accent,
                                ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: KeyedSubtree(
                    key: const ValueKey('home-status-text'),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _uiText(context, heading),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: highlighted ? Colors.white : colors.ink,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _uiText(context, detail),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: highlighted
                                ? Colors.white.withValues(alpha: 0.9)
                                : colors.muted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ExcludeSemantics(
                  child: SizedBox(
                    key: const ValueKey('home-status-switch'),
                    width: 42,
                    height: 24,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(20),
                            child: Image.asset(
                              connected
                                  ? 'assets/branding/reference/vpn_turn_on.webp'
                                  : 'assets/branding/reference/vpn_turn_off.webp',
                              key: const ValueKey('home-status-switch-image'),
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                        if (showHand)
                          Positioned(
                            left: 42 * .305 - 32 * _tutorialHandTip.dx,
                            top: 24 * .5 - 32 * _tutorialHandTip.dy,
                            width: 32,
                            height: 32,
                            child: const IgnorePointer(
                              child: ExcludeSemantics(
                                child: _HomeAnimatedHand(
                                  size: 32,
                                  anchorAtTip: true,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectionButton extends StatefulWidget {
  const _ConnectionButton({
    required this.size,
    required this.accent,
    required this.connecting,
    required this.connected,
    required this.isConnecting,
    required this.android,
    required this.onTap,
  });
  final double size;
  final Color accent;
  final bool connecting, connected, isConnecting;
  final bool android;
  final VoidCallback onTap;

  @override
  State<_ConnectionButton> createState() => _ConnectionButtonState();
}

class _ConnectionButtonState extends State<_ConnectionButton>
    with TickerProviderStateMixin {
  bool _animationsDisabled = false;
  bool _pressed = false;
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.android ? 1800 : 1250),
  );
  late final AnimationController _connectingArc = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  );
  late final AnimationController _connectingRipple = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  bool get _connectionPending =>
      !widget.connected && (widget.connecting || widget.isConnecting);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animationsDisabled = MediaQuery.of(context).disableAnimations;
    _syncAnimations();
  }

  @override
  void didUpdateWidget(covariant _ConnectionButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimations();
  }

  void _syncAnimations() {
    if (_animationsDisabled) {
      for (final controller in [_pulse, _connectingArc, _connectingRipple]) {
        if (controller.isAnimating || controller.value != 0) {
          controller.stop();
          controller.value = 0;
        }
      }
      return;
    }
    if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
    if (widget.android && _connectionPending) {
      if (!_connectingArc.isAnimating) _connectingArc.repeat();
      if (!_connectingRipple.isAnimating) _connectingRipple.repeat();
    } else if (_connectingArc.isAnimating || _connectingArc.value != 0) {
      _connectingArc.stop();
      _connectingArc.value = 0;
    }
    if (!(widget.android && _connectionPending) &&
        (_connectingRipple.isAnimating || _connectingRipple.value != 0)) {
      _connectingRipple.stop();
      _connectingRipple.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    _connectingArc.dispose();
    _connectingRipple.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final size = widget.size;
    final connectionState = widget.connected
        ? 'connected'
        : _connectionPending
        ? 'connecting'
        : 'disconnected';
    return Semantics(
      button: true,
      label: widget.connected
          ? _uiText(context, 'Disconnect')
          : _connectionPending
          ? _uiText(context, 'Cancel connection')
          : _uiText(context, 'Connect'),
      onTap: widget.onTap,
      child: GestureDetector(
        onTap: widget.onTap,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        child: AnimatedScale(
          scale: _pressed ? .985 : 1,
          duration: _animationsDisabled
              ? Duration.zero
              : const Duration(milliseconds: 110),
          child: SizedBox.square(
            dimension: size,
            child: AnimatedBuilder(
              key: const ValueKey('connection-pulse'),
              animation: _pulse,
              builder: (context, _) {
                final phase = _pulse.value * .014;
                if (widget.android) {
                  final pulse = _animationsDisabled
                      ? .5
                      : Curves.easeInOut.transform(_pulse.value);
                  final haloDiameter = size * (.85 + .15 * pulse);
                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      if (_connectionPending)
                        Positioned.fill(
                          child: AnimatedBuilder(
                            animation: _connectingRipple,
                            builder: (context, _) => CustomPaint(
                              painter: _ConnectingRipplePainter(
                                progress: _connectingRipple.value,
                              ),
                            ),
                          ),
                        ),
                      Container(
                        width: size * .94,
                        height: size * .94,
                        decoration: BoxDecoration(
                          color: colors.surfaceVariant.withValues(alpha: .38),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: colors.border.withValues(alpha: .72),
                            width: 1,
                          ),
                        ),
                      ),
                      Container(
                        width: haloDiameter,
                        height: haloDiameter,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              colors.accent.withValues(
                                alpha: .10 + .16 * pulse,
                              ),
                              colors.accent.withValues(alpha: .035),
                              colors.accent.withValues(alpha: 0),
                            ],
                            stops: const [0, .62, 1],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: colors.accent.withValues(
                                alpha: .10 + .10 * pulse,
                              ),
                              blurRadius: 24,
                              spreadRadius: 4,
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 184 * (1 + .04 * pulse),
                        height: 184 * (1 + .04 * pulse),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: colors.accent.withValues(
                              alpha: .24 + .24 * pulse,
                            ),
                            width: 1.8,
                          ),
                        ),
                      ),
                      Container(
                        width: 154,
                        height: 154,
                        decoration: BoxDecoration(
                          color: colors.surfaceVariant,
                          shape: BoxShape.circle,
                          border: Border.all(color: colors.border, width: 1.2),
                          boxShadow: [
                            BoxShadow(
                              color: colors.primary.withValues(alpha: .10),
                              blurRadius: 20,
                              offset: const Offset(0, 7),
                            ),
                          ],
                        ),
                        child: KeyedSubtree(
                          key: ValueKey(
                            'home-connection-state-$connectionState',
                          ),
                          child: Center(
                            child: SizedBox(
                              width: 146,
                              height: 107.2,
                              child: AnimatedSwitcher(
                                duration: _animationsDisabled
                                    ? Duration.zero
                                    : const Duration(milliseconds: 180),
                                child: Transform.translate(
                                  key: ValueKey(
                                    'home-cloud-${isDark ? 'dark' : 'light'}-$connectionState',
                                  ),
                                  offset: Offset(0, (pulse - .5) * 10),
                                  child: Image.asset(
                                    'assets/branding/reference/home_center_cloud_${isDark ? 'dark' : 'light'}_${widget.connected ? 'connected' : 'disconnected'}.webp',
                                    key: const ValueKey(
                                      'home-center-shield-image',
                                    ),
                                    width: 146,
                                    height: 107.2,
                                    fit: BoxFit.contain,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (_connectionPending)
                        Positioned.fill(
                          child: AnimatedBuilder(
                            animation: _connectingArc,
                            builder: (context, _) => CustomPaint(
                              painter: _ConnectionArcPainter(
                                progress: _connectingArc.value,
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                }
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: size * (1 + phase),
                      height: size * (1 + phase),
                      decoration: BoxDecoration(
                        color: widget.accent.withValues(
                          alpha: .16 - phase * .07,
                        ),
                        borderRadius: BorderRadius.circular(size * .15),
                      ),
                    ),
                    Container(
                      width: size * .86,
                      height: size * .86,
                      decoration: BoxDecoration(
                        color: widget.accent.withValues(alpha: .3),
                        borderRadius: BorderRadius.circular(size * .13),
                      ),
                    ),
                    Container(
                      width: size * .75,
                      height: size * .75,
                      decoration: BoxDecoration(
                        color: widget.accent,
                        borderRadius: BorderRadius.circular(size * .12),
                        boxShadow: [
                          BoxShadow(
                            color: widget.accent.withValues(alpha: .28),
                            blurRadius: 22,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                      child: Center(
                        child: AnimatedSwitcher(
                          duration: _animationsDisabled
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                          child: Container(
                            key: ValueKey(
                              widget.connected
                                  ? 'connected'
                                  : _connectionPending
                                  ? 'connecting'
                                  : 'disconnected',
                            ),
                            width: size * .57,
                            height: size * .57,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white70,
                                width: 3,
                              ),
                            ),
                            child: Center(
                              child: widget.connected
                                  ? Icon(
                                      Icons.verified_user_outlined,
                                      color: Colors.white,
                                      size: size * .38,
                                    )
                                  : _connectionPending
                                  ? SizedBox.square(
                                      dimension: size * .57,
                                      child: Stack(
                                        alignment: Alignment.center,
                                        children: [
                                          Positioned.fill(
                                            child: CircularProgressIndicator(
                                              strokeWidth: 3,
                                              color: Colors.white,
                                              value: _animationsDisabled
                                                  ? .68
                                                  : null,
                                            ),
                                          ),
                                          Icon(
                                            Icons.shield_outlined,
                                            color: Colors.white,
                                            size: size * .32,
                                          ),
                                        ],
                                      ),
                                    )
                                  : Icon(
                                      Icons.bolt,
                                      color: Colors.white,
                                      size: size * .43,
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectionArcPainter extends CustomPainter {
  const _ConnectionArcPainter({required this.progress});
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    const radius = 75.0;
    const sweep = 116 * 3.141592653589793 / 180;
    final rect = Rect.fromCircle(
      center: Offset(size.width / 2, size.height / 2),
      radius: radius,
    );
    canvas.drawArc(
      rect,
      -3.141592653589793 / 2 + progress * 2 * 3.141592653589793,
      sweep,
      false,
      Paint()
        ..color = AppPalette.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(covariant _ConnectionArcPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _ConnectingRipplePainter extends CustomPainter {
  const _ConnectingRipplePainter({required this.progress});
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = size.shortestSide * .49;
    final radius = maxRadius * (.48 + progress * .52);
    final opacity = (1 - progress) * .3;
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(size.shortestSide * .32)),
      Paint()
        ..color = _cyan.withValues(alpha: opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(covariant _ConnectingRipplePainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _ReportSuccessPainter extends CustomPainter {
  const _ReportSuccessPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 112;
    final white = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7 * scale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawArc(
      Rect.fromCircle(
        center: Offset(56 * scale, 56 * scale),
        radius: 34 * scale,
      ),
      -1.1,
      5.95,
      false,
      white,
    );
    canvas.drawPath(
      Path()
        ..moveTo(39 * scale, 57 * scale)
        ..lineTo(52 * scale, 69 * scale)
        ..lineTo(78 * scale, 42 * scale),
      white,
    );
    final stars = <(Offset, double)>[
      (Offset(15, 56), 2.8),
      (Offset(28, 23), 2.5),
      (Offset(45, 13), 1.8),
      (Offset(86, 18), 3.2),
      (Offset(100, 48), 2.5),
      (Offset(91, 89), 2.3),
      (Offset(25, 90), 2.2),
    ];
    for (final (point, radius) in stars) {
      canvas.drawCircle(
        Offset(point.dx * scale, point.dy * scale),
        radius * scale,
        Paint()..color = Colors.white.withValues(alpha: .82),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ReportSuccessPainter oldDelegate) => false;
}

class _HomeShareBanner extends StatefulWidget {
  const _HomeShareBanner({
    required this.stage,
    required this.onTap,
    this.showHand = true,
  });
  final String stage;
  final VoidCallback onTap;
  final bool showHand;

  @override
  State<_HomeShareBanner> createState() => _HomeShareBannerState();
}

class _HomeShareBannerState extends State<_HomeShareBanner> {
  bool get _handActive =>
      widget.showHand &&
      (widget.stage == 'connected' || widget.stage == 'disconnected');

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shareHeight =
        56.5 +
        (MediaQuery.textScalerOf(context).scale(15) - 15)
            .clamp(0.0, 22.0)
            .toDouble();
    return Semantics(
      button: true,
      label: _uiText(context, 'Share Avenlira VPN'),
      onTap: widget.onTap,
      excludeSemantics: true,
      child: Material(
        color: colors.surfaceVariant,
        borderRadius: BorderRadius.circular(13),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(13),
          child: SizedBox(
            height: shareHeight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(13),
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [colors.surfaceVariant, colors.surface],
                ),
                border: Border.all(color: colors.border),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(17, 4, 10, 4),
                child: Row(
                  children: [
                    Image.asset(
                      'assets/branding/vpn-icon.png',
                      width: 40,
                      height: 40,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _uiText(context, 'Share Avenlira VPN'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.ink,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _uiText(context, 'Share with your friends'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: colors.muted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    if (widget.showHand)
                      _HomeAnimatedHand(size: 48, active: _handActive),
                    Icon(Icons.chevron_right, color: colors.icon, size: 22),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeAnimatedHand extends StatefulWidget {
  const _HomeAnimatedHand({
    required this.size,
    this.active = true,
    this.anchorAtTip = false,
  });
  final double size;
  final bool active;
  final bool anchorAtTip;

  @override
  State<_HomeAnimatedHand> createState() => _HomeAnimatedHandState();
}

const _tutorialHandFrameAssets = <String>[
  'assets/branding/reference/tutorial-hand-back-0.webp',
  'assets/branding/reference/tutorial-hand-back-1.webp',
  'assets/branding/reference/tutorial-hand-back-2.webp',
  'assets/branding/reference/tutorial-hand-back-3.webp',
];
const _tutorialHandTip = Offset(227 / 512, 41 / 512);

int _tutorialHandFrame(double phase) {
  if (phase < .32 || phase >= .92) return 0;
  if (phase < .40) return 3;
  if (phase < .50) return 1;
  if (phase < .68) return 2;
  if (phase < .77) return 1;
  return 3;
}

class _HomeAnimatedHandState extends State<_HomeAnimatedHand>
    with SingleTickerProviderStateMixin {
  bool _animationsDisabled = false;
  bool _framesPrecached = false;
  late final AnimationController _hand = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    _syncHand();
  }

  @override
  void didUpdateWidget(covariant _HomeAnimatedHand oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncHand();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animationsDisabled = MediaQuery.of(context).disableAnimations;
    if (!_framesPrecached) {
      _framesPrecached = true;
      for (final asset in _tutorialHandFrameAssets) {
        unawaited(precacheImage(AssetImage(asset), context));
      }
    }
    _syncHand();
  }

  void _syncHand() {
    if (widget.active && !_animationsDisabled) {
      if (!_hand.isAnimating) _hand.repeat();
    } else if (_hand.isAnimating || _hand.value != 0) {
      _hand.stop();
      _hand.value = 0;
    }
  }

  @override
  void dispose() {
    _hand.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    key: const ValueKey('home-share-hand-motion'),
    animation: _hand,
    builder: (context, _) {
      final phase = _hand.value;
      final frame = _tutorialHandFrame(phase);
      final lift = _tutorialHandLift(
        phase,
        active: widget.active && !_animationsDisabled,
      );
      if (widget.anchorAtTip) {
        final tip = Offset(
          widget.size * _tutorialHandTip.dx,
          widget.size * _tutorialHandTip.dy,
        );
        final contactAge = phase < .32
            ? phase
            : phase >= .92
            ? phase - .92
            : -1.0;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            for (var wave = 0; wave < 2; wave++)
              if (contactAge >= wave * .12 && contactAge <= .32)
                _HandRipple(
                  tip: tip,
                  phase: contactAge - wave * .12,
                  color: AppColors.of(context).accent,
                  key: ValueKey('home-status-hand-ripple-$wave'),
                ),
            Positioned.fill(
              child: Transform.translate(
                offset: Offset(0, lift),
                child: Image.asset(
                  _tutorialHandFrameAssets[frame],
                  key: const ValueKey('home-status-hand-bitmap'),
                  width: widget.size,
                  height: widget.size,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                ),
              ),
            ),
          ],
        );
      }
      return Transform.translate(
        offset: Offset(0, lift),
        child: Image.asset(
          _tutorialHandFrameAssets[frame],
          key: const ValueKey('home-banner-hand-bitmap'),
          width: widget.size,
          height: widget.size,
          fit: BoxFit.contain,
          gaplessPlayback: true,
        ),
      );
    },
  );
}

double _tutorialHandLift(double phase, {required bool active}) {
  if (!active || phase < .32 || phase >= .92) return 0;
  final progress = Curves.easeInOut.transform(
    ((phase - .32) / .60).clamp(0.0, 1.0),
  );
  return -8 * sin(pi * progress);
}

class _HandRipple extends StatelessWidget {
  const _HandRipple({
    required this.tip,
    required this.phase,
    required this.color,
    super.key,
  });

  final Offset tip;
  final double phase;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final progress = Curves.easeOut.transform((phase / .34).clamp(0.0, 1.0));
    final diameter = 8 + 20 * progress;
    return Positioned(
      left: tip.dx - diameter / 2,
      top: tip.dy - diameter / 2,
      child: IgnorePointer(
        child: Opacity(
          opacity: (1 - progress) * (phase < .34 ? 0.42 : 0),
          child: Container(
            width: diameter,
            height: diameter,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: color, width: 1.3),
            ),
          ),
        ),
      ),
    );
  }
}

class _ServersPage extends StatefulWidget {
  const _ServersPage({
    required this.app,
    required this.accent,
    required this.onPro,
    required this.onDone,
  });
  final FusvobApp app;
  final Color accent;
  final VoidCallback onPro, onDone;
  @override
  State<_ServersPage> createState() => _ServersPageState();
}

class _ServersPageState extends State<_ServersPage> {
  final _search = TextEditingController();
  final Set<String> _collapsed = {};
  bool _switchDialogOpen = false;
  List<VpnNode>? _cachedNodes;
  String? _cachedTerm;
  List<VpnNode> _cachedAllFree = const [];
  List<VpnNode> _cachedFree = const [];
  List<VpnNode> _cachedPremium = const [];
  Map<String, List<VpnNode>> _cachedGroups = const {};
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final term = _search.text.toLowerCase();
    if (!identical(_cachedNodes, widget.app.nodes) || _cachedTerm != term) {
      _cachedNodes = widget.app.nodes;
      _cachedTerm = term;
      _cachedAllFree = widget.app.nodes.where((n) => !n.isPro).toList();
      _cachedFree = _cachedAllFree.where((n) => _matches(n, term)).toList();
      _cachedPremium = widget.app.nodes
          .where((n) => n.isPro && _matches(n, term))
          .toList();
      final groups = <String, List<VpnNode>>{};
      for (final node in _cachedPremium) {
        groups.putIfAbsent(_countryName(node.country), () => []).add(node);
      }
      _cachedGroups = groups;
    }
    final allFree = _cachedAllFree;
    final free = _cachedFree;
    final premium = _cachedPremium;
    final groups = _cachedGroups;
    String rowState(String host) {
      if (widget.app.isConnected) {
        return widget.app.activeNodeHost == host ? 'connected' : 'blocked';
      }
      if (widget.app.isConnecting) {
        if (!widget.app.connecting) {
          return widget.app.activeNodeHost == host
              ? 'disconnecting'
              : 'blocked';
        }
        return widget.app.activeNodeHost == host ? 'connecting' : 'blocked';
      }
      return 'idle';
    }

    final android = _androidUi;
    return Scaffold(
      backgroundColor: AppColors.of(context).page,
      body: _SystemBarBackdrop(
        topColor: widget.accent,
        bodyColor: AppColors.of(context).page,
        child: Column(
          children: [
            if (android)
              Container(
                color: widget.accent,
                padding: const EdgeInsets.only(bottom: 28),
                child: Column(
                  children: [
                    _GreenHeader(
                      title: 'Server',
                      accent: widget.accent,
                      onBack: widget.onDone,
                      trailing: IconButton(
                        onPressed: widget.app.loading
                            ? null
                            : widget.app.onRefresh,
                        color: Colors.white,
                        icon: const Icon(Icons.refresh),
                        tooltip: _uiText(context, 'Refresh servers'),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: _serverSearch(),
                    ),
                  ],
                ),
              )
            else ...[
              _GreenHeader(
                title: 'Server',
                accent: widget.accent,
                onBack: widget.onDone,
                trailing: IconButton(
                  onPressed: widget.app.loading ? null : widget.app.onRefresh,
                  color: Colors.white,
                  icon: const Icon(Icons.refresh),
                  tooltip: _uiText(context, 'Refresh servers'),
                ),
              ),
              Container(
                color: widget.accent,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
                child: _serverSearch(),
              ),
            ],
            if (widget.app.isConnected && widget.app.activeNodeHost == null)
              MaterialBanner(
                content: Text(
                  _uiText(context, 'VPN connected · server unknown'),
                ),
                leading: Icon(Icons.vpn_lock, color: widget.accent),
                actions: [
                  TextButton(
                    onPressed: widget.app.onDisconnect,
                    child: Text(_uiText(context, 'Disconnect')),
                  ),
                ],
              )
            else if (widget.app.isConnecting && widget.app.connecting)
              MaterialBanner(
                content: Text(_uiText(context, 'Connecting to VPN…')),
                leading: const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                actions: [
                  TextButton(
                    onPressed: widget.app.onDisconnect,
                    child: Text(_uiText(context, 'Cancel')),
                  ),
                ],
              ),
            if (widget.app.isConnecting && !widget.app.connecting)
              MaterialBanner(
                content: Text(_uiText(context, 'Disconnecting VPN…')),
                leading: const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                actions: [
                  TextButton(
                    onPressed: widget.app.onDisconnect,
                    child: Text(_uiText(context, 'Retry')),
                  ),
                ],
              ),
            Expanded(
              child: widget.app.loading && widget.app.nodes.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : widget.app.nodes.isEmpty
                  ? _EmptyDirectory(
                      message: widget.app.message == null
                          ? null
                          : _uiText(context, widget.app.message!),
                      onRetry: widget.app.onRefresh,
                    )
                  : _buildServerList(
                      context,
                      android: android,
                      allFree: allFree,
                      free: free,
                      premium: premium,
                      groups: groups,
                      rowState: rowState,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildServerList(
    BuildContext context, {
    required bool android,
    required List<VpnNode> allFree,
    required List<VpnNode> free,
    required List<VpnNode> premium,
    required Map<String, List<VpnNode>> groups,
    required String Function(String) rowState,
  }) {
    final rows = <WidgetBuilder>[
      (context) => _SectionTitle(
        _uiText(context, 'Free Location'),
        color: AppColors.of(context).muted,
      ),
    ];
    if (free.isEmpty) {
      rows.add(
        (context) =>
            _emptySearchOrSection(_uiText(context, 'No free servers found')),
      );
    } else {
      for (final node in free) {
        rows.add(
          (context) => _ServerRow(
            node: node,
            displayName: 'Free Node ${allFree.indexOf(node) + 1}',
            useAppIcon: true,
            accent: widget.accent,
            active: widget.app.selectedNodeHost == node.host,
            connectionState: rowState(node.host),
            selectionEnabled: !widget.app.isConnecting,
            onTap: () async {
              if (widget.app.isConnected) {
                if (widget.app.activeNodeHost != node.host) {
                  await _confirmSwitch(node);
                }
                return;
              }
              if (widget.app.isConnecting) return;
              await widget.app.onPickNode(node.host);
              widget.onDone();
            },
          ),
        );
      }
    }
    rows.add((_) => const SizedBox(height: 14));
    rows.add(
      (context) => _SectionTitle(
        '${_uiText(context, 'Premium Location')} (${premium.length})',
        color: AppColors.of(context).muted,
      ),
    );
    if (groups.isEmpty) {
      rows.add(
        (context) =>
            _emptySearchOrSection(_uiText(context, 'No premium servers found')),
      );
    } else {
      for (final entry in groups.entries) {
        final open = !_collapsed.contains(entry.key);
        rows.add(
          (context) => Material(
            color: AppColors.of(context).surface,
            borderRadius: BorderRadius.circular(14),
            child: ListTile(
              key: ValueKey(
                'premium-country-group-${entry.value.map((n) => n.host).join('|')}',
              ),
              leading: Icon(
                Icons.add,
                size: 34,
                color: AppColors.of(context).icon,
              ),
              title: Text(
                entry.key,
                style: TextStyle(
                  fontWeight: FontWeight.w500,
                  color: AppColors.of(context).ink,
                ),
              ),
              subtitle: android
                  ? null
                  : Text('${entry.value.length} locations'),
              trailing: Icon(
                open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                color: AppColors.of(context).muted,
              ),
              onTap: () => setState(
                () => open
                    ? _collapsed.add(entry.key)
                    : _collapsed.remove(entry.key),
              ),
            ),
          ),
        );
        if (open) {
          for (final node in entry.value) {
            rows.add(
              (context) => _ServerRow(
                key: ValueKey('premium-server-${node.id ?? node.host}'),
                node: node,
                displayName: _proNodeLabel(node),
                accent: widget.accent,
                active: widget.app.selectedNodeHost == node.host,
                connectionState: rowState(node.host),
                selectionEnabled:
                    !widget.app.isConnecting &&
                    widget.app.selectingProId == null,
                locked: node.locked != false,
                busy: widget.app.selectingProId != null,
                status: widget.app.selectingProId == node.id?.toString()
                    ? widget.app.proRefreshStatus
                    : null,
                onTap: () async {
                  if (widget.app.isConnected) {
                    if (widget.app.activeNodeHost != node.host) {
                      await _confirmSwitch(node);
                    }
                    return;
                  }
                  if (widget.app.isConnecting) return;
                  await _pickPro(node);
                },
                compact: true,
              ),
            );
          }
        }
      }
    }
    return ListView.builder(
      key: const ValueKey('server-directory-list'),
      padding: EdgeInsets.fromLTRB(
        android ? 22 : 16,
        android ? 28 : 15,
        android ? 22 : 16,
        24,
      ),
      itemCount: rows.length,
      itemBuilder: (context, index) => rows[index](context),
    );
  }

  Widget _serverSearch() => TextField(
    controller: _search,
    onChanged: (_) => setState(() {}),
    decoration: InputDecoration(
      filled: true,
      fillColor: AppColors.of(context).surface,
      hintText: _uiText(context, 'Search for country or city'),
      prefixIcon: _androidUi
          ? null
          : Icon(Icons.search, color: AppColors.of(context).muted),
      suffixIcon: _search.text.isEmpty
          ? (_androidUi
                ? Icon(Icons.search, color: AppColors.of(context).muted)
                : null)
          : IconButton(
              icon: const Icon(Icons.close),
              onPressed: () {
                _search.clear();
                setState(() {});
              },
            ),
      contentPadding: EdgeInsets.symmetric(
        vertical: _androidUi ? 18 : 14,
        horizontal: _androidUi ? 18 : 0,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(_androidUi ? 30 : 18),
        borderSide: BorderSide.none,
      ),
    ),
  );

  Future<void> _confirmSwitch(VpnNode node) async {
    if (_switchDialogOpen || !widget.app.isConnected) return;
    _switchDialogOpen = true;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(_uiText(context, 'Disconnect current server?')),
          content: Text(
            '${_uiText(context, 'Disconnect before selecting ')}${node.isPro ? _proNodeLabel(node) : _freeNodeLabel(widget.app.nodes, node)}?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(_uiText(context, 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(_uiText(context, 'Disconnect')),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;

      final disconnect = widget.app.onDisconnectForSwitch;
      var disconnected = false;
      if (disconnect != null) {
        disconnected = await disconnect();
      } else {
        await widget.app.onDisconnect();
        disconnected = !widget.app.isConnected && !widget.app.isConnecting;
      }
      if (!mounted || !disconnected) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                _uiText(context, 'Could not disconnect current server.'),
              ),
            ),
          );
        }
        return;
      }
      if (node.isPro) {
        await _pickPro(node, closeOnSelect: false);
      } else {
        await widget.app.onPickNode(node.host);
      }
    } finally {
      _switchDialogOpen = false;
    }
  }

  Future<void> _pickPro(
    VpnNode node, {
    bool connect = false,
    bool closeOnSelect = true,
  }) async {
    if (widget.app.selectingProId != null) return;
    final pick = widget.app.onPickPro;
    if (pick == null) {
      widget.onPro();
      return;
    }
    final result = await pick(node);
    if (!mounted) return;
    switch (result) {
      case ProSelectionResult.requiresMembership:
        widget.onPro();
      case ProSelectionResult.selected:
        if (connect) {
          await widget.app.onConnect();
        } else if (closeOnSelect) {
          widget.onDone();
        }
      case ProSelectionResult.unavailable:
      case ProSelectionResult.failed:
        break;
    }
  }

  Widget _emptySearchOrSection(String label) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18),
    child: Text(
      label,
      textAlign: TextAlign.center,
      style: TextStyle(color: AppColors.of(context).muted),
    ),
  );
  bool _matches(VpnNode n, String term) =>
      term.isEmpty ||
      (n.isPro ? _proNodeLabel(n) : _freeNodeLabel(widget.app.nodes, n))
          .toLowerCase()
          .contains(term);
}

class _ServerRow extends StatelessWidget {
  const _ServerRow({
    super.key,
    required this.node,
    required this.displayName,
    required this.accent,
    required this.active,
    required this.connectionState,
    required this.selectionEnabled,
    required this.onTap,
    this.locked = false,
    this.busy = false,
    this.status,
    this.compact = false,
    this.useAppIcon = false,
  });
  final VpnNode node;
  final String displayName;
  final bool useAppIcon;
  final Color accent;
  final bool active, locked, compact, busy, selectionEnabled;
  final String connectionState;
  final String? status;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final highlight = colors.accent;
    final connected = connectionState == 'connected';
    final connecting = connectionState == 'connecting';
    final disconnecting = connectionState == 'disconnecting';
    final stateLabel =
        status ??
        (busy
            ? 'Refreshing server…'
            : connected
            ? 'Connected'
            : connecting
            ? 'Connecting'
            : disconnecting
            ? 'Disconnecting'
            : active
            ? 'Selected'
            : locked
            ? 'VIP'
            : _androidUi
            ? ''
            : 'Free');
    final subtitle = [
      if (active) 'Selected',
      if (connected) 'Connected',
      if (connecting) 'Connecting',
      if (disconnecting) 'Disconnecting',
      if (stateLabel.isNotEmpty &&
          !{
            'Selected',
            'Connected',
            'Connecting',
            'Disconnecting',
          }.contains(stateLabel))
        stateLabel,
    ].join(' · ');
    return Padding(
      padding: EdgeInsets.only(top: _androidUi ? 14 : 9),
      child: Material(
        color: active ? colors.surfaceVariant : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: active ? highlight : colors.border,
            width: active ? 2 : 1,
          ),
        ),
        child: ListTile(
          dense: compact,
          minTileHeight: _androidUi ? 60 : null,
          contentPadding: EdgeInsets.symmetric(
            horizontal: compact ? 13 : 16,
            vertical: _androidUi || compact ? 0 : 2,
          ),
          leading: SizedBox(
            width: 30,
            child: active
                ? Icon(Icons.check_circle, color: highlight, size: 23)
                : useAppIcon
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.asset(
                      'assets/branding/vpn-icon.png',
                      width: 26,
                      height: 26,
                      fit: BoxFit.cover,
                    ),
                  )
                : Icon(
                    _androidUi ? Icons.public : Icons.dns_rounded,
                    color: colors.icon,
                    size: compact ? 23 : 27,
                  ),
          ),
          title: Text(
            displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.ink,
              fontSize: _androidUi ? 18 : 14,
              fontWeight: active || connected
                  ? FontWeight.w700
                  : _androidUi
                  ? FontWeight.w400
                  : FontWeight.w600,
            ),
          ),
          subtitle: subtitle.isEmpty
              ? null
              : Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: connected || connecting ? highlight : colors.muted,
                    fontSize: 11,
                    fontWeight: active || connected ? FontWeight.w600 : null,
                  ),
                ),
          trailing: SizedBox(
            width: 48,
            height: 48,
            child: Semantics(
              label: stateLabel.isEmpty
                  ? _uiText(context, 'Not connected')
                  : _uiText(context, stateLabel),
              liveRegion: connecting || disconnecting,
              child: Center(
                child: connecting
                    ? SizedBox.square(
                        dimension: 26,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            CircularProgressIndicator(
                              color: colors.accent,
                              strokeWidth: 2,
                            ),
                            Icon(
                              Icons.power_settings_new,
                              color: colors.muted,
                              size: 14,
                            ),
                          ],
                        ),
                      )
                    : busy || disconnecting
                    ? SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(
                          color: colors.muted,
                          strokeWidth: 2,
                        ),
                      )
                    : Icon(
                        locked && !connected
                            ? Icons.lock_outline
                            : Icons.power_settings_new,
                        color: connected ? colors.success : colors.muted,
                      ),
              ),
            ),
          ),
          onTap: selectionEnabled && !busy ? onTap : null,
        ),
      ),
    );
  }
}

class _SettingsPage extends StatefulWidget {
  const _SettingsPage({
    required this.accent,
    required this.language,
    this.isRussiaChannel = false,
    required this.onBack,
    required this.onTheme,
    required this.onLanguage,
    required this.onRegion,
    required this.onPro,
    required this.onOrders,
    required this.onShare,
    required this.onHelp,
    required this.onSupport,
    required this.telegramAvailable,
    required this.onTelegram,
    required this.onFeedback,
    required this.onRate,
    required this.onTerms,
    required this.onPrivacy,
    required this.onBypass,
  });
  final Color accent;
  final String language;
  final bool isRussiaChannel;
  final VoidCallback onBack,
      onTheme,
      onLanguage,
      onRegion,
      onPro,
      onOrders,
      onShare,
      onHelp,
      onSupport,
      onTelegram,
      onFeedback,
      onRate,
      onTerms,
      onPrivacy,
      onBypass;
  final bool telegramAvailable;

  @override
  State<_SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<_SettingsPage>
    with WidgetsBindingObserver {
  String? _localUserId;
  final NotificationSettingsService _notificationSettings =
      NotificationSettingsService();
  bool _notificationsEnabled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshNotificationState();
    loadLocalDisplayUserId()
        .then((value) {
          if (mounted) setState(() => _localUserId = value);
        })
        .catchError((_) {
          if (mounted) setState(() => _localUserId = '--');
        });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshNotificationState();
  }

  Future<void> _refreshNotificationState() async {
    try {
      final enabled = await _notificationSettings.areNotificationsEnabled();
      if (mounted && enabled != _notificationsEnabled) {
        setState(() => _notificationsEnabled = enabled);
      }
    } on PlatformException {
      if (mounted && _notificationsEnabled) {
        setState(() => _notificationsEnabled = false);
      }
    } on MissingPluginException {
      if (mounted && _notificationsEnabled) {
        setState(() => _notificationsEnabled = false);
      }
    }
  }

  Future<void> _openNotificationSettings() async {
    try {
      await _notificationSettings.openSettings();
      await _refreshNotificationState();
    } on PlatformException {
      // The settings state is refreshed when the app resumes.
    } on MissingPluginException {
      // Unsupported targets have no native notification settings page.
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.of(context).page,
    body: _SystemBarBackdrop(
      topColor: _indigo,
      bodyColor: AppColors.of(context).page,
      child: Column(
        children: [
          _GreenHeader(
            title: _uiText(context, 'Settings'),
            accent: _indigo,
            onBack: widget.onBack,
          ),
          Expanded(
            child: ListView(
              key: const PageStorageKey<String>('settings-scroll'),
              padding: EdgeInsets.fromLTRB(16, _androidUi ? 50 : 16, 16, 24),
              children: [
                InkWell(
                  onTap: widget.onPro,
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    constraints: BoxConstraints(
                      minHeight: _androidUi ? 108 : 108,
                    ),
                    padding: EdgeInsets.fromLTRB(
                      _androidUi ? 16 : 18,
                      _androidUi ? 14 : 16,
                      16,
                      14,
                    ),
                    decoration: BoxDecoration(
                      color: _androidUi ? _indigo : widget.accent,
                      borderRadius: BorderRadius.circular(_androidUi ? 20 : 14),
                      border: _androidUi
                          ? Border.all(color: AppPalette.border)
                          : null,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                height: 28,
                                width: _androidUi ? 174 : null,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: _androidUi
                                      ? Colors.white.withValues(alpha: .12)
                                      : Colors.white.withValues(alpha: .2),
                                  border: _androidUi
                                      ? Border.all(
                                          color: AppPalette.accent,
                                          width: 1,
                                        )
                                      : null,
                                  borderRadius: BorderRadius.circular(24),
                                ),
                                child: _androidUi
                                    ? FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.star,
                                              color: Colors.white,
                                              size: 15,
                                            ),
                                            SizedBox(width: 6),
                                            Text(
                                              _uiText(
                                                context,
                                                'PRO MEMBERSHIP',
                                              ),
                                              style: TextStyle(
                                                color: AppPalette.ice,
                                                fontSize: 14,
                                                fontWeight: FontWeight.w400,
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    : const Text(
                                        'Avenlira Pro',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                              ),
                              const SizedBox(height: 7),
                              if (_androidUi) ...[
                                Text(
                                  _uiText(context, 'Expires on --'),
                                  style: TextStyle(
                                    color: _androidUi ? Colors.white : _ink,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _uiText(
                                    context,
                                    'Local User ID: ${_localUserId ?? '...'}',
                                  ),
                                  style: TextStyle(
                                    color: _androidUi ? Colors.white70 : _muted,
                                    fontSize: 12,
                                  ),
                                ),
                              ] else
                                Text(
                                  'Subscription not configured',
                                  style: TextStyle(
                                    color: _androidUi ? _ink : Colors.white,
                                    fontSize: 13,
                                  ),
                                ),
                              if (!_androidUi) ...[
                                const SizedBox(height: 6),
                                const Text(
                                  'View available plans',
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _uiText(
                                    context,
                                    'Local User ID: ${_localUserId ?? '...'}',
                                  ),
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (_androidUi)
                          Image.asset(
                            'assets/branding/reference/setting-pro.webp',
                            width: 75,
                            height: 80,
                            fit: BoxFit.contain,
                          )
                        else
                          const Icon(
                            Icons.workspace_premium,
                            color: AppPalette.accent,
                            size: 72,
                          ),
                      ],
                    ),
                  ),
                ),
                SizedBox(height: 17),
                Padding(
                  padding: EdgeInsets.only(left: 2, bottom: 0),
                  child: Text(
                    _uiText(context, 'General settings'),
                    style: TextStyle(
                      color: AppColors.of(context).ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
                _SettingsRow(
                  icon: Icons.dark_mode_outlined,
                  label: _uiText(context, 'Theme'),
                  accent: widget.accent,
                  onTap: widget.onTheme,
                ),
                _SettingsRow(
                  icon: Icons.notifications_outlined,
                  label: _uiText(context, 'Notifications'),
                  value: _uiText(
                    context,
                    _notificationsEnabled ? 'Enabled' : 'Disabled',
                  ),
                  accent: widget.accent,
                  onTap: _openNotificationSettings,
                ),
                if (!widget.isRussiaChannel)
                  _SettingsRow(
                    icon: Icons.language,
                    label: _uiText(context, 'Language'),
                    topGap: 16,
                    value: _androidUi ? null : widget.language,
                    accent: widget.accent,
                    onTap: widget.onLanguage,
                  ),
                if (!_androidUi)
                  _SettingsRow(
                    icon: Icons.pin_drop_outlined,
                    label: _uiText(context, 'Service Region'),
                    accent: widget.accent,
                    onTap: widget.onRegion,
                  ),
                _SettingsRow(
                  icon: Icons.thumb_up_alt_outlined,
                  label: _uiText(context, 'Rate us'),
                  accent: widget.accent,
                  onTap: widget.onRate,
                ),
                _SettingsRow(
                  icon: Icons.ios_share,
                  label: _uiText(context, 'Share'),
                  accent: widget.accent,
                  onTap: widget.onShare,
                ),
                if (_androidUi)
                  _SettingsRow(
                    icon: Icons.apps,
                    label: _uiText(context, 'App bypass'),
                    accent: widget.accent,
                    onTap: widget.onBypass,
                  ),
                if (!_androidUi)
                  _SettingsRow(
                    icon: Icons.help_outline,
                    label: _uiText(context, 'Help'),
                    accent: widget.accent,
                    onTap: widget.onHelp,
                  ),
                _SettingsRow(
                  icon: Icons.support_agent_outlined,
                  label: _uiText(context, 'Help & support'),
                  accent: widget.accent,
                  onTap: widget.onSupport,
                ),
                if (widget.isRussiaChannel)
                  _SettingsRow(
                    icon: Icons.receipt_long_outlined,
                    label: 'История заказов',
                    accent: widget.accent,
                    onTap: widget.onOrders,
                  ),
                _SettingsRow(
                  icon: Icons.near_me_rounded,
                  label: 'Telegram',
                  value: widget.telegramAvailable
                      ? null
                      : _uiText(context, 'Unavailable'),
                  accent: widget.accent,
                  onTap: widget.onTelegram,
                ),
                _SettingsRow(
                  icon: Icons.mail_outline,
                  label: _uiText(
                    context,
                    _androidUi ? 'Feedback' : 'Send Feedback',
                  ),
                  accent: widget.accent,
                  onTap: widget.onFeedback,
                ),
                if (_androidUi)
                  Padding(
                    padding: EdgeInsets.only(top: 24, left: 2),
                    child: Text(
                      _uiText(context, 'About us'),
                      style: TextStyle(
                        color: AppColors.of(context).muted,
                        fontSize: 14,
                      ),
                    ),
                  ),
                _SettingsRow(
                  icon: Icons.description_outlined,
                  label: _uiText(context, 'Terms of Service'),
                  accent: widget.accent,
                  onTap: widget.onTerms,
                ),
                _SettingsRow(
                  icon: Icons.privacy_tip_outlined,
                  label: _uiText(context, 'Privacy policy'),
                  accent: widget.accent,
                  onTap: widget.onPrivacy,
                ),
                Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Center(
                    child: Text(
                      'Version 1.0.0',
                      style: TextStyle(
                        color: AppColors.of(context).muted,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.label,
    required this.accent,
    required this.onTap,
    this.value,
    this.topGap = 24,
  });
  final IconData icon;
  final String label;
  final String? value;
  final double topGap;
  final Color accent;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Container(
    margin: EdgeInsets.only(top: _androidUi ? topGap : 7),
    child: Material(
      color: AppColors.of(context).surface,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: _androidUi ? 48 : 56),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: _androidUi ? 16 : 12,
              vertical: _androidUi ? 5 : 8,
            ),
            child: Row(
              children: [
                Container(
                  width: _androidUi ? 32 : 39,
                  height: _androidUi ? 32 : 39,
                  decoration: BoxDecoration(
                    color: AppColors.of(context).surfaceVariant,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AppColors.of(context).border,
                      width: 1,
                    ),
                  ),
                  child: Icon(
                    icon,
                    color: AppColors.of(context).icon,
                    size: 22,
                  ),
                ),
                SizedBox(width: _androidUi ? 16 : 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.of(context).ink,
                      fontSize: 16,
                    ),
                  ),
                ),
                if (value != null) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      value!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        color: AppColors.of(context).ink,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
                if (!_androidUi) ...[
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right,
                    color: AppColors.of(context).ink,
                    size: 20,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _RateDialogButton extends StatelessWidget {
  const _RateDialogButton({
    required this.label,
    required this.filled,
    required this.onPressed,
    this.width = 124,
  });
  final String label;
  final bool filled;
  final VoidCallback onPressed;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: 46,
    child: TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor: filled ? _indigo : const Color(0xfff1f4f9),
        foregroundColor: filled ? Colors.white : _ink,
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    ),
  );
}

class _ChoicePage extends StatelessWidget {
  const _ChoicePage({
    required this.title,
    required this.accent,
    required this.selected,
    required this.rows,
    required this.onSelect,
    required this.onBack,
  });
  final String title, selected;
  final Color accent;
  final List<(String, String)> rows;
  final ValueChanged<String> onSelect;
  final VoidCallback onBack;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.of(context).page,
    body: _SystemBarBackdrop(
      topColor: accent,
      bodyColor: AppColors.of(context).page,
      child: Column(
        children: [
          _GreenHeader(
            title: _uiText(context, title),
            accent: accent,
            onBack: onBack,
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                title == 'Language' ? 16 : 22,
                title == 'Language' ? 28 : 14,
                title == 'Language' ? 16 : 22,
                20,
              ),
              children: [
                for (final row in rows)
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: AppColors.of(context).surface,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: title == 'Language'
                        ? SizedBox(
                            height: 54,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => onSelect(row.$2),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        row.$2,
                                        style: TextStyle(
                                          color: AppColors.of(context).ink,
                                          fontSize: 16,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      width: 24,
                                      height: 24,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: row.$2 == selected
                                            ? _indigo
                                            : Colors.transparent,
                                        border: row.$2 == selected
                                            ? null
                                            : Border.all(
                                                color: const Color(0xffc5c9d0),
                                                width: 1.5,
                                              ),
                                      ),
                                      child: row.$2 == selected
                                          ? const Icon(
                                              Icons.check,
                                              size: 17,
                                              color: Colors.white,
                                            )
                                          : null,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        : ListTile(
                            minTileHeight: 54,
                            leading: Text(
                              row.$1,
                              style: const TextStyle(fontSize: 24),
                            ),
                            title: Text(
                              row.$2,
                              style: TextStyle(
                                color: AppColors.of(context).ink,
                              ),
                            ),
                            trailing: row.$2 == selected
                                ? Icon(Icons.check_circle, color: accent)
                                : null,
                            onTap: () => onSelect(row.$2),
                          ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _ProPage extends StatelessWidget {
  const _ProPage({
    required this.accent,
    required this.plan,
    required this.onPlan,
    required this.onBack,
    required this.onRestore,
    required this.onUnavailable,
    required this.onPrivacy,
    required this.onTerms,
  });
  final Color accent;
  final String plan;
  final ValueChanged<String> onPlan;
  final VoidCallback onBack;
  final Future<void> Function() onRestore;
  final ValueChanged<String> onUnavailable;
  final VoidCallback onPrivacy;
  final VoidCallback onTerms;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _indigo,
            _indigo,
            AppColors.of(context).surfaceVariant,
            AppColors.of(context).page,
          ],
          stops: _androidUi ? [0, .17, .23, .30] : [0, .25, .47, .75],
        ),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: onBack,
                    icon: const Icon(Icons.close, color: Colors.white),
                  ),
                  const Spacer(),
                  if (!_androidUi)
                    TextButton(
                      onPressed: onRestore,
                      child: const Text(
                        'Restore',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  _androidUi ? 16 : 19,
                  _androidUi ? 12 : 8,
                  _androidUi ? 16 : 19,
                  20,
                ),
                children: [
                  Text(
                    'Unlimited access all\nfeatures',
                    textAlign: _androidUi ? TextAlign.left : TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: _androidUi ? 22 : 29,
                      fontWeight: FontWeight.w700,
                      height: 1.12,
                    ),
                  ),
                  SizedBox(height: _androidUi ? 51 : 23),
                  _FeatureTable(accent: accent),
                  const SizedBox(height: 17),
                  _PlanTile(
                    label: 'Weekly',
                    detail: 'One-week VIP benefits',
                    selected: plan == 'Weekly',
                    accent: accent,
                    onTap: () => onPlan('Weekly'),
                  ),
                  SizedBox(height: _androidUi ? 14 : 9),
                  _PlanTile(
                    label: 'Monthly',
                    detail: 'One-month VIP benefits',
                    selected: plan == 'Monthly',
                    accent: accent,
                    onTap: () => onPlan('Monthly'),
                  ),
                  if (!_androidUi)
                    Padding(
                      padding: EdgeInsets.only(top: 14, bottom: 8),
                      child: Text(
                        'Payment Method',
                        style: TextStyle(
                          color: AppColors.of(context).ink,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  if (!_androidUi)
                    Container(
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.of(context).surfaceVariant,
                        border: Border.all(color: AppColors.of(context).accent),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'App Store / Google Play',
                        style: TextStyle(
                          color: AppColors.of(context).accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 50,
                    child: SubscriptionActionButton(
                      lightStyle: FilledButton.styleFrom(
                        backgroundColor: AppColors.of(context).accent,
                        foregroundColor:
                            Theme.of(context).brightness == Brightness.dark
                            ? AppColors.of(context).primary
                            : Colors.white,
                      ),
                      onPressed: () =>
                          onUnavailable('Purchases are currently unavailable.'),
                      child: const Text(
                        'Continue',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 9),
                  Text(
                    'Plans are currently unavailable.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.of(context).muted,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: onPrivacy,
                        style: TextButton.styleFrom(
                          foregroundColor:
                              Theme.of(context).brightness == Brightness.dark
                              ? AppColors.of(context).accent
                              : AppColors.of(context).muted,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(_uiText(context, 'Privacy policy')),
                      ),
                      TextButton(
                        onPressed: onTerms,
                        style: TextButton.styleFrom(
                          foregroundColor:
                              Theme.of(context).brightness == Brightness.dark
                              ? AppColors.of(context).accent
                              : AppColors.of(context).muted,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(_uiText(context, 'Terms of Service')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _FeatureTable extends StatelessWidget {
  const _FeatureTable({required this.accent});
  final Color accent;
  @override
  Widget build(BuildContext context) {
    const items = ['No ads', 'No Time Limit', 'High-speed', 'Server', 'Safety'];
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.of(context).surface.withValues(alpha: .96),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Container(
            height: _androidUi ? 44 : 48,
            color: accent,
            child: Row(
              children: [
                Expanded(
                  flex: _androidUi ? 9 : 5,
                  child: Padding(
                    padding: EdgeInsets.only(left: 15),
                    child: Text(
                      'Features',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: _androidUi ? 18 : 14,
                        fontWeight: _androidUi
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: _androidUi ? 8 : 1,
                  child: Center(
                    child: Text(
                      'Free',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: _androidUi ? 18 : 14,
                        fontWeight: _androidUi
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: _androidUi ? 8 : 1,
                  child: Center(
                    child: Text(
                      'Pro',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: _androidUi ? 18 : 14,
                        fontWeight: _androidUi
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < items.length; i++)
            Container(
              height: _androidUi ? 68 : null,
              color: _androidUi
                  ? (i.isEven
                        ? AppColors.of(context).surface
                        : AppColors.of(context).surfaceVariant)
                  : null,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    flex: _androidUi ? 9 : 5,
                    child: Text(
                      items[i],
                      style: TextStyle(
                        color: AppColors.of(context).ink,
                        fontSize: _androidUi ? 16 : 13,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: _androidUi ? 8 : 1,
                    child: Center(
                      child: Icon(
                        Icons.remove,
                        color: Color(0xffc8cdd0),
                        size: 19,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: _androidUi ? 8 : 1,
                    child: Center(
                      child: _androidUi
                          ? CircleAvatar(
                              radius: 10,
                              backgroundColor: accent,
                              child: const Icon(
                                Icons.check,
                                color: Colors.white,
                                size: 16,
                              ),
                            )
                          : Icon(Icons.check, color: accent, size: 22),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _PlanTile extends StatelessWidget {
  const _PlanTile({
    required this.label,
    required this.detail,
    required this.selected,
    required this.accent,
    required this.onTap,
  });
  final String label, detail;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(_androidUi ? 32 : 13),
    child: Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: EdgeInsets.symmetric(
        horizontal: 14,
        vertical: _androidUi ? 9 : 13,
      ),
      decoration: BoxDecoration(
        color: _androidUi && selected
            ? AppColors.of(context).surfaceVariant
            : AppColors.of(context).surface.withValues(alpha: .96),
        border: Border.all(
          color: selected
              ? AppColors.of(context).accent
              : AppColors.of(context).border,
          width: selected ? 1.5 : 1,
        ),
        borderRadius: BorderRadius.circular(_androidUi ? 32 : 13),
      ),
      child: Row(
        children: [
          Icon(
            selected ? Icons.radio_button_checked : Icons.radio_button_off,
            color: selected
                ? AppColors.of(context).accent
                : AppColors.of(context).muted,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: AppColors.of(context).ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  detail,
                  style: TextStyle(
                    color: AppColors.of(context).muted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          Text(
            'Price unavailable',
            style: TextStyle(color: AppColors.of(context).muted, fontSize: 11),
          ),
        ],
      ),
    ),
  );
}

class _HelpPage extends StatelessWidget {
  const _HelpPage({
    required this.accent,
    required this.onBack,
    required this.onFeedback,
  });
  final Color accent;
  final VoidCallback onBack, onFeedback;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.of(context).page,
    body: _SystemBarBackdrop(
      topColor: accent,
      bodyColor: AppColors.of(context).page,
      child: Column(
        children: [
          _GreenHeader(title: 'Help', accent: accent, onBack: onBack),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                Text(
                  'Connection help',
                  style: TextStyle(
                    fontSize: 18,
                    color: AppColors.of(context).ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  _uiText(
                    context,
                    'Connect after the server directory and VPN profile load successfully. Connection may stop when the app is force-closed or the operating system suspends the tunnel.',
                  ),
                  style: TextStyle(
                    color: AppColors.of(context).muted,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 15),
                _SettingsRow(
                  icon: Icons.mail_outline,
                  label: _uiText(context, 'Send Feedback'),
                  accent: accent,
                  onTap: onFeedback,
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _FeedbackPage extends StatefulWidget {
  const _FeedbackPage({
    required this.accent,
    required this.onBack,
    required this.onSubmittingChanged,
    required this.onExternalFlow,
    required this.onSubmit,
  });
  final Color accent;
  final VoidCallback onBack;
  final ValueChanged<bool> onSubmittingChanged;
  final ValueChanged<bool> onExternalFlow;
  final Future<void> Function(
    String category,
    String email,
    String message,
    List<String> attachments,
  )
  onSubmit;
  @override
  State<_FeedbackPage> createState() => _FeedbackPageState();
}

class _FeedbackPageState extends State<_FeedbackPage> {
  final _email = TextEditingController();
  final _message = TextEditingController();
  final List<XFile> _attachments = <XFile>[];
  final ImagePicker _imagePicker = ImagePicker();
  String _category = 'Cannot connect';
  bool _submitting = false;
  String? _draftCreatedAt;
  String _draftStatus = 'pending';
  Timer? _draftTimer;
  Future<void> _draftWriteQueue = Future<void>.value();
  bool _restoring = true;
  @override
  void initState() {
    super.initState();
    _email.addListener(_scheduleDraftSave);
    _message.addListener(_scheduleDraftSave);
    unawaited(_initializeDraft());
  }

  Future<void> _initializeDraft() async {
    try {
      await _restorePendingDraft();
      await _restoreLostPickerData();
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  Future<void> _restorePendingDraft() async {
    final prefs = await SharedPreferences.getInstance();
    final drafts = prefs.getStringList('feedback_drafts') ?? const <String>[];
    for (final encoded in drafts.reversed) {
      try {
        final draft = jsonDecode(encoded) as Map<String, dynamic>;
        if (draft['status'] == 'sent') continue;
        final paths = (draft['attachments'] as List? ?? const [])
            .whereType<String>()
            .where((path) => File(path).existsSync())
            .take(3)
            .toList();
        if (!mounted) return;
        setState(() {
          _draftCreatedAt = draft['createdAt'] as String?;
          _draftStatus = draft['status'] as String? ?? 'pending';
          _category = draft['category'] as String? ?? 'Cannot connect';
          _email.text = draft['email'] as String? ?? '';
          _message.text = draft['message'] as String? ?? '';
          _attachments.addAll(paths.map((path) => XFile(path)));
        });
        return;
      } catch (_) {
        // Ignore malformed historical drafts and keep looking for a retryable one.
      }
    }
  }

  Future<void> _restoreLostPickerData() async {
    try {
      final response = await _imagePicker.retrieveLostData();
      if (response.isEmpty) return;
      final files = response.files ?? const <XFile>[];
      if (!mounted || files.isEmpty) return;
      setState(() => _attachments.addAll(files.take(3 - _attachments.length)));
      await _persistDraft();
    } catch (_) {
      // Lost-data recovery is best effort; the existing draft remains intact.
    }
  }

  void _scheduleDraftSave() {
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 350), () {
      unawaited(_persistDraft());
    });
  }

  Future<void> _persistDraft({bool allowUnmounted = false}) async {
    if (!mounted && !allowUnmounted) return;
    final category = _category;
    final email = _email.text;
    final message = _message.text;
    final attachments = List<XFile>.of(_attachments);
    _draftCreatedAt ??= DateTime.now().toUtc().toIso8601String();
    final createdAt = _draftCreatedAt!;
    _draftWriteQueue = _draftWriteQueue.catchError((_) {}).then((_) async {
      final prefs = await SharedPreferences.getInstance();
      final drafts = prefs.getStringList('feedback_drafts') ?? <String>[];
      final previous = <String>[];
      for (final item in drafts) {
        try {
          final map = jsonDecode(item) as Map<String, dynamic>;
          if (map['createdAt'] == createdAt) {
            previous.addAll(
              (map['attachments'] as List? ?? const []).whereType<String>(),
            );
          }
        } catch (_) {}
      }
      final dir = await getApplicationSupportDirectory();
      final saved = <String>[];
      for (var i = 0; i < attachments.length; i++) {
        final source = File(attachments[i].path);
        if (!await source.exists()) continue;
        final durablePrefix =
            '${dir.path}${Platform.pathSeparator}feedback-draft-';
        if (attachments[i].path.startsWith(durablePrefix)) {
          saved.add(attachments[i].path);
        } else {
          final target = File(
            '$durablePrefix${createdAt.hashCode}-$i-${source.uri.pathSegments.last}',
          );
          await source.copy(target.path);
          saved.add(target.path);
        }
      }
      final record = <String, Object>{
        'category': category,
        'email': email,
        'message': message,
        'attachments': saved,
        'createdAt': createdAt,
        'status': _draftStatus,
      };
      drafts.removeWhere((item) {
        try {
          return (jsonDecode(item) as Map<String, dynamic>)['createdAt'] ==
              createdAt;
        } catch (_) {
          return false;
        }
      });
      if (message.trim().isNotEmpty ||
          email.trim().isNotEmpty ||
          saved.isNotEmpty) {
        drafts.add(jsonEncode(record));
      }
      await prefs.setStringList('feedback_drafts', drafts);
      for (final path in previous) {
        if (!saved.contains(path)) {
          try {
            await File(path).delete();
          } catch (_) {}
        }
      }
    });
    await _draftWriteQueue;
  }

  Future<void> _removeCurrentDraft() async {
    final id = _draftCreatedAt;
    if (id == null) return;
    await _draftWriteQueue;
    final prefs = await SharedPreferences.getInstance();
    final drafts = prefs.getStringList('feedback_drafts') ?? <String>[];
    drafts.removeWhere((item) {
      try {
        final map = jsonDecode(item) as Map<String, dynamic>;
        if (map['createdAt'] != id) return false;
        return true;
      } catch (_) {
        return false;
      }
    });
    await prefs.setStringList('feedback_drafts', drafts);
    _draftCreatedAt = null;
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    if (!_submitting) unawaited(_persistDraft(allowUnmounted: true));
    _email.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _addImages() async {
    final remaining = 3 - _attachments.length;
    if (remaining <= 0) return;
    widget.onExternalFlow(true);
    try {
      final picked = await _imagePicker.pickMultiImage(limit: remaining);
      if (!mounted) return;
      setState(() => _attachments.addAll(picked.take(remaining)));
      await _persistDraft();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_uiText(context, 'Could not open the image picker.')),
          ),
        );
      }
    } finally {
      widget.onExternalFlow(false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.of(context).page,
    body: _SystemBarBackdrop(
      topColor: _androidUi ? _feedbackBlue : widget.accent,
      bodyColor: AppColors.of(context).page,
      child: Column(
        children: [
          _GreenHeader(
            title: _uiText(context, 'Feedback'),
            accent: _androidUi ? _feedbackBlue : widget.accent,
            onBack: _submitting ? () {} : widget.onBack,
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _uiText(context, 'Feedback Type'),
                      style: const TextStyle(
                        color: Color(0xff333333),
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  RadioGroup<String>(
                    groupValue: _category,
                    onChanged: (value) => setState(() => _category = value!),
                    child: Column(
                      children: [
                        for (final option in [
                          'Internet speed is slow',
                          'Cannot connect',
                          'Other',
                        ])
                          Container(
                            height: 56,
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: _category == option
                                    ? _feedbackBlue
                                    : Colors.transparent,
                                width: 1,
                              ),
                            ),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: _restoring || _submitting
                                  ? null
                                  : () {
                                      setState(() => _category = option);
                                      _scheduleDraftSave();
                                    },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        _uiText(context, option),
                                        style: const TextStyle(
                                          fontSize: 15,
                                          color: Color(0xff333333),
                                        ),
                                      ),
                                    ),
                                    Container(
                                      width: 24,
                                      height: 24,
                                      decoration: BoxDecoration(
                                        color: _category == option
                                            ? _feedbackBlue
                                            : Colors.white,
                                        shape: BoxShape.circle,
                                        border: _category == option
                                            ? null
                                            : Border.all(
                                                color: const Color(0xffc5c9d0),
                                                width: 1.5,
                                              ),
                                      ),
                                      child: _category == option
                                          ? const Icon(
                                              Icons.check,
                                              size: 17,
                                              color: Colors.white,
                                            )
                                          : null,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _uiText(context, 'Specific description of the problem'),
                      style: TextStyle(
                        color: AppColors.of(context).ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    height: 238,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _message,
                            enabled: !_submitting,
                            maxLines: null,
                            expands: true,
                            textAlignVertical: TextAlignVertical.top,
                            decoration: InputDecoration(
                              hintText: _uiText(
                                context,
                                'Please describe your issue in detail',
                              ),
                              hintStyle: const TextStyle(
                                color: Color(0xff999999),
                              ),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.only(top: 4),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          height: 62,
                          child: Row(
                            children: [
                              for (final file in _attachments)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: Stack(
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: Image.file(
                                          File(file.path),
                                          width: 54,
                                          height: 54,
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                      Positioned(
                                        right: 0,
                                        top: 0,
                                        child: GestureDetector(
                                          onTap: _submitting
                                              ? null
                                              : () {
                                                  setState(
                                                    () => _attachments.remove(
                                                      file,
                                                    ),
                                                  );
                                                  unawaited(_persistDraft());
                                                },
                                          child: const Icon(
                                            Icons.cancel,
                                            size: 18,
                                            color: Colors.black54,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (_attachments.length < 3)
                                InkWell(
                                  onTap: _submitting ? null : _addImages,
                                  child: Container(
                                    width: 62,
                                    height: 62,
                                    decoration: BoxDecoration(
                                      color: const Color(0xfff2f3f5),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: const [
                                        Icon(
                                          Icons.add,
                                          color: Color(0xff999999),
                                          size: 24,
                                        ),
                                        Text(
                                          'Add',
                                          style: TextStyle(
                                            fontSize: 9,
                                            color: Color(0xff999999),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _uiText(context, 'You can upload up to 3 images'),
                      style: const TextStyle(
                        color: Color(0xff999999),
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: _uiText(
                              context,
                              'Contact Information *',
                            ).replaceAll('*', '').trim(),
                          ),
                          const TextSpan(
                            text: ' *',
                            style: TextStyle(color: Colors.red),
                          ),
                        ],
                      ),
                      style: const TextStyle(
                        color: Color(0xff333333),
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 56,
                    child: TextField(
                      controller: _email,
                      enabled: !_submitting,
                      minLines: 2,
                      maxLines: 2,
                      keyboardType: TextInputType.emailAddress,
                      decoration: InputDecoration(
                        hintText: _uiText(
                          context,
                          'Email address, so that we can reply to you',
                        ),
                        hintStyle: const TextStyle(color: Color(0xff999999)),
                        filled: true,
                        fillColor: AppColors.of(context).surface,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: widget.accent,
                      ),
                      onPressed: _submitting
                          ? null
                          : () async {
                              final contact = _email.text.trim();
                              final validEmail = isValidFeedbackEmail(contact);
                              if (!validEmail || _message.text.trim().isEmpty) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      _uiText(
                                        context,
                                        'Enter a valid email and a description.',
                                      ),
                                    ),
                                  ),
                                );
                                return;
                              }
                              setState(() => _submitting = true);
                              widget.onSubmittingChanged(true);
                              try {
                                _draftTimer?.cancel();
                                await _persistDraft();
                                await _draftWriteQueue;
                                final submittedAttachments = _attachments
                                    .map((file) => file.path)
                                    .toList();
                                await _removeCurrentDraft();
                                await widget.onSubmit(
                                  _category,
                                  contact,
                                  _message.text.trim(),
                                  submittedAttachments,
                                );
                                if (mounted) {
                                  setState(() {
                                    _attachments.clear();
                                    _email.clear();
                                    _message.clear();
                                    _draftCreatedAt = null;
                                  });
                                }
                                for (final path in submittedAttachments) {
                                  try {
                                    await File(path).delete();
                                  } catch (_) {}
                                }
                              } catch (_) {
                                await _persistDraft();
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        _uiText(
                                          context,
                                          'Could not save or send feedback.',
                                        ),
                                      ),
                                    ),
                                  );
                                }
                              } finally {
                                if (mounted) {
                                  setState(() => _submitting = false);
                                }
                                widget.onSubmittingChanged(false);
                              }
                            },
                      child: _submitting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(_uiText(context, 'Submit')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _ConnectedPage extends StatelessWidget {
  const _ConnectedPage({
    required this.accent,
    required this.nodeName,
    required this.elapsed,
    required this.onBack,
    required this.onShare,
    required this.onDisconnect,
  });

  final Color accent;
  final String nodeName;
  final Duration elapsed;
  final VoidCallback onBack, onShare;
  final Future<void> Function() onDisconnect;

  @override
  Widget build(BuildContext context) {
    if (_androidUi) {
      return ReferenceConnectionReport(
        accent: accent,
        nodeName: nodeName,
        elapsed: elapsed,
        onBack: onBack,
        onShare: onShare,
      );
    }
    return Scaffold(
      backgroundColor: AppColors.of(context).page,
      body: _SystemBarBackdrop(
        topColor: accent,
        bodyColor: AppColors.of(context).page,
        child: SingleChildScrollView(
          child: Column(
            children: [
              Container(
                constraints: BoxConstraints(
                  minHeight: MediaQuery.sizeOf(context).height < 650
                      ? 245
                      : 285,
                ),
                width: double.infinity,
                color: accent,
                padding: const EdgeInsets.only(bottom: 44),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        onPressed: onBack,
                        icon: const Icon(
                          Icons.arrow_back_ios_new,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox.square(
                      dimension: 96,
                      child: CustomPaint(painter: _ReportSuccessPainter()),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        'Connection Successful',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Transform.translate(
                offset: const Offset(0, -25),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x16000000),
                          blurRadius: 12,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Connection Report',
                          style: TextStyle(
                            color: AppColors.of(context).ink,
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 15),
                        _reportRow(context, 'Country / server', nodeName),
                        const Divider(height: 18),
                        _reportRow(
                          context,
                          'Connected time',
                          _formatElapsed(elapsed),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: OutlinedButton.icon(
                  onPressed: onShare,
                  icon: const Icon(Icons.share_outlined),
                  label: Text(_uiText(context, 'Share connection')),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: accent,
                    minimumSize: const Size.fromHeight(48),
                    side: BorderSide(color: accent),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 18),
                child: SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: TextButton(
                    onPressed: onDisconnect,
                    child: Text(_uiText(context, 'Disconnect')),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _reportRow(BuildContext context, String label, String value) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: TextStyle(color: AppColors.of(context).muted, fontSize: 13),
        ),
      ),
      Flexible(
        child: Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.end,
          style: TextStyle(
            color: AppColors.of(context).ink,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    ],
  );
}

class _GreenHeader extends StatelessWidget {
  const _GreenHeader({
    required this.title,
    required this.accent,
    required this.onBack,
    this.trailing,
  });
  final String title;
  final Color accent;
  final VoidCallback onBack;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Container(
    height: _androidUi ? 48 : 54,
    color: accent,
    child: Row(
      children: [
        SizedBox(
          width: 78,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 15),
              child: SizedBox(
                width: 48,
                height: 48,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  onPressed: onBack,
                  icon: const Icon(
                    Icons.chevron_left,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: _androidUi ? FontWeight.w400 : FontWeight.w600,
            ),
          ),
        ),
        SizedBox(width: 78, child: trailing ?? const SizedBox()),
      ],
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {required this.color});
  final String title;
  final Color color;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 2, bottom: 5),
    child: Text(
      title,
      style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.w500),
    ),
  );
}

class _EmptyDirectory extends StatelessWidget {
  const _EmptyDirectory({required this.message, required this.onRetry});
  final String? message;
  final Future<void> Function() onRetry;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.cloud_off_outlined,
            color: AppColors.of(context).muted,
            size: 35,
          ),
          const SizedBox(height: 10),
          Text(
            message ?? _uiText(context, 'No VPN servers are available.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.of(context).muted),
          ),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: Text(_uiText(context, 'Retry')),
          ),
        ],
      ),
    ),
  );
}

String _countryName(String name) {
  final code = _countryCode(name);
  if (code == null) return isRussiaChannel ? 'Премиум' : 'Premium';
  return _translatedCountry(code);
}

String _displayNodeLabel(List<VpnNode> nodes, String host, String fallback) {
  if (host == 'Auto select') {
    return isRussiaChannel ? 'Автовыбор' : 'Auto select';
  }
  final selected = nodes.where((node) => node.host == host).firstOrNull;
  if (selected == null) return 'Free Node 1';
  if (selected.isPro) return _proNodeLabel(selected);
  return _freeNodeLabel(nodes, selected);
}

String _flagForLabel(String label) {
  final runes = label.runes.take(2).toList();
  if (runes.length == 2 &&
      runes.every((rune) => rune >= 0x1f1e6 && rune <= 0x1f1ff)) {
    return String.fromCharCodes(runes);
  }
  return '🌐';
}

String _freeNodeLabel(List<VpnNode> nodes, VpnNode selected) {
  final index = nodes.where((node) => !node.isPro).toList().indexOf(selected);
  return 'Free Node ${index < 0 ? 1 : index + 1}';
}

String _proNodeLabel(VpnNode node) {
  final code = _countryCode(node.country);
  final label = code == null
      ? (isRussiaChannel ? 'Премиум' : 'Premium')
      : _translatedCountry(code);
  return '${code == null ? '🌐' : _flagForCode(code)} $label';
}

const _countryNames = <String, String>{
  'US': 'United States',
  'GB': 'United Kingdom',
  'CA': 'Canada',
  'AU': 'Australia',
  'NZ': 'New Zealand',
  'DE': 'Germany',
  'FR': 'France',
  'IT': 'Italy',
  'ES': 'Spain',
  'PT': 'Portugal',
  'NL': 'Netherlands',
  'BE': 'Belgium',
  'CH': 'Switzerland',
  'AT': 'Austria',
  'SE': 'Sweden',
  'NO': 'Norway',
  'FI': 'Finland',
  'DK': 'Denmark',
  'PL': 'Poland',
  'CZ': 'Czechia',
  'IE': 'Ireland',
  'IS': 'Iceland',
  'GR': 'Greece',
  'RO': 'Romania',
  'BG': 'Bulgaria',
  'HU': 'Hungary',
  'UA': 'Ukraine',
  'RU': 'Russia',
  'TR': 'Turkey',
  'JP': 'Japan',
  'KR': 'South Korea',
  'SG': 'Singapore',
  'IN': 'India',
  'ID': 'Indonesia',
  'MY': 'Malaysia',
  'TH': 'Thailand',
  'VN': 'Vietnam',
  'PH': 'Philippines',
  'HK': 'Hong Kong',
  'TW': 'Taiwan',
  'CN': 'China',
  'AE': 'United Arab Emirates',
  'IL': 'Israel',
  'BR': 'Brazil',
  'AR': 'Argentina',
  'MX': 'Mexico',
  'ZA': 'South Africa',
  'EG': 'Egypt',
  'KZ': 'Kazakhstan',
};

const _countryAliases = <String, String>{
  'united states': 'US',
  'usa': 'US',
  'united kingdom': 'GB',
  'uk': 'GB',
  'canada': 'CA',
  'australia': 'AU',
  'new zealand': 'NZ',
  'germany': 'DE',
  'deutschland': 'DE',
  'france': 'FR',
  'italy': 'IT',
  'spain': 'ES',
  'portugal': 'PT',
  'netherlands': 'NL',
  'holland': 'NL',
  'belgium': 'BE',
  'switzerland': 'CH',
  'austria': 'AT',
  'sweden': 'SE',
  'norway': 'NO',
  'finland': 'FI',
  'helsinki': 'FI',
  'denmark': 'DK',
  'poland': 'PL',
  'czechia': 'CZ',
  'ireland': 'IE',
  'iceland': 'IS',
  'greece': 'GR',
  'romania': 'RO',
  'bulgaria': 'BG',
  'hungary': 'HU',
  'ukraine': 'UA',
  'russia': 'RU',
  'moscow': 'RU',
  'turkey': 'TR',
  'japan': 'JP',
  'south korea': 'KR',
  'singapore': 'SG',
  'india': 'IN',
  'indonesia': 'ID',
  'malaysia': 'MY',
  'thailand': 'TH',
  'vietnam': 'VN',
  'philippines': 'PH',
  'hong kong': 'HK',
  'taiwan': 'TW',
  'china': 'CN',
  'united arab emirates': 'AE',
  'israel': 'IL',
  'brazil': 'BR',
  'argentina': 'AR',
  'mexico': 'MX',
  'south africa': 'ZA',
  'egypt': 'EG',
  'kazakhstan': 'KZ',
};

String? _countryCode(String raw) {
  final normalized = raw.trim().toLowerCase();
  final codeMatch = RegExp(r'^([a-z]{2})(?:[-_/ ].*)?$').firstMatch(normalized);
  if (codeMatch != null) {
    final code = codeMatch.group(1)!.toUpperCase();
    return _countryNames.containsKey(code) ? code : null;
  }
  final alias = _countryAliases[normalized];
  if (alias != null) return alias;
  for (final separator in ['-', '/', ',']) {
    final index = normalized.indexOf(separator);
    if (index > 0) {
      return _countryAliases[normalized.substring(0, index).trim()];
    }
  }
  return null;
}

String _flagForCode(String code) =>
    String.fromCharCodes(code.codeUnits.map((unit) => 0x1F1E6 + unit - 65));

String _translatedCountry(String code) {
  const russian = <String, String>{
    'US': 'США',
    'GB': 'Великобритания',
    'DE': 'Германия',
    'FR': 'Франция',
    'IT': 'Италия',
    'ES': 'Испания',
    'PT': 'Португалия',
    'NL': 'Нидерланды',
    'CH': 'Швейцария',
    'AT': 'Австрия',
    'SE': 'Швеция',
    'NO': 'Норвегия',
    'FI': 'Финляндия',
    'DK': 'Дания',
    'PL': 'Польша',
    'CZ': 'Чехия',
    'IE': 'Ирландия',
    'GR': 'Греция',
    'UA': 'Украина',
    'RU': 'Россия',
    'TR': 'Турция',
    'JP': 'Япония',
    'KR': 'Южная Корея',
    'SG': 'Сингапур',
    'IN': 'Индия',
    'ID': 'Индонезия',
    'MY': 'Малайзия',
    'TH': 'Таиланд',
    'VN': 'Вьетнам',
    'PH': 'Филиппины',
    'HK': 'Гонконг',
    'TW': 'Тайвань',
    'CN': 'Китай',
    'AE': 'ОАЭ',
    'IL': 'Израиль',
    'BR': 'Бразилия',
    'MX': 'Мексика',
    'KZ': 'Казахстан',
  };
  return isRussiaChannel ? (russian[code] ?? 'Премиум') : _countryNames[code]!;
}

String _formatElapsed(Duration d) {
  final h = d.inHours.toString().padLeft(2, '0');
  final m = (d.inMinutes % 60).toString().padLeft(2, '0');
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$h:$m:$s';
}

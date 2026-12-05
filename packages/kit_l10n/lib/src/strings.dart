/// The languages the kit ships. Add a language by adding a map in [kitStrings] with every key.
enum KitLang { en, sw }

/// Every string the kit's own widgets and flows use. The keys are the contract: the test fails
/// if a language is missing one.
const Map<KitLang, Map<String, String>> kitStrings = {
  KitLang.en: {
    'common.loading': 'Loading',
    'common.retry': 'Try again',
    'common.cancel': 'Cancel',
    'common.confirm': 'Confirm',
    'common.empty': 'Nothing here yet',
    'common.error': 'Something went wrong',
    'common.offline': 'You are offline',
    'auth.signIn': 'Sign in',
    'auth.signOut': 'Sign out',
    'auth.expired': 'Your session ended. Sign in again.',
    'net.timeout': 'Request timed out',
    'net.noServer': 'No server address set.',
    'apps.title': 'Apps',
    'apps.soon': 'Soon',
    'apps.onlyYou': 'Only you',
  },
  KitLang.sw: {
    'common.loading': 'Inapakia',
    'common.retry': 'Jaribu tena',
    'common.cancel': 'Ghairi',
    'common.confirm': 'Thibitisha',
    'common.empty': 'Hakuna kitu hapa bado',
    'common.error': 'Kuna hitilafu',
    'common.offline': 'Huna mtandao',
    'auth.signIn': 'Ingia',
    'auth.signOut': 'Toka',
    'auth.expired': 'Kikao chako kimeisha. Ingia tena.',
    'net.timeout': 'Ombi limechukua muda mrefu',
    'net.noServer': 'Anwani ya seva haijawekwa.',
    'apps.title': 'Programu',
    'apps.soon': 'Inakuja',
    'apps.onlyYou': 'Wewe tu',
  },
};

class KitL10n {
  const KitL10n(this.lang);
  final KitLang lang;

  /// The string for [key] in the current language. A key missing in Swahili falls back to
  /// English; a key missing in both returns the key itself, so the gap is visible on screen.
  String t(String key) => kitStrings[lang]?[key] ?? kitStrings[KitLang.en]?[key] ?? key;

  /// Parses `sw`, `sw-KE`, `en_GB` and the like. Anything unknown is English.
  static KitLang parse(String? tag) {
    final head = (tag ?? '').toLowerCase().split(RegExp('[-_]')).first;
    return head == 'sw' ? KitLang.sw : KitLang.en;
  }
}
import '../l10n/l10n.dart';

/// The privacy policy on the web of Brewari, in the language in use. The
/// addresses are the ones the web gives its pages (`PATHS` in brewari-web).
Uri privacyPolicyLink() => Uri.https(
      'brewari.pages.dev',
      inLanguage(en: '/privacy/', ca: '/ca/privacitat/', es: '/es/privacidad/'),
    );

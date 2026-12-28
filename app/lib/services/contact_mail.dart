import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// The one support address for every mail the app opens (#707).
///
/// A placeholder from the design whose domain does not exist: replace it with
/// the address the maintainer gives on #634.
const String kContactEmail = 'support@allergycare.co.il';

/// Builds a `mailto:` link to [kContactEmail] with an optional [subject] and
/// [body].
///
/// The query is built by hand with [Uri.encodeComponent], so spaces become
/// `%20` and `&`, `=`, `+`, `?` and newlines are escaped. `queryParameters`
/// would encode spaces as `+`, which mail apps show literally.
Uri buildContactMailUri({String? subject, String? body}) {
  final params = <String>[
    if (subject != null && subject.isNotEmpty)
      'subject=${Uri.encodeComponent(subject)}',
    if (body != null && body.isNotEmpty) 'body=${Uri.encodeComponent(body)}',
  ];
  return Uri(
    scheme: 'mailto',
    path: kContactEmail,
    query: params.isEmpty ? null : params.join('&'),
  );
}

/// Opens [uri] in the user's mail app and reports whether anything opened.
///
/// Never asks the platform first whether the link can be opened: on Android
/// 11+ that check needs a `<queries>` manifest entry (#707). It launches
/// directly and returns false when the platform answers false, throws (Android
/// throws `ACTIVITY_NOT_FOUND` when no app handles the link) or has no plugin.
Future<bool> openContactMail(Uri uri) async {
  try {
    return await launchUrl(uri);
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

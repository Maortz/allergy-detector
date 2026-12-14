// PURE DART, NO IMPORTS (#435): the host-side manifest test loads it.
//
// Suite D test data: the text a case types and the synthetic scan-history
// entries HIS-02 records through `ScanHistoryService`. Fixture products,
// barcodes and personas stay in `support/fixtures/`.

abstract final class SuiteDData {
  /// FDB-02..04: the report details text (`report-issue.md` §4.5).
  static const reportDetails =
      'רשימת הרכיבים באריזה שונה מהמוצג באפליקציה (E2E)';

  /// FDB-03: the positive-control row's message, so a stored control row is
  /// never mistaken for a submitted report.
  static const reportControlMessage = 'שורת ביקורת של FDB-03 (E2E)';

  /// AIF-01: the two user turns sent to the scripted Gemini session.
  static const aiFirstMessage = 'הסריקה לא מציגה את המוצר הנכון';
  static const aiSecondMessage = 'במסך הסריקה, ציפיתי לראות את פרטי המוצר';

  /// CNT-02: the contact form values (`contact-us.md` §5.3).
  static const contactName = 'דנה בדיקה';
  static const contactEmail = 'dana.e2e@example.com';
  static const contactBadEmail = 'not-an-email';
  static const contactSubject = 'תמיכה טכנית';
  static const contactMessage = 'שאלה מבדיקה אוטומטית';

  /// HIS-02: synthetic entries recorded before the three real scans. Plus
  /// those three, they exceed `ScanHistoryService.maxEntries`.
  static const historySyntheticCount = 49;

  static String _nn(int n) => n.toString().padLeft(2, '0');

  /// `e2e-his02-NN`: never a fixture product id (a UUID).
  static String historySyntheticId(int n) => 'e2e-his02-${_nn(n)}';

  static String historySyntheticName(int n) => 'היסטוריה סינתטית ${_nn(n)}';
}

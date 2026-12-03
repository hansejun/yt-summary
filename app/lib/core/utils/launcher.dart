import 'package:url_launcher/url_launcher.dart';

/// 외부 앱/브라우저로 URL을 연다. 성공 여부를 반환한다.
/// https 링크는 iOS 유니버설 링크로 YouTube 앱이 설치돼 있으면 그쪽으로 열린다.
Future<bool> openExternalUrl(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return false;
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

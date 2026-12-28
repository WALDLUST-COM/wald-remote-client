import '../consts.dart';

/// Waldlust(DSK-07): Android 내부 저장공간(기기 앱이 홈 폴더로 쓰는 경로).
const kWaldAndroidHome = '/storage/emulated/0';

/// Waldlust(DSK-07): 홈 폴더를 요청했는데 답이 없을 때 대신 열 폴더. 없으면 null.
///
/// 1.5.18 이하 Android 앱은 화면 없이 서비스만 켜지면 홈 폴더가 비어 있어 답도 오류도 보내지 않는다.
/// 그 사이 홈 폴더를 받았거나([home]) 다른 폴더로 옮겼으면([moved]) 건드리지 않는다.
String? waldHomeFallback({
  required bool isLocal,
  required String? platform,
  required String home,
  required bool moved,
}) {
  if (isLocal || platform != kPeerPlatformAndroid) return null;
  if (home.isNotEmpty || moved) return null;
  return kWaldAndroidHome;
}

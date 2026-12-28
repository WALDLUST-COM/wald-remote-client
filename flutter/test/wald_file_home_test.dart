import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/file_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/wald_file_home.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

class _FakePeer extends Fake implements PeerInfo {
  _FakePeer(this.platform);
  @override
  final String platform;
}

class _FakeFfiModel extends Fake implements FfiModel {
  _FakeFfiModel(this.pi);
  @override
  final PeerInfo pi;
}

class _FakeFFI extends Fake implements FFI {
  _FakeFFI(String platform) : ffiModel = _FakeFfiModel(_FakePeer(platform));
  @override
  final FfiModel ffiModel;
}

/// 홈("") 요청에는 답하지 않고(시간 초과) 나머지 경로는 연다.
class _FakeFetcher extends FileFetcher {
  _FakeFetcher() : super(() => UuidValue(const Uuid().v4()));
  final requested = <String>[];
  void Function()? onHomeRequest;

  @override
  Future<FileDirectory> fetchDirectory(
      String path, bool isLocal, bool showHidden) async {
    requested.add(path);
    if (path.isEmpty) {
      onHomeRequest?.call();
      throw 'Failed to read dir, timeout';
    }
    return FileDirectory()..path = path;
  }
}

void main() {
  late _FakeFetcher fetcher;
  late _FakeFFI ffi;

  FileController controller(String platform) {
    fetcher = _FakeFetcher();
    ffi = _FakeFFI(platform);
    return FileController(
        isLocal: false,
        getSessionID: fetcher.getSessionID,
        rootState: WeakReference(ffi),
        jobController: JobController(fetcher.getSessionID, () => null),
        fileFetcher: fetcher,
        getOtherSideDirectoryData: () => throw UnimplementedError());
  }

  test('home button opens internal storage when Android does not answer',
      () async {
    final c = controller(kPeerPlatformAndroid);
    c.goToHomeDirectory();
    await pumpEventQueue();
    expect(fetcher.requested, ['', kWaldAndroidHome]);
    expect(c.directory.value.path, kWaldAndroidHome);
    expect(c.homePath, kWaldAndroidHome);
  });

  test('parent of an empty path goes home, not to "."', () async {
    final c = controller(kPeerPlatformAndroid);
    c.goToParentDirectory();
    await pumpEventQueue();
    expect(fetcher.requested, isNot(contains('.')));
    expect(c.directory.value.path, kWaldAndroidHome);
  });

  test('parent of a real path is unchanged', () async {
    final c = controller(kPeerPlatformAndroid);
    c.directory.value = FileDirectory()..path = '$kWaldAndroidHome/Download';
    c.goToParentDirectory();
    await pumpEventQueue();
    expect(fetcher.requested, [kWaldAndroidHome]);
  });

  test('home answered by the device wins over the fallback', () async {
    final c = controller(kPeerPlatformAndroid);
    // 실제 응답은 initDirAndHome 으로 와서 홈과 목록을 채우고, "" 요청 자체는 시간 초과로 끝난다.
    fetcher.onHomeRequest = () {
      c.homePath = '/storage/emulated/10';
      c.directory.value = FileDirectory()..path = '/storage/emulated/10';
    };
    c.goToHomeDirectory();
    await pumpEventQueue();
    expect(fetcher.requested, ['']);
    expect(c.directory.value.path, '/storage/emulated/10');
  });

  test('a folder opened while waiting is not replaced', () async {
    final c = controller(kPeerPlatformAndroid);
    fetcher.onHomeRequest =
        () => c.directory.value = FileDirectory()..path = '/sdcard/Download';
    c.goToHomeDirectory();
    await pumpEventQueue();
    expect(c.directory.value.path, '/sdcard/Download');
  });

  test('other platforms get no fallback', () async {
    final c = controller(kPeerPlatformWindows);
    c.goToHomeDirectory();
    await pumpEventQueue();
    expect(fetcher.requested, ['']);
    expect(c.directory.value.path, '');
  });
}

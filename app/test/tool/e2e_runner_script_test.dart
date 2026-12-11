// Tests for scripts/e2e/run.sh (issue #431). They run the REAL script with
// stub executables first on PATH, so no Docker, emulator, Chrome or Supabase
// is ever touched. includeParentEnvironment is false so a run inside the
// docker/ dev container (ALLERGY_DEV_CONTAINER=1, /.dockerenv) still tests
// the host path.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final String runnerPath = File('../scripts/e2e/run.sh').absolute.path;

const String webContainerMessage =
    'Docker / Supabase not reachable in container — run E2E on the host (see #489)';
const String androidContainerMessage = 'emulator not available in container';

Future<int> freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

class RunnerEnv {
  RunnerEnv._(this.root, this.apiPort, this.driverPort);

  final Directory root;
  final int apiPort;
  final int driverPort;

  String get stubs => '${root.path}/stubs';
  String get state => '${root.path}/state';
  String get artifacts => '${root.path}/artifacts';
  String get workdir => '${root.path}/stack';
  String get envFile => '${root.path}/e2e.env.json';
  String get chrome => '${root.path}/chrome';
  String get chromedriver => '${root.path}/chromedriver';
  String get kvm => '${root.path}/kvm';
  String get sdk => '${root.path}/sdk';

  static Future<RunnerEnv> create() async {
    final root = await Directory.systemTemp.createTemp('e2e_runner_test');
    final env = RunnerEnv._(root, await freePort(), await freePort());
    for (final dir in [env.stubs, env.state, '${env.workdir}/supabase', '${env.sdk}/emulator']) {
      Directory(dir).createSync(recursive: true);
    }
    File('${env.workdir}/supabase/config.toml').writeAsStringSync(
      'project_id = "e2e-runner-test"\n\n[api]\nenabled = true\nport = ${env.apiPort}\n\n[db]\nport = 1\n',
    );
    File(env.kvm).writeAsStringSync('');
    const log = r'echo "$(basename "$0") $*" >> "$STUB_STATE/calls.log"';
    env.stub('${env.stubs}/docker', '''
$log
case "\$1" in
  info) exit "\${STUB_DOCKER_INFO_EXIT:-0}" ;;
  inspect) if [ -e "\$STUB_STATE/running" ]; then echo true; else echo false; fi ;;
esac
exit 0''');
    env.stub('${env.stubs}/supabase', '''
$log
case " \$* " in
  *" start "*) touch "\$STUB_STATE/running" ;;
  *" stop "*) rm -f "\$STUB_STATE/running" ;;
  *" status "*) printf 'API_URL="%s"\\nANON_KEY="anon-key"\\nSERVICE_ROLE_KEY="service-key"\\n' "\${STUB_API_URL:-http://127.0.0.1:\$STUB_API_PORT}" ;;
esac
exit 0''');
    env.stub('${env.stubs}/flutter',
        'echo "flutter \$* | pwd=\$PWD | shots=\${E2E_SCREENSHOT_DIR:-} | outputs=\${FLUTTER_TEST_OUTPUTS_DIR:-}" >> "\$STUB_STATE/calls.log"\n'
        'exit "\${STUB_FLUTTER_EXIT:-0}"');
    env.stub('${env.stubs}/dart', '$log\nexit 0');
    // "Ready" only once the chromedriver stub has logged, so a fast run can
    // never kill it before its calls.log line exists.
    env.stub('${env.stubs}/curl', r'exec grep -q "^chromedriver " "$STUB_STATE/calls.log"');
    env.stub('${env.stubs}/adb', '''
$log
case "\$*" in
  devices) printf 'List of devices attached\\n'; if [ -n "\${STUB_ADB_DEVICES:-}" ]; then printf '%b\\n' "\$STUB_ADB_DEVICES"; fi ;;
  *"emulator-5584 wait-for-device"*) for i in \$(seq 50); do grep -q "^emulator -avd" "\$STUB_STATE/calls.log" 2>/dev/null && break; sleep 0.1; done ;;
  *"getprop sys.boot_completed"*) echo 1 ;;
esac
exit 0''');
    env.stub('${env.sdk}/emulator/emulator', '''
$log
if [ "\$1" = "-list-avds" ]; then printf '%s\\n' "\${STUB_AVDS:-pixel}"; fi
exit 0''');
    env.stub(env.chrome, 'echo "Google Chrome for Testing \${STUB_CHROME_VERSION:-158.0.8127.107}"');
    env.stub(env.chromedriver, '''
if [ "\$1" = "--version" ]; then echo "ChromeDriver \${STUB_DRIVER_VERSION:-158.0.8127.107} (deadbeef)"; exit 0; fi
$log
exec sleep 30''');
    return env;
  }

  void stub(String path, String body) {
    File(path).writeAsStringSync('#!/bin/bash\n$body\n');
    Process.runSync('chmod', ['+x', path]);
  }

  String get calls {
    final f = File('$state/calls.log');
    return f.existsSync() ? f.readAsStringSync() : '';
  }

  List<String> callLines(String prefix) =>
      calls.split('\n').where((l) => l.startsWith(prefix)).toList();

  /// The single timestamped run directory under [artifacts].
  Directory get runDir {
    final dirs = Directory(artifacts).listSync().whereType<Directory>().toList();
    expect(dirs, hasLength(1));
    expect(dirs.single.path.split('/').last, matches(RegExp(r'^\d{8}T\d{6}Z$')));
    return dirs.single;
  }

  Future<ProcessResult> run(List<String> args, {Map<String, String> env = const {}}) {
    return Process.run(
      '/bin/bash',
      [runnerPath, ...args],
      includeParentEnvironment: false,
      environment: {
        'PATH': '$stubs:/usr/bin:/bin',
        'HOME': root.path,
        'STUB_STATE': state,
        'STUB_API_PORT': '$apiPort',
        'E2E_DOCKERENV': '${root.path}/no-dockerenv',
        'E2E_ARTIFACTS_ROOT': artifacts,
        'SUPABASE_WORKDIR': workdir,
        'E2E_ENV_FILE': envFile,
        'CHROME_EXECUTABLE': chrome,
        'CHROMEDRIVER': chromedriver,
        'E2E_CHROMEDRIVER_PORT': '$driverPort',
        'ANDROID_HOME': sdk,
        'E2E_KVM_DEVICE': kvm,
        'E2E_BOOT_TIMEOUT': '10',
        ...env,
      },
    );
  }

  void dispose() => root.deleteSync(recursive: true);
}

void main() {
  late RunnerEnv e;
  setUp(() async => e = await RunnerEnv.create());
  tearDown(() => e.dispose());

  group('usage', () {
    test('--help prints usage and exits 0', () async {
      final r = await e.run(['--help']);
      expect(r.exitCode, 0);
      expect(r.stdout, contains('Usage: scripts/e2e/run.sh <web|android|all|goldens> [--keep] [suite ...]'));
    });
    test('no target exits 2', () async {
      expect((await e.run([])).exitCode, 2);
    });
    test('unknown target exits 2', () async {
      final r = await e.run(['bogus']);
      expect(r.exitCode, 2);
      expect(r.stderr, contains("unknown target 'bogus'"));
    });
    test('unknown option exits 2', () async {
      final r = await e.run(['web', '--bogus']);
      expect(r.exitCode, 2);
      expect(r.stderr, contains("unknown option '--bogus'"));
    });
    test('missing suite exits 2 before touching the backend', () async {
      final r = await e.run(['web', 'nope_test.dart']);
      expect(r.exitCode, 2);
      expect(r.stderr, contains('suite not found: nope_test.dart'));
      expect(e.calls, isNot(contains('supabase')));
    });
    test('goldens rejects suite arguments', () async {
      expect((await e.run(['goldens', 'e2e_poc_test.dart'])).exitCode, 2);
    });
  });

  group('dev container', () {
    test('web fails fast via ALLERGY_DEV_CONTAINER', () async {
      final r = await e.run(['web'], env: {'ALLERGY_DEV_CONTAINER': '1'});
      expect(r.exitCode, 3);
      expect(r.stderr, contains(webContainerMessage));
      expect(e.calls, isEmpty);
    });
    test('android fails fast via the /.dockerenv marker', () async {
      final marker = File('${e.root.path}/dockerenv')..writeAsStringSync('');
      final r = await e.run(['android'], env: {'E2E_DOCKERENV': marker.path});
      expect(r.exitCode, 3);
      expect(r.stderr, contains(androidContainerMessage));
      expect(e.calls, isEmpty);
    });
    test('all fails fast with the web message', () async {
      final r = await e.run(['all'], env: {'ALLERGY_DEV_CONTAINER': '1'});
      expect(r.exitCode, 3);
      expect(r.stderr, contains(webContainerMessage));
    });
    test('--help still works in the container', () async {
      expect((await e.run(['web', '--help'], env: {'ALLERGY_DEV_CONTAINER': '1'})).exitCode, 0);
    });
    test('goldens runs in the container', () async {
      final r = await e.run(['goldens'], env: {'ALLERGY_DEV_CONTAINER': '1'});
      expect(r.exitCode, 0);
      expect(e.callLines('flutter test --tags golden'), hasLength(1));
    });
  });

  group('goldens', () {
    test('runs flutter test --tags golden from app/ with a JSON report', () async {
      final r = await e.run(['goldens']);
      expect(r.exitCode, 0);
      final dir = e.runDir.path;
      final line = e.callLines('flutter ').single;
      expect(line, contains('flutter test --tags golden --file-reporter json:$dir/goldens/results.json'));
      expect(line, matches(RegExp(r'pwd=\S+/app ')));
      expect(File('$dir/goldens/flutter_test.log').existsSync(), isTrue);
      expect(r.stdout, contains('E2E artifacts: $dir'));
      expect(e.calls, isNot(contains('docker')));
    });
    test('a golden failure exits 1', () async {
      expect((await e.run(['goldens'], env: {'STUB_FLUTTER_EXIT': '1'})).exitCode, 1);
    });
  });
}

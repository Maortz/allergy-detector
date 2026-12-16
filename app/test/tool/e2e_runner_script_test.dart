// Tests for scripts/e2e/run.sh (issue #431). They run the REAL script with
// stub executables first on PATH, so no Docker, emulator, Chrome or Supabase
// is ever touched. includeParentEnvironment is false so a run inside the
// docker/ dev container (ALLERGY_DEV_CONTAINER=1, /.dockerenv) still tests
// the host path. The dev-container path (`web` -> external backend through a
// socat forward, #489) is tested with ALLERGY_DEV_CONTAINER=1 and stubs.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final String runnerPath = File('../scripts/e2e/run.sh').absolute.path;

const String androidContainerMessage = 'emulator not available in container';

const String noKeyNote = 'e2e: E2E_SERVICE_ROLE_KEY is not set';

/// The `--dart-define-from-file=` paths of one logged `flutter drive` line.
List<String> defineFiles(String drive) => RegExp(r'--dart-define-from-file=(\S+)')
    .allMatches(drive)
    .map((m) => m.group(1)!)
    .toList();

/// Returns [count] distinct free loopback ports. Every socket stays bound until all ports are read, so the OS cannot hand out one port twice (#513).
Future<List<int>> freePorts(int count) async {
  final sockets = <ServerSocket>[];
  try {
    for (var i = 0; i < count; i++) {
      sockets.add(await ServerSocket.bind(InternetAddress.loopbackIPv4, 0));
    }
    return [for (final s in sockets) s.port];
  } finally {
    for (final s in sockets) {
      await s.close();
    }
  }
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
    final ports = await freePorts(2);
    final env = RunnerEnv._(root, ports[0], ports[1]);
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
        'echo "flutter \$* | pwd=\$PWD | shots=\${E2E_SCREENSHOT_DIR:-} | outputs=\${FLUTTER_TEST_OUTPUTS_DIR:-} | svc-env=\${E2E_SERVICE_ROLE_KEY+set}" >> "\$STUB_STATE/calls.log"\n'
        'for a in "\$@"; do case "\$a" in --dart-define-from-file=*/harness.env.json) cp "\${a#*=}" "\$STUB_STATE/harness.json" ;; esac; done\n'
        'exit "\${STUB_FLUTTER_EXIT:-0}"');
    env.stub('${env.stubs}/dart', '''
$log
if [ "\$1" = scripts/e2e-report.dart ]; then exit "\${STUB_REPORT_EXIT:-0}"; fi
exit 0''');
    // "Ready" only once the chromedriver stub has logged, so a fast run can
    // never kill it before its calls.log line exists.
    env.stub('${env.stubs}/curl', '''
case "\$*" in
  *"/auth/v1/health"*)
    $log
    if [ -n "\${STUB_WAIT_FORWARD:-}" ]; then for i in \$(seq 50); do grep -q "^socat " "\$STUB_STATE/calls.log" 2>/dev/null && break; sleep 0.1; done; fi
    printf '%s' "\${STUB_BACKEND_HTTP:-200}"
    exit 0 ;;
esac
exec grep -q "^chromedriver " "\$STUB_STATE/calls.log"''');
    env.stub('${env.stubs}/socat', '''
$log
echo \$\$ > "\$STUB_STATE/socat.pid"
exec sleep 30''');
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

  /// Writes the env file a host `just e2e-up` would have written.
  void writeEnvFile([String? url]) => File(envFile).writeAsStringSync(
        '{\n  "SUPABASE_URL": "${url ?? 'http://127.0.0.1:$apiPort'}",\n  "SUPABASE_KEY": "anon-key"\n}\n',
      );

  /// The single timestamped run directory under [artifacts].
  Directory get runDir {
    final dirs = Directory(artifacts).listSync().whereType<Directory>().toList();
    expect(dirs, hasLength(1));
    expect(dirs.single.path.split('/').last, matches(RegExp(r'^\d{8}T\d{6}Z$')));
    return dirs.single;
  }

  /// Fails if any file under [artifacts] contains [secret].
  void expectArtifactsFree(String secret) {
    for (final f in Directory(artifacts).listSync(recursive: true).whereType<File>()) {
      expect(f.readAsStringSync(), isNot(contains(secret)), reason: f.path);
    }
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

  group('freePorts (#513)', () {
    test('RunnerEnv gets distinct api and chromedriver ports', () {
      expect(e.apiPort, isNot(e.driverPort));
    });
    // Deterministic: a close-then-bind freePorts fails this on every run, not
    // only when the OS happens to hand out the same port twice.
    test('holds earlier sockets while binding the next', () async {
      final held = <int>[];
      final ports = await IOOverrides.runZoned(
        () => freePorts(3),
        serverSocketBind: (address, port,
            {backlog = 0, v6Only = false, shared = false}) async {
          for (final p in held) {
            // RawServerSocket.bind is not routed through IOOverrides, so this
            // is a real bind on a port freePorts has already taken.
            RawServerSocket? reused;
            try {
              reused = await RawServerSocket.bind(address, p);
            } on SocketException {
              // Expected: the earlier socket still holds the port.
            }
            if (reused != null) {
              await reused.close();
              fail('port $p was released before socket ${held.length + 1} was bound');
            }
          }
          // Zone.root has no IOOverrides, so this is the real bind.
          final socket = await Zone.root.run(() => ServerSocket.bind(address, port,
              backlog: backlog, v6Only: v6Only, shared: shared));
          held.add(socket.port);
          return socket;
        },
      );
      expect(held, hasLength(3));
      expect(ports, held);
    });
    test('ports are released when it returns', () async {
      for (final port in await freePorts(2)) {
        final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
        await socket.close();
      }
    });
  });

  group('usage', () {
    test('--help prints usage and exits 0', () async {
      final r = await e.run(['--help']);
      expect(r.exitCode, 0);
      expect(r.stdout, contains('Usage: scripts/e2e/run.sh <web|android|all|goldens> [--keep] [--external-backend] [suite ...]'));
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
    test('goldens rejects --external-backend', () async {
      final r = await e.run(['goldens', '--external-backend']);
      expect(r.exitCode, 2);
      expect(r.stderr, contains('--external-backend does not apply to goldens'));
    });
  });

  group('dev container', () {
    const poc = 'integration_test/e2e_poc_test.dart';
    const container = {'ALLERGY_DEV_CONTAINER': '1', 'E2E_BACKEND_HOST': 'localhost', 'STUB_WAIT_FORWARD': '1'};
    bool alive(String pidFile) => Process.runSync('kill', ['-0', File(pidFile).readAsStringSync().trim()]).exitCode == 0;

    test('web uses the host backend through a socat forward', () async {
      e.writeEnvFile();
      final r = await e.run(['web', poc], env: container);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(e.callLines('socat').single,
          'socat TCP-LISTEN:${e.apiPort},bind=127.0.0.1,fork,reuseaddr TCP:localhost:${e.apiPort}');
      expect(r.stdout, contains('e2e: forwarding 127.0.0.1:${e.apiPort} -> localhost:${e.apiPort} (socat)'));
      expect(e.callLines('supabase'), isEmpty);
      expect(r.stdout, contains(noKeyNote));
      expect(e.callLines('docker'), isEmpty);
      expect(e.callLines('dart scripts/seed-e2e.dart'), isEmpty);
      expect(e.callLines('flutter drive').single, contains('--dart-define-from-file=${e.envFile}'));
      expect(alive('${e.state}/socat.pid'), isFalse);
    });
    test('the forward is stopped after a failing suite and with --keep', () async {
      e.writeEnvFile();
      final r = await e.run(['web', '--keep', poc], env: {...container, 'STUB_FLUTTER_EXIT': '1'});
      expect(r.exitCode, 1);
      expect(alive('${e.state}/socat.pid'), isFalse);
    });
    test('web reuses a forward that already listens on the API port', () async {
      e.writeEnvFile();
      final busy = await ServerSocket.bind(InternetAddress.loopbackIPv4, e.apiPort);
      addTearDown(busy.close);
      final r = await e.run(['web', poc], env: {...container, 'STUB_WAIT_FORWARD': ''});
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(e.callLines('socat'), isEmpty);
      expect(e.callLines('curl'), hasLength(1));
    });
    test('web fails clearly when the host stack is down', () async {
      e.writeEnvFile();
      final r = await e.run(['web', poc], env: {...container, 'STUB_BACKEND_HTTP': '000'});
      expect(r.exitCode, 3);
      expect(r.stderr, contains(
          'external Supabase backend not reachable at http://127.0.0.1:${e.apiPort} (forwarded to localhost:${e.apiPort}) — on the host run: just e2e-up, then just e2e-seed'));
      expect(e.callLines('chromedriver'), isEmpty);
      expect(e.callLines('flutter drive'), isEmpty);
      expect(alive('${e.state}/socat.pid'), isFalse);
    });
    test('web without the host env file names the host steps', () async {
      final r = await e.run(['web', poc], env: container);
      expect(r.exitCode, 3);
      expect(r.stderr, contains('${e.envFile} not found — bring the backend up on the host first'));
      expect(e.calls, isEmpty);
    });
    test('web in a container without extra_hosts', () async {
      e.writeEnvFile();
      final r = await e.run(['web', poc], env: {...container, 'E2E_BACKEND_HOST': 'no-such-host.invalid'});
      expect(r.exitCode, 3);
      expect(r.stderr, contains('no-such-host.invalid does not resolve — recreate the container'));
      expect(e.calls, isEmpty);
    });
    test('android fails fast via the /.dockerenv marker', () async {
      final marker = File('${e.root.path}/dockerenv')..writeAsStringSync('');
      final r = await e.run(['android'], env: {'E2E_DOCKERENV': marker.path});
      expect(r.exitCode, 3);
      expect(r.stderr, contains(androidContainerMessage));
      expect(e.calls, isEmpty);
    });
    test('all fails fast with the emulator message', () async {
      final r = await e.run(['all'], env: {'ALLERGY_DEV_CONTAINER': '1'});
      expect(r.exitCode, 3);
      expect(r.stderr, contains(androidContainerMessage));
      expect(e.calls, isEmpty);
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

  group('external backend', () {
    const poc = 'integration_test/e2e_poc_test.dart';

    test('web skips up, reset and seed and checks the stack first', () async {
      e.writeEnvFile();
      final r = await e.run(['web', '--external-backend', poc]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(e.callLines('supabase'), isEmpty);
      expect(e.callLines('docker'), isEmpty);
      expect(e.callLines('dart scripts/seed-e2e.dart'), isEmpty);
      expect(e.callLines('socat'), isEmpty);
      expect(e.callLines('curl').single, contains('http://127.0.0.1:${e.apiPort}/auth/v1/health'));
      final calls = e.calls;
      expect(calls.indexOf('curl'), lessThan(calls.indexOf('chromedriver --port')));
      final drive = e.callLines('flutter drive').single;
      expect(drive, contains('--dart-define-from-file=${e.envFile}'));
      expect(drive, contains('--dart-define=E2E=true'));
      expect(r.stdout, contains('e2e: using the external backend at http://127.0.0.1:${e.apiPort} (no up / reset / seed)'));
      expect(File('${e.runDir.path}/summary.txt').readAsStringSync(), contains('PASS web e2e_poc_test'));
    });
    test('a localhost env file works and is probed on 127.0.0.1', () async {
      e.writeEnvFile('http://localhost:${e.apiPort}');
      final r = await e.run(['web', '--external-backend', poc]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(e.callLines('curl').single, contains('http://127.0.0.1:${e.apiPort}/auth/v1/health'));
    });
    test('missing env file exits 3 before anything runs', () async {
      final r = await e.run(['web', '--external-backend', poc]);
      expect(r.exitCode, 3);
      expect(r.stderr, contains('${e.envFile} not found — bring the backend up on the host first: just e2e-up, then just e2e-seed'));
      expect(e.calls, isEmpty);
    });
    test('a non-local env file is refused', () async {
      e.writeEnvFile('https://prod.example.supabase.co');
      final r = await e.run(['web', '--external-backend', poc]);
      expect(r.exitCode, 3);
      expect(r.stderr, contains('${e.envFile} does not point at a local stack'));
      expect(e.callLines('flutter drive'), isEmpty);
    });
    test('a stack that is down exits 3 before chromedriver', () async {
      e.writeEnvFile();
      final r = await e.run(['web', '--external-backend', poc], env: {'STUB_BACKEND_HTTP': '000'});
      expect(r.exitCode, 3);
      expect(r.stderr, contains('external Supabase backend not reachable at http://127.0.0.1:${e.apiPort} — on the host run: just e2e-up, then just e2e-seed'));
      expect(e.callLines('chromedriver'), isEmpty);
      expect(e.callLines('flutter drive'), isEmpty);
      expect(r.stdout, contains('E2E artifacts:'));
    });
    test('android reverses the env file port and never stops a stack', () async {
      e.writeEnvFile();
      final r = await e.run(['android', '--external-backend', poc]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(e.calls, contains('adb -s emulator-5584 reverse tcp:${e.apiPort} tcp:${e.apiPort}'));
      expect(e.callLines('supabase'), isEmpty);
    });
    test('finds Chrome for Testing under the system root (dev image layout)', () async {
      e.writeEnvFile();
      final cft = '${e.root.path}/opt-cft/158.0.8127.107';
      Directory('$cft/chrome-linux64').createSync(recursive: true);
      Directory('$cft/chromedriver-linux64').createSync(recursive: true);
      File(e.chrome).copySync('$cft/chrome-linux64/chrome');
      File(e.chromedriver).copySync('$cft/chromedriver-linux64/chromedriver');
      Process.runSync('chmod', ['+x', '$cft/chrome-linux64/chrome', '$cft/chromedriver-linux64/chromedriver']);
      final r = await e.run(['web', '--external-backend', poc], env: {
        'CHROME_EXECUTABLE': '',
        'CHROMEDRIVER': '',
        'E2E_CFT_SYSTEM_ROOT': '${e.root.path}/opt-cft',
      });
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(e.callLines('flutter drive').single, contains('--chrome-binary=$cft/chrome-linux64/chrome'));
      expect(e.callLines('chromedriver'), hasLength(1));
    });
    test('(a) without E2E_SERVICE_ROLE_KEY: no harness file and a note (#528)', () async {
      e.writeEnvFile();
      final r = await e.run(['web', '--external-backend', poc]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(e.callLines('supabase'), isEmpty);
      expect(defineFiles(e.callLines('flutter drive').single), [e.envFile]);
      expect(r.stdout, contains(noKeyNote));
      expect(r.stdout, contains('docs/testing/e2e-runner.md'));
    });
    test('(b) E2E_SERVICE_ROLE_KEY becomes a private harness file without the supabase CLI (#528)', () async {
      e.writeEnvFile();
      final r = await e.run(['web', '--external-backend', poc], env: {'E2E_SERVICE_ROLE_KEY': 'service-key'});
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(e.callLines('supabase'), isEmpty);
      final drive = e.callLines('flutter drive').single;
      final files = defineFiles(drive);
      expect(files, hasLength(2));
      expect(files.first, e.envFile);
      expect(files.last, endsWith('/harness.env.json'));
      expect(files.last, isNot(startsWith(e.artifacts)));
      expect(File(files.last).existsSync(), isFalse);
      expect(jsonDecode(File('${e.state}/harness.json').readAsStringSync()),
          {'E2E_SERVICE_ROLE_KEY': 'service-key'});
      expect(drive, isNot(contains('service-key')));
      expect(drive, isNot(contains('svc-env=set')));
      expect(r.stdout, isNot(contains(noKeyNote)));
      expect(File(e.envFile).readAsStringSync(), isNot(contains('service-key')));
      e.expectArtifactsFree('service-key');
    });
    test('(c) a malformed E2E_SERVICE_ROLE_KEY exits 3 before any suite (#528)', () async {
      e.writeEnvFile();
      final r = await e.run(['web', '--external-backend', poc], env: {'E2E_SERVICE_ROLE_KEY': 'bad key"x'});
      expect(r.exitCode, 3);
      expect(r.stderr, contains('e2e: E2E_SERVICE_ROLE_KEY was rejected — see '));
      expect(e.callLines('supabase'), isEmpty);
      expect(e.callLines('chromedriver'), isEmpty);
      expect(e.callLines('flutter drive'), isEmpty);
      e.expectArtifactsFree('bad key');
    });
    test('(c) a multi-line E2E_SERVICE_ROLE_KEY is rejected, not truncated to its first line (#528)', () async {
      e.writeEnvFile();
      final r = await e.run(['web', '--external-backend', poc],
          env: {'E2E_SERVICE_ROLE_KEY': 'goodprefix\nbad key"x with spaces'});
      expect(r.exitCode, 3);
      expect(r.stderr, contains('e2e: E2E_SERVICE_ROLE_KEY was rejected — see '));
      expect(e.callLines('chromedriver'), isEmpty);
      expect(e.callLines('flutter drive'), isEmpty);
      expect(File('${e.state}/harness.json').existsSync(), isFalse);
      e.expectArtifactsFree('goodprefix');
      e.expectArtifactsFree('bad key');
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
      expect(e.callLines('dart scripts/e2e-report.dart'), isEmpty);
    });
    test('a golden failure exits 1', () async {
      expect((await e.run(['goldens'], env: {'STUB_FLUTTER_EXIT': '1'})).exitCode, 1);
    });
  });

  group('preflight', () {
    test('Docker not running', () async {
      final r = await e.run(['web'], env: {'STUB_DOCKER_INFO_EXIT': '1'});
      expect(r.exitCode, 3);
      expect(r.stderr, contains('Docker is not running'));
      expect(e.calls, isNot(contains('supabase --workdir')));
    });
    test('API port busy while the stack is down', () async {
      final busy = await ServerSocket.bind(InternetAddress.loopbackIPv4, e.apiPort);
      addTearDown(busy.close);
      final r = await e.run(['web']);
      expect(r.exitCode, 3);
      expect(r.stderr, contains('port ${e.apiPort} is busy'));
    });
    test("a running stack's own port is not reported busy", () async {
      File('${e.state}/running').writeAsStringSync('');
      final busy = await ServerSocket.bind(InternetAddress.loopbackIPv4, e.apiPort);
      addTearDown(busy.close);
      final r = await e.run(['web'], env: {'STUB_DRIVER_VERSION': '157.0.1.2'});
      expect(r.exitCode, 3);
      expect(r.stderr, isNot(contains('is busy')));
      expect(r.stderr, contains('different major versions'));
    });
    test('CHROME_EXECUTABLE that is not executable', () async {
      final r = await e.run(['web'], env: {'CHROME_EXECUTABLE': '${e.root.path}/missing-chrome'});
      expect(r.exitCode, 3);
      expect(r.stderr, contains('CHROME_EXECUTABLE=${e.root.path}/missing-chrome is not an executable file'));
    });
    test('Chrome / chromedriver major version mismatch', () async {
      final r = await e.run(['web'], env: {'STUB_DRIVER_VERSION': '157.0.1.2'});
      expect(r.exitCode, 3);
      expect(r.stderr, contains('Chrome 158.0.8127.107 and chromedriver 157.0.1.2 have different major versions'));
    });
    test('chromedriver port busy', () async {
      final busy = await ServerSocket.bind(InternetAddress.loopbackIPv4, e.driverPort);
      addTearDown(busy.close);
      final r = await e.run(['web']);
      expect(r.exitCode, 3);
      expect(r.stderr, contains('chromedriver port ${e.driverPort} is busy'));
    });
    test('KVM unavailable', () async {
      final r = await e.run(['android'], env: {'E2E_KVM_DEVICE': '${e.root.path}/no-kvm'});
      expect(r.exitCode, 3);
      expect(r.stderr, contains('KVM unavailable: ${e.root.path}/no-kvm does not exist'));
    });
    test('AVD missing', () async {
      final r = await e.run(['android'], env: {'STUB_AVDS': 'other_avd'});
      expect(r.exitCode, 3);
      expect(r.stderr, contains("AVD 'pixel' not found"));
    });
    test('emulator binary missing', () async {
      final r = await e.run(['android'], env: {'ANDROID_HOME': '${e.root.path}/no-sdk'});
      expect(r.exitCode, 3);
      expect(r.stderr, contains('Android emulator binary not found'));
    });
    test('all checks android preflight before starting anything', () async {
      final r = await e.run(['all'], env: {'STUB_AVDS': 'other_avd'});
      expect(r.exitCode, 3);
      expect(e.calls, isNot(contains('supabase --workdir')));
    });
  });

  group('runs', () {
    const poc = 'integration_test/e2e_poc_test.dart';

    test('android: starts, runs and tears down what it started', () async {
      final r = await e.run(['android', poc]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      final calls = e.calls;
      final emu = e.callLines('emulator -avd').single;
      for (final flag in ['-avd pixel', '-port 5584', '-no-window', '-no-audio', '-no-snapshot-save']) {
        expect(emu, contains(flag));
      }
      expect(calls, contains('adb -s emulator-5584 reverse tcp:${e.apiPort} tcp:${e.apiPort}'));
      final drive = e.callLines('flutter drive').single;
      expect(drive, contains('--driver=test_driver/integration_test.dart --target=$poc -d emulator-5584'));
      expect(drive, contains('--dart-define-from-file=${e.envFile}'));
      expect(drive, contains('--dart-define=E2E=true'));
      final order = [
        'supabase --workdir ${e.workdir} start',
        'supabase --workdir ${e.workdir} db reset --local --yes',
        'dart tool/schema_parity.dart',
        'dart scripts/seed-e2e.dart',
        'flutter drive',
        'adb -s emulator-5584 reverse --remove tcp:${e.apiPort}',
        'adb -s emulator-5584 emu kill',
        'supabase --workdir ${e.workdir} stop',
      ].map(calls.indexOf).toList();
      expect(order, everyElement(greaterThanOrEqualTo(0)));
      expect(order, orderedEquals([...order]..sort()));
    });

    test('android: artifacts land in build/e2e/<ts>/android/<suite>', () async {
      final r = await e.run(['android', poc]);
      final dir = e.runDir.path;
      expect(File('$dir/android/e2e_poc_test/flutter_drive.log').existsSync(), isTrue);
      expect(File('$dir/backend.log').existsSync(), isTrue);
      expect(File('$dir/summary.txt').readAsStringSync(), contains('PASS android e2e_poc_test'));
      final drive = e.callLines('flutter drive').single;
      expect(drive, contains('shots=$dir/android/screens'));
      expect(drive, contains('outputs=$dir/android/e2e_poc_test'));
      expect(r.stdout, contains('E2E artifacts: $dir'));
    });

    test('--keep leaves the started stack and emulator running', () async {
      final r = await e.run(['android', '--keep', poc]);
      expect(r.exitCode, 0);
      expect(e.calls, isNot(contains(' stop')));
      expect(e.calls, isNot(contains('emu kill')));
      expect(e.calls, isNot(contains('reverse --remove')));
    });

    test('reuses a running stack and emulator without stopping them', () async {
      File('${e.state}/running').writeAsStringSync('');
      final r = await e.run(['android', poc], env: {
        'STUB_ADB_DEVICES': r'emulator-5554\tdevice',
        'E2E_KVM_DEVICE': '${e.root.path}/no-kvm', // not checked when reusing
      });
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(r.stdout, contains('WARNING'));
      expect(e.callLines('emulator -avd'), isEmpty);
      expect(e.callLines('flutter drive').single, contains('-d emulator-5554'));
      expect(e.calls, contains('adb -s emulator-5554 reverse --remove tcp:${e.apiPort}'));
      expect(e.calls, isNot(contains('emu kill')));
      expect(e.calls, isNot(contains('supabase --workdir ${e.workdir} stop')));
    });

    test('production SUPABASE_* in the environment never reach flutter', () async {
      final r = await e.run(['android', poc], env: {
        'SUPABASE_URL': 'https://prod.example.supabase.co',
        'SUPABASE_KEY': 'prod-key',
      });
      expect(r.exitCode, 0);
      for (final line in e.callLines('flutter')) {
        expect(line, isNot(contains('prod.example')));
        expect(line, isNot(contains('prod-key')));
        expect(line, isNot(contains('SUPABASE_URL=')));
      }
    });

    test('refuses a non-local API URL before running suites', () async {
      final r = await e.run(['android', poc], env: {'STUB_API_URL': 'https://prod.example.supabase.co'});
      expect(r.exitCode, 3);
      expect(e.callLines('flutter drive'), isEmpty);
      expect(e.calls, contains('supabase --workdir ${e.workdir} stop'));
      expect(r.stdout, contains('E2E artifacts:'));
    });

    test('failing suite exits 1 and still tears down', () async {
      final r = await e.run(['android', poc], env: {'STUB_FLUTTER_EXIT': '1'});
      expect(r.exitCode, 1);
      expect(File('${e.runDir.path}/summary.txt').readAsStringSync(), contains('FAIL android e2e_poc_test'));
      expect(e.calls, contains('adb -s emulator-5584 emu kill'));
      expect(e.calls, contains('supabase --workdir ${e.workdir} stop'));
      expect(r.stdout, contains('E2E artifacts:'));
    });

    test('web: chromedriver + headless Chrome drive', () async {
      final r = await e.run(['web', poc]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(e.calls, contains('chromedriver --port=${e.driverPort}'));
      final drive = e.callLines('flutter drive').single;
      for (final part in [
        '--target=$poc -d web-server',
        '--browser-name=chrome',
        '--chrome-binary=${e.chrome}',
        '--headless',
        '--browser-dimension=412x915',
        '--driver-port=${e.driverPort}',
        '--dart-define-from-file=${e.envFile}',
        '--dart-define=E2E=true',
      ]) {
        expect(drive, contains(part));
      }
      expect(File('${e.runDir.path}/web/e2e_poc_test/flutter_drive.log').existsSync(), isTrue);
      expect(e.callLines('adb'), isEmpty);
    });

    test('all: backend once, web then android', () async {
      final r = await e.run(['all', poc]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(e.callLines('supabase --workdir ${e.workdir} db reset'), hasLength(1));
      final calls = e.calls;
      expect(calls.indexOf('-d web-server'), lessThan(calls.indexOf('-d emulator-5584')));
      expect(Directory('${e.runDir.path}/web').existsSync(), isTrue);
      expect(Directory('${e.runDir.path}/android').existsSync(), isTrue);
    });

    test('all: one UX report after both platforms, from the repo root', () async {
      final r = await e.run(['all', poc]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      final dir = e.runDir.path;
      expect(e.callLines('dart scripts/e2e-report.dart'), ['dart scripts/e2e-report.dart report --run $dir']);
      final calls = e.calls;
      expect(calls.indexOf('-d emulator-5584'), lessThan(calls.indexOf('dart scripts/e2e-report.dart')));
      expect(calls.indexOf('dart scripts/e2e-report.dart'), lessThan(calls.indexOf('adb -s emulator-5584 emu kill')));
      expect(File('$dir/report.log').existsSync(), isTrue);
      expect(e.callLines('flutter drive').every((l) => l.contains('shots=$dir/web/screens') || l.contains('shots=$dir/android/screens')), isTrue);
    });

    test('a failing suite still gets a report', () async {
      final r = await e.run(['web', poc], env: {'STUB_FLUTTER_EXIT': '1'});
      expect(r.exitCode, 1);
      expect(e.callLines('dart scripts/e2e-report.dart'), hasLength(1));
    });

    test('a failing report only warns', () async {
      final r = await e.run(['web', poc], env: {'STUB_REPORT_EXIT': '1'});
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(r.stderr, contains('e2e: WARNING: UX report generation failed'));
    });

    test('harness defines come from a private temp file that is removed afterwards (#434)', () async {
      final r = await e.run(['web', poc]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      final drive = e.callLines('flutter drive').single;
      final files = RegExp(r'--dart-define-from-file=(\S+)')
          .allMatches(drive)
          .map((m) => m.group(1)!)
          .toList();
      expect(files, hasLength(2));
      expect(files.first, e.envFile);
      expect(files.last, endsWith('/harness.env.json'));
      expect(files.last, isNot(startsWith(e.artifacts)));
      expect(File(files.last).existsSync(), isFalse);
      expect(drive, isNot(contains('service-key')));
    });

    test('the service-role key never reaches the app env file or the artifacts (#434)', () async {
      final r = await e.run(['web', poc]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(File(e.envFile).readAsStringSync(), isNot(contains('service-key')));
      for (final f in Directory(e.artifacts).listSync(recursive: true).whereType<File>()) {
        expect(f.readAsStringSync(), isNot(contains('service-key')), reason: f.path);
      }
    });

    test('(d) default mode takes the key from supabase status, never from the environment (#528)', () async {
      final r = await e.run(['web', poc], env: {'E2E_SERVICE_ROLE_KEY': 'env-key'});
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      // One call from supabase-up.sh (the app env file), one for the harness file.
      expect(e.callLines('supabase --workdir ${e.workdir} status -o env'), hasLength(2));
      expect(jsonDecode(File('${e.state}/harness.json').readAsStringSync()),
          {'E2E_SERVICE_ROLE_KEY': 'service-key'});
      final drive = e.callLines('flutter drive').single;
      expect(drive, isNot(contains('svc-env=set')));
      expect(drive, isNot(contains('env-key')));
      expect(r.stdout, isNot(contains(noKeyNote)));
    });
  });
}

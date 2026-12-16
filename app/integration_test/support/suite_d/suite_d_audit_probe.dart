// Suite D (#435) network audit self-check (AUDIT-01): a widget that creates
// an `http.Client()` and sends one request from each lifecycle site the app's
// own screens use. Under the audit every request must be blocked and
// recorded; outside it the same sites must get a real client again.
//
// Every site has its own `.invalid` host. RFC 6761 reserves that TLD, so it
// never resolves: a request the audit missed fails at DNS and reaches no
// server.
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

/// Where [EgressProbe] creates its client and sends its request.
enum ProbeSite {
  initState,
  build,
  postFrame,
  futureFromInitState;

  Uri get uri => Uri.parse('https://${name.toLowerCase()}.audit-probe.invalid/');
}

/// What [EgressProbe] saw, per [ProbeSite].
final class EgressProbeLog {
  /// The `http.Client()` each site got.
  final Map<ProbeSite, http.Client> clients = {};

  /// Sites whose request has completed or failed.
  final Set<ProbeSite> settled = {};

  bool get allClientsSeen => clients.length == ProbeSite.values.length;
  bool get allSettled => settled.length == ProbeSite.values.length;
}

class EgressProbe extends StatefulWidget {
  const EgressProbe({super.key, required this.log, this.send = true});

  final EgressProbeLog log;

  /// Whether each site sends its request, or only creates its client.
  final bool send;

  @override
  State<EgressProbe> createState() => _EgressProbeState();
}

class _EgressProbeState extends State<EgressProbe> {
  void _probe(ProbeSite site) {
    final log = widget.log;
    if (log.clients.containsKey(site)) return; // build runs more than once
    final client = http.Client();
    log.clients[site] = client;
    if (!widget.send) {
      client.close();
      return;
    }
    // The app may swallow a failed request; the audit must still see it.
    client.get(site.uri).then<void>((_) {}, onError: (Object _) {}).whenComplete(
      () {
        client.close();
        log.settled.add(site);
      },
    );
  }

  @override
  void initState() {
    super.initState();
    _probe(ProbeSite.initState);
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _probe(ProbeSite.postFrame));
    Future<void>.delayed(
      Duration.zero,
      () => _probe(ProbeSite.futureFromInitState),
    );
  }

  @override
  Widget build(BuildContext context) {
    _probe(ProbeSite.build);
    return const SizedBox.shrink();
  }
}

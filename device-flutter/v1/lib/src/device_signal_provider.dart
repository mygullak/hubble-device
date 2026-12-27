import 'package:fpjs_pro_plugin/fpjs_pro_plugin.dart';
import 'package:fpjs_pro_plugin/region.dart';

const _ours = 'https://metrics.myhubble.money';
const _loader = 'v<version>/<apiKey>/loader_v<loaderVersion>.js';

// set up on every request: the plugin holds one client, and the app may have set its own
Future<String> getSignal(String publicKey, Duration timeout) async {
  await FpjsProPlugin.initFpjs(
    publicKey,
    region: Region.ap,
    endpoint: _ours,
    endpointFallbacks: ['https://ap.api.fpjs.io'],
    scriptUrlPattern: '$_ours/web/$_loader',
    scriptUrlPatternFallbacks: ['https://fpjscdn.net/$_loader'],
  );
  final data = await FpjsProPlugin.getVisitorData(timeoutMs: timeout.inMilliseconds);
  return data.requestId;
}

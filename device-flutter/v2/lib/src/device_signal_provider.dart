import 'package:fingerprint_flutter/fingerprint_flutter.dart';

Future<String> getSignal(String publicKey, Duration timeout) async {
  final client = Fingerprint(
    apiKey: publicKey,
    region: Region.ap,
    endpoints: ['https://metrics.myhubble.money', 'https://ap.api.fpjs.io'],
  );
  return (await client.get(timeout: timeout)).eventId;
}

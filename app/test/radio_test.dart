import 'package:flutter_test/flutter_test.dart';
import 'package:hopferry/radio.dart';

void main() {
  for (final size in [20, 182, 480]) {
    test('Interrupted transfer and retry at $size bytes', () {
      final packet = {'until': 12345, 'body': 'fa' * 940};
      final burst = Burst([packet, packet]);
      final receiver = Assembly();
      expect(receiver.accept(burst.take(size)), isNull);
      burst.take(size);
      final accepted = <Packet>[];
      while (true) {
        final chunk = burst.take(size);
        if (chunk.isEmpty) {
          break;
        }
        expect(chunk.length, lessThanOrEqualTo(size));
        final value = receiver.accept(chunk);
        if (value != null) {
          accepted.add(value);
        }
      }
      expect(accepted, [packet]);
    });
  }
}

import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/features/customer/studio_photo.dart';
import 'package:pbs_pawsitivecode/features/customer/shoot.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('each linked post is assigned to its matching service', () {
    expect(Shoot.portrait.photo, StudioPhoto.portrait);
    expect(Shoot.registration.photo, StudioPhoto.rom);
    expect(Shoot.preWedding.photo, StudioPhoto.preWedding);
    expect(Shoot.convocation.photo, StudioPhoto.convocation);
    expect(Shoot.wedding.photo, StudioPhoto.wedding);
    expect(Shoot.event.photo, StudioPhoto.event);
    expect(Shoot.engagement.photo, StudioPhoto.engagement);
  });
  for (final photo in StudioPhoto.values) {
    test('studio photo ${photo.name} loads from the Flutter bundle', () async {
      final data = await rootBundle.load(
        'assets/image/studio_${photo.name}.jpg',
      );
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        targetWidth: 100,
      );
      addTearDown(codec.dispose);
      final frame = await codec.getNextFrame();
      addTearDown(frame.image.dispose);
      expect(frame.image.width, 100);
    });
  }
}

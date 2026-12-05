import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'package:waterwatch/widgets/map_tiles.dart';

/// The map screens (Map tab, Report form, Report detail) render
/// baseMapLayers() inside FlutterMap. This test reproduces any exception
/// thrown while building those layers, without needing a device or network.
void main() {
  Future<Object?> pumpMap(WidgetTester tester, double zoom) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FlutterMap(
            options: MapOptions(
              initialCenter: const LatLng(12.93973, 77.74607),
              initialZoom: zoom,
            ),
            children: [
              ...baseMapLayers(),
              const MarkerLayer(markers: []),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    return tester.takeException();
  }

  testWidgets('map layers build without exceptions (zoom 12)', (tester) async {
    final ex = await pumpMap(tester, 12);
    expect(ex, isNull, reason: 'overview layers threw: $ex');
  });

  testWidgets('map layers build without exceptions (zoom 17)', (tester) async {
    final ex = await pumpMap(tester, 17);
    expect(ex, isNull, reason: 'close-up layers threw: $ex');
  });
}

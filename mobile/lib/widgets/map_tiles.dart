import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

import '../core/constants.dart';

/// Base map tiles used by every map in the app.
///
/// Two layers stacked, each active in its own zoom range:
///  * zoom 0-14  -> Esri World Street Map: clean, Google-Maps-like overview
///  * zoom 15-19 -> OpenStreetMap standard: shows the fine detail people
///                  expect up close - shops, cafes, ATMs, bus stops, etc.
///
/// Attribution for both is shown on the map.
List<Widget> baseMapLayers() {
  // NOTE: must be a mutable map - flutter_map calls putIfAbsent() on it to
  // fill in a default User-Agent (a const map throws UnsupportedError).
  final headers = <String, String>{'User-Agent': AppConstants.osmUserAgent};
  return [
    // Overview (Google-Maps style)
    TileLayer(
      urlTemplate: AppConstants.mapTileUrl,
      minZoom: 0,
      maxZoom: 14,
      tileProvider: NetworkTileProvider(headers: headers),
    ),
    // Close-up detail (OSM POIs: shops, food, transit...)
    TileLayer(
      urlTemplate: AppConstants.osmTileUrl,
      minZoom: 15,
      maxZoom: 19,
      tileProvider: NetworkTileProvider(headers: headers),
    ),
  ];
}

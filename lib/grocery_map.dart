import 'dart:async';
import 'dart:convert';

import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'theme.dart';

typedef Grocer = ({String name, String address, LatLng point, double distance});
typedef PathPreview = ({List<LatLng> points, double meters, double seconds});

class GroceryService {
  static const key = String.fromEnvironment('GEOAPIFY_KEY');
  static const host = 'api.geoapify.com';
  final client = http.Client();
  Future<Map<String, dynamic>> _get(
    String path,
    Map<String, String> params,
  ) async {
    final response = await client
        .get(Uri.https(host, path, {...params, 'apiKey': key}))
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw const FormatException();
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  Future<List<Grocer>> nearby(LatLng center, int radius) async {
    final pair = '${center.longitude},${center.latitude}';
    final data = await _get('/v2/places', {
      'categories': 'commercial.supermarket,commercial.convenience',
      'filter': 'circle:$pair,$radius',
      'bias': 'proximity:$pair',
      'limit': '20',
    });
    final unique = <String, Grocer>{};
    for (final f in data['features'] as List) {
      final p = f['properties'];
      if (p['lat'] is! num || p['lon'] is! num) continue;
      final point = LatLng(
        (p['lat'] as num).toDouble(),
        (p['lon'] as num).toDouble(),
      );
      unique[p['place_id'] ?? point.toString()] = (
        name: (p['name'] ?? 'Grocery store').toString(),
        address: (p['formatted'] ?? p['address_line2'] ?? 'Address unavailable')
            .toString(),
        point: point,
        distance: Geolocator.distanceBetween(
          center.latitude,
          center.longitude,
          point.latitude,
          point.longitude,
        ),
      );
    }
    return unique.values.toList()
      ..sort((a, b) => a.distance.compareTo(b.distance));
  }

  static String pair(LatLng p) => '${p.latitude},${p.longitude}';
  static Uri navigation(LatLng end, bool walk) =>
      Uri.https('www.google.com', '/maps/dir/', {
        'api': '1',
        'destination': pair(end),
        'travelmode': walk ? 'walking' : 'driving',
      });
  Future<PathPreview> route(LatLng start, LatLng end, bool walk) async {
    final data = await _get('/v1/routing', {
      'waypoints': '${pair(start)}|${pair(end)}',
      'mode': walk ? 'walk' : 'drive',
    });
    return parseRoute(data['features'].first);
  }

  static PathPreview parseRoute(dynamic feature) {
    final g = feature['geometry'];
    final p = feature['properties'];
    final segments = g['type'] == 'LineString'
        ? [g['coordinates']]
        : g['coordinates'] as List;
    final points = [
      for (final segment in segments)
        for (final pair in segment)
          LatLng((pair[1] as num).toDouble(), (pair[0] as num).toDouble()),
    ];
    if (points.length < 2) throw const FormatException();
    return (
      points: points,
      meters: (p['distance'] as num).toDouble(),
      seconds: (p['time'] as num).toDouble(),
    );
  }
}

class GroceryMap extends StatefulWidget {
  const GroceryMap({super.key});
  @override
  State<GroceryMap> createState() => _GroceryMapState();
}

class _GroceryMapState extends State<GroceryMap> with WidgetsBindingObserver {
  final service = GroceryService();
  final map = MapController();
  StreamSubscription<Position>? gps;
  LatLng? here, area;
  double accuracy = 0;
  bool busy = false, walk = true, follow = false, active = true;
  String? message;
  List<Grocer> stores = [];
  Grocer? selected;
  PathPreview? route;
  DateTime? searched;
  int request = 0;
  static const configured = GroceryService.key != '';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    active = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      gps?.cancel();
      gps = null;
      follow = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    gps?.cancel();
    service.client.close();
    map.dispose();
    super.dispose();
  }

  void notice(String text) {
    if (mounted) setState(() => message = text);
  }

  Future<void> external(Uri url) async {
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
      if (await launchUrl(url)) return;
    } catch (_) {}
    notice(
      'Could not open Maps. Copy the store address into a navigation app.',
    );
  }

  Future<void> locate() async {
    if (busy) return;
    setState(() {
      busy = true;
      message = 'Finding your location…';
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        notice('Location is off. Choose an area on the map or turn on GPS.');
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        notice('Location unavailable. Pan to an area or use Maps.');
        return;
      }
      if (!mounted || !active) return;
      await gps?.cancel();
      if (!mounted || !active) return;
      follow = true;
      bool first = true;
      gps =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 15,
            ),
          ).listen(
            (position) {
              if (!mounted || !active) return;
              final point = LatLng(position.latitude, position.longitude);
              setState(() {
                here = point;
                accuracy = position.accuracy;
                if (first) message = null;
              });
              if (follow) map.move(point, first ? 15 : map.camera.zoom);
              if (first) {
                first = false;
                unawaited(search(point));
              }
            },
            onError: (_) =>
                notice('GPS unavailable. Search the visible map instead.'),
          );
    } catch (_) {
      notice('Could not start location. Try choosing an area.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> search(LatLng center, {int radius = 2000}) async {
    if (busy) return;
    final id = ++request;
    setState(() {
      busy = true;
      message = null;
      area = center;
      route = null;
      selected = null;
      stores = [];
      searched = null;
    });
    try {
      final results = await service.nearby(center, radius);
      if (!mounted || id != request) return;
      setState(() {
        stores = results;
        searched = DateTime.now();
        if (stores.isEmpty) message = 'No stores found. Try a wider area.';
      });
    } catch (_) {
      notice('Store search unavailable. Try Google Maps.');
    } finally {
      if (mounted && id == request) setState(() => busy = false);
    }
  }

  void select(Grocer? place) {
    request++;
    setState(() {
      selected = place;
      route = null;
      message = null;
      busy = false;
      follow = false;
    });
    if (place != null) map.move(place.point, 15);
  }

  Future<void> preview(bool walking) async {
    final start = here ?? area;
    if (start == null || selected == null || busy) return;
    final id = ++request;
    setState(() {
      busy = true;
      walk = walking;
      route = null;
      message = null;
    });
    try {
      final result = await service.route(start, selected!.point, walk);
      if (!mounted || id != request) return;
      setState(() => route = result);
      map.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(result.points),
          padding: const EdgeInsets.all(36),
        ),
      );
    } catch (_) {
      if (id == request) notice('No route available. Try Navigate.');
    } finally {
      if (mounted && id == request) setState(() => busy = false);
    }
  }

  String distance(double meters) => meters < 1000
      ? '${meters.round()} m'
      : '${(meters / 1000).toStringAsFixed(1)} km';
  Widget get mapsLink => TextButton.icon(
    onPressed: () => external(
      Uri.https('www.google.com', '/maps/search/', {
        'api': '1',
        'query': 'grocery stores near me',
      }),
    ),
    icon: const Icon(Icons.open_in_new),
    label: const Text('Find groceries in Google Maps'),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Grocery map')),
    body: SafeArea(
      child: !configured
          ? ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const PantryArtwork(
                  asset: 'assets/market-basket.webp',
                  height: 188,
                ),
                const SizedBox(height: 20),
                Text(
                  'Find a store nearby',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 10),
                const Text(
                  'Open Google Maps to see nearby grocery stores and get walking or driving directions. Maps handles your location. In-app store search needs a configured map key.',
                ),
                mapsLink,
              ],
            )
          : Column(
              children: [
                Expanded(
                  flex: 5,
                  child: Stack(
                    children: [
                      FlutterMap(
                        mapController: map,
                        options: MapOptions(
                          initialCenter: const LatLng(30.3753, 69.3451),
                          initialZoom: 5,
                          maxZoom: 18,
                          onPositionChanged: (_, gesture) {
                            if (gesture) follow = false;
                          },
                        ),
                        children: [
                          TileLayer(
                            urlTemplate:
                                'https://maps.geoapify.com/v1/tile/osm-bright/{z}/{x}/{y}.png?apiKey=${GroceryService.key}',
                            userAgentPackageName: 'io.compiledtech.pantrypal',
                          ),
                          if (here != null)
                            CircleLayer(
                              circles: [
                                CircleMarker(
                                  point: here!,
                                  radius: accuracy,
                                  useRadiusInMeter: true,
                                  color: const Color(0x332966ff),
                                ),
                              ],
                            ),
                          if (route != null)
                            PolylineLayer(
                              polylines: [
                                Polyline(
                                  points: route!.points,
                                  color: gardenColor,
                                  strokeWidth: 5,
                                ),
                              ],
                            ),
                          MarkerLayer(
                            markers: [
                              if (here != null)
                                Marker(
                                  point: here!,
                                  child: const Icon(
                                    Icons.my_location,
                                    color: Colors.blue,
                                  ),
                                ),
                              for (final place in stores)
                                Marker(
                                  point: place.point,
                                  width: 46,
                                  height: 46,
                                  child: IconButton.filled(
                                    tooltip: place.name,
                                    onPressed: () => select(place),
                                    style: IconButton.styleFrom(
                                      backgroundColor: selected == place
                                          ? Colors.deepOrange
                                          : gardenColor,
                                    ),
                                    icon: const Icon(Icons.storefront),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                      if (selected == null)
                        const IgnorePointer(
                          child: Center(
                            child: Icon(Icons.add, color: inkColor),
                          ),
                        ),
                      Positioned(
                        left: 10,
                        top: 8,
                        child: FilledButton.icon(
                          onPressed: busy
                              ? null
                              : () => search(map.camera.center),
                          icon: const Icon(Icons.search),
                          label: const Text('Search this area'),
                        ),
                      ),
                      Positioned(
                        right: 10,
                        top: 8,
                        child: IconButton.filled(
                          tooltip: 'Use my location',
                          onPressed: busy ? null : locate,
                          icon: const Icon(Icons.my_location),
                        ),
                      ),
                      const Positioned(
                        bottom: 0,
                        left: 0,
                        child: ColoredBox(
                          color: Colors.white,
                          child: Text(
                            'Geoapify · © OpenMapTiles · © OpenStreetMap contributors',
                            style: TextStyle(fontSize: 10),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (busy) const LinearProgressIndicator(),
                Expanded(
                  flex: 4,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (message != null) Text(message!),
                      if (selected case final shop?) ...[
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(shop.name),
                          subtitle: SelectableText(shop.address),
                          trailing: IconButton(
                            tooltip: 'All stores',
                            onPressed: () => select(null),
                            icon: const Icon(Icons.close),
                          ),
                        ),
                        Text(
                          here == null
                              ? 'Route from search center'
                              : 'Route from current position',
                        ),
                        Wrap(
                          spacing: 10,
                          children: [
                            for (final w in [true, false])
                              ActionChip(
                                label: Text(w ? 'Walk' : 'Drive'),
                                onPressed: busy ? null : () => preview(w),
                              ),
                          ],
                        ),
                        if (route case final path?)
                          Text(
                            '${distance(path.meters)} · ${(path.seconds / 60).ceil()} min estimated',
                          ),
                        FilledButton.icon(
                          onPressed: () => external(
                            GroceryService.navigation(shop.point, walk),
                          ),
                          icon: const Icon(Icons.directions),
                          label: const Text('Navigate'),
                        ),
                      ] else ...[
                        Text(
                          'Nearby groceries',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const Text(
                          'Move the map or use your location. Geoapify receives the map area and requested route endpoints. Store stock is unknown.',
                        ),
                        if (searched != null)
                          Text(
                            '${stores.length} stores · ${TimeOfDay.fromDateTime(searched!).format(context)} · straight-line distances',
                          ),
                        for (final shop in stores)
                          ListTile(
                            title: Text(shop.name),
                            subtitle: Text(shop.address),
                            trailing: Text(distance(shop.distance)),
                            onTap: () => select(shop),
                          ),
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => search(map.camera.center, radius: 5000),
                          child: const Text('Search within 5 km'),
                        ),
                      ],
                      mapsLink,
                    ],
                  ),
                ),
              ],
            ),
    ),
  );
}

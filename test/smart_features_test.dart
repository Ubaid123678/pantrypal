import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:latlong2/latlong.dart';
import 'package:pantrypal/kitchen_ai.dart';
import 'package:pantrypal/grocery_map.dart';
import 'package:pantrypal/models.dart';
import 'package:pantrypal/profile_photo.dart';

import 'local_workflow_test.dart' show eggs;

void main() {
  test('chat computes a review without changing stock', () {
    final result = localAnswer('I used two eggs and 1 egg', [eggs])!;
    expect(result.kind, ActivityKind.used);
    expect(result.changes.single.amount, 3000);
    expect(eggs.amount, 4000);
    expect(
      localAnswer('how many eggs do I have?', [eggs])!.text,
      contains('4 pcs'),
    );
    expect(localAnswer('I wasted 5 eggs', [eggs])!.changes, isEmpty);
    expect(localAnswer('I used 2 eggs', [eggs, eggs])!.changes, isEmpty);
    expect(localAnswer('What if I used two eggs?', [eggs]), isNull);
    expect(localAnswer('I used 0.5 eggs', [eggs])!.changes, isEmpty);
    expect(localAnswer('I wasted one egg', [eggs])!.kind, ActivityKind.wasted);
    expect(safeKitchenText('example@example.org'), isFalse);
  });
  test('structured recipe validation rejects unknown references and impossible amounts', () {
    final ingredient = {
      'name': 'Eggs',
      'ref': 'b1',
      'amount': '2',
      'unit': 'pcs',
    };
    final data = {
      'text': 'Try this',
      'recipes': [
        {
          'title': 'Eggs',
          'ingredients': [ingredient],
          'servings': 1,
          'minutes': 10,
          'steps': ['Cook eggs'],
        },
      ],
      'shopping': ['Beans'],
    };
    KitchenReply parse() =>
        KitchenAI.decode(data, [eggs], [eggs], 'Recipes please');
    expect(parse().recipes.single.ingredients.single.batchId, eggs.id);
    expect(parse().shopping, isEmpty);
    ingredient['ref'] = 'private-id';
    expect(parse, throwsFormatException);
    ingredient['ref'] = 'b1';
    ingredient['amount'] = '5';
    expect(parse, throwsFormatException);
  });
  test('routing converts GeoJSON to Flutter coordinates and opens walking directions', () {
    final path = GroceryService.parseRoute({
      'geometry': {
        'type': 'MultiLineString',
        'coordinates': [
          [
            [73, 31],
            [74, 32],
          ],
        ],
      },
      'properties': {'distance': 500, 'time': 90},
    });
    expect(path.points.first.latitude, 31);
    expect(path.points.last.longitude, 74);
    final link = GroceryService.navigation(const LatLng(31, 73), true);
    expect(link.queryParameters['destination'], '31.0,73.0');
    expect(link.queryParameters['travelmode'], 'walking');
    expect(link.queryParameters.containsKey('origin'), isFalse);
  });
  test('avatar is a bounded square thumbnail and rejects invalid input', () {
    final bytes = thumbnail(img.encodePng(img.Image(width: 320, height: 400)));
    expect(bytes.length, lessThanOrEqualTo(65536));
    final restored = img.decodeJpg(bytes)!;
    expect(restored.width, 256);
    expect(restored.height, 256);
    expect(() => thumbnail(Uint8List(12)), throwsFormatException);
  });
}

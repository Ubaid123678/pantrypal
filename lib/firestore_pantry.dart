import 'package:cloud_firestore/cloud_firestore.dart';

import 'local_store.dart';
import 'models.dart';

class FirestorePantry implements PantryDocument {
  FirestorePantry(FirebaseFirestore firestore, String uid)
    : _ref = firestore.collection('pantries').doc(uid);

  final DocumentReference<Json> _ref;

  @override
  Stream<({Json data, bool cached})> watch() => _ref
      .snapshots(includeMetadataChanges: true)
      .where((snapshot) => snapshot.exists || !snapshot.metadata.isFromCache)
      .map((snapshot) {
        final data = snapshot.data();
        if (data == null) throw const PantryFailure('Pantry unavailable.');
        return (data: data, cached: snapshot.metadata.isFromCache);
      });

  @override
  Future<void> transact(Json? Function(Json? current) change) async {
    try {
      await _ref.firestore.runTransaction<void>((tx) async {
        final current = (await tx.get(_ref)).data();
        final updated = change(current);
        if (updated != null) tx.set(_ref, updated);
      });
    } on FirebaseException catch (error) {
      throw PantryFailure(switch (error.code) {
        'permission-denied' =>
          'Sync permission denied. Verify your email and sign in again.',
        'resource-exhausted' => 'Firebase quota reached. Try again later.',
        _ => 'Could not sync. Check your connection and try again.',
      });
    }
  }
}

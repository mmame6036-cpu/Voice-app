import 'package:cloud_firestore/cloud_firestore.dart';

class UserIdService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static final Map<String, int> _memoryCache = {};
  static final Map<String, Future<int>> _inFlightRequests = {};

  /// Assigns or retrieves a permanent 6-digit numeric ID (starting from 100001).
  /// Protected by Firestore Transaction and in-memory cache so an assigned ID never changes.
  static Future<int> getOrCreatePermanentId(
    String userUid, {
    String? defaultName,
  }) async {
    final String cleanUid = userUid.trim();
    if (cleanUid.isEmpty) return 100001;

    final int? cached = _memoryCache[cleanUid];
    if (cached != null && cached > 0) {
      return cached;
    }

    final Future<int>? existingFuture = _inFlightRequests[cleanUid];
    if (existingFuture != null) {
      return existingFuture;
    }

    final Future<int> future = _resolvePermanentIdInternal(
      cleanUid,
      defaultName: defaultName,
    );
    _inFlightRequests[cleanUid] = future;

    try {
      final int resolvedId = await future;
      if (resolvedId > 0) {
        _memoryCache[cleanUid] = resolvedId;
      }
      return resolvedId;
    } finally {
      _inFlightRequests.remove(cleanUid);
    }
  }

  static Future<int> _resolvePermanentIdInternal(
    String cleanUid, {
    String? defaultName,
  }) async {
    final userDocRef = _firestore.collection('users').doc(cleanUid);
    final counterRef =
        _firestore.collection('app_settings').doc('user_id_counter');

    return await _firestore.runTransaction<int>((transaction) async {
      final userSnapshot = await transaction.get(userDocRef);
      if (userSnapshot.exists && userSnapshot.data() != null) {
        final data = userSnapshot.data()!;
        final int existingId = (data['numericId'] as num?)?.toInt() ?? 0;
        if (existingId > 0) {
          return existingId;
        }
      }

      final counterSnapshot = await transaction.get(counterRef);
      int nextId = 100001;

      if (counterSnapshot.exists && counterSnapshot.data() != null) {
        final int lastId =
            (counterSnapshot.data()!['lastId'] as num?)?.toInt() ?? 100000;
        if (lastId >= 100001) {
          nextId = lastId + 1;
        }
      }

      transaction.set(counterRef, {'lastId': nextId}, SetOptions(merge: true));

      final Map<String, dynamic> userPayload = {
        'numericId': nextId,
        'uid': cleanUid,
      };
      if (!userSnapshot.exists) {
        userPayload['name'] = defaultName ?? "User $nextId";
        userPayload['coins'] = 2500;
        userPayload['createdAt'] = FieldValue.serverTimestamp();
      } else if (defaultName != null &&
          defaultName.trim().isNotEmpty &&
          ((userSnapshot.data()!['name'] ?? '').toString().trim().isEmpty)) {
        userPayload['name'] = defaultName.trim();
      }

      transaction.set(userDocRef, userPayload, SetOptions(merge: true));
      return nextId;
    });
  }
}

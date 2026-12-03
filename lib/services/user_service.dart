import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/user_model.dart';
import 'user_id_service.dart';

class UserService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  CollectionReference get _usersCollection => _firestore.collection('users');

  Future<UserModel> saveNewUser({
    required String uid,
    required String name,
    required String avatarUrl,
    String gender = 'unspecified',
    String phoneNumber = '',
  }) async {
    final userDoc = await _usersCollection.doc(uid).get();

    final int permanentId = await UserIdService.getOrCreatePermanentId(
      uid,
      defaultName: name,
    );

    if (userDoc.exists && userDoc.data() != null) {
      final existingData = Map<String, dynamic>.from(
        userDoc.data() as Map<String, dynamic>,
      );

      final Map<String, dynamic> syncUpdates = {};
      if ((existingData['numericId'] as num?)?.toInt() != permanentId) {
        syncUpdates['numericId'] = permanentId;
      }
      if ((existingData['customId'] ?? '').toString().trim().isEmpty) {
        syncUpdates['customId'] = permanentId.toString();
      }
      if (syncUpdates.isNotEmpty) {
        await _usersCollection
            .doc(uid)
            .set(syncUpdates, SetOptions(merge: true));
        existingData.addAll(syncUpdates);
      }

      return UserModel.fromMap(existingData);
    }

    final newUser = UserModel(
      uid: uid,
      customId: permanentId.toString(),
      name: name,
      avatarUrl: avatarUrl,
      gender: gender,
      phoneNumber: phoneNumber,
      coins: 2500,
      diamonds: 0,
      wealthLevel: 1,
      createdAt: DateTime.now(),
    );

    final Map<String, dynamic> payload = {
      ...newUser.toMap(),
      'numericId': permanentId,
      'customId': permanentId.toString(),
    };

    await _usersCollection.doc(uid).set(payload, SetOptions(merge: true));
    return newUser;
  }

  Future<UserModel?> getUser(String uid) async {
    final doc = await _usersCollection.doc(uid).get();
    if (doc.exists && doc.data() != null) {
      final data = Map<String, dynamic>.from(
        doc.data() as Map<String, dynamic>,
      );
      if ((data['numericId'] as num?)?.toInt() == null ||
          (data['numericId'] as num?)!.toInt() <= 0) {
        final int permanentId = await UserIdService.getOrCreatePermanentId(
          uid,
          defaultName: (data['name'] ?? '').toString(),
        );
        data['numericId'] = permanentId;
        if ((data['customId'] ?? '').toString().trim().isEmpty) {
          data['customId'] = permanentId.toString();
        }
        await _usersCollection.doc(uid).set(
          {
            'numericId': permanentId,
            'customId': data['customId'],
          },
          SetOptions(merge: true),
        );
      }
      return UserModel.fromMap(data);
    }
    return null;
  }
}

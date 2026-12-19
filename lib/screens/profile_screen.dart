import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';

import 'vip_screen.dart';
import 'wallet_screen.dart';
import 'points_wallet_screen.dart';
import 'store_screen.dart';
import 'invitation_screen.dart';
import 'backpack_screen.dart';
import 'level_screen.dart';
import 'task_screen.dart';
import 'badge_screen.dart';
import 'host_center_screen.dart';
import 'agency_screen.dart';
import 'coin_seller_screen.dart';
import 'support_screen.dart';
import 'settings_screen.dart';
import 'messages_screen.dart';
import '../widgets/lucky_island_dialog.dart';
import '../services/user_id_service.dart';

String _gradeFromAgencyPoints(int pts) {
  if (pts >= 50000000) return 'S';
  if (pts >= 15000000) return 'A';
  if (pts >= 5000000) return 'B';
  if (pts >= 2000000) return 'C';
  return 'D';
}

String _resolveEffectiveGrade(
  Map<String, dynamic> data, {
  int? agencyCombinedPoints,
}) {
  if (agencyCombinedPoints != null) {
    return _gradeFromAgencyPoints(agencyCombinedPoints);
  }
  if (data['combinedAgencyPoints'] != null) {
    final int syncedPts = (data['combinedAgencyPoints'] as num).toInt();
    return _gradeFromAgencyPoints(syncedPts);
  }
  final String explicit = (data['agencyLevel'] ??
          data['agentLevel'] ??
          data['rankLevel'] ??
          '')
      .toString()
      .trim()
      .toUpperCase();
  if (explicit.isNotEmpty) {
    final String firstChar = explicit.substring(0, 1);
    if (['S', 'A', 'B', 'C', 'D'].contains(firstChar)) {
      return firstChar;
    }
  }

  final int pts = ((data['totalHostPoints'] ??
              data['agencyPoints'] ??
              0) as num)
      .toInt();

  return _gradeFromAgencyPoints(pts);
}

Color _resolveAgentRankColor(
  Map<String, dynamic> data, {
  int? agencyCombinedPoints,
}) {
  final String grade =
      _resolveEffectiveGrade(data, agencyCombinedPoints: agencyCombinedPoints);
  if (grade == 'S') return const Color(0xFFD97706);
  if (grade == 'A') return const Color(0xFFDC2626);
  if (grade == 'B') return const Color(0xFF16A34A);
  if (grade == 'C') return const Color(0xFF78350F);
  return const Color(0xFF2563EB);
}

String _resolveAgentRankLabel(
  Map<String, dynamic> data, {
  int? agencyCombinedPoints,
}) {
  final String grade =
      _resolveEffectiveGrade(data, agencyCombinedPoints: agencyCombinedPoints);
  return "AGENT · $grade";
}

class ProfileScreen extends StatefulWidget {
  final int currentCoins;
  final Function(int)? onCoinsUpdated;

  const ProfileScreen({
    super.key,
    this.currentCoins = 0,
    this.onCoinsUpdated,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final User? _currentUser = FirebaseAuth.instance.currentUser;
  final ImagePicker _picker = ImagePicker();
  late int _coins;
  bool _isUploadingAvatar = false;
  bool _isAgencyOwnerFromDb = false;
  String _checkedAgentCacheKey = "";
  int? _agencyCombinedPoints;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _agencyDocSub;
  String _subscribedAgencyUid = "";
  int _resolvedPermanentId = 0;
  bool _isEnsuringPermanentId = false;
  String _lastSyncedLevelsKey = "";

  @override
  void dispose() {
    _agencyDocSub?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _coins = widget.currentCoins;
    _ensurePermanentNumericId();
  }

  Future<void> _ensurePermanentNumericId({String? fallbackName}) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid.isEmpty) return;
    if (_resolvedPermanentId > 0 || _isEnsuringPermanentId) return;
    _isEnsuringPermanentId = true;
    try {
      final int permId = await UserIdService.getOrCreatePermanentId(
        user.uid,
        defaultName: fallbackName ?? user.displayName,
      );
      if (mounted && permId > 0) {
        setState(() {
          _resolvedPermanentId = permId;
        });
      }
    } catch (_) {
    } finally {
      _isEnsuringPermanentId = false;
    }
  }

  void _updateCoins(int newAmount) {
    if (_coins != newAmount) {
      setState(() {
        _coins = newAmount;
      });
    }
    widget.onCoinsUpdated?.call(newAmount);
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        backgroundColor:
            isError ? const Color(0xFFE54D42) : const Color(0xFF1F2329),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _copyId(String displayId) {
    Clipboard.setData(ClipboardData(text: displayId));
    _showSnack("ID $displayId copied to clipboard");
  }

  bool _isUserAgentFromMap(Map<String, dynamic> data) {
    if (data['isAgent'] == true) return true;
    if (data['isCoinSeller'] == true) return true;
    final String role = (data['role'] ?? '').toString().trim().toLowerCase();
    if (role == 'agent' ||
        role == 'agency' ||
        role == 'coinseller' ||
        role == 'agency_owner') {
      return true;
    }
    final String agencyId = (data['agencyId'] ?? '').toString().trim();
    if (agencyId.isNotEmpty) return true;
    return false;
  }

  Future<void> _verifyAgencyOwnershipFromDb(String uid, int numericId) async {
    if (uid.isEmpty) return;
    final String cacheKey = "${uid}_$numericId";
    if (_checkedAgentCacheKey == cacheKey) return;
    _checkedAgentCacheKey = cacheKey;

    try {
      final byUid = await FirebaseFirestore.instance
          .collection('agencies')
          .where('ownerUid', isEqualTo: uid)
          .limit(1)
          .get();
      if (byUid.docs.isNotEmpty) {
        if (mounted && !_isAgencyOwnerFromDb) {
          setState(() {
            _isAgencyOwnerFromDb = true;
          });
        }
        return;
      }
      if (numericId != 0) {
        final byNum = await FirebaseFirestore.instance
            .collection('agencies')
            .where('ownerNumericId', isEqualTo: numericId)
            .limit(1)
            .get();
        if (byNum.docs.isNotEmpty) {
          if (mounted && !_isAgencyOwnerFromDb) {
            setState(() {
              _isAgencyOwnerFromDb = true;
            });
          }
        }
      }
    } catch (_) {}
  }

  void _syncAgencyCombinedPoints(
    String uid,
    int numericId,
    String joinedAgencyId,
  ) {
    if (uid.isEmpty) return;
    if (_subscribedAgencyUid == uid) return;
    _subscribedAgencyUid = uid;

    _agencyDocSub?.cancel();
    _agencyDocSub = FirebaseFirestore.instance
        .collection('agencies')
        .where('ownerUid', isEqualTo: uid)
        .limit(1)
        .snapshots()
        .listen((snap) async {
      if (!mounted) return;
      final db = FirebaseFirestore.instance;
      DocumentSnapshot<Map<String, dynamic>>? agencyDoc;
      if (snap.docs.isNotEmpty) {
        agencyDoc = snap.docs.first;
      } else if (joinedAgencyId.isNotEmpty) {
        final d = await db.collection('agencies').doc(joinedAgencyId).get();
        if (d.exists) agencyDoc = d;
      }
      if (agencyDoc == null) return;

      final String agencyId = agencyDoc.id;
      final Map<String, dynamic> agencyData =
          agencyDoc.data() ?? <String, dynamic>{};

      if (agencyData['combinedAgencyPoints'] != null) {
        final int synced = (agencyData['combinedAgencyPoints'] as num).toInt();
        if (mounted && _agencyCombinedPoints != synced) {
          setState(() {
            _agencyCombinedPoints = synced;
          });
        }
      }

      try {
        final hostsSnap = await db
            .collection('users')
            .where('agencyId', isEqualTo: agencyId)
            .get();

        int totalHostPoints = 0;
        for (final doc in hostsSnap.docs) {
          final Map<String, dynamic> hData = doc.data();
          int pts = (hData['points'] as num?)?.toInt() ?? 0;
          final int dia = (hData['diamonds'] as num?)?.toInt() ?? 0;
          final int recGift =
              (hData['receivedGiftPoints'] as num?)?.toInt() ?? 0;
          final int weekPts = (hData['weekTaskPoints'] as num?)?.toInt() ?? 0;
          if (dia > pts) pts = dia;
          if (recGift > pts) pts = recGift;
          if (weekPts > pts) pts = weekPts;
          totalHostPoints += pts;
        }

        final int docTotalPts =
            (agencyData['totalHostPoints'] as num?)?.toInt() ?? 0;
        if (docTotalPts > totalHostPoints) {
          totalHostPoints = docTotalPts;
        }

        final subSnap = await db
            .collection('agencies')
            .where('parentAgencyId', isEqualTo: agencyId)
            .get();

        final List<String> approvedSubIds = [];
        for (final sDoc in subSnap.docs) {
          final Map<String, dynamic> sMap = sDoc.data();
          final String sStatus = (sMap['status'] ?? 'APPROVED').toString();
          if (sStatus == 'APPROVED') {
            approvedSubIds.add(sDoc.id);
          }
        }

        int totalSubHostPoints = 0;
        if (approvedSubIds.isNotEmpty) {
          final subHostsSnap = await db
              .collection('users')
              .where('agencyId', whereIn: approvedSubIds.take(10).toList())
              .get();
          for (final shDoc in subHostsSnap.docs) {
            final Map<String, dynamic> shData = shDoc.data();
            int sPts = (shData['points'] as num?)?.toInt() ?? 0;
            final int sDia = (shData['diamonds'] as num?)?.toInt() ?? 0;
            final int sRec =
                (shData['receivedGiftPoints'] as num?)?.toInt() ?? 0;
            if (sDia > sPts) sPts = sDia;
            if (sRec > sPts) sPts = sRec;
            totalSubHostPoints += sPts;
          }
        }

        final int combined = totalHostPoints + totalSubHostPoints;
        if (mounted && _agencyCombinedPoints != combined) {
          setState(() {
            _agencyCombinedPoints = combined;
          });
        }
      } catch (_) {}
    });
  }

  ImageProvider? _resolveAvatarProvider(String? avatarUrl) {
    if (avatarUrl == null) return null;
    final String clean = avatarUrl.trim();
    if (clean.isEmpty) return null;
    if (clean.startsWith('data:image')) {
      try {
        final commaIdx = clean.indexOf(',');
        if (commaIdx != -1) {
          final Uint8List bytes = base64Decode(clean.substring(commaIdx + 1));
          return MemoryImage(bytes);
        }
      } catch (_) {
        return null;
      }
    }
    if (clean.startsWith('http://') || clean.startsWith('https://')) {
      return NetworkImage(clean);
    }
    return null;
  }

  void _openSocialRelationsSheet({
    required int initialTabIndex,
    required String myUid,
    required String myName,
    required String myAvatar,
    required List<String> followedUids,
    required List<String> followingUids,
    required List<String> friendUids,
  }) {
    if (myUid.isEmpty) {
      _showSnack("Please sign in to view your connections.", isError: true);
      return;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _SocialRelationsSheet(
        initialTabIndex: initialTabIndex,
        myUid: myUid,
        myName: myName,
        myAvatar: myAvatar,
        initialFollowedUids: followedUids,
        initialFollowingUids: followingUids,
        initialFriendUids: friendUids,
        resolveAvatar: _resolveAvatarProvider,
      ),
    );
  }

  void _showAvatarPickerSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.black12,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    "Change Profile Photo",
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF111827),
                    ),
                  ),
                ),
                const Divider(height: 1, color: Color(0xFFF1F5F9)),
                ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFE6F9F5),
                    child: Icon(Icons.photo_library_rounded,
                        color: Color(0xFF14B8A6)),
                  ),
                  title: const Text(
                    "Choose from Gallery",
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                  ),
                  subtitle: const Text(
                    "Select a photo from your phone gallery",
                    style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _pickAndSaveAvatar(ImageSource.gallery);
                  },
                ),
                const Divider(height: 1, indent: 16, color: Color(0xFFF1F5F9)),
                ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFFFF7E6),
                    child: Icon(Icons.folder_open_rounded,
                        color: Color(0xFFF59E0B)),
                  ),
                  title: const Text(
                    "Choose from Files",
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                  ),
                  subtitle: const Text(
                    "Browse device storage and image folders",
                    style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _pickAndSaveAvatar(ImageSource.gallery,
                        useMediaPicker: true);
                  },
                ),
                const Divider(height: 1, indent: 16, color: Color(0xFFF1F5F9)),
                ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFEEF2FF),
                    child: Icon(Icons.camera_alt_rounded,
                        color: Color(0xFF4F46E5)),
                  ),
                  title: const Text(
                    "Take Photo",
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _pickAndSaveAvatar(ImageSource.camera);
                  },
                ),
                Container(height: 8, color: const Color(0xFFF3F5F7)),
                InkWell(
                  onTap: () {
                    Navigator.pop(ctx);
                  },
                  child: const SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: Center(
                      child: Text(
                        "Cancel",
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _pickAndSaveAvatar(
    ImageSource source, {
    bool useMediaPicker = false,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _showSnack("Please sign in to update your profile photo.", isError: true);
      return;
    }

    try {
      XFile? picked;
      if (useMediaPicker) {
        picked = await _picker.pickMedia(
          maxWidth: 512,
          maxHeight: 512,
          imageQuality: 75,
        );
      } else {
        picked = await _picker.pickImage(
          source: source,
          maxWidth: 512,
          maxHeight: 512,
          imageQuality: 75,
        );
      }

      if (picked == null) return;

      setState(() {
        _isUploadingAvatar = true;
      });

      final Uint8List imageBytes = await picked.readAsBytes();
      String savedUrl = "";

      try {
        final storageRef = FirebaseStorage.instance
            .ref()
            .child('profile_avatars')
            .child('${user.uid}_${DateTime.now().millisecondsSinceEpoch}.jpg');

        final uploadTask = await storageRef.putData(
          imageBytes,
          SettableMetadata(contentType: 'image/jpeg'),
        );
        savedUrl = await uploadTask.ref.getDownloadURL();
      } catch (_) {
        if (imageBytes.length <= 700000) {
          savedUrl = "data:image/jpeg;base64,${base64Encode(imageBytes)}";
        } else {
          final XFile? smaller = await _picker.pickImage(
            source: source,
            maxWidth: 256,
            maxHeight: 256,
            imageQuality: 60,
          );
          if (smaller != null) {
            final smallBytes = await smaller.readAsBytes();
            savedUrl = "data:image/jpeg;base64,${base64Encode(smallBytes)}";
          }
        }
      }

      if (savedUrl.isEmpty) {
        throw Exception("Could not process selected image");
      }

      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'avatarUrl': savedUrl,
        'photoURL': savedUrl,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // Sync the new profile photo everywhere (own room, hosted rooms, hosts, direct_chats)
      try {
        final db = FirebaseFirestore.instance;
        await db.collection('rooms').doc('room_${user.uid}').set({
          'coverUrl': savedUrl,
          'avatarUrl': savedUrl,
          'hostAvatar': savedUrl,
        }, SetOptions(merge: true));

        final hostedRooms = await db
            .collection('rooms')
            .where('hostUid', isEqualTo: user.uid)
            .limit(10)
            .get();
        for (final doc in hostedRooms.docs) {
          await doc.reference.set({
            'coverUrl': savedUrl,
            'avatarUrl': savedUrl,
            'hostAvatar': savedUrl,
          }, SetOptions(merge: true));
        }

        await db.collection('hosts').doc(user.uid).set({
          'avatarUrl': savedUrl,
          'photoURL': savedUrl,
        }, SetOptions(merge: true));

        final myChats = await db
            .collection('direct_chats')
            .where('participants', arrayContains: user.uid)
            .limit(40)
            .get();
        for (final doc in myChats.docs) {
          await doc.reference.set({
            'participantAvatars': {user.uid: savedUrl},
          }, SetOptions(merge: true));
        }
      } catch (_) {}

      // Clear image cache so any updated NetworkImage refreshes immediately
      try {
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
      } catch (_) {}

      if (savedUrl.startsWith('http')) {
        try {
          await user.updatePhotoURL(savedUrl);
        } catch (_) {}
      }

      _showSnack("Profile photo updated successfully!");
    } catch (e) {
      _showSnack("Failed to update photo: $e", isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _isUploadingAvatar = false;
        });
      }
    }
  }

  void _openEditProfile({
    required String currentName,
    required String currentBio,
    required String currentGender,
    required String currentCountry,
    required String? avatarUrl,
    required int numericId,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) {
          return _EditProfileScreen(
            currentName: currentName,
            currentBio: currentBio,
            currentGender: currentGender,
            currentCountry: currentCountry,
            currentAvatarUrl: avatarUrl,
            numericId: numericId,
            onChangePhotoTap: _showAvatarPickerSheet,
            resolveAvatar: _resolveAvatarProvider,
          );
        },
      ),
    );
  }

  void _openVipClub() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const VipScreen(),
      ),
    );
  }

  void _openLuckyIsland() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const LuckyIslandDialog(),
    );
  }

  void _openPointsWallet() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const PointsWalletScreen(),
      ),
    );
  }

  void _openSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const SettingsScreen(),
      ),
    );
  }

  void _syncLevelsIfNeeded(
    String uid,
    int wealthLvl,
    int charmLvl,
    int storedWealth,
    int storedCharm,
  ) {
    if (uid.isEmpty) return;
    if (wealthLvl == storedWealth && charmLvl == storedCharm) return;
    final String key = "${uid}_${wealthLvl}_$charmLvl";
    if (_lastSyncedLevelsKey == key) return;
    _lastSyncedLevelsKey = key;

    Future.microtask(() async {
      try {
        await FirebaseFirestore.instance.collection('users').doc(uid).set({
          'wealthLevel': wealthLvl,
          'charmLevel': charmLvl,
        }, SetOptions(merge: true));
      } catch (_) {}
    });
  }

  List<String> _extractUidList(dynamic raw) {
    if (raw is List) {
      return raw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList();
    }
    if (raw is Map) {
      return raw.keys
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty && raw[e] == true)
          .toList();
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    final String uid = _currentUser?.uid ?? "";

    final Stream<DocumentSnapshot<Map<String, dynamic>>>? userStream =
        uid.isNotEmpty
            ? FirebaseFirestore.instance.collection('users').doc(uid).snapshots()
            : null;

    return Scaffold(
      backgroundColor: const Color(0xFFF3F5F7),
      body: Stack(
        children: [
          StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: userStream,
            builder: (context, snapshot) {
              final DocumentSnapshot<Map<String, dynamic>>? docSnap =
                  snapshot.data;
              final Map<String, dynamic> userData =
                  (docSnap != null && docSnap.exists && docSnap.data() != null)
                      ? docSnap.data()!
                      : <String, dynamic>{};

              String fallbackName = "User";
              if (_currentUser?.displayName != null &&
                  _currentUser!.displayName!.isNotEmpty) {
                fallbackName = _currentUser!.displayName!;
              }

              final String displayName =
                  (userData['name'] ?? userData['nickname'] ?? fallbackName)
                      .toString();
              final String bio = (userData['bio'] ?? '').toString();
              final String gender = (userData['gender'] ?? 'Male').toString();
              final String country =
                  (userData['country'] ?? 'Ethiopia 🇪🇹').toString();

              int numericId = (userData['numericId'] as num?)?.toInt() ?? 0;
              if (numericId > 0 && _resolvedPermanentId != numericId) {
                _resolvedPermanentId = numericId;
              } else if (numericId <= 0) {
                if (_resolvedPermanentId > 0) {
                  numericId = _resolvedPermanentId;
                } else if (uid.isNotEmpty) {
                  _ensurePermanentNumericId(fallbackName: displayName);
                }
              }
              final String displayId =
                  numericId > 0 ? numericId.toString() : "Loading...";

              _verifyAgencyOwnershipFromDb(uid, numericId);
              _syncAgencyCombinedPoints(
                uid,
                numericId,
                (userData['agencyId'] ?? '').toString().trim(),
              );
              bool isAuthorizedAgent = _isUserAgentFromMap(userData);
              if (_isAgencyOwnerFromDb) {
                isAuthorizedAgent = true;
              }

              final int firestoreCoins =
                  (userData['coins'] as num?)?.toInt() ?? _coins;
              final double points =
                  (userData['diamonds'] as num?)?.toDouble() ??
                      (userData['points'] as num?)?.toDouble() ??
                      0.0;

              final List<String> followedUids = _extractUidList(
                userData['followedUids'] ?? userData['followers'],
              );
              final List<String> followingUids = _extractUidList(
                userData['followingUids'] ?? userData['following'],
              );
              final List<String> mutualFriends = followedUids
                  .where((id) => followingUids.contains(id))
                  .toList();

              final int rawFollowedCount =
                  (userData['followedCount'] as num?)?.toInt() ?? 0;
              final int rawFollowingCount =
                  (userData['followingCount'] as num?)?.toInt() ?? 0;
              final int rawFriendsCount =
                  (userData['friendsCount'] as num?)?.toInt() ?? 0;

              final int followedCount = followedUids.isNotEmpty
                  ? followedUids.length
                  : rawFollowedCount;
              final int followingCount = followingUids.isNotEmpty
                  ? followingUids.length
                  : rawFollowingCount;
              final int friendsCount = mutualFriends.isNotEmpty
                  ? mutualFriends.length
                  : rawFriendsCount;

              final int wealthExp =
                  (userData['wealthExp'] as num?)?.toInt() ?? 0;
              final int wealthLevel = (LevelThresholdHelper.calculateWealth(
                      wealthExp)['level'] as int)
                  .clamp(1, 99);

              int charmExp = (userData['charmExp'] as num?)?.toInt() ?? 0;
              final int recPts =
                  (userData['receivedGiftPoints'] as num?)?.toInt() ?? 0;
              if (recPts > charmExp) charmExp = recPts;
              final int charmLevel = (LevelThresholdHelper.calculateCharm(
                      charmExp)['level'] as int)
                  .clamp(1, 99);
              final int storedWealthLvl =
                  (userData['wealthLevel'] as num?)?.toInt() ?? 0;
              final int storedCharmLvl =
                  (userData['charmLevel'] as num?)?.toInt() ?? 0;
              _syncLevelsIfNeeded(
                uid,
                wealthLevel,
                charmLevel,
                storedWealthLvl,
                storedCharmLvl,
              );

              final int chatLevel =
                  (userData['chatLevel'] as num?)?.toInt() ?? 0;
              final int vipLevel =
                  (userData['vipLevel'] as num?)?.toInt() ?? 0;
              final int activeVipFrame =
                  (userData['activeVipFrameLevel'] as num?)?.toInt() ??
                      vipLevel;
              final Timestamp? vipExpiresAt =
                  userData['vipExpiresAt'] as Timestamp?;
              bool isVipActive = false;
              if (vipLevel > 0) {
                if (vipExpiresAt == null ||
                    vipExpiresAt.toDate().isAfter(DateTime.now())) {
                  isVipActive = true;
                }
              }
              final int effectiveFrameLevel =
                  isVipActive ? activeVipFrame : 0;

              final String? agencyId = userData['agencyId']?.toString();
              final String? avatarUrl =
                  (userData['avatarUrl'] ?? userData['photoURL'])?.toString();
              final bool hasAgency = agencyId != null && agencyId.isNotEmpty;

              return SingleChildScrollView(
                child: Column(
                  children: [
                    Container(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        MediaQuery.of(context).padding.top + 14,
                        16,
                        14,
                      ),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0xFFC2ECE3),
                            Color(0xFFE3F6F2),
                            Color(0xFFF3F5F7),
                          ],
                        ),
                      ),
                      child: Column(
                        children: [
                          _buildHeaderSection(
                            uid: uid,
                            name: displayName,
                            bio: bio,
                            gender: gender,
                            country: country,
                            displayId: displayId,
                            numericId: numericId,
                            avatarUrl: avatarUrl,
                            wealthLevel: wealthLevel,
                            charmLevel: charmLevel,
                            chatLevel: chatLevel,
                            vipLevel: isVipActive ? vipLevel : 0,
                            activeFrameLevel: effectiveFrameLevel,
                            hasAgency: hasAgency,
                            userData: userData,
                            followed: followedCount,
                            following: followingCount,
                            friends: friendsCount,
                            followedUids: followedUids,
                            followingUids: followingUids,
                            friendUids: mutualFriends,
                          ),
                          const SizedBox(height: 16),
                          _buildVipClubCard(
                            activeVipLevel: isVipActive ? vipLevel : 0,
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: _buildAssetsCard(
                        coins: firestoreCoins,
                        points: points,
                        numericId: numericId,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: _buildMainFeaturesGrid(
                        coins: firestoreCoins,
                        numericId: numericId,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: _buildPromoRechargeBanner(
                        coins: firestoreCoins,
                        numericId: numericId,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: _buildBusinessSection(
                        numericId: numericId,
                        showCoinSeller: isAuthorizedAgent,
                      ),
                    ),
                    const SizedBox(height: 28),
                  ],
                ),
              );
            },
          ),
          if (_isUploadingAvatar)
            Container(
              color: Colors.black45,
              child: const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Color(0xFF14B8A6)),
                    SizedBox(height: 12),
                    Text(
                      "Uploading profile photo...",
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHeaderSection({
    required String uid,
    required String name,
    required String bio,
    required String gender,
    required String country,
    required String displayId,
    required int numericId,
    required String? avatarUrl,
    required int wealthLevel,
    required int charmLevel,
    required int chatLevel,
    required int vipLevel,
    required int activeFrameLevel,
    required bool hasAgency,
    required Map<String, dynamic> userData,
    required int followed,
    required int following,
    required int friends,
    required List<String> followedUids,
    required List<String> followingUids,
    required List<String> friendUids,
  }) {
    final ImageProvider? avatarImg = _resolveAvatarProvider(avatarUrl);

    final Widget baseAvatar = Container(
      width: 74,
      height: 74,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2.8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.14),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: CircleAvatar(
        backgroundColor: const Color(0xFF9B87B5),
        backgroundImage: avatarImg,
        child: avatarImg == null
            ? const Icon(
                Icons.person_rounded,
                size: 42,
                color: Colors.white,
              )
            : null,
      ),
    );

    return Column(
      children: [
        Row(
          children: [
            GestureDetector(
              onTap: _showAvatarPickerSheet,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  activeFrameLevel > 0
                      ? VipAvatarFrame(
                          vipLevel: activeFrameLevel,
                          size: 74,
                          showBadge: true,
                          child: CircleAvatar(
                            backgroundColor: const Color(0xFF9B87B5),
                            backgroundImage: avatarImg,
                            child: avatarImg == null
                                ? const Icon(
                                    Icons.person_rounded,
                                    size: 40,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                        )
                      : baseAvatar,
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      width: 25,
                      height: 25,
                      decoration: BoxDecoration(
                        color: const Color(0xFF14B8A6),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      child: const Icon(
                        Icons.camera_alt_rounded,
                        color: Colors.white,
                        size: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  _openEditProfile(
                    currentName: name,
                    currentBio: bio,
                    currentGender: gender,
                    currentCountry: country,
                    avatarUrl: avatarUrl,
                    numericId: numericId,
                  );
                },
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  name,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF111827),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(
                                Icons.edit_rounded,
                                size: 16,
                                color: Color(0xFF14B8A6),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              if (vipLevel > 0)
                                _buildLevelTag(
                                  Icons.workspace_premium_rounded,
                                  "VIP$vipLevel",
                                  const Color(0xFFD97706),
                                ),
                              _buildLevelTag(Icons.shield, "$wealthLevel",
                                  const Color(0xFF14B8A6)),
                              _buildLevelTag(Icons.arrow_upward, "$charmLevel",
                                  const Color(0xFF22C55E)),
                              _buildLevelTag(Icons.auto_awesome, "$chatLevel",
                                  const Color(0xFF9333EA)),
                              if (hasAgency || _isAgencyOwnerFromDb)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: _resolveAgentRankColor(
                                      userData,
                                      agencyCombinedPoints:
                                          _agencyCombinedPoints,
                                    ),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    _resolveAgentRankLabel(
                                      userData,
                                      agencyCombinedPoints:
                                          _agencyCombinedPoints,
                                    ),
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          GestureDetector(
                            onTap: () => _copyId(displayId),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  "ID:$displayId",
                                  style: const TextStyle(
                                      fontSize: 13,
                                      color: Color(0xFF475569),
                                      fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(width: 6),
                                const Icon(Icons.copy_rounded,
                                    size: 14, color: Color(0xFF475569)),
                              ],
                            ),
                          ),
                          if (bio.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              bio,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF64748B),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded,
                        color: Color(0xFF475569), size: 28),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            Expanded(
              child: _buildStatItem(
                "$followed",
                "Followed",
                onTap: () => _openSocialRelationsSheet(
                  initialTabIndex: 0,
                  myUid: uid,
                  myName: name,
                  myAvatar: avatarUrl ?? "",
                  followedUids: followedUids,
                  followingUids: followingUids,
                  friendUids: friendUids,
                ),
              ),
            ),
            Container(height: 22, width: 1, color: Colors.black12),
            Expanded(
              child: _buildStatItem(
                "$following",
                "Following",
                onTap: () => _openSocialRelationsSheet(
                  initialTabIndex: 1,
                  myUid: uid,
                  myName: name,
                  myAvatar: avatarUrl ?? "",
                  followedUids: followedUids,
                  followingUids: followingUids,
                  friendUids: friendUids,
                ),
              ),
            ),
            Container(height: 22, width: 1, color: Colors.black12),
            Expanded(
              child: _buildStatItem(
                "$friends",
                "Friends",
                onTap: () => _openSocialRelationsSheet(
                  initialTabIndex: 2,
                  myUid: uid,
                  myName: name,
                  myAvatar: avatarUrl ?? "",
                  followedUids: followedUids,
                  followingUids: followingUids,
                  friendUids: friendUids,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildLevelTag(IconData icon, String value, Color bgColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: Colors.white),
          const SizedBox(width: 2.5),
          Text(
            value,
            style: const TextStyle(
                color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }

  Widget _buildStatItem(
    String count,
    String label, {
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            Text(
              count,
              style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF111827)),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF475569)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVipClubCard({int activeVipLevel = 0}) {
    final String subtitleText = activeVipLevel > 0
        ? "VIP$activeVipLevel Active • Claim your free coins daily"
        : "Upgrade to VIP and get free coins daily";
    final String buttonLabel = activeVipLevel > 0 ? "My VIP" : "Get VIP";

    return GestureDetector(
      onTap: _openVipClub,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF3E2D1D), Color(0xFF26190E)],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.12),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            const Icon(Icons.workspace_premium,
                color: Color(0xFFFFD580), size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "VIP Club",
                    style: TextStyle(
                        color: Color(0xFFFFE099),
                        fontSize: 15.5,
                        fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitleText,
                    style: const TextStyle(
                        color: Color(0xFFE5D3C5),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFFFDF9E), Color(0xFFF3BA2F)],
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                buttonLabel,
                style: const TextStyle(
                    color: Color(0xFF2B1D10),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAssetsCard({
    required int coins,
    required double points,
    required int numericId,
  }) {
    final String currentUid = _currentUser?.uid ?? "";

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => WalletScreen(
                      currentCoins: coins,
                      userNumericId: numericId,
                      userUid: currentUid,
                      onCoinsRecharged: _updateCoins,
                    ),
                  ),
                );
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Text(
                        "Coins",
                        style: TextStyle(
                            fontSize: 13.5,
                            color: Color(0xFF334155),
                            fontWeight: FontWeight.w700),
                      ),
                      SizedBox(width: 3),
                      Icon(Icons.chevron_right_rounded,
                          size: 18, color: Color(0xFF64748B)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(Icons.monetization_on_rounded,
                          color: Color(0xFFF59E0B), size: 26),
                      const SizedBox(width: 7),
                      Text(
                        "$coins",
                        style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF111827)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Container(width: 1, height: 40, color: const Color(0xFFE2E8F0)),
          const SizedBox(width: 18),
          Expanded(
            child: InkWell(
              onTap: _openPointsWallet,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Text(
                        "Points",
                        style: TextStyle(
                            fontSize: 13.5,
                            color: Color(0xFF334155),
                            fontWeight: FontWeight.w700),
                      ),
                      SizedBox(width: 3),
                      Icon(Icons.chevron_right_rounded,
                          size: 18, color: Color(0xFF64748B)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(Icons.stars_rounded,
                          color: Color(0xFF14B8A6), size: 26),
                      const SizedBox(width: 7),
                      Text(
                        points.toInt().toString(),
                        style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF14B8A6)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMainFeaturesGrid({required int coins, required int numericId}) {
    final String currentUid = _currentUser?.uid ?? "";

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 4,
        mainAxisSpacing: 16,
        crossAxisSpacing: 6,
        childAspectRatio: 0.88,
        children: [
          _buildBoldFeatureTile(
            icon: Icons.account_balance_wallet_rounded,
            colors: const [Color(0xFFFFB703), Color(0xFFFB8500)],
            label: "Recharge",
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => WalletScreen(
                    currentCoins: coins,
                    userNumericId: numericId,
                    userUid: currentUid,
                    onCoinsRecharged: _updateCoins,
                  ),
                ),
              );
            },
          ),
          _buildBoldFeatureTile(
            icon: Icons.storefront_rounded,
            colors: const [Color(0xFFFF5A5F), Color(0xFFE01E37)],
            label: "Store",
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => StoreScreen(
                    userCoins: coins,
                    userNumericId: numericId,
                    onCoinsDeducted: _updateCoins,
                  ),
                ),
              );
            },
          ),
          _buildBoldFeatureTile(
            icon: Icons.mark_email_unread_rounded,
            colors: const [Color(0xFFFF758F), Color(0xFFC9184A)],
            label: "Invitation",
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const InvitationScreen(),
                ),
              );
            },
          ),
          _buildBoldFeatureTile(
            icon: Icons.backpack_rounded,
            colors: const [Color(0xFF4CC9F0), Color(0xFF3A86FF)],
            label: "Backpack",
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const BackpackScreen(),
                ),
              );
            },
          ),
          _buildBoldFeatureTile(
            icon: Icons.beach_access_rounded,
            colors: const [Color(0xFF52B788), Color(0xFF2D6A4F)],
            label: "Lucky Island",
            onTap: _openLuckyIsland,
          ),
          _buildBoldFeatureTile(
            icon: Icons.military_tech_rounded,
            colors: const [Color(0xFFB5179E), Color(0xFF7209B7)],
            label: "Level",
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const LevelScreen(),
                ),
              );
            },
          ),
          _buildBoldFeatureTile(
            icon: Icons.event_available_rounded,
            colors: const [Color(0xFF2EC4B6), Color(0xFF0096C7)],
            label: "Task",
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const TaskScreen(),
                ),
              );
            },
          ),
          _buildBoldFeatureTile(
            icon: Icons.verified_rounded,
            colors: const [Color(0xFFFF9E00), Color(0xFFFF6D00)],
            label: "Badge",
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const BadgeScreen(),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildPromoRechargeBanner({
    required int coins,
    required int numericId,
  }) {
    final String currentUid = _currentUser?.uid ?? "";

    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => WalletScreen(
              currentCoins: coins,
              userNumericId: numericId,
              userUid: currentUid,
              onCoinsRecharged: _updateCoins,
            ),
          ),
        );
      },
      child: Container(
        width: double.infinity,
        height: 94,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(
            colors: [Color(0xFFEF233C), Color(0xFFD90429)],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFEF233C).withOpacity(0.28),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "UP TO 60% OFF",
                  style: TextStyle(
                      color: Color(0xFFFFE58F),
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      fontSize: 11.5),
                ),
                SizedBox(height: 3),
                Text(
                  "COIN RECHARGE",
                  style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 19),
                ),
              ],
            ),
            Icon(Icons.savings_rounded, color: Color(0xFFFFD166), size: 46),
          ],
        ),
      ),
    );
  }

  Widget _buildBusinessSection({
    required int numericId,
    required bool showCoinSeller,
  }) {
    final List<Widget> items = [
      _buildTealServiceTile(
        icon: Icons.stars_rounded,
        label: "Points Wallet",
        onTap: _openPointsWallet,
      ),
      _buildTealServiceTile(
        icon: Icons.record_voice_over_rounded,
        label: "Host Center",
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const HostCenterScreen(),
            ),
          );
        },
      ),
      _buildTealServiceTile(
        icon: Icons.business_center_rounded,
        label: "Agency",
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => AgencyScreen(userNumericId: numericId),
            ),
          );
        },
      ),
      if (showCoinSeller)
        _buildTealServiceTile(
          icon: Icons.currency_exchange_rounded,
          label: "Coin Seller",
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const CoinSellerScreen(),
              ),
            );
          },
        ),
      _buildTealServiceTile(
        icon: Icons.headset_mic_rounded,
        label: "Support",
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const SupportScreen(),
            ),
          );
        },
      ),
      _buildTealServiceTile(
        icon: Icons.settings_rounded,
        label: "Settings",
        onTap: _openSettings,
      ),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 4,
        mainAxisSpacing: 16,
        crossAxisSpacing: 6,
        childAspectRatio: 0.9,
        children: items,
      ),
    );
  }

  Widget _buildBoldFeatureTile({
    required IconData icon,
    required List<Color> colors,
    required String label,
    required VoidCallback onTap,
  }) {
    final Color firstColor = colors.first;
    final Color lastColor = colors.last;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [firstColor, lastColor],
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: lastColor.withOpacity(0.32),
                  blurRadius: 6,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Icon(icon, color: Colors.white, size: 28),
          ),
          const SizedBox(height: 7),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1E293B),
            ),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildTealServiceTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            color: const Color(0xFF14B8A6),
            size: 34,
          ),
          const SizedBox(height: 7),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1E293B),
            ),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// SOCIAL RELATIONS BOTTOM SHEET (Followed / Following / Friends)
// ============================================================================
class _SocialRelationsSheet extends StatefulWidget {
  final int initialTabIndex;
  final String myUid;
  final String myName;
  final String myAvatar;
  final List<String> initialFollowedUids;
  final List<String> initialFollowingUids;
  final List<String> initialFriendUids;
  final ImageProvider? Function(String? url) resolveAvatar;

  const _SocialRelationsSheet({
    required this.initialTabIndex,
    required this.myUid,
    required this.myName,
    required this.myAvatar,
    required this.initialFollowedUids,
    required this.initialFollowingUids,
    required this.initialFriendUids,
    required this.resolveAvatar,
  });

  @override
  State<_SocialRelationsSheet> createState() => _SocialRelationsSheetState();
}

class _SocialRelationsSheetState extends State<_SocialRelationsSheet> {
  late int _selectedTab;
  bool _isLoading = true;
  List<String> _followedUids = [];
  List<String> _followingUids = [];
  List<String> _friendUids = [];
  final Map<String, Map<String, dynamic>> _profilesCache = {};
  final Set<String> _busyUids = {};

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTabIndex;
    _followedUids = List<String>.from(widget.initialFollowedUids);
    _followingUids = List<String>.from(widget.initialFollowingUids);
    _friendUids = List<String>.from(widget.initialFriendUids);
    _loadAllRelations();
  }

  Future<void> _loadAllRelations() async {
    final db = FirebaseFirestore.instance;
    try {
      // 1. Read user doc arrays
      final myDoc = await db.collection('users').doc(widget.myUid).get();
      final data = myDoc.data() ?? <String, dynamic>{};

      final Set<String> followedSet = <String>{
        ..._followedUids,
        ..._toStringList(data['followedUids'] ?? data['followers']),
      };
      final Set<String> followingSet = <String>{
        ..._followingUids,
        ..._toStringList(data['followingUids'] ?? data['following']),
      };

      // 2. Also check subcollections if used anywhere in the app
      try {
        final followersSub = await db
            .collection('users')
            .doc(widget.myUid)
            .collection('followers')
            .limit(100)
            .get();
        for (final d in followersSub.docs) {
          followedSet.add(d.id);
        }
      } catch (_) {}

      try {
        final followingSub = await db
            .collection('users')
            .doc(widget.myUid)
            .collection('following')
            .limit(100)
            .get();
        for (final d in followingSub.docs) {
          followingSet.add(d.id);
        }
      } catch (_) {}

      // 3. Also check top-level 'follows' collection if used
      try {
        final fByMe = await db
            .collection('follows')
            .where('followerUid', isEqualTo: widget.myUid)
            .limit(100)
            .get();
        for (final d in fByMe.docs) {
          final t = (d.data()['targetUid'] ?? d.data()['followingUid'] ?? '')
              .toString()
              .trim();
          if (t.isNotEmpty) followingSet.add(t);
        }
      } catch (_) {}

      try {
        final fToMe = await db
            .collection('follows')
            .where('targetUid', isEqualTo: widget.myUid)
            .limit(100)
            .get();
        for (final d in fToMe.docs) {
          final f = (d.data()['followerUid'] ?? d.data()['uid'] ?? '')
              .toString()
              .trim();
          if (f.isNotEmpty) followedSet.add(f);
        }
      } catch (_) {}

      followedSet.remove(widget.myUid);
      followingSet.remove(widget.myUid);

      final List<String> mutual =
          followedSet.where((id) => followingSet.contains(id)).toList();

      final Set<String> allToFetch = <String>{
        ...followedSet,
        ...followingSet,
        ...mutual,
      };

      // Fetch profiles in parallel for fast loading without hanging
      final missingUids = allToFetch
          .where((id) => !_profilesCache.containsKey(id))
          .toList();
      await Future.wait(missingUids.map((targetUid) async {
        try {
          final snap = await db
              .collection('users')
              .doc(targetUid)
              .get()
              .timeout(const Duration(seconds: 5));
          if (snap.exists && snap.data() != null) {
            _profilesCache[targetUid] = snap.data()!;
          } else {
            _profilesCache[targetUid] = {'name': 'User', 'numericId': 0};
          }
        } catch (_) {
          _profilesCache[targetUid] = {'name': 'User', 'numericId': 0};
        }
      }));

      if (mounted) {
        setState(() {
          _followedUids = followedSet.toList();
          _followingUids = followingSet.toList();
          _friendUids = mutual;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  List<String> _toStringList(dynamic raw) {
    if (raw is List) {
      return raw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return const [];
  }

  Future<void> _toggleFollowUser(String targetUid) async {
    if (_busyUids.contains(targetUid)) return;
    setState(() => _busyUids.add(targetUid));

    final db = FirebaseFirestore.instance;
    final bool currentlyFollowing = _followingUids.contains(targetUid);

    try {
      final myRef = db.collection('users').doc(widget.myUid);
      final targetRef = db.collection('users').doc(targetUid);

      if (currentlyFollowing) {
        await myRef.set({
          'followingUids': FieldValue.arrayRemove([targetUid]),
          'followingCount': FieldValue.increment(-1),
        }, SetOptions(merge: true));

        await targetRef.set({
          'followedUids': FieldValue.arrayRemove([widget.myUid]),
          'followedCount': FieldValue.increment(-1),
        }, SetOptions(merge: true));

        _followingUids.remove(targetUid);
      } else {
        await myRef.set({
          'followingUids': FieldValue.arrayUnion([targetUid]),
          'followingCount': FieldValue.increment(1),
        }, SetOptions(merge: true));

        await targetRef.set({
          'followedUids': FieldValue.arrayUnion([widget.myUid]),
          'followedCount': FieldValue.increment(1),
        }, SetOptions(merge: true));

        if (!_followingUids.contains(targetUid)) {
          _followingUids.add(targetUid);
        }
      }

      _friendUids = _followedUids
          .where((id) => _followingUids.contains(id))
          .toList();

      await myRef.set({
        'friendsCount': _friendUids.length,
      }, SetOptions(merge: true));
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() => _busyUids.remove(targetUid));
      }
    }
  }

  Future<void> _openDirectChat(String peerUid, Map<String, dynamic> peerData) async {
    final db = FirebaseFirestore.instance;
    final String peerName =
        (peerData['name'] ?? peerData['nickname'] ?? 'User').toString();
    final String peerAvatar =
        (peerData['avatarUrl'] ?? peerData['photoURL'] ?? '').toString();

    final ids = [widget.myUid, peerUid]..sort();
    final String chatId = "${ids[0]}_${ids[1]}";

    try {
      await db.collection('direct_chats').doc(chatId).set({
        'participants': [widget.myUid, peerUid],
        'participantNames': {
          widget.myUid: widget.myName,
          peerUid: peerName,
        },
        'participantAvatars': {
          widget.myUid: widget.myAvatar,
          peerUid: peerAvatar,
        },
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}

    if (!mounted) return;
    Navigator.pop(context);
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DirectChatScreen(
          myUid: widget.myUid,
          peerUid: peerUid,
          peerName: peerName,
          peerAvatar: peerAvatar,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<String> activeList = _selectedTab == 0
        ? _followedUids
        : (_selectedTab == 1 ? _followingUids : _friendUids);

    final String emptyLabel = _selectedTab == 0
        ? "No followers yet"
        : (_selectedTab == 1
            ? "You are not following anyone yet"
            : "No mutual friends yet");

    return Container(
      height: MediaQuery.of(context).size.height * 0.72,
      decoration: const BoxDecoration(
        color: Color(0xFFF3F5F7),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 42,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.black26,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 12),
          // Top Segmented Tabs
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  _tabButton(0, "Followed (${_followedUids.length})"),
                  _tabButton(1, "Following (${_followingUids.length})"),
                  _tabButton(2, "Friends (${_friendUids.length})"),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(color: Color(0xFF14B8A6)),
                  )
                : activeList.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.people_outline_rounded,
                                size: 48, color: Color(0xFF94A3B8)),
                            const SizedBox(height: 8),
                            Text(
                              emptyLabel,
                              style: const TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        itemCount: activeList.length,
                        itemBuilder: (context, idx) {
                          final String targetUid = activeList[idx];
                          final Map<String, dynamic> uData =
                              _profilesCache[targetUid] ?? <String, dynamic>{};
                          final String uName =
                              (uData['name'] ?? uData['nickname'] ?? 'User')
                                  .toString();
                          final int uNumId =
                              (uData['numericId'] as num?)?.toInt() ?? 0;
                          final String? uAvatar =
                              (uData['avatarUrl'] ?? uData['photoURL'])
                                  ?.toString();
                          final ImageProvider? imgProv =
                              widget.resolveAvatar(uAvatar);
                          final bool isFollowing =
                              _followingUids.contains(targetUid);
                          final bool isBusy = _busyUids.contains(targetUid);

                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 23,
                                  backgroundColor: const Color(0xFF9B87B5),
                                  backgroundImage: imgProv,
                                  child: imgProv == null
                                      ? const Icon(Icons.person_rounded,
                                          color: Colors.white, size: 26)
                                      : null,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        uName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF111827),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        uNumId > 0
                                            ? "ID: $uNumId"
                                            : "Member",
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF64748B),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.chat_bubble_outline_rounded,
                                    color: Color(0xFF14B8A6),
                                    size: 21,
                                  ),
                                  tooltip: "Message",
                                  onPressed: () =>
                                      _openDirectChat(targetUid, uData),
                                ),
                                const SizedBox(width: 4),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: isFollowing
                                        ? const Color(0xFFE2E8F0)
                                        : const Color(0xFF14B8A6),
                                    foregroundColor: isFollowing
                                        ? const Color(0xFF334155)
                                        : Colors.white,
                                    elevation: 0,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 8),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  onPressed: isBusy
                                      ? null
                                      : () => _toggleFollowUser(targetUid),
                                  child: Text(
                                    isFollowing ? "Following" : "Follow",
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _tabButton(int index, String label) {
    final bool isSelected = _selectedTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _selectedTab = index),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFF14B8A6) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: isSelected ? Colors.white : const Color(0xFF475569),
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// FULL EDIT PROFILE PAGE (Photo + Nickname + Bio + Gender + Country)
// ============================================================================
class _EditProfileScreen extends StatefulWidget {
  final String currentName;
  final String currentBio;
  final String currentGender;
  final String currentCountry;
  final String? currentAvatarUrl;
  final int numericId;
  final VoidCallback onChangePhotoTap;
  final ImageProvider? Function(String? url) resolveAvatar;

  const _EditProfileScreen({
    required this.currentName,
    required this.currentBio,
    required this.currentGender,
    required this.currentCountry,
    required this.currentAvatarUrl,
    required this.numericId,
    required this.onChangePhotoTap,
    required this.resolveAvatar,
  });

  @override
  State<_EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<_EditProfileScreen> {
  late TextEditingController _nameController;
  late TextEditingController _bioController;
  late String _selectedGender;
  late String _selectedCountry;
  bool _saving = false;

  static const List<String> _countries = [
    "Ethiopia 🇪🇹",
    "Saudi Arabia 🇸🇦",
    "UAE 🇦🇪",
    "Kuwait 🇰🇼",
    "Qatar 🇶🇦",
    "USA 🇺🇸",
    "UK 🇬🇧",
    "Global 🌍",
  ];

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.currentName);
    _bioController = TextEditingController(text: widget.currentBio);
    _selectedGender =
        widget.currentGender.isNotEmpty ? widget.currentGender : "Male";
    _selectedCountry = _countries.contains(widget.currentCountry)
        ? widget.currentCountry
        : "Ethiopia 🇪🇹";
  }

  @override
  void dispose() {
    _nameController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  Future<void> _saveProfile() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final String newName = _nameController.text.trim();
    if (newName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Nickname cannot be empty.")),
      );
      return;
    }

    setState(() {
      _saving = true;
    });
    try {
      final String newBio = _bioController.text.trim();
      final String flagOnly = _selectedCountry.split(' ').last;

      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'name': newName,
        'nickname': newName,
        'bio': newBio,
        'gender': _selectedGender,
        'country': _selectedCountry,
        'flag': flagOnly,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // Sync updated nickname/country everywhere (rooms, hosts, direct_chats)
      try {
        final db = FirebaseFirestore.instance;
        await db.collection('rooms').doc('room_${user.uid}').set({
          'hostName': newName,
          'country': _selectedCountry.split(' ').first,
        }, SetOptions(merge: true));

        final hostedRooms = await db
            .collection('rooms')
            .where('hostUid', isEqualTo: user.uid)
            .limit(10)
            .get();
        for (final doc in hostedRooms.docs) {
          await doc.reference.set({
            'hostName': newName,
          }, SetOptions(merge: true));
        }

        await db.collection('hosts').doc(user.uid).set({
          'name': newName,
        }, SetOptions(merge: true));

        final myChats = await db
            .collection('direct_chats')
            .where('participants', arrayContains: user.uid)
            .limit(40)
            .get();
        for (final doc in myChats.docs) {
          await doc.reference.set({
            'participantNames': {user.uid: newName},
          }, SetOptions(merge: true));
        }
      } catch (_) {}

      try {
        await user.updateDisplayName(newName);
      } catch (_) {}

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF14B8A6),
            content: Text(
              "Profile saved permanently!",
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Failed to save profile: $e")),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final String uid = user?.uid ?? "";

    return Scaffold(
      backgroundColor: const Color(0xFFF3F5F7),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF3F5F7),
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new,
              color: Color(0xFF111827), size: 19),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          "Edit Profile",
          style: TextStyle(
            color: Color(0xFF111827),
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12, top: 10, bottom: 10),
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF14B8A6),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: _saving ? null : _saveProfile,
              child: const Text(
                "Save",
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
              ),
            ),
          ),
        ],
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: uid.isNotEmpty
            ? FirebaseFirestore.instance.collection('users').doc(uid).snapshots()
            : null,
        builder: (context, snapshot) {
          String? liveAvatar = widget.currentAvatarUrl;
          final Map<String, dynamic>? data = snapshot.data?.data();
          if (data != null) {
            liveAvatar =
                (data['avatarUrl'] ?? data['photoURL'] ?? liveAvatar)
                    ?.toString();
          }
          final avatarImg = widget.resolveAvatar(liveAvatar);

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                GestureDetector(
                  onTap: widget.onChangePhotoTap,
                  child: Column(
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            width: 96,
                            height: 96,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border:
                                  Border.all(color: Colors.white, width: 3.5),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.12),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: CircleAvatar(
                              backgroundColor: const Color(0xFF9B87B5),
                              backgroundImage: avatarImg,
                              child: avatarImg == null
                                  ? const Icon(Icons.person_rounded,
                                      size: 50, color: Colors.white)
                                  : null,
                            ),
                          ),
                          Positioned(
                            bottom: 0,
                            right: 0,
                            child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: const Color(0xFF14B8A6),
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: Colors.white, width: 2.2),
                              ),
                              child: const Icon(Icons.camera_alt_rounded,
                                  color: Colors.white, size: 15),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        "Tap to change photo (Gallery / Files)",
                        style: TextStyle(
                          color: Color(0xFF14B8A6),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        "Nickname",
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF475569),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _nameController,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF111827),
                        ),
                        decoration: InputDecoration(
                          hintText: "Enter your nickname",
                          filled: true,
                          fillColor: const Color(0xFFF3F5F7),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        "Gender",
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF475569),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              onTap: () =>
                                  setState(() => _selectedGender = "Male"),
                              child: Container(
                                height: 44,
                                decoration: BoxDecoration(
                                  color: _selectedGender == "Male"
                                      ? const Color(0xFF14B8A6)
                                      : const Color(0xFFF3F5F7),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Center(
                                  child: Text(
                                    "♂ Male",
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: _selectedGender == "Male"
                                          ? Colors.white
                                          : const Color(0xFF475569),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: GestureDetector(
                              onTap: () =>
                                  setState(() => _selectedGender = "Female"),
                              child: Container(
                                height: 44,
                                decoration: BoxDecoration(
                                  color: _selectedGender == "Female"
                                      ? const Color(0xFFEC4899)
                                      : const Color(0xFFF3F5F7),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Center(
                                  child: Text(
                                    "♀ Female",
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: _selectedGender == "Female"
                                          ? Colors.white
                                          : const Color(0xFF475569),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        "Country / Region",
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF475569),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F5F7),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: _selectedCountry,
                            isExpanded: true,
                            items: _countries.map((c) {
                              return DropdownMenuItem<String>(
                                value: c,
                                child: Text(
                                  c,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF111827),
                                  ),
                                ),
                              );
                            }).toList(),
                            onChanged: (val) {
                              if (val != null) {
                                setState(() => _selectedCountry = val);
                              }
                            },
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        "Bio",
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF475569),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _bioController,
                        maxLines: 3,
                        maxLength: 100,
                        style: const TextStyle(
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF111827),
                        ),
                        decoration: InputDecoration(
                          hintText: "Write something about yourself...",
                          filled: true,
                          fillColor: const Color(0xFFF3F5F7),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

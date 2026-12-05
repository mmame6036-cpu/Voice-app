import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'wallet_screen.dart';
import 'backpack_screen.dart';

class StoreScreen extends StatefulWidget {
  final int userCoins;
  final int userNumericId;
  final Function(int)? onCoinsDeducted;

  const StoreScreen({
    super.key,
    required this.userCoins,
    this.userNumericId = 0,
    this.onCoinsDeducted,
  });

  @override
  State<StoreScreen> createState() => _StoreScreenState();
}

class _StoreScreenState extends State<StoreScreen> {
  final User? _currentUser = FirebaseAuth.instance.currentUser;
  int _selectedCategoryIndex = 3; // Defaults to Special ID
  late int _coins;
  int _currentNumericId = 0;
  int _originalNumericId = 0;
  bool _isBusy = false;
  StreamSubscription? _userSubscription;
  StreamSubscription? _claimedIdsSubscription;

  Set<String> _globallyClaimedSpecialIds = {};
  Map<String, String> _claimedSpecialIdOwners = {};

  static const Color kTealHeader = Color(0xFF00C4B4);
  static const Color kPageBg = Color(0xFFF3F6F8);
  static const Color kCardWhite = Color(0xFFFFFFFF);
  static const Color kSlotTint = Color(0xFFEAF7F6);
  static const Color kTextDark = Color(0xFF1F2937);
  static const Color kTextMuted = Color(0xFF6B7280);
  static const Color kGoldCoin = Color(0xFFF59E0B);
  static const Color kHotRed = Color(0xFFFF5A5F);
  static const Color kPurpleBadgeStart = Color(0xFF7C3AED);
  static const Color kPurpleBadgeEnd = Color(0xFFEC4899);
  static const Color kBlueBadgeStart = Color(0xFF0284C7);
  static const Color kBlueBadgeEnd = Color(0xFF3B82F6);

  static const List<Map<String, dynamic>> _categories = [
    {"id": "popular", "name": "Popular", "icon": Icons.local_fire_department_rounded, "color": Color(0xFFFF5A5F)},
    {"id": "frame", "name": "Frame", "icon": Icons.account_circle_rounded, "color": Color(0xFF10B981)},
    {"id": "entry", "name": "Entry", "icon": Icons.rocket_launch_rounded, "color": Color(0xFFEF4444)},
    {"id": "special_id", "name": "Special ID", "icon": Icons.badge_rounded, "color": Color(0xFFF59E0B)},
    {"id": "theme", "name": "Theme", "icon": Icons.image_rounded, "color": Color(0xFFA855F7)},
    {"id": "room_card", "name": "Room Card", "icon": Icons.assignment_ind_rounded, "color": Color(0xFFD946EF)},
    {"id": "room_frame", "name": "Room Frame", "icon": Icons.palette_rounded, "color": Color(0xFF3B82F6)},
    {"id": "profile_card", "name": "Profile Card", "icon": Icons.checkroom_rounded, "color": Color(0xFF06B6D4)},
  ];

  static const List<Map<String, dynamic>> _specialIdCatalog = [
    {"id": "sid_1133", "category": "special_id", "code": "1133", "name": "Special ID 1133", "price": 800000, "days": 30, "hot": true, "style": "purple"},
    {"id": "sid_1144", "category": "special_id", "code": "1144", "name": "Special ID 1144", "price": 800000, "days": 30, "hot": true, "style": "purple"},
    {"id": "sid_1166", "category": "special_id", "code": "1166", "name": "Special ID 1166", "price": 800000, "days": 30, "hot": true, "style": "purple"},
    {"id": "sid_1177", "category": "special_id", "code": "1177", "name": "Special ID 1177", "price": 800000, "days": 30, "hot": true, "style": "purple"},
    {"id": "sid_1188", "category": "special_id", "code": "1188", "name": "Special ID 1188", "price": 800000, "days": 30, "hot": true, "style": "purple"},
    {"id": "sid_1149", "category": "special_id", "code": "1149", "name": "Special ID 1149", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1138", "category": "special_id", "code": "1138", "name": "Special ID 1138", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1139", "category": "special_id", "code": "1139", "name": "Special ID 1139", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1140", "category": "special_id", "code": "1140", "name": "Special ID 1140", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1141", "category": "special_id", "code": "1141", "name": "Special ID 1141", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1142", "category": "special_id", "code": "1142", "name": "Special ID 1142", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1143", "category": "special_id", "code": "1143", "name": "Special ID 1143", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1145", "category": "special_id", "code": "1145", "name": "Special ID 1145", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1146", "category": "special_id", "code": "1146", "name": "Special ID 1146", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1147", "category": "special_id", "code": "1147", "name": "Special ID 1147", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1148", "category": "special_id", "code": "1148", "name": "Special ID 1148", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1137", "category": "special_id", "code": "1137", "name": "Special ID 1137", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1150", "category": "special_id", "code": "1150", "name": "Special ID 1150", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1151", "category": "special_id", "code": "1151", "name": "Special ID 1151", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1152", "category": "special_id", "code": "1152", "name": "Special ID 1152", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1153", "category": "special_id", "code": "1153", "name": "Special ID 1153", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1154", "category": "special_id", "code": "1154", "name": "Special ID 1154", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1156", "category": "special_id", "code": "1156", "name": "Special ID 1156", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1157", "category": "special_id", "code": "1157", "name": "Special ID 1157", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1158", "category": "special_id", "code": "1158", "name": "Special ID 1158", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1159", "category": "special_id", "code": "1159", "name": "Special ID 1159", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1160", "category": "special_id", "code": "1160", "name": "Special ID 1160", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1125", "category": "special_id", "code": "1125", "name": "Special ID 1125", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1100", "category": "special_id", "code": "1100", "name": "Special ID 1100", "price": 800000, "days": 30, "hot": true, "style": "purple"},
    {"id": "sid_1126", "category": "special_id", "code": "1126", "name": "Special ID 1126", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1130", "category": "special_id", "code": "1130", "name": "Special ID 1130", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1131", "category": "special_id", "code": "1131", "name": "Special ID 1131", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1132", "category": "special_id", "code": "1132", "name": "Special ID 1132", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1134", "category": "special_id", "code": "1134", "name": "Special ID 1134", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1135", "category": "special_id", "code": "1135", "name": "Special ID 1135", "price": 800000, "days": 30, "hot": false, "style": "blue"},
    {"id": "sid_1136", "category": "special_id", "code": "1136", "name": "Special ID 1136", "price": 800000, "days": 30, "hot": false, "style": "blue"},
  ];

  // Distinct catalogs for every single Store category so no category shows duplicate Special IDs!
  static const Map<String, List<Map<String, dynamic>>> _categoryCatalogs = {
    "frame": [
      {"id": "cyber_neon", "category": "frame", "code": "Cyber Neon", "name": "Cyber Neon Frame", "price": 25000, "days": 30, "hot": true, "emoji": "💠", "accent": 0xFF00E5FF},
      {"id": "emerald_vip", "category": "frame", "code": "Emerald VIP", "name": "Emerald VIP Frame", "price": 45000, "days": 30, "hot": true, "emoji": "💚", "accent": 0xFF10B981},
      {"id": "royal_fire", "category": "frame", "code": "Royal Fire", "name": "Royal Fire Frame", "price": 80000, "days": 30, "hot": true, "emoji": "🔥", "accent": 0xFFF59E0B},
      {"id": "golden_wings", "category": "frame", "code": "Golden Wings", "name": "Golden Wings Frame", "price": 120000, "days": 30, "hot": false, "emoji": "🪽", "accent": 0xFFD97706},
      {"id": "celestial_halo", "category": "frame", "code": "Celestial Halo", "name": "Celestial Halo Frame", "price": 150000, "days": 30, "hot": false, "emoji": "👑", "accent": 0xFF8B5CF6},
      {"id": "crimson_dragon", "category": "frame", "code": "Crimson Dragon", "name": "Crimson Dragon Frame", "price": 200000, "days": 30, "hot": true, "emoji": "🐉", "accent": 0xFFDC2626},
    ],
    "entry": [
      {"id": "entry_supercar", "category": "entry", "code": "Gold Supercar", "name": "Gold Supercar Ride", "price": 120000, "days": 30, "hot": true, "emoji": "🏎️", "accent": 0xFFF59E0B},
      {"id": "entry_helicopter", "category": "entry", "code": "VIP Helicopter", "name": "VIP Helicopter Ride", "price": 220000, "days": 30, "hot": true, "emoji": "🚁", "accent": 0xFF0284C7},
      {"id": "entry_yacht", "category": "entry", "code": "Luxury Yacht", "name": "Luxury Yacht Ride", "price": 350000, "days": 30, "hot": false, "emoji": "🛥️", "accent": 0xFF06B6D4},
      {"id": "entry_jet", "category": "entry", "code": "Private Jet", "name": "Private Jet Ride", "price": 500000, "days": 30, "hot": true, "emoji": "✈️", "accent": 0xFF7C3AED},
      {"id": "entry_rocket", "category": "entry", "code": "Space Rocket", "name": "Space Rocket Ride", "price": 750000, "days": 30, "hot": true, "emoji": "🚀", "accent": 0xFFEF4444},
      {"id": "entry_dragon", "category": "entry", "code": "Celestial Dragon", "name": "Celestial Dragon Ride", "price": 950000, "days": 30, "hot": true, "emoji": "🐲", "accent": 0xFFEC4899},
    ],
    "theme": [
      {"id": "theme_royal_gold", "category": "theme", "code": "Royal Gold", "name": "Royal Gold Room Theme", "price": 60000, "days": 30, "hot": true, "emoji": "🏛️", "accent": 0xFFD97706},
      {"id": "theme_cyber_city", "category": "theme", "code": "Cyber Night", "name": "Cyber Night Theme", "price": 85000, "days": 30, "hot": true, "emoji": "🌃", "accent": 0xFF6366F1},
      {"id": "theme_ocean_pearl", "category": "theme", "code": "Ocean Pearl", "name": "Ocean Pearl Theme", "price": 95000, "days": 30, "hot": false, "emoji": "🌊", "accent": 0xFF0EA5E9},
      {"id": "theme_sakura", "category": "theme", "code": "Sakura Bloom", "name": "Sakura Bloom Theme", "price": 110000, "days": 30, "hot": true, "emoji": "🌸", "accent": 0xFFEC4899},
    ],
    "room_card": [
      {"id": "rcard_vip_gold", "category": "room_card", "code": "VIP Gold Card", "name": "VIP Gold Room Card", "price": 50000, "days": 30, "hot": true, "emoji": "🎫", "accent": 0xFFF59E0B},
      {"id": "rcard_king_seal", "category": "room_card", "code": "King's Seal", "name": "King's Seal Room Card", "price": 90000, "days": 30, "hot": false, "emoji": "🛡️", "accent": 0xFFD946EF},
      {"id": "rcard_diamond", "category": "room_card", "code": "Diamond Pass", "name": "Diamond Room Card", "price": 140000, "days": 30, "hot": true, "emoji": "💎", "accent": 0xFF06B6D4},
      {"id": "rcard_emerald", "category": "room_card", "code": "Emerald Crest", "name": "Emerald Crest Card", "price": 180000, "days": 30, "hot": false, "emoji": "🔰", "accent": 0xFF10B981},
    ],
    "room_frame": [
      {"id": "rframe_aurora", "category": "room_frame", "code": "Aurora Glow", "name": "Aurora Room Frame", "price": 75000, "days": 30, "hot": true, "emoji": "🌌", "accent": 0xFF3B82F6},
      {"id": "rframe_golden_arch", "category": "room_frame", "code": "Golden Arch", "name": "Golden Arch Frame", "price": 130000, "days": 30, "hot": true, "emoji": "🖼️", "accent": 0xFFF59E0B},
      {"id": "rframe_phoenix", "category": "room_frame", "code": "Phoenix Border", "name": "Phoenix Room Frame", "price": 210000, "days": 30, "hot": false, "emoji": "🦅", "accent": 0xFFEF4444},
      {"id": "rframe_imperial", "category": "room_frame", "code": "Imperial Jade", "name": "Imperial Jade Frame", "price": 260000, "days": 30, "hot": true, "emoji": "🐉", "accent": 0xFF10B981},
    ],
    "profile_card": [
      {"id": "pcard_starlight", "category": "profile_card", "code": "Starlight", "name": "Starlight Profile Card", "price": 40000, "days": 30, "hot": true, "emoji": "✨", "accent": 0xFF06B6D4},
      {"id": "pcard_royal_velvet", "category": "profile_card", "code": "Royal Velvet", "name": "Royal Velvet Card", "price": 80000, "days": 30, "hot": true, "emoji": "👑", "accent": 0xFF7C3AED},
      {"id": "pcard_obsidian", "category": "profile_card", "code": "Obsidian Gold", "name": "Obsidian Gold Card", "price": 130000, "days": 30, "hot": false, "emoji": "🖤", "accent": 0xFFD97706},
      {"id": "pcard_phoenix", "category": "profile_card", "code": "Phoenix Flame", "name": "Phoenix Profile Card", "price": 175000, "days": 30, "hot": true, "emoji": "🔥", "accent": 0xFFEF4444},
    ],
  };

  Map<String, dynamic> _ownedItems = {};
  Map<String, dynamic> _equippedItems = {};

  @override
  void initState() {
    super.initState();
    _coins = widget.userCoins;
    _currentNumericId = widget.userNumericId;
    _originalNumericId = widget.userNumericId;
    _listenToUserData();
    _listenToClaimedSpecialIds();
  }

  @override
  void dispose() {
    _userSubscription?.cancel();
    _claimedIdsSubscription?.cancel();
    super.dispose();
  }

  void _listenToClaimedSpecialIds() {
    _claimedIdsSubscription = FirebaseFirestore.instance
        .collection('claimed_special_ids')
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      final Set<String> taken = {};
      final Map<String, String> owners = {};
      final now = DateTime.now();

      for (final doc in snap.docs) {
        final d = doc.data();
        final String ownerUid = (d['ownerUid'] ?? '').toString();
        final Timestamp? expTs = d['expiresAt'] as Timestamp?;
        final bool stillActive = expTs == null || expTs.toDate().isAfter(now);
        if (stillActive && ownerUid.isNotEmpty) {
          taken.add(doc.id);
          owners[doc.id] = ownerUid;
        }
      }

      setState(() {
        _globallyClaimedSpecialIds = taken;
        _claimedSpecialIdOwners = owners;
      });
    });
  }

  void _listenToUserData() {
    final user = _currentUser;
    if (user == null) return;
    _userSubscription = FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .snapshots()
        .listen((snapshot) {
      if (snapshot.exists && snapshot.data() != null && mounted) {
        final data = snapshot.data()!;
        final Map<String, dynamic> rawInv =
            Map<String, dynamic>.from(data['inventory'] ?? {});
        final Map<String, dynamic> rawEq =
            Map<String, dynamic>.from(data['equipped'] ?? {});

        // Automatically expire items whose 30-day period has ended
        final now = DateTime.now();
        final Map<String, dynamic> validInv = {};
        final Map<String, dynamic> expiredCleanup = {};
        bool hasExpired = false;

        rawInv.forEach((key, val) {
          if (val is Map) {
            final Timestamp? expTs = val['expiresAt'] as Timestamp?;
            if (expTs != null && expTs.toDate().isBefore(now)) {
              hasExpired = true;
              expiredCleanup['inventory.$key'] = FieldValue.delete();
              final String cat = (val['category'] ?? '').toString();
              if (cat.isNotEmpty && rawEq[cat] == key) {
                rawEq[cat] = "";
                expiredCleanup['equipped.$cat'] = "";
                if (cat == 'special_id') {
                  expiredCleanup['specialId'] = "";
                  final int origId =
                      (data['originalNumericId'] as num?)?.toInt() ?? 0;
                  if (origId > 0) {
                    expiredCleanup['numericId'] = origId;
                  }
                } else if (cat == 'frame') {
                  expiredCleanup['equippedFrame'] = "default";
                }
              }
            } else {
              validInv[key] = val;
            }
          }
        });

        if (hasExpired && expiredCleanup.isNotEmpty) {
          FirebaseFirestore.instance
              .collection('users')
              .doc(user.uid)
              .update(expiredCleanup)
              .catchError((_) {});
        }

        setState(() {
          _coins = (data['coins'] as num?)?.toInt() ?? _coins;
          _currentNumericId =
              (data['numericId'] as num?)?.toInt() ?? _currentNumericId;
          final int storedOrig =
              (data['originalNumericId'] as num?)?.toInt() ?? 0;
          if (storedOrig > 0) {
            _originalNumericId = storedOrig;
          } else if (_currentNumericId >= 10000) {
            _originalNumericId = _currentNumericId;
          }
          _ownedItems = validInv;
          _equippedItems = rawEq;
        });
        widget.onCoinsDeducted?.call(_coins);
      }
    });
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: isError ? Colors.redAccent : kTextDark,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  bool _isItemOwned(String itemId) {
    return _ownedItems.containsKey(itemId);
  }

  bool _isItemEquipped(String category, String itemId) {
    return _equippedItems[category] == itemId;
  }

  String _categoryDisplayName(String catId) {
    for (final c in _categories) {
      if (c['id'] == catId) return (c['name'] ?? 'Item').toString();
    }
    return "Item";
  }

  int _remainingDaysForItem(String itemId, int defaultDays) {
    final entry = _ownedItems[itemId];
    if (entry is Map && entry['expiresAt'] is Timestamp) {
      final exp = (entry['expiresAt'] as Timestamp).toDate();
      final diff = exp.difference(DateTime.now()).inDays;
      return diff < 0 ? 0 : diff;
    }
    return defaultDays;
  }

  List<Map<String, dynamic>> _buildFallbackItemsForCategory(String catId) {
    if (catId == "special_id") {
      return _specialIdCatalog
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (catId == "popular") {
      // Curated mix across Special IDs, Frames, Rides, and Themes
      final List<Map<String, dynamic>> mix = [];
      mix.addAll(_specialIdCatalog
          .take(4)
          .map((e) => Map<String, dynamic>.from(e)));
      mix.addAll((_categoryCatalogs["frame"] ?? [])
          .take(2)
          .map((e) => Map<String, dynamic>.from(e)));
      mix.addAll((_categoryCatalogs["entry"] ?? [])
          .take(2)
          .map((e) => Map<String, dynamic>.from(e)));
      mix.addAll((_categoryCatalogs["theme"] ?? [])
          .take(2)
          .map((e) => Map<String, dynamic>.from(e)));
      return mix;
    }
    return (_categoryCatalogs[catId] ?? [])
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<void> _handleBuyOrEquip({
    required String categoryId,
    required String itemId,
    required String codeLabel,
    required String displayName,
    required String emojiIcon,
    required int price,
    required int days,
  }) async {
    final user = _currentUser;
    if (user == null) {
      _showSnack("Please sign in first.", isError: true);
      return;
    }

    final bool owned = _isItemOwned(itemId);
    final bool equipped = _isItemEquipped(categoryId, itemId);

    // Check if Special ID is already owned by another user globally
    if (!owned && categoryId == 'special_id') {
      final String? ownerUid = _claimedSpecialIdOwners[codeLabel];
      if (_globallyClaimedSpecialIds.contains(codeLabel) &&
          ownerUid != null &&
          ownerUid != user.uid) {
        _showSnack("Special ID $codeLabel is already taken by another user!",
            isError: true);
        return;
      }
    }

    if (owned) {
      setState(() => _isBusy = true);
      try {
        final bool nextEquip = !equipped;
        final Map<String, dynamic> updates = {
          'equipped.$categoryId': nextEquip ? itemId : "",
          'updatedAt': FieldValue.serverTimestamp(),
        };

        if (categoryId == 'special_id') {
          updates['specialId'] = nextEquip ? codeLabel : "";
          final int? parsedSpecialNum = int.tryParse(codeLabel);
          if (nextEquip && parsedSpecialNum != null) {
            if (_originalNumericId <= 0 && _currentNumericId >= 10000) {
              updates['originalNumericId'] = _currentNumericId;
            }
            updates['numericId'] = parsedSpecialNum;
          } else if (!nextEquip && _originalNumericId > 0) {
            updates['numericId'] = _originalNumericId;
          }
        } else if (categoryId == 'frame') {
          updates['equippedFrame'] = nextEquip ? itemId : "default";
        } else if (categoryId == 'entry') {
          updates['equippedEntry'] = nextEquip ? itemId : "";
          updates['equippedEntryName'] = nextEquip ? displayName : "";
        } else if (categoryId == 'theme') {
          updates['equippedTheme'] = nextEquip ? itemId : "";
        }

        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .set(updates, SetOptions(merge: true));

        _showSnack(nextEquip
            ? "Equipped $displayName!"
            : "Unequipped $displayName");
      } catch (e) {
        _showSnack("Failed: $e", isError: true);
      } finally {
        if (mounted) setState(() => _isBusy = false);
      }
      return;
    }

    if (_coins < price) {
      _showSnack("Insufficient coins ($price needed). Opening Wallet...",
          isError: true);
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => WalletScreen(
            currentCoins: _coins,
            userNumericId: _currentNumericId,
            userUid: user.uid,
            onCoinsRecharged: (newC) {
              setState(() => _coins = newC);
              widget.onCoinsDeducted?.call(newC);
            },
          ),
        ),
      );
      return;
    }

    final String catTitle = _categoryDisplayName(categoryId);
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCardWhite,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          "Confirm $catTitle Purchase",
          style: const TextStyle(fontWeight: FontWeight.w800, color: kTextDark),
        ),
        content: Text(
          "Buy $displayName ($days Days) for $price Coins?",
          style: const TextStyle(color: kTextMuted, fontSize: 13.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("Cancel", style: TextStyle(color: kTextMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: kTealHeader,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("Buy Now",
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isBusy = true);
    try {
      final db = FirebaseFirestore.instance;
      final userRef = db.collection('users').doc(user.uid);
      final claimRef = db.collection('claimed_special_ids').doc(codeLabel);
      final DateTime expiresAt = DateTime.now().add(Duration(days: days));

      await db.runTransaction((tx) async {
        final snap = await tx.get(userRef);
        final uData = snap.data() ?? <String, dynamic>{};
        final int curCoins = ((uData['coins']) as num?)?.toInt() ?? 0;
        if (curCoins < price) {
          throw Exception("Insufficient coins");
        }

        if (categoryId == 'special_id') {
          final claimSnap = await tx.get(claimRef);
          if (claimSnap.exists && claimSnap.data() != null) {
            final cData = claimSnap.data()!;
            final String existingOwner = (cData['ownerUid'] ?? '').toString();
            final Timestamp? expTs = cData['expiresAt'] as Timestamp?;
            final bool active =
                expTs == null || expTs.toDate().isAfter(DateTime.now());
            if (active &&
                existingOwner.isNotEmpty &&
                existingOwner != user.uid) {
              throw Exception("Special ID $codeLabel was just claimed!");
            }
          }
          tx.set(claimRef, {
            'code': codeLabel,
            'itemId': itemId,
            'ownerUid': user.uid,
            'claimedAt': FieldValue.serverTimestamp(),
            'expiresAt': Timestamp.fromDate(expiresAt),
          });
        }

        final Map<String, dynamic> userUpdates = {
          'coins': curCoins - price,
          'wealthExp': FieldValue.increment(price),
          'inventory': {
            itemId: {
              'id': itemId,
              'name': displayName,
              'code': codeLabel,
              'icon': emojiIcon,
              'category': categoryId,
              'days': days,
              'purchasedAt': FieldValue.serverTimestamp(),
              'expiresAt': Timestamp.fromDate(expiresAt),
            }
          },
          'equipped': {
            categoryId: itemId,
          },
          'updatedAt': FieldValue.serverTimestamp(),
        };

        if (categoryId == 'special_id') {
          userUpdates['specialId'] = codeLabel;
          final int? parsedNum = int.tryParse(codeLabel);
          final int existingNumId =
              (uData['numericId'] as num?)?.toInt() ?? _currentNumericId;
          if ((uData['originalNumericId'] as num?)?.toInt() == null &&
              existingNumId >= 10000) {
            userUpdates['originalNumericId'] = existingNumId;
          }
          if (parsedNum != null) {
            userUpdates['numericId'] = parsedNum;
          }
        } else if (categoryId == 'frame') {
          userUpdates['equippedFrame'] = itemId;
        } else if (categoryId == 'entry') {
          userUpdates['equippedEntry'] = itemId;
          userUpdates['equippedEntryName'] = displayName;
        } else if (categoryId == 'theme') {
          userUpdates['equippedTheme'] = itemId;
        }

        tx.set(userRef, userUpdates, SetOptions(merge: true));
      });

      _showSnack("Purchased & equipped $displayName!");
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      _showSnack(msg, isError: true);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Widget _buildItemPreviewBadge({
    required String itemCat,
    required String code,
    required String emoji,
    required bool isPurple,
    required Color accentColor,
  }) {
    if (itemCat == "special_id") {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isPurple
                ? const [kPurpleBadgeStart, kPurpleBadgeEnd]
                : const [kBlueBadgeStart, kBlueBadgeEnd],
          ),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: (isPurple ? kPurpleBadgeStart : kBlueBadgeStart)
                  .withOpacity(0.35),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.diamond_rounded,
                color: Color(0xFFFEF08A), size: 16),
            const SizedBox(width: 5),
            Text(
              code,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 15,
                letterSpacing: 0.6,
              ),
            ),
          ],
        ),
      );
    }

    if (itemCat == "frame") {
      return Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              accentColor.withOpacity(0.28),
              accentColor.withOpacity(0.08),
            ],
          ),
          border: Border.all(color: accentColor, width: 3.0),
          boxShadow: [
            BoxShadow(
              color: accentColor.withOpacity(0.45),
              blurRadius: 10,
            ),
          ],
        ),
        child: Center(
          child: Text(emoji, style: const TextStyle(fontSize: 30)),
        ),
      );
    }

    return Container(
      width: 68,
      height: 68,
      decoration: BoxDecoration(
        color: accentColor.withOpacity(0.14),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: accentColor.withOpacity(0.55), width: 1.5),
      ),
      child: Center(
        child: Text(emoji, style: const TextStyle(fontSize: 36)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String activeCatId =
        _categories[_selectedCategoryIndex]["id"] as String;
    final String uid = _currentUser?.uid ?? "";

    return Scaffold(
      backgroundColor: kPageBg,
      appBar: AppBar(
        backgroundColor: kTealHeader,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              color: Colors.white, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          "Store",
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
        actions: [
          // Live Coin Balance Pill + Quick Wallet Recharge
          GestureDetector(
            onTap: () {
              if (uid.isEmpty) return;
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => WalletScreen(
                    currentCoins: _coins,
                    userNumericId: _currentNumericId,
                    userUid: uid,
                    onCoinsRecharged: (newC) {
                      setState(() => _coins = newC);
                      widget.onCoinsDeducted?.call(newC);
                    },
                  ),
                ),
              );
            },
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 11),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.22),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white38, width: 1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.monetization_on_rounded,
                      color: Color(0xFFFEF08A), size: 15),
                  const SizedBox(width: 4),
                  Text(
                    "$_coins",
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(width: 3),
                  const Icon(Icons.add_circle_rounded,
                      color: Color(0xFFFEF08A), size: 14),
                ],
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.backpack_rounded,
                color: Colors.white, size: 22),
            tooltip: "Backpack",
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const BackpackScreen()),
              );
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              // Top Category Grid (4x2)
              Container(
                color: kCardWhite,
                padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
                child: GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _categories.length,
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 6,
                    childAspectRatio: 1.15,
                  ),
                  itemBuilder: (context, idx) {
                    final cat = _categories[idx];
                    final bool isSel = _selectedCategoryIndex == idx;
                    final Color iconCol = cat["color"] as Color;
                    return GestureDetector(
                      onTap: () => setState(() => _selectedCategoryIndex = idx),
                      child: Container(
                        decoration: BoxDecoration(
                          color: isSel
                              ? kTealHeader.withOpacity(0.10)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              cat["icon"] as IconData,
                              color: iconCol,
                              size: 26,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              cat["name"] as String,
                              style: TextStyle(
                                color: isSel ? kTealHeader : kTextDark,
                                fontSize: 11.5,
                                fontWeight:
                                    isSel ? FontWeight.w800 : FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (isSel)
                              Container(
                                margin: const EdgeInsets.only(top: 3),
                                width: 18,
                                height: 3,
                                decoration: BoxDecoration(
                                  color: kTealHeader,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),

              const SizedBox(height: 8),

              // Items Grid
              Expanded(
                child: StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('store_items')
                      .where('category', isEqualTo: activeCatId)
                      .snapshots(),
                  builder: (context, snapshot) {
                    final List<Map<String, dynamic>> items = [];
                    if (snapshot.hasData && snapshot.data!.docs.isNotEmpty) {
                      for (final doc in snapshot.data!.docs) {
                        final d = doc.data() as Map<String, dynamic>;
                        final String cat =
                            (d['category'] ?? activeCatId).toString();
                        final String code =
                            (d['code'] ?? d['name'] ?? doc.id).toString();
                        items.add({
                          "id": (d['id'] ?? doc.id).toString(),
                          "category": cat,
                          "code": code,
                          "name": (d['name'] ?? code).toString(),
                          "price": (d['price'] as num?)?.toInt() ?? 50000,
                          "days": (d['days'] as num?)?.toInt() ?? 30,
                          "hot": d['hot'] == true,
                          "style":
                              (d['style'] ?? (d['hot'] == true ? 'purple' : 'blue'))
                                  .toString(),
                          "emoji": (d['emoji'] ?? d['icon'] ?? "🎁").toString(),
                          "accent": (d['accent'] as num?)?.toInt() ?? 0xFF00C4B4,
                        });
                      }
                    } else {
                      items.addAll(_buildFallbackItemsForCategory(activeCatId));
                    }

                    return GridView.builder(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                      itemCount: items.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 0.90,
                      ),
                      itemBuilder: (context, idx) {
                        final item = items[idx];
                        final String itemId = item["id"].toString();
                        final String itemCat =
                            (item["category"] ?? activeCatId).toString();
                        final String code = item["code"].toString();
                        final String displayName =
                            (item["name"] ?? code).toString();
                        final int price = (item["price"] as num).toInt();
                        final int days = (item["days"] as num).toInt();
                        final bool isHot = item["hot"] == true;
                        final bool isPurple = item["style"] == "purple";
                        final String emoji =
                            (item["emoji"] ?? "🎁").toString();
                        final Color accentColor = Color(
                            (item["accent"] as num?)?.toInt() ?? 0xFF00C4B4);

                        final bool owned = _isItemOwned(itemId);
                        final bool equipped =
                            _isItemEquipped(itemCat, itemId);
                        final bool takenByOther = !owned &&
                            itemCat == 'special_id' &&
                            _globallyClaimedSpecialIds.contains(code) &&
                            _claimedSpecialIdOwners[code] != uid;

                        final int remDays = owned
                            ? _remainingDaysForItem(itemId, days)
                            : days;

                        return GestureDetector(
                          onTap: () => _handleBuyOrEquip(
                            categoryId: itemCat,
                            itemId: itemId,
                            codeLabel: code,
                            displayName: displayName,
                            emojiIcon: emoji,
                            price: price,
                            days: days,
                          ),
                          child: Opacity(
                            opacity: takenByOther ? 0.58 : 1.0,
                            child: Container(
                              decoration: BoxDecoration(
                                color: kCardWhite,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: equipped
                                      ? kTealHeader
                                      : Colors.black.withOpacity(0.05),
                                  width: equipped ? 2.0 : 1.0,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.03),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Stack(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Container(
                                          height: 92,
                                          width: double.infinity,
                                          decoration: BoxDecoration(
                                            color: kSlotTint,
                                            borderRadius:
                                                BorderRadius.circular(10),
                                          ),
                                          child: Center(
                                            child: _buildItemPreviewBadge(
                                              itemCat: itemCat,
                                              code: code,
                                              emoji: emoji,
                                              isPurple: isPurple,
                                              accentColor: accentColor,
                                            ),
                                          ),
                                        ),
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment
                                                      .spaceBetween,
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    code,
                                                    style: const TextStyle(
                                                      color: kTextDark,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      fontSize: 13.5,
                                                    ),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                                if (takenByOther)
                                                  const Text(
                                                    "Sold",
                                                    style: TextStyle(
                                                      color: Colors.redAccent,
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                                  )
                                                else if (owned)
                                                  Text(
                                                    equipped
                                                        ? "Equipped"
                                                        : "${remDays}d left",
                                                    style: const TextStyle(
                                                      color: kTealHeader,
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(height: 3),
                                            Row(
                                              children: [
                                                const Icon(
                                                    Icons
                                                        .monetization_on_rounded,
                                                    color: kGoldCoin,
                                                    size: 15),
                                                const SizedBox(width: 4),
                                                Text(
                                                  "$price",
                                                  style: const TextStyle(
                                                    color: kGoldCoin,
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 13,
                                                  ),
                                                ),
                                                const Spacer(),
                                                Text(
                                                  "${days}d",
                                                  style: const TextStyle(
                                                    color: kTextMuted,
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (isHot)
                                    Positioned(
                                      top: 0,
                                      left: 0,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 3),
                                        decoration: const BoxDecoration(
                                          color: kHotRed,
                                          borderRadius: BorderRadius.only(
                                            topLeft: Radius.circular(14),
                                            bottomRight: Radius.circular(10),
                                          ),
                                        ),
                                        child: const Text(
                                          "HOT",
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
          if (_isBusy && uid.isNotEmpty)
            Container(
              color: Colors.black26,
              child: const Center(
                child: CircularProgressIndicator(color: kTealHeader),
              ),
            ),
        ],
      ),
    );
  }
}

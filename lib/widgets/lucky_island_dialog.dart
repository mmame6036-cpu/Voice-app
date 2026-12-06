import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:audioplayers/audioplayers.dart';
import '../widgets/royal_battle_sheet.dart';
import '../widgets/dragon_tiger_sheet.dart';
import '../widgets/teen_patti_dialog.dart';
import '../widgets/lucky_wheel_dialog.dart';
import '../screens/wallet_screen.dart';
import '../screens/vip_screen.dart';
import '../screens/store_screen.dart';

class _ArcadeGameItem {
  final String id;
  final String title;
  final String category; // slot, fishing, multiplayer
  final String badge; // HOT, NEW, PRO, or empty
  final String emoji;
  final List<Color> gradient;
  final bool isLatest;

  const _ArcadeGameItem({
    required this.id,
    required this.title,
    required this.category,
    this.badge = "",
    required this.emoji,
    required this.gradient,
    this.isLatest = false,
  });
}

class _IslandBoardTile {
  final String label;
  final double mult;
  final String type;
  final IconData icon;

  const _IslandBoardTile({
    required this.label,
    required this.mult,
    required this.type,
    required this.icon,
  });
}

/// Full-Screen Games Hub (matching 1000015399.mp4) with built-in Lucky Island Dice Arena,
/// Royal Battle, TeenPatti, Dragon vs Tiger, Chicken Road, Color Game, Slot & Fishing Games,
/// Live Square Winners, Chest, Ranking, G-VIP, Store, and Floating 8,000 Task Chest!
class LuckyIslandDialog extends StatefulWidget {
  final String roomId;
  final String userName;
  final String? userUid;
  final int userNumericId;

  const LuckyIslandDialog({
    super.key,
    this.roomId = "global_games_hub",
    this.userName = "Player",
    this.userUid,
    this.userNumericId = 0,
  });

  @override
  State<LuckyIslandDialog> createState() => _LuckyIslandDialogState();
}

class _LuckyIslandDialogState extends State<LuckyIslandDialog>
    with TickerProviderStateMixin {
  static const Color kBgDark = Color(0xFF0A241E);
  static const Color kCardDark = Color(0xFF10332B);
  static const Color kMintAccent = Color(0xFF00E5B0);
  static const Color kGold = Color(0xFFFFD700);
  static const Color kGoldLight = Color(0xFFFEF08A);

  final User? _currentUser = FirebaseAuth.instance.currentUser;
  final Random _rng = Random();

  int _selectedTabIndex = 1; // Defaults to 'Hot' matching video
  final List<String> _tabs = const [
    "Latest",
    "Hot",
    "Slot",
    "Fishing",
    "Multi Player",
  ];

  String _resolvedUid = "";
  String _displayName = "Player";
  String _avatarUrl = "";
  int _coins = 0;
  int _diamonds = 0;
  int _vipLevel = 0;
  int _numericId = 0;
  int _dailyRoundsPlayed = 0;
  bool _daily8000Claimed = false;
  String _dailyTaskDateKey = "";

  StreamSubscription? _userSub;
  StreamSubscription? _squareSub;
  late AnimationController _floatCtrl;

  List<Map<String, dynamic>> _squareWinners = [
    {
      "name": "hayat kasime",
      "mult": "50x",
      "gameId": "royal_battle",
      "gameTitle": "Royal Battle",
    },
    {
      "name": "Kadir Abdala",
      "mult": "50x",
      "gameId": "chicken_road",
      "gameTitle": "Chicken Road",
    },
  ];

  // Exact Games Catalog from 1000015399.mp4 in sequence
  static const List<_ArcadeGameItem> _allGames = [
    _ArcadeGameItem(
      id: "ocean_hunt",
      title: "Ocean Hunt",
      category: "fishing",
      badge: "HOT",
      emoji: "🐙",
      gradient: [Color(0xFF7C3AED), Color(0xFF2563EB)],
    ),
    _ArcadeGameItem(
      id: "jungle_hunt",
      title: "Jungle Hunt",
      category: "fishing",
      badge: "HOT",
      emoji: "🦁",
      gradient: [Color(0xFF15803D), Color(0xFFCA8A04)],
    ),
    _ArcadeGameItem(
      id: "royal_battle",
      title: "Royal Battle",
      category: "multiplayer",
      badge: "HOT",
      emoji: "👑",
      gradient: [Color(0xFFB91C1C), Color(0xFF7E22CE)],
    ),
    _ArcadeGameItem(
      id: "ocean_hunt_2",
      title: "Ocean Hunt II",
      category: "fishing",
      badge: "HOT",
      emoji: "🦈",
      gradient: [Color(0xFF0284C7), Color(0xFF4F46E5)],
    ),
    _ArcadeGameItem(
      id: "jungle_delight",
      title: "JungleDelight",
      category: "slot",
      badge: "HOT",
      emoji: "🐒",
      gradient: [Color(0xFF16A34A), Color(0xFF065F46)],
    ),
    _ArcadeGameItem(
      id: "garo_gems_3",
      title: "Garo Gems III",
      category: "slot",
      badge: "HOT",
      emoji: "👺",
      gradient: [Color(0xFFD97706), Color(0xFF991B1B)],
    ),
    _ArcadeGameItem(
      id: "garo_gems_2",
      title: "GaroGemsII",
      category: "slot",
      badge: "HOT",
      emoji: "🗿",
      gradient: [Color(0xFFB45309), Color(0xFF78350F)],
    ),
    _ArcadeGameItem(
      id: "garo_gems_1",
      title: "Garo Gems I",
      category: "slot",
      badge: "HOT",
      emoji: "🏺",
      gradient: [Color(0xFFDC2626), Color(0xFF92400E)],
    ),
    _ArcadeGameItem(
      id: "fruit_party",
      title: "Fruit Party",
      category: "slot",
      badge: "HOT",
      emoji: "🍓",
      gradient: [Color(0xFF16A34A), Color(0xFFEA580C)],
    ),
    _ArcadeGameItem(
      id: "bonanza_banana",
      title: "Bonanza Banana",
      category: "slot",
      badge: "NEW",
      emoji: "🍌",
      gradient: [Color(0xFFCA8A04), Color(0xFF15803D)],
      isLatest: true,
    ),
    _ArcadeGameItem(
      id: "fishing_tycoon",
      title: "Fishing Tycoon",
      category: "fishing",
      badge: "NEW",
      emoji: "🎣",
      gradient: [Color(0xFF0369A1), Color(0xFF0E7490)],
      isLatest: true,
    ),
    _ArcadeGameItem(
      id: "monkey_king",
      title: "The Monkey King",
      category: "slot",
      badge: "NEW",
      emoji: "🐵",
      gradient: [Color(0xFFEA580C), Color(0xFFB91C1C)],
      isLatest: true,
    ),
    _ArcadeGameItem(
      id: "blaze_fortune",
      title: "Blaze Of Fortune",
      category: "slot",
      badge: "NEW",
      emoji: "🔥",
      gradient: [Color(0xFF991B1B), Color(0xFFD97706)],
      isLatest: true,
    ),
    _ArcadeGameItem(
      id: "great_gold_grab",
      title: "Great Gold Grab",
      category: "slot",
      badge: "NEW",
      emoji: "💰",
      gradient: [Color(0xFF78350F), Color(0xFFF59E0B)],
      isLatest: true,
    ),
    _ArcadeGameItem(
      id: "lucky_piggy",
      title: "Lucky Piggy",
      category: "slot",
      badge: "NEW",
      emoji: "🐷",
      gradient: [Color(0xFFDB2777), Color(0xFF65A30D)],
      isLatest: true,
    ),
    _ArcadeGameItem(
      id: "storm_joker",
      title: "Storm Joker",
      category: "slot",
      badge: "NEW",
      emoji: "🃏",
      gradient: [Color(0xFF1D4ED8), Color(0xFF9333EA)],
      isLatest: true,
    ),
    _ArcadeGameItem(
      id: "fortune_rabbit",
      title: "Fortune Rabbit",
      category: "slot",
      badge: "NEW",
      emoji: "🐰",
      gradient: [Color(0xFFDC2626), Color(0xFFF59E0B)],
      isLatest: true,
    ),
    _ArcadeGameItem(
      id: "gates_olympus",
      title: "Gates of Olympus",
      category: "slot",
      badge: "NEW",
      emoji: "⚡",
      gradient: [Color(0xFF4338CA), Color(0xFF0284C7)],
      isLatest: true,
    ),
    _ArcadeGameItem(
      id: "starlight_princess",
      title: "Starlight Princess",
      category: "slot",
      badge: "NEW",
      emoji: "👸",
      gradient: [Color(0xFFEC4899), Color(0xFF6366F1)],
      isLatest: true,
    ),
    _ArcadeGameItem(
      id: "gems_sky",
      title: "Gems Sky",
      category: "slot",
      badge: "NEW",
      emoji: "💎",
      gradient: [Color(0xFFD946EF), Color(0xFFF59E0B)],
      isLatest: true,
    ),
    _ArcadeGameItem(
      id: "scratch_boxing",
      title: "Scratch Boxing",
      category: "slot",
      badge: "NEW",
      emoji: "🥊",
      gradient: [Color(0xFF991B1B), Color(0xFF1E293B)],
      isLatest: true,
    ),
    _ArcadeGameItem(
      id: "money_coming",
      title: "Money Coming",
      category: "slot",
      badge: "",
      emoji: "💵",
      gradient: [Color(0xFF15803D), Color(0xFFCA8A04)],
    ),
    _ArcadeGameItem(
      id: "lucky_77_pro",
      title: "Lucky77Pro",
      category: "slot",
      badge: "PRO",
      emoji: "7️⃣",
      gradient: [Color(0xFF16A34A), Color(0xFFDC2626)],
    ),
    _ArcadeGameItem(
      id: "crazy_777",
      title: "Crazy 777",
      category: "slot",
      badge: "",
      emoji: "🎰",
      gradient: [Color(0xFFB91C1C), Color(0xFF7E22CE)],
    ),
    _ArcadeGameItem(
      id: "fortune_tiger",
      title: "Fortune Tiger",
      category: "multiplayer",
      badge: "HOT",
      emoji: "🐯",
      gradient: [Color(0xFFEA580C), Color(0xFFB91C1C)],
    ),
    _ArcadeGameItem(
      id: "roulette",
      title: "Roulette",
      category: "multiplayer",
      badge: "",
      emoji: "🎡",
      gradient: [Color(0xFF15803D), Color(0xFF991B1B)],
    ),
    _ArcadeGameItem(
      id: "star_fighter",
      title: "Star Fighter",
      category: "fishing",
      badge: "",
      emoji: "🚀",
      gradient: [Color(0xFF1E3A8A), Color(0xFF9333EA)],
    ),
    _ArcadeGameItem(
      id: "mahjong_ways",
      title: "Mahjong Ways",
      category: "slot",
      badge: "",
      emoji: "🀄",
      gradient: [Color(0xFF166534), Color(0xFFB45309)],
    ),
    _ArcadeGameItem(
      id: "royal_fishing",
      title: "Royal Fishing",
      category: "fishing",
      badge: "",
      emoji: "🐡",
      gradient: [Color(0xFF0284C7), Color(0xFF1D4ED8)],
    ),
    _ArcadeGameItem(
      id: "royal_fishing_2",
      title: "Royal Fishing2",
      category: "fishing",
      badge: "",
      emoji: "🦑",
      gradient: [Color(0xFF6D28D9), Color(0xFF0284C7)],
    ),
    _ArcadeGameItem(
      id: "fruit_party_2",
      title: "Fruit Party2",
      category: "slot",
      badge: "",
      emoji: "🍇",
      gradient: [Color(0xFF9333EA), Color(0xFF16A34A)],
    ),
    _ArcadeGameItem(
      id: "golden_pinata",
      title: "Golden Pinata",
      category: "slot",
      badge: "",
      emoji: "🪅",
      gradient: [Color(0xFFD97706), Color(0xFFDB2777)],
    ),
    _ArcadeGameItem(
      id: "bounty_football",
      title: "Bounty Football",
      category: "multiplayer",
      badge: "",
      emoji: "⚽",
      gradient: [Color(0xFF15803D), Color(0xFF1E3A8A)],
    ),
    _ArcadeGameItem(
      id: "color_game",
      title: "Color Game",
      category: "multiplayer",
      badge: "HOT",
      emoji: "🎲",
      gradient: [Color(0xFF2563EB), Color(0xFFDC2626)],
    ),
    _ArcadeGameItem(
      id: "sweet_bonanza",
      title: "Sweet Bonanza",
      category: "slot",
      badge: "",
      emoji: "🍭",
      gradient: [Color(0xFFEC4899), Color(0xFF38BDF8)],
    ),
    _ArcadeGameItem(
      id: "firestorm_joker",
      title: "Firestorm Joker",
      category: "slot",
      badge: "",
      emoji: "👹",
      gradient: [Color(0xFF7F1D1D), Color(0xFFEA580C)],
    ),
    _ArcadeGameItem(
      id: "ganesha_gold",
      title: "GaneshaGold",
      category: "slot",
      badge: "",
      emoji: "🐘",
      gradient: [Color(0xFFB45309), Color(0xFF4C1D95)],
    ),
    _ArcadeGameItem(
      id: "dragon_ball",
      title: "Dragon Ball",
      category: "multiplayer",
      badge: "HOT",
      emoji: "🐉",
      gradient: [Color(0xFFEA580C), Color(0xFF1E3A8A)],
    ),
    _ArcadeGameItem(
      id: "golden_flower",
      title: "GoldenFlower",
      category: "multiplayer",
      badge: "",
      emoji: "🃏",
      gradient: [Color(0xFF4338CA), Color(0xFFDB2777)],
    ),
    _ArcadeGameItem(
      id: "aztec_magic_2",
      title: "Aztec Magic2",
      category: "slot",
      badge: "",
      emoji: "🗿",
      gradient: [Color(0xFF047857), Color(0xFFD97706)],
    ),
    _ArcadeGameItem(
      id: "pyramid_slots",
      title: "PyramidSlots",
      category: "slot",
      badge: "",
      emoji: "🏜️",
      gradient: [Color(0xFFB45309), Color(0xFF78350F)],
    ),
    _ArcadeGameItem(
      id: "super_ace",
      title: "Super Ace",
      category: "slot",
      badge: "HOT",
      emoji: "🂡",
      gradient: [Color(0xFFDC2626), Color(0xFFF59E0B)],
    ),
    _ArcadeGameItem(
      id: "aztec_bonanza",
      title: "AztecMagicBonanza",
      category: "slot",
      badge: "",
      emoji: "🪙",
      gradient: [Color(0xFF15803D), Color(0xFFCA8A04)],
    ),
    _ArcadeGameItem(
      id: "chicken_road",
      title: "ChickenRoad",
      category: "multiplayer",
      badge: "HOT",
      emoji: "🐔",
      gradient: [Color(0xFF1E293B), Color(0xFFF59E0B)],
    ),
    _ArcadeGameItem(
      id: "cosmo_x",
      title: "CosmoX",
      category: "multiplayer",
      badge: "",
      emoji: "🛸",
      gradient: [Color(0xFF0F172A), Color(0xFF0284C7)],
    ),
    _ArcadeGameItem(
      id: "kraken_3",
      title: "Kraken III",
      category: "fishing",
      badge: "",
      emoji: "🦑",
      gradient: [Color(0xFF065F46), Color(0xFF0369A1)],
    ),
    _ArcadeGameItem(
      id: "fishing_star",
      title: "Fishing Star",
      category: "fishing",
      badge: "",
      emoji: "🐳",
      gradient: [Color(0xFF0284C7), Color(0xFF2563EB)],
    ),
    _ArcadeGameItem(
      id: "yummy",
      title: "Yummy",
      category: "slot",
      badge: "",
      emoji: "🍩",
      gradient: [Color(0xFF7C3AED), Color(0xFFEC4899)],
    ),
    _ArcadeGameItem(
      id: "teen_patti",
      title: "TeenPatti",
      category: "multiplayer",
      badge: "HOT",
      emoji: "🃑",
      gradient: [Color(0xFF065F46), Color(0xFFB45309)],
    ),
    _ArcadeGameItem(
      id: "magic_slot",
      title: "MagicSLOT",
      category: "slot",
      badge: "",
      emoji: "🔮",
      gradient: [Color(0xFF6D28D9), Color(0xFFDB2777)],
    ),
    _ArcadeGameItem(
      id: "crazy_gems",
      title: "CrazyGems",
      category: "slot",
      badge: "",
      emoji: "💠",
      gradient: [Color(0xFFB91C1C), Color(0xFFD97706)],
    ),
    _ArcadeGameItem(
      id: "olympus",
      title: "olympus",
      category: "slot",
      badge: "",
      emoji: "🏛️",
      gradient: [Color(0xFF1D4ED8), Color(0xFFF59E0B)],
    ),
    _ArcadeGameItem(
      id: "dj_live",
      title: "DJlive",
      category: "multiplayer",
      badge: "",
      emoji: "🎧",
      gradient: [Color(0xFF4338CA), Color(0xFFEC4899)],
    ),
    _ArcadeGameItem(
      id: "sphinx_legend",
      title: "SphinxLegend",
      category: "slot",
      badge: "",
      emoji: "🦁",
      gradient: [Color(0xFF92400E), Color(0xFFD97706)],
    ),
    _ArcadeGameItem(
      id: "match_night",
      title: "Match Night",
      category: "multiplayer",
      badge: "",
      emoji: "🏆",
      gradient: [Color(0xFF1E3A8A), Color(0xFF15803D)],
    ),
    _ArcadeGameItem(
      id: "ludo",
      title: "Ludo",
      category: "multiplayer",
      badge: "HOT",
      emoji: "🎯",
      gradient: [Color(0xFF0284C7), Color(0xFF16A34A)],
    ),
    _ArcadeGameItem(
      id: "lucky_island_board",
      title: "Lucky Island",
      category: "multiplayer",
      badge: "HOT",
      emoji: "🏝️",
      gradient: [Color(0xFF0D9488), Color(0xFF0284C7)],
    ),
  ];

  @override
  void initState() {
    super.initState();
    _displayName = widget.userName.isNotEmpty ? widget.userName : "Player";
    _numericId = widget.userNumericId;
    _floatCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _initUserSync();
    _listenToSquareWinners();
  }

  @override
  void dispose() {
    _userSub?.cancel();
    _squareSub?.cancel();
    _floatCtrl.dispose();
    super.dispose();
  }

  String _todayKey() {
    final now = DateTime.now().toUtc().add(const Duration(hours: 6));
    return "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
  }

  void _initUserSync() {
    String uid = "";
    if (widget.userUid != null &&
        widget.userUid!.isNotEmpty &&
        widget.userUid != "user_guest_id") {
      uid = widget.userUid!;
    } else if (_currentUser != null) {
      uid = _currentUser!.uid;
    }
    _resolvedUid = uid;
    if (uid.isEmpty) return;

    _userSub = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .snapshots()
        .listen((snap) {
      if (!mounted || !snap.exists || snap.data() == null) return;
      final d = snap.data()!;
      final String today = _todayKey();
      final String storedDate = (d['gameTaskDate'] ?? '').toString();
      final int rounds =
          storedDate == today ? ((d['gameDailyRounds'] as num?)?.toInt() ?? 0) : 0;
      final bool claimed =
          storedDate == today && d['gameDaily8000Claimed'] == true;

      setState(() {
        _coins = (d['coins'] as num?)?.toInt() ?? 0;
        _diamonds = (d['points'] as num?)?.toInt() ?? 0;
        _vipLevel = (d['vipLevel'] as num?)?.toInt() ?? 0;
        if (d['numericId'] != null) {
          _numericId = (d['numericId'] as num).toInt();
        }
        final String dbName =
            (d['name'] ?? d['nickname'] ?? '').toString().trim();
        if (dbName.isNotEmpty) _displayName = dbName;
        _avatarUrl = (d['avatarUrl'] ?? d['photoURL'] ?? '').toString().trim();
        _dailyTaskDateKey = today;
        _dailyRoundsPlayed = rounds;
        _daily8000Claimed = claimed;
      });
    });
  }

  void _listenToSquareWinners() {
    _squareSub = FirebaseFirestore.instance
        .collection('game_square_winners')
        .orderBy('createdAt', descending: true)
        .limit(5)
        .snapshots()
        .listen((snap) {
      if (!mounted || snap.docs.isEmpty) return;
      final List<Map<String, dynamic>> liveList = [];
      for (final doc in snap.docs) {
        final d = doc.data();
        liveList.add({
          "name": (d['name'] ?? 'VIP Player').toString(),
          "mult": (d['mult'] ?? '50x').toString(),
          "gameId": (d['gameId'] ?? 'royal_battle').toString(),
          "gameTitle": (d['gameTitle'] ?? 'Royal Battle').toString(),
        });
      }
      setState(() {
        _squareWinners = liveList;
      });
    });
  }

  Future<void> _recordGameRoundProgress({
    required String gameId,
    required String gameTitle,
    int winMultiplier = 0,
  }) async {
    if (_resolvedUid.isEmpty) return;
    final String today = _todayKey();
    final userRef =
        FirebaseFirestore.instance.collection('users').doc(_resolvedUid);

    try {
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(userRef);
        final d = snap.data() ?? <String, dynamic>{};
        final String storedDate = (d['gameTaskDate'] ?? '').toString();
        final int curRounds = storedDate == today
            ? ((d['gameDailyRounds'] as num?)?.toInt() ?? 0)
            : 0;
        tx.set(
          userRef,
          {
            'gameTaskDate': today,
            'gameDailyRounds': curRounds + 1,
            if (storedDate != today) 'gameDaily8000Claimed': false,
          },
          SetOptions(merge: true),
        );
      });

      if (winMultiplier >= 10) {
        await FirebaseFirestore.instance.collection('game_square_winners').add({
          'uid': _resolvedUid,
          'name': _displayName,
          'mult': "${winMultiplier}x",
          'gameId': gameId,
          'gameTitle': gameTitle,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
    } catch (_) {}
  }

  Future<void> _claimDaily8000Chest() async {
    if (_resolvedUid.isEmpty) return;
    if (_dailyRoundsPlayed < 9) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              "Play ${9 - _dailyRoundsPlayed} more game rounds today to unlock 8,000 Coins!"),
        ),
      );
      return;
    }
    if (_daily8000Claimed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Today's 8,000 Coins reward already claimed!")),
      );
      return;
    }

    final String today = _todayKey();
    final userRef =
        FirebaseFirestore.instance.collection('users').doc(_resolvedUid);
    try {
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(userRef);
        final d = snap.data() ?? <String, dynamic>{};
        if (d['gameTaskDate'] == today && d['gameDaily8000Claimed'] == true) {
          return;
        }
        tx.set(
          userRef,
          {
            'coins': FieldValue.increment(8000),
            'gameTaskDate': today,
            'gameDaily8000Claimed': true,
          },
          SetOptions(merge: true),
        );
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("🎉 Claimed +8,000 Free Game Coins!"),
            backgroundColor: Color(0xFF16A34A),
          ),
        );
      }
    } catch (_) {}
  }

  List<_ArcadeGameItem> get _filteredGames {
    final String tab = _tabs[_selectedTabIndex];
    if (tab == "Latest") {
      return _allGames.where((g) => g.isLatest).toList();
    }
    if (tab == "Hot") {
      return _allGames;
    }
    if (tab == "Slot") {
      return _allGames.where((g) => g.category == "slot").toList();
    }
    if (tab == "Fishing") {
      return _allGames.where((g) => g.category == "fishing").toList();
    }
    return _allGames.where((g) => g.category == "multiplayer").toList();
  }

  ImageProvider? _resolveAvatar(String url) {
    if (url.isEmpty) return null;
    if (url.startsWith('data:image')) {
      try {
        final idx = url.indexOf(',');
        if (idx != -1) {
          final Uint8List bytes = base64Decode(url.substring(idx + 1));
          return MemoryImage(bytes);
        }
      } catch (_) {
        return null;
      }
    }
    if (url.startsWith('http')) return NetworkImage(url);
    return null;
  }

  void _openWallet() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WalletScreen(
          currentCoins: _coins,
          userNumericId: _numericId,
          userUid: _resolvedUid,
          onCoinsRecharged: (newC) {
            if (mounted) setState(() => _coins = newC);
          },
        ),
      ),
    );
  }

  void _openQuickShortcut(String key) {
    if (key == "store") {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => StoreScreen(
            userCoins: _coins,
            userNumericId: _numericId,
          ),
        ),
      );
      return;
    }
    if (key == "gvip") {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const VipScreen()),
      );
      return;
    }
    if (key == "chest") {
      _claimDaily8000Chest();
      return;
    }
    if (key == "ranking") {
      _showGameRankingSheet();
    }
  }

  void _showGameRankingSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: kCardDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        side: BorderSide(color: kGold, width: 1.4),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Row(
              children: [
                Icon(Icons.emoji_events_rounded, color: kGold, size: 22),
                SizedBox(width: 8),
                Text(
                  "Games Hall of Fame",
                  style: TextStyle(
                    color: kGoldLight,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...List.generate(_squareWinners.length, (i) {
              final w = _squareWinners[i];
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white12),
                ),
                child: Row(
                  children: [
                    Text(
                      "#${i + 1}",
                      style: const TextStyle(
                        color: kGold,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        w['name'].toString(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Text(
                      "Won ${w['mult']} in ${w['gameTitle']}",
                      style: const TextStyle(
                        color: kMintAccent,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  void _launchGame(_ArcadeGameItem game) {
    HapticFeedback.lightImpact();

    if (game.id == "royal_battle") {
      _recordGameRoundProgress(gameId: game.id, gameTitle: game.title);
      RoyalBattleSheet.show(
        context,
        roomId: widget.roomId,
        userName: _displayName,
        userUid: _resolvedUid,
        userNumericId: _numericId,
      );
      return;
    }

    if (game.id == "fortune_tiger" || game.id == "dragon_ball") {
      _recordGameRoundProgress(gameId: game.id, gameTitle: game.title);
      DragonTigerSheet.show(
        context,
        roomId: widget.roomId,
        userName: _displayName,
        userUid: _resolvedUid,
        userNumericId: _numericId,
      );
      return;
    }

    if (game.id == "teen_patti" || game.id == "golden_flower") {
      _recordGameRoundProgress(gameId: game.id, gameTitle: game.title);
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => TeenPattiDialog(
          currentCoins: _coins,
          onCoinsUpdated: (newC) {
            if (mounted) setState(() => _coins = newC);
          },
        ),
      );
      return;
    }

    if (game.id == "roulette") {
      _recordGameRoundProgress(gameId: game.id, gameTitle: game.title);
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => LuckyWheelDialog(
          currentCoins: _coins,
          onCoinsUpdated: (newC) {
            if (mounted) setState(() => _coins = newC);
          },
        ),
      );
      return;
    }

    if (game.id == "lucky_island_board") {
      _openClassicLuckyIslandBoard();
      return;
    }

    if (game.id == "chicken_road") {
      _openChickenRoadMiniGame();
      return;
    }

    if (game.id == "color_game") {
      _openColorGameMiniGame();
      return;
    }

    // Interactive Arcade Slot / Fishing Arena for all remaining titles
    _openUniversalArcadePlayDialog(game);
  }

  void _openChickenRoadMiniGame() {
    int bet = 100;
    int step = 0;
    bool crashed = false;
    final List<double> mults = [1.2, 1.5, 2.0, 3.0, 5.0, 10.0, 25.0, 50.0];

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF111827),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: kGold, width: 1.5),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (c, setM) {
          final double curMult = step == 0 ? 1.0 : mults[step - 1];
          final int cashoutAmt = (bet * curMult).round();

          return Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Text("🐔 Chicken Road",
                        style: TextStyle(
                            color: kGoldLight,
                            fontSize: 18,
                            fontWeight: FontWeight.w900)),
                    const Spacer(),
                    Text("🪙 $_coins",
                        style: const TextStyle(
                            color: kGold, fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 68,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: mults.length,
                    itemBuilder: (_, idx) {
                      final bool passed = idx < step;
                      final bool active = idx == step && !crashed;
                      return Container(
                        width: 64,
                        margin: const EdgeInsets.only(right: 8),
                        decoration: BoxDecoration(
                          color: passed
                              ? const Color(0xFF16A34A)
                              : (active
                                  ? Colors.amber.withOpacity(0.25)
                                  : Colors.white10),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: active ? kGold : Colors.white24,
                            width: active ? 2 : 1,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(active ? "🐔" : (passed ? "✅" : "🛣️"),
                                style: const TextStyle(fontSize: 20)),
                            Text("${mults[idx]}x",
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900)),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 14),
                if (step == 0)
                  Wrap(
                    spacing: 8,
                    children: [100, 500, 2000, 5000].map((b) {
                      return ChoiceChip(
                        label: Text("🪙 $b"),
                        selected: bet == b,
                        onSelected: (_) => setM(() => bet = b),
                      );
                    }).toList(),
                  ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kMintAccent,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: () async {
                          if (_resolvedUid.isEmpty) return;
                          if (step == 0) {
                            if (_coins < bet) return;
                            await FirebaseFirestore.instance
                                .collection('users')
                                .doc(_resolvedUid)
                                .update({'coins': FieldValue.increment(-bet)});
                            _recordGameRoundProgress(
                                gameId: "chicken_road",
                                gameTitle: "Chicken Road");
                          }
                          final bool hitCar = _rng.nextInt(100) < (24 + step * 7);
                          if (hitCar) {
                            setM(() {
                              crashed = true;
                              step = 0;
                            });
                          } else {
                            setM(() {
                              crashed = false;
                              step = min(mults.length, step + 1);
                            });
                          }
                        },
                        child: Text(
                          step == 0 ? "START CROSSING ($bet)" : "NEXT STEP 🐔",
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ),
                    if (step > 0 && !crashed) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: kGold,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          onPressed: () async {
                            final int multInt = curMult.round();
                            await FirebaseFirestore.instance
                                .collection('users')
                                .doc(_resolvedUid)
                                .update(
                                    {'coins': FieldValue.increment(cashoutAmt)});
                            if (multInt >= 10) {
                              _recordGameRoundProgress(
                                gameId: "chicken_road",
                                gameTitle: "Chicken Road",
                                winMultiplier: multInt,
                              );
                            }
                            setM(() => step = 0);
                          },
                          child: Text(
                            "CASHOUT +$cashoutAmt",
                            style: const TextStyle(fontWeight: FontWeight.w900),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (crashed)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text("💥 Oops! Hit traffic — tap START to try again!",
                        style: TextStyle(
                            color: Colors.redAccent,
                            fontWeight: FontWeight.bold)),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _openColorGameMiniGame() {
    final List<Map<String, dynamic>> colors = [
      {"name": "Red", "color": Colors.redAccent},
      {"name": "Blue", "color": Colors.blueAccent},
      {"name": "Green", "color": Colors.green},
      {"name": "Gold", "color": Colors.amber},
      {"name": "Purple", "color": Colors.purpleAccent},
      {"name": "White", "color": Colors.white},
    ];
    int selectedIdx = 0;
    int bet = 100;
    List<int> rolled = [0, 1, 2];
    int lastWin = 0;

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: kGold, width: 1.5),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (c, setM) => Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Text("🎲 Color Game",
                      style: TextStyle(
                          color: kGoldLight,
                          fontSize: 18,
                          fontWeight: FontWeight.w900)),
                  const Spacer(),
                  Text("🪙 $_coins",
                      style: const TextStyle(
                          color: kGold, fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: rolled.map((rIdx) {
                  return Container(
                    width: 54,
                    height: 54,
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      color: colors[rIdx]["color"] as Color,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: List.generate(colors.length, (i) {
                  final bool sel = selectedIdx == i;
                  return GestureDetector(
                    onTap: () => setM(() => selectedIdx = i),
                    child: Container(
                      width: 92,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color: (colors[i]["color"] as Color).withOpacity(0.85),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: sel ? kGoldLight : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          colors[i]["name"].toString(),
                          style: TextStyle(
                            color: i == 5 ? Colors.black : Colors.white,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [100, 500, 2000, 5000].map((b) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      label: Text("🪙 $b"),
                      selected: bet == b,
                      onSelected: (_) => setM(() => bet = b),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kGold,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: () async {
                    if (_resolvedUid.isEmpty || _coins < bet) return;
                    final nextRoll = [
                      _rng.nextInt(6),
                      _rng.nextInt(6),
                      _rng.nextInt(6),
                    ];
                    final int matches =
                        nextRoll.where((x) => x == selectedIdx).length;
                    final int win = matches > 0 ? bet * (matches + 1) : 0;
                    await FirebaseFirestore.instance
                        .collection('users')
                        .doc(_resolvedUid)
                        .update({'coins': FieldValue.increment(-bet + win)});
                    _recordGameRoundProgress(
                      gameId: "color_game",
                      gameTitle: "Color Game",
                      winMultiplier: matches > 0 ? (matches + 1) : 0,
                    );
                    setM(() {
                      rolled = nextRoll;
                      lastWin = win;
                    });
                  },
                  child: Text(
                    lastWin > 0
                        ? "WON +$lastWin! ROLL AGAIN"
                        : "ROLL DICE (🪙 $bet)",
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openUniversalArcadePlayDialog(_ArcadeGameItem game) {
    int bet = 100;
    bool spinning = false;
    List<String> reels = [game.emoji, "💎", game.emoji];
    int lastWin = 0;

    showModalBottomSheet(
      context: context,
      backgroundColor: kCardDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: kGold, width: 1.5),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (c, setM) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text("${game.emoji} ${game.title}",
                      style: const TextStyle(
                          color: kGoldLight,
                          fontSize: 18,
                          fontWeight: FontWeight.w900)),
                  const Spacer(),
                  Text("🪙 $_coins",
                      style: const TextStyle(
                          color: kGold, fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: game.gradient),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: kGold, width: 2),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: reels.map((sym) {
                    return Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: Colors.black45,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: kGoldLight),
                      ),
                      child: Center(
                        child: Text(sym, style: const TextStyle(fontSize: 38)),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [100, 500, 2000, 5000].map((b) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      label: Text("🪙 $b"),
                      selected: bet == b,
                      onSelected: spinning ? null : (_) => setM(() => bet = b),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kGold,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22)),
                  ),
                  onPressed: spinning
                      ? null
                      : () async {
                          if (_resolvedUid.isEmpty || _coins < bet) return;
                          setM(() => spinning = true);
                          await Future.delayed(
                              const Duration(milliseconds: 350));
                          final pool = [game.emoji, "💎", "7️⃣", "👑", "🍀"];
                          final int roll = _rng.nextInt(100);
                          int mult = 0;
                          List<String> nextReels;
                          if (roll < 2) {
                            mult = 50;
                            nextReels = [game.emoji, game.emoji, game.emoji];
                          } else if (roll < 10) {
                            mult = 5;
                            nextReels = ["👑", "👑", "👑"];
                          } else if (roll < 36) {
                            mult = 2;
                            nextReels = [game.emoji, game.emoji, "🍀"];
                          } else {
                            nextReels = [
                              pool[_rng.nextInt(pool.length)],
                              pool[_rng.nextInt(pool.length)],
                              pool[_rng.nextInt(pool.length)],
                            ];
                            if (nextReels[0] == nextReels[1] &&
                                nextReels[1] == nextReels[2]) {
                              nextReels[2] = "🍀";
                            }
                          }
                          final int win = bet * mult;
                          await FirebaseFirestore.instance
                              .collection('users')
                              .doc(_resolvedUid)
                              .update(
                                  {'coins': FieldValue.increment(-bet + win)});
                          _recordGameRoundProgress(
                            gameId: game.id,
                            gameTitle: game.title,
                            winMultiplier: mult,
                          );
                          if (win > 0) {
                            try {
                              final p = AudioPlayer();
                              await p.play(AssetSource('sounds/Five_win.mp3'));
                              p.onPlayerComplete.listen((_) => p.dispose());
                            } catch (_) {}
                          }
                          setM(() {
                            spinning = false;
                            reels = nextReels;
                            lastWin = win;
                          });
                        },
                  child: Text(
                    spinning
                        ? "PLAYING..."
                        : (lastWin > 0
                            ? "WON +$lastWin! PLAY AGAIN"
                            : "PLAY NOW (🪙 $bet)"),
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, fontSize: 14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openClassicLuckyIslandBoard() {
    int selectedBet = 100;
    int currentTileIndex = 0;
    bool isRolling = false;
    int lastDice = 1;

    const List<_IslandBoardTile> tiles = [
      _IslandBoardTile(label: "START", mult: 1.0, type: "start", icon: Icons.flag),
      _IslandBoardTile(label: "1.2x", mult: 1.2, type: "win", icon: Icons.monetization_on),
      _IslandBoardTile(label: "0x", mult: 0.0, type: "empty", icon: Icons.close),
      _IslandBoardTile(label: "2x", mult: 2.0, type: "win", icon: Icons.card_giftcard),
      _IslandBoardTile(label: "1.5x", mult: 1.5, type: "win", icon: Icons.monetization_on),
      _IslandBoardTile(label: "TRAP", mult: 0.0, type: "trap", icon: Icons.dangerous),
      _IslandBoardTile(label: "3x", mult: 3.0, type: "win", icon: Icons.card_giftcard),
      _IslandBoardTile(label: "0.5x", mult: 0.5, type: "win", icon: Icons.monetization_on),
      _IslandBoardTile(label: "CHEST", mult: 5.0, type: "chest", icon: Icons.archive),
      _IslandBoardTile(label: "1.2x", mult: 1.2, type: "win", icon: Icons.monetization_on),
      _IslandBoardTile(label: "0x", mult: 0.0, type: "empty", icon: Icons.close),
      _IslandBoardTile(label: "2.5x", mult: 2.5, type: "win", icon: Icons.card_giftcard),
      _IslandBoardTile(label: "0.8x", mult: 0.8, type: "win", icon: Icons.monetization_on),
      _IslandBoardTile(label: "LUCKY", mult: 10.0, type: "lucky", icon: Icons.stars),
      _IslandBoardTile(label: "1.5x", mult: 1.5, type: "win", icon: Icons.monetization_on),
      _IslandBoardTile(label: "JACKPOT", mult: 20.0, type: "jackpot", icon: Icons.diamond),
    ];

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (c, setM) => SizedBox(
          height: 560,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  children: [
                    const Text("🏝️ Lucky Island Dice",
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.bold)),
                    const Spacer(),
                    Text("🪙 $_coins  •  Last: $lastDice",
                        style: const TextStyle(color: kGold, fontSize: 12)),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: GridView.builder(
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: tiles.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                    ),
                    itemBuilder: (_, idx) {
                      final t = tiles[idx];
                      final bool active = currentTileIndex == idx;
                      return Container(
                        decoration: BoxDecoration(
                          color: active
                              ? kMintAccent.withOpacity(0.35)
                              : Colors.white10,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: active ? kMintAccent : Colors.white24,
                            width: active ? 2 : 1,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(t.icon,
                                color: active ? Colors.white : kGold, size: 18),
                            const SizedBox(height: 2),
                            Text(t.label,
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 9.5)),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [100, 500, 2000, 5000].map((b) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: ChoiceChip(
                        label: Text("🪙 $b"),
                        selected: selectedBet == b,
                        onSelected:
                            isRolling ? null : (_) => setM(() => selectedBet = b),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kGold,
                      foregroundColor: Colors.black,
                    ),
                    onPressed: isRolling
                        ? null
                        : () async {
                            if (_resolvedUid.isEmpty || _coins < selectedBet) {
                              return;
                            }
                            setM(() => isRolling = true);
                            await FirebaseFirestore.instance
                                .collection('users')
                                .doc(_resolvedUid)
                                .update({
                              'coins': FieldValue.increment(-selectedBet)
                            });
                            final int dice = _rng.nextInt(6) + 1;
                            lastDice = dice;
                            for (int s = 0; s < dice; s++) {
                              await Future.delayed(
                                  const Duration(milliseconds: 160));
                              setM(() => currentTileIndex =
                                  (currentTileIndex + 1) % tiles.length);
                            }
                            final landed = tiles[currentTileIndex];
                            final int win =
                                (selectedBet * landed.mult).round();
                            if (win > 0) {
                              await FirebaseFirestore.instance
                                  .collection('users')
                                  .doc(_resolvedUid)
                                  .update({'coins': FieldValue.increment(win)});
                            }
                            _recordGameRoundProgress(
                              gameId: "lucky_island_board",
                              gameTitle: "Lucky Island",
                              winMultiplier: landed.mult.round(),
                            );
                            setM(() => isRolling = false);
                          },
                    child: Text(
                      isRolling
                          ? "ROLLING..."
                          : "ROLL DICE (🪙 $selectedBet)",
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildShortcutItem({
    required String label,
    required String emoji,
    required Color bgTint,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: bgTint,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white12),
            ),
            child: Center(
              child: Text(emoji, style: const TextStyle(fontSize: 26)),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ImageProvider? avatarProvider = _resolveAvatar(_avatarUrl);
    final List<_ArcadeGameItem> visibleGames = _filteredGames;

    return Scaffold(
      backgroundColor: kBgDark,
      appBar: AppBar(
        backgroundColor: kBgDark,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              color: Colors.white, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text("🎮", style: TextStyle(fontSize: 18)),
            SizedBox(width: 6),
            Text(
              "Games",
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
      body: Stack(
        children: [
          CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              // 1. User Profile Header + Buy VIP + Coins/Diamonds + Recharge '+'
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                  child: Row(
                    children: [
                      Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: kGold, width: 2.2),
                        ),
                        child: CircleAvatar(
                          backgroundColor: const Color(0xFF1F2937),
                          backgroundImage: avatarProvider,
                          child: avatarProvider == null
                              ? const Icon(Icons.person,
                                  color: kGold, size: 28)
                              : null,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    _displayName,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w900,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.white12,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    _vipLevel > 0 ? "VIP$_vipLevel" : "No-VIP",
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                GestureDetector(
                                  onTap: () => _openQuickShortcut("gvip"),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 2.5),
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(
                                        colors: [
                                          Color(0xFFFDE047),
                                          Color(0xFFF59E0B),
                                        ],
                                      ),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Text(
                                      "Buy",
                                      style: TextStyle(
                                        color: Colors.black,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                const Icon(Icons.monetization_on_rounded,
                                    color: kGold, size: 17),
                                const SizedBox(width: 4),
                                Text(
                                  "$_coins",
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                const Icon(Icons.diamond_rounded,
                                    color: Color(0xFFC084FC), size: 17),
                                const SizedBox(width: 4),
                                Text(
                                  "$_diamonds",
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                GestureDetector(
                                  onTap: _openWallet,
                                  child: Container(
                                    width: 22,
                                    height: 22,
                                    decoration: const BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Color(0xFFF59E0B),
                                    ),
                                    child: const Icon(Icons.add_rounded,
                                        color: Colors.white, size: 16),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // 2. Four Quick Shortcuts: Chest | Ranking | G-VIP | Store
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _buildShortcutItem(
                        label: "Chest",
                        emoji: "🧰",
                        bgTint: const Color(0xFF065F46),
                        onTap: () => _openQuickShortcut("chest"),
                      ),
                      _buildShortcutItem(
                        label: "Ranking",
                        emoji: "🏆",
                        bgTint: const Color(0xFF78350F),
                        onTap: () => _openQuickShortcut("ranking"),
                      ),
                      _buildShortcutItem(
                        label: "G-VIP",
                        emoji: "💎",
                        bgTint: const Color(0xFF064E3B),
                        onTap: () => _openQuickShortcut("gvip"),
                      ),
                      _buildShortcutItem(
                        label: "Store",
                        emoji: "🏪",
                        bgTint: const Color(0xFF065F46),
                        onTap: () => _openQuickShortcut("store"),
                      ),
                    ],
                  ),
                ),
              ),

              // 3. Square Live Winners Banner Card
              SliverToBoxAdapter(
                child: Container(
                  margin: const EdgeInsets.fromLTRB(12, 0, 12, 14),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: kCardDark,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const Text(
                            "Square",
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const Spacer(),
                          GestureDetector(
                            onTap: _showGameRankingSheet,
                            child: const Row(
                              children: [
                                Text(
                                  "View all",
                                  style: TextStyle(
                                    color: Colors.white60,
                                    fontSize: 12,
                                  ),
                                ),
                                Icon(Icons.chevron_right_rounded,
                                    color: Colors.white60, size: 18),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ..._squareWinners.take(2).map((w) {
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [
                                Color(0xFF174A3E),
                                Color(0xFF284628),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: kGold.withOpacity(0.25), width: 0.9),
                          ),
                          child: Row(
                            children: [
                              const CircleAvatar(
                                radius: 18,
                                backgroundColor: Color(0xFF1F2937),
                                child: Text("🎉",
                                    style: TextStyle(fontSize: 18)),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: RichText(
                                  text: TextSpan(
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      height: 1.3,
                                    ),
                                    children: [
                                      TextSpan(
                                        text: "${w['name']} ",
                                        style: const TextStyle(
                                          color: kGoldLight,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const TextSpan(text: "so lucky and won "),
                                      TextSpan(
                                        text: "${w['mult']} ",
                                        style: const TextStyle(
                                          color: kGold,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                      const TextSpan(text: "the prize!"),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              GestureDetector(
                                onTap: () {
                                  final targetId = w['gameId'].toString();
                                  final found = _allGames.firstWhere(
                                    (g) => g.id == targetId,
                                    orElse: () => _allGames[2],
                                  );
                                  _launchGame(found);
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 6),
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      colors: [
                                        Color(0xFFFDE047),
                                        Color(0xFFF59E0B),
                                      ],
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: const Text(
                                    "Play",
                                    style: TextStyle(
                                      color: Colors.black,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),

              // 4. Games Section Title + 5 Category Filter Pills
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Text("🕹️", style: TextStyle(fontSize: 18)),
                          SizedBox(width: 6),
                          Text(
                            "Games",
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 34,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _tabs.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (context, idx) {
                            final bool sel = _selectedTabIndex == idx;
                            return GestureDetector(
                              onTap: () =>
                                  setState(() => _selectedTabIndex = idx),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 15, vertical: 7),
                                decoration: BoxDecoration(
                                  color: sel ? kMintAccent : kCardDark,
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Center(
                                  child: Text(
                                    _tabs[idx],
                                    style: TextStyle(
                                      color: sel ? Colors.black : Colors.white70,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // 5. 3-Column Arcade Games Grid
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 85),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.80,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, idx) {
                      final game = visibleGames[idx];
                      return GestureDetector(
                        onTap: () => _launchGame(game),
                        child: Column(
                          children: [
                            Expanded(
                              child: Stack(
                                children: [
                                  Container(
                                    width: double.infinity,
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: game.gradient,
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                      ),
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                        color: Colors.white24,
                                        width: 1.2,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: game.gradient.first
                                              .withOpacity(0.35),
                                          blurRadius: 8,
                                          offset: const Offset(0, 3),
                                        ),
                                      ],
                                    ),
                                    child: Center(
                                      child: Text(
                                        game.emoji,
                                        style: const TextStyle(fontSize: 44),
                                      ),
                                    ),
                                  ),
                                  if (game.badge.isNotEmpty)
                                    Positioned(
                                      top: 0,
                                      right: 0,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 7, vertical: 2.5),
                                        decoration: BoxDecoration(
                                          color: game.badge == "HOT"
                                              ? const Color(0xFFEF4444)
                                              : (game.badge == "PRO"
                                                  ? const Color(0xFFF59E0B)
                                                  : const Color(0xFF10B981)),
                                          borderRadius: const BorderRadius.only(
                                            topRight: Radius.circular(18),
                                            bottomLeft: Radius.circular(10),
                                          ),
                                        ),
                                        child: Text(
                                          game.badge,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 9,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              game.title,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      );
                    },
                    childCount: visibleGames.length,
                  ),
                ),
              ),
            ],
          ),

          // 6. Floating Right-Side 8,000 Coins Task Chest Widget (0/9)
          Positioned(
            right: 10,
            bottom: 88,
            child: AnimatedBuilder(
              animation: _floatCtrl,
              builder: (context, child) {
                return Transform.translate(
                  offset: Offset(0, -4 * _floatCtrl.value),
                  child: child,
                );
              },
              child: GestureDetector(
                onTap: _claimDaily8000Chest,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF15803D), Color(0xFF065F46)],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: kGold, width: 1.4),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.45),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text("🧰", style: TextStyle(fontSize: 26)),
                      const SizedBox(height: 2),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _daily8000Claimed
                              ? "Done"
                              : "🪙 8000\n${_dailyRoundsPlayed.clamp(0, 9)}/9",
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: kGoldLight,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                            height: 1.15,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

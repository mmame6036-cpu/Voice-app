import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:video_player/video_player.dart';
import 'wallet_screen.dart';
import 'vip_screen.dart';
import 'level_screen.dart';
import '../widgets/fish_shooter_game.dart';
import '../widgets/lucky_wheel_dialog.dart';
import '../widgets/teen_patti_dialog.dart';
import '../widgets/royal_battle_sheet.dart';
import '../widgets/room_control_sheets.dart';
import '../services/agora_service.dart';
import '../services/room_session_manager.dart';

const String channelName = "habesha_vip_room";

class GiftModel {
  final String id;
  final String name;
  final String icon;
  final int cost;
  final String videoPath;
  final bool isLucky;

  const GiftModel({
    required this.id,
    required this.name,
    required this.icon,
    this.cost = 0,
    required this.videoPath,
    this.isLucky = false,
  });
}

const List<GiftModel> availableGifts = [
  GiftModel(
    id: "1",
    name: "Luxury Airplane",
    icon: "✈️",
    cost: 500000,
    videoPath: "assets/svga/svga10.mp4",
  ),
  GiftModel(
    id: "2",
    name: "Lucky Package",
    icon: "🎁",
    cost: 500,
    videoPath: "assets/svga/svga13.mp4",
    isLucky: true,
  ),
  GiftModel(
    id: "3",
    name: "Wishing Lamp",
    icon: "🏮",
    cost: 60000,
    videoPath: "assets/svga/svga12.mp4",
  ),
  GiftModel(
    id: "4",
    name: "Thunder Descen...",
    icon: "⚡",
    cost: 10000000,
    videoPath: "assets/svga/svga10.mp4",
  ),
  GiftModel(
    id: "5",
    name: "Miracle Crystal",
    icon: "💎",
    cost: 40000,
    videoPath: "assets/svga/svga11.mp4",
  ),
  GiftModel(
    id: "6",
    name: "Rose cruise",
    icon: "🌹",
    cost: 1000000,
    videoPath: "assets/svga/svga12.mp4",
  ),
  GiftModel(
    id: "7",
    name: "Magic Hourglass",
    icon: "⏳",
    cost: 60000,
    videoPath: "assets/svga/svga13.mp4",
  ),
  GiftModel(
    id: "8",
    name: "Dreamy Castle",
    icon: "🏰",
    cost: 2500000,
    videoPath: "assets/svga/svga10.mp4",
  ),
  GiftModel(
    id: "9",
    name: "Off",
    icon: "👑",
    cost: 200,
    videoPath: "assets/svga/svga11.mp4",
  ),
  GiftModel(
    id: "10",
    name: "Cat",
    icon: "🐱",
    cost: 600,
    videoPath: "assets/svga/svga12.mp4",
  ),
  GiftModel(
    id: "11",
    name: "Fragrant Flowers",
    icon: "💐",
    cost: 200,
    videoPath: "assets/svga/svga12.mp4",
  ),
  GiftModel(
    id: "12",
    name: "Cool Bells",
    icon: "🔔",
    cost: 1000,
    videoPath: "assets/svga/svga13.mp4",
  ),
  GiftModel(
    id: "13",
    name: "Ice Cream",
    icon: "🍨",
    cost: 200,
    videoPath: "assets/svga/svga11.mp4",
  ),
  GiftModel(
    id: "14",
    name: "Phonograph",
    icon: "🎶",
    cost: 2000,
    videoPath: "assets/svga/svga10.mp4",
  ),
  GiftModel(
    id: "15",
    name: "Perfume Bottle",
    icon: "🧴",
    cost: 300,
    videoPath: "assets/svga/svga11.mp4",
  ),
  GiftModel(
    id: "16",
    name: "Angel's Heart",
    icon: "💠",
    cost: 4000,
    videoPath: "assets/svga/svga13.mp4",
  ),
];

const List<int> giftMultipliers = [1, 3, 7, 10, 33, 77, 100];

class GiftComboData {
  final String senderName;
  final String targetName;
  final String giftName;
  final String giftIcon;
  final int comboCount;

  GiftComboData({
    required this.senderName,
    required this.targetName,
    required this.giftName,
    required this.giftIcon,
    required this.comboCount,
  });
}

class _GameCenterEntry {
  final String id;
  final String title;
  final String emoji;
  final String badge;
  final List<Color> gradient;

  const _GameCenterEntry({
    required this.id,
    required this.title,
    required this.emoji,
    required this.badge,
    required this.gradient,
  });
}

const List<_GameCenterEntry> _gameCenterGames = [
  _GameCenterEntry(id: 'fishing_star', title: 'Fishing Star', emoji: '🦈', badge: '120x', gradient: [Color(0xFF0EA5E9), Color(0xFF1D4ED8)]),
  _GameCenterEntry(id: 'royal_battle', title: 'Royal Battle', emoji: '👑', badge: 'HOT', gradient: [Color(0xFFEC4899), Color(0xFF7E22CE)]),
  _GameCenterEntry(id: 'teen_patti', title: 'Teen Patti', emoji: '🃏', badge: 'LIVE', gradient: [Color(0xFFEF4444), Color(0xFF991B1B)]),
  _GameCenterEntry(id: 'lucky_wheel', title: 'Lucky Wheel', emoji: '🎡', badge: '100x', gradient: [Color(0xFFF59E0B), Color(0xFFB45309)]),
  _GameCenterEntry(id: 'dragon_tiger', title: 'Dragon Tiger', emoji: '🐉', badge: '2x', gradient: [Color(0xFFDC2626), Color(0xFF1E3A8A)]),
  _GameCenterEntry(id: 'greedy_cat', title: 'Greedy Cat', emoji: '🐱', badge: '45x', gradient: [Color(0xFFF97316), Color(0xFF9A3412)]),
  _GameCenterEntry(id: 'fruit_slots', title: 'Fruit Slots', emoji: '🍒', badge: '77x', gradient: [Color(0xFF16A34A), Color(0xFF065F46)]),
  _GameCenterEntry(id: 'crash_rocket', title: 'Crash Rocket', emoji: '🚀', badge: '50x', gradient: [Color(0xFF6366F1), Color(0xFF312E81)]),
  _GameCenterEntry(id: 'dice_king', title: 'Dice King', emoji: '🎲', badge: '6x', gradient: [Color(0xFF0D9488), Color(0xFF115E59)]),
  _GameCenterEntry(id: 'treasure_mine', title: 'Treasure Mine', emoji: '⛏️', badge: '30x', gradient: [Color(0xFFD97706), Color(0xFF78350F)]),
  _GameCenterEntry(id: 'candy_pop', title: 'Candy Pop', emoji: '🍬', badge: '25x', gradient: [Color(0xFFF472B6), Color(0xFF9D174D)]),
  _GameCenterEntry(id: 'shark_blitz', title: 'Shark Blitz', emoji: '🐋', badge: '95x', gradient: [Color(0xFF0284C7), Color(0xFF0C4A6E)]),
  _GameCenterEntry(id: 'diamond_rush', title: 'Diamond Rush', emoji: '💎', badge: '40x', gradient: [Color(0xFF38BDF8), Color(0xFF2563EB)]),
  _GameCenterEntry(id: 'pharaoh_spin', title: 'Pharaoh Spin', emoji: '🏺', badge: '80x', gradient: [Color(0xFFEAB308), Color(0xFF713F12)]),
  _GameCenterEntry(id: 'neon_plinko', title: 'Neon Plinko', emoji: '🟣', badge: '35x', gradient: [Color(0xFFA855F7), Color(0xFF4C1D95)]),
  _GameCenterEntry(id: 'vip_roulette', title: 'VIP Roulette', emoji: '🎰', badge: 'VIP', gradient: [Color(0xFFBE123C), Color(0xFF4C0519)]),
];

String _gradeFromAgencyPointsRoom(int pts) {
  if (pts >= 50000000) return 'S';
  if (pts >= 15000000) return 'A';
  if (pts >= 5000000) return 'B';
  if (pts >= 2000000) return 'C';
  return 'D';
}

String _resolveRoomUserAgencyGrade(Map<String, dynamic> data) {
  if (data['combinedAgencyPoints'] != null) {
    final int syncedPts = (data['combinedAgencyPoints'] as num).toInt();
    return _gradeFromAgencyPointsRoom(syncedPts);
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
  return _gradeFromAgencyPointsRoom(pts);
}

Color _resolveRoomUserAgencyColor(String grade) {
  if (grade == 'S') return const Color(0xFFD97706);
  if (grade == 'A') return const Color(0xFFDC2626);
  if (grade == 'B') return const Color(0xFF16A34A);
  if (grade == 'C') return const Color(0xFF78350F);
  return const Color(0xFF2563EB);
}

class RoomScreen extends StatefulWidget {
  final String roomTitle;
  final int initialCoins;
  final Function(int) onCoinUpdate;
  final int seatCount;
  final String? roomDocId;

  const RoomScreen({
    super.key,
    required this.roomTitle,
    required this.initialCoins,
    required this.onCoinUpdate,
    this.seatCount = 30,
    this.roomDocId,
  });

  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final User? _currentUser = FirebaseAuth.instance.currentUser;
  final AgoraService _agoraService = AgoraService();

  String get _activeRoomDocId {
    final custom = widget.roomDocId?.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    return channelName;
  }

  late int _currentCoins;
  late int _activeSeatCount;
  bool _isMicMuted = false;
  int? _mySeatIndex;
  late List<String?> _seats;
  late List<String?> _seatUids;
  late List<int> _seatAgoraUids;
  late List<int> _seatHeartbeats;
  late List<int> _seatGiftsCount;

  bool _isAllSeatsTargeted = false;

  // Royal Dark Party Theme Palette
  static const Color bgDarkTop = Color(0xFF1F160E);
  static const Color bgDarkMid = Color(0xFF14100C);
  static const Color bgDarkBottom = Color(0xFF0A0806);
  static const Color panelDark = Color(0xFF1C1712);
  static const Color cardBg = Color(0xFF262019);
  static const Color accentGold = Color(0xFFFFD700);
  static const Color goldLight = Color(0xFFFEF08A);
  static const Color goldDeep = Color(0xFFB45309);
  static const Color borderColor = Color(0xFF423626);
  static const Color tealActiveTab = Color(0xFF1ED7B5);

  String _roomAnnouncement =
      "ኑ እርስበርስ እየተረዳዳን በሰላም በፍቅር አብረን እንዝናና";
  String _selectedChatFilter = "All";

  String? _globalWinnerBannerText;
  String _globalWinnerGameType = "FISHING_STAR";
  late ScrollController _marqueeScrollController;
  Timer? _marqueeScrollTimer;

  bool _showGiftEffects = true;

  Map<String, dynamic>? _activeRedPacket;
  final Set<String> _claimedPacketIds = {};

  final List<Map<String, dynamic>> _chatMessages = [
    {
      'sender': 'System',
      'text': 'Welcome to the room! Please respect everyone.',
      'type': 'Room',
      'level': 18,
    },
  ];
  final TextEditingController _msgController = TextEditingController();

  int _myUid = 1753925;
  String _myDisplayName = "KEDIR";
  int _myLevel = 18;
  int _myVipFrameLevel = 0;

  VideoPlayerController? _videoController;
  bool _isPlayingVideo = false;

  GiftComboData? _activeComboData;
  Timer? _comboDismissTimer;
  late AnimationController _comboScaleController;
  late Animation<double> _comboScaleAnimation;
  int _currentComboStreak = 0;
  DateTime? _lastGiftTimestamp;
  String? _lastGiftTargetKey;

  late AnimationController _pulseController;
  final Set<int> _speakingSeatIndices = {};
  final Set<int> _mutedSeats = {};

  late RoomSettingsData _roomSettings;

  Timer? _micTrackerTimer;
  Timer? _seatHeartbeatTimer;
  StreamSubscription<DocumentSnapshot>? _roomSubscription;
  StreamSubscription<QuerySnapshot>? _chatSubscription;

  String _getDailyResetCycleKey() {
    final cycleNow = DateTime.now().toUtc().add(const Duration(hours: 6));
    final String y = cycleNow.year.toString();
    final String m = cycleNow.month.toString().padLeft(2, '0');
    final String d = cycleNow.day.toString().padLeft(2, '0');
    return "$y-$m-$d";
  }

  void _syncLiveMicStatusToSessionAndCloud() {
    final bool isOnMicNow = _mySeatIndex != null && !_isMicMuted;
    final mgr = RoomSessionManager.instance;
    mgr.hasActiveRoom = true;
    mgr.seatedIndex = _mySeatIndex;
    mgr.isMuted = _isMicMuted;

    final user = _currentUser;
    if (user != null) {
      FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .set(<String, dynamic>{
        'isOnMic': isOnMicNow,
        'isMuted': _isMicMuted,
        'activeSeatIndex': _mySeatIndex ?? -1,
      }, SetOptions(merge: true));
    }
  }

  void _recordMiniGamePlay(String gameType) {
    final user = _currentUser;
    if (user == null) return;
    final String cycleKey = _getDailyResetCycleKey();
    final userRef =
        FirebaseFirestore.instance.collection('users').doc(user.uid);

    FirebaseFirestore.instance.runTransaction((tx) async {
      final snap = await tx.get(userRef);
      if (!snap.exists) return;
      final data = snap.data() ?? <String, dynamic>{};

      if (gameType == 'TEEN_PATTI') {
        final String storedDate =
            (data['playedTeenPattiDate'] ?? '').toString();
        if (storedDate != cycleKey) {
          tx.set(
              userRef,
              {
                'playedTeenPattiDate': cycleKey,
                'todayTeenPattiPlays': 1,
              },
              SetOptions(merge: true));
        } else {
          tx.set(
              userRef,
              {
                'playedTeenPattiDate': cycleKey,
                'todayTeenPattiPlays': FieldValue.increment(1),
              },
              SetOptions(merge: true));
        }
      } else if (gameType == 'DRAGON') {
        final String storedDate = (data['playedDragonDate'] ?? '').toString();
        if (storedDate != cycleKey) {
          tx.set(
              userRef,
              {
                'playedDragonDate': cycleKey,
                'todayDragonPlays': 1,
              },
              SetOptions(merge: true));
        } else {
          tx.set(
              userRef,
              {
                'playedDragonDate': cycleKey,
                'todayDragonPlays': FieldValue.increment(1),
              },
              SetOptions(merge: true));
        }
      }
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentCoins = widget.initialCoins;
    _activeSeatCount = widget.seatCount < 30 ? 30 : widget.seatCount;
    _seats = List<String?>.filled(_activeSeatCount, null);
    _seatUids = List<String?>.filled(_activeSeatCount, null);
    _seatAgoraUids = List<int>.filled(_activeSeatCount, 0);
    _seatHeartbeats = List<int>.filled(_activeSeatCount, 0);
    _seatGiftsCount = List<int>.filled(_activeSeatCount, 0);

    _marqueeScrollController = ScrollController();

    if (_currentUser != null) {
      _myUid = (_currentUser!.uid.hashCode.abs() % 8999999) + 1000000;
    }

    _roomSettings = RoomSettingsData(
      roomName: widget.roomTitle,
      roomDescription: "Welcome to our room!",
      seatCount: _activeSeatCount,
      isAllMicClosed: false,
    );

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);

    _comboScaleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );

    _comboScaleAnimation = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.55), weight: 50),
      TweenSequenceItem(tween: Tween(begin: 1.55, end: 1.0), weight: 50),
    ]).animate(CurvedAnimation(
      parent: _comboScaleController,
      curve: Curves.easeOutBack,
    ));

    _startMarqueeTicker();
    _bootRoom();
  }

  void _startMarqueeTicker() {
    _marqueeScrollTimer?.cancel();
    _marqueeScrollTimer =
        Timer.periodic(const Duration(milliseconds: 45), (_) {
      if (!mounted || !_marqueeScrollController.hasClients) return;
      final maxScroll = _marqueeScrollController.position.maxScrollExtent;
      if (maxScroll <= 0) return;
      final nextOffset = _marqueeScrollController.offset + 1.2;
      if (nextOffset >= maxScroll) {
        _marqueeScrollController.jumpTo(0);
      } else {
        _marqueeScrollController.jumpTo(nextOffset);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      _vacateMySeatInFirestore();
    }
  }

  Future<void> _bootRoom() async {
    await _fetchUserProfile();
    await _initVoiceEngine();
    await _cleanStaleGhostSeatsOnJoin();
    _syncRoomWithFirestore();
    _startSeatHeartbeat();
    _listenToLiveRoomChats();
  }

  Future<void> _fetchUserProfile() async {
    final user = _currentUser;
    if (user == null) return;

    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      if (snap.exists) {
        final d = snap.data();
        if (d != null) {
          final int fetchedId = (d['numericId'] as num?)?.toInt() ?? 0;
          String fetchedName = "User";
          if (d['name'] != null) {
            fetchedName = d['name'].toString();
          } else if (d['displayName'] != null) {
            fetchedName = d['displayName'].toString();
          }

          final int wealthExpVal = (d['wealthExp'] as num?)?.toInt() ?? 0;
          final int wealthLvl = (LevelThresholdHelper.calculateWealth(
                  wealthExpVal)['level'] as int)
              .clamp(1, 99);

          final int vipLvl = (d['vipLevel'] as num?)?.toInt() ?? 0;
          final int frameLvl =
              (d['activeVipFrameLevel'] as num?)?.toInt() ?? vipLvl;
          final Timestamp? expTs = d['vipExpiresAt'] as Timestamp?;
          bool vipActive = false;
          if (vipLvl > 0) {
            if (expTs == null || expTs.toDate().isAfter(DateTime.now())) {
              vipActive = true;
            }
          }

          if (mounted) {
            setState(() {
              if (fetchedId > 0) {
                _myUid = fetchedId;
              }
              _myDisplayName = fetchedName;
              _myLevel = wealthLvl;
              _currentCoins = (d['coins'] as num?)?.toInt() ?? _currentCoins;
              _myVipFrameLevel = vipActive ? frameLvl : 0;
            });
          }
        }
      }
    } catch (e) {
      debugPrint("Fetch profile error: $e");
    }
  }

  Future<void> _cleanStaleGhostSeatsOnJoin() async {
    final roomRef =
        FirebaseFirestore.instance.collection('rooms').doc(_activeRoomDocId);
    try {
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(roomRef);
        if (!snap.exists) return;
        final data = snap.data() ?? <String, dynamic>{};
        final List rawSeats = List.from((data['seats'] as List?) ?? []);
        final List rawUids = List.from((data['seatUids'] as List?) ?? []);
        final List rawAgoraUids =
            List.from((data['seatAgoraUids'] as List?) ?? []);
        final List rawHeartbeats =
            List.from((data['seatHeartbeats'] as List?) ?? []);
        final List rawGifts = List.from((data['seatGifts'] as List?) ?? []);

        final int nowMs = DateTime.now().millisecondsSinceEpoch;
        const int staleTimeoutMs = 30000;
        bool changed = false;

        for (int i = 0; i < rawSeats.length; i++) {
          final String seatName = (rawSeats[i] ?? '').toString().trim();
          if (seatName.isEmpty) continue;

          final String uid =
              i < rawUids.length ? (rawUids[i] ?? '').toString().trim() : '';
          final int lastBeat = i < rawHeartbeats.length
              ? ((rawHeartbeats[i] as num?)?.toInt() ?? 0)
              : 0;

          final bool isMyOldGhost =
              _currentUser != null && uid == _currentUser!.uid;
          final bool isExpiredGhost =
              lastBeat == 0 || (nowMs - lastBeat) > staleTimeoutMs;

          if (isMyOldGhost || isExpiredGhost) {
            rawSeats[i] = null;
            if (i < rawUids.length) rawUids[i] = null;
            if (i < rawAgoraUids.length) rawAgoraUids[i] = 0;
            if (i < rawHeartbeats.length) rawHeartbeats[i] = 0;
            if (i < rawGifts.length) rawGifts[i] = 0;
            changed = true;
          }
        }

        if (changed) {
          tx.set(
              roomRef,
              {
                'seats': rawSeats,
                'seatUids': rawUids,
                'seatAgoraUids': rawAgoraUids,
                'seatHeartbeats': rawHeartbeats,
                'seatGifts': rawGifts,
              },
              SetOptions(merge: true));
        }
      });
    } catch (e) {
      debugPrint("Clean stale seats error: $e");
    }
  }

  void _startSeatHeartbeat() {
    _seatHeartbeatTimer?.cancel();
    _seatHeartbeatTimer =
        Timer.periodic(const Duration(seconds: 12), (_) async {
      final roomRef =
          FirebaseFirestore.instance.collection('rooms').doc(_activeRoomDocId);
      final int nowMs = DateTime.now().millisecondsSinceEpoch;
      const int staleTimeoutMs = 30000;

      try {
        await FirebaseFirestore.instance.runTransaction((tx) async {
          final snap = await tx.get(roomRef);
          if (!snap.exists) return;
          final data = snap.data() ?? <String, dynamic>{};

          final int len = _activeSeatCount;
          final List<dynamic> sList = List<dynamic>.generate(
              len,
              (i) => (data['seats'] is List && i < (data['seats'] as List).length)
                  ? (data['seats'] as List)[i]
                  : null);
          final List<dynamic> uList = List<dynamic>.generate(
              len,
              (i) => (data['seatUids'] is List &&
                      i < (data['seatUids'] as List).length)
                  ? (data['seatUids'] as List)[i]
                  : null);
          final List<int> aList = List<int>.generate(
              len,
              (i) => (data['seatAgoraUids'] is List &&
                      i < (data['seatAgoraUids'] as List).length)
                  ? (((data['seatAgoraUids'] as List)[i] as num?)?.toInt() ?? 0)
                  : 0);
          final List<int> hList = List<int>.generate(
              len,
              (i) => (data['seatHeartbeats'] is List &&
                      i < (data['seatHeartbeats'] as List).length)
                  ? (((data['seatHeartbeats'] as List)[i] as num?)?.toInt() ?? 0)
                  : 0);
          final List<int> gList = List<int>.generate(
              len,
              (i) => (data['seatGifts'] is List &&
                      i < (data['seatGifts'] as List).length)
                  ? (((data['seatGifts'] as List)[i] as num?)?.toInt() ?? 0)
                  : 0);

          bool changed = false;

          if (_mySeatIndex != null &&
              _mySeatIndex! >= 0 &&
              _mySeatIndex! < len &&
              _currentUser != null &&
              uList[_mySeatIndex!] == _currentUser!.uid) {
            hList[_mySeatIndex!] = nowMs;
            aList[_mySeatIndex!] = _myUid;
            changed = true;
          }

          for (int i = 0; i < len; i++) {
            if (i == _mySeatIndex) continue;
            final String name = (sList[i] ?? '').toString().trim();
            if (name.isEmpty) continue;
            if (hList[i] == 0 || (nowMs - hList[i]) > staleTimeoutMs) {
              sList[i] = null;
              uList[i] = null;
              aList[i] = 0;
              hList[i] = 0;
              gList[i] = 0;
              changed = true;
            }
          }

          if (changed) {
            tx.set(
                roomRef,
                {
                  'seats': sList,
                  'seatUids': uList,
                  'seatAgoraUids': aList,
                  'seatHeartbeats': hList,
                  'seatGifts': gList,
                },
                SetOptions(merge: true));
          }
        });
      } catch (_) {}
    });
  }

  Future<void> _vacateSeatByAgoraUid(int offlineAgoraUid) async {
    if (offlineAgoraUid <= 0) return;
    final roomRef =
        FirebaseFirestore.instance.collection('rooms').doc(_activeRoomDocId);
    try {
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(roomRef);
        if (!snap.exists) return;
        final data = snap.data() ?? <String, dynamic>{};
        final List sList = List.from((data['seats'] as List?) ?? []);
        final List uList = List.from((data['seatUids'] as List?) ?? []);
        final List aList = List.from((data['seatAgoraUids'] as List?) ?? []);
        final List hList = List.from((data['seatHeartbeats'] as List?) ?? []);
        final List gList = List.from((data['seatGifts'] as List?) ?? []);

        bool changed = false;
        for (int i = 0; i < aList.length; i++) {
          final int aUid = (aList[i] as num?)?.toInt() ?? 0;
          if (aUid == offlineAgoraUid) {
            if (i < sList.length) sList[i] = null;
            if (i < uList.length) uList[i] = null;
            aList[i] = 0;
            if (i < hList.length) hList[i] = 0;
            if (i < gList.length) gList[i] = 0;
            changed = true;
          }
        }

        if (changed) {
          tx.set(
              roomRef,
              {
                'seats': sList,
                'seatUids': uList,
                'seatAgoraUids': aList,
                'seatHeartbeats': hList,
                'seatGifts': gList,
              },
              SetOptions(merge: true));
        }
      });
    } catch (_) {}
  }

  void _syncRoomWithFirestore() {
    final roomRef =
        FirebaseFirestore.instance.collection('rooms').doc(_activeRoomDocId);
    _roomSubscription = roomRef.snapshots().listen((snapshot) {
      if (!snapshot.exists) return;
      final data = snapshot.data();
      if (data == null) return;

      if (mounted) {
        setState(() {
          if (data['roomName'] != null &&
              data['roomName'].toString().trim().isNotEmpty) {
            _roomSettings.roomName = data['roomName'].toString();
          } else if (data['roomTitle'] != null &&
              data['roomTitle'].toString().trim().isNotEmpty) {
            _roomSettings.roomName = data['roomTitle'].toString();
          }
          if (data['announcement'] != null) {
            _roomAnnouncement = data['announcement'].toString();
          }
          final dynamic rawMicClosed =
              data['isAllMicClosed'] ?? data['allMicsClosed'];
          if (rawMicClosed is bool) {
            _roomSettings.isAllMicClosed = rawMicClosed;
            if (_roomSettings.isAllMicClosed && _mySeatIndex != 0) {
              _isMicMuted = true;
              _agoraService.setMicrophoneMute(true);
              _stopMicMinutesTracking();
            }
          }
          if (data['isPkActive'] is bool) {
            _roomSettings.isPkActive = data['isPkActive'] as bool;
          }
          if (data.containsKey('roomPassword') || data.containsKey('password')) {
            final p = data['roomPassword'] ?? data['password'];
            _roomSettings.password =
                (p == null || p.toString().isEmpty) ? null : p.toString();
          }
          if (data['activeRedPacket'] is Map) {
            final rp =
                Map<String, dynamic>.from(data['activeRedPacket'] as Map);
            final int remaining = (rp['remainingCount'] as num?)?.toInt() ?? 0;
            _activeRedPacket = remaining > 0 ? rp : null;
          } else {
            _activeRedPacket = null;
          }
          if (data['latestWinnerBanner'] != null &&
              data['latestWinnerBanner'].toString().isNotEmpty) {
            _globalWinnerBannerText = data['latestWinnerBanner'].toString();
            _globalWinnerGameType =
                (data['latestWinnerGame'] ?? 'FISHING_STAR').toString();
          }
        });
      }

      if (data['seats'] is List) {
        final List incomingSeats = data['seats'] as List;
        final List incomingUids = (data['seatUids'] as List?) ?? [];
        final List incomingAgoraUids = (data['seatAgoraUids'] as List?) ?? [];
        final List incomingHeartbeats = (data['seatHeartbeats'] as List?) ?? [];
        final List incomingGifts = (data['seatGifts'] as List?) ?? [];

        if (mounted) {
          final int? previousSeat = _mySeatIndex;
          int? updatedSeat;

          setState(() {
            for (int i = 0; i < _activeSeatCount; i++) {
              final rawSeat = i < incomingSeats.length ? incomingSeats[i] : null;
              final String cleanSeat = (rawSeat ?? '').toString().trim();
              if (cleanSeat.isEmpty) {
                _seats[i] = null;
                _seatUids[i] = null;
                _seatAgoraUids[i] = 0;
                _seatHeartbeats[i] = 0;
                _seatGiftsCount[i] = 0;
              } else {
                _seats[i] = cleanSeat;
                final rawUid = i < incomingUids.length ? incomingUids[i] : null;
                final String cleanUid = (rawUid ?? '').toString().trim();
                _seatUids[i] = cleanUid.isEmpty ? null : cleanUid;
                _seatAgoraUids[i] = i < incomingAgoraUids.length
                    ? ((incomingAgoraUids[i] as num?)?.toInt() ?? 0)
                    : 0;
                _seatHeartbeats[i] = i < incomingHeartbeats.length
                    ? ((incomingHeartbeats[i] as num?)?.toInt() ?? 0)
                    : 0;
                if (i < incomingGifts.length) {
                  _seatGiftsCount[i] = (incomingGifts[i] as num?)?.toInt() ?? 0;
                } else {
                  _seatGiftsCount[i] = 0;
                }
              }
            }

            if (_currentUser != null) {
              if (_seatUids.contains(_currentUser!.uid)) {
                updatedSeat = _seatUids.indexOf(_currentUser!.uid);
              }
            }
            _mySeatIndex = updatedSeat;
          });

          _syncLiveMicStatusToSessionAndCloud();

          if (previousSeat == null) {
            if (updatedSeat != null) {
              _updateBroadcasterRole(true);
              if (!_isMicMuted) {
                _startMicMinutesTracking();
              }
            }
          } else if (updatedSeat == null) {
            _updateBroadcasterRole(false);
            _stopMicMinutesTracking();
          }
        }
      }
    });
  }

  void _listenToLiveRoomChats() {
    _chatSubscription = FirebaseFirestore.instance
        .collection('rooms')
        .doc(_activeRoomDocId)
        .collection('chats')
        .orderBy('timestamp', descending: true)
        .limit(40)
        .snapshots()
        .listen((querySnapshot) {
      if (querySnapshot.docs.isNotEmpty && mounted) {
        final List<Map<String, dynamic>> loadedMsgs = [];
        for (var doc in querySnapshot.docs.reversed) {
          final d = doc.data();
          final String sender = (d['sender'] ?? 'User').toString();
          final String txt = (d['text'] ?? '').toString();
          final int lvl = (d['level'] as num?)?.toInt() ?? 1;
          final bool isSys = d['isSystem'] == true ||
              sender == 'System' ||
              sender == 'Announcement';
          if (txt.isNotEmpty) {
            loadedMsgs.add({
              'sender': sender,
              'text': txt,
              'type': isSys ? 'Room' : 'Chat',
              'level': lvl,
            });
          }
        }
        setState(() {
          _chatMessages.clear();
          _chatMessages.addAll(loadedMsgs);
        });
      }
    });
  }

  void _startMicMinutesTracking() {
    _syncLiveMicStatusToSessionAndCloud();
    if (_micTrackerTimer != null && _micTrackerTimer!.isActive) {
      return;
    }
    _micTrackerTimer =
        Timer.periodic(const Duration(minutes: 1), (timer) async {
      final user = _currentUser;
      if (user == null) return;
      if (_mySeatIndex == null) return;
      if (_isMicMuted) return;

      try {
        final userRef =
            FirebaseFirestore.instance.collection('users').doc(user.uid);
        final hostRef =
            FirebaseFirestore.instance.collection('hosts').doc(user.uid);
        final snap = await userRef.get();
        final data = snap.data() ?? <String, dynamic>{};

        final String todayKey = _getDailyResetCycleKey();

        final String storedKey =
            (data['micDateKey'] ?? data['lastMicDate'] ?? '').toString();

        if (storedKey != todayKey) {
          final int crownInit = _mySeatIndex == 0 ? 1 : 0;
          await userRef.set(<String, dynamic>{
            'micDateKey': todayKey,
            'lastMicDate': todayKey,
            'todayMicMinutes': 1,
            'todayCrownMinutes': crownInit,
            'isOnMic': true,
            'isMuted': false,
          }, SetOptions(merge: true));

          await hostRef.set(<String, dynamic>{
            'micDateKey': todayKey,
            'liveDurationMinutesToday': 1,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        } else {
          final Map<String, dynamic> incData = <String, dynamic>{
            'micDateKey': todayKey,
            'lastMicDate': todayKey,
            'todayMicMinutes': FieldValue.increment(1),
            'isOnMic': true,
            'isMuted': false,
          };
          if (_mySeatIndex == 0) {
            incData['todayCrownMinutes'] = FieldValue.increment(1);
          }
          await userRef.set(incData, SetOptions(merge: true));

          await hostRef.set(<String, dynamic>{
            'micDateKey': todayKey,
            'liveDurationMinutesToday': FieldValue.increment(1),
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        }
      } catch (e) {
        debugPrint("Mic minutes tracking error: $e");
      }
    });
  }

  void _stopMicMinutesTracking() {
    _micTrackerTimer?.cancel();
    _micTrackerTimer = null;
    _syncLiveMicStatusToSessionAndCloud();
  }

  Future<void> _initVoiceEngine() async {
    try {
      _agoraService.onErrorCallback = (String errMsg) {
        if (mounted) {
          setState(() {
            _chatMessages.add({
              'sender': 'System',
              'text': errMsg,
              'type': 'Room',
              'level': 1,
            });
          });
        }
      };

      await _agoraService.initEngine(
        onUserJoined: (uid) {
          if (mounted) {
            setState(() {
              _chatMessages.add({
                'sender': 'System',
                'text': 'User $uid joined',
                'type': 'Room',
                'level': 18,
              });
            });
          }
        },
        onUserOffline: (uid) async {
          await _vacateSeatByAgoraUid(uid);
          if (mounted) {
            setState(() {
              _chatMessages.add({
                'sender': 'System',
                'text': 'User $uid left',
                'type': 'Room',
                'level': 18,
              });
            });
          }
        },
        onVolumeChanged: (speakers) {
          if (mounted) {
            setState(() {
              _speakingSeatIndices.clear();
              for (var speaker in speakers) {
                final int vol = speaker.volume ?? 0;
                if (vol > 4) {
                  if (speaker.uid == 0 || speaker.uid == _myUid) {
                    if (_mySeatIndex != null) {
                      _speakingSeatIndices.add(_mySeatIndex!);
                    }
                  } else if (speaker.uid != null) {
                    final int idx = _seatAgoraUids.indexOf(speaker.uid!);
                    if (idx != -1) {
                      _speakingSeatIndices.add(idx);
                    }
                  }
                }
              }
            });
          }
        },
      );

      if (_agoraService.engine != null) {
        await _agoraService.joinRoom(
          channelId: _activeRoomDocId,
          uid: _myUid,
          isSpeaker: _mySeatIndex != null,
          roomTitle: widget.roomTitle,
          seatCount: _activeSeatCount,
        );
      }
    } catch (e) {
      debugPrint("Voice Engine Error: $e");
    }
  }

  Future<void> _updateBroadcasterRole(bool isSpeaker) async {
    if (_agoraService.engine == null) return;
    await _agoraService.switchRole(isSpeaker: isSpeaker);
  }

  void _handleSeatTap(int index) async {
    if (_roomSettings.isAllMicClosed) {
      if (index != 0 && _mySeatIndex != 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("All mics are closed by the host")),
        );
        return;
      }
    }

    final user = _seats[index];
    if (user != null) {
      if (_mySeatIndex != index) {
        _openSeatUserAction(index, user);
        return;
      }
    }

    final int nowMs = DateTime.now().millisecondsSinceEpoch;

    if (_seats[index] == null) {
      if (_mySeatIndex != null) {
        _seats[_mySeatIndex!] = null;
        _seatUids[_mySeatIndex!] = null;
        _seatAgoraUids[_mySeatIndex!] = 0;
        _seatHeartbeats[_mySeatIndex!] = 0;
        _seatGiftsCount[_mySeatIndex!] = 0;
      }
      _seats[index] = _myDisplayName;
      _seatUids[index] = _currentUser?.uid;
      _seatAgoraUids[index] = _myUid;
      _seatHeartbeats[index] = nowMs;
      _seatGiftsCount[index] = 0;
      _mySeatIndex = index;
      _isMicMuted = false;
      setState(() {});

      await _updateBroadcasterRole(true);
      _startMicMinutesTracking();
    } else if (_mySeatIndex == index) {
      _seats[index] = null;
      _seatUids[index] = null;
      _seatAgoraUids[index] = 0;
      _seatHeartbeats[index] = 0;
      _seatGiftsCount[index] = 0;
      _mySeatIndex = null;
      _isMicMuted = true;
      setState(() {});

      await _updateBroadcasterRole(false);
      _stopMicMinutesTracking();
    }

    await FirebaseFirestore.instance
        .collection('rooms')
        .doc(_activeRoomDocId)
        .set(<String, dynamic>{
      'seats': _seats,
      'seatUids': _seatUids,
      'seatAgoraUids': _seatAgoraUids,
      'seatHeartbeats': _seatHeartbeats,
      'seatGifts': _seatGiftsCount,
    }, SetOptions(merge: true));
  }

  Future<void> _toggleMic() async {
    setState(() {
      _isMicMuted = !_isMicMuted;
    });
    if (_mySeatIndex != null) {
      await _agoraService.setMicrophoneMute(_isMicMuted);
      if (_isMicMuted) {
        _stopMicMinutesTracking();
      } else {
        _startMicMinutesTracking();
      }
    }
  }

  Future<void> _toggleRoomVoice() async {
    setState(() {
      _roomSettings.isRoomAudioMuted = !_roomSettings.isRoomAudioMuted;
    });
    final eng = _agoraService.engine;
    if (eng != null) {
      await eng.muteAllRemoteAudioStreams(_roomSettings.isRoomAudioMuted);
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_roomSettings.isRoomAudioMuted
              ? "Room Voice Muted"
              : "Room Voice Active"),
        ),
      );
    }
  }

  Future<void> _toggleAllMic() async {
    final bool nextClosed = !_roomSettings.isAllMicClosed;
    setState(() {
      _roomSettings.isAllMicClosed = nextClosed;
      if (nextClosed && _mySeatIndex != 0) {
        _isMicMuted = true;
        _agoraService.setMicrophoneMute(true);
        _stopMicMinutesTracking();
      }
    });

    await FirebaseFirestore.instance
        .collection('rooms')
        .doc(_activeRoomDocId)
        .set(<String, dynamic>{
      'isAllMicClosed': nextClosed,
      'allMicsClosed': nextClosed,
    }, SetOptions(merge: true));

    await FirebaseFirestore.instance
        .collection('rooms')
        .doc(_activeRoomDocId)
        .collection('chats')
        .add(<String, dynamic>{
      'sender': 'System',
      'isSystem': true,
      'level': _myLevel,
      'text': nextClosed
          ? "Host closed all microphones."
          : "Host opened all microphones.",
      'timestamp': FieldValue.serverTimestamp(),
    });
  }

  void _openEditAnnouncementDialog() {
    final annCtrl = TextEditingController(text: _roomAnnouncement);
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: panelDark,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: accentGold, width: 1.5),
        ),
        title: const Text(
          "Announcement",
          style: TextStyle(color: goldLight, fontWeight: FontWeight.bold),
        ),
        content: TextField(
          controller: annCtrl,
          maxLines: 3,
          style: const TextStyle(color: Colors.white, fontSize: 13),
          decoration: InputDecoration(
            hintText: "Write room announcement...",
            hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
            filled: true,
            fillColor: bgDarkMid,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: borderColor),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child:
                const Text("Cancel", style: TextStyle(color: Colors.white60)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: goldDeep),
            onPressed: () async {
              final text = annCtrl.text.trim();
              if (text.isNotEmpty) {
                setState(() => _roomAnnouncement = text);
                await FirebaseFirestore.instance
                    .collection('rooms')
                    .doc(_activeRoomDocId)
                    .set(<String, dynamic>{
                  'announcement': text,
                }, SetOptions(merge: true));
              }
              if (mounted) Navigator.pop(context);
            },
            child: const Text("Save",
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _openPasswordDialog() {
    final passCtrl =
        TextEditingController(text: _roomSettings.password ?? "");
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: panelDark,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: accentGold, width: 1.5),
        ),
        title: const Text("Set Password",
            style: TextStyle(color: goldLight, fontWeight: FontWeight.bold)),
        content: TextField(
          controller: passCtrl,
          keyboardType: TextInputType.number,
          maxLength: 4,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: "Enter 4-digit password (Leave blank to remove)",
            hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
            filled: true,
            fillColor: bgDarkMid,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: borderColor),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child:
                const Text("Cancel", style: TextStyle(color: Colors.white60)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: goldDeep),
            onPressed: () async {
              final txt = passCtrl.text.trim();
              setState(() {
                _roomSettings.password = txt.isEmpty ? null : txt;
              });
              await FirebaseFirestore.instance
                  .collection('rooms')
                  .doc(_activeRoomDocId)
                  .set(<String, dynamic>{
                'roomPassword': txt.isEmpty ? null : txt,
              }, SetOptions(merge: true));
              if (mounted) {
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(txt.isEmpty
                        ? "Room password removed"
                        : "Room password saved"),
                  ),
                );
              }
            },
            child: const Text("Save",
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _openAdminSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        height: 360,
        padding: const EdgeInsets.all(18),
        decoration: const BoxDecoration(
          color: panelDark,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(top: BorderSide(color: accentGold, width: 1.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              "Room Admin",
              style: TextStyle(
                color: goldLight,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView.builder(
                itemCount: _seats.length,
                itemBuilder: (context, idx) {
                  final u = _seats[idx];
                  if (u == null) return const SizedBox.shrink();
                  final isAdmin = _roomSettings.admins.contains(u);
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: borderColor),
                    ),
                    child: ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: bgDarkMid,
                        child: Icon(Icons.person, color: accentGold),
                      ),
                      title: Text(
                        u,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      trailing: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isAdmin
                              ? Colors.redAccent
                              : const Color(0xFF107C41),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          elevation: 0,
                        ),
                        onPressed: () {
                          setState(() {
                            if (isAdmin) {
                              _roomSettings.admins.remove(u);
                            } else {
                              _roomSettings.admins.add(u);
                            }
                          });
                          Navigator.pop(context);
                        },
                        child: Text(
                          isAdmin ? "Remove Admin" : "Make Admin",
                          style: const TextStyle(
                              color: Colors.white, fontSize: 11),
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
    );
  }

  void _openRedPacketDialog() {
    int selectedAmount = 500;
    int selectedCount = 5;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (ctx, setDialogState) => Container(
          padding: const EdgeInsets.all(20),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF991B1B), Color(0xFF450A0A)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: accentGold, width: 2)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white30,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Center(
                child: Text(
                  "🧧 Send Red Packet",
                  style: TextStyle(
                    color: goldLight,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text("Total Coins",
                  style: TextStyle(color: Colors.white70, fontSize: 12.5)),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [100, 500, 1000, 5000].map((amt) {
                  final sel = selectedAmount == amt;
                  return ChoiceChip(
                    label: Text("$amt"),
                    selected: sel,
                    selectedColor: accentGold,
                    backgroundColor: Colors.black38,
                    labelStyle: TextStyle(
                      color: sel ? Colors.black : Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                    onSelected: (_) =>
                        setDialogState(() => selectedAmount = amt),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              const Text("Quantity",
                  style: TextStyle(color: Colors.white70, fontSize: 12.5)),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [5, 10, 15, 20].map((qty) {
                  final sel = selectedCount == qty;
                  return ChoiceChip(
                    label: Text("x$qty"),
                    selected: sel,
                    selectedColor: accentGold,
                    backgroundColor: Colors.black38,
                    labelStyle: TextStyle(
                      color: sel ? Colors.black : Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                    onSelected: (_) =>
                        setDialogState(() => selectedCount = qty),
                  );
                }).toList(),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accentGold,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: () async {
                    if (_currentCoins < selectedAmount) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content:
                                Text("Insufficient coins to send Red Packet!")),
                      );
                      return;
                    }
                    final String packetId =
                        "${DateTime.now().millisecondsSinceEpoch}";
                    setState(() {
                      _currentCoins -= selectedAmount;
                    });

                    await FirebaseFirestore.instance
                        .collection('rooms')
                        .doc(_activeRoomDocId)
                        .set(<String, dynamic>{
                      'activeRedPacket': {
                        'id': packetId,
                        'senderName': _myDisplayName,
                        'totalCoins': selectedAmount,
                        'remainingCoins': selectedAmount,
                        'remainingCount': selectedCount,
                      },
                    }, SetOptions(merge: true));

                    await FirebaseFirestore.instance
                        .collection('rooms')
                        .doc(_activeRoomDocId)
                        .collection('chats')
                        .add(<String, dynamic>{
                      'sender': 'System',
                      'isSystem': true,
                      'level': _myLevel,
                      'text':
                          "🧧 $_myDisplayName sent a $selectedAmount Coins Red Packet!",
                      'timestamp': FieldValue.serverTimestamp(),
                    });

                    if (_currentUser != null) {
                      await FirebaseFirestore.instance
                          .collection('users')
                          .doc(_currentUser!.uid)
                          .update(<String, dynamic>{
                        'coins': FieldValue.increment(-selectedAmount),
                      });
                    }
                    widget.onCoinUpdate(_currentCoins);
                    if (mounted) Navigator.pop(context);
                  },
                  child: const Text(
                    "Send Red Packet",
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _claimActiveRedPacket() async {
    final rp = _activeRedPacket;
    if (rp == null) return;
    final String packetId = (rp['id'] ?? '').toString();
    if (_claimedPacketIds.contains(packetId)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("You already grabbed this Red Packet!")),
      );
      return;
    }

    final roomRef =
        FirebaseFirestore.instance.collection('rooms').doc(_activeRoomDocId);
    int grabbedCoins = 0;

    try {
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(roomRef);
        if (!snap.exists) return;
        final data = snap.data() ?? <String, dynamic>{};
        if (data['activeRedPacket'] is! Map) return;
        final Map<String, dynamic> curRp =
            Map<String, dynamic>.from(data['activeRedPacket'] as Map);
        final int remCount = (curRp['remainingCount'] as num?)?.toInt() ?? 0;
        final int remCoins = (curRp['remainingCoins'] as num?)?.toInt() ?? 0;
        if (remCount <= 0 || remCoins <= 0) return;

        grabbedCoins = (remCoins / remCount).ceil().clamp(1, remCoins);
        final int nextCount = remCount - 1;
        final int nextCoins = remCoins - grabbedCoins;

        if (nextCount <= 0 || nextCoins <= 0) {
          tx.update(roomRef, {'activeRedPacket': null});
        } else {
          curRp['remainingCount'] = nextCount;
          curRp['remainingCoins'] = nextCoins;
          tx.update(roomRef, {'activeRedPacket': curRp});
        }
      });

      if (grabbedCoins > 0) {
        _claimedPacketIds.add(packetId);
        setState(() {
          _currentCoins += grabbedCoins;
        });
        widget.onCoinUpdate(_currentCoins);
        if (_currentUser != null) {
          await FirebaseFirestore.instance
              .collection('users')
              .doc(_currentUser!.uid)
              .set(<String, dynamic>{
            'coins': FieldValue.increment(grabbedCoins),
          }, SetOptions(merge: true));
        }
        await FirebaseFirestore.instance
            .collection('rooms')
            .doc(_activeRoomDocId)
            .collection('chats')
            .add(<String, dynamic>{
          'sender': 'System',
          'isSystem': true,
          'level': _myLevel,
          'text': "🧧 $_myDisplayName grabbed +$grabbedCoins Coins!",
          'timestamp': FieldValue.serverTimestamp(),
        });
      }
    } catch (_) {}
  }

  void _openVideoBasicToolsSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 22),
        decoration: const BoxDecoration(
          color: Color(0xFF141414),
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          border: Border(top: BorderSide(color: Colors.white12, width: 1.0)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                "Basic Tools",
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 4,
                mainAxisSpacing: 16,
                crossAxisSpacing: 8,
                childAspectRatio: 0.95,
                children: [
                  _videoToolItem(
                    icon: _roomSettings.isRoomAudioMuted
                        ? Icons.volume_off_outlined
                        : Icons.volume_up_outlined,
                    label: _roomSettings.isRoomAudioMuted
                        ? "Voice Off"
                        : "Voice On",
                    iconColor: Colors.white,
                    onTap: () {
                      Navigator.pop(ctx);
                      _toggleRoomVoice();
                    },
                  ),
                  _videoToolItem(
                    icon: Icons.share_outlined,
                    label: "Share",
                    iconColor: Colors.white,
                    onTap: () {
                      Navigator.pop(ctx);
                      Clipboard.setData(ClipboardData(
                          text:
                              "Join my room: ${_roomSettings.roomName} (ID: $_myUid)"));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content: Text("Room link copied to share!")),
                      );
                    },
                  ),
                  _videoToolItem(
                    icon: Icons.music_note_outlined,
                    label: "music",
                    iconColor: _roomSettings.activeMusicTrack != null
                        ? tealActiveTab
                        : Colors.white,
                    onTap: () {
                      Navigator.pop(ctx);
                      setState(() {
                        _roomSettings.activeMusicTrack =
                            _roomSettings.activeMusicTrack == null
                                ? "Party Beat"
                                : null;
                      });
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(_roomSettings.activeMusicTrack != null
                              ? "Playing Music..."
                              : "Music Stopped"),
                        ),
                      );
                    },
                  ),
                  _videoToolItem(
                    icon: Icons.settings_outlined,
                    label: "Room Settings",
                    iconColor: Colors.white,
                    onTap: () {
                      Navigator.pop(ctx);
                      _openEditAnnouncementDialog();
                    },
                  ),
                  _videoToolItem(
                    icon: Icons.person_outline_rounded,
                    label: "Room Admin",
                    iconColor: Colors.white,
                    onTap: () {
                      Navigator.pop(ctx);
                      _openAdminSheet();
                    },
                  ),
                  _videoToolItem(
                    icon: Icons.lock_outline_rounded,
                    label: "Set Password",
                    iconColor: Colors.white,
                    onTap: () {
                      Navigator.pop(ctx);
                      _openPasswordDialog();
                    },
                  ),
                  _videoToolItem(
                    icon: Icons.mic_none_rounded,
                    label: "Open all mic",
                    iconColor: !_roomSettings.isAllMicClosed
                        ? tealActiveTab
                        : Colors.white,
                    onTap: () async {
                      Navigator.pop(ctx);
                      if (_roomSettings.isAllMicClosed) {
                        await _toggleAllMic();
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text("All mics are open")),
                        );
                      }
                    },
                  ),
                  _videoToolItem(
                    icon: Icons.mic_off_outlined,
                    label: "Close all mic",
                    iconColor: _roomSettings.isAllMicClosed
                        ? Colors.redAccent
                        : Colors.white,
                    onTap: () async {
                      Navigator.pop(ctx);
                      if (!_roomSettings.isAllMicClosed) {
                        await _toggleAllMic();
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text("All mics are closed")),
                        );
                      }
                    },
                  ),
                  _videoToolItem(
                    icon: Icons.redeem_rounded,
                    label: "Red Packet",
                    iconColor: const Color(0xFFEF4444),
                    onTap: () {
                      Navigator.pop(ctx);
                      _openRedPacketDialog();
                    },
                  ),
                  _videoToolItem(
                    icon: Icons.backpack_rounded,
                    label: "Backpack",
                    iconColor: const Color(0xFFF59E0B),
                    onTap: () {
                      Navigator.pop(ctx);
                      _openGiftSheet();
                    },
                  ),
                  _videoToolItem(
                    icon: Icons.auto_awesome_rounded,
                    label: "Effect Setting",
                    iconColor: _showGiftEffects
                        ? const Color(0xFFA855F7)
                        : Colors.white54,
                    onTap: () {
                      Navigator.pop(ctx);
                      setState(() => _showGiftEffects = !_showGiftEffects);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(_showGiftEffects
                              ? "Gift Effects: ON"
                              : "Gift Effects: OFF"),
                        ),
                      );
                    },
                  ),
                  _videoToolItem(
                    icon: Icons.bolt_rounded,
                    label: "PK",
                    iconColor: _roomSettings.isPkActive
                        ? Colors.redAccent
                        : const Color(0xFF38BDF8),
                    onTap: () async {
                      Navigator.pop(ctx);
                      final bool nextPk = !_roomSettings.isPkActive;
                      setState(() => _roomSettings.isPkActive = nextPk);
                      await FirebaseFirestore.instance
                          .collection('rooms')
                          .doc(_activeRoomDocId)
                          .set(<String, dynamic>{
                        'isPkActive': nextPk,
                      }, SetOptions(merge: true));
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(nextPk
                                ? "⚔️ PK Mode Activated!"
                                : "PK Mode Ended"),
                          ),
                        );
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _videoToolItem({
    required IconData icon,
    required String label,
    required Color iconColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.08),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: iconColor, size: 24),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  void _openSeatUserAction(int index, String user) {
    final String? targetUid =
        (index < _seatUids.length) ? _seatUids[index] : null;
    final int seatGiftCoins =
        (index < _seatGiftsCount.length) ? _seatGiftsCount[index] : 0;
    final bool isMuted = _mutedSeats.contains(index);
    bool isFollowing = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return FutureBuilder<DocumentSnapshot?>(
              future: (targetUid != null && targetUid.isNotEmpty)
                  ? FirebaseFirestore.instance
                      .collection('users')
                      .doc(targetUid)
                      .get()
                  : Future.value(null),
              builder: (context, snap) {
                Map<String, dynamic> uData = {};
                if (snap.hasData &&
                    snap.data != null &&
                    snap.data!.exists &&
                    snap.data!.data() is Map<String, dynamic>) {
                  uData = snap.data!.data() as Map<String, dynamic>;
                }

                final String displayName =
                    (uData['name'] ?? uData['nickname'] ?? user).toString();
                final String numId =
                    (uData['numericId'] ?? '1753925').toString();
                final String country =
                    (uData['country'] ?? 'Ethiopia').toString();
                final int wealthExpVal =
                    (uData['wealthExp'] as num?)?.toInt() ?? 0;
                final int wealthLvl = (LevelThresholdHelper.calculateWealth(
                        wealthExpVal)['level'] as int)
                    .clamp(1, 99);

                int charmExpVal = (uData['charmExp'] as num?)?.toInt() ?? 0;
                final int recGiftVal =
                    (uData['receivedGiftPoints'] as num?)?.toInt() ?? 0;
                if (recGiftVal > charmExpVal) charmExpVal = recGiftVal;
                final int charmLvl = (LevelThresholdHelper.calculateCharm(
                        charmExpVal)['level'] as int)
                    .clamp(1, 99);

                final int vipLvl = (uData['vipLevel'] as num?)?.toInt() ?? 0;
                final int frameLvl =
                    (uData['activeVipFrameLevel'] as num?)?.toInt() ?? vipLvl;
                final bool isAgency = uData['isAgent'] == true ||
                    (uData['role'] ?? '').toString().toLowerCase() == 'agent' ||
                    (uData['agencyId'] ?? '').toString().trim().isNotEmpty;
                final String agencyGrade = _resolveRoomUserAgencyGrade(uData);
                final Color agencyBadgeColor =
                    _resolveRoomUserAgencyColor(agencyGrade);
                final String avatarStr =
                    (uData['avatarUrl'] ?? uData['photoURL'] ?? '').toString();

                ImageProvider? avatarProv;
                if (avatarStr.startsWith('http')) {
                  avatarProv = NetworkImage(avatarStr);
                }

                return Container(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                  decoration: const BoxDecoration(
                    color: panelDark,
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(26)),
                    border:
                        Border(top: BorderSide(color: accentGold, width: 1.6)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(height: 14),
                      frameLvl > 0
                          ? VipAvatarFrame(
                              vipLevel: frameLvl,
                              size: 74,
                              showBadge: true,
                              child: CircleAvatar(
                                backgroundColor: bgDarkMid,
                                backgroundImage: avatarProv,
                                child: avatarProv == null
                                    ? const Icon(Icons.person,
                                        color: accentGold, size: 36)
                                    : null,
                              ),
                            )
                          : CircleAvatar(
                              radius: 36,
                              backgroundColor: bgDarkMid,
                              backgroundImage: avatarProv,
                              child: avatarProv == null
                                  ? const Icon(Icons.person,
                                      color: accentGold, size: 36)
                                  : null,
                            ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            displayName,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEC4899),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              "Lv.$charmLvl",
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        "ID: $numId  |  $country  |  Gifts: $seatGiftCoins",
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white70,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (vipLvl > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFD97706),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                "VIP$vipLvl",
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFF14B8A6),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              "Wealth Lv.$wealthLvl",
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (isAgency)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: agencyBadgeColor,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                "AGENT · $agencyGrade",
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: borderColor),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 11),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14)),
                              ),
                              onPressed: () async {
                                setSheetState(() {
                                  isFollowing = !isFollowing;
                                });
                                if (_currentUser != null &&
                                    targetUid != null &&
                                    targetUid.isNotEmpty) {
                                  await FirebaseFirestore.instance
                                      .collection('users')
                                      .doc(targetUid)
                                      .set({
                                    'followedCount': FieldValue.increment(
                                        isFollowing ? 1 : -1),
                                  }, SetOptions(merge: true));
                                  await FirebaseFirestore.instance
                                      .collection('users')
                                      .doc(_currentUser!.uid)
                                      .set({
                                    'followingCount': FieldValue.increment(
                                        isFollowing ? 1 : -1),
                                  }, SetOptions(merge: true));
                                }
                              },
                              icon: Icon(isFollowing ? Icons.check : Icons.add,
                                  size: 18),
                              label: Text(isFollowing ? "Following" : "Follow",
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: accentGold,
                                foregroundColor: Colors.black,
                                elevation: 0,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 11),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14)),
                              ),
                              onPressed: () {
                                Navigator.pop(sheetCtx);
                                _openGiftSheet();
                              },
                              icon: const Icon(Icons.card_giftcard, size: 18),
                              label: const Text("Send Gift",
                                  style:
                                      TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF14B8A6),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 11),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14)),
                              ),
                              onPressed: () async {
                                Navigator.pop(sheetCtx);
                                await FirebaseFirestore.instance
                                    .collection('rooms')
                                    .doc(_activeRoomDocId)
                                    .collection('chats')
                                    .add(<String, dynamic>{
                                  'sender': _myDisplayName,
                                  'level': _myLevel,
                                  'text': "@$displayName 👋",
                                  'timestamp': FieldValue.serverTimestamp(),
                                });
                              },
                              icon: const Icon(Icons.chat_bubble_outline,
                                  size: 17),
                              label: const Text("Chat",
                                  style:
                                      TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          ),
                        ],
                      ),
                      if (isMuted) ...[
                        const SizedBox(height: 8),
                        const Text("User mic is muted",
                            style: TextStyle(
                                fontSize: 11, color: Colors.redAccent)),
                      ],
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _playGiftVideo(GiftModel gift) async {
    if (!_showGiftEffects) return;
    try {
      _videoController?.dispose();
      _videoController = VideoPlayerController.asset(gift.videoPath);
      await _videoController!.initialize();

      if (mounted) {
        setState(() {
          _isPlayingVideo = true;
        });
        _videoController!.play();
      }

      _videoController!.addListener(() {
        final ctrl = _videoController;
        if (ctrl != null) {
          if (ctrl.value.isInitialized) {
            if (ctrl.value.position >= ctrl.value.duration) {
              if (mounted) {
                setState(() {
                  _isPlayingVideo = false;
                });
              }
            }
          }
        }
      });
    } catch (e) {
      debugPrint("Video Play Error: $e");
      if (mounted) {
        setState(() {
          _isPlayingVideo = false;
        });
      }
    }
  }

  void _triggerFloatingGiftCombo({
    required GiftModel gift,
    required String target,
    required int multiplier,
  }) {
    final now = DateTime.now();
    final targetKey = "${gift.id}_$target";

    bool isStreak = false;
    if (_lastGiftTargetKey == targetKey) {
      if (_lastGiftTimestamp != null) {
        if (now.difference(_lastGiftTimestamp!).inSeconds < 4) {
          isStreak = true;
        }
      }
    }

    if (isStreak) {
      _currentComboStreak += multiplier;
    } else {
      _currentComboStreak = multiplier;
    }

    _lastGiftTargetKey = targetKey;
    _lastGiftTimestamp = now;

    _comboDismissTimer?.cancel();

    setState(() {
      _activeComboData = GiftComboData(
        senderName: _myDisplayName,
        targetName: target,
        giftName: gift.name,
        giftIcon: gift.icon,
        comboCount: _currentComboStreak,
      );
    });

    _comboScaleController.reset();
    _comboScaleController.forward();

    _comboDismissTimer = Timer(const Duration(milliseconds: 2800), () {
      if (mounted) {
        setState(() {
          _activeComboData = null;
        });
      }
    });
  }

  void _creditRecipientGiftPoints({
    required String recipientUid,
    required String senderUid,
    required int pointsPerRecipient,
    required int totalCoinsGift,
  }) {
    final String cycleKey = _getDailyResetCycleKey();
    final userRef =
        FirebaseFirestore.instance.collection('users').doc(recipientUid);

    FirebaseFirestore.instance.runTransaction((tx) async {
      final snap = await tx.get(userRef);
      final data = snap.data() ?? <String, dynamic>{};
      final String storedDate =
          (data['lastMicDate'] ?? data['micDateKey'] ?? '').toString();

      final int prevCharm = (data['charmExp'] as num?)?.toInt() ?? 0;
      final int prevRec = (data['receivedGiftPoints'] as num?)?.toInt() ?? 0;
      final int baseCharm = prevRec > prevCharm ? prevRec : prevCharm;
      final int nextCharmExp = baseCharm + pointsPerRecipient;
      final int nextCharmLvl = (LevelThresholdHelper.calculateCharm(
              nextCharmExp)['level'] as int)
          .clamp(1, 99);

      if (storedDate != cycleKey) {
        tx.set(
            userRef,
            {
              'lastMicDate': cycleKey,
              'micDateKey': cycleKey,
              'points': FieldValue.increment(pointsPerRecipient),
              'receivedGiftPoints': FieldValue.increment(pointsPerRecipient),
              'giftIncomeLast7Days': FieldValue.increment(pointsPerRecipient),
              'todayPoints': pointsPerRecipient,
              'todayGiftCoins': totalCoinsGift,
              'charmExp': FieldValue.increment(pointsPerRecipient),
              'charmLevel': nextCharmLvl,
              'todayTaskPoints': pointsPerRecipient,
              'weekTaskPoints': FieldValue.increment(pointsPerRecipient),
            },
            SetOptions(merge: true));
      } else {
        tx.set(
            userRef,
            {
              'points': FieldValue.increment(pointsPerRecipient),
              'receivedGiftPoints': FieldValue.increment(pointsPerRecipient),
              'giftIncomeLast7Days': FieldValue.increment(pointsPerRecipient),
              'todayPoints': FieldValue.increment(pointsPerRecipient),
              'todayGiftCoins': FieldValue.increment(totalCoinsGift),
              'charmExp': FieldValue.increment(pointsPerRecipient),
              'charmLevel': nextCharmLvl,
              'todayTaskPoints': FieldValue.increment(pointsPerRecipient),
              'weekTaskPoints': FieldValue.increment(pointsPerRecipient),
            },
            SetOptions(merge: true));
      }
    });

    FirebaseFirestore.instance
        .collection('hosts')
        .doc(recipientUid)
        .set(<String, dynamic>{
      'giftPoints': FieldValue.increment(pointsPerRecipient),
      'giftIncomeLast7Days': FieldValue.increment(pointsPerRecipient),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    FirebaseFirestore.instance
        .collection('point_transactions')
        .add(<String, dynamic>{
      'userUid': recipientUid,
      'senderUid': senderUid,
      'type': 'GIFT_RECEIVED',
      'points': pointsPerRecipient,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  void _sendGift({
    required GiftModel gift,
    required String target,
    int? targetSeatIndex,
    required int multiplier,
  }) async {
    final int totalCost = gift.cost * multiplier;

    if (_currentCoins < totalCost) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Insufficient coins! Please recharge.")),
      );
      return;
    }

    double rate = 0.70;
    if (gift.isLucky) {
      rate = 0.04;
    }
    final int pointsPerRecipient = (totalCost * rate).round();

    String senderUid = "";
    if (_currentUser != null) {
      senderUid = _currentUser!.uid;
    }

    setState(() {
      _currentCoins -= totalCost;

      if (targetSeatIndex != null) {
        if (targetSeatIndex < _seatGiftsCount.length) {
          _seatGiftsCount[targetSeatIndex] += totalCost;
          final recipientUid = _seatUids[targetSeatIndex];
          if (recipientUid != null && recipientUid.isNotEmpty) {
            _creditRecipientGiftPoints(
              recipientUid: recipientUid,
              senderUid: senderUid,
              pointsPerRecipient: pointsPerRecipient,
              totalCoinsGift: totalCost,
            );
          }
        }
      } else if (target == "All Seats") {
        for (int i = 0; i < _seatGiftsCount.length; i++) {
          if (_seats[i] != null) {
            _seatGiftsCount[i] += totalCost;
            final recipientUid = _seatUids[i];
            if (recipientUid != null && recipientUid.isNotEmpty) {
              _creditRecipientGiftPoints(
                recipientUid: recipientUid,
                senderUid: senderUid,
                pointsPerRecipient: pointsPerRecipient,
                totalCoinsGift: totalCost,
              );
            }
          }
        }
      }
    });

    await FirebaseFirestore.instance
        .collection('rooms')
        .doc(_activeRoomDocId)
        .collection('chats')
        .add(<String, dynamic>{
      'sender': _myDisplayName,
      'level': _myLevel,
      'text': "sent ${gift.name} ${gift.icon} x$multiplier to $target",
      'timestamp': FieldValue.serverTimestamp(),
    });

    await FirebaseFirestore.instance
        .collection('rooms')
        .doc(_activeRoomDocId)
        .set(<String, dynamic>{
      'seatGifts': _seatGiftsCount,
    }, SetOptions(merge: true));

    if (_currentUser != null) {
      final String cycleKey = _getDailyResetCycleKey();
      final senderRef = FirebaseFirestore.instance
          .collection('users')
          .doc(_currentUser!.uid);

      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(senderRef);
        final data = snap.data() ?? <String, dynamic>{};
        final String storedDate =
            (data['lastMicDate'] ?? data['micDateKey'] ?? '').toString();

        final int prevWealth = (data['wealthExp'] as num?)?.toInt() ?? 0;
        final int nextWealthExp = prevWealth + totalCost;
        final int nextWealthLvl = (LevelThresholdHelper.calculateWealth(
                nextWealthExp)['level'] as int)
            .clamp(1, 99);

        if (storedDate != cycleKey) {
          tx.set(
              senderRef,
              {
                'lastMicDate': cycleKey,
                'micDateKey': cycleKey,
                'coins': FieldValue.increment(-totalCost),
                'wealthExp': FieldValue.increment(totalCost),
                'wealthLevel': nextWealthLvl,
                'todayGiftSentCoins': totalCost,
                'dailyGiftSent': totalCost,
                'todayGiftCoins': totalCost,
              },
              SetOptions(merge: true));
        } else {
          tx.set(
              senderRef,
              {
                'coins': FieldValue.increment(-totalCost),
                'wealthExp': FieldValue.increment(totalCost),
                'wealthLevel': nextWealthLvl,
                'todayGiftSentCoins': FieldValue.increment(totalCost),
                'dailyGiftSent': FieldValue.increment(totalCost),
                'todayGiftCoins': FieldValue.increment(totalCost),
              },
              SetOptions(merge: true));
        }
      });
    }

    widget.onCoinUpdate(_currentCoins);
    if (mounted) {
      Navigator.pop(context);
    }

    _triggerFloatingGiftCombo(
        gift: gift, target: target, multiplier: multiplier);
    _playGiftVideo(gift);
  }

  void _openGiftSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        GiftModel selectedGift = availableGifts[0];
        String selectedTarget = "All Seats";
        int? selectedSeatIndex;
        int selectedMultiplier = 1;

        return StatefulBuilder(
          builder: (context, setSheetState) {
            String currentUid = "";
            if (_currentUser != null) {
              currentUid = _currentUser!.uid;
            }

            return Container(
              height: 530,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: const BoxDecoration(
                color: panelDark,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(top: BorderSide(color: accentGold, width: 1.5)),
              ),
              child: Column(
                children: [
                  Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _targetChip(
                          title: "All Seats",
                          isSelected: selectedTarget == "All Seats",
                          onTap: () {
                            setSheetState(() {
                              selectedTarget = "All Seats";
                              selectedSeatIndex = null;
                            });
                            setState(() {
                              _isAllSeatsTargeted = true;
                            });
                          },
                        ),
                        ...List.generate(_activeSeatCount, (i) {
                          String seatLabel = "Seat ${i + 1}";
                          if (i == 0) {
                            seatLabel = "Host (1)";
                          }
                          return _targetChip(
                            title: seatLabel,
                            isSelected: selectedTarget == seatLabel,
                            onTap: () {
                              setSheetState(() {
                                selectedTarget = seatLabel;
                                selectedSeatIndex = i;
                              });
                              setState(() {
                                _isAllSeatsTargeted = false;
                              });
                            },
                          );
                        }),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: GridView.builder(
                      itemCount: availableGifts.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 4,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 0.8,
                      ),
                      itemBuilder: (context, index) {
                        final gift = availableGifts[index];
                        final isSelected = selectedGift.id == gift.id;

                        return GestureDetector(
                          onTap: () {
                            setSheetState(() {
                              selectedGift = gift;
                            });
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFF3A2E20)
                                  : cardBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isSelected ? accentGold : borderColor,
                                width: isSelected ? 2.0 : 1.0,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(gift.icon,
                                    style: const TextStyle(fontSize: 30)),
                                const SizedBox(height: 4),
                                Text(
                                  gift.name,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(Icons.monetization_on,
                                        size: 12, color: accentGold),
                                    const SizedBox(width: 2),
                                    Text(
                                      "${gift.cost}",
                                      style: const TextStyle(
                                        color: accentGold,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: giftMultipliers.map((mult) {
                        final isChosen = selectedMultiplier == mult;
                        return GestureDetector(
                          onTap: () {
                            setSheetState(() {
                              selectedMultiplier = mult;
                            });
                          },
                          child: Container(
                            margin: const EdgeInsets.only(right: 8),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: isChosen ? accentGold : cardBg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isChosen ? accentGold : borderColor,
                              ),
                            ),
                            child: Text(
                              "x$mult",
                              style: TextStyle(
                                color: isChosen ? Colors.black : Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.monetization_on,
                              color: accentGold, size: 20),
                          const SizedBox(width: 4),
                          Text(
                            "$_currentCoins",
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => WalletScreen(
                                    userUid: currentUid,
                                    userNumericId: _myUid,
                                    currentCoins: _currentCoins,
                                    onCoinsRecharged: (newCoins) {
                                      setState(() {
                                        _currentCoins = newCoins;
                                      });
                                      setSheetState(() {});
                                      widget.onCoinUpdate(newCoins);
                                    },
                                  ),
                                ),
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: accentGold),
                              ),
                              child: const Row(
                                children: [
                                  Text(
                                    "Recharge",
                                    style: TextStyle(
                                      color: goldLight,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Icon(Icons.chevron_right,
                                      size: 14, color: goldLight),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accentGold,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 24, vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
                          elevation: 0,
                        ),
                        onPressed: () => _sendGift(
                          gift: selectedGift,
                          target: selectedTarget,
                          targetSeatIndex: selectedSeatIndex,
                          multiplier: selectedMultiplier,
                        ),
                        child: Text(
                          "Send (${selectedGift.cost * selectedMultiplier})",
                          style: const TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      setState(() {
        _isAllSeatsTargeted = false;
      });
    });
  }

  Widget _targetChip({
    required String title,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? accentGold : cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: isSelected ? accentGold : borderColor),
        ),
        child: Text(
          title,
          style: TextStyle(
            color: isSelected ? Colors.black : Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  void _launchGameById(String id) {
    if (id == 'fishing_star') {
      _openFishShooterGame();
    } else if (id == 'royal_battle') {
      _openRoyalBattleGame();
    } else if (id == 'teen_patti') {
      _recordMiniGamePlay('TEEN_PATTI');
      showDialog(
        context: context,
        builder: (_) => TeenPattiDialog(
          initialCoins: _currentCoins,
          onCoinUpdate: (next) {
            setState(() => _currentCoins = next);
            widget.onCoinUpdate(next);
          },
        ),
      );
    } else if (id == 'lucky_wheel') {
      _recordMiniGamePlay('DRAGON');
      showDialog(
        context: context,
        builder: (_) => LuckyWheelDialog(
          initialCoins: _currentCoins,
          onCoinUpdate: (next) {
            setState(() => _currentCoins = next);
            widget.onCoinUpdate(next);
          },
        ),
      );
    } else {
      _openFishShooterGame();
    }
  }

  void _openGameCenterSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        height: 440,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 18),
        decoration: const BoxDecoration(
          color: panelDark,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(top: BorderSide(color: accentGold, width: 1.6)),
        ),
        child: Column(
          children: [
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  "🎮 Game Center (16 Games)",
                  style: TextStyle(
                    color: goldLight,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: accentGold.withOpacity(0.5)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.monetization_on,
                          color: accentGold, size: 14),
                      const SizedBox(width: 4),
                      Text(
                        "$_currentCoins",
                        style: const TextStyle(
                          color: goldLight,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: GridView.builder(
                itemCount: _gameCenterGames.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 0.85,
                ),
                itemBuilder: (_, idx) {
                  final g = _gameCenterGames[idx];
                  return GestureDetector(
                    onTap: () {
                      Navigator.pop(ctx);
                      _launchGameById(g.id);
                    },
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: g.gradient,
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: accentGold.withOpacity(0.75), width: 1.2),
                      ),
                      child: Stack(
                        children: [
                          Positioned(
                            top: 4,
                            right: 4,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 1),
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                g.badge,
                                style: const TextStyle(
                                  color: goldLight,
                                  fontSize: 8,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                          Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(g.emoji,
                                    style: const TextStyle(fontSize: 24)),
                                const SizedBox(height: 4),
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 4),
                                  child: Text(
                                    g.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openRoyalBattleGame() {
    _recordMiniGamePlay('TEEN_PATTI');
    RoyalBattleSheet.show(
      context,
      roomId: _activeRoomDocId,
      userName: _myDisplayName,
      userUid: _currentUser?.uid ?? '',
      userNumericId: _myUid,
    );
  }

  void _openFishShooterGame() {
    _recordMiniGamePlay('DRAGON');
    FishShooterBottomSheet.show(context);
  }

  Future<void> _vacateMySeatInFirestore() async {
    final String? uid = _currentUser?.uid;
    final int? localIdx = _mySeatIndex;
    bool changed = false;

    if (localIdx != null && localIdx >= 0 && localIdx < _seats.length) {
      _seats[localIdx] = null;
      _seatUids[localIdx] = null;
      _seatAgoraUids[localIdx] = 0;
      _seatHeartbeats[localIdx] = 0;
      _seatGiftsCount[localIdx] = 0;
      changed = true;
    }
    if (uid != null && uid.isNotEmpty) {
      for (int i = 0; i < _seatUids.length; i++) {
        if (_seatUids[i] == uid) {
          _seats[i] = null;
          _seatUids[i] = null;
          _seatAgoraUids[i] = 0;
          _seatHeartbeats[i] = 0;
          _seatGiftsCount[i] = 0;
          changed = true;
        }
      }
    }
    _mySeatIndex = null;
    _isMicMuted = true;

    if (changed) {
      try {
        await FirebaseFirestore.instance
            .collection('rooms')
            .doc(_activeRoomDocId)
            .set(<String, dynamic>{
          'seats': _seats,
          'seatUids': _seatUids,
          'seatAgoraUids': _seatAgoraUids,
          'seatHeartbeats': _seatHeartbeats,
          'seatGifts': _seatGiftsCount,
        }, SetOptions(merge: true));
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _seatHeartbeatTimer?.cancel();
    _marqueeScrollTimer?.cancel();
    _marqueeScrollController.dispose();
    _stopMicMinutesTracking();
    _vacateMySeatInFirestore();
    final mgr = RoomSessionManager.instance;
    mgr.hasActiveRoom = false;
    mgr.seatedIndex = null;
    mgr.isMuted = true;
    if (_currentUser != null) {
      FirebaseFirestore.instance
          .collection('users')
          .doc(_currentUser!.uid)
          .set(<String, dynamic>{
        'isOnMic': false,
        'isMuted': true,
        'activeSeatIndex': -1,
      }, SetOptions(merge: true));
    }
    _roomSubscription?.cancel();
    _chatSubscription?.cancel();
    _pulseController.dispose();
    _comboScaleController.dispose();
    _comboDismissTimer?.cancel();
    _videoController?.dispose();
    _msgController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final int onlineListeners =
        _seats.where((s) => s != null && s.isNotEmpty).length + 1;

    final int totalRoomCoins =
        _seatGiftsCount.fold<int>(0, (sum, val) => sum + val);

    final List<Map<String, dynamic>> filteredChats = _chatMessages.where((m) {
      if (_selectedChatFilter == "All") return true;
      return (m['type'] ?? 'Chat') == _selectedChatFilter;
    }).toList();

    IconData bottomMicIcon = Icons.mic;
    Color bottomMicColor = const Color(0xFF4ADE80);
    if (_isMicMuted) {
      bottomMicIcon = Icons.mic_off;
      bottomMicColor = Colors.redAccent;
    }

    bool showVideoOverlay = false;
    if (_isPlayingVideo &&
        _videoController != null &&
        _videoController!.value.isInitialized) {
      showVideoOverlay = true;
    }

    // 30-Seat Layout breakdown:
    // Row 1: Seat 1 (index 0)
    // Row 2: Seats 2..7 (indices 1..6 - 6 Golden Crown VIP Seats)
    // Rows 3..6: Seats 8..30 (indices 7..29 - 23 seats in 6 columns)
    final int extraSeatsCount = max(0, _activeSeatCount - 7);

    return Scaffold(
      backgroundColor: bgDarkBottom,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [bgDarkTop, bgDarkMid, bgDarkBottom],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: Stack(
          children: [
            SafeArea(
              child: Column(
                children: [
                  // 1. Top Header
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.fromLTRB(4, 3, 12, 3),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.38),
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: const LinearGradient(
                                    colors: [accentGold, goldDeep],
                                  ),
                                  border: Border.all(
                                      color: Colors.white, width: 1.2),
                                ),
                                child: const Center(
                                  child: Text("👑",
                                      style: TextStyle(fontSize: 17)),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      ConstrainedBox(
                                        constraints:
                                            const BoxConstraints(maxWidth: 110),
                                        child: Text(
                                          _roomSettings.roomName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      const Text("🇪🇹",
                                          style: TextStyle(fontSize: 11)),
                                      if (_roomSettings.password != null) ...[
                                        const SizedBox(width: 4),
                                        const Icon(Icons.lock,
                                            color: accentGold, size: 11),
                                      ],
                                    ],
                                  ),
                                  Text(
                                    "ID:$_myUid",
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (_roomSettings.isPkActive) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFFEF4444), Color(0xFF991B1B)],
                              ),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: accentGold),
                            ),
                            child: const Text(
                              "⚔️ PK",
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ],
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.38),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.person,
                                  color: Colors.white70, size: 13),
                              const SizedBox(width: 3),
                              Text(
                                "$onlineListeners",
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        _topSquareAction(
                          icon: Icons.fullscreen_exit_rounded,
                          onTap: () {
                            _agoraService.minimizeRoom();
                            Navigator.pop(context);
                          },
                        ),
                        const SizedBox(width: 6),
                        _topSquareAction(
                          icon: Icons.power_settings_new_rounded,
                          onTap: () async {
                            _stopMicMinutesTracking();
                            await _vacateMySeatInFirestore();
                            await _agoraService.leaveRoom();
                            if (mounted) Navigator.pop(context);
                          },
                        ),
                      ],
                    ),
                  ),

                  // 2. Sub-Header Stats Pills Row
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.38),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                                color: accentGold.withOpacity(0.45), width: 0.9),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.monetization_on,
                                  color: accentGold, size: 13),
                              const SizedBox(width: 4),
                              Text(
                                "$totalRoomCoins",
                                style: const TextStyle(
                                  color: goldLight,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.38),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                                color: const Color(0xFFA855F7).withOpacity(0.5),
                                width: 0.9),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.chair_rounded,
                                  color: Color(0xFFC084FC), size: 13),
                              const SizedBox(width: 4),
                              Text(
                                "${_seats.where((e) => e != null).length}/$_activeSeatCount",
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // 3. Golden Global Winner Marquee Strip
                  GestureDetector(
                    onTap: () {
                      if (_globalWinnerGameType == 'FISH_SHOOTER' ||
                          _globalWinnerGameType == 'FISHING_STAR') {
                        _openFishShooterGame();
                      } else {
                        _openRoyalBattleGame();
                      }
                    },
                    child: Container(
                      height: 30,
                      margin: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 2),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xFFB45309),
                            Color(0xFFF59E0B),
                            Color(0xFFD97706),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: accentGold, width: 1.3),
                        boxShadow: [
                          BoxShadow(
                            color: accentGold.withOpacity(0.28),
                            blurRadius: 8,
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 22,
                            height: 22,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Color(0xFF451A03),
                            ),
                            child: const Center(
                              child:
                                  Text("👑", style: TextStyle(fontSize: 12)),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: ListView(
                              controller: _marqueeScrollController,
                              scrollDirection: Axis.horizontal,
                              physics: const NeverScrollableScrollPhysics(),
                              children: [
                                Center(
                                  child: Text(
                                    _globalWinnerBannerText ??
                                        "$_myDisplayName was so lucky and won 100x the prize in Fishing Star!     •     16 Games in Game Center!",
                                    style: const TextStyle(
                                      color: Color(0xFF291102),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF451A03),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: goldLight, width: 0.8),
                            ),
                            child: const Text(
                              "Play >",
                              style: TextStyle(
                                color: goldLight,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // 4. 30-Seat Layout (Seat 1 + 6 Crown Seats 2..7 + Remaining Seats 8..30)
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(top: 4, bottom: 4),
                      child: Column(
                        children: [
                          _buildSeatItem(0, isCrown: false, size: 40),
                          const SizedBox(height: 6),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: List.generate(6, (i) {
                                final seatIdx = i + 1; // 1..6 (display 2..7)
                                return Expanded(
                                  child: _buildSeatItem(seatIdx,
                                      isCrown: true, size: 38),
                                );
                              }),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: extraSeatsCount,
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 6,
                                mainAxisSpacing: 8,
                                crossAxisSpacing: 4,
                                childAspectRatio: 0.80,
                              ),
                              itemBuilder: (context, gridIdx) {
                                final seatIdx = gridIdx + 7; // 7..29 (display 8..30)
                                return _buildSeatItem(seatIdx,
                                    isCrown: false, size: 37);
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // 5. Chat Tabs + Announcement + Live Chat + Right Floating Game Icons
                  SizedBox(
                    height: 158,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(left: 4, bottom: 8),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: ["All", "Room", "Chat"].map((tab) {
                              final bool isSel = _selectedChatFilter == tab;
                              return GestureDetector(
                                onTap: () =>
                                    setState(() => _selectedChatFilter = tab),
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 4),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: isSel
                                        ? tealActiveTab
                                        : Colors.white.withOpacity(0.10),
                                    borderRadius: const BorderRadius.horizontal(
                                      right: Radius.circular(10),
                                    ),
                                  ),
                                  child: RotatedBox(
                                    quarterTurns: 3,
                                    child: Text(
                                      tab,
                                      style: TextStyle(
                                        color: isSel
                                            ? Colors.black
                                            : Colors.white70,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(left: 6, right: 6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                GestureDetector(
                                  onTap: _openEditAnnouncementDialog,
                                  child: Container(
                                    width: double.infinity,
                                    margin: const EdgeInsets.only(bottom: 6),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF2B2219)
                                          .withOpacity(0.88),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: accentGold.withOpacity(0.35),
                                        width: 1,
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          "Announcement",
                                          style: TextStyle(
                                            color: Color(0xFFE5B869),
                                            fontSize: 11,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          _roomAnnouncement,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Color(0xFFF3E8D2),
                                            fontSize: 11,
                                            height: 1.25,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: ListView.builder(
                                    reverse: true,
                                    itemCount: filteredChats.length,
                                    itemBuilder: (context, index) {
                                      final item = filteredChats[
                                          filteredChats.length - 1 - index];
                                      final String sender =
                                          (item['sender'] ?? 'User').toString();
                                      final String text =
                                          (item['text'] ?? '').toString();
                                      final int lvl =
                                          (item['level'] as num?)?.toInt() ??
                                              18;
                                      final bool isSys =
                                          (item['type'] ?? 'Chat') == 'Room';

                                      return Padding(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 2.0),
                                        child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: Colors.black
                                                  .withOpacity(0.38),
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 5,
                                                      vertical: 1),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        const Color(0xFF16A34A),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            8),
                                                  ),
                                                  child: Text(
                                                    "▲ $lvl",
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 9,
                                                      fontWeight:
                                                          FontWeight.w900,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Flexible(
                                                  child: Text(
                                                    isSys
                                                        ? text
                                                        : "$sender: $text",
                                                    style: TextStyle(
                                                      color: isSys
                                                          ? const Color(
                                                              0xFFFCA5A5)
                                                          : Colors.white,
                                                      fontSize: 11.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ),
                                              ],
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
                        Padding(
                          padding: const EdgeInsets.only(right: 10, bottom: 4),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              if (_activeRedPacket != null) ...[
                                GestureDetector(
                                  onTap: _claimActiveRedPacket,
                                  child: Container(
                                    width: 44,
                                    height: 44,
                                    margin: const EdgeInsets.only(bottom: 6),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: const LinearGradient(
                                        colors: [
                                          Color(0xFFEF4444),
                                          Color(0xFF991B1B)
                                        ],
                                      ),
                                      border: Border.all(
                                          color: accentGold, width: 1.8),
                                    ),
                                    child: const Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text("🧧",
                                            style: TextStyle(fontSize: 17)),
                                        Text(
                                          "Grab",
                                          style: TextStyle(
                                            color: goldLight,
                                            fontSize: 8,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                              _floatingGameTile(
                                emoji: "🦈",
                                label: "Fishing",
                                colors: const [
                                  Color(0xFF0EA5E9),
                                  Color(0xFF1D4ED8)
                                ],
                                onTap: _openFishShooterGame,
                              ),
                              const SizedBox(height: 6),
                              _floatingGameTile(
                                emoji: "🎮",
                                label: "16 Games",
                                colors: const [
                                  Color(0xFFEC4899),
                                  Color(0xFF7E22CE)
                                ],
                                onTap: _openGameCenterSheet,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // 6. Bottom Bar
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    color: Colors.black.withOpacity(0.55),
                    child: Row(
                      children: [
                        GestureDetector(
                          onTap: _toggleMic,
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white.withOpacity(0.10),
                            ),
                            child: Icon(bottomMicIcon,
                                color: bottomMicColor, size: 19),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Container(
                            height: 36,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.10),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _msgController,
                                    style: const TextStyle(
                                        color: Colors.white, fontSize: 12.5),
                                    decoration: const InputDecoration(
                                      hintText: "Say Hello",
                                      hintStyle: TextStyle(
                                          color: Colors.white54,
                                          fontSize: 12.5),
                                      border: InputBorder.none,
                                      isDense: true,
                                      contentPadding:
                                          EdgeInsets.symmetric(vertical: 8),
                                    ),
                                    onSubmitted: (val) async {
                                      final txt = val.trim();
                                      if (txt.isNotEmpty) {
                                        _msgController.clear();
                                        await FirebaseFirestore.instance
                                            .collection('rooms')
                                            .doc(_activeRoomDocId)
                                            .collection('chats')
                                            .add(<String, dynamic>{
                                          'sender': _myDisplayName,
                                          'level': _myLevel,
                                          'text': txt,
                                          'timestamp':
                                              FieldValue.serverTimestamp(),
                                        });
                                      }
                                    },
                                  ),
                                ),
                                const Icon(Icons.sentiment_satisfied_alt,
                                    color: Colors.white70, size: 19),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        _coloredBottomCircle(
                          icon: Icons.sports_esports_rounded,
                          bg: const Color(0xFF7C3AED),
                          onTap: _openGameCenterSheet,
                        ),
                        const SizedBox(width: 6),
                        _coloredBottomCircle(
                          icon: Icons.card_giftcard_rounded,
                          bg: const Color(0xFFD97706),
                          onTap: _openGiftSheet,
                        ),
                        const SizedBox(width: 6),
                        _coloredBottomCircle(
                          icon: Icons.chat_bubble_rounded,
                          bg: const Color(0xFF14B8A6),
                          onTap: _openEditAnnouncementDialog,
                        ),
                        const SizedBox(width: 6),
                        _coloredBottomCircle(
                          icon: Icons.grid_view_rounded,
                          bg: Colors.white.withOpacity(0.14),
                          onTap: _openVideoBasicToolsSheet,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Floating Gift Combo Banner
            if (_activeComboData != null)
              Positioned(
                left: 16,
                top: 110,
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF3A2E20), Color(0xFF14100C)],
                        ),
                        borderRadius: BorderRadius.circular(30),
                        border: Border.all(color: accentGold, width: 1.5),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircleAvatar(
                            radius: 16,
                            backgroundColor: bgDarkMid,
                            child: Icon(Icons.person,
                                color: accentGold, size: 20),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _activeComboData!.senderName,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                "Sent ${_activeComboData!.giftName} to ${_activeComboData!.targetName}",
                                style: const TextStyle(
                                  color: goldLight,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _activeComboData!.giftIcon,
                            style: const TextStyle(fontSize: 26),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ScaleTransition(
                      scale: _comboScaleAnimation,
                      child: Text(
                        "x${_activeComboData!.comboCount}",
                        style: const TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w900,
                          fontStyle: FontStyle.italic,
                          color: accentGold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Fullscreen Gift Video Overlay
            if (showVideoOverlay)
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: true,
                  child: FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: _videoController!.value.size.width,
                      height: _videoController!.value.size.height,
                      child: VideoPlayer(_videoController!),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSeatItem(int seatIndex,
      {required bool isCrown, required double size}) {
    final bool isTaken =
        seatIndex < _seats.length && _seats[seatIndex] != null;
    bool isSpeaking = _speakingSeatIndices.contains(seatIndex);
    if (_mySeatIndex == seatIndex && !_isMicMuted) {
      isSpeaking = true;
    }

    bool isMuted = _roomSettings.isAllMicClosed;
    if (_mutedSeats.contains(seatIndex)) {
      isMuted = true;
    }

    Widget centerIcon;
    if (isTaken) {
      if (isMuted) {
        centerIcon =
            const Icon(Icons.mic_off, color: Colors.redAccent, size: 17);
      } else {
        centerIcon = Icon(Icons.person,
            color: isCrown ? accentGold : Colors.white, size: 19);
      }
    } else {
      centerIcon = Icon(
        Icons.chair_rounded,
        color: isCrown ? const Color(0xFFE5B869) : Colors.white70,
        size: 17,
      );
    }

    final String labelText =
        isTaken ? _seats[seatIndex]! : "${seatIndex + 1}";

    return GestureDetector(
      onTap: () => _handleSeatTap(seatIndex),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              AnimatedBuilder(
                animation: _pulseController,
                builder: (context, _) {
                  final pulse = _pulseController.value;
                  Color ringColor = isCrown
                      ? const Color(0xFFD49B42)
                      : Colors.white.withOpacity(0.28);
                  double ringWidth = isCrown ? 1.5 : 1.0;

                  if (_isAllSeatsTargeted) {
                    ringColor = accentGold;
                    ringWidth = 2.4;
                  } else if (isSpeaking) {
                    ringColor = const Color(0xFF4ADE80);
                    ringWidth = 2.0 + pulse * 1.4;
                  }

                  if (isTaken &&
                      _mySeatIndex == seatIndex &&
                      _myVipFrameLevel > 0) {
                    return VipAvatarFrame(
                      vipLevel: _myVipFrameLevel,
                      size: size,
                      showBadge: false,
                      child: Container(
                        color: const Color(0xFF2B2219),
                        child: Center(child: centerIcon),
                      ),
                    );
                  }

                  return Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isCrown
                          ? const Color(0xFF2B2219)
                          : Colors.white.withOpacity(0.10),
                      border: Border.all(color: ringColor, width: ringWidth),
                    ),
                    child: Center(child: centerIcon),
                  );
                },
              ),
              if (isCrown)
                Positioned(
                  right: -2,
                  top: -3,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: const BoxDecoration(
                      color: Color(0xFF451A03),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.workspace_premium,
                        color: accentGold, size: 11),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            labelText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isTaken ? Colors.white : Colors.white70,
              fontSize: 9.0,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _topSquareAction({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.38),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: Colors.white, size: 17),
      ),
    );
  }

  Widget _coloredBottomCircle({
    required IconData icon,
    required Color bg,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: bg,
        ),
        child: Icon(icon, color: Colors.white, size: 18),
      ),
    );
  }

  Widget _floatingGameTile({
    required String emoji,
    required String label,
    required List<Color> colors,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: LinearGradient(
            colors: colors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          border: Border.all(color: accentGold, width: 1.4),
          boxShadow: const [
            BoxShadow(color: Colors.black54, blurRadius: 6),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(emoji, style: const TextStyle(fontSize: 17, height: 1.05)),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 8.0,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

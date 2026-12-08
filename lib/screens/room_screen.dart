import 'dart:async';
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

  const RoomScreen({
    super.key,
    required this.roomTitle,
    required this.initialCoins,
    required this.onCoinUpdate,
    this.seatCount = 30,
  });

  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final User? _currentUser = FirebaseAuth.instance.currentUser;
  final AgoraService _agoraService = AgoraService();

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

  final List<String> _chatMessages = [
    "System: Please protect your privacy and stay safe.",
    "Announcement: Welcome to VIP Live Party!"
  ];
  final TextEditingController _msgController = TextEditingController();

  int _myUid = 0;
  String _myDisplayName = "User";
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

  static const Color bgColor = Color(0xFFF5EFEB);
  static const Color cardBg = Colors.white;
  static const Color primaryBrown = Color(0xFF3E2723);
  static const Color accentGold = Color(0xFFD49B42);
  static const Color borderColor = Color(0xFFE2D6C5);
  static const Color buttonDark = Color(0xFF4A3528);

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
    _activeSeatCount = widget.seatCount;
    _seats = List<String?>.filled(_activeSeatCount, null);
    _seatUids = List<String?>.filled(_activeSeatCount, null);
    _seatAgoraUids = List<int>.filled(_activeSeatCount, 0);
    _seatHeartbeats = List<int>.filled(_activeSeatCount, 0);
    _seatGiftsCount = List<int>.filled(_activeSeatCount, 0);

    if (_currentUser != null) {
      _myUid = (_currentUser!.uid.hashCode.abs() % 899999) + 100000;
    } else {
      _myUid = 100001;
    }

    _roomSettings = RoomSettingsData(
      roomName: widget.roomTitle,
      roomDescription: "Welcome to our room!",
      seatCount: _activeSeatCount,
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

    _bootRoom();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // If user closes/kills the app without pressing exit, vacate seat immediately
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

  /// Automatically removes ghost seats older than 30 seconds or owned by current user on entry
  Future<void> _cleanStaleGhostSeatsOnJoin() async {
    final roomRef =
        FirebaseFirestore.instance.collection('rooms').doc(channelName);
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
        const int staleTimeoutMs = 30000; // 30 seconds max ghost lifetime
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

  /// Sends heartbeat every 12s while seated & sweeps any disconnected users (>30s inactive)
  void _startSeatHeartbeat() {
    _seatHeartbeatTimer?.cancel();
    _seatHeartbeatTimer =
        Timer.periodic(const Duration(seconds: 12), (_) async {
      final roomRef =
          FirebaseFirestore.instance.collection('rooms').doc(channelName);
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

          // Update my own active heartbeat if seated
          if (_mySeatIndex != null &&
              _mySeatIndex! >= 0 &&
              _mySeatIndex! < len &&
              _currentUser != null &&
              uList[_mySeatIndex!] == _currentUser!.uid) {
            hList[_mySeatIndex!] = nowMs;
            aList[_mySeatIndex!] = _myUid;
            changed = true;
          }

          // Evict any other seat whose owner stopped sending heartbeats (>30s)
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

  /// Immediately clears a seat when Agora reports remoteUid went offline
  Future<void> _vacateSeatByAgoraUid(int offlineAgoraUid) async {
    if (offlineAgoraUid <= 0) return;
    final roomRef =
        FirebaseFirestore.instance.collection('rooms').doc(channelName);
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
        FirebaseFirestore.instance.collection('rooms').doc(channelName);
    _roomSubscription = roomRef.snapshots().listen((snapshot) {
      if (!snapshot.exists) return;
      final data = snapshot.data();
      if (data == null) return;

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
        .doc(channelName)
        .collection('chats')
        .orderBy('timestamp', descending: true)
        .limit(30)
        .snapshots()
        .listen((querySnapshot) {
      if (querySnapshot.docs.isNotEmpty) {
        if (mounted) {
          final List<String> loadedMsgs = [];
          for (var doc in querySnapshot.docs.reversed) {
            final d = doc.data();
            String sender = "User";
            if (d['sender'] != null) {
              sender = d['sender'].toString();
            }
            String txt = "";
            if (d['text'] != null) {
              txt = d['text'].toString();
            }
            if (txt.isNotEmpty) {
              loadedMsgs.add("$sender: $txt");
            }
          }
          setState(() {
            _chatMessages.clear();
            _chatMessages.addAll(loadedMsgs);
          });
        }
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
            _chatMessages.add("System: $errMsg");
          });
        }
      };

      await _agoraService.initEngine(
        onUserJoined: (uid) {
          if (mounted) {
            setState(() {
              _chatMessages.add("System: User $uid connected to audio");
            });
          }
        },
        onUserOffline: (uid) async {
          // Immediately clear any seat occupied by the user who left Agora
          await _vacateSeatByAgoraUid(uid);
          if (mounted) {
            setState(() {
              _chatMessages.add("System: User $uid left audio");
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

      await _agoraService.joinRoom(
        channelId: channelName,
        uid: _myUid,
        isSpeaker: _mySeatIndex != null,
        roomTitle: widget.roomTitle,
        seatCount: _activeSeatCount,
      );

      if (mounted) {
        setState(() {
          _chatMessages.add("System: Connected to voice network (UID: $_myUid)");
        });
      }
    } catch (e) {
      debugPrint("Voice Engine Error: $e");
    }
  }

  Future<void> _updateBroadcasterRole(bool isSpeaker) async {
    await _agoraService.switchRole(isSpeaker: isSpeaker);
  }

  void _handleSeatTap(int index) async {
    if (_roomSettings.isAllMicClosed) {
      if (index != 0) {
        if (_mySeatIndex != 0) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("All mics are closed by the host")),
          );
          return;
        }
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
        .doc(channelName)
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
      String msg = "Room Voice Active";
      if (_roomSettings.isRoomAudioMuted) {
        msg = "Room Voice Muted";
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg)),
      );
    }
  }

  void _toggleAllMic() {
    setState(() {
      _roomSettings.isAllMicClosed = !_roomSettings.isAllMicClosed;
      if (_roomSettings.isAllMicClosed) {
        if (_mySeatIndex != 0) {
          _isMicMuted = true;
          _agoraService.setMicrophoneMute(true);
          _stopMicMinutesTracking();
        }
      }
    });
    String msg = "All Mics Opened";
    if (_roomSettings.isAllMicClosed) {
      msg = "All Mics Closed";
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg)),
    );
  }

  void _openPasswordDialog() {
    String currentPass = "";
    if (_roomSettings.password != null) {
      currentPass = _roomSettings.password!;
    }
    final passCtrl = TextEditingController(text: currentPass);
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: bgColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text("Set Room Password",
            style: TextStyle(color: primaryBrown, fontWeight: FontWeight.bold)),
        content: TextField(
          controller: passCtrl,
          keyboardType: TextInputType.number,
          style: const TextStyle(color: primaryBrown),
          decoration: InputDecoration(
            hintText: "Enter 4-digit code (Leave blank to remove)",
            hintStyle: const TextStyle(color: Colors.black38, fontSize: 12),
            filled: true,
            fillColor: cardBg,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: borderColor)),
            enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: borderColor)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Cancel", style: TextStyle(color: Colors.black54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: buttonDark),
            onPressed: () {
              setState(() {
                final txt = passCtrl.text.trim();
                if (txt.isEmpty) {
                  _roomSettings.password = null;
                } else {
                  _roomSettings.password = txt;
                }
              });
              Navigator.pop(context);
              String statusMsg = "Password set successfully";
              if (_roomSettings.password == null) {
                statusMsg = "Password removed";
              }
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(statusMsg)),
              );
            },
            child: const Text("Save", style: TextStyle(color: Colors.white)),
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
        height: 340,
        padding: const EdgeInsets.all(18),
        decoration: const BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                      color: Colors.black26,
                      borderRadius: BorderRadius.circular(2))),
            ),
            const SizedBox(height: 14),
            const Text(
              "Room Administrators",
              style: TextStyle(
                  color: primaryBrown,
                  fontSize: 16,
                  fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView.builder(
                itemCount: _seats.length,
                itemBuilder: (context, idx) {
                  final u = _seats[idx];
                  if (u == null) return const SizedBox.shrink();
                  final isAdmin = _roomSettings.admins.contains(u);
                  Color btnBg = const Color(0xFF107C41);
                  String btnTxt = "Make Admin";
                  if (isAdmin) {
                    btnBg = Colors.redAccent;
                    btnTxt = "Remove Admin";
                  }
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: borderColor),
                    ),
                    child: ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: bgColor,
                        child: Icon(Icons.person, color: primaryBrown),
                      ),
                      title: Text(u,
                          style: const TextStyle(
                              color: primaryBrown,
                              fontWeight: FontWeight.bold,
                              fontSize: 13)),
                      trailing: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: btnBg,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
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
                        child: Text(btnTxt,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 11)),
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
    int selectedAmount = 100;
    int selectedCount = 5;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (ctx, setDialogState) => Container(
          padding: const EdgeInsets.all(20),
          decoration: const BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
                      color: Colors.black26,
                      borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 16),
              const Center(
                child: Text(
                  "Send Red Packet",
                  style: TextStyle(
                      color: primaryBrown,
                      fontSize: 18,
                      fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 16),
              const Text("Total Coins in Red Packets",
                  style: TextStyle(color: Colors.black54, fontSize: 12.5)),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [100, 500, 1000].map((amt) {
                  final sel = selectedAmount == amt;
                  Color lblColor = primaryBrown;
                  if (sel) {
                    lblColor = Colors.white;
                  }
                  return ChoiceChip(
                    label: Text("$amt Coins"),
                    selected: sel,
                    selectedColor: buttonDark,
                    backgroundColor: cardBg,
                    labelStyle: TextStyle(
                        color: lblColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 12),
                    onSelected: (_) =>
                        setDialogState(() => selectedAmount = amt),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              const Text("Red Packet Quantity",
                  style: TextStyle(color: Colors.black54, fontSize: 12.5)),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [5, 10, 15, 20].map((qty) {
                  final sel = selectedCount == qty;
                  Color lblColor = primaryBrown;
                  if (sel) {
                    lblColor = Colors.white;
                  }
                  return ChoiceChip(
                    label: Text("x$qty"),
                    selected: sel,
                    selectedColor: buttonDark,
                    backgroundColor: cardBg,
                    labelStyle: TextStyle(
                        color: lblColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 12),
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
                    backgroundColor: const Color(0xFF107C41),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    elevation: 0,
                  ),
                  onPressed: () {
                    if (_currentCoins < selectedAmount) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content:
                                Text("Insufficient coins to send Red Packet!")),
                      );
                      return;
                    }
                    setState(() {
                      _currentCoins -= selectedAmount;
                    });

                    FirebaseFirestore.instance
                        .collection('rooms')
                        .doc(channelName)
                        .collection('chats')
                        .add(<String, dynamic>{
                      'sender': 'System',
                      'text':
                          "Red Packet of $selectedAmount Coins dropped in room!",
                      'timestamp': FieldValue.serverTimestamp(),
                    });

                    if (_currentUser != null) {
                      FirebaseFirestore.instance
                          .collection('users')
                          .doc(_currentUser!.uid)
                          .update(<String, dynamic>{
                        'coins': FieldValue.increment(-selectedAmount),
                      });
                    }
                    widget.onCoinUpdate(_currentCoins);
                    Navigator.pop(context);
                  },
                  child: const Text("Send Red Packets",
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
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
                    (uData['numericId'] ?? '100083').toString();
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

                final int chatLvl =
                    (uData['chatLevel'] as num?)?.toInt() ?? 0;
                final int vipLvl = (uData['vipLevel'] as num?)?.toInt() ?? 0;
                final int frameLvl =
                    (uData['activeVipFrameLevel'] as num?)?.toInt() ?? vipLvl;
                final bool isAgency = uData['isAgent'] == true ||
                    (uData['role'] ?? '').toString().toLowerCase() == 'agent' ||
                    (uData['agencyId'] ?? '').toString().trim().isNotEmpty;
                final String agencyGrade = _resolveRoomUserAgencyGrade(uData);
                final Color agencyBadgeColor =
                    _resolveRoomUserAgencyColor(agencyGrade);
                final int friendsCnt =
                    (uData['friendsCount'] as num?)?.toInt() ?? 0;
                final int followingCnt =
                    (uData['followingCount'] as num?)?.toInt() ?? 0;
                final int followersCnt =
                    (uData['followedCount'] as num?)?.toInt() ?? 0;
                final String avatarStr =
                    (uData['avatarUrl'] ?? uData['photoURL'] ?? '').toString();

                ImageProvider? avatarProv;
                if (avatarStr.startsWith('http')) {
                  avatarProv = NetworkImage(avatarStr);
                }

                return Container(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(26)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.black12,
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
                                backgroundColor: bgColor,
                                backgroundImage: avatarProv,
                                child: avatarProv == null
                                    ? const Icon(Icons.person,
                                        color: primaryBrown, size: 36)
                                    : null,
                              ),
                            )
                          : CircleAvatar(
                              radius: 36,
                              backgroundColor: bgColor,
                              backgroundImage: avatarProv,
                              child: avatarProv == null
                                  ? const Icon(Icons.person,
                                      color: primaryBrown, size: 36)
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
                              color: primaryBrown,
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
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            "ID: $numId",
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Colors.black54,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Text("|",
                              style: TextStyle(color: Colors.black26)),
                          const SizedBox(width: 8),
                          Text(
                            country,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: primaryBrown,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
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
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.shield,
                                    color: Colors.white, size: 11),
                                const SizedBox(width: 3),
                                Text(
                                  "Wealth Lv.$wealthLvl",
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFF22C55E),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.arrow_upward,
                                    color: Colors.white, size: 11),
                                const SizedBox(width: 3),
                                Text(
                                  "Charm Lv.$charmLvl",
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFF9333EA),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.auto_awesome,
                                    color: Colors.white, size: 11),
                                const SizedBox(width: 3),
                                Text(
                                  "Chat Lv.$chatLvl",
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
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
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          Column(
                            children: [
                              Text("$friendsCnt",
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 15,
                                      color: primaryBrown)),
                              const Text("Friends",
                                  style: TextStyle(
                                      fontSize: 11.5, color: Colors.black54)),
                            ],
                          ),
                          Column(
                            children: [
                              Text("$followingCnt",
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 15,
                                      color: primaryBrown)),
                              const Text("Following",
                                  style: TextStyle(
                                      fontSize: 11.5, color: Colors.black54)),
                            ],
                          ),
                          Column(
                            children: [
                              Text("$followersCnt",
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 15,
                                      color: primaryBrown)),
                              const Text("Followers",
                                  style: TextStyle(
                                      fontSize: 11.5, color: Colors.black54)),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF8EE),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: borderColor),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              "Badge",
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: primaryBrown),
                            ),
                            Text(
                              vipLvl > 0
                                  ? "VIP$vipLvl • Achievement • 1"
                                  : "Achievement • 0",
                              style: const TextStyle(
                                  fontSize: 11.5, color: Colors.black54),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF5F0FF),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: borderColor),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  "Gift Wall",
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: primaryBrown),
                                ),
                                Text(
                                  "Received Gifts: $seatGiftCoins",
                                  style: const TextStyle(
                                      fontSize: 11, color: Colors.black54),
                                ),
                              ],
                            ),
                            const Icon(Icons.card_giftcard,
                                color: Color(0xFF9333EA)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: primaryBrown,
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
                              icon: Icon(
                                  isFollowing ? Icons.check : Icons.add,
                                  size: 18),
                              label: Text(
                                  isFollowing ? "Following" : "Follow",
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: accentGold,
                                foregroundColor: Colors.white,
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
                                    .doc(channelName)
                                    .collection('chats')
                                    .add(<String, dynamic>{
                                  'sender': _myDisplayName,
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
        .doc(channelName)
        .collection('chats')
        .add(<String, dynamic>{
      'sender': _myDisplayName,
      'text': "sent ${gift.name} ${gift.icon} x$multiplier to $target",
      'timestamp': FieldValue.serverTimestamp(),
    });

    await FirebaseFirestore.instance
        .collection('rooms')
        .doc(channelName)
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
                color: bgColor,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                children: [
                  Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.black26,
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

                        Color itemBg = cardBg;
                        Color itemBorder = borderColor;
                        double itemBorderW = 1.0;
                        if (isSelected) {
                          itemBg = const Color(0xFFFBF4E6);
                          itemBorder = accentGold;
                          itemBorderW = 2.0;
                        }

                        return GestureDetector(
                          onTap: () {
                            setSheetState(() {
                              selectedGift = gift;
                            });
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              color: itemBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: itemBorder,
                                width: itemBorderW,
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
                                    color: primaryBrown,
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
                        Color pillBg = cardBg;
                        Color pillBorder = borderColor;
                        Color pillText = primaryBrown;
                        if (isChosen) {
                          pillBg = buttonDark;
                          pillBorder = buttonDark;
                          pillText = Colors.white;
                        }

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
                              color: pillBg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: pillBorder,
                              ),
                            ),
                            child: Text(
                              "x$mult",
                              style: TextStyle(
                                color: pillText,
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
                              color: primaryBrown,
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
                                border: Border.all(color: borderColor),
                              ),
                              child: const Row(
                                children: [
                                  Text(
                                    "Recharge",
                                    style: TextStyle(
                                      color: primaryBrown,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Icon(Icons.chevron_right,
                                      size: 14, color: primaryBrown),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF107C41),
                          foregroundColor: Colors.white,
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
                          "Send (Total: ${selectedGift.cost * selectedMultiplier})",
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 13),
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
    Color chipBg = cardBg;
    Color chipBorder = borderColor;
    Color chipText = primaryBrown;
    if (isSelected) {
      chipBg = buttonDark;
      chipBorder = buttonDark;
      chipText = Colors.white;
    }

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: chipBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: chipBorder,
          ),
        ),
        child: Text(
          title,
          style: TextStyle(
            color: chipText,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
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
            .doc(channelName)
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
    double seatSize = 44.0;
    if (_activeSeatCount > 20) {
      seatSize = 38.0;
    }

    int crossCount = 4;
    if (_activeSeatCount > 20) {
      crossCount = 6;
    } else if (_activeSeatCount > 12) {
      crossCount = 5;
    }

    int gridItemCount = 0;
    if (_activeSeatCount > 1) {
      gridItemCount = _activeSeatCount - 1;
    }

    IconData bottomMicIcon = Icons.mic;
    Color bottomMicColor = const Color(0xFF107C41);
    if (_isMicMuted) {
      bottomMicIcon = Icons.mic_off;
      bottomMicColor = Colors.redAccent;
    }

    bool showVideoOverlay = false;
    if (_isPlayingVideo) {
      if (_videoController != null) {
        if (_videoController!.value.isInitialized) {
          showVideoOverlay = true;
        }
      }
    }

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.keyboard_arrow_down,
              color: primaryBrown, size: 28),
          tooltip: "Minimize Room",
          onPressed: () {
            _agoraService.minimizeRoom();
            Navigator.pop(context);
          },
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _roomSettings.roomName,
              style: const TextStyle(
                  fontSize: 15,
                  color: primaryBrown,
                  fontWeight: FontWeight.bold),
            ),
            Row(
              children: [
                Text("UID: $_myUid",
                    style:
                        const TextStyle(fontSize: 11, color: Colors.black54)),
                if (_roomSettings.password != null) ...[
                  const SizedBox(width: 6),
                  const Icon(Icons.lock, color: accentGold, size: 12),
                ],
                if (_roomSettings.isPkActive) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: Colors.redAccent,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text("PK LIVE",
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.bold)),
                  ),
                ],
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.share, color: primaryBrown),
            onPressed: () {
              Clipboard.setData(ClipboardData(
                  text: "Join my NILE Live room: ${_roomSettings.roomName}"));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text("Room link copied to share!")),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.power_settings_new, color: Colors.redAccent),
            onPressed: () async {
              _stopMicMinutesTracking();
              await _vacateMySeatInFirestore();
              await _agoraService.leaveRoom();
              if (mounted) Navigator.pop(context);
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          SafeArea(
            child: Column(
              children: [
                const SizedBox(height: 6),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        _buildHostSeat(),
                        const SizedBox(height: 10),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: gridItemCount,
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: crossCount,
                              mainAxisSpacing: 10,
                              crossAxisSpacing: 8,
                              childAspectRatio: 0.82,
                            ),
                            itemBuilder: (context, index) {
                              final seatIndex = index + 1;
                              final isTaken = _seats[seatIndex] != null;

                              bool isSpeaking =
                                  _speakingSeatIndices.contains(seatIndex);
                              if (_mySeatIndex == seatIndex) {
                                if (!_isMicMuted) {
                                  isSpeaking = true;
                                }
                              }

                              bool isMuted = _roomSettings.isAllMicClosed;
                              if (_mutedSeats.contains(seatIndex)) {
                                isMuted = true;
                              }

                              final giftPoints = _seatGiftsCount[seatIndex];

                              Widget seatCenterIcon = const Icon(Icons.chair,
                                  color: Colors.black38, size: 18);
                              if (isTaken) {
                                if (isMuted) {
                                  seatCenterIcon = const Icon(Icons.mic_off,
                                      color: Colors.redAccent, size: 18);
                                } else {
                                  seatCenterIcon = const Icon(Icons.person,
                                      color: primaryBrown, size: 20);
                                }
                              } else if (isMuted) {
                                seatCenterIcon = const Icon(Icons.lock,
                                    color: Colors.black26, size: 16);
                              }

                              String seatLabelText = "$seatIndex";
                              Color seatLabelColor = Colors.black54;
                              if (isTaken) {
                                seatLabelText = _seats[seatIndex]!;
                                seatLabelColor = primaryBrown;
                              }

                              return GestureDetector(
                                onTap: () => _handleSeatTap(seatIndex),
                                child: Column(
                                  children: [
                                    AnimatedBuilder(
                                      animation: _pulseController,
                                      builder: (context, _) {
                                        final pulse = _pulseController.value;
                                        Color ringColor = borderColor;
                                        double ringWidth = 1.0;
                                        Color glowColor =
                                            Colors.black.withOpacity(0.04);

                                        if (_isAllSeatsTargeted) {
                                          ringColor = accentGold;
                                          ringWidth = 2.5;
                                          glowColor =
                                              accentGold.withOpacity(0.4);
                                        } else if (isSpeaking) {
                                          ringColor = const Color(0xFF107C41);
                                          ringWidth = 2.0 + pulse * 1.5;
                                          glowColor = const Color(0xFF107C41)
                                              .withOpacity(0.3);
                                        }

                                        final Widget plainSeatCircle = Container(
                                          width: seatSize,
                                          height: seatSize,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: cardBg,
                                            border: Border.all(
                                              color: ringColor,
                                              width: ringWidth,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: glowColor,
                                                blurRadius: 6 + (pulse * 4),
                                                spreadRadius: 1,
                                              ),
                                            ],
                                          ),
                                          child: Center(
                                            child: seatCenterIcon,
                                          ),
                                        );

                                        if (isTaken &&
                                            _mySeatIndex == seatIndex &&
                                            _myVipFrameLevel > 0) {
                                          return VipAvatarFrame(
                                            vipLevel: _myVipFrameLevel,
                                            size: seatSize,
                                            showBadge: false,
                                            child: Container(
                                              color: cardBg,
                                              child: Center(
                                                  child: seatCenterIcon),
                                            ),
                                          );
                                        }
                                        return plainSeatCircle;
                                      },
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      seatLabelText,
                                      style: TextStyle(
                                        color: seatLabelColor,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    if (isTaken && giftPoints > 0)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 4, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFBF4E6),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border: Border.all(
                                              color:
                                                  accentGold.withOpacity(0.5)),
                                        ),
                                        child: Text(
                                          "$giftPoints",
                                          style: const TextStyle(
                                              color: accentGold,
                                              fontSize: 8.5,
                                              fontWeight: FontWeight.bold),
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
                  ),
                ),
                Container(
                  height: 90,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.bottomLeft,
                  child: ListView.builder(
                    reverse: true,
                    itemCount: _chatMessages.length,
                    itemBuilder: (context, index) {
                      final msg =
                          _chatMessages[_chatMessages.length - 1 - index];
                      final isSystem = RegExp(
                              r'^(System:|Announcement:|Red Packet)')
                          .hasMatch(msg);

                      Color msgBg = cardBg.withOpacity(0.9);
                      Color msgColor = primaryBrown;
                      FontWeight msgWeight = FontWeight.normal;
                      if (isSystem) {
                        msgBg = const Color(0xFFFBF4E6);
                        msgColor = accentGold;
                        msgWeight = FontWeight.bold;
                      }

                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2.0),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: msgBg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: borderColor),
                            ),
                            child: Text(
                              msg,
                              style: TextStyle(
                                color: msgColor,
                                fontSize: 11,
                                fontWeight: msgWeight,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: const BoxDecoration(
                    color: cardBg,
                    border: Border(top: BorderSide(color: borderColor)),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        icon: Icon(
                          bottomMicIcon,
                          color: bottomMicColor,
                        ),
                        onPressed: _toggleMic,
                      ),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: bgColor,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: borderColor),
                          ),
                          child: TextField(
                            controller: _msgController,
                            style: const TextStyle(
                                color: primaryBrown, fontSize: 13),
                            decoration: const InputDecoration(
                              hintText: "Say Hello...",
                              hintStyle: TextStyle(color: Colors.black38),
                              border: InputBorder.none,
                            ),
                            onSubmitted: (val) async {
                              final txt = val.trim();
                              if (txt.isNotEmpty) {
                                _msgController.clear();

                                await FirebaseFirestore.instance
                                    .collection('rooms')
                                    .doc(channelName)
                                    .collection('chats')
                                    .add(<String, dynamic>{
                                  'sender': _myDisplayName,
                                  'text': txt,
                                  'timestamp': FieldValue.serverTimestamp(),
                                });
                              }
                            },
                          ),
                        ),
                      ),
                      IconButton(
                        icon:
                            const Icon(Icons.sports_esports, color: accentGold),
                        onPressed: () {
                          showModalBottomSheet(
                            context: context,
                            backgroundColor: Colors.transparent,
                            builder: (context) => Container(
                              padding: const EdgeInsets.all(20.0),
                              decoration: const BoxDecoration(
                                color: bgColor,
                                borderRadius: BorderRadius.vertical(
                                    top: Radius.circular(24)),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Center(
                                    child: Container(
                                      width: 44,
                                      height: 4,
                                      decoration: BoxDecoration(
                                          color: Colors.black26,
                                          borderRadius:
                                              BorderRadius.circular(2)),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  const Text(
                                    "Select Mini-Game",
                                    style: TextStyle(
                                      color: primaryBrown,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 17,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Container(
                                    decoration: BoxDecoration(
                                        color: cardBg,
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(color: borderColor)),
                                    child: Column(
                                      children: [
                                        ListTile(
                                          leading: const CircleAvatar(
                                            backgroundColor: bgColor,
                                            child: Text("🎡",
                                                style: TextStyle(fontSize: 20)),
                                          ),
                                          title: const Text(
                                            "Lucky Spin Wheel",
                                            style: TextStyle(
                                                color: primaryBrown,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13),
                                          ),
                                          trailing: const Icon(
                                              Icons.chevron_right,
                                              color: primaryBrown),
                                          onTap: () {
                                            Navigator.pop(context);
                                            _recordMiniGamePlay('DRAGON');
                                            showModalBottomSheet(
                                              context: context,
                                              isScrollControlled: true,
                                              backgroundColor:
                                                  Colors.transparent,
                                              builder: (_) => LuckyWheelDialog(
                                                currentCoins: _currentCoins,
                                                onCoinsUpdated: (newCoins) {
                                                  setState(() =>
                                                      _currentCoins = newCoins);
                                                  widget.onCoinUpdate(newCoins);
                                                },
                                              ),
                                            );
                                          },
                                        ),
                                        const Divider(
                                            height: 1, color: borderColor),
                                        ListTile(
                                          leading: const CircleAvatar(
                                            backgroundColor: bgColor,
                                            child: Text("🃏",
                                                style: TextStyle(fontSize: 20)),
                                          ),
                                          title: const Text(
                                            "Teen Patti (3 Cards)",
                                            style: TextStyle(
                                                color: primaryBrown,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13),
                                          ),
                                          trailing: const Icon(
                                              Icons.chevron_right,
                                              color: primaryBrown),
                                          onTap: () {
                                            Navigator.pop(context);
                                            _recordMiniGamePlay('TEEN_PATTI');
                                            showModalBottomSheet(
                                              context: context,
                                              isScrollControlled: true,
                                              backgroundColor:
                                                  Colors.transparent,
                                              builder: (_) => TeenPattiDialog(
                                                currentCoins: _currentCoins,
                                                onCoinsUpdated: (newCoins) {
                                                  setState(() =>
                                                      _currentCoins = newCoins);
                                                  widget.onCoinUpdate(newCoins);
                                                },
                                              ),
                                            );
                                          },
                                        ),
                                        const Divider(
                                            height: 1, color: borderColor),
                                        ListTile(
                                          leading: const CircleAvatar(
                                            backgroundColor: bgColor,
                                            child: Text("🦈",
                                                style: TextStyle(fontSize: 20)),
                                          ),
                                          title: const Text(
                                            "Fish Shooter (36 Species)",
                                            style: TextStyle(
                                                color: primaryBrown,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13),
                                          ),
                                          trailing: const Icon(
                                              Icons.chevron_right,
                                              color: primaryBrown),
                                          onTap: () {
                                            Navigator.pop(context);
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                  builder: (_) =>
                                                      const FishShooterGamePage()),
                                            );
                                          },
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
                      IconButton(
                        icon:
                            const Icon(Icons.card_giftcard, color: accentGold),
                        onPressed: _openGiftSheet,
                      ),
                      IconButton(
                        icon: const Icon(Icons.grid_view_rounded,
                            color: primaryBrown),
                        onPressed: () {
                          showModalBottomSheet(
                            context: context,
                            backgroundColor: Colors.transparent,
                            builder: (_) => BasicToolsSheet(
                              settings: _roomSettings,
                              onToggleRoomVoice: _toggleRoomVoice,
                              onToggleAllMic: _toggleAllMic,
                              onOpenPasswordDialog: _openPasswordDialog,
                              onOpenAdminSheet: _openAdminSheet,
                              onOpenRedPacket: _openRedPacketDialog,
                              onOpenDragonTiger: () {
                                _recordMiniGamePlay('DRAGON');
                                showModalBottomSheet(
                                  context: context,
                                  isScrollControlled: true,
                                  backgroundColor: Colors.transparent,
                                  builder: (_) => LuckyWheelDialog(
                                    currentCoins: _currentCoins,
                                    onCoinsUpdated: (newCoins) {
                                      setState(() => _currentCoins = newCoins);
                                      widget.onCoinUpdate(newCoins);
                                    },
                                  ),
                                );
                              },
                              onOpenFishShooter: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) =>
                                          const FishShooterGamePage()),
                                );
                              },
                              onOpenMusicSheet: () {
                                setState(() {
                                  _roomSettings.activeMusicTrack =
                                      _roomSettings.activeMusicTrack == null
                                          ? "NILE Party Beat"
                                          : null;
                                });
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                        _roomSettings.activeMusicTrack != null
                                            ? "Playing BGM: NILE Party Beat"
                                            : "Music Stopped"),
                                  ),
                                );
                              },
                              onOpenBackpack: _openGiftSheet,
                              onTogglePk: () {
                                setState(() {
                                  _roomSettings.isPkActive =
                                      !_roomSettings.isPkActive;
                                });
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(_roomSettings.isPkActive
                                        ? "PK Battle Started!"
                                        : "PK Battle Ended"),
                                  ),
                                );
                              },
                              onShareRoom: () {
                                Clipboard.setData(ClipboardData(
                                    text:
                                        "Join my NILE Live room: ${_roomSettings.roomName}"));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content:
                                          Text("Room link copied to share!")),
                                );
                              },
                              onOpenRoomSettings: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => RoomSettingsScreen(
                                      settings: _roomSettings,
                                      currentSeats: _seats,
                                      onKickSeat: (idx) async {
                                        setState(() {
                                          _seats[idx] = null;
                                          _seatUids[idx] = null;
                                          _seatAgoraUids[idx] = 0;
                                          _seatHeartbeats[idx] = 0;
                                          _seatGiftsCount[idx] = 0;
                                        });
                                        await FirebaseFirestore.instance
                                            .collection('rooms')
                                            .doc(channelName)
                                            .set(<String, dynamic>{
                                          'seats': _seats,
                                          'seatUids': _seatUids,
                                          'seatAgoraUids': _seatAgoraUids,
                                          'seatHeartbeats': _seatHeartbeats,
                                          'seatGifts': _seatGiftsCount,
                                        }, SetOptions(merge: true));
                                      },
                                      onUpdateSettings: (newSet) {
                                        setState(() {
                                          _roomSettings = newSet;
                                          final oldSeats =
                                              List<String?>.from(_seats);
                                          final oldUids =
                                              List<String?>.from(_seatUids);
                                          final oldAgora =
                                              List<int>.from(_seatAgoraUids);
                                          final oldBeats =
                                              List<int>.from(_seatHeartbeats);
                                          final oldGifts =
                                              List<int>.from(_seatGiftsCount);
                                          _activeSeatCount = newSet.seatCount;
                                          _seats = List<String?>.generate(
                                              _activeSeatCount,
                                              (i) => i < oldSeats.length
                                                  ? oldSeats[i]
                                                  : null);
                                          _seatUids = List<String?>.generate(
                                              _activeSeatCount,
                                              (i) => i < oldUids.length
                                                  ? oldUids[i]
                                                  : null);
                                          _seatAgoraUids = List<int>.generate(
                                              _activeSeatCount,
                                              (i) => i < oldAgora.length
                                                  ? oldAgora[i]
                                                  : 0);
                                          _seatHeartbeats = List<int>.generate(
                                              _activeSeatCount,
                                              (i) => i < oldBeats.length
                                                  ? oldBeats[i]
                                                  : 0);
                                          _seatGiftsCount = List<int>.generate(
                                              _activeSeatCount,
                                              (i) => i < oldGifts.length
                                                  ? oldGifts[i]
                                                  : 0);
                                        });
                                      },
                                    ),
                                  ),
                                );
                              },
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_activeComboData != null)
            Positioned(
              left: 16,
              top: 110,
              child: Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(30),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.08),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                      border: Border.all(color: accentGold, width: 1.5),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircleAvatar(
                          radius: 16,
                          backgroundColor: bgColor,
                          child:
                              Icon(Icons.person, color: primaryBrown, size: 20),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _activeComboData!.senderName,
                              style: const TextStyle(
                                color: primaryBrown,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              "Sent ${_activeComboData!.giftName} to ${_activeComboData!.targetName}",
                              style: const TextStyle(
                                color: accentGold,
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
    );
  }

  Widget _buildHostSeat() {
    final isTaken = _seats[0] != null;
    bool isSpeaking = _speakingSeatIndices.contains(0);
    if (_mySeatIndex == 0) {
      if (!_isMicMuted) {
        isSpeaking = true;
      }
    }
    final hostGifts = _seatGiftsCount[0];

    Widget hostCenterIcon =
        const Icon(Icons.chair, color: accentGold, size: 30);
    String hostLabel = "Host (1)";
    if (isTaken) {
      hostCenterIcon = const Icon(Icons.person, color: accentGold, size: 34);
      hostLabel = _seats[0]!;
    }

    return GestureDetector(
      onTap: () => _handleSeatTap(0),
      child: Column(
        children: [
          AnimatedBuilder(
            animation: _pulseController,
            builder: (context, _) {
              final pulse = _pulseController.value;
              Color ringColor = accentGold;
              double ringWidth = 2.0;
              Color glowColor = accentGold.withOpacity(0.25);

              if (_isAllSeatsTargeted) {
                ringColor = accentGold;
                ringWidth = 3.0;
                glowColor = accentGold.withOpacity(0.5);
              } else if (isSpeaking) {
                ringColor = const Color(0xFF107C41);
                ringWidth = 2.5 + pulse * 1.5;
                glowColor = const Color(0xFF107C41).withOpacity(0.4);
              }

              if (isTaken && _mySeatIndex == 0 && _myVipFrameLevel > 0) {
                return VipAvatarFrame(
                  vipLevel: _myVipFrameLevel,
                  size: 72,
                  showBadge: false,
                  child: Container(
                    color: cardBg,
                    child: Center(child: hostCenterIcon),
                  ),
                );
              }

              return Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cardBg,
                  border: Border.all(
                    color: ringColor,
                    width: ringWidth,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: glowColor,
                      blurRadius: 10 + (pulse * 6),
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: Center(
                  child: hostCenterIcon,
                ),
              );
            },
          ),
          const SizedBox(height: 4),
          Text(
            hostLabel,
            style: const TextStyle(
              color: primaryBrown,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (isTaken && hostGifts > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: const Color(0xFFFBF4E6),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: accentGold.withOpacity(0.5)),
              ),
              child: Text(
                "$hostGifts",
                style: const TextStyle(
                    color: accentGold,
                    fontSize: 9,
                    fontWeight: FontWeight.bold),
              ),
            ),
        ],
      ),
    );
  }
}

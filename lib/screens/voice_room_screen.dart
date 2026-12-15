import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:audioplayers/audioplayers.dart';
import '../services/agora_service.dart';
import '../services/room_session_manager.dart';
import '../widgets/gift_dialog.dart';
import '../widgets/fullscreen_gift_animator.dart';
import '../widgets/room_tools_sheet.dart';
import '../widgets/dragon_tiger_sheet.dart';
import '../widgets/royal_battle_sheet.dart';
import '../widgets/teen_patti_dialog.dart';
import '../widgets/lucky_wheel_dialog.dart';
import '../widgets/fish_shooter_game.dart';
import 'messages_screen.dart';
import 'vip_screen.dart';
import 'level_screen.dart';
import 'task_screen.dart';
import '../main.dart';

class RoomChatMessage {
  final String id;
  final String sender;
  final String message;
  final bool isSystem;

  RoomChatMessage({
    required this.id,
    required this.sender,
    required this.message,
    this.isSystem = false,
  });
}

class CenterFlyingGift {
  final String id;
  final String imageAsset;
  final String icon;
  final int targetSeatIndex;
  final Offset startOffset;
  final Offset endOffset;
  final AnimationController controller;
  final Animation<double> flightAnimation;

  CenterFlyingGift({
    required this.id,
    required this.imageAsset,
    this.icon = "🎁",
    required this.targetSeatIndex,
    required this.startOffset,
    required this.endOffset,
    required this.controller,
    required this.flightAnimation,
  });
}

String _vrGradeFromPoints(int pts) {
  if (pts >= 50000000) return 'S';
  if (pts >= 15000000) return 'A';
  if (pts >= 5000000) return 'B';
  if (pts >= 2000000) return 'C';
  return 'D';
}

String _vrResolveAgencyGrade(Map<String, dynamic> data, {int? liveAgencyPts}) {
  if (liveAgencyPts != null) {
    return _vrGradeFromPoints(liveAgencyPts);
  }
  if (data['combinedAgencyPoints'] != null) {
    final int syncedPts = (data['combinedAgencyPoints'] as num).toInt();
    return _vrGradeFromPoints(syncedPts);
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
  final int pts =
      ((data['totalHostPoints'] ?? data['agencyPoints'] ?? 0) as num).toInt();
  return _vrGradeFromPoints(pts);
}

Color _vrResolveAgencyColor(String grade) {
  if (grade == 'S') return const Color(0xFFD97706); // Gold
  if (grade == 'A') return const Color(0xFFDC2626); // Red
  if (grade == 'B') return const Color(0xFF16A34A); // Green
  if (grade == 'C') return const Color(0xFF78350F); // Brown
  return const Color(0xFF2563EB); // D -> Blue
}

class VoiceRoomScreen extends StatefulWidget {
  final String roomTitle;
  final String roomId;
  final String hostName;
  final int userNumericId;
  final String userUid;
  final String userName;

  const VoiceRoomScreen({
    super.key,
    required this.roomTitle,
    required this.roomId,
    required this.hostName,
    required this.userNumericId,
    this.userUid = "user_guest_id",
    this.userName = "Me",
  });

  @override
  State<VoiceRoomScreen> createState() => _VoiceRoomScreenState();
}

class _VoiceRoomScreenState extends State<VoiceRoomScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const Color kRoomBgTop = Color(0xFF0A1628);
  static const Color kRoomBgMid = Color(0xFF0E2938);
  static const Color kRoomBgBottom = Color(0xFF060E18);
  static const Color kGlassDark = Color(0xFF101C2C);
  static const Color kGlassCard = Color(0xFF152538);
  static const Color kGoldBlackTop = Color(0xFF2B2014);
  static const Color kGoldBlackBottom = Color(0xFF120D08);
  static const Color kGoldBorder = Color(0xFFD49B42);
  static const Color kGoldBright = Color(0xFFFFD700);
  static const Color kMintLive = Color(0xFF26E6C8);
  static const int kMinWinSoundThreshold = 2000;

  late AgoraService _agoraService;
  final User? _currentUser = FirebaseAuth.instance.currentUser;
  final Random _random = Random();
  final AudioPlayer _audioPlayer = AudioPlayer();
  final AudioPlayer _musicPlayer = AudioPlayer();

  final StreamController<FullscreenGiftEvent> _fullscreenAnimStreamController =
      StreamController.broadcast();

  bool _isMuted = true;
  bool _isRoomVoiceOn = true;
  bool _allMicsClosed = false;
  String? _roomPassword;
  List<String> _roomAdmins = [];
  String _liveRoomTitle = "";
  String _roomHostUid = "";
  String _roomAnnouncement = "";
  String _hostProfileBio = "";
  String _equippedFrame = "default";
  String _equippedTheme = "";
  String _roomTheme = "";
  String _equippedEntryName = "";
  Set<int> _lockedSeats = {};
  Future<void> _comboDbQueue = Future.value();
  int _myVipLevel = 0;
  String _myDisplayName = "";
  String _myAvatarUrl = "";

  final List<String> _seatFrames = List.filled(30, 'default');
  final List<int> _seatVipLevels = List.filled(30, 0);
  final List<String> _seatAvatars = List.filled(30, '');
  final List<int> _seatLastUpdated = List.filled(30, 0);
  final List<int> _seatActiveEmoji = List.filled(30, 0);
  final List<Timer?> _seatEmojiTimers = List.filled(30, null);
  final Map<String, ImageProvider> _avatarCache = {};
  late AnimationController _seatEmojiAnimController;

  final GlobalKey _roomStackKey = GlobalKey();
  final GlobalKey _giftDockBtnKey = GlobalKey();
  final List<GlobalKey> _seatKeys = List.generate(30, (_) => GlobalKey());

  bool _isRoomOwnerAgent = false;
  int get _goldenSeatsCount => _isRoomOwnerAgent ? 6 : 3;

  Map<String, dynamic>? _pkData;
  Timer? _pkTickerTimer;
  int _pkSecondsLeft = 0;

  Map<String, dynamic>? _musicData;
  String _activeMusicKey = "";

Map<String, dynamic>? _activeRedPacket;
  String? _activeRedPacketId;
  bool _isClaimingPacket = false;
  Timer? _giftPlayingHideTimer;

  int? _mySeatIndex;
  bool _userExplicitlySeated = false;
  int _lastAdminRemovalTs = 0;
  final Set<String> _fetchingAvatarUids = {};
  int _totalSeats = 30;
  List<Map<String, dynamic>> _roomMembersList = [];
  late List<String?> _seats;
  late List<String?> _seatUids;
  late List<int> _seatNumericIds;
  late List<int> _seatGifts;
  late List<bool> _seatMutes;
  bool _isConnecting = true;
  bool _hasCleanedUp = false;
  bool _isMinimizing = false;
  bool _resumedFromMinimize = false;
  int _myAgoraUid = 0;
  int _myUid = 1753925;

  int _myCoins = 0;
  int _myPoints = 0;
  int _myWealthExp = 0;
  int get _myLevel =>
      (LevelThresholdHelper.calculateWealth(_myWealthExp)['level'] as int)
          .clamp(1, 99);

  String get _effectiveAnnouncement {
    if (_roomAnnouncement.trim().isNotEmpty) return _roomAnnouncement.trim();
    if (_hostProfileBio.trim().isNotEmpty) return _hostProfileBio.trim();
    return "Welcome to $_liveRoomTitle! Respect everyone, have fun, and enjoy the party 🎧";
  }

  StreamSubscription? _walletSubscription;
  StreamSubscription? _roomLiveSubscription;
  StreamSubscription? _eventsSubscription;
  StreamSubscription? _chatSubscription;
  StreamSubscription? _redPacketSubscription;
  Timer? _heartbeatTimer;
  Timer? _micMinutesTimer;
  Timer? _keepAliveTimer;

  final Set<String> _processedEventIds = {};
  final Set<String> _processedChatIds = {};
  bool _initialChatLoaded = false;
  bool _initialEventsLoaded = false;
  String _lastHandledBurstId = "";
  bool _initialBurstChecked = false;
  int _lastHandledEmojiTs = 0;
  bool _initialEmojiChecked = false;
  late final int _sessionStartMs;

  final List<CenterFlyingGift> _activeFlyingGifts = [];

  bool _showComboButton = false;
  int _comboCount = 0;
  Timer? _comboTimer;
  late AnimationController _comboRingController;
  late AnimationController _speakingWaveController;
  Map<String, dynamic>? _lastSentGiftConfig;

  String? _luckyWinToast;
  Timer? _luckyWinToastTimer;

  String? _entryBannerText;
  String _entryBannerLevel = "Lv.1";
  late AnimationController _entryMarqueeController;
  late Animation<Offset> _entryMarqueeAnimation;

  String? _transientMarqueeBanner;
  Timer? _transientMarqueeTimer;

  int _chatFilterIndex = 0;
  bool _isChatExpanded = false;

  final Set<int> _speakingSeatIndices = {};
  final List<int> _allowedSeatOptions = [6, 12, 20, 25, 30];

  final List<RoomChatMessage> _messages = [];
  final TextEditingController _chatController = TextEditingController();
  final ScrollController _chatScrollController = ScrollController();

  String get _effectiveUserName {
    if (_myDisplayName.isNotEmpty) return _myDisplayName;
    if (widget.userName.isNotEmpty) return widget.userName;
    return "User";
  }

  String get _resolvedUid {
    if (_currentUser != null) return _currentUser!.uid;
    if (widget.userUid.isNotEmpty && widget.userUid != "user_guest_id") {
      return widget.userUid;
    }
    return "guest_${widget.userNumericId}";
  }

  bool get _isRoomOwner {
    if (widget.roomId == 'room_$_resolvedUid') return true;
    if (_roomHostUid.isNotEmpty && _resolvedUid == _roomHostUid) return true;
    if (_roomHostUid.isEmpty &&
        widget.hostName.isNotEmpty &&
        _effectiveUserName == widget.hostName) {
      return true;
    }
    return false;
  }

  bool get _isHostUser => _isRoomOwner;

  bool get _isAdminUser {
    if (_isRoomOwner) return true;
    if (_roomAdmins.contains(_resolvedUid)) return true;
    if (_roomAdmins.contains(_effectiveUserName)) return true;
    return false;
  }

  ImageProvider? _resolveAvatarProvider(String? avatarUrl) {
    if (avatarUrl == null || avatarUrl.isEmpty) return null;
    final String cacheKey = "${avatarUrl.length}_${avatarUrl.hashCode}";
    final cached = _avatarCache[cacheKey];
    if (cached != null) return cached;

    if (avatarUrl.startsWith('data:image')) {
      try {
        final int commaIdx = avatarUrl.indexOf(',');
        if (commaIdx != -1) {
          final Uint8List bytes =
              base64Decode(avatarUrl.substring(commaIdx + 1));
          final provider = MemoryImage(bytes);
          _avatarCache[cacheKey] = provider;
          return provider;
        }
      } catch (_) {
        return null;
      }
    }
    if (avatarUrl.startsWith('http')) {
      final provider = NetworkImage(avatarUrl);
      _avatarCache[cacheKey] = provider;
      return provider;
    }
    return null;
  }

String _toGiftImageAsset(String path) {
    if (path.isEmpty) return "";
    if (path.toLowerCase().endsWith('.mp4')) {
      return path
          .replaceFirst('assets/svga/', 'assets/images/')
          .replaceAll('.mp4', '.jpg');
    }
    return path;
  }

  Future<void> _setScreenWakeLock(bool enable) async {
    try {
      await const MethodChannel('flutter.baseflow.com/wakelock')
          .invokeMethod('toggle', {'enable': enable});
    } catch (_) {}
    try {
      await const MethodChannel('wakelock_plus')
          .invokeMethod('toggle', {'enable': enable});
    } catch (_) {}

    if (enable) {
      _keepAliveTimer?.cancel();
      _keepAliveTimer = Timer.periodic(const Duration(seconds: 25), (_) async {
        if (!mounted) {
          _keepAliveTimer?.cancel();
          return;
        }
        if (_mySeatIndex == null) {
          _keepAliveTimer?.cancel();
          return;
        }
        try {
          await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        } catch (_) {}
        try {
          await const MethodChannel('flutter.baseflow.com/wakelock')
              .invokeMethod('toggle', {'enable': true});
        } catch (_) {}
      });
    } else {
      _keepAliveTimer?.cancel();
      _keepAliveTimer = null;
    }
  }

  void _onAgoraChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _liveRoomTitle = widget.roomTitle;
    _myDisplayName = widget.userName;
    _sessionStartMs = DateTime.now().millisecondsSinceEpoch;
    _seats = List.filled(30, null);
    _seatUids = List.filled(30, null);
    _seatNumericIds = List.filled(30, 0);
    _seatGifts = List.filled(30, 0);
    _seatMutes = List.filled(30, false);

    final mgr = RoomSessionManager.instance;
    if (mgr.hasActiveRoom &&
        mgr.roomId == widget.roomId &&
        mgr.activeEngine is AgoraService) {
      _agoraService = mgr.activeEngine as AgoraService;
      _isMuted = mgr.isMuted;
      _mySeatIndex = mgr.seatedIndex;
      _userExplicitlySeated = mgr.seatedIndex != null;
      _isConnecting = false;
      _resumedFromMinimize = true;
      mgr.clearSessionOnly();
      if (_mySeatIndex != null) {
        _setScreenWakeLock(true);
        if (!_isMuted) {
          _startMicMinutesTracking();
        }
      }
    } else {
      if (mgr.hasActiveRoom) {
        mgr.closeMinimizedRoom();
      }
      _agoraService = AgoraService();
    }

    _agoraService.addListener(_onAgoraChanged);

    _speakingWaveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();

    _seatEmojiAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    )..repeat(reverse: true);

    _comboRingController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    );

    _entryMarqueeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 6200),
    );
    _entryMarqueeAnimation = Tween(
      begin: const Offset(1.3, 0.0),
      end: const Offset(-1.3, 0.0),
    ).animate(CurvedAnimation(
      parent: _entryMarqueeController,
      curve: Curves.easeInOut,
    ));

    _entryMarqueeController.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _entryBannerText = null);
      }
    });

    if (!_resumedFromMinimize) {
      _clearMyPreviousSeatOnFreshEnter();
    }
    _fetchHostProfileAnnouncement();
    _startPkCountdownTicker();
    _initWalletAndProfileSync();
    _initRoomLiveSync();
    _initRedPacketSync();
    _startSeatHeartbeat();
    _setupAgora();
    appOnlineNotifier.addListener(_onNetworkStateChanged);
    if (!_resumedFromMinimize) {
      _announceEntry();
    }
  }

  void _onNetworkStateChanged() {
    if (!appOnlineNotifier.value && mounted && !_hasCleanedUp) {
      _cleanupAndLeave();
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    }
  }

  void _startMicMinutesTracking() {
    if (_micMinutesTimer != null && _micMinutesTimer!.isActive) return;
    _micMinutesTimer =
        Timer.periodic(const Duration(minutes: 1), (timer) async {
      if (_hasCleanedUp) return;
      if (_mySeatIndex == null) return;
      if (_isMuted) return;

      final String uid = _resolvedUid;
      if (uid.isEmpty || uid.startsWith('guest_')) return;

try {
        final userRef = FirebaseFirestore.instance.collection('users').doc(uid);
        final hostRef = FirebaseFirestore.instance.collection('hosts').doc(uid);
        final snap = await userRef.get();
        final data = snap.data() ?? <String, dynamic>{};

        final cycleNow = DateTime.now().toUtc().add(const Duration(hours: 6));
        final String todayKey =
            "${cycleNow.year}-${cycleNow.month.toString().padLeft(2, '0')}-${cycleNow.day.toString().padLeft(2, '0')}";

        final String storedKey =
            (data['micDateKey'] ?? data['lastMicDate'] ?? '').toString();

        if (storedKey != todayKey) {
          final int crownInit = _mySeatIndex == 0 ? 1 : 0;
          await userRef.set({
            'micDateKey': todayKey,
            'lastMicDate': todayKey,
            'todayMicMinutes': 1,
            'todayCrownMinutes': crownInit,
          }, SetOptions(merge: true));

          await hostRef.set({
            'micDateKey': todayKey,
            'liveDurationMinutesToday': 1,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        } else {
          final Map<String, dynamic> incData = {
            'micDateKey': todayKey,
            'lastMicDate': todayKey,
            'todayMicMinutes': FieldValue.increment(1),
          };
          if (_mySeatIndex == 0) {
            incData['todayCrownMinutes'] = FieldValue.increment(1);
          }
          await userRef.set(incData, SetOptions(merge: true));

          await hostRef.set({
            'micDateKey': todayKey,
            'liveDurationMinutesToday': FieldValue.increment(1),
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        }
      } catch (_) {}
    });
  }

  void _stopMicMinutesTracking() {
    _micMinutesTimer?.cancel();
    _micMinutesTimer = null;
  }

  Future<void> _clearMyPreviousSeatOnFreshEnter() async {
    final String uid = _resolvedUid;
    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    const int kSeatTimeoutMs = 40000;
    try {
      final roomRef =
          FirebaseFirestore.instance.collection('rooms').doc(widget.roomId);
      final snap = await roomRef.get();
      if (!snap.exists || snap.data() == null) return;
      final data = snap.data()!;
      final Map<String, dynamic> removals = {};

      if (data['activeSeats'] is Map) {
        (data['activeSeats'] as Map).forEach((k, v) {
          if (v is Map) {
            final String kStr = k.toString();
            final String seatUid = (v['uid'] ?? '').toString();
            final int upd = (v['updatedAt'] as num?)?.toInt() ?? 0;
            final bool isExpired = upd == 0 || (nowMs - upd) > kSeatTimeoutMs;
            final bool isMyOldSeat = uid.isNotEmpty && seatUid == uid;

            if (isExpired || isMyOldSeat) {
              if (kStr == '0' && _isRoomOwner && !isExpired) return;
              removals['activeSeats.$kStr'] = FieldValue.delete();
              removals['seatGifts.$kStr'] = 0;
            }
          }
        });
      }

      if (data['onlineUsers'] is Map) {
        (data['onlineUsers'] as Map).forEach((k, v) {
          if (v is Map) {
            final String uKey = k.toString();
            final int upd = (v['updatedAt'] as num?)?.toInt() ?? 0;
            if (upd == 0 || (nowMs - upd) > kSeatTimeoutMs) {
              removals['onlineUsers.$uKey'] = FieldValue.delete();
            }
          }
        });
      }

      if (removals.isNotEmpty) {
        await roomRef.update(removals);
      }
    } catch (_) {}
  }

  Future<void> _fetchHostProfileAnnouncement() async {
    String targetHostUid = _roomHostUid;
    if (targetHostUid.isEmpty && widget.roomId.startsWith('room_')) {
      targetHostUid = widget.roomId.substring(5);
    }
    if (targetHostUid.isEmpty || targetHostUid.startsWith('guest_')) return;

    try {
      final uSnap = await FirebaseFirestore.instance
          .collection('users')
          .doc(targetHostUid)
          .get();
      if (!uSnap.exists || uSnap.data() == null || !mounted) return;
      final d = uSnap.data()!;
      final String bioText = (d['roomAnnouncement'] ??
              d['announcement'] ??
              d['bio'] ??
              '')
          .toString()
          .trim();
      if (bioText.isNotEmpty) {
        setState(() {
          _hostProfileBio = bioText;
        });
        if (_isRoomOwner && _roomAnnouncement.isEmpty) {
          FirebaseFirestore.instance
              .collection('rooms')
              .doc(widget.roomId)
              .set({'announcement': bioText}, SetOptions(merge: true))
              .catchError((_) {});
        }
      }
    } catch (_) {}
  }

  void _pushWinnerToMarquee(String text) {
    if (!mounted) return;
    _transientMarqueeTimer?.cancel();
    _giftPlayingHideTimer?.cancel();
    setState(() {
      _transientMarqueeBanner = text;
    });
    _transientMarqueeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) {
        setState(() {
          _transientMarqueeBanner = null;
        });
      }
    });
  }

  Future<void> _announceEntry() async {
    String joinName = _effectiveUserName;
    int joinWealth = _myWealthExp;
    String entryRide = _equippedEntryName;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(_resolvedUid)
          .get();
      if (snap.exists && snap.data() != null) {
        final d = snap.data()!;
        final String dbName =
            (d['name'] ?? d['nickname'] ?? '').toString().trim();
        if (dbName.isNotEmpty) {
          joinName = dbName;
          if (mounted) {
            setState(() {
              _myDisplayName = dbName;
            });
          }
        }
        joinWealth = (d['wealthExp'] as num?)?.toInt() ?? joinWealth;
        final String dbRide = (d['equippedEntryName'] ?? '').toString().trim();
        if (dbRide.isNotEmpty) {
          entryRide = dbRide;
          if (mounted) {
            setState(() => _equippedEntryName = dbRide);
          }
        }
      }
    } catch (_) {}

    final int calcLv =
        (LevelThresholdHelper.calculateWealth(joinWealth)['level'] as int)
            .clamp(1, 99);
    final String lvTag = "Lv.$calcLv";
    final String displayJoin =
        entryRide.isNotEmpty ? "$joinName driving $entryRide 🏎️" : joinName;
    _triggerEntryNotice(displayJoin, levelTag: lvTag);

    _addChatMessage(RoomChatMessage(
      id: "${DateTime.now().microsecondsSinceEpoch}_join",
      sender: "System",
      message: "$lvTag $joinName joined",
      isSystem: true,
    ));

    FirebaseFirestore.instance
        .collection('rooms')
        .doc(widget.roomId)
        .collection('messages')
        .add({
      'sender': 'System',
      'senderUid': _resolvedUid,
      'message': '$lvTag $joinName joined',
      'isSystem': true,
      'isJoinEvent': true,
      'joinUserName': joinName,
      'joinLevel': lvTag,
      'ts': DateTime.now().millisecondsSinceEpoch,
    }).catchError((_) {});
  }

void _triggerEntryNotice(String name, {String levelTag = "Lv.1"}) {
    if (!mounted) return;
    setState(() {
      _entryBannerLevel = levelTag;
      _entryBannerText = "$name Joined";
    });
    _pushWinnerToMarquee("👋 [$levelTag] $name entered the room!");
    _entryMarqueeController.reset();
    _entryMarqueeController.forward();
  }

  bool _isGiftPlayingNow = false;

  void _markGiftActiveTemporarily() {
    if (!mounted) return;
    _giftPlayingHideTimer?.cancel();
    if (!_isGiftPlayingNow) {
      setState(() => _isGiftPlayingNow = true);
    }
    _giftPlayingHideTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) {
        setState(() => _isGiftPlayingNow = false);
      }
    });
  }

  void _showCompactWinBadge(int wonCoins, {String winnerName = ""}) {
    if (wonCoins < 1000) return;
    if (!mounted) return;
    final String who = winnerName.isNotEmpty ? winnerName : _effectiveUserName;
    _luckyWinToastTimer?.cancel();
    setState(() {
      _luckyWinToast = "🏆 $who WON +$wonCoins COINS!";
    });
    _luckyWinToastTimer = Timer(const Duration(milliseconds: 2800), () {
      if (mounted) setState(() => _luckyWinToast = null);
    });
  }

  Future<void> _playLuckyCoinSound() async {
    try {
      final AudioPlayer player = AudioPlayer();
      await player.setPlayerMode(PlayerMode.mediaPlayer);
      await player.setVolume(1.0);
      try {
        await player.play(AssetSource('sounds/Five_win.mp3'));
      } catch (_) {
        await player.play(AssetSource('sounds/five_win.mp3'));
      }
      await player.setVolume(1.0);
      player.onPlayerComplete.listen((_) {
        player.dispose();
      });
    } catch (_) {}
  }

  void _postGiftToChat(String senderName, String giftDisplayText, String icon) {
    final String msgText = "🎉 $senderName sent $giftDisplayText! $icon";
    _pushWinnerToMarquee(msgText);
    _addChatMessage(RoomChatMessage(
      id: "${DateTime.now().microsecondsSinceEpoch}_${_random.nextInt(999)}",
      sender: "System",
      message: msgText,
      isSystem: true,
    ));

    FirebaseFirestore.instance
        .collection('rooms')
        .doc(widget.roomId)
        .collection('messages')
        .add({
      'sender': 'System',
      'senderUid': _resolvedUid,
      'message': msgText,
      'isSystem': true,
      'ts': DateTime.now().millisecondsSinceEpoch,
    }).catchError((_) {});
  }

  void _ensureSpeakerLoud() {
    try {
      final eng = (_agoraService as dynamic).engine;
      eng?.setDefaultAudioRouteToSpeakerphone(true);
      eng?.setEnableSpeakerphone(true);
      eng?.adjustPlaybackSignalVolume(100);
    } catch (_) {}
  }

  void _startPkCountdownTicker() {
    _pkTickerTimer?.cancel();
    _pkTickerTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!mounted) return;
      if (_pkData != null && _pkData!['active'] == true) {
        final int endMs = (_pkData!['endTimeMs'] as num?)?.toInt() ?? 0;
        final int diffSec =
            ((endMs - DateTime.now().millisecondsSinceEpoch) / 1000).ceil();
        if (diffSec <= 0) {
          setState(() => _pkSecondsLeft = 0);
          if (_isAdminUser) {
            final int rScore = (_pkData!['redScore'] as num?)?.toInt() ?? 0;
            final int bScore = (_pkData!['blueScore'] as num?)?.toInt() ?? 0;
            String winMsg = "PK Ended in a Draw! 🤝";
            if (rScore > bScore) {
              winMsg =
                  "🏆 ${_pkData!['redName'] ?? 'Red Team'} won the PK Battle ($rScore vs $bScore)!";
            } else if (bScore > rScore) {
              winMsg =
                  "🏆 ${_pkData!['blueName'] ?? 'Blue Team'} won the PK Battle ($bScore vs $rScore)!";
            }
            await FirebaseFirestore.instance
                .collection('rooms')
                .doc(widget.roomId)
                .set({
              'pkBattle': {'active': false},
            }, SetOptions(merge: true)).catchError((_) {});

            await FirebaseFirestore.instance
                .collection('rooms')
                .doc(widget.roomId)
                .collection('messages')
                .add({
              'sender': 'System',
              'senderUid': _resolvedUid,
              'message': winMsg,
              'isSystem': true,
              'ts': DateTime.now().millisecondsSinceEpoch,
            }).catchError((_) {});
          }
        } else {
          setState(() => _pkSecondsLeft = diffSec);
        }
      }
    });
  }

void _initWalletAndProfileSync() {
    _walletSubscription = FirebaseFirestore.instance
        .collection('users')
        .doc(_resolvedUid)
        .snapshots()
        .listen((snapshot) {
      if (snapshot.exists && snapshot.data() != null && mounted) {
        final data = snapshot.data()!;
        bool amAgent = false;
        if (data['isAgent'] == true) amAgent = true;
        if (data['role'] == 'agent') amAgent = true;
        if (data['isAgency'] == true) amAgent = true;

        final String profileName =
            (data['name'] ?? data['nickname'] ?? '').toString().trim();
        final String profileAvatar =
            (data['avatarUrl'] ?? data['photoURL'] ?? '').toString().trim();

        setState(() {
          _myCoins = (data['coins'] as num?)?.toInt() ?? 0;
          _myPoints = (data['points'] as num?)?.toInt() ?? 0;
          _myWealthExp = (data['wealthExp'] as num?)?.toInt() ?? 0;
          if (profileName.isNotEmpty) {
            _myDisplayName = profileName;
          }
          if (profileAvatar.isNotEmpty) {
            _myAvatarUrl = profileAvatar;
          }
          if (_isRoomOwner) {
            final String pBio = (data['roomAnnouncement'] ??
                    data['announcement'] ??
                    data['bio'] ??
                    '')
                .toString()
                .trim();
            if (pBio.isNotEmpty) {
              _hostProfileBio = pBio;
            }
          }
          final frame = (data['equippedFrame'] ?? 'default').toString();
          final String themeId = (data['equippedTheme'] ?? '').toString();
          final String entryName = (data['equippedEntryName'] ?? '').toString();
          final int rawVip = (data['vipLevel'] as num?)?.toInt() ?? 0;
          final int activeFrameLvl =
              (data['activeVipFrameLevel'] as num?)?.toInt() ?? rawVip;
          final Timestamp? vipExp = data['vipExpiresAt'] as Timestamp?;
          bool vipActive = false;
          if (rawVip > 0) {
            if (vipExp == null || vipExp.toDate().isAfter(DateTime.now())) {
              vipActive = true;
            }
          }
          final int effectiveVip = vipActive ? activeFrameLvl : 0;

          _equippedFrame = frame;
          _equippedTheme = themeId;
          _equippedEntryName = entryName;
          _myVipLevel = effectiveVip;
          if (_mySeatIndex != null) {
            _seats[_mySeatIndex!] = _effectiveUserName;
            _seatFrames[_mySeatIndex!] = frame;
            _seatVipLevels[_mySeatIndex!] = effectiveVip;
            if (_myAvatarUrl.isNotEmpty) {
              _seatAvatars[_mySeatIndex!] = _myAvatarUrl;
            }
          }
          if (_isRoomOwner) {
            _isRoomOwnerAgent = amAgent;
          }
        });
        if (_isRoomOwner) {
          FirebaseFirestore.instance
              .collection('rooms')
              .doc(widget.roomId)
              .set({
            'hostUid': _resolvedUid,
            'hostName': _effectiveUserName,
            'isAgentHost': amAgent,
            'goldenSeatCount': amAgent ? 6 : 3,
            if (_equippedTheme.isNotEmpty) 'roomTheme': _equippedTheme,
          }, SetOptions(merge: true)).catchError((_) {});
        }
      }
    });
  }

  void _initRedPacketSync() {
    _redPacketSubscription = FirebaseFirestore.instance
        .collection('rooms')
        .doc(widget.roomId)
        .collection('red_packets')
        .orderBy('createdAt', descending: true)
        .limit(5)
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      Map<String, dynamic>? foundPacket;
      String? foundId;

      for (final doc in snap.docs) {
        final d = doc.data();
        final int rem = (d['remainingCount'] as num?)?.toInt() ?? 0;
        final List claimed = (d['claimedBy'] as List?) ?? [];
        if (rem > 0 && !claimed.contains(_resolvedUid)) {
          foundPacket = d;
          foundId = doc.id;
          break;
        }
      }

      setState(() {
        _activeRedPacket = foundPacket;
        _activeRedPacketId = foundId;
      });
    });
  }

  Future<void> _claimRedPacket() async {
    if (_isClaimingPacket) return;
    if (_activeRedPacketId == null) return;
    _isClaimingPacket = true;

    final packetRef = FirebaseFirestore.instance
        .collection('rooms')
        .doc(widget.roomId)
        .collection('red_packets')
        .doc(_activeRedPacketId!);

    int wonAmount = 0;
    String senderName = "User";

    try {
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(packetRef);
        if (!snap.exists || snap.data() == null) return;
        final data = snap.data()!;
        final int remCount = (data['remainingCount'] as num?)?.toInt() ?? 0;
        final int remCoins = (data['remainingCoins'] as num?)?.toInt() ?? 0;
        final List claimed = List.from((data['claimedBy'] as List?) ?? []);
        senderName = (data['senderName'] ?? 'User').toString();

        if (remCount <= 0) return;
        if (remCoins <= 0) return;
        if (claimed.contains(_resolvedUid)) return;

if (remCount == 1) {
          wonAmount = remCoins;
        } else {
          final int maxGrab = max(1, ((remCoins / remCount) * 2).floor());
          wonAmount =
              min(remCoins - (remCount - 1), _random.nextInt(maxGrab) + 1);
        }

        claimed.add(_resolvedUid);
        tx.update(packetRef, {
          'remainingCount': remCount - 1,
          'remainingCoins': remCoins - wonAmount,
          'claimedBy': claimed,
        });
      });

      if (wonAmount > 0) {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(_resolvedUid)
            .set({
          'coins': FieldValue.increment(wonAmount),
        }, SetOptions(merge: true));

        _luckyWinToastTimer?.cancel();
        if (mounted) {
          setState(() {
            _luckyWinToast = "+$wonAmount Coins Grabbed!";
          });
          _luckyWinToastTimer = Timer(const Duration(seconds: 2), () {
            if (mounted) setState(() => _luckyWinToast = null);
          });
        }

        await FirebaseFirestore.instance
            .collection('rooms')
            .doc(widget.roomId)
            .collection('messages')
            .add({
          'sender': 'System',
          'senderUid': _resolvedUid,
          'message':
              "🧧 $_effectiveUserName grabbed $wonAmount coins from $senderName's Red Packet!",
          'isSystem': true,
          'ts': DateTime.now().millisecondsSinceEpoch,
        });
      }
    } catch (_) {}

    _isClaimingPacket = false;
  }

  Future<void> _syncMusicPlayback(Map<String, dynamic>? music) async {
    if (music == null || music['isPlaying'] != true) {
      if (_activeMusicKey.isNotEmpty) {
        _activeMusicKey = "";
        try {
          await _musicPlayer.stop();
        } catch (_) {}
      }
      return;
    }

    final String title = (music['trackTitle'] ?? '').toString();
    final String asset = (music['trackAsset'] ?? '').toString();
    final String url = (music['trackUrl'] ?? '').toString();
    final double vol = _isRoomVoiceOn
        ? ((music['volume'] as num?)?.toDouble() ?? 0.6).clamp(0.0, 1.0)
        : 0.0;
    final String key = "$title|$asset|$url";

    try {
      await _musicPlayer.setVolume(vol);
      if (_activeMusicKey != key) {
        _activeMusicKey = key;
        await _musicPlayer.stop();
        await _musicPlayer.setReleaseMode(ReleaseMode.loop);
        if (asset.isNotEmpty) {
          await _musicPlayer.play(AssetSource(asset));
        } else if (url.isNotEmpty) {
          await _musicPlayer.play(UrlSource(url));
        }
      }
    } catch (_) {}
  }

  void _ensureSeatAvatarLoaded(int seatIdx, String uid) {
    if (uid.isEmpty || uid.startsWith('guest_')) return;
    if (_seatAvatars[seatIdx].isNotEmpty) return;
    if (_fetchingAvatarUids.contains(uid)) return;
    _fetchingAvatarUids.add(uid);
    FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .get()
        .then((snap) {
      if (!mounted || !snap.exists || snap.data() == null) return;
      final d = snap.data()!;
      final String av =
          (d['avatarUrl'] ?? d['photoURL'] ?? '').toString().trim();
      final int vip = (d['vipLevel'] as num?)?.toInt() ?? 0;
      setState(() {
        for (int i = 0; i < 30; i++) {
          if (_seatUids[i] == uid) {
            if (av.isNotEmpty) _seatAvatars[i] = av;
            if (vip > 0 && _seatVipLevels[i] == 0) _seatVipLevels[i] = vip;
          }
        }
      });
    }).catchError((_) {});
  }

  Map<String, dynamic> _buildMySeatPayload() {
    final Map<String, dynamic> seatPayload = {
      'uid': _resolvedUid,
      'name': _effectiveUserName,
      'numericId': _myAgoraUid > 0 ? _myAgoraUid : widget.userNumericId,
      'isMuted': _isMuted,
      'frame': _equippedFrame,
      'vipLevel': _myVipLevel,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    };
    if (_myAvatarUrl.isNotEmpty && _myAvatarUrl.startsWith('http')) {
      seatPayload['avatar'] = _myAvatarUrl;
    }
    return seatPayload;
  }

  Map<String, dynamic> _buildMyPresencePayload() {
    final int activeNumId =
        _myAgoraUid > 0 ? _myAgoraUid : widget.userNumericId;
    final Map<String, dynamic> payload = {
      'uid': _resolvedUid,
      'name': _effectiveUserName,
      'numericId': activeNumId,
      'vipLevel': _myVipLevel,
      'level': _myLevel,
      'seatIndex': _mySeatIndex ?? -1,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    };
    if (_myAvatarUrl.isNotEmpty && _myAvatarUrl.startsWith('http')) {
      payload['avatar'] = _myAvatarUrl;
    }
    return payload;
  }

  void _syncMyRoomPresence() {
    if (_hasCleanedUp) return;
    FirebaseFirestore.instance.collection('rooms').doc(widget.roomId).set({
      'onlineUsers': {'$_resolvedUid': _buildMyPresencePayload()},
    }, SetOptions(merge: true)).catchError((_) {});
  }

  void _startSeatHeartbeat() {
    _syncMyRoomPresence();
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 12), (_) async {
      if (_hasCleanedUp) return;
      if (_isMinimizing) return;
      if (!mounted) return;

      final int nowMs = DateTime.now().millisecondsSinceEpoch;
      const int kSeatTimeoutMs = 40000;
      final roomRef =
          FirebaseFirestore.instance.collection('rooms').doc(widget.roomId);

      final Map<String, dynamic> updates = {
        'onlineUsers.$_resolvedUid': _buildMyPresencePayload(),
      };

      if (_mySeatIndex != null) {
        final idx = _mySeatIndex!;
        updates['activeSeats.$idx'] = _buildMySeatPayload();
      }

      // Sweep any ghost seats or offline users whose heartbeat stopped (>40s)
      for (int i = 0; i < 30; i++) {
        if (i == _mySeatIndex) continue;
        final String? sUid = _seatUids[i];
        if (sUid != null && sUid.isNotEmpty) {
          final int lastSeen = _seatLastUpdated[i];
          if (lastSeen > 0 && (nowMs - lastSeen) > kSeatTimeoutMs) {
            updates['activeSeats.$i'] = FieldValue.delete();
            updates['seatGifts.$i'] = 0;
            updates['onlineUsers.$sUid'] = FieldValue.delete();
          }
        }
      }

      roomRef.update(updates).catchError((_) {
        roomRef.set({
          'onlineUsers': {'$_resolvedUid': _buildMyPresencePayload()},
          if (_mySeatIndex != null)
            'activeSeats': {'${_mySeatIndex!}': _buildMySeatPayload()},
        }, SetOptions(merge: true)).catchError((_) {});
      });
    });
  }

  void _initRoomLiveSync() {
    final roomRef =
        FirebaseFirestore.instance.collection('rooms').doc(widget.roomId);

    _roomLiveSubscription = roomRef.snapshots().listen((snapshot) async {
      if (!mounted) return;
      if (_hasCleanedUp) return;

      final Map<String, dynamic> activeMap = {};

if (snapshot.exists && snapshot.data() != null) {
        final data = snapshot.data()!;

        final List<String> kicked =
            (data['kickedUsers'] as List?)?.map((e) => e.toString()).toList() ??
                [];
        if (kicked.contains(_resolvedUid) && !_isRoomOwner) {
          _cleanupAndLeave();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text("You were removed from this room.")),
            );
            Navigator.of(context).pop();
          }
          return;
        }

        final String updatedTitle =
            (data['roomTitle'] ?? data['title'] ?? '').toString();
        final String hostUidDoc = (data['hostUid'] ?? '').toString();
        final String announcementText =
            (data['announcement'] ?? '').toString();
        final bool allClosed = data['allMicsClosed'] == true;
        bool agentHost = false;
        if (data['isAgentHost'] == true) agentHost = true;
        if ((data['goldenSeatCount'] as num?)?.toInt() == 6) agentHost = true;

        final int? savedTotalSeats = (data['totalSeats'] as num?)?.toInt();
        final int resolvedTotalSeats =
            (savedTotalSeats != null && _allowedSeatOptions.contains(savedTotalSeats))
                ? savedTotalSeats
                : _totalSeats;

        final String? pass = data['password']?.toString();
        final String rTheme = (data['roomTheme'] ?? '').toString();
        final Set<int> parsedLocked = {};
        if (data['lockedSeats'] is Iterable) {
          for (final item in (data['lockedSeats'] as Iterable)) {
            final int? idx = (item as num?)?.toInt();
            if (idx != null) parsedLocked.add(idx);
          }
        }
        final List<String> admins =
            (data['admins'] as List?)?.map((e) => e.toString()).toList() ?? [];
        final Map<String, dynamic>? pk = data['pkBattle'] is Map
            ? Map<String, dynamic>.from(data['pkBattle'])
            : null;
        final Map<String, dynamic>? music = data['musicState'] is Map
            ? Map<String, dynamic>.from(data['musicState'])
            : null;

        final Map<String, int> persistedSeatGifts = {};
        if (data['seatGifts'] is Map) {
          (data['seatGifts'] as Map).forEach((k, v) {
            persistedSeatGifts[k.toString()] = (v as num?)?.toInt() ?? 0;
          });
        }

        unawaited(_syncMusicPlayback(music));

        if (data['lastSeatEmoji'] is Map) {
          final em = data['lastSeatEmoji'] as Map;
          final int eSeat = (em['seatIndex'] as num?)?.toInt() ?? -1;
          final int eNum = (em['emoji'] as num?)?.toInt() ?? 0;
          final String eUid = (em['uid'] ?? '').toString();
          final int eTs = (em['ts'] as num?)?.toInt() ?? 0;
          if (!_initialEmojiChecked) {
            _initialEmojiChecked = true;
            _lastHandledEmojiTs = eTs;
          } else if (eTs > _lastHandledEmojiTs && eUid != _resolvedUid) {
            _lastHandledEmojiTs = eTs;
            _triggerSeatEmoji(eSeat, eNum);
          }
        } else {
          _initialEmojiChecked = true;
        }

        if (data['lastGiftBurst'] is Map) {
          final burst = Map<String, dynamic>.from(data['lastGiftBurst'] as Map);
          final String burstId = (burst['burstId'] ?? '').toString();
          final String bSender = (burst['senderId'] ?? '').toString();
          if (!_initialBurstChecked) {
            _initialBurstChecked = true;
            if (burstId.isNotEmpty) {
              _lastHandledBurstId = burstId;
              _processedEventIds.add(burstId);
            }
          } else if (burstId.isNotEmpty &&
              !_processedEventIds.contains(burstId) &&
              burstId != _lastHandledBurstId &&
              bSender != _resolvedUid) {
            _lastHandledBurstId = burstId;
            _processedEventIds.add(burstId);
            _handleIncomingGiftPayload(burst);
          }
        } else {
          _initialBurstChecked = true;
        }

        if (data['lastSeatRemoval'] is Map) {
          final rem = data['lastSeatRemoval'] as Map;
          final String remUid = (rem['uid'] ?? '').toString();
          final int remTs = (rem['ts'] as num?)?.toInt() ?? 0;
          if (remUid == _resolvedUid &&
              remTs > _lastAdminRemovalTs &&
              remTs >= _sessionStartMs) {
            _lastAdminRemovalTs = remTs;
            _userExplicitlySeated = false;
            if (_mySeatIndex != null) {
              final int kickedIdx = _mySeatIndex!;
              _mySeatIndex = null;
              _isMuted = true;
              _seats[kickedIdx] = null;
              _seatUids[kickedIdx] = null;
              _seatNumericIds[kickedIdx] = 0;
              _seatMutes[kickedIdx] = false;
              _seatAvatars[kickedIdx] = '';
              _speakingSeatIndices.remove(kickedIdx);
              _setScreenWakeLock(false);
              _stopMicMinutesTracking();
              _agoraService.switchRole(isSpeaker: false);
            }
          }
        }

        // Real-time Active Seats: Auto-evict ghost seats inactive >40s & enforce 1 seat per user
        final Map<String, dynamic> duplicateCleanup = {};
        final Map<String, String> bestKeyForUid = {};
        final Map<String, int> bestTsForUid = {};

        final int checkNowMs = DateTime.now().millisecondsSinceEpoch;
        const int kSeatTimeoutMs = 40000;
        if (data['activeSeats'] is Map) {
          final raw = data['activeSeats'] as Map;
          raw.forEach((key, value) {
            if (value is Map) {
              final String kStr = key.toString();
              final String uid = (value['uid'] ?? '').toString();
              final int upd = (value['updatedAt'] as num?)?.toInt() ?? 0;
              if (uid.isEmpty || upd == 0 || (checkNowMs - upd) > kSeatTimeoutMs) {
                duplicateCleanup['activeSeats.$kStr'] = FieldValue.delete();
                duplicateCleanup['seatGifts.$kStr'] = 0;
                return;
              }
              if (uid.isNotEmpty) {
                if (uid == _resolvedUid && !_userExplicitlySeated) {
                  if (kStr == '0' && _isRoomOwner) {
                    _userExplicitlySeated = true;
                    _mySeatIndex = 0;
                  } else {
                    duplicateCleanup['activeSeats.$kStr'] = FieldValue.delete();
                    duplicateCleanup['seatGifts.$kStr'] = 0;
                    return;
                  }
                }

                if (uid == _resolvedUid &&
                    _userExplicitlySeated &&
                    _mySeatIndex != null) {
                  if (kStr == '${_mySeatIndex!}') {
                    bestKeyForUid[uid] = kStr;
                    bestTsForUid[uid] = upd + 999999999;
                  } else if (!bestKeyForUid.containsKey(uid)) {
                    bestKeyForUid[uid] = kStr;
                    bestTsForUid[uid] = upd;
                  }
                } else {
                  final int prevTs = bestTsForUid[uid] ?? -1;
                  if (upd >= prevTs) {
                    bestKeyForUid[uid] = kStr;
                    bestTsForUid[uid] = upd;
                  }
                }
              }
            }
          });

          raw.forEach((key, value) {
            if (value is Map) {
              final String kStr = key.toString();
              final String uid = (value['uid'] ?? '').toString();
              if (uid.isNotEmpty && bestKeyForUid.containsKey(uid)) {
                if (bestKeyForUid[uid] == kStr) {
                  activeMap[kStr] = value;
                } else {
                  duplicateCleanup['activeSeats.$kStr'] = FieldValue.delete();
                }
              }
            }
          });
        }

        if (duplicateCleanup.isNotEmpty) {
          roomRef.update(duplicateCleanup).catchError((_) {});
        }

        final int nowMs = DateTime.now().millisecondsSinceEpoch;
        final Map<String, Map<String, dynamic>> membersByUid = {};
        if (data['onlineUsers'] is Map) {
          (data['onlineUsers'] as Map).forEach((k, v) {
            if (v is Map) {
              final String rawKey = k.toString();
              final String uKey = (v['uid'] ?? k).toString();
              final int upd = (v['updatedAt'] as num?)?.toInt() ?? 0;
              if (uKey.isNotEmpty && (nowMs - upd) < 40000) {
                membersByUid[uKey] = Map<String, dynamic>.from(v);
              } else if (rawKey.isNotEmpty) {
                duplicateCleanup['onlineUsers.$rawKey'] = FieldValue.delete();
              }
            }
          });
        }
        membersByUid[_resolvedUid] = _buildMyPresencePayload();
        activeMap.forEach((seatKey, seatVal) {
          if (seatVal is Map) {
            final String sUid = (seatVal['uid'] ?? '').toString();
            final int sIdx = int.tryParse(seatKey) ?? -1;
            if (sUid.isNotEmpty) {
              final existing = membersByUid[sUid] ?? <String, dynamic>{};
              membersByUid[sUid] = {
                ...existing,
                'uid': sUid,
                'name': (seatVal['name'] ?? existing['name'] ?? 'User').toString(),
                'numericId': (seatVal['numericId'] as num?)?.toInt() ??
                    (existing['numericId'] as num?)?.toInt() ??
                    0,
                'vipLevel': (seatVal['vipLevel'] as num?)?.toInt() ??
                    (existing['vipLevel'] as num?)?.toInt() ??
                    0,
                'avatar': (seatVal['avatar'] ?? existing['avatar'] ?? '').toString(),
                'seatIndex': sIdx,
              };
            }
          }
        });

        final List<Map<String, dynamic>> sortedMembers = membersByUid.values.toList()
          ..sort((a, b) {
            final int sa = (a['seatIndex'] as num?)?.toInt() ?? -1;
            final int sb = (b['seatIndex'] as num?)?.toInt() ?? -1;
            if (sa >= 0 && sb < 0) return -1;
            if (sa < 0 && sb >= 0) return 1;
            if (sa >= 0 && sb >= 0) return sa.compareTo(sb);
            return 0;
          });

        if (!mounted) return;
        setState(() {
          _totalSeats = resolvedTotalSeats;
          _roomMembersList = sortedMembers;
          if (updatedTitle.isNotEmpty) {
            _liveRoomTitle = updatedTitle;
          }
          if (hostUidDoc.isNotEmpty) {
            _roomHostUid = hostUidDoc;
          }
          if (announcementText.isNotEmpty) {
            _roomAnnouncement = announcementText;
          }
          _allMicsClosed = allClosed;
          _isRoomOwnerAgent = agentHost;
          _roomPassword = (pass != null && pass.isNotEmpty) ? pass : null;
          _roomTheme = rTheme;
          _lockedSeats = parsedLocked;
          _roomAdmins = admins;
          _pkData = pk;
          _musicData = music;

          int? foundMySeat;
          for (int i = 0; i < 30; i++) {
            final int dbGifts = persistedSeatGifts['$i'] ?? 0;
            final entry = activeMap['$i'];
            if (entry is Map) {
              final uid = (entry['uid'] ?? '').toString();
              final name = (entry['name'] ?? 'User').toString();
              final muted = entry['isMuted'] == true;
              final numId = (entry['numericId'] as num?)?.toInt() ?? 0;
              final frame = (entry['frame'] ?? 'default').toString();
              final int entryVip = (entry['vipLevel'] as num?)?.toInt() ?? 0;
              final avatar = (entry['avatar'] ?? '').toString();
              _seats[i] = uid == _resolvedUid ? _effectiveUserName : name;

_seatUids[i] = uid;
              _seatNumericIds[i] = numId;
              _seatLastUpdated[i] = (entry['updatedAt'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch;
              _seatMutes[i] = muted;
              _seatFrames[i] = frame;
              _seatVipLevels[i] =
                  uid == _resolvedUid ? _myVipLevel : entryVip;
              _seatGifts[i] = dbGifts;
              if (uid == _resolvedUid && _myAvatarUrl.isNotEmpty) {
                _seatAvatars[i] = _myAvatarUrl;
              } else if (avatar.isNotEmpty) {
                _seatAvatars[i] = avatar;
              } else {
                _ensureSeatAvatarLoaded(i, uid);
              }
              if (uid == _resolvedUid) {
                foundMySeat = i;
                _isMuted = muted;
              }
            } else {
              if (_userExplicitlySeated && _mySeatIndex == i) {
                foundMySeat = i;
                _seats[i] = _effectiveUserName;
                _seatUids[i] = _resolvedUid;
                _seatMutes[i] = _isMuted;
                _seatFrames[i] = _equippedFrame;
                _seatVipLevels[i] = _myVipLevel;
                if (_myAvatarUrl.isNotEmpty) _seatAvatars[i] = _myAvatarUrl;
                _seatGifts[i] = dbGifts;
              } else {
                _seats[i] = null;
                _seatUids[i] = null;
                _seatNumericIds[i] = 0;
                _seatLastUpdated[i] = 0;
                _seatGifts[i] = dbGifts;
                _seatMutes[i] = false;
                _seatFrames[i] = 'default';
                _seatVipLevels[i] = 0;
                _seatAvatars[i] = '';
                _speakingSeatIndices.remove(i);
              }
            }
          }
          _mySeatIndex = foundMySeat;
          if (_mySeatIndex != null) {
            _userExplicitlySeated = true;
          }

          if (_allMicsClosed &&
              !_isAdminUser &&
              _mySeatIndex != null &&
              !_isMuted) {
            _isMuted = true;
            _seatMutes[_mySeatIndex!] = true;
            _speakingSeatIndices.remove(_mySeatIndex!);
            _stopMicMinutesTracking();
            _agoraService.setMicrophoneMute(true);
          }
        });

        if (_mySeatIndex != null) {
          _setScreenWakeLock(true);
          if (!_isMuted) {
            _startMicMinutesTracking();
          }
        } else {
          _setScreenWakeLock(false);
          _stopMicMinutesTracking();
        }
      }
    });

    _chatSubscription = roomRef
        .collection('messages')
        .orderBy('ts', descending: false)
        .limitToLast(30)
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      if (!_initialChatLoaded) {
        _initialChatLoaded = true;
        for (final doc in snap.docs) {
          _processedChatIds.add(doc.id);
        }
        return;
      }
      for (final doc in snap.docs) {
        if (_processedChatIds.contains(doc.id)) continue;
        _processedChatIds.add(doc.id);
        final d = doc.data();
        final senderUid = (d['senderUid'] ?? '').toString();
        if (senderUid == _resolvedUid) continue;

        if (d['isJoinEvent'] == true) {
          final String jName = (d['joinUserName'] ?? 'User').toString();
          final String jLv = (d['joinLevel'] ?? 'Lv.1').toString();
          _triggerEntryNotice(jName, levelTag: jLv);
        }

        _addChatMessage(RoomChatMessage(
          id: doc.id,
          sender: (d['sender'] ?? 'User').toString(),
          message: (d['message'] ?? '').toString(),
          isSystem: d['isSystem'] == true,
        ));
      }
    });

    _eventsSubscription = roomRef
        .collection('events')
        .orderBy('createdAt', descending: true)
        .limit(10)
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      if (!_initialEventsLoaded) {
        _initialEventsLoaded = true;
        for (final doc in snap.docs) {
          _processedEventIds.add(doc.id);
          final d = doc.data();
          final String burstRef = (d['burstId'] ?? '').toString();
          if (burstRef.isNotEmpty) {
            _processedEventIds.add(burstRef);
          }
        }
        return;
      }
      for (final doc in snap.docs) {
        if (_processedEventIds.contains(doc.id)) continue;
        _processedEventIds.add(doc.id);

        final d = doc.data();
        if (d['type'] != 'gift') continue;
        final String burstRef = (d['burstId'] ?? '').toString();
        if (_processedEventIds.contains(burstRef)) continue;
        _processedEventIds.add(burstRef);

        final String senderId = (d['senderId'] ?? '').toString();
        if (senderId == _resolvedUid) continue;

        _handleIncomingGiftPayload(d);
      }
    });
  }

  void _handleIncomingGiftPayload(Map<String, dynamic> d) {
    final String giftName = (d['giftName'] ?? 'Gift').toString();
    final String giftIcon = (d['giftIcon'] ?? '🎁').toString();
    final String asset = (d['imageAsset'] ?? '').toString();
    final String thumb =
        (d['thumbAsset'] ?? _toGiftImageAsset(asset)).toString();
    final bool isLucky = d['isLucky'] == true;
    final int mult = (d['multiplier'] as num?)?.toInt() ?? 1;
    final int totalCost = (d['totalCost'] as num?)?.toInt() ?? 0;
    final int wonCoins = (d['wonCoins'] as num?)?.toInt() ?? 0;
    final int luckyMult = (d['luckyMultiplier'] as num?)?.toInt() ?? 0;
    final String senderName = (d['senderName'] ?? 'VIP').toString();
    final List seats = (d['seats'] as List?) ?? [];
    final int perSeatCost =
        seats.isNotEmpty ? (totalCost ~/ seats.length) : totalCost;

    _markGiftActiveTemporarily();

    if (wonCoins >= 1000) {
      _playLuckyCoinSound();
      _showCompactWinBadge(wonCoins, winnerName: senderName);
      final String multLabel = luckyMult > 0 ? "${luckyMult}x" : "Lucky";
      _pushWinnerToMarquee(
          "🏆 $senderName won $multLabel ($wonCoins Coins) in $giftName!");
    }

    _ensureSpeakerLoud();

    if (!isLucky) {
      _fullscreenAnimStreamController.add(
        FullscreenGiftEvent(
          giftId: (d['giftId'] ?? '').toString(),
          giftName: "$giftName x$mult",
          asset: asset,
          giftIcon: giftIcon,
          senderName: senderName,
          burstId: (d['burstId'] ?? '').toString(),
        ),
      );
    }

    if (!mounted) return;
    setState(() {
      for (final s in seats) {
        final idx = (s as num).toInt();
        if (idx >= 0 && idx < 30) {

          _triggerCenterGiftAnimation(
            thumb,
            idx,
            icon: giftIcon,
            fromCenter: isLucky,
          );
        }
      }
    });
  }

  void _addChatMessage(RoomChatMessage message) {
    if (!mounted) return;
    setState(() {
      _messages.add(message);
      if (_messages.length > 80) {
        _messages.removeAt(0);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chatScrollController.hasClients) {
        _chatScrollController.animateTo(
          _chatScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _setupAgora() async {
    try {
      final int effectiveUid = widget.userNumericId > 0
          ? widget.userNumericId
          : (100000 + _random.nextInt(899999));
      _myAgoraUid = effectiveUid;

      if (_resumedFromMinimize && _agoraService.isChannelJoined) {
        _ensureSpeakerLoud();
        if (mounted) setState(() => _isConnecting = false);
        return;
      }

      await Permission.microphone.request();

      _agoraService.onStreamMessageCallback = (senderAgoraUid, payload) {
        if (!mounted) return;
        if (payload['type'] == 'seat_emoji') {
          final int eSeat = (payload['seatIndex'] as num?)?.toInt() ?? -1;
          final int eNum = (payload['emoji'] as num?)?.toInt() ?? 0;
          final String eUid = (payload['uid'] ?? '').toString();
          final int eTs = (payload['ts'] as num?)?.toInt() ?? 0;
          if (eUid != _resolvedUid && eTs > _lastHandledEmojiTs) {
            _lastHandledEmojiTs = eTs;
            _triggerSeatEmoji(eSeat, eNum);
          }
          return;
        }
        if (payload['type'] == 'seat_leave') {
          final int sIdx = (payload['seatIndex'] as num?)?.toInt() ?? -1;
          final String lUid = (payload['uid'] ?? '').toString();
          if (sIdx >= 0 && sIdx < 30 && _seatUids[sIdx] == lUid && lUid != _resolvedUid) {
            setState(() {
              _seats[sIdx] = null;
              _seatUids[sIdx] = null;
              _seatNumericIds[sIdx] = 0;
              _seatGifts[sIdx] = 0;
              _seatMutes[sIdx] = false;
              _seatFrames[sIdx] = 'default';
              _seatVipLevels[sIdx] = 0;
              _seatAvatars[sIdx] = '';
              _speakingSeatIndices.remove(sIdx);
            });
          }
          return;
        }
        if (payload['type'] != 'gift') return;
        final String burstId = (payload['burstId'] ?? '').toString();
        final String bSender = (payload['senderId'] ?? '').toString();
        if (bSender == _resolvedUid) return;
        if (burstId.isNotEmpty) {
          if (_processedEventIds.contains(burstId) || burstId == _lastHandledBurstId) {
            return;
          }
          _lastHandledBurstId = burstId;
          _processedEventIds.add(burstId);
        }
        _handleIncomingGiftPayload(payload);
      };

      await _agoraService.initEngine(
        onUserJoined: (uid) {
          _ensureSpeakerLoud();
          if (mounted) setState(() {});
        },
        onUserOffline: (uid) {
          if (!mounted) return;
          final Map<String, dynamic> offlineUpdates = {};
          setState(() {
            for (int i = 0; i < 30; i++) {
              if (_seats[i] != null &&
                  _seatNumericIds[i] == uid &&
                  _seatUids[i] != _resolvedUid) {
                final String? offUid = _seatUids[i];
                _seats[i] = null;
                _seatUids[i] = null;
                _seatNumericIds[i] = 0;
                _seatGifts[i] = 0;
                _seatMutes[i] = false;
                _seatFrames[i] = 'default';
                _seatVipLevels[i] = 0;
                _seatAvatars[i] = '';
                _speakingSeatIndices.remove(i);
                offlineUpdates['activeSeats.$i'] = FieldValue.delete();
                offlineUpdates['seatGifts.$i'] = 0;
                if (offUid != null && offUid.isNotEmpty) {
                  offlineUpdates['onlineUsers.$offUid'] = FieldValue.delete();
                }
              }
            }
          });
          if (offlineUpdates.isNotEmpty) {
            FirebaseFirestore.instance
                .collection('rooms')
                .doc(widget.roomId)
                .update(offlineUpdates)
                .catchError((_) {});
          }
        },
        onVolumeChanged: (speakers) {
          if (!mounted) return;
          setState(() {
            _speakingSeatIndices.clear();
            for (var speaker in speakers) {
              final vol = speaker.volume ?? 0;
              if (vol > 5) {
                final int sUid = speaker.uid ?? 0;
                final bool isMe = (sUid == 0) ? true : (sUid == _myAgoraUid);
                if (isMe &&
                    _mySeatIndex != null &&
                    !_isMuted &&
                    !_seatMutes[_mySeatIndex!]) {
                  _speakingSeatIndices.add(_mySeatIndex!);
                } else if (!isMe) {
                  for (int i = 0; i < _totalSeats; i++) {
                    if (_seats[i] != null && _seatNumericIds[i] == sUid) {
                      _speakingSeatIndices.add(i);
                    }
                  }
                }
              }
            }
          });
        },
        onError: (errMsg) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text("Audio warning: $errMsg")),
            );
          }
        },
      );

      final String cleanChannelId = widget.roomId.trim();

      if (_agoraService.engine != null) {
        await _agoraService.joinRoom(
          channelId: cleanChannelId,
          uid: effectiveUid,
          isSpeaker: _mySeatIndex != null,
          roomTitle: widget.roomTitle,
          seatCount: _totalSeats,
        );
        _ensureSpeakerLoud();
      }
    } catch (_) {}

    if (mounted) setState(() => _isConnecting = false);
  }

  void _minimizeRoom() {
    if (_isMinimizing) return;
    _isMinimizing = true;

    final String rId = widget.roomId;
    final String rTitle = _liveRoomTitle;
    final String hName = widget.hostName;
    final int uNumId = widget.userNumericId;
    final String uUid = widget.userUid;
    final String uName = _effectiveUserName;
    final String resolvedU = _resolvedUid;
    final int activeNumId = _myAgoraUid > 0 ? _myAgoraUid : uNumId;
    final AgoraService engineRef = _agoraService;
    final List<String?> seatUidsSnapshot = List<String?>.from(_seatUids);
    final int? currentSeatSnapshot = _mySeatIndex;

    RoomSessionManager.instance.registerActiveRoom(
      id: rId,
      title: rTitle,
      muted: _isMuted,
      engine: engineRef,
      seatIndex: currentSeatSnapshot,
      expandCallback: () {
        final nav = appNavigatorKey.currentState;
        if (nav != null) {
          nav.push(
            MaterialPageRoute(
              builder: (_) => VoiceRoomScreen(
                roomTitle: rTitle,
                roomId: rId,
                hostName: hName,
                userNumericId: uNumId,
                userUid: uUid,
                userName: uName,
              ),
            ),
          );
        }
      },
      leaveCallback: () async {
        final Map<String, dynamic> removeSeats = {};
        for (int i = 0; i < 30; i++) {
          bool matchSeat = false;
          if (seatUidsSnapshot[i] == resolvedU) matchSeat = true;
          if (currentSeatSnapshot == i) matchSeat = true;
          if (matchSeat) {
            removeSeats['$i'] = FieldValue.delete();
          }
        }
        if (removeSeats.isNotEmpty) {
          try {
            await FirebaseFirestore.instance
                .collection('rooms')
                .doc(rId)
                .set({'activeSeats': removeSeats}, SetOptions(merge: true));
          } catch (_) {}
        }
        try {
          await engineRef.leaveRoom();
        } catch (_) {}
      },
      muteCallback: (bool mute) async {
        final int? seatIdx = RoomSessionManager.instance.seatedIndex;
        if (seatIdx != null) {
          FirebaseFirestore.instance.collection('rooms').doc(rId).set({
            'activeSeats': {
              '$seatIdx': {
                'uid': resolvedU,
                'name': uName,
                'numericId': activeNumId,
                'isMuted': mute,
                'vipLevel': _myVipLevel,
                'updatedAt': DateTime.now().millisecondsSinceEpoch,
              }
            }
          }, SetOptions(merge: true)).catchError((_) {});
        }
        await engineRef.setMicrophoneMute(mute);
      },
      heartbeatCallback: () {
        final int? seatIdx = RoomSessionManager.instance.seatedIndex;
        if (seatIdx != null) {
          FirebaseFirestore.instance.collection('rooms').doc(rId).set({
            'activeSeats': {
              '$seatIdx': {
                'uid': resolvedU,
                'name': uName,
                'numericId': activeNumId,
                'isMuted': RoomSessionManager.instance.isMuted,
                'updatedAt': DateTime.now().millisecondsSinceEpoch,
              }
            }
          }, SetOptions(merge: true)).catchError((_) {});
        }
      },
    );

    RoomSessionManager.instance.minimizeRoom();
    Navigator.of(context).pop();
  }

  void _triggerCenterGiftAnimation(
    String imageAsset,
    int targetSeatIndex, {
    String icon = "🎁",
    bool fromCenter = false,
  }) {
    final stackBox =
        _roomStackKey.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null || !stackBox.hasSize) return;

Offset startPos =
        Offset(stackBox.size.width * 0.5, stackBox.size.height * 0.44);

    if (!fromCenter) {
      final giftBtnBox =
          _giftDockBtnKey.currentContext?.findRenderObject() as RenderBox?;
      if (giftBtnBox != null && giftBtnBox.hasSize) {
        final globalBtnCenter =
            giftBtnBox.localToGlobal(giftBtnBox.size.center(Offset.zero));
        startPos = stackBox.globalToLocal(globalBtnCenter);
      }
    }

    Offset endPos = Offset(stackBox.size.width * 0.5, stackBox.size.height * 0.25);
    if (targetSeatIndex >= 0 && targetSeatIndex < _seatKeys.length) {
      final seatBox = _seatKeys[targetSeatIndex]
          .currentContext
          ?.findRenderObject() as RenderBox?;
      if (seatBox != null && seatBox.hasSize) {
        final globalSeatCenter =
            seatBox.localToGlobal(seatBox.size.center(Offset.zero));
        endPos = stackBox.globalToLocal(globalSeatCenter);
      }
    }

    final controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );

    final animation = CurvedAnimation(
      parent: controller,
      curve: Curves.easeInOutCubic,
    );

    final giftItem = CenterFlyingGift(
      id: "${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(9999)}_$targetSeatIndex",
      imageAsset: imageAsset,
      icon: icon,
      targetSeatIndex: targetSeatIndex,
      startOffset: startPos,
      endOffset: endPos,
      controller: controller,
      flightAnimation: animation,
    );

    setState(() {
      if (_activeFlyingGifts.length >= 10) {
        final oldest = _activeFlyingGifts.removeAt(0);
        oldest.controller.dispose();
      }
      _activeFlyingGifts.add(giftItem);
    });

    controller.forward().then((_) {
      if (mounted) {
        setState(() {
          _activeFlyingGifts.removeWhere((g) => g.id == giftItem.id);
        });
        controller.dispose();
      }
    });
  }

  Future<void> _leaveMySeat(int index) async {
    final roomRef =
        FirebaseFirestore.instance.collection('rooms').doc(widget.roomId);

    setState(() {
      _seats[index] = null;
      _seatUids[index] = null;
      _seatNumericIds[index] = 0;
      _seatGifts[index] = 0;
      _seatMutes[index] = false;
      _seatAvatars[index] = '';
      _speakingSeatIndices.remove(index);
      if (_mySeatIndex == index) {
        _userExplicitlySeated = false;
        _mySeatIndex = null;
        _isMuted = true;
      }
    });

    _setScreenWakeLock(false);
    _stopMicMinutesTracking();

    unawaited(_agoraService.sendInstantRoomEvent({
      'type': 'seat_leave',
      'seatIndex': index,
      'uid': _resolvedUid,
    }));

    roomRef.update({
      'activeSeats.$index': FieldValue.delete(),
      'seatGifts.$index': 0,
    }).catchError((_) {});

    await _agoraService.switchRole(isSpeaker: false);
  }

  void _triggerSeatEmoji(int seatIndex, int emojiNumber) {
    if (!mounted || seatIndex < 0 || seatIndex >= 30) return;
    if (emojiNumber < 1 || emojiNumber > 25) return;
    _seatEmojiTimers[seatIndex]?.cancel();
    setState(() {
      _seatActiveEmoji[seatIndex] = emojiNumber;
    });
    _seatEmojiTimers[seatIndex] = Timer(const Duration(seconds: 4), () {
      if (mounted) {
        setState(() {
          _seatActiveEmoji[seatIndex] = 0;
        });
      }
    });
  }

  void _sendSeatEmoji(int emojiNumber) {
    if (_mySeatIndex == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("መጀመሪያ ወንበር ላይ ተቀመጥ (Take a seat first to use emojis)"),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    final int seatIdx = _mySeatIndex!;
    _triggerSeatEmoji(seatIdx, emojiNumber);

    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    unawaited(_agoraService.sendInstantRoomEvent({
      'type': 'seat_emoji',
      'seatIndex': seatIdx,
      'emoji': emojiNumber,
      'uid': _resolvedUid,
      'ts': nowMs,
    }));

    FirebaseFirestore.instance.collection('rooms').doc(widget.roomId).set({
      'lastSeatEmoji': {
        'seatIndex': seatIdx,
        'emoji': emojiNumber,
        'uid': _resolvedUid,
        'ts': nowMs,
      },
    }, SetOptions(merge: true)).catchError((_) {});
  }

  void _showSeatEmojiPicker() {
    if (_mySeatIndex == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("መጀመሪያ ወንበር ላይ ተቀመጥ (Take a seat first to use emojis)"),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          height: 310,
          decoration: const BoxDecoration(
            color: kGlassDark,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(
              top: BorderSide(color: kGoldBright, width: 1.5),
            ),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: Row(
                  children: [
                    Text("😊", style: TextStyle(fontSize: 18)),
                    SizedBox(width: 8),
                    Text(
                      "Seat Emojis",
                      style: TextStyle(
                        color: kGoldBright,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: GridView.builder(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                  itemCount: 25,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 5,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.0,
                  ),
                  itemBuilder: (context, idx) {
                    final int emojiNum = idx + 1;
                    return GestureDetector(
                      onTap: () {
                        Navigator.pop(ctx);
                        _sendSeatEmoji(emojiNum);
                      },
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: kGlassCard,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: kGoldBorder.withOpacity(0.55),
                            width: 1.0,
                          ),
                        ),
                        child: ClipOval(
                          child: Image.asset(
                            "assets/emojis/$emojiNum.jpg",
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Center(
                              child: Text(
                                "$emojiNum",
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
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
        );
      },
    );
  }

  void _showMiniGamesSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: kGlassDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: kGoldBright, width: 1.4),
      ),
      builder: (ctx) {
        final int activeNumId =
            _myAgoraUid > 0 ? _myAgoraUid : widget.userNumericId;
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "Party Games Arena 🎮",
                style: TextStyle(
                  color: kGoldBright,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 14),
              GestureDetector(
                onTap: () {
                  Navigator.pop(ctx);
                  DragonTigerSheet.show(
                    context,
                    roomId: widget.roomId,
                    userName: _effectiveUserName,
                    userUid: _resolvedUid,

userNumericId: activeNumId,
                  );
                },
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF7F1D1D), Color(0xFF1E3A8A)],
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                    ),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: kGoldBright, width: 1.5),
                  ),
                  child: const Row(
                    children: [
                      Text("🐉", style: TextStyle(fontSize: 32)),
                      SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "Dragon vs Tiger",
                              style: TextStyle(
                                color: kGoldBright,
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              "Live Arena • X2 Dragon/Tiger • X22 Tie",
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text("🐅", style: TextStyle(fontSize: 32)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              GestureDetector(
                onTap: () {
                  Navigator.pop(ctx);
                  RoyalBattleSheet.show(
                    context,
                    roomId: widget.roomId,
                    userName: _effectiveUserName,
                    userUid: _resolvedUid,
                    userNumericId: activeNumId,
                  );
                },
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF1E3A8A), Color(0xFF991B1B)],
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                    ),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: kGoldBright, width: 1.5),
                  ),
                  child: const Row(
                    children: [
                      Text("🤴", style: TextStyle(fontSize: 30)),
                      SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "Royal Battle",
                              style: TextStyle(
                                color: kGoldBright,
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              "BLUE vs RED • 3-Card Battle • Up to 100X",
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text("👸", style: TextStyle(fontSize: 30)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        Navigator.pop(ctx);
                        showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          backgroundColor: Colors.transparent,
                          builder: (_) => TeenPattiDialog(
                            currentCoins: _myCoins,
                            onCoinsUpdated: (newCoins) {
                              setState(() {
                                _myCoins = newCoins;
                              });
                            },
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [kGoldBlackTop, kGoldBlackBottom],
                          ),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: kGoldBorder, width: 1.2),
                        ),
                        child: const Column(
                          children: [
                            Text("🃏", style: TextStyle(fontSize: 28)),
                            SizedBox(height: 4),
                            Text(
                              "TeenPatti",
                              style: TextStyle(
                                color: kGoldBright,
                                fontWeight: FontWeight.w900,
                                fontSize: 13.5,
                              ),

),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        Navigator.pop(ctx);
                        showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          backgroundColor: Colors.transparent,
                          builder: (_) => LuckyWheelDialog(
                            currentCoins: _myCoins,
                            onCoinsUpdated: (newCoins) {
                              setState(() {
                                _myCoins = newCoins;
                              });
                            },
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: kGlassCard,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: kMintLive, width: 1.2),
                        ),
                        child: const Column(
                          children: [
                            Text("🎰", style: TextStyle(fontSize: 28)),
                            SizedBox(height: 4),
                            Text(
                              "Lucky Spin",
                              style: TextStyle(
                                color: kMintLive,
                                fontWeight: FontWeight.w900,
                                fontSize: 13.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              GestureDetector(
                onTap: () {
                  Navigator.pop(ctx);
                  FishShooterBottomSheet.show(context);
                },
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0369A1), Color(0xFF0F766E)],
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                    ),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: kGoldBright, width: 1.5),
                  ),
                  child: const Row(
                    children: [
                      Text("🦈", style: TextStyle(fontSize: 30)),
                      SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "Fish Shooter",
                              style: TextStyle(
                                color: kGoldBright,
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              "36 Sea Creatures • Up to 120X Boss Rewards",
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text("🐠", style: TextStyle(fontSize: 30)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _openMessagesInbox() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const MessagesScreen(),
      ),
    );
  }

  void _openRoomToolsMenu() {
    RoomToolsSheet.show(
      context,
      roomId: widget.roomId,
      roomTitle: _liveRoomTitle,
      userName: _effectiveUserName,
      userUid: _resolvedUid,
      userCoins: _myCoins,
      isHost: _isHostUser,
      isAdmin: _isAdminUser,
      isVoiceOn: _isRoomVoiceOn,
      onToggleVoice: _toggleRoomIncomingVoice,
      isAllMicClosed: _allMicsClosed,
      currentPassword: _roomPassword,
      admins: _roomAdmins,
      seatedUsers: _buildSeatedUsersList(),
      pkData: _pkData,
      musicData: _musicData,
      equippedFrame: _equippedFrame,
      onFrameChanged: (newFrame) {
        setState(() {
          _equippedFrame = newFrame;
          if (_mySeatIndex != null) {
            _seatFrames[_mySeatIndex!] = newFrame;
          }
        });
      },
    );
  }

  void _showSeatUserProfileSheet(int seatIndex) {
    final String occupierName = _seats[seatIndex] ?? "User";
    final String occupierUid = _seatUids[seatIndex] ?? "";
    final int occupierNumId = _seatNumericIds[seatIndex];
    final int receivedGifts = _seatGifts[seatIndex];
    final bool isSeatMuted = _seatMutes[seatIndex];
    bool isMe = false;
    if (_mySeatIndex == seatIndex) isMe = true;
    if (occupierUid == _resolvedUid) isMe = true;

    bool isSeatHost = false;
    if (seatIndex == 0) isSeatHost = true;
    if (occupierName == widget.hostName) isSeatHost = true;

    final String initialAvatar =
        isMe && _myAvatarUrl.isNotEmpty ? _myAvatarUrl : _seatAvatars[seatIndex];

    bool isFollowingTarget = false;
    bool followInitialized = false;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            return FutureBuilder<List<dynamic>>(
              future: occupierUid.isNotEmpty
                  ? Future.wait([
                      FirebaseFirestore.instance
                          .collection('users')
                          .doc(occupierUid)
                          .get(),
                      FirebaseFirestore.instance
                          .collection('agencies')
                          .where('ownerUid', isEqualTo: occupierUid)
                          .limit(1)
                          .get(),
                      if (!_resolvedUid.startsWith('guest_'))
                        FirebaseFirestore.instance
                            .collection('users')
                            .doc(_resolvedUid)
                            .get()
                      else
                        Future.value(null),
                    ])
                  : null,
              builder: (context, snapshot) {
                Map<String, dynamic> userData = {};
                int? liveAgencyCombinedPts;
                bool ownsAgencyDoc = false;

                if (snapshot.hasData && snapshot.data != null) {
                  final list = snapshot.data!;
                  if (list.isNotEmpty &&
                      list[0] is DocumentSnapshot &&
                      (list[0] as DocumentSnapshot).exists &&
                      (list[0] as DocumentSnapshot).data() is Map) {
                    userData = Map<String, dynamic>.from(
                        (list[0] as DocumentSnapshot).data() as Map);
                  }
                  if (list.length > 1 && list[1] is QuerySnapshot) {
                    final agDocs = (list[1] as QuerySnapshot).docs;
                    if (agDocs.isNotEmpty) {
                      ownsAgencyDoc = true;
                      final agMap = agDocs.first.data() as Map<String, dynamic>;
                      if (agMap['combinedAgencyPoints'] != null) {
                        liveAgencyCombinedPts =
                            (agMap['combinedAgencyPoints'] as num).toInt();
                      } else if (agMap['totalHostPoints'] != null) {
                        liveAgencyCombinedPts =
                            (agMap['totalHostPoints'] as num).toInt();
                      }
                    }
                  }
                  if (!followInitialized &&
                      list.length > 2 &&
                      list[2] is DocumentSnapshot &&
                      (list[2] as DocumentSnapshot).exists) {
                    final myMap =
                        (list[2] as DocumentSnapshot).data() as Map? ?? {};
                    final List fUids = myMap['followingUids'] is List
                        ? myMap['followingUids'] as List
                        : [];
                    if (fUids.contains(occupierUid)) {
                      isFollowingTarget = true;
                    }
                    followInitialized = true;
                  }
                }

                final String resolvedProfileName =
                    (userData['name'] ?? userData['nickname'] ?? occupierName)
                        .toString();
                final String resolvedAvatarUrl = (userData['avatarUrl'] ??
                        userData['photoURL'] ??
                        initialAvatar)
                    .toString();
                final ImageProvider? profileAvatarProvider =
                    _resolveAvatarProvider(resolvedAvatarUrl);

                final int wealthExp =
                    (userData['wealthExp'] as num?)?.toInt() ?? 0;
                final int wealthLvl = (LevelThresholdHelper.calculateWealth(
                        wealthExp)['level'] as int)
                    .clamp(1, 99);

                int charmExp = (userData['charmExp'] as num?)?.toInt() ?? 0;
                final int recPts =
                    (userData['receivedGiftPoints'] as num?)?.toInt() ?? 0;
                if (recPts > charmExp) charmExp = recPts;
                final int charmLvl = (LevelThresholdHelper.calculateCharm(
                        charmExp)['level'] as int)
                    .clamp(1, 99);

                final int vipLevel =
                    (userData['vipLevel'] as num?)?.toInt() ?? 0;
                final int frameLevel =
                    (userData['activeVipFrameLevel'] as num?)?.toInt() ??
                        vipLevel;
                final bool isAgency = ownsAgencyDoc ||
                    userData['isAgent'] == true ||
                    (userData['role'] ?? '').toString().toLowerCase() ==
                        'agent' ||
                    (userData['agencyId'] ?? '').toString().trim().isNotEmpty;
                final String agencyGrade = _vrResolveAgencyGrade(
                  userData,
                  liveAgencyPts: liveAgencyCombinedPts,
                );
                final Color agencyBadgeColor =
                    _vrResolveAgencyColor(agencyGrade);
                final String flag = (userData['flag'] ?? '🇪🇹').toString();
                final int dbNumId =
                    (userData['numericId'] as num?)?.toInt() ?? occupierNumId;
                final String displayUid = dbNumId > 0
                    ? "$dbNumId"
                    : (occupierUid.length > 8
                        ? occupierUid.substring(0, 8)
                        : occupierUid);

            return Padding(
              padding: const EdgeInsets.only(top: 44),
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.topCenter,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(18, 54, 18, 22),
                    decoration: const BoxDecoration(
                      color: Color(0xFF101C2C),
                      borderRadius:
                          BorderRadius.vertical(top: Radius.circular(26)),
                      border: Border(
                        top: BorderSide(color: kGoldBright, width: 1.5),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black54,
                          blurRadius: 18,
                          offset: Offset(0, -4),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                resolvedProfileName,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(flag, style: const TextStyle(fontSize: 17)),

],
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            // Wealth Level & Charm Level side-by-side (ጎን ለጎን)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFF14B8A6),
                                borderRadius: BorderRadius.circular(10),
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
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEC4899),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.favorite,
                                      color: Colors.white, size: 11),
                                  const SizedBox(width: 3),
                                  Text(
                                    "Charm Lv.$charmLvl",
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (isAgency)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 3),
                                decoration: BoxDecoration(
                                  color: agencyBadgeColor,
                                  borderRadius: BorderRadius.circular(10),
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
                            if (isSeatHost)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 3),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [kGoldBlackTop, kGoldBlackBottom],
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                      color: kGoldBright, width: 1.0),
                                ),
                                child: const Text(
                                  "👑 Host",
                                  style: TextStyle(
                                    color: kGoldBright,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 3),
                              decoration: BoxDecoration(
                                color: kGlassCard,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                    color: kGoldBorder, width: 0.9),
                              ),
                              child: Text(
                                "No.${seatIndex + 1}",
                                style: const TextStyle(
                                  color: kGoldBright,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        GestureDetector(
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: displayUid));
                            ScaffoldMessenger.of(this.context).showSnackBar(

SnackBar(
                                content: Text("UID $displayUid copied!"),
                                duration: const Duration(seconds: 1),
                              ),
                            );
                          },
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                "UID: $displayUid",
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 5),
                              const Icon(Icons.copy_rounded,
                                  size: 14, color: kGoldBright),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: Container(
                                height: 64,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [kGoldBlackTop, kGoldBlackBottom],
                                  ),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                      color: kGoldBorder, width: 1.2),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: kGoldBright.withOpacity(0.18),
                                      ),
                                      child: const Center(
                                        child: Text("👑",
                                            style: TextStyle(fontSize: 20)),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          "VIP$vipLevel",
                                          style: const TextStyle(
                                            color: kGoldBright,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                        const Text(
                                          "Noble Privilege",
                                          style: TextStyle(
                                            color: Colors.white70,
                                            fontSize: 10,

),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Container(
                                height: 64,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: kGlassCard,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                      color: kGoldBorder, width: 1.2),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        const Text(
                                          "Gifts",
                                          style: TextStyle(
                                            color: Colors.white70,
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        Text(
                                          "$receivedGifts",
                                          style: const TextStyle(
                                            color: kGoldBright,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    const Row(
                                      children: [
                                        Text("🌹",
                                            style: TextStyle(fontSize: 16)),
                                        SizedBox(width: 6),
                                        Text("👑",
                                            style: TextStyle(fontSize: 16)),
                                        SizedBox(width: 6),
                                        Text("💎",
                                            style: TextStyle(fontSize: 16)),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_isAdminUser && !isMe) ...[
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    side: const BorderSide(color: kGoldBorder),

shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  icon: Icon(
                                    isSeatMuted ? Icons.mic : Icons.mic_off,
                                    size: 16,
                                  ),
                                  label: Text(
                                    isSeatMuted ? "Unmute Mic" : "Mute Mic",
                                    style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold),
                                  ),
                                  onPressed: () async {
                                    Navigator.pop(ctx);
                                    await FirebaseFirestore.instance
                                        .collection('rooms')
                                        .doc(widget.roomId)
                                        .set({
                                      'activeSeats': {
                                        '$seatIndex': {
                                          'isMuted': !isSeatMuted,
                                          'updatedAt': DateTime.now()
                                              .millisecondsSinceEpoch,
                                        }
                                      }
                                    }, SetOptions(merge: true)).catchError(
                                            (_) {});
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.redAccent,
                                    side: const BorderSide(
                                        color: Colors.redAccent),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  icon: const Icon(Icons.person_remove,
                                      size: 16),
                                  label: const Text(
                                    "Remove Seat",
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold),
                                  ),
                                  onPressed: () async {
                                    Navigator.pop(ctx);
                                    await FirebaseFirestore.instance
                                        .collection('rooms')
                                        .doc(widget.roomId)
                                        .set({
                                      'activeSeats': {
                                        '$seatIndex': FieldValue.delete(),
                                      },
                                      'seatGifts': {
                                        '$seatIndex': 0,
                                      },
                                      'lastSeatRemoval': {
                                        'uid': occupierUid,
                                        'seatIndex': seatIndex,
                                        'ts': DateTime.now()
                                            .millisecondsSinceEpoch,
                                      },
                                    }, SetOptions(merge: true)).catchError(
                                            (_) {});
                                  },
                                ),
                              ),
                            ],
                          ),

],
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 46,
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: isMe
                                        ? Colors.redAccent
                                        : Colors.white,
                                    side: BorderSide(
                                      color: isMe
                                          ? Colors.redAccent
                                          : kGoldBorder,
                                      width: 1.4,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(24),
                                    ),
                                  ),
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    if (isMe) {
                                      _leaveMySeat(seatIndex);
                                    } else {
                                      _chatController.text =
                                          "@$resolvedProfileName ";
                                      _chatController.selection =
                                          TextSelection.fromPosition(
                                        TextPosition(
                                            offset:
                                                _chatController.text.length),
                                      );
                                    }
                                  },
                                  child: Text(
                                    isMe
                                        ? "Leave the microphone"
                                        : "@ Mention",
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                            if (!isMe && occupierUid.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              SizedBox(
                                height: 46,
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: isFollowingTarget
                                        ? kMintLive.withOpacity(0.18)
                                        : Colors.transparent,
                                    foregroundColor: kMintLive,
                                    side: const BorderSide(
                                        color: kMintLive, width: 1.3),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 11),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(24),
                                    ),
                                  ),
                                  icon: Icon(
                                    isFollowingTarget
                                        ? Icons.check_rounded
                                        : Icons.add_rounded,
                                    size: 16,
                                  ),
                                  label: Text(
                                    isFollowingTarget ? "Following" : "Follow",
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  onPressed: () async {
                                    final bool nextState = !isFollowingTarget;
                                    setSheetState(() {
                                      isFollowingTarget = nextState;
                                    });
                                    final db = FirebaseFirestore.instance;
                                    await db
                                        .collection('users')
                                        .doc(occupierUid)
                                        .set({
                                      'followedCount': FieldValue.increment(
                                          nextState ? 1 : -1),
                                    }, SetOptions(merge: true)).catchError(
                                            (_) {});
                                    if (!_resolvedUid.startsWith('guest_')) {
                                      await db
                                          .collection('users')
                                          .doc(_resolvedUid)
                                          .set({
                                        'followingCount': FieldValue.increment(
                                            nextState ? 1 : -1),
                                        'followingUids': nextState
                                            ? FieldValue.arrayUnion(
                                                [occupierUid])
                                            : FieldValue.arrayRemove(
                                                [occupierUid]),
                                        'followedRooms': nextState
                                            ? FieldValue.arrayUnion(
                                                ['room_$occupierUid'])
                                            : FieldValue.arrayRemove(
                                                ['room_$occupierUid']),
                                      }, SetOptions(merge: true)).catchError(
                                              (_) {});
                                      final fDoc = db
                                          .collection('users')
                                          .doc(_resolvedUid)
                                          .collection('following')
                                          .doc(occupierUid);
                                      if (nextState) {
                                        await fDoc
                                            .set({
                                              'uid': occupierUid,
                                              'followedAt': FieldValue
                                                  .serverTimestamp(),
                                            })
                                            .catchError((_) {});
                                      } else {
                                        await fDoc.delete().catchError((_) {});
                                      }
                                    }
                                    if (mounted) {
                                      ScaffoldMessenger.of(this.context)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text(nextState
                                              ? "Followed $resolvedProfileName!"
                                              : "Unfollowed $resolvedProfileName"),
                                          duration: const Duration(seconds: 1),
                                        ),
                                      );
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 6),
                              SizedBox(
                                height: 46,
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF1BB3C8),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(24),
                                    ),
                                  ),
                                  icon: const Icon(Icons.chat_bubble_rounded,
                                      size: 16),
                                  label: const Text(
                                    "Chat",
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    Navigator.push(
                                      this.context,
                                      MaterialPageRoute(
                                        builder: (_) => DirectChatScreen(
                                          myUid: _resolvedUid,
                                          peerUid: occupierUid,
                                          peerName: resolvedProfileName,
                                          peerAvatar: resolvedAvatarUrl,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                            const SizedBox(width: 8),
                            Expanded(
                              child: SizedBox(
                                height: 46,
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: kGoldBright,
                                    foregroundColor: Colors.black,
                                    elevation: 2,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(24),
                                    ),
                                  ),
                                  icon: const Icon(Icons.card_giftcard,
                                      size: 18, color: Colors.black),
                                  label: const Text(
                                    "Send gifts",
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.black,
                                    ),
                                  ),
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    _openGiftSheet(preselectSeat: seatIndex);
                                  },
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    top: -40,
                    child: frameLevel > 0
                        ? VipAvatarFrame(
                            vipLevel: frameLevel,
                            size: 82,
                            showBadge: true,
                            child: CircleAvatar(
                              backgroundColor: kGoldBlackBottom,
                              backgroundImage: profileAvatarProvider,
                              child: profileAvatarProvider == null
                                  ? const Icon(
                                      Icons.person,
                                      color: kGoldBright,
                                      size: 40,
                                    )
                                  : null,
                            ),
                          )
                        : Container(
                            width: 82,
                            height: 82,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: const LinearGradient(
                                colors: [kGoldBlackTop, kGoldBlackBottom],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              border:
                                  Border.all(color: kGoldBright, width: 3.0),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.45),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: CircleAvatar(
                              backgroundColor: Colors.transparent,
                              backgroundImage: profileAvatarProvider,
                              child: profileAvatarProvider == null
                                  ? const Icon(
                                      Icons.person,
                                      color: kGoldBright,
                                      size: 44,
                                    )
                                  : null,
                            ),
                          ),
                  ),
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

  void _handleSeatTap(int index) async {
    if (_seats[index] != null) {
      _showSeatUserProfileSheet(index);
      return;
    }

    if (_lockedSeats.contains(index) && !_isAdminUser) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("🔒 This seat is locked by the Host."),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    if (index == 0 && !_isRoomOwner) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("👑 Seat 1 is reserved for the Host only!"),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    final roomRef =
        FirebaseFirestore.instance.collection('rooms').doc(widget.roomId);

    final status = await Permission.microphone.request();
    if (!status.isGranted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Please allow microphone permission")),
        );
      }
      return;
    }

    final int? oldIndex = _mySeatIndex;
    final int activeNumId =
        _myAgoraUid > 0 ? _myAgoraUid : widget.userNumericId;
    final bool shouldMuteOnJoin = _allMicsClosed && !_isAdminUser;

    // Collect every seat index previously occupied by this user so zero duplicates remain
    final Set<int> oldSeatsToClear = {};
    if (oldIndex != null && oldIndex != index) {
      oldSeatsToClear.add(oldIndex);
    }
    for (int i = 0; i < 30; i++) {
      if (i != index && _seatUids[i] == _resolvedUid) {
        oldSeatsToClear.add(i);
      }
    }

    setState(() {
      int carriedGifts = 0;
      for (final oldIdx in oldSeatsToClear) {
        carriedGifts += _seatGifts[oldIdx];
        _seatGifts[oldIdx] = 0;
        _seats[oldIdx] = null;
        _seatUids[oldIdx] = null;
        _seatNumericIds[oldIdx] = 0;
        _seatMutes[oldIdx] = false;
        _seatAvatars[oldIdx] = '';
        _speakingSeatIndices.remove(oldIdx);
      }
      if (carriedGifts > 0) {
        _seatGifts[index] = carriedGifts;
      }
      _seats[index] = _effectiveUserName;
      _seatUids[index] = _resolvedUid;
      _seatNumericIds[index] = activeNumId;
      _seatFrames[index] = _equippedFrame;
      _seatVipLevels[index] = _myVipLevel;
      _seatAvatars[index] = _myAvatarUrl;
      _userExplicitlySeated = true;
      _mySeatIndex = index;
      _isMuted = shouldMuteOnJoin;
      _seatMutes[index] = shouldMuteOnJoin;
    });

    _setScreenWakeLock(true);
    if (!shouldMuteOnJoin) {
      _startMicMinutesTracking();
    }

    final Map<String, dynamic> seatData = _buildMySeatPayload();
    final Map<String, dynamic> dotUpdates = {
      'activeSeats.$index': seatData,
    };
    for (final oldIdx in oldSeatsToClear) {
      dotUpdates['activeSeats.$oldIdx'] = FieldValue.delete();
      dotUpdates['seatGifts.$oldIdx'] = 0;
    }
    if (oldSeatsToClear.isNotEmpty) {
      dotUpdates['seatGifts.$index'] = _seatGifts[index];
    }

    FirebaseFirestore.instance.runTransaction((tx) async {
      final snap = await tx.get(roomRef);
      final data = snap.data() ?? <String, dynamic>{};
      final active = data['activeSeats'] is Map ? data['activeSeats'] as Map : {};
      final occupant = active['$index'];
      if (occupant is Map &&
          (occupant['uid'] ?? '').toString().isNotEmpty &&
          (occupant['uid'] ?? '').toString() != _resolvedUid) {
        throw Exception("Seat was just taken by another user!");
      }
      tx.set(roomRef, {'activeSeats': {'$index': seatData}}, SetOptions(merge: true));
      if (oldSeatsToClear.isNotEmpty) {
        final Map<String, dynamic> cleanup = {};
        for (final oldIdx in oldSeatsToClear) {
          cleanup['activeSeats.$oldIdx'] = FieldValue.delete();
          cleanup['seatGifts.$oldIdx'] = 0;
        }
        cleanup['seatGifts.$index'] = _seatGifts[index];
        tx.update(roomRef, cleanup);
      }
    }).catchError((err) {
      if (mounted && err.toString().contains("just taken")) {
        setState(() {
          if (_mySeatIndex == index) {
            _mySeatIndex = oldIndex;
            _userExplicitlySeated = oldIndex != null;
            _seats[index] = null;
            _seatUids[index] = null;
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Seat was just taken by another user!")),
        );
      }
    });

    await _agoraService.switchRole(isSpeaker: true);
    await _agoraService.setMicrophoneMute(shouldMuteOnJoin);
  }

  void _toggleMute() async {
    if (_allMicsClosed && !_isAdminUser && _isMuted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("All mics are closed by the Host")),
      );
      return;
    }

    setState(() {
      _isMuted = !_isMuted;
      if (_mySeatIndex != null) {
        _seatMutes[_mySeatIndex!] = _isMuted;
        if (_isMuted) _speakingSeatIndices.remove(_mySeatIndex!);
      }
    });

    if (_isMuted) {
      _stopMicMinutesTracking();
    } else if (_mySeatIndex != null) {
      _startMicMinutesTracking();
    }

if (_mySeatIndex != null) {
      final idx = _mySeatIndex!;
      FirebaseFirestore.instance
          .collection('rooms')
          .doc(widget.roomId)
          .set({
        'activeSeats': {'$idx': _buildMySeatPayload()}
      }, SetOptions(merge: true)).catchError((_) {});
    }

    await _agoraService.setMicrophoneMute(_isMuted);
  }

  Future<void> _toggleRoomIncomingVoice() async {
    final nextState = !_isRoomVoiceOn;
    setState(() {
      _isRoomVoiceOn = nextState;
    });

    try {
      await _agoraService.engine?.muteAllRemoteAudioStreams(!nextState);
    } catch (_) {}

    try {
      final double targetVol = nextState
          ? (((_musicData?['volume'] as num?)?.toDouble() ?? 0.6)
              .clamp(0.0, 1.0))
          : 0.0;
      await _musicPlayer.setVolume(targetVol);
    } catch (_) {}

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            nextState
                ? "Room Audio Restored (Voice On) 🔊"
                : "Room Audio Muted (Voice Off) 🔇",
          ),
        ),
      );
    }
  }

  void _changeSeatCount(int newCount) {
    if (!_isRoomOwner) return;
    setState(() {
      _totalSeats = newCount;
      if (_mySeatIndex != null && _mySeatIndex! >= newCount) {
        _leaveMySeat(_mySeatIndex!);
      }
    });

    final roomRef =
        FirebaseFirestore.instance.collection('rooms').doc(widget.roomId);
    final Map<String, dynamic> updates = {
      'totalSeats': newCount,
    };
    for (int i = newCount; i < 30; i++) {
      if (_seats[i] != null) {
        updates['activeSeats.$i'] = FieldValue.delete();
      }
    }
    roomRef.update(updates).catchError((_) {
      roomRef.set({'totalSeats': newCount}, SetOptions(merge: true)).catchError((_) {});
    });
  }

  void _sendMessage() {
    final text = _chatController.text.trim();
    if (text.isEmpty) return;

    _addChatMessage(RoomChatMessage(
      id: "${DateTime.now().microsecondsSinceEpoch}",
      sender: _effectiveUserName,
      message: text,
      isSystem: false,
    ));

    FirebaseFirestore.instance
        .collection('rooms')
        .doc(widget.roomId)
        .collection('messages')
        .add({
      'sender': _effectiveUserName,
      'senderUid': _resolvedUid,
      'message': text,
      'isSystem': false,
      'ts': DateTime.now().millisecondsSinceEpoch,
    }).catchError((_) {});

    _chatController.clear();
  }

  void _startComboTimer() {
    _comboTimer?.cancel();
    _comboRingController.reset();
    _comboRingController.forward();

    _comboTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() {
          _showComboButton = false;
          _comboCount = 0;
        });
      }
    });
  }

  int _rollLuckyWin(int unitPrice) {
    // Balanced Hala-style Lucky Multipliers: 82% RTP + 4% Host + 14% App Profit
    int roll = _random.nextInt(10000) + 1;
    if (roll <= 1) return unitPrice * 500;
    if (roll <= 6) return unitPrice * 100;
    if (roll <= 26) return unitPrice * 50;
    if (roll <= 126) return unitPrice * 10;
    if (roll <= 366) return unitPrice * 5;
    if (roll <= 1266) return unitPrice * 2;
    if (roll <= 3466) return unitPrice * 1;
    return 0;
  }

  void _addPkPointsForSeats(List<int> targetSeats, bool isAll, int costPerSeat) {
    if (_pkData == null || _pkData!['active'] != true) return;
    int redAdd = 0;
    int blueAdd = 0;

    final List<int> seatsToScore = isAll
        ? <int>[
            for (int i = 0; i < _totalSeats; i++)
              if (_seats[i] != null) i
          ]
        : targetSeats;

    for (final idx in seatsToScore) {
      if (idx % 2 == 0) {
        redAdd += costPerSeat;
      } else {
        blueAdd += costPerSeat;
      }
    }

    if (redAdd > 0) {
      FirebaseFirestore.instance.collection('rooms').doc(widget.roomId).set({

'pkBattle': {
          'redScore': FieldValue.increment(redAdd),
        }
      }, SetOptions(merge: true)).catchError((_) {});
    }
    if (blueAdd > 0) {
      FirebaseFirestore.instance.collection('rooms').doc(widget.roomId).set({
        'pkBattle': {
          'blueScore': FieldValue.increment(blueAdd),
        }
      }, SetOptions(merge: true)).catchError((_) {});
    }
  }

  void _onComboTapped() {
    if (_lastSentGiftConfig == null) return;

    final config = _lastSentGiftConfig!;
    final bool isLucky = config['isLucky'] == true;
    if (!isLucky) return;

    final List<int> targets = List<int>.from(config['targetSeats'] as List);
    final bool isAll = config['isAll'] == true;
    final int unitPrice = (config['unitPrice'] as num).toInt();
    final int sendCost = unitPrice;
    final int seatCount =
        isAll ? _seats.where((s) => s != null).length : targets.length;
    final int totalSpend = sendCost * max(1, seatCount);

    if (_myCoins < totalSpend) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Insufficient coins balance!")),
      );
      return;
    }

    final int nextCombo = _comboCount + 1;
    setState(() {
      _comboCount = nextCombo;
    });

    int wonCoins = 0;
    for (int i = 0; i < max(1, seatCount); i++) {
      wonCoins += _rollLuckyWin(unitPrice);
    }
    _ensureSpeakerLoud();

    final String giftIconStr = (config['icon'] ?? "🎁").toString();
    final String giftAssetStr = (config['asset'] ?? "").toString();
    final String giftThumbStr =
        (config['imageAsset'] ?? _toGiftImageAsset(giftAssetStr)).toString();
    final String giftNameStr = (config['name'] ?? "Gift").toString();

    if (wonCoins >= 1000) {
      _playLuckyCoinSound();
      _showCompactWinBadge(wonCoins, winnerName: _effectiveUserName);
      final int multX = max(1, wonCoins ~/ max(1, unitPrice));
      _pushWinnerToMarquee(
          "🏆 $_effectiveUserName won ${multX}x ($wonCoins Coins)!");
    }

    if (nextCombo == 1 || nextCombo % 5 == 0) {
      _postGiftToChat(
        _effectiveUserName,
        "$giftNameStr (x$nextCombo)",
        giftIconStr,
      );
    }

    final String comboBurstId =
        "${_resolvedUid}_${DateTime.now().microsecondsSinceEpoch}";
    final int netChange = -totalSpend + wonCoins;
    setState(() {
      _myCoins += netChange;
    });

    const double rate = 0.04;
    final int ptsPerSeat = max(1, (sendCost * rate).round());
    final List<int> activeTargets = isAll
        ? <int>[
            for (int i = 0; i < _totalSeats; i++)
              if (_seats[i] != null) i
          ]
        : targets;

    _executeMultiSeatSend(
      giftId: (config['giftId'] ?? "").toString(),
      targetSeats: targets,
      isAll: isAll,
      cost: sendCost,
      unitPrice: unitPrice,
      name: giftNameStr,
      asset: giftAssetStr,
      imageAsset: giftThumbStr,
      icon: giftIconStr,
      isLucky: true,
      wonCoins: wonCoins,
      fromCombo: true,
      existingBurstId: comboBurstId,
    );

    _startComboTimer();

    _comboDbQueue = _comboDbQueue.then((_) async {
      try {
        final db = FirebaseFirestore.instance;
        final senderRef = db.collection('users').doc(_resolvedUid);
        final roomRef = db.collection('rooms').doc(widget.roomId);

        await db.runTransaction((tx) async {
          final snap = await tx.get(senderRef);
          final int currentDbCoins =
              (snap.data()?['coins'] as num?)?.toInt() ?? 0;
          if (currentDbCoins < totalSpend) {
            throw Exception("Insufficient coins");
          }

          int selfHits = 0;
          final Map<String, int> otherPts = {};
          for (final seatIdx in activeTargets) {
            if (seatIdx >= 0 && seatIdx < 30 && _seats[seatIdx] != null) {
              final targetUid = _seatUids[seatIdx] ?? _resolvedUid;
              if (targetUid == _resolvedUid) {
                selfHits += 1;
              } else {
                otherPts[targetUid] = (otherPts[targetUid] ?? 0) + ptsPerSeat;
              }
            }
          }

          final Map<String, dynamic> senderUpdates = {
            'coins': currentDbCoins + netChange,
            'wealthExp': FieldValue.increment(totalSpend),
          };
          if (selfHits > 0) {
            final int selfPts = ptsPerSeat * selfHits;
            senderUpdates['points'] = FieldValue.increment(selfPts);
            senderUpdates['receivedGiftPoints'] = FieldValue.increment(selfPts);
            senderUpdates['giftIncomeLast7Days'] = FieldValue.increment(selfPts);
            senderUpdates['charmExp'] = FieldValue.increment(selfPts);
          }
          tx.set(senderRef, senderUpdates, SetOptions(merge: true));

          otherPts.forEach((tUid, pGain) {
            tx.set(
              db.collection('users').doc(tUid),
              {
                'points': FieldValue.increment(pGain),
                'receivedGiftPoints': FieldValue.increment(pGain),
                'giftIncomeLast7Days': FieldValue.increment(pGain),
                'charmExp': FieldValue.increment(pGain),
              },
              SetOptions(merge: true),
            );
          });

          final Map<String, dynamic> seatGiftIncrements = {};
          for (final seatIdx in activeTargets) {
            if (seatIdx >= 0 && seatIdx < 30 && _seats[seatIdx] != null) {
              seatGiftIncrements['$seatIdx'] = FieldValue.increment(sendCost);
            }
          }
          if (seatGiftIncrements.isNotEmpty) {
            tx.set(roomRef, {'seatGifts': seatGiftIncrements},
                SetOptions(merge: true));
          }
          tx.set(roomRef.collection('events').doc(comboBurstId), {
            'type': 'gift',
            'burstId': comboBurstId,
            'senderId': _resolvedUid,
            'senderName': _effectiveUserName,
            'giftId': (config['giftId'] ?? "").toString(),
            'giftName': giftNameStr,
            'giftIcon': giftIconStr,
            'imageAsset': giftAssetStr,
            'thumbAsset': giftThumbStr,
            'multiplier': nextCombo,
            'seats': activeTargets,
            'totalCost': totalSpend,
            'isLucky': true,
            'wonCoins': wonCoins,
            'luckyMultiplier':
                wonCoins > 0 ? (wonCoins ~/ max(1, unitPrice)) : 0,
            'createdAt': FieldValue.serverTimestamp(),
          });
        });
      } catch (_) {}
    });
  }

  void _openGiftSheet({int? preselectSeat}) async {
    dynamic dynVal = '';
    final sampleItem = {'seatIndex': 0, 'uid': dynVal, 'name': '', 'avatar': ''};
    final seatedList = [sampleItem]..clear();

    if (preselectSeat != null &&
        preselectSeat >= 0 &&
        preselectSeat < _totalSeats &&
        _seats[preselectSeat] != null) {
      seatedList.add({
        'seatIndex': preselectSeat,
        'uid': _seatUids[preselectSeat] ?? _resolvedUid,
        'name': _seats[preselectSeat]!,
        'avatar': _seatAvatars[preselectSeat],
      });
    }

    for (int i = 0; i < _totalSeats; i++) {
      if (i == preselectSeat) continue;
      if (_seats[i] != null) {
        seatedList.add({
          'seatIndex': i,
          'uid': _seatUids[i] ?? _resolvedUid,
          'name': _seats[i]!,
          'avatar': _seatAvatars[i],
        });
      }
    }

    final GiftSendResult? result = await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => GiftDialog(
        roomId: widget.roomId,
        activeUsers: seatedList,
        userCoins: _myCoins,
        onCoinsUpdated: (newCoins) {
          setState(() {
            _myCoins = newCoins;
          });
        },
      ),
    );

    if (result != null) {
      final bool isLucky = result.gift.isLucky;
      final String playAsset = result.gift.playAsset;
      final String thumbAsset = result.gift.imageAsset;

      if (isLucky && result.wonCoins >= 1000) {
        _playLuckyCoinSound();
        _showCompactWinBadge(result.wonCoins, winnerName: _effectiveUserName);
        final int multX = max(1, result.wonCoins ~/ max(1, result.gift.price));
        _pushWinnerToMarquee(
            "🏆 $_effectiveUserName won ${multX}x (${result.wonCoins} Coins)!");
      }

      _ensureSpeakerLoud();
      _postGiftToChat(
        _effectiveUserName,
        "${result.gift.name} x${result.multiplier}",
        result.gift.icon,
      );

      final String sharedBurstId = result.burstId.isNotEmpty
          ? result.burstId
          : "${_resolvedUid}_${DateTime.now().microsecondsSinceEpoch}";

      if (!isLucky) {
        _fullscreenAnimStreamController.add(
          FullscreenGiftEvent(
            giftId: result.gift.id,
            giftName: "${result.gift.name} x${result.multiplier}",
            asset: playAsset,
            giftIcon: result.gift.icon,
            senderName: _effectiveUserName,
            burstId: sharedBurstId,
          ),
        );
      }

      _executeMultiSeatSend(
        giftId: result.gift.id,
        targetSeats: result.targetSeatIndices,
        isAll: result.isAll,
        cost: result.rawGiftCostPerSeat,
        unitPrice: result.gift.price,
        name: result.gift.name,
        asset: playAsset,
        imageAsset: thumbAsset,
        icon: result.gift.icon,
        isLucky: isLucky,
        wonCoins: result.wonCoins,
        luckyMultiplier: isLucky ? result.multiplier : 0,
        fromCombo: false,
        existingBurstId: sharedBurstId,
      );
    }
  }

  void _executeMultiSeatSend({
    String giftId = "",
    required List<int> targetSeats,
    required bool isAll,
    required int cost,
    required int unitPrice,
    required String name,
    required String asset,
    required String imageAsset,
    String icon = "🎁",
    bool isLucky = false,
    int wonCoins = 0,
    int luckyMultiplier = 0,
    bool fromCombo = false,
    String existingBurstId = "",
  }) {
    if (targetSeats.isEmpty && !isAll) return;
    _markGiftActiveTemporarily();

_addPkPointsForSeats(targetSeats, isAll, cost);

    final bool isFifthMilestone =
        isLucky && fromCombo && (_comboCount % 5 == 0);
    final int burstCount = isFifthMilestone ? 3 : 1;

    setState(() {
      if (!fromCombo) {
        if (isLucky) {
          _comboCount = 1;
          _showComboButton = true;
        } else {
          _comboCount = 0;
          _showComboButton = false;
          _comboTimer?.cancel();
        }
      }

      if (isAll) {
        bool anyOccupied = false;
        for (int i = 0; i < _totalSeats; i++) {
          if (_seats[i] != null) {
            anyOccupied = true;

            for (int b = 0; b < burstCount; b++) {
              _triggerCenterGiftAnimation(
                imageAsset,
                i,
                icon: icon,
                fromCenter: isLucky,
              );
            }
          }
        }
        if (!anyOccupied) {
          _triggerCenterGiftAnimation(
            imageAsset,
            0,
            icon: icon,
            fromCenter: isLucky,
          );
        }
      } else {
        for (final seatIdx in targetSeats) {
          if (seatIdx >= 0 && seatIdx < 30) {

            for (int b = 0; b < burstCount; b++) {
              _triggerCenterGiftAnimation(
                imageAsset,
                seatIdx,
                icon: icon,
                fromCenter: isLucky,
              );
            }
          }
        }
      }
    });

    final List<int> broadcastSeats = isAll
        ? <int>[
            for (int i = 0; i < _totalSeats; i++)
              if (_seats[i] != null) i
          ]
        : targetSeats;
    final int broadcastCount = max(1, broadcastSeats.length);
    final String instantBurstId = existingBurstId.isNotEmpty
        ? existingBurstId
        : "${_resolvedUid}_${DateTime.now().microsecondsSinceEpoch}";
    _lastHandledBurstId = instantBurstId;
    _processedEventIds.add(instantBurstId);

    final Map<String, dynamic> instantPayload = {
      'type': 'gift',
      'burstId': instantBurstId,
      'senderId': _resolvedUid,
      'senderName': _effectiveUserName,
      'giftId': giftId,
      'giftName': name,
      'giftIcon': icon,
      'imageAsset': asset,
      'thumbAsset': imageAsset,
      'multiplier': isLucky ? (luckyMultiplier > 0 ? luckyMultiplier : _comboCount) : 1,
      'seats': broadcastSeats,
      'totalCost': cost * broadcastCount,
      'isLucky': isLucky,
      'wonCoins': wonCoins,
      'luckyMultiplier': luckyMultiplier,
      'ts': DateTime.now().millisecondsSinceEpoch,
    };

    // 1. Sub-100ms simultaneous delivery via Agora Audio Channel Data Stream
    unawaited(_agoraService.sendInstantRoomEvent(instantPayload));

    // 2. Fallback / late-joiner sync via Firestore room document
    FirebaseFirestore.instance.collection('rooms').doc(widget.roomId).set({
      'lastGiftBurst': instantPayload,
    }, SetOptions(merge: true)).catchError((_) {});

    if (isLucky) {
      _lastSentGiftConfig = {
        'giftId': giftId,
        'targetSeats': targetSeats,
        'isAll': isAll,
        'cost': cost,
        'unitPrice': unitPrice,
        'name': name,
        'asset': asset,
        'imageAsset': imageAsset,
        'icon': icon,
        'isLucky': isLucky,
      };
      _startComboTimer();
    } else {
      _lastSentGiftConfig = null;
    }
  }

  void _cleanupAndLeave() {
    if (_hasCleanedUp) return;
    _hasCleanedUp = true;
    _setScreenWakeLock(false);
    _stopMicMinutesTracking();
    _heartbeatTimer?.cancel();
    RoomSessionManager.instance.clearSessionOnly();

    final roomRef =
        FirebaseFirestore.instance.collection('rooms').doc(widget.roomId);
    final Map<String, dynamic> removeSeats = {};
    for (int i = 0; i < 30; i++) {
      bool isMySeat = false;
      if (_seatUids[i] == _resolvedUid) isMySeat = true;
      if (_mySeatIndex == i) isMySeat = true;
      if (isMySeat) {
        removeSeats['$i'] = FieldValue.delete();
      }
    }
    final Map<String, dynamic> cleanupUpdates = {
      'onlineUsers.$_resolvedUid': FieldValue.delete(),
    };
    removeSeats.forEach((k, v) {
      cleanupUpdates['activeSeats.$k'] = v;
    });
    for (int i = 0; i < 30; i++) {
      if (removeSeats.containsKey('$i')) {
        cleanupUpdates['seatGifts.$i'] = 0;
      }
    }
    final bool anyOtherUserOnline = _roomMembersList.any(
        (m) => (m['uid'] ?? '').toString() != _resolvedUid);
    if (!anyOtherUserOnline) {
      cleanupUpdates['isLive'] = false;
      cleanupUpdates['onlineCount'] = 0;
    }
    roomRef.update(cleanupUpdates).catchError((_) {
      if (removeSeats.isNotEmpty) {
        roomRef
            .set({'activeSeats': removeSeats}, SetOptions(merge: true))
            .catchError((_) {});
      }
    });

    _agoraService.leaveRoom();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached && !_hasCleanedUp) {
      _cleanupAndLeave();
    } else if (state == AppLifecycleState.resumed && !_hasCleanedUp) {
      _syncMyRoomPresence();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    appOnlineNotifier.removeListener(_onNetworkStateChanged);
    _agoraService.removeListener(_onAgoraChanged);
    if (!_isMinimizing) {
      _cleanupAndLeave();
    }
    _keepAliveTimer?.cancel();
    _micMinutesTimer?.cancel();
    _transientMarqueeTimer?.cancel();
    _pkTickerTimer?.cancel();
    _luckyWinToastTimer?.cancel();
    _walletSubscription?.cancel();
    _roomLiveSubscription?.cancel();
    _eventsSubscription?.cancel();
    _chatSubscription?.cancel();
    _redPacketSubscription?.cancel();
    for (final t in _seatEmojiTimers) {
      t?.cancel();
    }
    _seatEmojiAnimController.dispose();
    _speakingWaveController.dispose();
    _comboRingController.dispose();
    _entryMarqueeController.dispose();
    _comboTimer?.cancel();
    _audioPlayer.dispose();
    _musicPlayer.dispose();
    _fullscreenAnimStreamController.close();
    for (var g in _activeFlyingGifts) {
      g.controller.dispose();
    }
    _chatController.dispose();
    _chatScrollController.dispose();
    super.dispose();
  }

  bool _isGoldenSeat(int index) {
    return index >= 1 && index <= _goldenSeatsCount;
  }

Color _getSeatFrameColor(int index, bool isOccupied, bool isSpeaking) {
    if (isSpeaking) return kGoldBright;
    if (index == 0) return kGoldBright;
    if (_isGoldenSeat(index)) return kGoldBright;
    if (!isOccupied) return Colors.white38;
    final frame = _seatFrames[index];
    if (frame == 'cyber_neon') return const Color(0xFF00E5FF);
    if (frame == 'emerald_vip') return const Color(0xFF00E676);
    if (frame == 'royal_fire') return const Color(0xFFFFAB00);
    return kMintLive;
  }

  Widget _buildSpeakingRippleRings(double seatDimension) {
    final double maxRingSize = seatDimension * 1.26;
    final double offset = -(maxRingSize - seatDimension) / 2;

    return Positioned(
      left: offset,
      top: offset,
      width: maxRingSize,
      height: maxRingSize,
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _speakingWaveController,
          builder: (context, child) {
            final double w1 = _speakingWaveController.value;
            final double w2 = (_speakingWaveController.value + 0.5) % 1.0;

            final double size1 = seatDimension * (1.0 + (0.25 * w1));
            final double size2 = seatDimension * (1.0 + (0.25 * w2));
            final double op1 = (0.85 * (1.0 - w1)).clamp(0.0, 1.0);
            final double op2 = (0.85 * (1.0 - w2)).clamp(0.0, 1.0);

            return Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: size1,
                  height: size1,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: kGoldBright.withOpacity(op1),
                      width: 1.6,
                    ),
                  ),
                ),
                Container(
                  width: size2,
                  height: size2,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: kGoldBright.withOpacity(op2),
                      width: 1.4,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildSingleSeat({
    required int index,
    required double seatDimension,
    required double nameFontSize,
    required double badgeFontSize,
  }) {
    final occupier = _seats[index];
    final isOccupied = occupier != null;
    final isMuted = _seatMutes[index];
    final isSpeaking =
        isOccupied && !isMuted && _speakingSeatIndices.contains(index);
    final giftsCount = _seatGifts[index];
    final bool isHostSeat = index == 0;
    final bool isCrownSeat = _isGoldenSeat(index);
    final Color frameColor = _getSeatFrameColor(index, isOccupied, isSpeaking);
    final bool hasCustomFrame = isOccupied && _seatFrames[index] != 'default';

    bool showGlow = false;
    if (isSpeaking) showGlow = true;
    if (hasCustomFrame) showGlow = true;
    if (isCrownSeat) showGlow = true;
    if (isHostSeat) showGlow = true;

    final ImageProvider? seatAvatarImg =
        isOccupied ? _resolveAvatarProvider(_seatAvatars[index]) : null;

    bool isGoldName = false;
    if (isCrownSeat) isGoldName = true;
    if (isHostSeat) isGoldName = true;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _handleSeatTap(index),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              if (isSpeaking) _buildSpeakingRippleRings(seatDimension),
              if (isHostSeat)

Positioned(
                  top: -seatDimension * 0.22,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFFFD700), Color(0xFFFF8F00)],
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      "HOST",
                      style: TextStyle(
                        color: Colors.black,
                        fontSize: (seatDimension * 0.16).clamp(6.5, 9.5),
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              if (isCrownSeat)
                Positioned(
                  top: -seatDimension * 0.22,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 0.5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1A1205),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: kGoldBright, width: 0.9),
                    ),
                    child: Text(
                      "👑",
                      style: TextStyle(
                          fontSize: (seatDimension * 0.20).clamp(7.5, 12.0)),
                    ),
                  ),
                ),
              Builder(
                builder: (context) {
                  final int seatVip =
                      (_mySeatIndex == index && _myVipLevel > 0)
                          ? _myVipLevel
                          : _seatVipLevels[index];
                  final Widget innerSeatChild = seatAvatarImg != null
                      ? ClipOval(
                          child: Image(
                            image: seatAvatarImg,
                            width: seatDimension,
                            height: seatDimension,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                          ),
                        )
                      : Center(
                          child: Icon(
                            isOccupied
                                ? Icons.person
                                : (isHostSeat
                                    ? Icons.lock_person_rounded
                                    : (_lockedSeats.contains(index)
                                        ? Icons.lock_rounded
                                        : (_allMicsClosed
                                            ? Icons.lock_outline
                                            : Icons.chair_rounded))),
                            color: isOccupied
                                ? frameColor
                                : (isHostSeat
                                    ? kGoldBright
                                    : (isCrownSeat
                                        ? kGoldBright
                                        : kGoldBright.withOpacity(0.72))),
                            size: seatDimension * 0.45,
                          ),
                        );

                  if (isOccupied && seatVip > 0) {
                    return KeyedSubtree(
                      key: _seatKeys[index],
                      child: VipAvatarFrame(
                        vipLevel: seatVip,
                        size: seatDimension,
                        showBadge: false,
                        child: Container(
                          color: const Color(0xFF120D08),
                          child: innerSeatChild,
                        ),
                      ),
                    );
                  }

                  return Container(
                    key: _seatKeys[index],
                    width: seatDimension,
                    height: seatDimension,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: isOccupied
                            ? const [Color(0xFF2D2216), Color(0xFF120D08)]
                            : (isHostSeat
                                ? [
                                    const Color(0xFF4A330D),
                                    const Color(0xFF1E1405),
                                  ]
                                : (isCrownSeat
                                    ? [
                                        const Color(0xFF3A2A10)
                                            .withOpacity(0.75),
                                        const Color(0xFF1A1308)
                                            .withOpacity(0.85),
                                      ]
                                    : [
                                        Colors.white.withOpacity(0.11),
                                        Colors.black.withOpacity(0.32),
                                      ])),
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      border: Border.all(
                        color: frameColor,
                        width: isSpeaking
                            ? 2.6
                            : (isHostSeat
                                ? 2.2
                                : (hasCustomFrame
                                    ? 2.4
                                    : (isCrownSeat
                                        ? 1.8
                                        : (isOccupied ? 1.9 : 1.2)))),
                      ),
                      boxShadow: [
                        if (showGlow)
                          BoxShadow(
                            color: frameColor.withOpacity(0.5),
                            blurRadius: 9,
                            spreadRadius: 1,
                          )
                        else
                          BoxShadow(
                            color: Colors.black.withOpacity(0.35),
                            blurRadius: 5,
                            offset: const Offset(0, 2),
                          ),
                      ],
                    ),
                    child: innerSeatChild,
                  );
                },
              ),
              if (isOccupied && _seatActiveEmoji[index] > 0)
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _seatEmojiAnimController,
                      builder: (context, child) {
                        final double t = _seatEmojiAnimController.value;
                        final double scale = 0.94 + (0.16 * sin(t * pi));
                        final double angle = 0.14 * sin(t * 2 * pi);
                        final double dy = -3.0 * sin(t * pi);
                        return Transform.translate(
                          offset: Offset(0, dy),
                          child: Transform.rotate(
                            angle: angle,
                            child: Transform.scale(
                              scale: scale,
                              child: child,
                            ),
                          ),
                        );
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: kGoldBright.withOpacity(0.65),
                              blurRadius: 10,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                        child: ClipOval(
                          child: Image.asset(
                            "assets/emojis/${_seatActiveEmoji[index]}.jpg",
                            width: seatDimension,
                            height: seatDimension,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (isOccupied)
                Positioned(
                  bottom: -2,
                  right: -2,
                  child: Container(
                    padding: EdgeInsets.all(seatDimension * 0.05),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color:
                          isMuted ? Colors.redAccent : const Color(0xFF00C853),
                      border: Border.all(color: kRoomBgBottom, width: 1.2),
                    ),
                    child: Icon(
                      isMuted ? Icons.mic_off : Icons.mic,
                      size: (seatDimension * 0.22).clamp(9.0, 15.0),
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 3),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              isOccupied ? occupier : "${index + 1}",
              style: TextStyle(
                color: isOccupied
                    ? Colors.white
                    : (isGoldName ? kGoldBright : Colors.white70),
                fontSize: nameFontSize,
                fontWeight: FontWeight.w800,
                height: 1.05,
                shadows: const [
                  Shadow(
                    color: Colors.black87,
                    blurRadius: 3,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Container(
            margin: const EdgeInsets.only(top: 2.0),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: giftsCount > 0
                  ? kGoldBlackBottom
                  : Colors.black.withOpacity(0.38),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: giftsCount > 0
                    ? kGoldBright
                    : kGoldBorder.withOpacity(0.45),
                width: 0.8,
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text("🎁", style: TextStyle(fontSize: badgeFontSize * 0.90)),

const SizedBox(width: 2),
                  Text(
                    "$giftsCount",
                    style: TextStyle(
                      color: giftsCount > 0 ? kGoldBright : Colors.white70,
                      fontSize: badgeFontSize,
                      fontWeight: FontWeight.bold,
                      height: 1.0,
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

  Widget _buildTopLuckyWinnerMarquee() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 2),
      child: Row(
        children: [
          if (_transientMarqueeBanner != null)
            Expanded(
              child: Container(
                margin: const EdgeInsets.only(right: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF78350F), Color(0xFFB45309)],
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: kGoldBright, width: 1.1),
                ),
                child: Text(
                  _transientMarqueeBanner!,
                  style: const TextStyle(
                    color: Color(0xFFFEF08A),
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            )
          else
            const Spacer(),
          GestureDetector(
            onTap: _showRoomMembersSheet,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
              decoration: BoxDecoration(
                color: kGlassDark.withOpacity(0.95),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kMintLive, width: 1.1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.people_alt_rounded,
                      color: kMintLive, size: 14),
                  const SizedBox(width: 4),
                  Text(
                    "${max(1, _roomMembersList.length)}",
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w900,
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

  void _showRoomMembersSheet() {
    final members = _roomMembersList.isNotEmpty
        ? _roomMembersList
        : [_buildMyPresencePayload()];

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return Container(
          height: MediaQuery.of(context).size.height * 0.62,
          decoration: const BoxDecoration(
            color: Color(0xFF101C2C),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(
              top: BorderSide(color: kGoldBright, width: 1.5),
            ),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
                child: Row(
                  children: [
                    const Icon(Icons.people_alt_rounded,
                        color: kMintLive, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      "Room Members (${members.length})",
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close_rounded,
                          color: Colors.white70, size: 22),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Colors.white12),
              Expanded(
                child: ListView.separated(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.all(14),
                  itemCount: members.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final m = members[index];
                    final String mUid = (m['uid'] ?? '').toString();
                    final String mName = (m['name'] ?? 'User').toString();
                    final int mNumId = (m['numericId'] as num?)?.toInt() ?? 0;
                    final int mVip = (m['vipLevel'] as num?)?.toInt() ?? 0;
                    final int mSeat = (m['seatIndex'] as num?)?.toInt() ?? -1;
                    final String mAvatar = (m['avatar'] ?? '').toString();
                    final ImageProvider? avatarProvider =
                        _resolveAvatarProvider(mAvatar);
                    final bool isMe = mUid == _resolvedUid;

                    return Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: kGlassCard,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: mSeat >= 0
                              ? kGoldBorder.withOpacity(0.6)
                              : Colors.white12,
                        ),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 21,
                            backgroundColor: kGoldBlackBottom,
                            backgroundImage: avatarProvider,
                            child: avatarProvider == null
                                ? const Icon(Icons.person,
                                    color: kGoldBright, size: 22)
                                : null,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        isMe ? "$mName (You)" : mName,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (mVip > 0) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: kGoldBright,
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          "VIP$mVip",
                                          style: const TextStyle(
                                            color: Colors.black,
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Row(
                                  children: [
                                    if (mNumId > 0)
                                      GestureDetector(
                                        onTap: () {
                                          Clipboard.setData(ClipboardData(
                                              text: mNumId.toString()));
                                          Navigator.pop(ctx);
                                          ScaffoldMessenger.of(this.context)
                                              .showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                  "ID $mNumId copied! Paste in Agency to recruit."),
                                              duration:
                                                  const Duration(seconds: 2),
                                            ),
                                          );
                                        },
                                        child: Container(
                                          margin:
                                              const EdgeInsets.only(right: 6),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 1.5),
                                          decoration: BoxDecoration(
                                            color:
                                                kGoldBright.withOpacity(0.15),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            border: Border.all(
                                                color: kGoldBright
                                                    .withOpacity(0.65),
                                                width: 0.8),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                "ID: $mNumId",
                                                style: const TextStyle(
                                                  color: kGoldBright,
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                              const SizedBox(width: 3),
                                              const Icon(Icons.copy_rounded,
                                                  color: kGoldBright,
                                                  size: 11),
                                            ],
                                          ),
                                        ),
                                      ),
                                    Flexible(
                                      child: Text(
                                        mSeat >= 0
                                            ? (mSeat == 0
                                                ? "👑 Host Seat"
                                                : "🎙️ Seat ${mSeat + 1}")
                                            : "🎧 Listening",
                                        style: TextStyle(
                                          color: mSeat >= 0
                                              ? kMintLive
                                              : Colors.white54,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (!isMe && mUid.isNotEmpty) ...[
                            IconButton(
                              tooltip: "Chat",
                              icon: const Icon(Icons.chat_bubble_rounded,
                                  color: kMintLive, size: 19),
                              onPressed: () {
                                Navigator.pop(ctx);
                                Navigator.push(
                                  this.context,
                                  MaterialPageRoute(
                                    builder: (_) => DirectChatScreen(
                                      myUid: _resolvedUid,
                                      peerUid: mUid,
                                      peerName: mName,
                                      peerAvatar: mAvatar,
                                    ),
                                  ),
                                );
                              },
                            ),
                            if (mSeat >= 0)
                              IconButton(
                                tooltip: "Send Gift",
                                icon: const Icon(Icons.card_giftcard_rounded,
                                    color: kGoldBright, size: 20),
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _openGiftSheet(preselectSeat: mSeat);
                                },
                              ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPkScoreboard() {
    if (_pkData == null || _pkData!['active'] != true) {
      return const SizedBox.shrink();
    }

final int rScore = (_pkData!['redScore'] as num?)?.toInt() ?? 0;
    final int bScore = (_pkData!['blueScore'] as num?)?.toInt() ?? 0;
    final int total = rScore + bScore;
    final double redRatio =
        total == 0 ? 0.5 : (rScore / total).clamp(0.15, 0.85);
    final int mins = _pkSecondsLeft ~/ 60;
    final int secs = _pkSecondsLeft % 60;
    final String timeStr =
        "${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}";

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: kGoldBlackBottom.withOpacity(0.9),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kGoldBright, width: 1.2),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                "${_pkData!['redName'] ?? 'Red'}: $rScore",
                style: const TextStyle(
                    color: Colors.redAccent,
                    fontSize: 11,
                    fontWeight: FontWeight.bold),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: kGoldBright,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  "PK $timeStr",
                  style: const TextStyle(
                      color: Colors.black,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w900),
                ),
              ),
              Text(
                "$bScore :${_pkData!['blueName'] ?? 'Blue'}",
                style: const TextStyle(
                    color: Color(0xFF448AFF),
                    fontSize: 11,
                    fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 7,
              child: Row(
                children: [
                  Expanded(
                    flex: (redRatio * 100).round(),
                    child: Container(color: Colors.redAccent),
                  ),
                  Expanded(
                    flex: ((1.0 - redRatio) * 100).round(),
                    child: Container(color: const Color(0xFF2979FF)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMusicMiniBar() {
    if (_musicData == null || _musicData!['isPlaying'] != true) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: kGlassDark.withOpacity(0.9),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFF4081), width: 1),
      ),
      child: Row(
        children: [
          const Icon(Icons.music_note, color: Color(0xFFFF4081), size: 16),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              "Playing: ${_musicData!['trackTitle'] ?? 'Room Music'}",
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (_isAdminUser)
            GestureDetector(

onTap: () async {
                await FirebaseFirestore.instance
                    .collection('rooms')
                    .doc(widget.roomId)
                    .set({
                  'musicState': {'isPlaying': false}
                }, SetOptions(merge: true));
              },
              child: const Icon(Icons.stop_circle,
                  color: Colors.redAccent, size: 18),
            ),
        ],
      ),
    );
  }

  Widget _buildChatFilterPill(String label, int tabIdx) {
    final bool active = _chatFilterIndex == tabIdx;
    return GestureDetector(
      onTap: () => setState(() => _chatFilterIndex = tabIdx),
      child: Container(
        width: 44,
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(vertical: 5),
        decoration: BoxDecoration(
          color: active ? kGoldBright : Colors.black.withOpacity(0.45),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? kGoldBright : Colors.white24,
            width: 1,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: active ? Colors.black : Colors.white70,
              fontSize: 10.5,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomActionDock() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      decoration: BoxDecoration(
        color: kRoomBgBottom.withOpacity(0.95),
        border: Border(
          top: BorderSide(color: Colors.white.withOpacity(0.08), width: 1),
        ),
      ),
      child: Row(
        children: [
          if (_mySeatIndex != null) ...[
            GestureDetector(
              onTap: _toggleMute,
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _isMuted
                      ? Colors.redAccent.withOpacity(0.22)
                      : kMintLive.withOpacity(0.22),
                  border: Border.all(
                    color: _isMuted ? Colors.redAccent : kMintLive,
                    width: 1.4,
                  ),
                ),
                child: Icon(
                  _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                  color: _isMuted ? Colors.redAccent : kMintLive,
                  size: 20,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.11),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: Colors.white.withOpacity(0.16),
                  width: 1,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _chatController,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: const InputDecoration(
                        hintText: "Say Hello",
                        hintStyle:
                            TextStyle(color: Colors.white60, fontSize: 13),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                      onSubmitted: (_) => _sendMessage(),
                    ),

),
                  GestureDetector(
                    onTap: _showSeatEmojiPicker,
                    child: const Padding(
                      padding: EdgeInsets.only(right: 6),
                      child: Icon(
                        Icons.emoji_emotions_rounded,
                        color: kGoldBright,
                        size: 20,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: _sendMessage,
                    child: const Icon(
                      Icons.send_rounded,
                      color: kMintLive,
                      size: 18,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: _showMiniGamesSheet,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [Color(0xFFA855F7), Color(0xFF6D28D9)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF7C3AED).withOpacity(0.45),
                    blurRadius: 6,
                  ),
                ],
              ),
              child: const Icon(
                Icons.sports_esports_rounded,
                color: Colors.white,
                size: 22,
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            key: _giftDockBtnKey,
            onTap: () => _openGiftSheet(),
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [Color(0xFFFBBF24), Color(0xFFEA580C)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border.all(color: const Color(0xFFFEF08A), width: 1.4),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFF59E0B).withOpacity(0.55),
                    blurRadius: 8,
                  ),
                ],
              ),
              child: const Icon(
                Icons.card_giftcard_rounded,
                color: Colors.white,
                size: 22,
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: _openMessagesInbox,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [Color(0xFF38BDF8), Color(0xFF10B981)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF0EA5E9).withOpacity(0.4),
                    blurRadius: 6,
                  ),
                ],
              ),
              child: const Icon(
                Icons.forum_rounded,
                color: Colors.white,
                size: 20,
              ),
            ),
          ),
          const SizedBox(width: 6),
          GreenSupportRoomButton(
            userName: _effectiveUserName,
            userUid: _resolvedUid,
            userNumericId: _myAgoraUid > 0 ? _myAgoraUid : widget.userNumericId,
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: _openRoomToolsMenu,
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withOpacity(0.13),
                border: Border.all(
                  color: Colors.white.withOpacity(0.22),
                  width: 1,
                ),
              ),
              child: const Icon(
                Icons.grid_view_rounded,
                color: Colors.white,
                size: 19,
              ),
            ),
          ),
        ],
      ),
    );
  }

dynamic _buildSeatedUsersList() {
    dynamic dynVal = '';
    final sampleItem = {'seatIndex': 0, 'uid': dynVal, 'name': ''};
    final list = [sampleItem]..clear();
    for (int i = 0; i < _totalSeats; i++) {
      if (_seats[i] != null) {
        list.add({
          'seatIndex': i,
          'uid': _seatUids[i] ?? '',
          'name': _seats[i]!,
        });
      }
    }
    return list;
  }

  List<Color> _resolveRoomThemeColors() {
    final String activeT =
        _roomTheme.isNotEmpty ? _roomTheme : _equippedTheme;
    if (activeT == 'theme_royal_gold') {
      return const [Color(0xFF3B240B), Color(0xFF5C3811), Color(0xFF1A0F04)];
    }
    if (activeT == 'theme_cyber_city') {
      return const [Color(0xFF1E1B4B), Color(0xFF312E81), Color(0xFF090D16)];
    }
    if (activeT == 'theme_ocean_pearl') {
      return const [Color(0xFF0C4A6E), Color(0xFF0369A1), Color(0xFF041C2C)];
    }
    if (activeT == 'theme_sakura') {
      return const [Color(0xFF500724), Color(0xFF831843), Color(0xFF1F0510)];
    }
    return const [kRoomBgTop, kRoomBgMid, kRoomBgBottom];
  }

  @override
  Widget build(BuildContext context) {
    final int comboTier = (_comboCount ~/ 5) + 1;
    final double comboScale =
        (1.0 + ((comboTier - 1) * 0.08)).clamp(1.0, 1.45);
    final int onlineListeners = max(1, _roomMembersList.length);
    final int displaySeatsCount = _totalSeats.clamp(6, 30);
    final int cols = 6;
    final int rows = (displaySeatsCount / cols).ceil();

    final List<RoomChatMessage> filteredMessages = _messages.where((m) {
      if (_chatFilterIndex == 1) return m.isSystem;
      if (_chatFilterIndex == 2) return !m.isSystem;
      return true;
    }).toList();

    final String announcementBody = _effectiveAnnouncement;

    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) {
        if (!didPop && !_isMinimizing) {
          _minimizeRoom();
        }
      },
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: _resolveRoomThemeColors(),
            stops: const [0.0, 0.45, 1.0],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: SafeArea(
            child: Stack(
              key: _roomStackKey,
              children: [
                Column(
                  children: [
                    // 1. Top Header Bar (Avatar + Title + ID + Share/Minimize/Exit)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.fromLTRB(3, 3, 10, 3),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.35),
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
                                    color: const Color(0xFF14110E),
                                    border: Border.all(
                                        color: kGoldBright, width: 1.5),
                                  ),
                                  child: const Center(
                                    child: Text("👑",
                                        style: TextStyle(fontSize: 16)),
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      children: [
                                        ConstrainedBox(
                                          constraints: const BoxConstraints(
                                              maxWidth: 120),
                                          child: Text(
                                            _liveRoomTitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        if (_roomPassword != null) ...[
                                          const SizedBox(width: 4),
                                          const Icon(Icons.lock,
                                              color: kGoldBright, size: 11),
                                        ],
                                      ],
                                    ),
                                    Text(
                                      "ID:${widget.userNumericId > 0 ? widget.userNumericId : _myUid}",
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (_pkData != null && _pkData!['active'] == true) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFF991B1B),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: kGoldBright),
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
                          GestureDetector(
                            onTap: () {
                              Clipboard.setData(ClipboardData(
                                  text:
                                      "Join my room: $_liveRoomTitle (${widget.roomId})"));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text("Room link copied!")),
                              );
                            },
                            child: const Padding(
                              padding: EdgeInsets.all(5),
                              child: Icon(Icons.share_rounded,
                                  color: Colors.white, size: 19),
                            ),
                          ),
                          const SizedBox(width: 6),
                          GestureDetector(
                            onTap: _minimizeRoom,
                            child: const Padding(
                              padding: EdgeInsets.all(5),
                              child: Icon(Icons.check_box_outline_blank_rounded,
                                  color: Colors.white, size: 19),
                            ),
                          ),
                          const SizedBox(width: 6),
                          GestureDetector(
                            onTap: () {
                              _cleanupAndLeave();
                              Navigator.pop(context);
                            },
                            child: const Padding(
                              padding: EdgeInsets.all(5),
                              child: Icon(Icons.close_rounded,
                                  color: Colors.white, size: 20),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // 2. Sub-Header Pills (Coins Pill, Points/Flame Pill, Avatar + Count)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.35),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                  color: Colors.white.withOpacity(0.14),
                                  width: 0.8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.monetization_on,
                                    color: kGoldBright, size: 13),
                                const SizedBox(width: 4),
                                Text(
                                  "$_myCoins",
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Icon(Icons.chevron_right,
                                    color: Colors.white54, size: 13),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.35),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                  color: Colors.white.withOpacity(0.14),
                                  width: 0.8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.local_fire_department_rounded,
                                    color: Color(0xFFEC4899), size: 13),
                                const SizedBox(width: 3),
                                Text(
                                  "$_myPoints",
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Icon(Icons.chevron_right,
                                    color: Colors.white54, size: 13),
                              ],
                            ),
                          ),
                          const Spacer(),
                          GestureDetector(
                            onTap: _showRoomMembersSheet,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 26,
                                  height: 26,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: const Color(0xFF1F1710),
                                    border: Border.all(
                                        color: kGoldBright, width: 1.2),
                                  ),
                                  child: const Center(
                                    child: Text("👑",
                                        style: TextStyle(fontSize: 12)),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(0.42),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    "$onlineListeners",
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    if (_transientMarqueeBanner != null)
                      _buildTopLuckyWinnerMarquee(),
                    _buildPkScoreboard(),
                    _buildMusicMiniBar(),

                    // 3. 30-Seat Grid (6 columns x 5 rows matching screenshot)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8.0, vertical: 4.0),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: List.generate(rows, (r) {
                            return Expanded(
                              child: Row(
                                children: List.generate(cols, (c) {
                                  final int seatIdx = (r * cols) + c;
                                  if (seatIdx >= displaySeatsCount) {
                                    return const Expanded(
                                        child: SizedBox.shrink());
                                  }
                                  return Expanded(
                                    child: Center(
                                      child: _buildSingleSeat(
                                        index: seatIdx,
                                        seatDimension: 42.0,
                                        nameFontSize: 10.5,
                                        badgeFontSize: 8.5,
                                      ),
                                    ),
                                  );
                                }),
                              ),
                            );
                          }),
                        ),
                      ),
                    ),

                    // 4. Filter Tabs (All / Room / Chat) + Announcement + Chat + Right Task/Chest Stack
                    SizedBox(
                      height: 184,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(left: 8, bottom: 10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  vertical: 5, horizontal: 3),
                              decoration: BoxDecoration(
                                color: Colors.black.withOpacity(0.35),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _buildChatFilterPill("All", 0),
                                  _buildChatFilterPill("Room", 1),
                                  _buildChatFilterPill("Chat", 2),
                                ],
                              ),
                            ),
                          ),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(left: 8, right: 6),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  GestureDetector(
                                    onTap: () {
                                      setState(() {
                                        _isChatExpanded = !_isChatExpanded;
                                      });
                                    },
                                    child: Container(
                                      width: double.infinity,
                                      margin: const EdgeInsets.only(bottom: 6),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 11, vertical: 8),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF231C16)
                                            .withOpacity(0.82),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            "Announcement",
                                            style: TextStyle(
                                              color: Color(0xFFE0B468),
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            announcementBody,
                                            maxLines: 4,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11.5,
                                              height: 1.28,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: ListView.builder(
                                      controller: _chatScrollController,
                                      reverse: true,
                                      itemCount: filteredMessages.length,
                                      itemBuilder: (context, index) {
                                        final item = filteredMessages[
                                            filteredMessages.length - 1 - index];
                                        return Padding(
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 2.0),
                                          child: Align(
                                            alignment: Alignment.centerLeft,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 4),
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
                                                      color: const Color(
                                                          0xFF16A34A),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8),
                                                    ),
                                                    child: Text(
                                                      "▲ $_myLevel",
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
                                                      item.isSystem
                                                          ? item.message
                                                          : "${item.sender} ${item.message}",
                                                      style: TextStyle(
                                                        color: item.isSystem
                                                            ? kGoldBright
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
                            padding:
                                const EdgeInsets.only(right: 10, bottom: 6),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                GestureDetector(
                                  onTap: () {
                                    setState(() {
                                      _isChatExpanded = !_isChatExpanded;
                                    });
                                  },
                                  child: Container(
                                    width: 24,
                                    height: 20,
                                    margin: const EdgeInsets.only(bottom: 4),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withOpacity(0.35),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(
                                      _isChatExpanded
                                          ? Icons.keyboard_arrow_down_rounded
                                          : Icons.keyboard_arrow_up_rounded,
                                      color: Colors.white70,
                                      size: 16,
                                    ),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => const TaskScreen(),
                                      ),
                                    );
                                  },
                                  child: Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      color: const Color(0xFF15803D)
                                          .withOpacity(0.45),
                                      border: Border.all(
                                          color: Colors.white24, width: 1),
                                    ),
                                    child: const Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text("💵",
                                            style: TextStyle(
                                                fontSize: 18, height: 1.05)),
                                        Text(
                                          "Task",
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 8,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                GestureDetector(
                                  onTap: _showMiniGamesSheet,
                                  child: Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      color: const Color(0xFF9A3412)
                                          .withOpacity(0.45),
                                      border: Border.all(
                                          color: Colors.white24, width: 1),
                                    ),
                                    child: const Center(
                                      child: Text("🧰",
                                          style: TextStyle(fontSize: 20)),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                GestureDetector(
                                  onTap: _showMiniGamesSheet,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withOpacity(0.45),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Text(
                                      "•••",
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: 9,
                                        letterSpacing: 1,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    // 5. Bottom Action Dock
                    _buildBottomActionDock(),
                  ],
                ),

                if (_entryBannerText != null)
                  Positioned(
                    bottom: 66,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: SlideTransition(
                        position: _entryMarqueeAnimation,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 7),
                            decoration: BoxDecoration(
                              color: const Color(0xFF2B1803).withOpacity(0.92),
                              borderRadius: BorderRadius.circular(20),
                              border:
                                  Border.all(color: kGoldBright, width: 1.5),
                            ),
                            child: Text(
                              "[$_entryBannerLevel] $_entryBannerText",
                              style: const TextStyle(
                                color: kGoldBright,
                                fontWeight: FontWeight.w900,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                if (_luckyWinToast != null)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 12),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.85),
                            borderRadius: BorderRadius.circular(20),
                            border:
                                Border.all(color: kGoldBright, width: 2.0),
                          ),
                          child: Text(
                            _luckyWinToast!,
                            style: const TextStyle(
                              color: kGoldBright,
                              fontWeight: FontWeight.w900,
                              fontSize: 18,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                if (_activeRedPacket != null)
                  Positioned(
                    right: 14,
                    bottom: 124,
                    child: GestureDetector(
                      onTap: _claimRedPacket,
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFEF4444), Color(0xFFB91C1C)],
                          ),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: kGoldBright, width: 1.5),
                        ),
                        child: const Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text("🧧", style: TextStyle(fontSize: 22)),
                            Text(
                              "Grab",
                              style: TextStyle(
                                color: kGoldBright,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                if (_showComboButton)
                  Positioned(
                    right: 16,
                    bottom: 66,
                    child: Transform.scale(
                      scale: comboScale,
                      child: GestureDetector(
                        onTap: _onComboTapped,
                        child: Container(
                          width: 60,
                          height: 60,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const RadialGradient(
                              colors: [Color(0xFFFFF59D), Color(0xFFF59E0B)],
                            ),
                            border: Border.all(color: Colors.white, width: 2.0),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Text(
                                "COMBO",
                                style: TextStyle(
                                  color: Colors.black,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              Text(
                                "x$_comboCount",
                                style: const TextStyle(
                                  color: Color(0xFF7C2D12),
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                ..._activeFlyingGifts.map((fg) {
                  return AnimatedBuilder(
                    key: ValueKey(fg.id),
                    animation: fg.flightAnimation,
                    builder: (context, child) {
                      final double t = fg.flightAnimation.value;
                      final double arcLift = -sin(t * pi) * 32.0;
                      final double curX = fg.startOffset.dx +
                          ((fg.endOffset.dx - fg.startOffset.dx) * t) -
                          28.0;
                      final double curY = fg.startOffset.dy +
                          ((fg.endOffset.dy - fg.startOffset.dy) * t) +
                          arcLift -
                          28.0;
                      final double scale = 1.25 - (0.35 * t);

                      return Positioned(
                        left: curX,
                        top: curY,
                        child: IgnorePointer(
                          child: Transform.scale(
                            scale: scale,
                            child: child,
                          ),
                        ),
                      );
                    },
                    child: fg.imageAsset.isNotEmpty
                        ? Image.asset(
                            fg.imageAsset,
                            width: 54,
                            height: 54,
                            fit: BoxFit.contain,
                            errorBuilder: (ctx, err, stack) => Text(
                              fg.icon,
                              style: const TextStyle(fontSize: 36),
                            ),
                          )
                        : Text(
                            fg.icon,
                            style: const TextStyle(fontSize: 36),
                          ),
                  );
                }),

                FullscreenGiftAnimator(
                  giftStream: _fullscreenAnimStreamController.stream,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
class SupportRoomScreen extends StatefulWidget {
  static const String supportRoomId = "100089";
  static const String supportRoomTitle = "Support Room";

  final String? roomId;
  final String? roomTitle;
  final String? userName;
  final String? userUid;
  final int? userNumericId;

  const SupportRoomScreen({
    super.key,
    this.roomId,
    this.roomTitle,
    this.userName,
    this.userUid,
    this.userNumericId,
  });

  static Future<void> open(
    BuildContext context, {
    String? userName,
    String? userUid,
    int? userNumericId,
  }) {
    return Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SupportRoomScreen(
          roomId: supportRoomId,
          roomTitle: supportRoomTitle,
          userName: userName,
          userUid: userUid,
          userNumericId: userNumericId,
        ),
      ),
    );
  }

  @override
  State<SupportRoomScreen> createState() => _SupportRoomScreenState();
}

class _SupportRoomScreenState extends State<SupportRoomScreen> {
  static const Color kBgTop = Color(0xFF062318);
  static const Color kBgBottom = Color(0xFF03110C);
  static const Color kEmeraldBright = Color(0xFF16A34A);
  static const Color kEmeraldLight = Color(0xFF4ADE80);
  static const Color kGoldAccent = Color(0xFFFFD700);
  static const Color kCardBg = Color(0xFF0B2E20);

  final AgoraService _agoraService = AgoraService();
  final User? _currentUser = FirebaseAuth.instance.currentUser;
  final TextEditingController _msgCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();

  String get _roomId {
    final raw = widget.roomId?.trim();
    if (raw != null && raw.isNotEmpty) return raw;
    return SupportRoomScreen.supportRoomId;
  }

  String get _roomTitle {
    final raw = widget.roomTitle?.trim();
    if (raw != null && raw.isNotEmpty) return raw;
    return SupportRoomScreen.supportRoomTitle;
  }

  String get _myUid {
    if (_currentUser != null) return _currentUser!.uid;
    final raw = widget.userUid?.trim();
    if (raw != null && raw.isNotEmpty) return raw;
    return "guest_$_myNumericId";
  }

  int get _myNumericId {
    if (widget.userNumericId != null && widget.userNumericId! > 0) {
      return widget.userNumericId!;
    }
    if (_currentUser != null) {
      return (_currentUser!.uid.hashCode.abs() % 899999) + 100000;
    }
    return 100089;
  }

  String _myDisplayName = "User";
  bool _isStaffAdmin = false;
  bool _isMicMuted = true;
  bool _isVoiceConnected = false;
  int? _mySeatIndex;
  bool _hasRequestedMic = false;

  final List<String?> _seatNames = List.filled(7, null);
  final List<String?> _seatUids = List.filled(7, null);
  final List<bool> _seatMuted = List.filled(7, false);
  final Set<String> _approvedMicUids = {};
  final Set<String> _micRequests = {};
  final List<Map<String, dynamic>> _messages = [];

  StreamSubscription<DocumentSnapshot>? _roomSub;
  StreamSubscription<QuerySnapshot>? _chatSub;

  @override
  void initState() {
    super.initState();
    _myDisplayName = (widget.userName?.trim().isNotEmpty == true)
        ? widget.userName!.trim()
        : (_currentUser?.displayName?.trim().isNotEmpty == true
            ? _currentUser!.displayName!.trim()
            : "User");
    _bootSupportRoom();
  }

  Future<void> _bootSupportRoom() async {
    await _loadUserRole();
    await _initAgoraVoice();
    _listenToRoom();
    _listenToChat();
  }

  Future<void> _loadUserRole() async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(_myUid)
          .get();
      if (!mounted || !snap.exists || snap.data() == null) return;
      final d = snap.data()!;
      final String name = (d['name'] ?? d['nickname'] ?? '').toString().trim();
      final bool adminFlag = d['isAdmin'] == true ||
          d['isSupportAdmin'] == true ||
          (d['role'] ?? '').toString().toLowerCase() == 'admin' ||
          (d['role'] ?? '').toString().toLowerCase() == 'support';
      setState(() {
        if (name.isNotEmpty) _myDisplayName = name;
        _isStaffAdmin = adminFlag;
      });
    } catch (_) {}
  }

  Future<void> _initAgoraVoice() async {
    try {
      await Permission.microphone.request();
      await _agoraService.initEngine(
        onUserJoined: (_) {},
        onUserOffline: (_) {},
        onVolumeChanged: (_) {},
      );
      if (_agoraService.engine != null) {
        await _agoraService.joinRoom(
          channelId: _roomId,
          uid: _myNumericId,
          isSpeaker: false,
          roomTitle: _roomTitle,
          seatCount: 7,
        );
        await _agoraService.setMicrophoneMute(true);
        if (mounted) {
          setState(() {
            _isVoiceConnected = true;
            _isMicMuted = true;
          });
        }
      }
    } catch (_) {}
  }

  void _listenToRoom() {
    _roomSub = FirebaseFirestore.instance
        .collection('rooms')
        .doc(_roomId)
        .snapshots()
        .listen((snap) {
      if (!mounted || !snap.exists || snap.data() == null) return;
      final data = snap.data()!;

      final List<String?> nextNames = List.filled(7, null);
      final List<String?> nextUids = List.filled(7, null);
      final List<bool> nextMuted = List.filled(7, false);
      int? foundSeat;

      if (data['activeSeats'] is Map) {
        final map = data['activeSeats'] as Map;
        for (int i = 0; i < 7; i++) {
          final entry = map['$i'];
          if (entry is Map) {
            final String uid = (entry['uid'] ?? '').toString();
            final String name = (entry['name'] ?? 'User').toString();
            final bool muted = entry['isMuted'] == true;
            if (uid.isNotEmpty) {
              nextNames[i] = name;
              nextUids[i] = uid;
              nextMuted[i] = muted;
              if (uid == _myUid) {
                foundSeat = i;
                _isMicMuted = muted;
              }
            }
          }
        }
      }

      final Set<String> approved = {};
      if (data['approvedMicUids'] is List) {
        for (final u in (data['approvedMicUids'] as List)) {
          approved.add(u.toString());
        }
      }

      final Set<String> reqs = {};
      if (data['micRequests'] is Map) {
        (data['micRequests'] as Map).forEach((k, v) {
          if (v is Map) {
            reqs.add(k.toString());
          }
        });
      }

      final bool wasOnSeat = _mySeatIndex != null;
      final bool isNowOnSeat = foundSeat != null;

      setState(() {
        for (int i = 0; i < 7; i++) {
          _seatNames[i] = nextNames[i];
          _seatUids[i] = nextUids[i];
          _seatMuted[i] = nextMuted[i];
        }
        _mySeatIndex = foundSeat;
        _approvedMicUids
          ..clear()
          ..addAll(approved);
        _micRequests
          ..clear()
          ..addAll(reqs);
        _hasRequestedMic = _micRequests.contains(_myUid);
      });

      if (!wasOnSeat && isNowOnSeat) {
        _agoraService.switchRole(isSpeaker: true);
        _agoraService.setMicrophoneMute(_isMicMuted);
      } else if (wasOnSeat && !isNowOnSeat) {
        setState(() => _isMicMuted = true);
        _agoraService.switchRole(isSpeaker: false);
        _agoraService.setMicrophoneMute(true);
      }
    });
  }

  void _listenToChat() {
    _chatSub = FirebaseFirestore.instance
        .collection('rooms')
        .doc(_roomId)
        .collection('messages')
        .orderBy('ts', descending: false)
        .limitToLast(60)
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      final List<Map<String, dynamic>> list = [];
      for (final doc in snap.docs) {
        final d = doc.data();
        list.add({
          'sender': (d['sender'] ?? 'User').toString(),
          'message': (d['message'] ?? '').toString(),
          'isSystem': d['isSystem'] == true,
          'isAdmin': d['isAdmin'] == true,
        });
      }
      setState(() {
        _messages
          ..clear()
          ..addAll(list);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollCtrl.hasClients) {
          _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
        }
      });
    });
  }

  bool get _canSpeakOnSeat {
    if (_mySeatIndex == null) return false;
    if (_isStaffAdmin) return true;
    return _approvedMicUids.contains(_myUid);
  }

  Future<void> _onSeatTap(int seatIndex) async {
    final String? occupantUid = _seatUids[seatIndex];

    if (occupantUid != null && occupantUid != _myUid) {
      if (_isStaffAdmin) {
        _showAdminSeatActionDialog(
          seatIndex,
          occupantUid,
          _seatNames[seatIndex] ?? 'User',
        );
      }
      return;
    }

    if (_mySeatIndex == seatIndex) {
      await FirebaseFirestore.instance.collection('rooms').doc(_roomId).set({
        'activeSeats': {'$seatIndex': FieldValue.delete()},
      }, SetOptions(merge: true));
      setState(() {
        _mySeatIndex = null;
        _isMicMuted = true;
      });
      await _agoraService.switchRole(isSpeaker: false);
      await _agoraService.setMicrophoneMute(true);
      return;
    }

    if (!_isStaffAdmin && !_approvedMicUids.contains(_myUid)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "To present by voice on a seat, tap 'Mic' to request and wait for Admin approval.",
          ),
        ),
      );
      return;
    }

    await Permission.microphone.request();
    await FirebaseFirestore.instance.collection('rooms').doc(_roomId).set({
      'activeSeats': {
        '$seatIndex': {
          'uid': _myUid,
          'name': _myDisplayName,
          'numericId': _myNumericId,
          'isMuted': false,
          'updatedAt': DateTime.now().millisecondsSinceEpoch,
        }
      }
    }, SetOptions(merge: true));

    setState(() {
      _mySeatIndex = seatIndex;
      _isMicMuted = false;
    });
    await _agoraService.switchRole(isSpeaker: true);
    await _agoraService.setMicrophoneMute(false);
  }

  void _showAdminSeatActionDialog(
    int seatIndex,
    String targetUid,
    String targetName,
  ) {
    final bool isApproved = _approvedMicUids.contains(targetUid);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCardBg,
        title: Text(
          "Seat ${seatIndex + 1} • $targetName",
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: const Text(
          "Manage voice presentation permission for this user.",
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await FirebaseFirestore.instance.collection('rooms').doc(_roomId).set({
                'approvedMicUids': isApproved
                    ? FieldValue.arrayRemove([targetUid])
                    : FieldValue.arrayUnion([targetUid]),
              }, SetOptions(merge: true));
            },
            child: Text(
              isApproved ? "Revoke Mic Approval" : "Approve Mic",
              style: const TextStyle(
                color: kEmeraldLight,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await FirebaseFirestore.instance.collection('rooms').doc(_roomId).set({
                'activeSeats': {'$seatIndex': FieldValue.delete()},
              }, SetOptions(merge: true));
            },
            child: const Text(
              "Remove Seat",
              style: TextStyle(
                color: Colors.redAccent,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _requestVoiceMic() async {
    final bool nextReq = !_hasRequestedMic;
    await FirebaseFirestore.instance.collection('rooms').doc(_roomId).set({
      'micRequests': {
        _myUid: nextReq
            ? {
                'uid': _myUid,
                'name': _myDisplayName,
                'ts': DateTime.now().millisecondsSinceEpoch,
              }
            : FieldValue.delete(),
      }
    }, SetOptions(merge: true));

    if (nextReq) {
      await FirebaseFirestore.instance
          .collection('rooms')
          .doc(_roomId)
          .collection('messages')
          .add({
        'sender': 'System',
        'message': "$_myDisplayName requested voice presentation permission.",
        'isSystem': true,
        'ts': DateTime.now().millisecondsSinceEpoch,
      });
    }
  }

  Future<void> _adminApproveRequester(String reqUid, String reqName) async {
    int openSeat = -1;
    for (int i = 1; i < 7; i++) {
      if (_seatUids[i] == null || _seatUids[i]!.isEmpty) {
        openSeat = i;
        break;
      }
    }
    if (openSeat == -1 && _seatUids[0] == null) {
      openSeat = 0;
    }

    final Map<String, dynamic> updates = {
      'approvedMicUids': FieldValue.arrayUnion([reqUid]),
      'micRequests': {reqUid: FieldValue.delete()},
    };
    if (openSeat != -1) {
      updates['activeSeats'] = {
        '$openSeat': {
          'uid': reqUid,
          'name': reqName,
          'isMuted': false,
          'updatedAt': DateTime.now().millisecondsSinceEpoch,
        }
      };
    }

    await FirebaseFirestore.instance
        .collection('rooms')
        .doc(_roomId)
        .set(updates, SetOptions(merge: true));

    await FirebaseFirestore.instance
        .collection('rooms')
        .doc(_roomId)
        .collection('messages')
        .add({
      'sender': 'System',
      'message': "Admin approved $reqName for voice presentation.",
      'isSystem': true,
      'ts': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> _toggleMicMute() async {
    if (!_canSpeakOnSeat) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Mic requires Admin approval on a seat."),
        ),
      );
      return;
    }
    final bool nextMute = !_isMicMuted;
    setState(() => _isMicMuted = nextMute);
    await _agoraService.setMicrophoneMute(nextMute);
    if (_mySeatIndex != null) {
      await FirebaseFirestore.instance.collection('rooms').doc(_roomId).set({
        'activeSeats': {
          '${_mySeatIndex!}': {
            'isMuted': nextMute,
            'updatedAt': DateTime.now().millisecondsSinceEpoch,
          }
        }
      }, SetOptions(merge: true));
    }
  }

  Future<void> _sendTextMessage() async {
    final String text = _msgCtrl.text.trim();
    if (text.isEmpty) return;
    _msgCtrl.clear();

    await FirebaseFirestore.instance
        .collection('rooms')
        .doc(_roomId)
        .collection('messages')
        .add({
      'sender': _myDisplayName,
      'senderUid': _myUid,
      'message': text,
      'isSystem': false,
      'isAdmin': _isStaffAdmin,
      'ts': DateTime.now().millisecondsSinceEpoch,
    });
  }

  @override
  void dispose() {
    _roomSub?.cancel();
    _chatSub?.cancel();
    _msgCtrl.dispose();
    _scrollCtrl.dispose();
    if (_mySeatIndex != null) {
      FirebaseFirestore.instance.collection('rooms').doc(_roomId).set({
        'activeSeats': {'${_mySeatIndex!}': FieldValue.delete()},
      }, SetOptions(merge: true)).catchError((_) {});
    }
    _agoraService.leaveRoom();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [kBgTop, kBgBottom],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              color: Colors.white,
            ),
            onPressed: () => Navigator.pop(context),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _roomTitle,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                "ID: $_roomId • ${_isVoiceConnected ? 'Voice Ready' : 'Connecting...'}",
                style: const TextStyle(
                  color: kEmeraldLight,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                decoration: BoxDecoration(
                  color: kCardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: kEmeraldLight.withOpacity(0.4)),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: List.generate(4, (idx) => _buildSeatItem(idx)),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: List.generate(3, (i) => _buildSeatItem(i + 4)),
                    ),
                  ],
                ),
              ),
              if (_isStaffAdmin && _micRequests.isNotEmpty)
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF14532D),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: kGoldAccent),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.record_voice_over,
                        color: kGoldAccent,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          "${_micRequests.length} user(s) requesting voice mic",
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kEmeraldBright,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () {
                          final firstUid = _micRequests.first;
                          _adminApproveRequester(firstUid, "User");
                        },
                        child: const Text(
                          "Approve Mic",
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: ListView.builder(
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  itemCount: _messages.length,
                  itemBuilder: (context, idx) {
                    final m = _messages[idx];
                    final bool isSys = m['isSystem'] == true;
                    final bool isAdm = m['isAdmin'] == true;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: isSys
                            ? Colors.white.withOpacity(0.06)
                            : (isAdm
                                ? kEmeraldBright.withOpacity(0.22)
                                : Colors.white.withOpacity(0.10)),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isAdm ? kEmeraldLight : Colors.white12,
                          width: isAdm ? 1.1 : 0.7,
                        ),
                      ),
                      child: RichText(
                        text: TextSpan(
                          children: [
                            TextSpan(
                              text: isAdm
                                  ? "[Admin] ${m['sender']}: "
                                  : "${m['sender']}: ",
                              style: TextStyle(
                                color: isSys
                                    ? kGoldAccent
                                    : (isAdm ? kEmeraldLight : Colors.white70),
                                fontWeight: FontWeight.w900,
                                fontSize: 12.5,
                              ),
                            ),
                            TextSpan(
                              text: m['message'],
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.45),
                  border: Border(
                    top: BorderSide(color: kEmeraldLight.withOpacity(0.35)),
                  ),
                ),
                child: Row(
                  children: [
                    if (!_isStaffAdmin)
                      GestureDetector(
                        onTap: _canSpeakOnSeat ? _toggleMicMute : _requestVoiceMic,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          margin: const EdgeInsets.only(right: 8),
                          decoration: BoxDecoration(
                            color: _canSpeakOnSeat
                                ? (_isMicMuted
                                    ? Colors.redAccent
                                    : kEmeraldBright)
                                : (_hasRequestedMic
                                    ? const Color(0xFF15803D)
                                    : Colors.white.withOpacity(0.14)),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: kEmeraldLight),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _canSpeakOnSeat
                                    ? (_isMicMuted ? Icons.mic_off : Icons.mic)
                                    : Icons.pan_tool_rounded,
                                color: Colors.white,
                                size: 16,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _canSpeakOnSeat
                                    ? (_isMicMuted ? "Unmute" : "Mic On")
                                    : (_hasRequestedMic ? "Requested" : "Mic"),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      GestureDetector(
                        onTap: _toggleMicMute,
                        child: Container(
                          width: 38,
                          height: 38,
                          margin: const EdgeInsets.only(right: 8),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _isMicMuted ? Colors.redAccent : kEmeraldBright,
                          ),
                          child: Icon(
                            _isMicMuted ? Icons.mic_off : Icons.mic,
                            color: Colors.white,
                            size: 19,
                          ),
                        ),
                      ),
                    Expanded(
                      child: Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: TextField(
                          controller: _msgCtrl,
                          style: const TextStyle(color: Colors.white, fontSize: 13),
                          decoration: const InputDecoration(
                            hintText: "Write your message...",
                            hintStyle: TextStyle(
                              color: Colors.white54,
                              fontSize: 12.5,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(vertical: 9),
                          ),
                          onSubmitted: (_) => _sendTextMessage(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: _sendTextMessage,
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: kEmeraldBright,
                        ),
                        child: const Icon(
                          Icons.send_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSeatItem(int index) {
    final String? name = _seatNames[index];
    final bool occupied = name != null && name.isNotEmpty;
    final bool muted = _seatMuted[index];

    return GestureDetector(
      onTap: () => _onSeatTap(index),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: occupied ? kEmeraldBright.withOpacity(0.28) : Colors.black38,
              border: Border.all(
                color: occupied ? kEmeraldLight : Colors.white24,
                width: occupied ? 1.8 : 1.0,
              ),
            ),
            child: Center(
              child: Icon(
                occupied
                    ? (muted ? Icons.mic_off_rounded : Icons.mic_rounded)
                    : Icons.chair_alt_rounded,
                color: occupied ? kEmeraldLight : Colors.white54,
                size: 20,
              ),
            ),
          ),
          const SizedBox(height: 3),
          SizedBox(
            width: 62,
            child: Text(
              occupied ? name : "${index + 1}",
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class GreenSupportRoomButton extends StatelessWidget {
  final String? userName;
  final String? userUid;
  final int? userNumericId;

  const GreenSupportRoomButton({
    super.key,
    this.userName,
    this.userUid,
    this.userNumericId,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => SupportRoomScreen.open(
        context,
        userName: userName,
        userUid: userUid,
        userNumericId: userNumericId,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF16A34A), Color(0xFF15803D)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFF86EFAC), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF16A34A).withOpacity(0.45),
              blurRadius: 6,
            ),
          ],
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.support_agent_rounded, color: Colors.white, size: 17),
            SizedBox(width: 4),
            Text(
              "Support",
              style: TextStyle(
                color: Colors.white,
                fontSize: 11.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

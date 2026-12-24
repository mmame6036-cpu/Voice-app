import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/room_service.dart';
import '../services/user_id_service.dart';
import 'voice_room_screen.dart';
import 'messages_screen.dart';

class HomeScreen extends StatefulWidget {
  final int coins;
  final Function(int) onCoinUpdate;
  final Function(String) onJoinRoom;

  /// Leave false when main.dart already renders the BottomNavigationBar
  /// (prevents duplicate bottom bars). Set true only if HomeScreen is used standalone.
  final bool showBottomNav;
  final Widget? messagesTab;
  final Widget? meTab;

  const HomeScreen({
    super.key,
    required this.coins,
    required this.onCoinUpdate,
    required this.onJoinRoom,
    this.showBottomNav = false,
    this.messagesTab,
    this.meTab,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentBottomIndex = 0; // 0 = Home, 1 = Message, 2 = Me (Moment removed)
  int _selectedTopTab = 1; // 0 = Follow, 1 = Party
  int _selectedCategory = 0; // 0 = All, 1 = HOT, 2 = Country, 3 = Language
  String _selectedCountry = 'All';
  String _selectedLanguage = 'All';

  int _bannerPage = 0;
  final PageController _bannerController = PageController();
  Timer? _bannerAutoTimer;

  bool _isSearching = false;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  final Set<String> _followedRoomIds = {};
  final Set<String> _followedHostUids = {};

  List<Map<String, dynamic>> _allCloudRooms = [];
  List<Map<String, dynamic>> _followedUserProfiles = [];
  List<Map<String, dynamic>> _matchedUsers = [];
  bool _isSearchingDb = false;

  StreamSubscription? _roomsSub;
  StreamSubscription? _userFollowSub;
  StreamSubscription? _followingSub;
  Timer? _searchDebounce;

  // Bright Turquoise & White Palette (Design #1 matching Hala-style reference)
  static const Color kTopTurquoise = Color(0xFF00CCA8);
  static const Color kTopTurquoiseMid = Color(0xFF2ED9C3);
  static const Color kTopMint = Color(0xFFA2F2E6);
  static const Color kBgLight = Color(0xFFF3F6F9);
  static const Color kCardWhite = Colors.white;
  static const Color kTextDark = Color(0xFF1E293B);
  static const Color kTextMuted = Color(0xFF64748B);
  static const Color kAccentTeal = Color(0xFF00B89C);
  static const Color kGoldBright = Color(0xFFFFD54F);
  static const Color kGoldDeep = Color(0xFFD97706);
  static const Color kPinkEvent = Color(0xFFFF4D7D);
  static const Color kCoralAccent = Color(0xFFFF5252);

  // Room card gradient sets matching Design #1 (emerald, aqua-blue, sea-green)
  static const List<List<Color>> _roomCardGradients = [
    [Color(0xFF0E9F84), Color(0xFF057E6E)],
    [Color(0xFF00A6E0), Color(0xFF006FB9)],
    [Color(0xFF11A89A), Color(0xFF0C7E77)],
  ];

  // Quick-access chips shown at the top bar
  static const List<Map<String, String>> _quickCountries = [
    {'code': 'All', 'label': 'All', 'flag': ''},
    {'code': 'Ethiopia', 'label': 'Ethiopia', 'flag': '🇪🇹'},
    {'code': 'Kenya', 'label': 'Kenya', 'flag': '🇰🇪'},
    {'code': 'Egypt', 'label': 'Egypt', 'flag': '🇪🇬'},
    {'code': 'Philippines', 'label': 'Philippines', 'flag': '🇵🇭'},
    {'code': 'Burma', 'label': 'Burma', 'flag': '🇲🇲'},
    {'code': 'Nigeria', 'label': 'Nigeria', 'flag': '🇳🇬'},
  ];

  // Full country list preserved from original home_screen.dart
  static const List<Map<String, String>> _allCountries = [
    {'code': 'Ethiopia', 'label': 'Ethiopia', 'flag': '🇪🇹'},
    {'code': 'Philippines', 'label': 'Philippines', 'flag': '🇵🇭'},
    {'code': 'Angola', 'label': 'Angola', 'flag': '🇦🇴'},
    {'code': 'Benin', 'label': 'Benin', 'flag': '🇧🇯'},
    {'code': 'United Kingdom', 'label': 'United Kingdom', 'flag': '🇬🇧'},
    {'code': 'Ghana', 'label': 'Ghana', 'flag': '🇬🇭'},
    {'code': 'Kenya', 'label': 'Kenya', 'flag': '🇰🇪'},
    {'code': 'Malawi', 'label': 'Malawi', 'flag': '🇲🇼'},
    {'code': 'Republic of Rwanda', 'label': 'Republic of Rwanda', 'flag': '🇷🇼'},
    {'code': 'Somali', 'label': 'Somali', 'flag': '🇸🇴'},
    {'code': 'Togo', 'label': 'Togo', 'flag': '🇹🇬'},
    {'code': 'Uganda', 'label': 'Uganda', 'flag': '🇺🇬'},
    {'code': 'United States of America', 'label': 'USA', 'flag': '🇺🇸'},
    {'code': 'South Africa', 'label': 'South Africa', 'flag': '🇿🇦'},
    {'code': 'Zimbabwe', 'label': 'Zimbabwe', 'flag': '🇿🇼'},
    {'code': 'Burma', 'label': 'Burma', 'flag': '🇲🇲'},
    {'code': 'United Arab Emirates', 'label': 'UAE', 'flag': '🇦🇪'},
    {'code': 'Egypt', 'label': 'Egypt', 'flag': '🇪🇬'},
    {'code': 'Iraq', 'label': 'Iraq', 'flag': '🇮🇶'},
    {'code': 'Jordan', 'label': 'Jordan', 'flag': '🇯🇴'},
    {'code': 'Kuwait', 'label': 'Kuwait', 'flag': '🇰🇼'},
    {'code': 'Morocco', 'label': 'Morocco', 'flag': '🇲🇦'},
    {'code': 'Oman', 'label': 'Oman', 'flag': '🇴🇲'},
    {'code': 'Qatar', 'label': 'Qatar', 'flag': '🇶🇦'},
    {'code': 'Saudi Arabia', 'label': 'Saudi Arabia', 'flag': '🇸🇦'},
    {'code': 'Bangladesh', 'label': 'Bangladesh', 'flag': '🇧🇩'},
    {'code': 'India', 'label': 'India', 'flag': '🇮🇳'},
    {'code': 'Nepal', 'label': 'Nepal', 'flag': '🇳🇵'},
    {'code': 'Pakistan', 'label': 'Pakistan', 'flag': '🇵🇰'},
    {'code': 'Bhutan', 'label': 'Bhutan', 'flag': '🇧🇹'},
    {'code': 'Fiji', 'label': 'Fiji', 'flag': '🇫🇯'},
    {'code': 'Indonesia', 'label': 'Indonesia', 'flag': '🇮🇩'},
    {'code': 'Laos', 'label': 'Laos', 'flag': '🇱🇦'},
    {'code': 'Malaysia', 'label': 'Malaysia', 'flag': '🇲🇾'},
    {'code': 'Singapore', 'label': 'Singapore', 'flag': '🇸🇬'},
    {'code': 'Vietnam', 'label': 'Vietnam', 'flag': '🇻🇳'},
    {'code': 'Nigeria', 'label': 'Nigeria', 'flag': '🇳🇬'},
    {'code': 'Argentina', 'label': 'Argentina', 'flag': '🇦🇷'},
    {'code': 'Bolivia', 'label': 'Bolivia', 'flag': '🇧🇴'},
    {'code': 'Brazil', 'label': 'Brazil', 'flag': '🇧🇷'},
    {'code': 'Chile', 'label': 'Chile', 'flag': '🇨🇱'},
    {'code': 'Colombia', 'label': 'Colombia', 'flag': '🇨🇴'},
    {'code': 'Cuba', 'label': 'Cuba', 'flag': '🇨🇺'},
    {'code': 'Ecuador', 'label': 'Ecuador', 'flag': '🇪🇨'},
    {'code': 'Mexico', 'label': 'Mexico', 'flag': '🇲🇽'},
    {'code': 'Peru', 'label': 'Peru', 'flag': '🇵🇪'},
    {'code': 'Venezuela', 'label': 'Venezuela', 'flag': '🇻🇪'},
    {'code': 'Afghanistan', 'label': 'Afghanistan', 'flag': '🇦🇫'},
    {'code': 'Albania', 'label': 'Albania', 'flag': '🇦🇱'},
    {'code': 'Algeria', 'label': 'Algeria', 'flag': '🇩🇿'},
    {'code': 'Australia', 'label': 'Australia', 'flag': '🇦🇺'},
    {'code': 'Austria', 'label': 'Austria', 'flag': '🇦🇹'},
    {'code': 'Bahrain', 'label': 'Bahrain', 'flag': '🇧🇭'},
    {'code': 'Belgium', 'label': 'Belgium', 'flag': '🇧🇪'},
    {'code': 'Botswana', 'label': 'Botswana', 'flag': '🇧🇼'},
    {'code': 'Bulgaria', 'label': 'Bulgaria', 'flag': '🇧🇬'},
    {'code': 'Burundi', 'label': 'Burundi', 'flag': '🇧🇮'},
    {'code': 'Cameroon', 'label': 'Cameroon', 'flag': '🇨🇲'},
    {'code': 'Canada', 'label': 'Canada', 'flag': '🇨🇦'},
    {'code': 'Chad', 'label': 'Chad', 'flag': '🇹🇩'},
    {'code': 'Congo', 'label': 'Congo', 'flag': '🇨🇬'},
    {'code': 'Djibouti', 'label': 'Djibouti', 'flag': '🇩🇯'},
    {'code': 'Finland', 'label': 'Finland', 'flag': '🇫🇮'},
    {'code': 'France', 'label': 'France', 'flag': '🇫🇷'},
    {'code': 'Germany', 'label': 'Germany', 'flag': '🇩🇪'},
    {'code': 'Greece', 'label': 'Greece', 'flag': '🇬🇷'},
    {'code': 'Hongkong', 'label': 'Hongkong', 'flag': '🇭🇰'},
    {'code': 'Hungary', 'label': 'Hungary', 'flag': '🇭🇺'},
    {'code': 'Iran', 'label': 'Iran', 'flag': '🇮🇷'},
    {'code': 'Ireland', 'label': 'Ireland', 'flag': '🇮🇪'},
    {'code': 'Israel', 'label': 'Israel', 'flag': '🇮🇱'},
    {'code': 'Italy', 'label': 'Italy', 'flag': '🇮🇹'},
    {'code': 'Japan', 'label': 'Japan', 'flag': '🇯🇵'},
    {'code': 'Korea', 'label': 'Korea', 'flag': '🇰🇷'},
    {'code': 'Lebanon', 'label': 'Lebanon', 'flag': '🇱🇧'},
    {'code': 'Liberia', 'label': 'Liberia', 'flag': '🇱🇷'},
    {'code': 'Libya', 'label': 'Libya', 'flag': '🇱🇾'},
    {'code': 'Madagascar', 'label': 'Madagascar', 'flag': '🇲🇬'},
    {'code': 'Mali', 'label': 'Mali', 'flag': '🇲🇱'},
    {'code': 'Mauritania', 'label': 'Mauritania', 'flag': '🇲🇷'},
    {'code': 'Netherlands', 'label': 'Netherlands', 'flag': '🇳🇱'},
    {'code': 'New Zealand', 'label': 'New Zealand', 'flag': '🇳🇿'},
    {'code': 'Niger', 'label': 'Niger', 'flag': '🇳🇪'},
    {'code': 'Norway', 'label': 'Norway', 'flag': '🇳🇴'},
    {'code': 'Palestine', 'label': 'Palestine', 'flag': '🇵🇸'},
    {'code': 'Poland', 'label': 'Poland', 'flag': '🇵🇱'},
    {'code': 'Portugal', 'label': 'Portugal', 'flag': '🇵🇹'},
    {'code': 'Russia', 'label': 'Russia', 'flag': '🇷🇺'},
    {'code': 'Senegal', 'label': 'Senegal', 'flag': '🇸🇳'},
    {'code': 'Serbia', 'label': 'Serbia', 'flag': '🇷🇸'},
    {'code': 'Sierra Leone', 'label': 'Sierra Leone', 'flag': '🇸🇱'},
    {'code': 'South Sudan', 'label': 'South Sudan', 'flag': '🇸🇸'},
    {'code': 'Spain', 'label': 'Spain', 'flag': '🇪🇸'},
    {'code': 'Sri Lanka', 'label': 'Sri Lanka', 'flag': '🇱🇰'},
    {'code': 'Sudan', 'label': 'Sudan', 'flag': '🇸🇩'},
    {'code': 'Sweden', 'label': 'Sweden', 'flag': '🇸🇪'},
    {'code': 'Switzerland', 'label': 'Switzerland', 'flag': '🇨🇭'},
    {'code': 'Syria', 'label': 'Syria', 'flag': '🇸🇾'},
    {'code': 'Tanzania', 'label': 'Tanzania', 'flag': '🇹🇿'},
    {'code': 'Thailand', 'label': 'Thailand', 'flag': '🇹🇭'},
    {'code': 'Tunisia', 'label': 'Tunisia', 'flag': '🇹🇳'},
    {'code': 'Turkey', 'label': 'Turkey', 'flag': '🇹🇷'},
    {'code': 'Ukraine', 'label': 'Ukraine', 'flag': '🇺🇦'},
    {'code': 'Yemen', 'label': 'Yemen', 'flag': '🇾🇪'},
    {'code': 'Zambia', 'label': 'Zambia', 'flag': '🇿🇲'},
  ];

  // Exact 7 languages
  static const List<String> _languageOptions = [
    'English',
    'မြန်မာ',
    'العربية',
    'हिन्दी',
    'አማርኛ',
    'español',
    'français',
  ];

  @override
  void initState() {
    super.initState();
    _listenLiveRooms();
    _listenFollowedUsersAndRooms();
    _startBannerAutoScroll();
  }

  Future<void> _handleRefresh() async {
    await _roomsSub?.cancel();
    await _userFollowSub?.cancel();
    await _followingSub?.cancel();
    _listenLiveRooms();
    _listenFollowedUsersAndRooms();
    await _refreshFollowedUserProfiles();
    await Future.delayed(const Duration(milliseconds: 500));
  }

  void _startBannerAutoScroll() {
    _bannerAutoTimer?.cancel();
    _bannerAutoTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || !_bannerController.hasClients) return;
      final int next = (_bannerPage + 1) % 3;
      _bannerController.animateToPage(
        next,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeInOut,
      );
    });
  }

  void _listenFollowedUsersAndRooms() {
    final String myUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (myUid.isEmpty) return;

    _userFollowSub = FirebaseFirestore.instance
        .collection('users')
        .doc(myUid)
        .snapshots()
        .listen((snap) {
      if (!mounted || !snap.exists) return;
      final data = snap.data() ?? {};
      final List rawRooms =
          data['followedRooms'] is List ? data['followedRooms'] as List : [];
      final List rawUids =
          data['followingUids'] is List ? data['followingUids'] as List : [];

      setState(() {
        _followedRoomIds
          ..clear()
          ..addAll(rawRooms.map((e) => e.toString()));
        _followedHostUids
          ..clear()
          ..addAll(rawUids.map((e) => e.toString()));
      });
      _refreshFollowedUserProfiles();
    }, onError: (_) {});

    _followingSub = FirebaseFirestore.instance
        .collection('users')
        .doc(myUid)
        .collection('following')
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      bool changed = false;
      for (final doc in snap.docs) {
        if (_followedHostUids.add(doc.id)) {
          changed = true;
        }
        _followedRoomIds.add('room_${doc.id}');
      }
      if (changed) {
        setState(() {});
        _refreshFollowedUserProfiles();
      }
    }, onError: (_) {});
  }

  Future<void> _refreshFollowedUserProfiles() async {
    if (_followedHostUids.isEmpty) {
      if (mounted) {
        setState(() {
          _followedUserProfiles = [];
        });
      }
      return;
    }
    try {
      final db = FirebaseFirestore.instance;
      final List<Map<String, dynamic>> profiles = [];
      for (final targetUid in _followedHostUids.take(25)) {
        final uDoc = await db.collection('users').doc(targetUid).get();
        if (uDoc.exists && uDoc.data() != null) {
          final d = uDoc.data()!;
          profiles.add({
            'uid': targetUid,
            'name': (d['name'] ?? d['nickname'] ?? 'User').toString(),
            'numericId': (d['numericId'] as num?)?.toInt() ?? 0,
            'avatarUrl': (d['avatarUrl'] ?? d['photoURL'] ?? '').toString(),
            'roomId': 'room_$targetUid',
            'isOnline': d['isOnline'] == true || d['isOnMic'] == true,
          });
        }
      }
      if (mounted) {
        setState(() {
          _followedUserProfiles = profiles;
        });
      }
    } catch (_) {}
  }

  void _listenLiveRooms() {
    _roomsSub = FirebaseFirestore.instance
        .collection('rooms')
        .limit(80)
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      final List<Map<String, dynamic>> loaded = [];

      for (final doc in snap.docs) {
        final d = doc.data();
        final String rId = doc.id;

        final Map activeSeats =
            d['activeSeats'] is Map ? d['activeSeats'] as Map : {};
        int seatedCount = 0;
        activeSeats.forEach((_, v) {
          if (v != null && v.toString().trim().isNotEmpty) {
            seatedCount++;
          }
        });
        if (d['seats'] is List) {
          int listSeated = 0;
          for (final s in (d['seats'] as List)) {
            if (s != null && s.toString().trim().isNotEmpty) {
              listSeated++;
            }
          }
          if (listSeated > seatedCount) seatedCount = listSeated;
        }

        final int nowMs = DateTime.now().millisecondsSinceEpoch;
        int activeOnlineUsersCount = 0;
        final List<String> previewAvatars = [];

        if (d['onlineUsers'] is Map) {
          (d['onlineUsers'] as Map).forEach((_, v) {
            if (v is Map) {
              final int upd = (v['updatedAt'] as num?)?.toInt() ?? 0;
              if (upd == 0 || (nowMs - upd) < 45000) {
                activeOnlineUsersCount++;
                final String av =
                    (v['avatarUrl'] ?? v['photoURL'] ?? '').toString().trim();
                if (av.isNotEmpty && previewAvatars.length < 4) {
                  previewAvatars.add(av);
                }
              }
            } else if (v != null) {
              activeOnlineUsersCount++;
            }
          });
        } else if (d['onlineUsers'] is List) {
          activeOnlineUsersCount = (d['onlineUsers'] as List).length;
        }

        final List participants =
            d['participants'] is List ? d['participants'] as List : [];
        final int onlineCount = (d['onlineCount'] as num?)?.toInt() ?? 0;
        final int baseMembers = (d['members'] as num?)?.toInt() ?? 0;

        int realOnlinePeople = seatedCount;
        if (activeOnlineUsersCount > realOnlinePeople) {
          realOnlinePeople = activeOnlineUsersCount;
        }
        if (participants.length > realOnlinePeople) {
          realOnlinePeople = participants.length;
        }
        if (onlineCount > realOnlinePeople) {
          realOnlinePeople = onlineCount;
        }
        if (d['isLive'] == true && baseMembers > realOnlinePeople) {
          realOnlinePeople = baseMembers;
        }

        final bool isRoomLive =
            (d['isLive'] == true || realOnlinePeople > 0) &&
                d['isClosed'] != true;

        final String rawHost = (d['hostName'] ?? '').toString().trim();
        final String rawTitle =
            (d['roomTitle'] ?? d['title'] ?? '').toString().trim();

        loaded.add({
          "id": rId,
          "title": rawTitle.isNotEmpty
              ? rawTitle
              : (rawHost.isNotEmpty ? "$rawHost's Lounge" : "Party Lounge"),
          "host": rawHost.isNotEmpty ? rawHost : "Host",
          "hostUid": (d['hostUid'] ?? "").toString().trim(),
          "hostNumericId": (d['hostNumericId'] as num?)?.toInt() ??
              (d['numericId'] as num?)?.toInt() ??
              0,
          "members": realOnlinePeople,
          "seatCount": (d['maxSeats'] as num?)?.toInt() ?? 30,
          "isLive": isRoomLive,
          "country": (d['country'] ?? "Ethiopia").toString(),
          "language": (d['language'] ?? "አማርኛ").toString(),
          "category": (d['category'] ?? "CHATTING").toString().toUpperCase(),
          "coverUrl": (d['coverUrl'] ?? d['avatarUrl'] ?? "").toString(),
          "previewAvatars": previewAvatars,
        });
      }

      setState(() {
        _allCloudRooms = loaded;
      });
    }, onError: (_) {});
  }

  Future<void> _toggleFollowRoomAndHost(Map<String, dynamic> item) async {
    final String myUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final String roomId = item["id"].toString();
    final String hostUid = (item["hostUid"] ?? '').toString().trim();
    final bool currentlyFollowed = _followedRoomIds.contains(roomId) ||
        (hostUid.isNotEmpty && _followedHostUids.contains(hostUid));

    setState(() {
      if (currentlyFollowed) {
        _followedRoomIds.remove(roomId);
        if (hostUid.isNotEmpty) _followedHostUids.remove(hostUid);
      } else {
        _followedRoomIds.add(roomId);
        if (hostUid.isNotEmpty) _followedHostUids.add(hostUid);
      }
    });

    if (myUid.isEmpty) return;
    final db = FirebaseFirestore.instance;
    try {
      await db.collection('users').doc(myUid).set({
        'followedRooms': currentlyFollowed
            ? FieldValue.arrayRemove([roomId])
            : FieldValue.arrayUnion([roomId]),
        if (hostUid.isNotEmpty && hostUid != myUid)
          'followingUids': currentlyFollowed
              ? FieldValue.arrayRemove([hostUid])
              : FieldValue.arrayUnion([hostUid]),
        if (hostUid.isNotEmpty && hostUid != myUid)
          'followingCount': FieldValue.increment(currentlyFollowed ? -1 : 1),
      }, SetOptions(merge: true));

      if (hostUid.isNotEmpty && hostUid != myUid) {
        await db.collection('users').doc(hostUid).set({
          'followedCount': FieldValue.increment(currentlyFollowed ? -1 : 1),
        }, SetOptions(merge: true));

        final followDoc = db
            .collection('users')
            .doc(myUid)
            .collection('following')
            .doc(hostUid);
        if (currentlyFollowed) {
          await followDoc.delete();
        } else {
          await followDoc.set({
            'uid': hostUid,
            'followedAt': FieldValue.serverTimestamp(),
          });
        }
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _roomsSub?.cancel();
    _userFollowSub?.cancel();
    _followingSub?.cancel();
    _searchDebounce?.cancel();
    _bannerAutoTimer?.cancel();
    _bannerController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    setState(() {
      _isSearching = !_isSearching;
      if (_isSearching) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _searchFocusNode.requestFocus();
          }
        });
      } else {
        _searchQuery = '';
        _searchController.clear();
        _matchedUsers = [];
        _isSearchingDb = false;
        _searchFocusNode.unfocus();
      }
    });
  }

  void _onSearchQueryChanged(String val) {
    setState(() => _searchQuery = val);
    _searchDebounce?.cancel();

    final String trimmed = val.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _matchedUsers = [];
        _isSearchingDb = false;
      });
      return;
    }

    _searchDebounce = Timer(const Duration(milliseconds: 300), () async {
      if (!mounted) return;
      setState(() => _isSearchingDb = true);

      try {
        final db = FirebaseFirestore.instance;
        final List<Map<String, dynamic>> foundUsers = [];
        final Set<String> seenUids = {};

        final int? numericQuery = int.tryParse(trimmed);
        if (numericQuery != null) {
          final numSnap = await db
              .collection('users')
              .where('numericId', isEqualTo: numericQuery)
              .limit(15)
              .get();

          for (final doc in numSnap.docs) {
            if (seenUids.contains(doc.id)) continue;
            seenUids.add(doc.id);
            final d = doc.data();
            foundUsers.add({
              'uid': doc.id,
              'name': (d['name'] ?? d['nickname'] ?? 'User').toString(),
              'numericId': (d['numericId'] as num?)?.toInt() ?? numericQuery,
              'avatarUrl': (d['avatarUrl'] ?? d['photoURL'] ?? '').toString(),
              'roomId': 'room_${doc.id}',
            });
          }
        }

        final usersSnap = await db.collection('users').limit(80).get();
        final String qLower = trimmed.toLowerCase();
        for (final doc in usersSnap.docs) {
          if (seenUids.contains(doc.id)) continue;
          final d = doc.data();
          final String name = (d['name'] ?? d['nickname'] ?? '').toString();
          final int nId = (d['numericId'] as num?)?.toInt() ?? 0;
          if ((nId > 0 && nId.toString().contains(trimmed)) ||
              name.toLowerCase().contains(qLower)) {
            seenUids.add(doc.id);
            foundUsers.add({
              'uid': doc.id,
              'name': name.isNotEmpty ? name : 'User $nId',
              'numericId': nId,
              'avatarUrl': (d['avatarUrl'] ?? d['photoURL'] ?? '').toString(),
              'roomId': 'room_${doc.id}',
            });
          }
        }

        if (mounted) {
          setState(() {
            _matchedUsers = foundUsers;
            _isSearchingDb = false;
          });
        }
      } catch (_) {
        if (mounted) {
          setState(() => _isSearchingDb = false);
        }
      }
    });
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
    if (url.startsWith('http')) {
      return NetworkImage(url);
    }
    return null;
  }

  String _flagForCountry(String country) {
    for (final c in _allCountries) {
      if (c['code']!.toLowerCase() == country.toLowerCase() ||
          c['label']!.toLowerCase() == country.toLowerCase()) {
        return c['flag']!;
      }
    }
    return '🌍';
  }

  String _formatCount(int n) {
    if (n >= 1000) {
      final double k = n / 1000.0;
      return "${k == k.roundToDouble() ? k.toInt() : k.toStringAsFixed(1)}K";
    }
    return "$n";
  }

  Future _handleEnterMyRoom() async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(
        child: CircularProgressIndicator(color: kAccentTeal),
      ),
    );

    try {
      final roomService = RoomService();
      final user = FirebaseAuth.instance.currentUser;
      final hostUid =
          user?.uid ?? 'guest_host_${DateTime.now().millisecondsSinceEpoch}';

      String hostName = user?.displayName ?? '';
      if (user != null) {
        final uDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .get();
        if (uDoc.exists && uDoc.data() != null) {
          final ud = uDoc.data()!;
          final String dbName =
              (ud['name'] ?? ud['nickname'] ?? '').toString().trim();
          if (dbName.isNotEmpty) hostName = dbName;
        }
      }
      if (hostName.isEmpty) hostName = 'Host';

      final roomId = 'room_$hostUid';
      final roomTitle = "$hostName's Lounge";

      final permanentNumericId = await UserIdService.getOrCreatePermanentId(
        hostUid,
        defaultName: hostName,
      );

      try {
        await roomService.enterMyRoom(
          roomId: roomId,
          roomTitle: roomTitle,
          hostUid: hostUid,
          hostName: hostName,
        );
      } catch (_) {}

      await FirebaseFirestore.instance.collection('rooms').doc(roomId).set({
        'roomTitle': roomTitle,
        'hostNumericId': permanentNumericId,
        'hostUid': hostUid,
        'hostName': hostName,
        'isLive': true,
        'isClosed': false,
        'onlineCount': FieldValue.increment(1),
        'onlineUsers': {
          hostUid: {
            'uid': hostUid,
            'name': hostName,
            'numericId': permanentNumericId,
            'seatIndex': -1,
            'updatedAt': DateTime.now().millisecondsSinceEpoch,
          }
        },
      }, SetOptions(merge: true)).catchError((_) {});

      if (mounted) {
        Navigator.pop(context);
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => VoiceRoomScreen(
              roomTitle: roomTitle,
              roomId: roomId,
              hostName: hostName,
              userNumericId: permanentNumericId,
              userUid: hostUid,
              userName: hostName,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Error entering room: $e")),
        );
      }
    }
  }

  Future _joinExistingRoom(Map roomItem) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(
        child: CircularProgressIndicator(color: kAccentTeal),
      ),
    );

    try {
      final user = FirebaseAuth.instance.currentUser;
      final myUid =
          user?.uid ?? 'guest_${DateTime.now().millisecondsSinceEpoch}';

      String myName = user?.displayName ?? '';
      if (user != null) {
        final uDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .get();
        if (uDoc.exists && uDoc.data() != null) {
          final ud = uDoc.data()!;
          final String dbName =
              (ud['name'] ?? ud['nickname'] ?? '').toString().trim();
          if (dbName.isNotEmpty) myName = dbName;
        }
      }
      if (myName.isEmpty) myName = 'User';

      final permanentNumericId = await UserIdService.getOrCreatePermanentId(
        myUid,
        defaultName: myName,
      );

      final String targetRoomId = roomItem["id"].toString();
      await FirebaseFirestore.instance
          .collection('rooms')
          .doc(targetRoomId)
          .set({
        'isLive': true,
        'isClosed': false,
        'onlineCount': FieldValue.increment(1),
        'onlineUsers': {
          myUid: {
            'uid': myUid,
            'name': myName,
            'numericId': permanentNumericId,
            'seatIndex': -1,
            'updatedAt': DateTime.now().millisecondsSinceEpoch,
          }
        },
      }, SetOptions(merge: true)).catchError((_) {});

      if (mounted) {
        Navigator.pop(context);
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => VoiceRoomScreen(
              roomTitle: roomItem["title"].toString(),
              roomId: targetRoomId,
              hostName: roomItem["host"].toString(),
              userNumericId: permanentNumericId,
              userUid: myUid,
              userName: myName,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Error: $e")),
        );
      }
    }
  }

  void _showCountryAndLanguageSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.78,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          builder: (_, scrollCtrl) {
            return Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              child: ListView(
                controller: scrollCtrl,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.black12,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    "HOT",
                    style: TextStyle(
                      color: kTextDark,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _quickCountries.map((c) {
                      final code = c['code']!;
                      final isSel =
                          (code == 'All' && _selectedCategory == 0) ||
                              (_selectedCountry == code &&
                                  _selectedCategory == 2);
                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedCountry = code;
                            _selectedCategory = code == 'All' ? 0 : 2;
                          });
                          Navigator.pop(ctx);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color:
                                isSel ? kAccentTeal : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            c['flag']!.isEmpty
                                ? c['label']!
                                : "${c['flag']} ${c['label']}",
                            style: TextStyle(
                              color: isSel ? Colors.white : kTextDark,
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    "Country",
                    style: TextStyle(
                      color: kTextDark,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _allCountries.map((c) {
                      final code = c['code']!;
                      final isSel =
                          _selectedCountry == code && _selectedCategory == 2;
                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedCountry = code;
                            _selectedCategory = 2;
                          });
                          Navigator.pop(ctx);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 7),
                          decoration: BoxDecoration(
                            color:
                                isSel ? kAccentTeal : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Text(
                            "${c['flag']} ${c['label']}",
                            style: TextStyle(
                              color: isSel ? Colors.white : kTextDark,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    "Language",
                    style: TextStyle(
                      color: kTextDark,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _languageOptions.map((lang) {
                      final isSel =
                          _selectedLanguage == lang && _selectedCategory == 3;
                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedLanguage = lang;
                            _selectedCategory = 3;
                          });
                          Navigator.pop(ctx);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color:
                                isSel ? kAccentTeal : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            lang,
                            style: TextStyle(
                              color: isSel ? Colors.white : kTextDark,
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showRankSheet() {
    final activeOnlineRooms = _allCloudRooms
        .where((r) => r['isLive'] == true && (r['members'] as int) > 0)
        .toList();
    activeOnlineRooms.sort(
      (a, b) => (b['members'] as int).compareTo(a['members'] as int),
    );
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.emoji_events_rounded,
                      color: kGoldDeep, size: 24),
                  SizedBox(width: 8),
                  Text(
                    "Room Ranking",
                    style: TextStyle(
                      color: kTextDark,
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (activeOnlineRooms.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      "No active online rooms right now.",
                      style: TextStyle(color: kTextMuted),
                    ),
                  ),
                )
              else
                ...activeOnlineRooms.take(8).map((r) {
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFFEF3C7),
                        child: Icon(Icons.mic, color: kGoldDeep, size: 18),
                      ),
                      title: Text(
                        r["title"].toString(),
                        style: const TextStyle(
                          color: kTextDark,
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                        ),
                      ),
                      subtitle: Text(
                        "${r["members"]} online",
                        style: const TextStyle(
                          color: kTextMuted,
                          fontSize: 11.5,
                        ),
                      ),
                      trailing: const Icon(Icons.arrow_forward_ios_rounded,
                          color: kAccentTeal, size: 14),
                      onTap: () {
                        Navigator.pop(ctx);
                        _joinExistingRoom(r);
                      },
                    ),
                  );
                }),
            ],
          ),
        );
      },
    );
  }

  void _showGameRankingSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.casino_rounded,
                      color: Color(0xFFB91C1C), size: 24),
                  SizedBox(width: 8),
                  Text(
                    "Game Ranking",
                    style: TextStyle(
                      color: kTextDark,
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF450A0A), Color(0xFF991B1B)],
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.emoji_events_rounded,
                        color: kGoldBright, size: 34),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "Enter Any Voice Room to Play",
                            style: TextStyle(
                              color: kGoldBright,
                              fontWeight: FontWeight.w900,
                              fontSize: 14,
                            ),
                          ),
                          SizedBox(height: 3),
                          Text(
                            "Join live rooms and compete in Dragon vs Tiger rounds.",
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kAccentTeal,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _handleEnterMyRoom();
                  },
                  child: const Text(
                    "Open My Room",
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showEventsSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.celebration_rounded, color: kPinkEvent, size: 24),
                  SizedBox(width: 8),
                  Text(
                    "Events Center",
                    style: TextStyle(
                      color: kTextDark,
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFF6B9D), Color(0xFFFF3D71)],
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.star_rounded, color: Colors.white, size: 30),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "Daily Live Party Bonus",
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            "Go live daily to earn rewards and climb the Room Ranking!",
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
          ),
        );
      },
    );
  }

  Color _categoryColor(String cat) {
    switch (cat) {
      case 'LIFESTYLE':
        return const Color(0xFF9C27B0);
      case 'FRIENDS':
        return const Color(0xFF00BCD4);
      case 'EMOTION':
        return const Color(0xFF8B5CF6);
      case 'MUSIC':
        return const Color(0xFFF59E0B);
      case 'GAME':
        return const Color(0xFF2563EB);
      case 'FASHION':
        return const Color(0xFFEC4899);
      default:
        return const Color(0xFF10B981);
    }
  }

  Widget _buildHeroCarousel() {
    return Column(
      children: [
        SizedBox(
          height: 116,
          child: PageView(
            controller: _bannerController,
            onPageChanged: (i) => setState(() => _bannerPage = i),
            children: [
              _buildBannerSlide(
                onTap: _showRankSheet,
                colors: const [
                  Color(0xFF0F0D0A),
                  Color(0xFF3E2C11),
                  Color(0xFF14110C),
                ],
                title: "Room Ranking",
                subtitle: "Top live voice rooms",
                accentIcon: Icons.card_giftcard_rounded,
                titleColor: const Color(0xFFFFD670),
              ),
              _buildBannerSlide(
                onTap: _showGameRankingSheet,
                colors: const [
                  Color(0xFF3F0A0A),
                  Color(0xFF8B1D1D),
                  Color(0xFF2A0707),
                ],
                title: "Game Ranking",
                subtitle: "Live round highlights",
                accentIcon: Icons.emoji_events_rounded,
                titleColor: const Color(0xFFFFE082),
              ),
              _buildBannerSlide(
                onTap: _showEventsSheet,
                colors: const [
                  Color(0xFF0D3B38),
                  Color(0xFF00897B),
                  Color(0xFF064E49),
                ],
                title: "Events Center",
                subtitle: "Daily tasks & rewards",
                accentIcon: Icons.auto_awesome_rounded,
                titleColor: Colors.white,
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(3, (i) {
            final bool active = i == _bannerPage;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: active ? 18 : 6,
              height: 5,
              decoration: BoxDecoration(
                color: active ? kGoldDeep : Colors.black26,
                borderRadius: BorderRadius.circular(3),
              ),
            );
          }),
        ),
      ],
    );
  }

  Widget _buildBannerSlide({
    required VoidCallback onTap,
    required List<Color> colors,
    required String title,
    required String subtitle,
    required IconData accentIcon,
    required Color titleColor,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 1),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: colors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.16),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned(
              right: -8,
              bottom: -14,
              child: Icon(
                accentIcon,
                color: Colors.white.withOpacity(0.08),
                size: 112,
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: titleColor,
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.3,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 62,
                  height: 62,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withOpacity(0.12),
                    border: Border.all(
                      color: kGoldBright.withOpacity(0.5),
                      width: 1.4,
                    ),
                  ),
                  child: Icon(accentIcon, color: kGoldBright, size: 34),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActionCards() {
    return Row(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: _showRankSheet,
            child: Container(
              height: 68,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF5B5FF5), Color(0xFF3949AB)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF4F46E5).withOpacity(0.28),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: const Row(
                children: [
                  Icon(Icons.workspace_premium_rounded,
                      color: kGoldBright, size: 34),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      "Ranking",
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w900,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: GestureDetector(
            onTap: _showEventsSheet,
            child: Container(
              height: 68,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFFF6B9D), Color(0xFFF43F5E)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFF43F5E).withOpacity(0.28),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: const Row(
                children: [
                  Icon(Icons.celebration_rounded,
                      color: Color(0xFFFFE082), size: 32),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      "Events\nCenter",
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        height: 1.15,
                        fontWeight: FontWeight.w900,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildGameRankingDividerBanner() {
    return GestureDetector(
      onTap: _showGameRankingSheet,
      child: Container(
        height: 62,
        margin: const EdgeInsets.symmetric(vertical: 10),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF450A0A), Color(0xFF881337), Color(0xFF450A0A)],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kGoldBright.withOpacity(0.5), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.16),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(Icons.casino_rounded, color: kGoldBright, size: 30),
            Text(
              "Game Ranking",
              style: TextStyle(
                color: Color(0xFFFFD670),
                fontSize: 19,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.4,
              ),
            ),
            Icon(Icons.emoji_events_rounded, color: kGoldBright, size: 30),
          ],
        ),
      ),
    );
  }

  Widget _buildSeatBubbles(List<String> avatarUrls, int maxSeats) {
    final int bubbleCount = 4;
    final double bubbleSize = 20;
    final double overlap = 13;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: (bubbleCount - 1) * overlap + bubbleSize,
          height: bubbleSize,
          child: Stack(
            children: List.generate(bubbleCount, (i) {
              final String url = i < avatarUrls.length ? avatarUrls[i] : '';
              final ImageProvider? img = _resolveAvatar(url);
              return Positioned(
                left: i * overlap,
                child: Container(
                  width: bubbleSize,
                  height: bubbleSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withOpacity(0.28),
                    border: Border.all(color: Colors.white, width: 1.1),
                    image: img != null
                        ? DecorationImage(image: img, fit: BoxFit.cover)
                        : null,
                  ),
                  child: img == null
                      ? Icon(
                          Icons.person_rounded,
                          size: 12,
                          color: Colors.white.withOpacity(0.9),
                        )
                      : null,
                ),
              );
            }),
          ),
        ),
        const SizedBox(width: 5),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            "$maxSeats",
            style: const TextStyle(
              color: Color(0xFF0F172A),
              fontSize: 9.5,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildVibrantRoomCard(Map<String, dynamic> item, int index) {
    final String roomId = item["id"].toString();
    final String roomTitle = item["title"].toString();
    final String hostUid = (item["hostUid"] ?? '').toString().trim();
    final int roomMembers = (item["members"] as num).toInt();
    final int maxSeats = (item["seatCount"] as num?)?.toInt() ?? 30;
    final String categoryTag = (item["category"] ?? "CHATTING").toString();
    final String countryTag = (item["country"] ?? "Ethiopia").toString();
    final String coverUrl = (item["coverUrl"] ?? "").toString();
    final List<String> previewAvatars = item["previewAvatars"] is List
        ? List<String>.from(item["previewAvatars"] as List)
        : <String>[];
    final ImageProvider? coverImg = _resolveAvatar(coverUrl);
    final bool isFollowed = _followedRoomIds.contains(roomId) ||
        (hostUid.isNotEmpty && _followedHostUids.contains(hostUid));

    final List<Color> grad =
        _roomCardGradients[index % _roomCardGradients.length];

    return GestureDetector(
      onTap: () => _joinExistingRoom(item),
      child: Container(
        height: 86,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: grad,
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: grad.last.withOpacity(0.28),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            children: [
              // Subtle diagonal decorative highlight matching glossy Hala card
              Positioned(
                right: 36,
                top: -20,
                bottom: -20,
                child: Transform.rotate(
                  angle: 0.35,
                  child: Container(
                    width: 44,
                    color: Colors.white.withOpacity(0.08),
                  ),
                ),
              ),
              Positioned(
                right: -12,
                top: -12,
                child: Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withOpacity(0.07),
                  ),
                ),
              ),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                child: Row(
                  children: [
                    // Left rounded-square white-bordered frame
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        color: Colors.white.withOpacity(0.22),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.85),
                          width: 1.8,
                        ),
                        image: coverImg != null
                            ? DecorationImage(
                                image: coverImg,
                                fit: BoxFit.cover,
                              )
                            : null,
                      ),
                      child: coverImg == null
                          ? Icon(
                              Icons.person_rounded,
                              color: Colors.white.withOpacity(0.9),
                              size: 36,
                            )
                          : null,
                    ),
                    const SizedBox(width: 11),

                    // Center: Flag + Room Title, then Category Pill + Seat Bubbles + 30
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 20,
                                height: 20,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.white.withOpacity(0.22),
                                ),
                                child: Text(
                                  _flagForCountry(countryTag),
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  roomTitle,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2.5),
                                decoration: BoxDecoration(
                                  color: _categoryColor(categoryTag),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  categoryTag,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: _buildSeatBubbles(
                                      previewAvatars, maxSeats),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),

                    // Right: Follow heart + Equalizer wave + live count
                    Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        GestureDetector(
                          onTap: () => _toggleFollowRoomAndHost(item),
                          child: Icon(
                            isFollowed
                                ? Icons.favorite
                                : Icons.favorite_border_rounded,
                            color: isFollowed
                                ? const Color(0xFFFF8A80)
                                : Colors.white.withOpacity(0.8),
                            size: 18,
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.graphic_eq_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                            Text(
                              _formatCount(roomMembers),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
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
    );
  }

  /// Pure structural layout placeholder shown only when no live Firestore rooms exist.
  /// Contains ZERO fake person names or fake room titles.
  Widget _buildEmptyLayoutPlaceholder() {
    final List<String> tags = ['CHATTING', 'EMOTION', 'GAME'];

    return Column(
      children: [
        ...List.generate(3, (i) {
          final List<Color> grad =
              _roomCardGradients[i % _roomCardGradients.length];
          final String tag = tags[i];
          return GestureDetector(
            onTap: _handleEnterMyRoom,
            child: Container(
              height: 82,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: grad,
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                ),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: grad.last.withOpacity(0.22),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      color: Colors.white.withOpacity(0.22),
                      border: Border.all(
                        color: Colors.white.withOpacity(0.8),
                        width: 1.8,
                      ),
                    ),
                    child: Icon(
                      Icons.person_rounded,
                      color: Colors.white.withOpacity(0.85),
                      size: 34,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 18,
                              height: 18,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withOpacity(0.28),
                              ),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Container(
                                height: 11,
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.28),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2.5),
                              decoration: BoxDecoration(
                                color: _categoryColor(tag),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                tag,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: _buildSeatBubbles(const [], 30),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.graphic_eq_rounded,
                          color: Colors.white, size: 22),
                      SizedBox(height: 2),
                      Text(
                        "LIVE",
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }),
        if (_selectedTopTab == 1 && _searchQuery.trim().isEmpty)
          _buildGameRankingDividerBanner(),
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: kCardWhite,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.04),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              Icon(
                _selectedTopTab == 0
                    ? Icons.favorite_border_rounded
                    : Icons.mic_off_rounded,
                color: kAccentTeal,
                size: 26,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _searchQuery.trim().isNotEmpty
                      ? "No user or room matched \"$_searchQuery\""
                      : (_selectedTopTab == 0
                          ? "You haven't followed any room yet."
                          : "No live rooms yet — tap the mic to open yours."),
                  style: const TextStyle(
                    color: kTextDark,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHomeTab() {
    final String q = _searchQuery.trim().toLowerCase();
    final Set<String> matchedOwnerUids =
        _matchedUsers.map((u) => u['uid'].toString()).toSet();

    final List<Map<String, dynamic>> onlineOnlyRooms = _allCloudRooms
        .where((r) => r['isLive'] == true && (r['members'] as int) > 0)
        .toList();

    final List<Map<String, dynamic>> followedRoomsList = [];
    final Set<String> addedFollowRoomIds = {};

    for (final r in _allCloudRooms) {
      final String rId = r['id'].toString();
      final String hUid = (r['hostUid'] ?? '').toString();
      if (_followedRoomIds.contains(rId) ||
          (hUid.isNotEmpty && _followedHostUids.contains(hUid))) {
        addedFollowRoomIds.add(rId);
        followedRoomsList.add(r);
      }
    }
    for (final prof in _followedUserProfiles) {
      final String rId = prof['roomId'].toString();
      if (!addedFollowRoomIds.contains(rId)) {
        addedFollowRoomIds.add(rId);
        followedRoomsList.add({
          'id': rId,
          'title': "${prof['name']}'s Lounge",
          'host': prof['name'].toString(),
          'hostUid': prof['uid'].toString(),
          'hostNumericId': prof['numericId'],
          'members': prof['isOnline'] == true ? 1 : 0,
          'seatCount': 30,
          'isLive': prof['isOnline'] == true,
          'country': 'Ethiopia',
          'language': 'አማርኛ',
          'category': 'FRIENDS',
          'coverUrl': prof['avatarUrl'].toString(),
          'previewAvatars': <String>[],
        });
      }
    }

    final List<Map<String, dynamic>> sourceList =
        _selectedTopTab == 0 ? followedRoomsList : onlineOnlyRooms;

    final List<Map<String, dynamic>> visibleRooms = sourceList.where((r) {
      if (_selectedTopTab == 1) {
        if (_selectedCategory == 2 && _selectedCountry != 'All') {
          if ((r['country'] ?? '').toString().toLowerCase() !=
              _selectedCountry.toLowerCase()) {
            return false;
          }
        }
        if (_selectedCategory == 3 && _selectedLanguage != 'All') {
          if ((r['language'] ?? '').toString().toLowerCase() !=
              _selectedLanguage.toLowerCase()) {
            return false;
          }
        }
      }

      if (q.isNotEmpty) {
        final title = r["title"].toString().toLowerCase();
        final host = r["host"].toString().toLowerCase();
        final id = r["id"].toString().toLowerCase();
        final hostUid = (r["hostUid"] ?? "").toString();
        final hostNumId = (r["hostNumericId"] ?? 0).toString();

        if ([title, host, id, hostNumId].any((e) => e.contains(q))) {
          return true;
        }
        if (hostUid.isNotEmpty && matchedOwnerUids.contains(hostUid)) {
          return true;
        }
        return false;
      }
      return true;
    }).toList();

    if (_selectedCategory == 1) {
      visibleRooms.sort(
        (a, b) => (b['members'] as int).compareTo(a['members'] as int),
      );
    }

    // Build interleaved room cards + Game Ranking banner after card #3
    final List<Widget> roomSectionWidgets = [];
    if (visibleRooms.isEmpty && _matchedUsers.isEmpty) {
      roomSectionWidgets.add(_buildEmptyLayoutPlaceholder());
    } else {
      for (int i = 0; i < visibleRooms.length; i++) {
        roomSectionWidgets.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _buildVibrantRoomCard(visibleRooms[i], i),
          ),
        );
        if (i == 2 && _selectedTopTab == 1 && q.isEmpty) {
          roomSectionWidgets.add(_buildGameRankingDividerBanner());
        }
      }
      if (visibleRooms.isNotEmpty &&
          visibleRooms.length < 3 &&
          _selectedTopTab == 1 &&
          q.isEmpty) {
        roomSectionWidgets.add(_buildGameRankingDividerBanner());
      }
    }

    return Column(
      children: [
        // 1. Top Header with Follow / Party + Search + Ranking
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Row(
            children: [
              GestureDetector(
                onTap: () => setState(() => _selectedTopTab = 0),
                child: Column(
                  children: [
                    Text(
                      "Follow",
                      style: TextStyle(
                        fontSize: _selectedTopTab == 0 ? 21 : 17,
                        fontWeight: FontWeight.w900,
                        color: _selectedTopTab == 0
                            ? Colors.white
                            : Colors.white.withOpacity(0.75),
                      ),
                    ),
                    if (_selectedTopTab == 0)
                      Container(
                        margin: const EdgeInsets.only(top: 3),
                        width: 22,
                        height: 3.5,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 20),
              GestureDetector(
                onTap: () => setState(() => _selectedTopTab = 1),
                child: Column(
                  children: [
                    Text(
                      "Party",
                      style: TextStyle(
                        fontSize: _selectedTopTab == 1 ? 22 : 17,
                        fontWeight: FontWeight.w900,
                        color: _selectedTopTab == 1
                            ? Colors.white
                            : Colors.white.withOpacity(0.75),
                      ),
                    ),
                    if (_selectedTopTab == 1)
                      Container(
                        margin: const EdgeInsets.only(top: 3),
                        width: 22,
                        height: 3.5,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                  ],
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: _toggleSearch,
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withOpacity(0.24),
                  ),
                  child: Icon(
                    _isSearching ? Icons.close_rounded : Icons.search_rounded,
                    color: Colors.white,
                    size: 21,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: _showRankSheet,
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withOpacity(0.24),
                  ),
                  child: const Icon(
                    Icons.emoji_events_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
            ],
          ),
        ),

        // 2. Country / Flag Quick Filter Bar
        if (_selectedTopTab == 1 && !_isSearching)
          SizedBox(
            height: 36,
            child: Row(
              children: [
                Expanded(
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(left: 16, right: 6),
                    children: _quickCountries.map((c) {
                      final code = c['code']!;
                      final isSel =
                          (code == 'All' && _selectedCategory == 0) ||
                              (_selectedCountry == code &&
                                  _selectedCategory == 2);
                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedCountry = code;
                            _selectedCategory = code == 'All' ? 0 : 2;
                          });
                        },
                        child: Container(
                          margin: const EdgeInsets.only(right: 8),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 13, vertical: 6),
                          decoration: BoxDecoration(
                            color: isSel
                                ? const Color(0xFF00A88E)
                                : Colors.white.withOpacity(0.95),
                            borderRadius: BorderRadius.circular(18),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.05),
                                blurRadius: 4,
                                offset: const Offset(0, 1),
                              ),
                            ],
                          ),
                          child: Center(
                            child: Text(
                              c['flag']!.isEmpty
                                  ? c['label']!
                                  : "${c['flag']} ${c['label']}",
                              style: TextStyle(
                                color: isSel ? Colors.white : kTextDark,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                GestureDetector(
                  onTap: _showCountryAndLanguageSheet,
                  child: Container(
                    margin: const EdgeInsets.only(right: 12),
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.95),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.06),
                          blurRadius: 4,
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: kTextDark,
                      size: 22,
                    ),
                  ),
                ),
              ],
            ),
          ),

        // Live Search Bar
        if (_isSearching)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _searchController,
              focusNode: _searchFocusNode,
              autofocus: true,
              style: const TextStyle(color: kTextDark, fontSize: 14),
              decoration: InputDecoration(
                hintText: "Search by User ID, host, or room...",
                hintStyle: const TextStyle(color: kTextMuted, fontSize: 13),
                prefixIcon:
                    const Icon(Icons.search_rounded, color: kAccentTeal),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.cancel_rounded,
                            color: kTextMuted, size: 19),
                        onPressed: () {
                          _onSearchQueryChanged('');
                          _searchController.clear();
                        },
                      )
                    : null,
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: _onSearchQueryChanged,
            ),
          ),

        // 3. Scrollable Main Body with Pull-to-Refresh
        Expanded(
          child: RefreshIndicator(
            color: kAccentTeal,
            backgroundColor: Colors.white,
            onRefresh: _handleRefresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 96),
              children: [
                if (_selectedTopTab == 1 && q.isEmpty) ...[
                  _buildHeroCarousel(),
                  const SizedBox(height: 10),
                  _buildQuickActionCards(),
                  const SizedBox(height: 12),
                ],

                // Matched Users (Search)
                if (q.isNotEmpty &&
                    (_isSearchingDb || _matchedUsers.isNotEmpty)) ...[
                  Text(
                    _isSearchingDb
                        ? "Searching Users..."
                        : "Users Matched (${_matchedUsers.length})",
                    style: const TextStyle(
                      color: kTextDark,
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ..._matchedUsers.map((u) {
                    final String uUid = u['uid'].toString();
                    final String uName = u['name'].toString();
                    final int uNumId = (u['numericId'] as num?)?.toInt() ?? 0;
                    final String uAvatar = u['avatarUrl'].toString();
                    final avatarImg = _resolveAvatar(uAvatar);
                    final String myUid =
                        FirebaseAuth.instance.currentUser?.uid ?? '';

                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding:
                          const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: kCardWhite,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.04),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 21,
                            backgroundColor: const Color(0xFFE2E8F0),
                            backgroundImage: avatarImg,
                            child: avatarImg == null
                                ? const Icon(Icons.person,
                                    color: kAccentTeal, size: 22)
                                : null,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  uName,
                                  style: const TextStyle(
                                    color: kTextDark,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  "ID: $uNumId",
                                  style: const TextStyle(
                                    color: kTextMuted,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (myUid.isNotEmpty && myUid != uUid)
                            IconButton(
                              icon: const Icon(Icons.chat_bubble_outline_rounded,
                                  color: kAccentTeal, size: 20),
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => DirectChatScreen(
                                      myUid: myUid,
                                      peerUid: uUid,
                                      peerName: uName,
                                      peerAvatar: uAvatar,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: kAccentTeal,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 7),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: () {
                              _joinExistingRoom({
                                "id": "room_$uUid",
                                "title": "$uName's Lounge",
                                "host": uName,
                              });
                            },
                            child: const Text(
                              "Enter",
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                  const SizedBox(height: 10),
                ],

                // Vibrant Room Cards + Game Ranking Divider Banner
                ...roomSectionWidgets,
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMessageTabFallback() {
    if (widget.messagesTab != null) return widget.messagesTab!;

    final String myUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    return Container(
      color: kBgLight,
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [kTopTurquoise, kTopTurquoiseMid],
              ),
            ),
            child: const Text(
              "Messages",
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          Expanded(
            child: myUid.isEmpty
                ? const Center(
                    child: Text(
                      "Sign in to view your messages.",
                      style: TextStyle(color: kTextMuted),
                    ),
                  )
                : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                    stream: FirebaseFirestore.instance
                        .collection('direct_chats')
                        .where('participants', arrayContains: myUid)
                        .limit(40)
                        .snapshots(),
                    builder: (context, snap) {
                      if (snap.connectionState == ConnectionState.waiting) {
                        return const Center(
                          child: CircularProgressIndicator(color: kAccentTeal),
                        );
                      }
                      final docs = snap.data?.docs ?? [];
                      if (docs.isEmpty) {
                        return const Center(
                          child: Text(
                            "No messages yet.",
                            style: TextStyle(
                              color: kTextMuted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        );
                      }
                      return ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: docs.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, idx) {
                          final d = docs[idx].data();
                          final List parts = d['participants'] is List
                              ? d['participants'] as List
                              : [];
                          final String peerUid = parts
                              .map((e) => e.toString())
                              .firstWhere((id) => id != myUid, orElse: () => '');
                          final String peerName =
                              (d['peerName'] ?? d['title'] ?? 'User').toString();
                          final String peerAvatar =
                              (d['peerAvatar'] ?? '').toString();
                          final String lastMsg =
                              (d['lastMessage'] ?? '').toString();
                          final img = _resolveAvatar(peerAvatar);

                          return ListTile(
                            tileColor: kCardWhite,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            leading: CircleAvatar(
                              backgroundColor: const Color(0xFFE2E8F0),
                              backgroundImage: img,
                              child: img == null
                                  ? const Icon(Icons.person_rounded,
                                      color: kAccentTeal)
                                  : null,
                            ),
                            title: Text(
                              peerName,
                              style: const TextStyle(
                                color: kTextDark,
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                            subtitle: Text(
                              lastMsg,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: kTextMuted,
                                fontSize: 12,
                              ),
                            ),
                            onTap: peerUid.isEmpty
                                ? null
                                : () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => DirectChatScreen(
                                          myUid: myUid,
                                          peerUid: peerUid,
                                          peerName: peerName,
                                          peerAvatar: peerAvatar,
                                        ),
                                      ),
                                    );
                                  },
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildMeTabFallback() {
    if (widget.meTab != null) return widget.meTab!;

    final user = FirebaseAuth.instance.currentUser;
    final String myName = (user?.displayName ?? '').trim().isNotEmpty
        ? user!.displayName!.trim()
        : 'User';

    return Container(
      color: kBgLight,
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          const SizedBox(height: 16),
          const CircleAvatar(
            radius: 46,
            backgroundColor: kTopTurquoise,
            child: CircleAvatar(
              radius: 42,
              backgroundColor: Colors.white,
              child: Icon(Icons.person_rounded, color: kAccentTeal, size: 48),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            myName,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: kTextDark,
            ),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: kCardWhite,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.04),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Column(
                  children: [
                    Text(
                      "${widget.coins}",
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: kGoldDeep,
                      ),
                    ),
                    const Text(
                      "Coins",
                      style: TextStyle(fontSize: 12, color: kTextMuted),
                    ),
                  ],
                ),
                Container(width: 1, height: 26, color: Colors.black12),
                Column(
                  children: [
                    Text(
                      "${_followedRoomIds.length}",
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: kAccentTeal,
                      ),
                    ),
                    const Text(
                      "Following",
                      style: TextStyle(fontSize: 12, color: kTextMuted),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ListTile(
            leading: const Icon(Icons.account_balance_wallet_rounded,
                color: kGoldDeep),
            title: const Text(
              "My Wallet",
              style: TextStyle(fontWeight: FontWeight.bold, color: kTextDark),
            ),
            trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
            tileColor: kCardWhite,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            onTap: () => widget.onCoinUpdate(widget.coins),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveSurface() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [kTopTurquoise, kTopTurquoiseMid, kTopMint, kBgLight, kBgLight],
          stops: [0.0, 0.09, 0.19, 0.30, 1.0],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: SafeArea(
        child: Stack(
          children: [
            // Subtle oversized "NILE" watermark in header area (matches Design #1)
            Positioned(
              top: -8,
              right: 12,
              child: IgnorePointer(
                child: Text(
                  "NILE",
                  style: TextStyle(
                    fontSize: 78,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 3,
                    color: Colors.white.withOpacity(0.16),
                  ),
                ),
              ),
            ),

            // Active view content
            if (_currentBottomIndex == 1 && widget.showBottomNav)
              _buildMessageTabFallback()
            else if (_currentBottomIndex == 2 && widget.showBottomNav)
              _buildMeTabFallback()
            else
              _buildHomeTab(),

            // Floating Start Party / Enter My Room Button
            if (!widget.showBottomNav || _currentBottomIndex == 0)
              Positioned(
                bottom: 20,
                right: 16,
                child: Container(
                  height: 58,
                  width: 58,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [Color(0xFF00D2B8), Color(0xFF009688)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: kAccentTeal.withOpacity(0.45),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(29),
                      onTap: _handleEnterMyRoom,
                      child: const Center(
                        child: Icon(
                          Icons.mic_rounded,
                          size: 29,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Widget surface = _buildActiveSurface();

    // Default: drop-in replacement for original HomeScreen (no double bottom bar)
    if (!widget.showBottomNav) {
      return surface;
    }

    // Standalone mode: 3-tab bottom bar (Moment removed, Home icon fixed to home_rounded)
    return Scaffold(
      backgroundColor: kBgLight,
      body: surface,
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.06),
              blurRadius: 10,
              offset: const Offset(0, -3),
            ),
          ],
        ),
        child: BottomNavigationBar(
          currentIndex: _currentBottomIndex,
          onTap: (index) => setState(() => _currentBottomIndex = index),
          backgroundColor: Colors.white,
          selectedItemColor: kAccentTeal,
          unselectedItemColor: kTextMuted.withOpacity(0.7),
          selectedLabelStyle: const TextStyle(
            fontWeight: FontWeight.w900,
            fontSize: 12,
          ),
          unselectedLabelStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 11,
          ),
          type: BottomNavigationBarType.fixed,
          elevation: 0,
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.home_outlined, size: 25),
              activeIcon:
                  Icon(Icons.home_rounded, size: 26, color: kAccentTeal),
              label: 'Home',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.chat_bubble_outline_rounded, size: 23),
              activeIcon:
                  Icon(Icons.chat_bubble_rounded, size: 24, color: kAccentTeal),
              label: 'Message',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.person_outline_rounded, size: 25),
              activeIcon:
                  Icon(Icons.person_rounded, size: 26, color: kAccentTeal),
              label: 'Me',
            ),
          ],
        ),
      ),
    );
  }
}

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

  const HomeScreen({
    super.key,
    required this.coins,
    required this.onCoinUpdate,
    required this.onJoinRoom,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedTopTab = 1; // 0 = Follow, 1 = Party
  int _selectedCategory = 0; // 0 = All, 1 = HOT, 2 = Country, 3 = Language
  String _selectedCountry = 'All';
  String _selectedLanguage = 'All';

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

  // Upgraded Beautiful Emerald / Turquoise & Warm Gold Palette
  static const Color kTopTurquoise = Color(0xFF00C9B1);
  static const Color kMidEmerald = Color(0xFF00796B);
  static const Color kDeepTeal = Color(0xFF052023);
  static const Color kCardDark = Color(0xFF0D3D42);
  static const Color kCardDeep = Color(0xFF072528);
  static const Color kGoldBright = Color(0xFFFFD54F);
  static const Color kGoldSoft = Color(0xFFE5B84B);
  static const Color kMintGlow = Color(0xFF2EF2D3);
  static const Color kCoralAccent = Color(0xFFFF6B6B);

  static const List<Map<String, String>> _countryOptions = [
    {'code': 'All', 'label': 'All Countries', 'flag': '🌍'},
    {'code': 'Ethiopia', 'label': 'Ethiopia', 'flag': '🇪🇹'},
    {'code': 'Egypt', 'label': 'Egypt', 'flag': '🇪🇬'},
    {'code': 'Saudi Arabia', 'label': 'Saudi Arabia', 'flag': '🇸🇦'},
    {'code': 'UAE', 'label': 'UAE', 'flag': '🇦🇪'},
    {'code': 'Kenya', 'label': 'Kenya', 'flag': '🇰🇪'},
    {'code': 'Sudan', 'label': 'Sudan', 'flag': '🇸🇩'},
    {'code': 'USA', 'label': 'USA', 'flag': '🇺🇸'},
    {'code': 'UK', 'label': 'UK', 'flag': '🇬🇧'},
  ];

  static const List<String> _languageOptions = [
    'All',
    'Amharic',
    'Arabic',
    'English',
    'Oromo',
    'Tigrinya',
    'Somali',
  ];

  @override
  void initState() {
    super.initState();
    _listenLiveRooms();
    _listenFollowedUsersAndRooms();
  }

  void _listenFollowedUsersAndRooms() {
    final String myUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (myUid.isEmpty) return;

    // 1. Listen to `users/{myUid}` for `followedRooms` and `followingUids`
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

    // 2. Also listen to `users/{myUid}/following` subcollection if used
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

        // Calculate real active people currently inside the room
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
        if (d['onlineUsers'] is Map) {
          (d['onlineUsers'] as Map).forEach((_, v) {
            if (v is Map) {
              final int upd = (v['updatedAt'] as num?)?.toInt() ?? 0;
              if (upd == 0 || (nowMs - upd) < 45000) {
                activeOnlineUsersCount++;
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
          "isLive": isRoomLive,
          "country": (d['country'] ?? "Ethiopia").toString(),
          "language": (d['language'] ?? "Amharic").toString(),
          "category": (d['category'] ?? "CHATTING").toString().toUpperCase(),
          "coverUrl": (d['coverUrl'] ?? d['avatarUrl'] ?? "").toString(),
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

  Future _handleEnterMyRoom() async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(
        child: CircularProgressIndicator(color: kGoldBright),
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
        child: CircularProgressIndicator(color: kGoldBright),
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

  void _showCountryPicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: kCardDeep,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        side: BorderSide(color: kGoldSoft, width: 1.2),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "Select Country",
                style: TextStyle(
                  color: kGoldBright,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _countryOptions.map((c) {
                  final code = c['code']!;
                  final isSelected = _selectedCountry == code;
                  return ChoiceChip(
                    label: Text("${c['flag']} ${c['label']}"),
                    selected: isSelected,
                    selectedColor: kGoldBright,
                    backgroundColor: kCardDark,
                    labelStyle: TextStyle(
                      color: isSelected ? Colors.black : Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                    ),
                    onSelected: (_) {
                      setState(() {
                        _selectedCountry = code;
                        _selectedCategory = code == 'All' ? 0 : 2;
                      });
                      Navigator.pop(ctx);
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showLanguagePicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: kCardDeep,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        side: BorderSide(color: kGoldSoft, width: 1.2),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "Select Language",
                style: TextStyle(
                  color: kGoldBright,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _languageOptions.map((lang) {
                  final isSelected = _selectedLanguage == lang;
                  return ChoiceChip(
                    label: Text(lang),
                    selected: isSelected,
                    selectedColor: kMintGlow,
                    backgroundColor: kCardDark,
                    labelStyle: TextStyle(
                      color: isSelected ? Colors.black : Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                    ),
                    onSelected: (_) {
                      setState(() {
                        _selectedLanguage = lang;
                        _selectedCategory = lang == 'All' ? 0 : 3;
                      });
                      Navigator.pop(ctx);
                    },
                  );
                }).toList(),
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
      backgroundColor: kCardDeep,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        side: BorderSide(color: kGoldSoft, width: 1.2),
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
                  Icon(Icons.celebration_rounded, color: kGoldBright, size: 22),
                  SizedBox(width: 8),
                  Text(
                    "Events Center",
                    style: TextStyle(
                      color: kGoldBright,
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
                    colors: [Color(0xFF134E4A), Color(0xFF0A2E33)],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: kGoldSoft.withOpacity(0.6)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.star_rounded, color: kGoldBright, size: 28),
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
                              fontSize: 13.5,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            "Complete your daily live target to earn extra rewards and boost your Room Ranking!",
                            style: TextStyle(
                              color: Colors.white70,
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

  void _showRankSheet() {
    final activeOnlineRooms = _allCloudRooms
        .where((r) => r['isLive'] == true && (r['members'] as int) > 0)
        .toList();
    activeOnlineRooms.sort(
      (a, b) => (b['members'] as int).compareTo(a['members'] as int),
    );
    showModalBottomSheet(
      context: context,
      backgroundColor: kCardDeep,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        side: BorderSide(color: kGoldSoft, width: 1.2),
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
                      color: kGoldBright, size: 22),
                  SizedBox(width: 8),
                  Text(
                    "Top Live Parties",
                    style: TextStyle(
                      color: kGoldBright,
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
                      style: TextStyle(color: Colors.white70),
                    ),
                  ),
                )
              else
                ...activeOnlineRooms.take(8).map((r) {
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: kCardDark,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: kGoldSoft.withOpacity(0.45),
                        width: 1,
                      ),
                    ),
                    child: ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFF14100A),
                        child: Icon(Icons.mic, color: kGoldBright, size: 18),
                      ),
                      title: Text(
                        r["title"].toString(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                        ),
                      ),
                      subtitle: Text(
                        "Host: ${r["host"]} • ${r["members"]} online",
                        style: const TextStyle(
                          color: Color(0xFFB8E6DF),
                          fontSize: 11.5,
                        ),
                      ),
                      trailing: const Icon(Icons.arrow_forward_ios_rounded,
                          color: kGoldBright, size: 14),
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

  Widget _buildFilterChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
    IconData? icon,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6.5),
        decoration: BoxDecoration(
          gradient: isSelected
              ? const LinearGradient(
                  colors: [kGoldBright, kGoldSoft],
                )
              : null,
          color: isSelected ? null : Colors.black.withOpacity(0.28),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isSelected ? kGoldBright : Colors.white24,
            width: 1.1,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: kGoldBright.withOpacity(0.28),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : [],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 13.5,
                color: isSelected ? Colors.black : kGoldBright,
              ),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                color: isSelected ? Colors.black : Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String q = _searchQuery.trim().toLowerCase();
    final Set<String> matchedOwnerUids =
        _matchedUsers.map((u) => u['uid'].toString()).toSet();

    // Only rooms where someone is genuinely online right now
    final List<Map<String, dynamic>> onlineOnlyRooms = _allCloudRooms
        .where((r) => r['isLive'] == true && (r['members'] as int) > 0)
        .toList();

    // Build Follow list: rooms of followed hosts/rooms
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
          'isLive': prof['isOnline'] == true,
          'country': 'Ethiopia',
          'language': 'Amharic',
          'category': 'FRIENDS',
          'coverUrl': prof['avatarUrl'].toString(),
        });
      }
    }

    final List<Map<String, dynamic>> sourceList =
        _selectedTopTab == 0 ? followedRoomsList : onlineOnlyRooms;

    final visibleRooms = sourceList.where((r) {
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

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [
            kTopTurquoise,
            kMidEmerald,
            kDeepTeal,
          ],
          stops: [0.0, 0.30, 0.82],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                // Top Navigation & Search Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: () => setState(() => _selectedTopTab = 0),
                        child: Column(
                          children: [
                            Text(
                              "Follow",
                              style: TextStyle(
                                fontSize: _selectedTopTab == 0 ? 20 : 17,
                                fontWeight: FontWeight.w900,
                                color: _selectedTopTab == 0
                                    ? Colors.white
                                    : Colors.white70,
                                shadows: const [
                                  Shadow(
                                    color: Colors.black38,
                                    blurRadius: 4,
                                    offset: Offset(0, 1),
                                  ),
                                ],
                              ),
                            ),
                            if (_selectedTopTab == 0)
                              Container(
                                margin: const EdgeInsets.only(top: 4),
                                width: 24,
                                height: 3.5,
                                decoration: BoxDecoration(
                                  color: kGoldBright,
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
                                fontSize: _selectedTopTab == 1 ? 21 : 17,
                                fontWeight: FontWeight.w900,
                                color: _selectedTopTab == 1
                                    ? Colors.white
                                    : Colors.white70,
                                shadows: const [
                                  Shadow(
                                    color: Colors.black38,
                                    blurRadius: 4,
                                    offset: Offset(0, 1),
                                  ),
                                ],
                              ),
                            ),
                            if (_selectedTopTab == 1)
                              Container(
                                margin: const EdgeInsets.only(top: 4),
                                width: 24,
                                height: 3.5,
                                decoration: BoxDecoration(
                                  color: kGoldBright,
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
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _isSearching
                                ? kGoldBright
                                : Colors.black.withOpacity(0.28),
                            border: Border.all(
                              color:
                                  _isSearching ? kGoldBright : Colors.white38,
                              width: 1.2,
                            ),
                          ),
                          child: Icon(
                            _isSearching
                                ? Icons.close_rounded
                                : Icons.search_rounded,
                            color: _isSearching ? Colors.black : Colors.white,
                            size: 22,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      GestureDetector(
                        onTap: _showRankSheet,
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: const Color(0xFF16110A),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: kGoldBright, width: 1.4),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.3),
                                blurRadius: 6,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.emoji_events_rounded,
                            color: kGoldBright,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Category Filter Bar (All / HOT / Country / Language)
                if (_selectedTopTab == 1 && !_isSearching)
                  SizedBox(
                    height: 38,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [
                        _buildFilterChip(
                          label: "All",
                          isSelected: _selectedCategory == 0,
                          onTap: () => setState(() => _selectedCategory = 0),
                        ),
                        _buildFilterChip(
                          label: "HOT",
                          icon: Icons.local_fire_department_rounded,
                          isSelected: _selectedCategory == 1,
                          onTap: () => setState(() => _selectedCategory = 1),
                        ),
                        _buildFilterChip(
                          label: _selectedCountry == 'All'
                              ? "Country"
                              : _selectedCountry,
                          icon: Icons.public_rounded,
                          isSelected: _selectedCategory == 2,
                          onTap: _showCountryPicker,
                        ),
                        _buildFilterChip(
                          label: _selectedLanguage == 'All'
                              ? "Language"
                              : _selectedLanguage,
                          icon: Icons.translate_rounded,
                          isSelected: _selectedCategory == 3,
                          onTap: _showLanguagePicker,
                        ),
                      ],
                    ),
                  ),

                // Live Search Bar
                if (_isSearching)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                    child: TextField(
                      controller: _searchController,
                      focusNode: _searchFocusNode,
                      autofocus: true,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                      cursorColor: kGoldBright,
                      decoration: InputDecoration(
                        hintText:
                            "Search by User ID (e.g. 100086), host, or room...",
                        hintStyle: const TextStyle(
                          color: Colors.white60,
                          fontSize: 13,
                        ),
                        prefixIcon: const Icon(Icons.search_rounded,
                            color: kGoldBright),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.cancel_rounded,
                                    color: Colors.white70, size: 19),
                                onPressed: () {
                                  _onSearchQueryChanged('');
                                  _searchController.clear();
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: kCardDeep.withOpacity(0.92),
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 10),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide:
                              const BorderSide(color: kGoldSoft, width: 1.2),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide:
                              const BorderSide(color: kGoldBright, width: 1.8),
                        ),
                      ),
                      onChanged: _onSearchQueryChanged,
                    ),
                  ),

                // Main Rooms & Matched Users Content
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 94),
                    children: [
                      // Promo Banners (Room Ranking & Events Center)
                      if (_selectedTopTab == 1 && q.isEmpty) ...[
                        Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                onTap: _showRankSheet,
                                child: Container(
                                  height: 68,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 10),
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      colors: [
                                        Color(0xFF3E2D12),
                                        Color(0xFF1D1508),
                                      ],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                        color: kGoldBright.withOpacity(0.85),
                                        width: 1.2),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withOpacity(0.25),
                                        blurRadius: 6,
                                        offset: const Offset(0, 3),
                                      ),
                                    ],
                                  ),
                                  child: const Row(
                                    children: [
                                      Icon(Icons.emoji_events_rounded,
                                          color: kGoldBright, size: 28),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              "Room Ranking",
                                              style: TextStyle(
                                                color: kGoldBright,
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w900,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            SizedBox(height: 2),
                                            Text(
                                              "Top live hosts",
                                              style: TextStyle(
                                                color: Colors.white70,
                                                fontSize: 10,
                                              ),
                                            ),
                                          ],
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
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 10),
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      colors: [
                                        Color(0xFF0F4C5C),
                                        Color(0xFF072832),
                                      ],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                        color: kMintGlow.withOpacity(0.75),
                                        width: 1.2),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withOpacity(0.25),
                                        blurRadius: 6,
                                        offset: const Offset(0, 3),
                                      ),
                                    ],
                                  ),
                                  child: const Row(
                                    children: [
                                      Icon(Icons.celebration_rounded,
                                          color: kMintGlow, size: 28),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              "Events Center",
                                              style: TextStyle(
                                                color: kMintGlow,
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w900,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            SizedBox(height: 2),
                                            Text(
                                              "Rewards & bonus",
                                              style: TextStyle(
                                                color: Colors.white70,
                                                fontSize: 10,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                      ],

                      if (q.isNotEmpty &&
                          (_isSearchingDb || _matchedUsers.isNotEmpty)) ...[
                        Row(
                          children: [
                            Text(
                              _isSearchingDb
                                  ? "Searching Users..."
                                  : "Users Matched (${_matchedUsers.length})",
                              style: const TextStyle(
                                color: kGoldBright,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ..._matchedUsers.map((u) {
                          final String uUid = u['uid'].toString();
                          final String uName = u['name'].toString();
                          final int uNumId =
                              (u['numericId'] as num?)?.toInt() ?? 0;
                          final String uAvatar = u['avatarUrl'].toString();
                          final avatarImg = _resolveAvatar(uAvatar);
                          final String myUid =
                              FirebaseAuth.instance.currentUser?.uid ?? '';

                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: kCardDeep.withOpacity(0.92),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                  color: kGoldSoft.withOpacity(0.6), width: 1),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 21,
                                  backgroundColor: kCardDark,
                                  backgroundImage: avatarImg,
                                  child: avatarImg == null
                                      ? const Icon(Icons.person,
                                          color: kGoldBright, size: 22)
                                      : null,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        uName,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        "ID: $uNumId",
                                        style: const TextStyle(
                                          color: kMintGlow,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (myUid.isNotEmpty && myUid != uUid) ...[
                                  IconButton(
                                    tooltip: "Chat",
                                    icon: const Icon(
                                        Icons.chat_bubble_outline_rounded,
                                        color: kMintGlow,
                                        size: 20),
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
                                ],
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: kGoldBright,
                                    foregroundColor: Colors.black,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 8),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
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
                                    "Enter Room",
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                        const SizedBox(height: 10),
                      ],

                      Row(
                        children: [
                          Text(
                            q.isNotEmpty
                                ? "Room Results (${visibleRooms.length})"
                                : (_selectedTopTab == 0
                                    ? "Followed Parties ♥"
                                    : "Live Parties 🎧"),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              shadows: [
                                Shadow(
                                  color: Colors.black45,
                                  blurRadius: 4,
                                  offset: Offset(0, 1),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.3),
                              borderRadius: BorderRadius.circular(12),
                              border:
                                  Border.all(color: kMintGlow.withOpacity(0.5)),
                            ),
                            child: Text(
                              _selectedTopTab == 0
                                  ? "${visibleRooms.length} Followed"
                                  : "${visibleRooms.length} Online",
                              style: const TextStyle(
                                color: kMintGlow,
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (visibleRooms.isEmpty && _matchedUsers.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(28),
                          decoration: BoxDecoration(
                            color: kCardDeep.withOpacity(0.85),
                            borderRadius: BorderRadius.circular(18),
                            border:
                                Border.all(color: kGoldSoft.withOpacity(0.4)),
                          ),
                          child: Column(
                            children: [
                              Icon(
                                _selectedTopTab == 0
                                    ? Icons.favorite_border_rounded
                                    : Icons.mic_off_rounded,
                                color: kGoldBright,
                                size: 38,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                q.isNotEmpty
                                    ? "No user or room matched \"$_searchQuery\""
                                    : (_selectedTopTab == 0
                                        ? "You haven't followed anyone yet.\nFollow hosts inside a room or tap ♥ on a party!"
                                        : "No one is currently online in a party.\nTap the gold mic button below to start your own party!"),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.bold,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        )
                      else if (visibleRooms.isNotEmpty)
                        ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: visibleRooms.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final item = visibleRooms[index];
                            final roomId = item["id"].toString();
                            final roomTitle = item["title"].toString();
                            final roomHost = item["host"].toString();
                            final String hostUid =
                                (item["hostUid"] ?? '').toString().trim();
                            final int hostNumId =
                                (item["hostNumericId"] as num?)?.toInt() ?? 0;
                            final roomMembers =
                                (item["members"] as num).toInt();
                            final bool isLiveNow = item["isLive"] == true &&
                                roomMembers > 0;
                            final String categoryTag =
                                (item["category"] ?? "CHATTING").toString();
                            final String countryTag =
                                (item["country"] ?? "").toString();
                            final String coverUrl =
                                (item["coverUrl"] ?? "").toString();
                            final ImageProvider? coverImg =
                                _resolveAvatar(coverUrl);
                            final isFollowed =
                                _followedRoomIds.contains(roomId) ||
                                    (hostUid.isNotEmpty &&
                                        _followedHostUids.contains(hostUid));

                            return GestureDetector(
                              onTap: () => _joinExistingRoom(item),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 11),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [
                                      Color(0xFF105256),
                                      Color(0xFF07292D),
                                    ],
                                    begin: Alignment.centerLeft,
                                    end: Alignment.centerRight,
                                  ),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                      color: kGoldBright.withOpacity(0.75),
                                      width: 1.2),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.3),
                                      blurRadius: 8,
                                      offset: const Offset(0, 3),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 58,
                                      height: 58,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(15),
                                        gradient: const LinearGradient(
                                          colors: [
                                            Color(0xFF2B2118),
                                            Color(0xFF140E08),
                                          ],
                                        ),
                                        border: Border.all(
                                            color: kGoldBright, width: 1.5),
                                        image: coverImg != null
                                            ? DecorationImage(
                                                image: coverImg,
                                                fit: BoxFit.cover,
                                              )
                                            : null,
                                      ),
                                      child: coverImg == null
                                          ? const Icon(
                                              Icons.graphic_eq_rounded,
                                              color: kGoldBright,
                                              size: 28,
                                            )
                                          : null,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 1.5),
                                                decoration: BoxDecoration(
                                                  color: (isLiveNow
                                                          ? kMintGlow
                                                          : Colors.white38)
                                                      .withOpacity(0.2),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  border: Border.all(
                                                      color: (isLiveNow
                                                              ? kMintGlow
                                                              : Colors.white54)
                                                          .withOpacity(0.65),
                                                      width: 0.8),
                                                ),
                                                child: Text(
                                                  isLiveNow
                                                      ? "LIVE"
                                                      : "FOLLOWED",
                                                  style: TextStyle(
                                                    color: isLiveNow
                                                        ? kMintGlow
                                                        : Colors.white70,
                                                    fontSize: 9,
                                                    fontWeight: FontWeight.w900,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 5),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 1.5),
                                                decoration: BoxDecoration(
                                                  color: kGoldBright
                                                      .withOpacity(0.16),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  border: Border.all(
                                                    color: kGoldBright
                                                        .withOpacity(0.45),
                                                    width: 0.7,
                                                  ),
                                                ),
                                                child: Text(
                                                  categoryTag,
                                                  style: const TextStyle(
                                                    color: kGoldBright,
                                                    fontSize: 8.5,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Expanded(
                                                child: Text(
                                                  roomTitle,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontWeight: FontWeight.w900,
                                                    fontSize: 14.5,
                                                  ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            hostNumId > 0
                                                ? "Host: $roomHost • ID: $hostNumId"
                                                : "Host: $roomHost",
                                            style: const TextStyle(
                                              color: kGoldBright,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          if (countryTag.isNotEmpty) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              countryTag,
                                              style: const TextStyle(
                                                color: Colors.white60,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        GestureDetector(
                                          onTap: () =>
                                              _toggleFollowRoomAndHost(item),
                                          child: Icon(
                                            isFollowed
                                                ? Icons.favorite
                                                : Icons.favorite_border,
                                            color: isFollowed
                                                ? kCoralAccent
                                                : kGoldBright,
                                            size: 20,
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color:
                                                Colors.black.withOpacity(0.45),
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            border: Border.all(
                                                color: kMintGlow
                                                    .withOpacity(0.5)),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(Icons.whatshot,
                                                  color: Colors.orangeAccent,
                                                  size: 12),
                                              const SizedBox(width: 3),
                                              Text(
                                                "$roomMembers",
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ],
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
                    ],
                  ),
                ),
              ],
            ),

            // Floating Create / Enter My Room Mic Button
            Positioned(
              bottom: 24,
              right: 18,
              child: Container(
                height: 64,
                width: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    colors: [
                      Color(0xFF2B2118),
                      Color(0xFF140E08),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  border: Border.all(color: kGoldBright, width: 2.2),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.45),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(32),
                    onTap: _handleEnterMyRoom,
                    child: const Center(
                      child: Icon(
                        Icons.mic_rounded,
                        size: 32,
                        color: kGoldBright,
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
}

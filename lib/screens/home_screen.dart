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
  int _selectedTopTab = 1;
  bool _isSearching = false;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final Set<String> _followedRoomIds = {'room_dessie_vip'};

  List<Map<String, dynamic>> _liveRooms = [];
  List<Map<String, dynamic>> _matchedUsers = [];
  bool _isSearchingDb = false;
  StreamSubscription? _roomsSub;
  Timer? _searchDebounce;

  static const Color kTopTurquoise = Color(0xFF00BFA5);
  static const Color kMidEmerald = Color(0xFF00695C);
  static const Color kDeepTeal = Color(0xFF062426);
  static const Color kCardDark = Color(0xFF0B3539);
  static const Color kCardDeep = Color(0xFF072225);
  static const Color kGoldBright = Color(0xFFFFD700);
  static const Color kGoldSoft = Color(0xFFE5B84B);
  static const Color kMintGlow = Color(0xFF26E6C8);

  final List<Map<String, dynamic>> _defaultRooms = [
    {
      "id": "room_dessie_vip",
      "title": "Dessie VIP Chill 🎧",
      "host": "Amina",
      "hostUid": "",
      "hostNumericId": 100001,
      "members": 92,
    },
  ];

  @override
  void initState() {
    super.initState();
    _listenLiveRooms();
  }

  void _listenLiveRooms() {
    _roomsSub = FirebaseFirestore.instance
        .collection('rooms')
        .limit(50)
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      final List<Map<String, dynamic>> loaded = [];
      final Set<String> seenIds = {};

      for (final doc in snap.docs) {
        final d = doc.data();
        final String rId = doc.id;
        seenIds.add(rId);

        final Map activeSeats =
            d['activeSeats'] is Map ? d['activeSeats'] as Map : {};
        final int seatedCount = activeSeats.length;
        final int baseMembers = (d['members'] as num?)?.toInt() ?? 0;
        final int displayMembers =
            seatedCount > 0 ? seatedCount : (baseMembers > 0 ? baseMembers : 1);

        loaded.add({
          "id": rId,
          "title": (d['roomTitle'] ?? d['title'] ?? "Party Lounge").toString(),
          "host": (d['hostName'] ?? "Host").toString(),
          "hostUid": (d['hostUid'] ?? "").toString(),
          "hostNumericId": (d['hostNumericId'] as num?)?.toInt() ??
              (d['numericId'] as num?)?.toInt() ??
              0,
          "members": displayMembers,
        });
      }

      for (final def in _defaultRooms) {
        if (!seenIds.contains(def["id"])) {
          loaded.add(Map<String, dynamic>.from(def));
        }
      }

      setState(() {
        _liveRooms = loaded;
      });
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _roomsSub?.cancel();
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

        // 1. Direct numericId lookup in `users` collection (e.g. 100086)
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

        // 2. Also scan recent users by partial numericId or name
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

        // Ensure any live room owned by a matched user is also surfaced in _liveRooms
        if (foundUsers.isNotEmpty) {
          final List<Map<String, dynamic>> updatedRooms = List.from(_liveRooms);
          for (final u in foundUsers) {
            final String targetRoomId = u['roomId'].toString();
            final int idx =
                updatedRooms.indexWhere((r) => r['id'] == targetRoomId);
            if (idx != -1) {
              updatedRooms[idx]['hostNumericId'] = u['numericId'];
            } else {
              final rDoc = await db.collection('rooms').doc(targetRoomId).get();
              if (rDoc.exists && rDoc.data() != null) {
                final rd = rDoc.data()!;
                updatedRooms.add({
                  "id": targetRoomId,
                  "title": (rd['roomTitle'] ??
                          rd['title'] ??
                          "${u['name']}'s Lounge")
                      .toString(),
                  "host": u['name'].toString(),
                  "hostUid": u['uid'].toString(),
                  "hostNumericId": u['numericId'],
                  "members": 1,
                });
              }
            }
          }
          if (mounted) {
            setState(() {
              _liveRooms = updatedRooms;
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
      final hostName = user?.displayName ?? 'Host';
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
        'hostNumericId': permanentNumericId,
        'hostUid': hostUid,
        'hostName': hostName,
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
      final myName = user?.displayName ?? 'User';

      final permanentNumericId = await UserIdService.getOrCreatePermanentId(
        myUid,
        defaultName: myName,
      );

      if (mounted) {
        Navigator.pop(context);
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => VoiceRoomScreen(
              roomTitle: roomItem["title"].toString(),
              roomId: roomItem["id"].toString(),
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

  void _showRankSheet() {
    final listSource = _liveRooms.isNotEmpty ? _liveRooms : _defaultRooms;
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
                    "Top Active Rooms",
                    style: TextStyle(
                      color: kGoldBright,
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ...listSource.take(8).map((r) {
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

  @override
  Widget build(BuildContext context) {
    final String q = _searchQuery.trim().toLowerCase();
    final List<Map<String, dynamic>> baseRooms =
        _liveRooms.isNotEmpty ? _liveRooms : _defaultRooms;
    final Set<String> matchedOwnerUids =
        _matchedUsers.map((u) => u['uid'].toString()).toSet();

    final visibleRooms = baseRooms.where((r) {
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
      if (_selectedTopTab == 0) {
        return _followedRoomIds.contains(r["id"]);
      }
      return true;
    }).toList();

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [
            kTopTurquoise,
            kMidEmerald,
            kDeepTeal,
          ],
          stops: [0.0, 0.34, 0.85],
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
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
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

                // Functional Live Search Bar (Searches Rooms & User Numeric IDs)
                if (_isSearching)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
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
                        hintText: "Search by User ID (e.g. 100086), host, or room...",
                        hintStyle: const TextStyle(
                          color: Colors.white60,
                          fontSize: 13,
                        ),
                        prefixIcon:
                            const Icon(Icons.search_rounded, color: kGoldBright),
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
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 90),
                    children: [
                      // Matched Users by ID / Name section when searching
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
                              "${visibleRooms.length} Live",
                              style: const TextStyle(
                                color: kMintGlow,
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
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
                              const Icon(Icons.search_off_rounded,
                                  color: kGoldBright, size: 38),
                              const SizedBox(height: 8),
                              Text(
                                q.isNotEmpty
                                    ? "No user or room matched \"$_searchQuery\""
                                    : "No followed rooms yet.",
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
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
                            final int hostNumId =
                                (item["hostNumericId"] as num?)?.toInt() ?? 0;
                            final roomMembers =
                                (item["members"] as num).toInt();
                            final isFollowed =
                                _followedRoomIds.contains(roomId);

                            return GestureDetector(
                              onTap: () => _joinExistingRoom(item),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 10),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [
                                      Color(0xFF0E4749),
                                      Color(0xFF08272B),
                                    ],
                                    begin: Alignment.centerLeft,
                                    end: Alignment.centerRight,
                                  ),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                      color: kGoldBright.withOpacity(0.85),
                                      width: 1.2),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.28),
                                      blurRadius: 6,
                                      offset: const Offset(0, 3),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 54,
                                      height: 54,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(14),
                                        gradient: const LinearGradient(
                                          colors: [
                                            Color(0xFF2B2118),
                                            Color(0xFF140E08),
                                          ],
                                        ),
                                        border: Border.all(
                                            color: kGoldBright, width: 1.4),
                                      ),
                                      child: const Icon(
                                        Icons.graphic_eq_rounded,
                                        color: kGoldBright,
                                        size: 28,
                                      ),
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
                                                  color: kMintGlow
                                                      .withOpacity(0.18),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  border: Border.all(
                                                      color: kMintGlow
                                                          .withOpacity(0.6),
                                                      width: 0.8),
                                                ),
                                                child: const Text(
                                                  "LIVE",
                                                  style: TextStyle(
                                                    color: kMintGlow,
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.w900,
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
                                          const SizedBox(height: 5),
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
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        GestureDetector(
                                          onTap: () {
                                            setState(() {
                                              if (isFollowed) {
                                                _followedRoomIds.remove(roomId);
                                              } else {
                                                _followedRoomIds.add(roomId);
                                              }
                                            });
                                          },
                                          child: Icon(
                                            isFollowed
                                                ? Icons.favorite
                                                : Icons.favorite_border,
                                            color: isFollowed
                                                ? Colors.redAccent
                                                : kGoldBright,
                                            size: 19,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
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
                                                    .withOpacity(0.45)),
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

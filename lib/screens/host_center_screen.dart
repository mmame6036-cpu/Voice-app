import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/room_session_manager.dart';
import 'points_wallet_screen.dart';
import 'task_screen.dart';
import 'vip_screen.dart';

bool _gt(num a, num b) {
  return a.compareTo(b).sign == 1;
}

bool _lt(num a, num b) {
  return a.compareTo(b).sign == -1;
}

bool _gte(num a, num b) {
  return a.compareTo(b).sign != -1;
}

bool _lte(num a, num b) {
  return a.compareTo(b).sign != 1;
}

dynamic _d(Object? v) {
  return v;
}

class HostCenterScreen extends StatefulWidget {
  const HostCenterScreen({super.key});

  @override
  State createState() {
    return _HostCenterScreenState();
  }
}

class _HostCenterScreenState extends State {
  final User? currentUser = FirebaseAuth.instance.currentUser;
  final TextEditingController _agencyInputController = TextEditingController();
  bool _isJoining = false;
  bool _isClaimingReward = false;
  int _selectedRecordTab = 0;
  String _ownedAgencyId = "";
  String _ownedAgencyName = "";
  Timer? _clockTicker;
  int _sessionExtraSeconds = 0;
  String _trackedDateKey = "";

  // Synchronized 100% with TaskScreen & Admin Dashboard hostLevel (1-13: L -> S)
  static const List _hostPolicyTiers = [
    {"level": "S", "req": 50000000, "reward": 180000, "maxHours": 2},
    {"level": "A", "req": 30000000, "reward": 150000, "maxHours": 2},
    {"level": "B", "req": 15000000, "reward": 120000, "maxHours": 2},
    {"level": "C", "req": 7000000, "reward": 90000, "maxHours": 2},
    {"level": "D", "req": 4000000, "reward": 75000, "maxHours": 2},
    {"level": "E", "req": 2000000, "reward": 54000, "maxHours": 2},
    {"level": "F", "req": 1200000, "reward": 43000, "maxHours": 2},
    {"level": "G", "req": 900000, "reward": 27000, "maxHours": 2},
    {"level": "H", "req": 300000, "reward": 18000, "maxHours": 2},
    {"level": "I", "req": 150000, "reward": 10000, "maxHours": 2},
    {"level": "J", "req": 50000, "reward": 5000, "maxHours": 2},
    {"level": "K", "req": 24000, "reward": 2500, "maxHours": 2},
    {"level": "L", "req": 0, "reward": 500, "maxHours": 2},
  ];

  @override
  void initState() {
    super.initState();
    _trackedDateKey = _getTodayDateKey();
    _checkOwnedAgency();
    _clockTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final nowKey = _getTodayDateKey();
      if (_trackedDateKey != nowKey) {
        setState(() {
          _trackedDateKey = nowKey;
          _sessionExtraSeconds = 0;
        });
        return;
      }
      final mgr = RoomSessionManager.instance;
      if (mgr.hasActiveRoom && mgr.seatedIndex != null && !mgr.isMuted) {
        setState(() {
          _sessionExtraSeconds += 1;
        });
      } else {
        setState(() {});
      }
    });
  }

  Future _checkOwnedAgency() async {
    final user = currentUser;
    if (user == null) return;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('agencies')
          .where('ownerUid', isEqualTo: user.uid)
          .limit(1)
          .get();
      if (snap.docs.isNotEmpty) {
        final doc = snap.docs.first;
        final data = doc.data();
        if (mounted) {
          setState(() {
            _ownedAgencyId = doc.id;
            _ownedAgencyName = (data['name'] ?? 'My Agency').toString();
          });
        }
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _clockTicker?.cancel();
    _agencyInputController.dispose();
    super.dispose();
  }

  // App 24-hour day resets at 9:00 PM EAT (21:00 EAT == 18:00 UTC)
  DateTime _getAppCycleNow() {
    return DateTime.now().toUtc().add(const Duration(hours: 6));
  }

  String _getTodayDateKey() {
    final cycleNow = _getAppCycleNow();
    final String y = cycleNow.year.toString();
    final String m = cycleNow.month.toString().padLeft(2, '0');
    final String d = cycleNow.day.toString().padLeft(2, '0');
    return "$y-$m-$d";
  }

  String _getCountdownToReset() {
    final cycleNow = _getAppCycleNow();
    final nextReset =
        DateTime.utc(cycleNow.year, cycleNow.month, cycleNow.day + 1);
    final diff = nextReset.difference(cycleNow);
    final String hh = diff.inHours.toString().padLeft(2, '0');
    final String mm = diff.inMinutes.remainder(60).toString().padLeft(2, '0');
    final String ss = diff.inSeconds.remainder(60).toString().padLeft(2, '0');
    return "$hh:$mm:$ss";
  }

  String _getFormattedShortDate() {
    final cycleNow = _getAppCycleNow();
    final String m = cycleNow.month.toString().padLeft(2, '0');
    final String d = cycleNow.day.toString().padLeft(2, '0');
    return "$m.$d - $m.$d";
  }

  String _getFormattedTime() {
    final now = DateTime.now().toUtc().add(const Duration(hours: 3));
    final String h = now.hour.toString().padLeft(2, '0');
    final String min = now.minute.toString().padLeft(2, '0');
    return "$h:$min (EAT)";
  }

  ImageProvider? _resolveAvatarProvider(String avatarUrl) {
    if (avatarUrl.isEmpty) return null;
    if (avatarUrl.startsWith('data:image')) {
      try {
        final int commaIdx = avatarUrl.indexOf(',');
        if (commaIdx != -1) {
          final Uint8List bytes =
              base64Decode(avatarUrl.substring(commaIdx + 1));
          return MemoryImage(bytes);
        }
      } catch (_) {
        return null;
      }
    }
    return NetworkImage(avatarUrl);
  }

  bool _isFaceVerified(Map userData) {
    if (userData['isFaceVerified'] != true) return false;
    if (userData['faceLivenessPassed'] != true) return false;
    final String photo = (userData['facePhotoUrl'] ?? '').toString().trim();
    return photo.isNotEmpty;
  }

  // Synchronized with BOTH 7-day gift income (starting from 500/2h Level L) AND Admin Dashboard hostLevel
  Map _calculateTierFromIncomeOrAdminLevel(int hostLevel, int giftIncome7Days) {
    final int maxIdx = _hostPolicyTiers.length - 1;

    // 1. Determine tier from 7-day gift income (500/2h L -> 180,000/2h S)
    int incomeIdx = maxIdx;
    for (int i = 0; i < _hostPolicyTiers.length; i++) {
      final int req = (_hostPolicyTiers[i]['req'] as num).toInt();
      if (giftIncome7Days >= req) {
        incomeIdx = i;
        break;
      }
    }

    // 2. Compare with Admin Dashboard `hostLevel` (1 = L/500, 2 = K/2500 ... 13 = S/180000)
    final int clampedLevel = hostLevel.clamp(1, _hostPolicyTiers.length);
    final int adminIdx = (maxIdx - (clampedLevel - 1)).clamp(0, maxIdx);

    // Take whichever tier is higher (lower index in descending list)
    final int idx = incomeIdx < adminIdx ? incomeIdx : adminIdx;
    final tier = _hostPolicyTiers[idx] as Map;
    final int currentReward = (tier['reward'] as num).toInt();

    if (idx == 0) {
      return {
        "currentReward": currentReward,
        "nextReward": currentReward,
        "nextReq": (tier['req'] as num).toInt(),
        "stillNeed": 0,
        "progress": 1.0,
        "level": tier['level'],
      };
    }

    final higherTier = _hostPolicyTiers[idx - 1] as Map;
    final int nextReq = (higherTier['req'] as num).toInt();
    final int nextReward = (higherTier['reward'] as num).toInt();
    final int base = (tier['req'] as num).toInt();
    final int stillNeed = (nextReq - giftIncome7Days).clamp(0, nextReq);
    int span = nextReq - base;
    if (_lte(span, 0)) span = 1;
    final double progress = ((giftIncome7Days - base) / span).clamp(0.0, 1.0);

    return {
      "currentReward": currentReward,
      "nextReward": nextReward,
      "nextReq": nextReq,
      "stillNeed": stillNeed,
      "progress": progress,
      "level": tier['level'],
    };
  }

  void _openTaskCenterForBiometricOrSalary() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const TaskScreen()),
    );
  }

  Future _claimDailyMicReward({
    required int liveMinutesToday,
    required int currentTwoHourReward,
    required String currentLevel,
    required bool isStarterPeriod,
    required bool alreadyClaimedToday,
    required bool faceVerified,
  }) async {
    final user = currentUser;
    if (user == null) return;

    if (!faceVerified) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Please complete Face Verification in Task Center first."),
        ),
      );
      _openTaskCenterForBiometricOrSalary();
      return;
    }

    final String todayKey = _getTodayDateKey();
    if (alreadyClaimedToday) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text("Today's activity salary has already been claimed.")),
      );
      return;
    }

    final int requiredMinutes = isStarterPeriod ? 60 : 120;
    if (_lt(liveMinutesToday, requiredMinutes)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                "Minimum $requiredMinutes mic minutes required today to claim.")),
      );
      return;
    }

    final int rewardPoints = isStarterPeriod
        ? (currentTwoHourReward < 1000 ? 1000 : currentTwoHourReward)
        : currentTwoHourReward;
    final String sharedTaskKey = "${todayKey}_tier_activity_salary";

    setState(() {
      _isClaimingReward = true;
    });

    try {
      final db = FirebaseFirestore.instance;
      final userRef = db.collection('users').doc(user.uid);
      final hostRef = db.collection('hosts').doc(user.uid);
      final recordRef = hostRef.collection('live_records').doc(todayKey);
      final txRef = db.collection('point_transactions').doc();

      await db.runTransaction((tx) async {
        final uSnap = await tx.get(userRef);
        final uData = uSnap.data() ?? {};
        final claimedMap = uData['claimedTaskKeys'] is Map
            ? uData['claimedTaskKeys'] as Map
            : {};

        if (uData['lastMicClaimDate'] == todayKey ||
            claimedMap[sharedTaskKey] == true) {
          throw Exception("Already claimed today.");
        }

        final bool isNewTaskDay = uData['lastTaskDate'] != todayKey;

        tx.set(
          userRef,
          {
            'points': _d(FieldValue.increment(rewardPoints)),
            'charmExp': _d(FieldValue.increment(rewardPoints)),
            'lastMicClaimDate': _d(todayKey),
            'lastTaskDate': _d(todayKey),
            'claimedTaskKeys.$sharedTaskKey': _d(true),
            'todayTaskPoints': isNewTaskDay
                ? _d(rewardPoints)
                : _d(FieldValue.increment(rewardPoints)),
            'weekTaskPoints': _d(FieldValue.increment(rewardPoints)),
          },
          SetOptions(merge: true),
        );

        tx.set(
          hostRef,
          {
            'baseSalaryPoints': _d(FieldValue.increment(rewardPoints)),
            'lastMicClaimDate': _d(todayKey),
            'updatedAt': _d(FieldValue.serverTimestamp()),
          },
          SetOptions(merge: true),
        );

        tx.set(
          recordRef,
          {
            'dateKey': _d(todayKey),
            'startTime': _d(todayKey),
            'endTime': _d(_getFormattedTime()),
            'durationMinutes': _d(liveMinutesToday),
            'pointsEarned': _d(rewardPoints),
            'createdAt': _d(FieldValue.serverTimestamp()),
          },
          SetOptions(merge: true),
        );

        tx.set(txRef, {
          'userUid': _d(user.uid),
          'senderUid': _d('SYSTEM_HOST_SALARY'),
          'type': _d('HOST_ACTIVITY_SALARY'),
          'taskTitle': _d('Host Activity Salary ($currentLevel)'),
          'points': _d(rewardPoints),
          'coins': _d(0),
          'createdAt': _d(FieldValue.serverTimestamp()),
        });
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF107C41),
            content: Text("Claimed +$rewardPoints Activity Salary Points!"),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final msg = e.toString().replaceFirst('Exception: ', '');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Claim notice: $msg")),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isClaimingReward = false;
        });
      }
    }
  }

  void _showPolicyDialog() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return Container(
          height: MediaQuery.of(context).size.height * 0.85,
          decoration: const BoxDecoration(
            color: Color(0xFFFAF7F2),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Column(
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.black26,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                "Host Policy & Activity Reward Rules",
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF3E2723),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView(
                  physics: const BouncingScrollPhysics(),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2D6C5)),
                      ),
                      child: const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "New Host First Week Starter Period",
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF4E342E),
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            "• First 7 Days: 1 hour on mic daily unlocks Starter Reward + 8,000 Bonus in Task Center.\n"
                            "• After Day 7: Switches permanently to 2 hours daily controlled by Admin Host Level.\n"
                            "• Daily Reset Time: 9:00 PM EAT (21:00 EAT).",
                            style: TextStyle(
                                fontSize: 11.5,
                                color: Colors.black87,
                                height: 1.4),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      "Ordinary Host 2-Hour Reward Table",
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF3E2723),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2D6C5)),
                      ),
                      child: Table(
                        border: TableBorder.all(color: const Color(0xFFEFE6DE)),
                        children: [
                          const TableRow(
                            decoration:
                                BoxDecoration(color: Color(0xFFF5EFEB)),
                            children: [
                              Padding(
                                padding: EdgeInsets.all(8),
                                child: Text("Level",
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11)),
                              ),
                              Padding(
                                padding: EdgeInsets.all(8),
                                child: Text("Income (7d)",
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11)),
                              ),
                              Padding(
                                padding: EdgeInsets.all(8),
                                child: Text("Reward /2h",
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11)),
                              ),
                              Padding(
                                padding: EdgeInsets.all(8),
                                child: Text("Daily Goal",
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11)),
                              ),
                            ],
                          ),
                          ..._hostPolicyTiers.map((rawT) {
                            final t = rawT as Map;
                            String reqLabel = "${t['req']}";
                            if (t['req'] == 0) {
                              reqLabel = "No Target";
                            }
                            return TableRow(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Text("${t['level']}",
                                      style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold)),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Text(reqLabel,
                                      style: const TextStyle(fontSize: 11)),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Text("${t['reward']} /2h",
                                      style: const TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFFD49B42),
                                          fontWeight: FontWeight.bold)),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Text("${t['maxHours']} Hours",
                                      style: const TextStyle(fontSize: 11)),
                                ),
                              ],
                            );
                          }),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showJoinAgencyDialog() {
    final fullNameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final countryCtrl = TextEditingController(text: "Ethiopia");
    final noteCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            VoidCallback? submitAction = () async {
              final inputId = _agencyInputController.text.trim();
              final fullName = fullNameCtrl.text.trim();
              final phone = phoneCtrl.text.trim();
              final country = countryCtrl.text.trim();
              final note = noteCtrl.text.trim();

              if (inputId.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                      content: Text("Please enter Agent / Agency ID.")),
                );
                return;
              }
              if (fullName.isEmpty || phone.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                      content:
                          Text("Please fill Full Name and Phone Number.")),
                );
                return;
              }

              setDialogState(() {
                _isJoining = true;
              });

              try {
                final db = FirebaseFirestore.instance;
                final agencyDoc =
                    await db.collection('agencies').doc(inputId).get();

                if (!agencyDoc.exists) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text("Agency ID not found.")),
                    );
                  }
                  setDialogState(() {
                    _isJoining = false;
                  });
                  return;
                }

                final agencyData = agencyDoc.data() ?? {};
                final String agencyName =
                    (agencyData['name'] ?? agencyData['agencyName'] ?? inputId)
                        .toString();
                String ownerUid =
                    (agencyData['ownerUid'] ?? '').toString().trim();
                final int ownerNumId =
                    (agencyData['ownerNumericId'] as num?)?.toInt() ??
                        (int.tryParse(inputId) ?? 0);

                if (ownerUid.isEmpty && ownerNumId > 0) {
                  final uQuery = await db
                      .collection('users')
                      .where('numericId', isEqualTo: ownerNumId)
                      .limit(1)
                      .get();
                  if (uQuery.docs.isNotEmpty) {
                    ownerUid = uQuery.docs.first.id;
                  }
                }

                if (ownerUid.isEmpty) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                          content:
                              Text("Agency owner account not linked yet.")),
                    );
                  }
                  setDialogState(() {
                    _isJoining = false;
                  });
                  return;
                }

                final applicantSnap =
                    await db.collection('users').doc(currentUser!.uid).get();
                final appData = applicantSnap.data() ?? {};
                final int appNumericId =
                    (appData['numericId'] as num?)?.toInt() ?? 0;
                final String appAvatar =
                    (appData['avatarUrl'] ?? appData['photoURL'] ?? '')
                        .toString();

                final ownerSnap =
                    await db.collection('users').doc(ownerUid).get();
                final ownerData = ownerSnap.data() ?? {};
                final String ownerName =
                    (ownerData['name'] ?? ownerData['nickname'] ?? agencyName)
                        .toString();
                final String ownerAvatar =
                    (ownerData['avatarUrl'] ?? ownerData['photoURL'] ?? '')
                        .toString();

                final reqRef = db.collection('agency_join_requests').doc();
                final String reqId = reqRef.id;

                await reqRef.set({
                  'requestId': reqId,
                  'agencyId': inputId,
                  'agencyName': agencyName,
                  'ownerUid': ownerUid,
                  'ownerNumericId': ownerNumId,
                  'applicantUid': currentUser!.uid,
                  'applicantNumericId': appNumericId,
                  'applicantName': fullName,
                  'applicantAvatar': appAvatar,
                  'phone': phone,
                  'country': country,
                  'note': note,
                  'status': 'PENDING',
                  'createdAt': FieldValue.serverTimestamp(),
                });

                final ids = [currentUser!.uid, ownerUid]..sort();
                final String chatId = "${ids[0]}_${ids[1]}";
                final String summaryText =
                    "Host Application Form ($fullName • ID: $appNumericId) for $agencyName";

                final chatRef = db.collection('direct_chats').doc(chatId);
                await chatRef.collection('messages').add({
                  'senderUid': currentUser!.uid,
                  'type': 'agency_join_form',
                  'requestId': reqId,
                  'agencyId': inputId,
                  'agencyName': agencyName,
                  'ownerUid': ownerUid,
                  'applicantUid': currentUser!.uid,
                  'applicantNumericId': appNumericId,
                  'applicantName': fullName,
                  'phone': phone,
                  'country': country,
                  'note': note,
                  'formStatus': 'PENDING',
                  'text': summaryText,
                  'timestamp': FieldValue.serverTimestamp(),
                });

                await chatRef.set({
                  'participants': [currentUser!.uid, ownerUid],
                  'participantNames': {
                    currentUser!.uid: fullName,
                    ownerUid: ownerName,
                  },
                  'participantAvatars': {
                    currentUser!.uid: appAvatar,
                    ownerUid: ownerAvatar,
                  },
                  'lastMessage': summaryText,
                  'updatedAt': FieldValue.serverTimestamp(),
                  'unreadCounts': {
                    ownerUid: FieldValue.increment(1),
                    currentUser!.uid: 0,
                  },
                }, SetOptions(merge: true));

                await db.collection('hosts').doc(currentUser!.uid).set({
                  'pendingAgencyId': _d(inputId),
                  'pendingAgencyName': _d(agencyName),
                  'status': _d('pending'),
                  'updatedAt': _d(FieldValue.serverTimestamp()),
                }, SetOptions(merge: true));

                if (mounted) {
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      backgroundColor: Color(0xFF107C41),
                      content: Text(
                          "Application form sent to Agent! Awaiting Agree/Reject."),
                    ),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text("Error: $e")),
                  );
                }
              } finally {
                setDialogState(() {
                  _isJoining = false;
                });
              }
            };

            Widget submitChild = const Text(
              "Send Form",
              style:
                  TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            );

            if (_isJoining) {
              submitAction = null;
              submitChild = const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white),
              );
            }

            InputDecoration fieldDeco(String hint) => InputDecoration(
                  hintText: hint,
                  hintStyle:
                      const TextStyle(color: Colors.black38, fontSize: 12.5),
                  filled: true,
                  fillColor: Colors.white,
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Color(0xFFE2D6C5)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Color(0xFFE2D6C5)),
                  ),
                );

            return AlertDialog(
              backgroundColor: const Color(0xFFFAF7F2),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              title: const Text(
                "Host Agency Application Form",
                style: TextStyle(
                    color: Color(0xFF3E2723),
                    fontWeight: FontWeight.bold,
                    fontSize: 16),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      "Fill out your details and Agent ID. The Agent will receive your form in Messages with Agree / Reject buttons.",
                      style: TextStyle(color: Colors.black54, fontSize: 11.5),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _agencyInputController,
                      style: const TextStyle(
                          color: Color(0xFF3E2723), fontSize: 13),
                      decoration: fieldDeco("Agent / Agency ID (e.g. 100083)"),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: fullNameCtrl,
                      style: const TextStyle(
                          color: Color(0xFF3E2723), fontSize: 13),
                      decoration: fieldDeco("Your Full Name"),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: phoneCtrl,
                      keyboardType: TextInputType.phone,
                      style: const TextStyle(
                          color: Color(0xFF3E2723), fontSize: 13),
                      decoration: fieldDeco("Phone / WhatsApp / Telegram"),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: countryCtrl,
                      style: const TextStyle(
                          color: Color(0xFF3E2723), fontSize: 13),
                      decoration: fieldDeco("Country (e.g. Ethiopia)"),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: noteCtrl,
                      maxLines: 2,
                      style: const TextStyle(
                          color: Color(0xFF3E2723), fontSize: 13),
                      decoration: fieldDeco("Extra Note (Optional)"),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                  },
                  child: const Text("Cancel",
                      style: TextStyle(color: Colors.black54)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4A3528),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: submitAction,
                  child: submitChild,
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showWithdrawDialog({
    required int availablePoints,
    required String currentLevel,
    required bool isLinked,
    required bool faceVerified,
  }) {
    final double usdValue = availablePoints / 10000.0;
    final bool isLevelEligible =
        currentLevel != "None" && currentLevel != "L";
    final bool canWithdraw = isLinked && faceVerified && isLevelEligible;

    String statusText = "Withdrawal locked: Must join an agency first.";
    Color statusColor = const Color(0xFFD32F2F);
    if (!faceVerified) {
      statusText = "Withdrawal locked: Complete Face Verification first.";
    } else if (isLinked) {
      if (canWithdraw) {
        statusText = "Host Tier: Level $currentLevel (Eligible)";
        statusColor = const Color(0xFF107C41);
      } else {
        statusText =
            "Host Tier: Level $currentLevel (Requires Level K or higher)";
      }
    }

    final Color btnColor =
        canWithdraw ? const Color(0xFF4A3528) : Colors.black26;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        VoidCallback? btnAction;
        if (canWithdraw) {
          btnAction = () {
            Navigator.pop(ctx);
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const PointsWalletScreen(),
              ),
            );
          };
        }

        return Container(
          padding: const EdgeInsets.all(20),
          decoration: const BoxDecoration(
            color: Color(0xFFFAF7F2),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "Withdraw Earnings",
                style: TextStyle(
                    color: Color(0xFF3E2723),
                    fontSize: 17,
                    fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              Text(
                "Available Wallet Balance: $availablePoints Points (\$${usdValue.toStringAsFixed(2)} USD)",
                style: const TextStyle(color: Colors.black87, fontSize: 13),
              ),
              const SizedBox(height: 6),
              Text(
                statusText,
                style: TextStyle(
                  color: statusColor,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2D6C5)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.account_balance_wallet,
                        color: Color(0xFFD49B42)),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        "Telebirr / CBE / Abyssinia / Awash / Binance Pay",
                        style: TextStyle(
                            color: Color(0xFF3E2723),
                            fontSize: 12,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: btnColor,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                    elevation: 0,
                  ),
                  onPressed: btnAction,
                  child: const Text(
                    "Proceed to Points Wallet",
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (currentUser == null) {
      return const Scaffold(
        backgroundColor: Color(0xFFF5EFEB),
        body: Center(
          child: Text("Please sign in first.",
              style: TextStyle(color: Colors.black54)),
        ),
      );
    }

    final String todayAppKey = _getTodayDateKey();

    return Scaffold(
      backgroundColor: const Color(0xFFF5EFEB),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios,
              color: Color(0xFF3E2723), size: 20),
          onPressed: () {
            Navigator.pop(context);
          },
        ),
        title: const Text(
          "Host Center",
          style: TextStyle(
            color: Color(0xFF3E2723),
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.task_alt_rounded,
                color: Color(0xFF3E2723), size: 22),
            tooltip: "Task Center",
            onPressed: _openTaskCenterForBiometricOrSalary,
          ),
        ],
      ),
      body: StreamBuilder(
        stream: FirebaseFirestore.instance
            .collection('users')
            .doc(currentUser!.uid)
            .snapshots(),
        builder: (context, userSnapshot) {
          Map userData = {};
          if (userSnapshot.hasData) {
            final doc = userSnapshot.data as DocumentSnapshot;
            if (doc.exists) {
              final raw = doc.data();
              if (raw is Map) {
                userData = raw;
              }
            }
          }

          return StreamBuilder(
            stream: FirebaseFirestore.instance
                .collection('hosts')
                .doc(currentUser!.uid)
                .snapshots(),
            builder: (context, hostSnapshot) {
              Map hostData = {};
              if (hostSnapshot.hasData) {
                final doc = hostSnapshot.data as DocumentSnapshot;
                if (doc.exists) {
                  final raw = doc.data();
                  if (raw is Map) {
                    hostData = raw;
                  }
                }
              }

              String userName = "Host";
              if (userData['name'] != null) {
                userName = userData['name'].toString();
              } else if (userData['nickname'] != null) {
                userName = userData['nickname'].toString();
              } else if (userData['displayName'] != null) {
                userName = userData['displayName'].toString();
              }

              String userNumericId = "100000";
              if (userData['numericId'] != null) {
                userNumericId = userData['numericId'].toString();
              } else if (userData['id'] != null) {
                userNumericId = userData['id'].toString();
              }

              String avatarUrl = "";
              if (userData['avatarUrl'] != null) {
                avatarUrl = userData['avatarUrl'].toString();
              } else if (userData['photoURL'] != null) {
                avatarUrl = userData['photoURL'].toString();
              } else if (userData['avatar'] != null) {
                avatarUrl = userData['avatar'].toString();
              }

              String agencyName = "";
              if (hostData['agencyName'] != null) {
                agencyName = hostData['agencyName'].toString();
              } else if (userData['agencyName'] != null) {
                agencyName = userData['agencyName'].toString();
              } else if (_ownedAgencyName.isNotEmpty) {
                agencyName = _ownedAgencyName;
              }

              String agencyId = "";
              if (hostData['agencyId'] != null) {
                agencyId = hostData['agencyId'].toString();
              } else if (userData['agencyId'] != null) {
                agencyId = userData['agencyId'].toString();
              } else if (_ownedAgencyId.isNotEmpty) {
                agencyId = _ownedAgencyId;
              }
              final bool isLinked = agencyId.isNotEmpty;
              final String pendingAgencyName =
                  (hostData['pendingAgencyName'] ?? '').toString().trim();
              final String hostStatus =
                  (hostData['status'] ?? '').toString().toLowerCase();
              final bool isPendingAgency = !isLinked &&
                  pendingAgencyName.isNotEmpty &&
                  hostStatus == 'pending';

              final bool faceVerified = _isFaceVerified(userData);

              // 24-Hour Daily Reset at 21:00 EAT
              final String storedDateKey = (userData['micDateKey'] ??
                      hostData['micDateKey'] ??
                      todayAppKey)
                  .toString();
              int baseMicMinutes = 0;
              if (storedDateKey == todayAppKey) {
                baseMicMinutes =
                    (hostData['liveDurationMinutesToday'] as num?)?.toInt() ??
                        0;
                if (baseMicMinutes == 0) {
                  baseMicMinutes =
                      (userData['todayMicMinutes'] as num?)?.toInt() ?? 0;
                }
              }
              final int liveMinutesToday =
                  baseMicMinutes + (_sessionExtraSeconds ~/ 60);

              String lastClaimDate = "";
              if (userData['lastMicClaimDate'] != null) {
                lastClaimDate = userData['lastMicClaimDate'].toString();
              } else if (hostData['lastMicClaimDate'] != null) {
                lastClaimDate = hostData['lastMicClaimDate'].toString();
              }
              final Map claimedTasks = userData['claimedTaskKeys'] is Map
                  ? userData['claimedTaskKeys'] as Map
                  : {};
              final String sharedSalaryKey =
                  "${todayAppKey}_tier_activity_salary";
              final bool alreadyClaimedToday = lastClaimDate == todayAppKey ||
                  claimedTasks[sharedSalaryKey] == true;

              int daysSinceStart = 1;
              if (userData['hostVerifiedDate'] != null) {
                final parsedStart =
                    DateTime.tryParse(userData['hostVerifiedDate'].toString());
                if (parsedStart != null) {
                  final eatNow =
                      DateTime.now().toUtc().add(const Duration(hours: 3));
                  daysSinceStart = eatNow.difference(parsedStart).inDays + 1;
                }
              }
              final int consecutiveDays =
                  (userData['consecutiveHostDays'] as num?)?.toInt() ?? 0;
              final bool isStarterPeriod =
                  daysSinceStart <= 7 && consecutiveDays < 7;
              final int requiredDailyMins = isStarterPeriod ? 60 : 120;

              final int availableWalletPoints =
                  (userData['points'] as num?)?.toInt() ?? 0;

              int giftPoints = (hostData['giftPoints'] as num?)?.toInt() ?? 0;
              if (giftPoints == 0) {
                giftPoints =
                    (userData['receivedGiftPoints'] as num?)?.toInt() ?? 0;
              }

              int giftIncome7Days =
                  (hostData['giftIncomeLast7Days'] as num?)?.toInt() ?? 0;
              if (giftIncome7Days == 0) {
                giftIncome7Days =
                    (userData['giftIncomeLast7Days'] as num?)?.toInt() ?? 0;
              }
              if (giftIncome7Days == 0) {
                giftIncome7Days = giftPoints;
              }

              // Read Admin Dashboard `hostLevel` (defaults to 1 = Level L = 500 /2h)
              final int adminHostLevel =
                  (userData['hostLevel'] as num?)?.toInt() ?? 1;

              final tierCalc = _calculateTierFromIncomeOrAdminLevel(
                adminHostLevel,
                giftIncome7Days,
              );
              final int currentTwoHourReward =
                  (tierCalc['currentReward'] as num).toInt();
              final int nextTwoHourReward =
                  (tierCalc['nextReward'] as num).toInt();
              final int stillNeed = (tierCalc['stillNeed'] as num).toInt();
              final double tierProgress =
                  (tierCalc['progress'] as num).toDouble();
              final String currentLevel = tierCalc['level'].toString();

              final int baseSalaryPoints =
                  (hostData['baseSalaryPoints'] as num?)?.toInt() ?? 0;
              final int invitationPoints =
                  (hostData['invitationPoints'] as num?)?.toInt() ?? 0;

              final String lastTaskDate =
                  (userData['lastTaskDate'] ?? '').toString();
              int taskPoints = (hostData['taskPoints'] as num?)?.toInt() ?? 0;
              if (taskPoints == 0 && lastTaskDate == todayAppKey) {
                taskPoints =
                    (userData['todayTaskPoints'] as num?)?.toInt() ?? 0;
              }
              final int otherPoints =
                  (hostData['otherPoints'] as num?)?.toInt() ?? 0;

              final int rawVipLvl = (userData['vipLevel'] as num?)?.toInt() ?? 0;
              final int rawFrameLvl =
                  (userData['activeVipFrameLevel'] as num?)?.toInt() ??
                      rawVipLvl;
              final Timestamp? vipExpTs =
                  userData['vipExpiresAt'] as Timestamp?;
              bool vipIsActive = false;
              if (rawVipLvl > 0) {
                if (vipExpTs == null ||
                    vipExpTs.toDate().isAfter(DateTime.now())) {
                  vipIsActive = true;
                }
              }
              final int activeHostVipFrame = vipIsActive ? rawFrameLvl : 0;

              final ImageProvider? avatarProvider =
                  _resolveAvatarProvider(avatarUrl);

              VoidCallback? agencyTap = _showJoinAgencyDialog;
              String agencyLabel = "Agency: Tap to Join";
              Color agencyColor = const Color(0xFFD32F2F);
              if (isLinked) {
                agencyTap = null;
                agencyLabel = "Agency: $agencyName ✓";
                agencyColor = const Color(0xFF107C41);
              } else if (isPendingAgency) {
                agencyLabel = "Agency: Pending ($pendingAgencyName)";
                agencyColor = const Color(0xFFD97706);
              }

              final bool canClaimMic =
                  _gte(liveMinutesToday, requiredDailyMins) &&
                      !alreadyClaimedToday;

              String claimBtnText = "${requiredDailyMins}m Required";
              Color claimBtnBg = Colors.black12;
              Color claimBtnTextCol = Colors.black45;
              VoidCallback? claimBtnAction;

              if (!faceVerified) {
                claimBtnText = "Verify Face";
                claimBtnBg = const Color(0xFFFEF3C7);
                claimBtnTextCol = const Color(0xFFD97706);
                claimBtnAction = _openTaskCenterForBiometricOrSalary;
              } else if (alreadyClaimedToday) {
                claimBtnText = "Claimed Today";
                claimBtnBg = const Color(0xFFE8F5E9);
                claimBtnTextCol = const Color(0xFF107C41);
              } else if (canClaimMic) {
                claimBtnText = "Claim Reward";
                claimBtnBg = const Color(0xFF107C41);
                claimBtnTextCol = Colors.white;
                if (!_isClaimingReward) {
                  claimBtnAction = () {
                    _claimDailyMicReward(
                      liveMinutesToday: liveMinutesToday,
                      currentTwoHourReward: currentTwoHourReward,
                      currentLevel: currentLevel,
                      isStarterPeriod: isStarterPeriod,
                      alreadyClaimedToday: alreadyClaimedToday,
                      faceVerified: faceVerified,
                    );
                  };
                }
              }

              Color tab0Color = Colors.black38;
              Color tab1Color = Colors.black38;
              if (_selectedRecordTab == 0) {
                tab0Color = const Color(0xFF3E2723);
              } else {
                tab1Color = const Color(0xFF3E2723);
              }

              return ListView(
                physics: const BouncingScrollPhysics(),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                children: [
                  Row(
                    children: [
                      activeHostVipFrame > 0
                          ? VipAvatarFrame(
                              vipLevel: activeHostVipFrame,
                              size: 54,
                              showBadge: false,
                              child: CircleAvatar(
                                backgroundColor: const Color(0xFFE7DDD2),
                                backgroundImage: avatarProvider,
                                child: avatarProvider == null
                                    ? const Icon(Icons.person,
                                        color: Color(0xFF8D6E63), size: 28)
                                    : null,
                              ),
                            )
                          : CircleAvatar(
                              radius: 27,
                              backgroundColor: const Color(0xFFE7DDD2),
                              backgroundImage: avatarProvider,
                              child: avatarProvider == null
                                  ? const Icon(Icons.person,
                                      color: Color(0xFF8D6E63), size: 30)
                                  : null,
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
                                    userName,
                                    style: const TextStyle(
                                      color: Color(0xFF3E2723),
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFD49B42),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    "$currentLevel (Lv.$adminHostLevel)",
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              "ID: $userNumericId",
                              style: const TextStyle(
                                  color: Colors.black45, fontSize: 11),
                            ),
                            const SizedBox(height: 2),
                            GestureDetector(
                              onTap: agencyTap,
                              child: Text(
                                agencyLabel,
                                style: TextStyle(
                                  color: agencyColor,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            _getFormattedTime(),
                            style: const TextStyle(
                                color: Colors.black45, fontSize: 11),
                          ),
                          const SizedBox(height: 6),
                          GestureDetector(
                            onTap: () {
                              _showWithdrawDialog(
                                availablePoints: availableWalletPoints,
                                currentLevel: currentLevel,
                                isLinked: isLinked,
                                faceVerified: faceVerified,
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 5),
                              decoration: BoxDecoration(
                                color: const Color(0xFF4A3528),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Text(
                                "Withdraw",
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),

                  const SizedBox(height: 16),

                  // Gift Income & Admin-Synced 2-Hour Activity Rate Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFE2D6C5)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text("Gift income (Last 7 days)",
                                    style: TextStyle(
                                        color: Colors.black45, fontSize: 11)),
                                const SizedBox(height: 4),
                                Text(
                                  "$giftIncome7Days",
                                  style: const TextStyle(
                                    color: Color(0xFF3E2723),
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                const Text("2-Hour Activity Rate",
                                    style: TextStyle(
                                        color: Colors.black45, fontSize: 11)),
                                const SizedBox(height: 4),
                                Text(
                                  "$currentTwoHourReward /2h",
                                  style: const TextStyle(
                                    color: Color(0xFFD49B42),
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                "Still need $stillNeed points to reach $nextTwoHourReward /2h",
                                style: const TextStyle(
                                    color: Colors.black54, fontSize: 11.5),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            GestureDetector(
                              onTap: _showPolicyDialog,
                              child: const Text(
                                "Rules >",
                                style: TextStyle(
                                  color: Color(0xFF8D6E63),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          height: 7,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF5EFEB),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: tierProgress,
                            child: Container(
                              decoration: BoxDecoration(
                                color: const Color(0xFFD49B42),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text("$currentTwoHourReward /2h",
                                style: const TextStyle(
                                    color: Colors.black38, fontSize: 10)),
                            Text("$nextTwoHourReward /2h",
                                style: const TextStyle(
                                    color: Colors.black38, fontSize: 10)),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2D6C5)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.calendar_today,
                                size: 12, color: Color(0xFF8D6E63)),
                            const SizedBox(width: 6),
                            Text(
                              _getFormattedShortDate(),
                              style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF3E2723),
                                  fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 5),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFFE91E63), Color(0xFF9C27B0)],
                              ),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Text(
                              "Wallet & Income",
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold),
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const PointsWalletScreen(),
                                ),
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 5),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border:
                                    Border.all(color: const Color(0xFFE2D6C5)),
                              ),
                              child: const Text(
                                "Wallet >",
                                style: TextStyle(
                                    color: Color(0xFF3E2723),
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),

                  GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                    childAspectRatio: 1.25,
                    children: [
                      _buildSourceCard(
                          "Available Points", "$availableWalletPoints"),
                      _buildSourceCard("Gifts", "$giftPoints"),
                      _buildSourceCard("Base Salary", "$baseSalaryPoints"),
                      _buildSourceCard("Invitation", "$invitationPoints"),
                      _buildSourceCard("Today Tasks", "$taskPoints"),
                      _buildSourceCard("Other", "$otherPoints"),
                    ],
                  ),

                  const SizedBox(height: 18),

                  // Work Detail + 24-Hour Countdown (Resets at 21:00 EAT)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE2D6C5)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              "Work Detail",
                              style: TextStyle(
                                color: Color(0xFF3E2723),
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            GestureDetector(
                              onTap: claimBtnAction,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: claimBtnBg,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  claimBtnText,
                                  style: TextStyle(
                                    color: claimBtnTextCol,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            const Icon(Icons.access_time,
                                color: Color(0xFF8D6E63), size: 20),
                            const SizedBox(width: 8),
                            const Text("Live Duration",
                                style: TextStyle(
                                    color: Colors.black54, fontSize: 12)),
                            const Spacer(),
                            Text(
                              "$liveMinutesToday / $requiredDailyMins mins",
                              style: const TextStyle(
                                color: Color(0xFF3E2723),
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 16, color: Color(0xFFF5EFEB)),
                        Row(
                          children: [
                            const Icon(Icons.autorenew_rounded,
                                color: Color(0xFFD49B42), size: 16),
                            const SizedBox(width: 6),
                            const Text(
                              "24h Reset (21:00 EAT):",
                              style: TextStyle(
                                  color: Colors.black45, fontSize: 11),
                            ),
                            const Spacer(),
                            Text(
                              _getCountdownToReset(),
                              style: const TextStyle(
                                color: Color(0xFFD49B42),
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  Row(
                    children: [
                      GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedRecordTab = 0;
                          });
                        },
                        child: Text(
                          "Today's live record",
                          style: TextStyle(
                            color: tab0Color,
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedRecordTab = 1;
                          });
                        },
                        child: Text(
                          "Daily Statistics",
                          style: TextStyle(
                            color: tab1Color,
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 10),

                  if (_selectedRecordTab == 1)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE2D6C5)),
                      ),
                      child: Column(
                        children: [
                          _buildStatRow("Current Host Tier",
                              "Level $currentLevel (Admin Lv.$adminHostLevel)"),
                          const Divider(color: Color(0xFFEFE6DE)),
                          _buildStatRow("Activity Reward Rate",
                              "$currentTwoHourReward Points / 2h"),
                          const Divider(color: Color(0xFFEFE6DE)),
                          _buildStatRow("Today Qualified Minutes",
                              "$liveMinutesToday / $requiredDailyMins mins"),
                          const Divider(color: Color(0xFFEFE6DE)),
                          _buildStatRow("Available USD Value",
                              "\$${(availableWalletPoints / 10000.0).toStringAsFixed(2)} USD"),
                        ],
                      ),
                    )
                  else
                    StreamBuilder(
                      stream: FirebaseFirestore.instance
                          .collection('hosts')
                          .doc(currentUser!.uid)
                          .collection('live_records')
                          .where('startTime', isEqualTo: todayAppKey)
                          .limit(10)
                          .snapshots(),
                      builder: (context, recordSnapshot) {
                        List records = [];
                        if (recordSnapshot.hasData) {
                          records =
                              (recordSnapshot.data as QuerySnapshot).docs;
                        }

                        if (records.isEmpty) {
                          return Container(
                            padding: const EdgeInsets.symmetric(vertical: 28),
                            alignment: Alignment.center,
                            child: const Column(
                              children: [
                                Icon(Icons.receipt_long,
                                    color: Colors.black26, size: 36),
                                SizedBox(height: 6),
                                Text("No streaming records today",
                                    style: TextStyle(
                                        color: Colors.black38, fontSize: 11)),
                              ],
                            ),
                          );
                        }

                        return Column(
                          children: records.map((rawDoc) {
                            final doc = rawDoc as QueryDocumentSnapshot;
                            final raw = doc.data();
                            final Map data = raw is Map ? raw : {};
                            String start = "00:00";
                            if (data['startTime'] != null) {
                              start = data['startTime'].toString();
                            }
                            String end = "00:00";
                            if (data['endTime'] != null) {
                              end = data['endTime'].toString();
                            }
                            final duration =
                                (data['durationMinutes'] ?? 0).toString();
                            final earned =
                                (data['pointsEarned'] ?? 0).toString();

                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border:
                                    Border.all(color: const Color(0xFFE2D6C5)),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text("$start - $end",
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12,
                                              color: Color(0xFF3E2723))),
                                      const SizedBox(height: 2),
                                      Text("Duration: $duration mins",
                                          style: const TextStyle(
                                              color: Colors.black45,
                                              fontSize: 10.5)),
                                    ],
                                  ),
                                  Text(
                                    "+$earned Pts",
                                    style: const TextStyle(
                                      color: Color(0xFFD49B42),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                        );
                      },
                    ),

                  const SizedBox(height: 20),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildStatRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(color: Colors.black54, fontSize: 12)),
          Text(value,
              style: const TextStyle(
                  color: Color(0xFF3E2723),
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _buildSourceCard(String title, String value) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2D6C5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(title,
              style: const TextStyle(color: Colors.black54, fontSize: 10.5),
              maxLines: 1),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                color: Color(0xFF3E2723),
                fontWeight: FontWeight.bold,
                fontSize: 14.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

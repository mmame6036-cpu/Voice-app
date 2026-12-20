import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../screens/room_settings_screen.dart';

class RoomToolsSheet extends StatelessWidget {
  final BuildContext parentContext;
  final String roomId;
  final String roomTitle;
  final String userName;
  final String userUid;
  final int userNumericId;
  final int userCoins;
  final bool isHost;
  final bool isAdmin;
  final VoidCallback onToggleVoice;
  final bool isVoiceOn;
  final bool isAllMicClosed;
  final String? currentPassword;
  final List<String> admins;
  final List seatedUsers;
  final Map<String, dynamic>? pkData;
  final Map<String, dynamic>? musicData;
  final String equippedFrame;
  final Function(String frameId)? onFrameChanged;
  final Function(String localFilePath, String trackTitle)? onLocalMusicSelected;

  const RoomToolsSheet({
    super.key,
    required this.parentContext,
    required this.roomId,
    required this.roomTitle,
    required this.userName,
    this.userUid = '',
    this.userNumericId = 0,
    this.userCoins = 0,
    required this.isHost,
    this.isAdmin = false,
    required this.onToggleVoice,
    required this.isVoiceOn,
    this.isAllMicClosed = false,
    this.currentPassword,
    this.admins = const [],
    this.seatedUsers = const [],
    this.pkData,
    this.musicData,
    this.equippedFrame = 'default',
    this.onFrameChanged,
    this.onLocalMusicSelected,
  });

  static void show(
    BuildContext context, {
    required String roomId,
    required String roomTitle,
    required String userName,
    String userUid = '',
    int userNumericId = 0,
    int userCoins = 0,
    required bool isHost,
    bool isAdmin = false,
    required VoidCallback onToggleVoice,
    required bool isVoiceOn,
    bool isAllMicClosed = false,
    String? currentPassword,
    List<String> admins = const [],
    List seatedUsers = const [],
    Map<String, dynamic>? pkData,
    Map<String, dynamic>? musicData,
    String equippedFrame = 'default',
    Function(String frameId)? onFrameChanged,
    Function(String localFilePath, String trackTitle)? onLocalMusicSelected,
  }) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => RoomToolsSheet(
        parentContext: context,
        roomId: roomId,
        roomTitle: roomTitle,
        userName: userName,
        userUid: userUid,
        userNumericId: userNumericId,
        userCoins: userCoins,
        isHost: isHost,
        isAdmin: isAdmin,
        onToggleVoice: onToggleVoice,
        isVoiceOn: isVoiceOn,
        isAllMicClosed: isAllMicClosed,
        currentPassword: currentPassword,
        admins: admins,
        seatedUsers: seatedUsers,
        pkData: pkData,
        musicData: musicData,
        equippedFrame: equippedFrame,
        onFrameChanged: onFrameChanged,
        onLocalMusicSelected: onLocalMusicSelected,
      ),
    );
  }

  bool get _canManageRoom {
    if (isHost || isAdmin) return true;
    if (userUid.isNotEmpty && admins.contains(userUid)) return true;
    if (userNumericId > 0 && admins.contains('$userNumericId')) return true;
    if (userName.isNotEmpty && admins.contains(userName)) return true;
    return false;
  }

  void _showDenied(BuildContext ctx, String action) {
    ScaffoldMessenger.of(ctx).showSnackBar(
      SnackBar(
        backgroundColor: Colors.redAccent,
        content: Text("Only the Host or Room Admins can $action."),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showMicSeatsSheet(BuildContext context) {
    final options = [9, 16, 20, 24, 25, 30];
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(20),
        decoration: const BoxDecoration(
          color: Color(0xFF130F26),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              "Mic Seats Layout",
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              "Choose how many mic seats appear in your room:",
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: options.map((count) {
                return GestureDetector(
                  onTap: () async {
                    Navigator.pop(ctx);
                    await FirebaseFirestore.instance
                        .collection('rooms')
                        .doc(roomId)
                        .set({'totalSeats': count}, SetOptions(merge: true));
                    await _sendSystemChat(
                        "$userName changed room layout to $count Mic Seats.");
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text("Mic seats updated to $count.")),
                      );
                    }
                  },
                  child: Container(
                    width: 90,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFFFFD700).withOpacity(0.6),
                      ),
                    ),
                    child: Center(
                      child: Text(
                        "$count Seats",
                        style: const TextStyle(
                          color: Color(0xFFFFD700),
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  Future<void> _sendSystemChat(String text) async {
    await FirebaseFirestore.instance
        .collection('rooms')
        .doc(roomId)
        .collection('messages')
        .add({
      'sender': 'System',
      'senderUid': userUid,
      'message': text,
      'isSystem': true,
      'ts': DateTime.now().millisecondsSinceEpoch,
    }).catchError((_) {});
  }

  void _showShareSheet(BuildContext context) {
    final inviteText =
        "🎙️ Join my live voice room '$roomTitle' on NILE Live!\n🔑 Room ID: $roomId\n👑 Invited by: $userName";

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(20),
        decoration: const BoxDecoration(
          color: Color(0xFF130F26),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              "Share Room",
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.06),
                borderRadius: BorderRadius.circular(14),
                border:
                    Border.all(color: const Color(0xFFFFD700).withOpacity(0.4)),
              ),
              child: Text(
                inviteText,
                style: const TextStyle(
                    color: Colors.white70, fontSize: 12.5, height: 1.4),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFFFD700),
                      side: const BorderSide(color: Color(0xFFFFD700)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.tag, size: 18),
                    label: Text("Copy ID ($roomId)",
                        style: const TextStyle(fontSize: 12)),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: roomId));
                      Navigator.pop(ctx);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text("Room ID $roomId copied!")),
                        );
                      }
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFFD700),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.copy, size: 18),
                    label: const Text("Copy Invite",
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12)),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: inviteText));
                      Navigator.pop(ctx);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content:
                                  Text("Room invite copied to clipboard!")),
                        );
                      }
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showSetPasswordDialog(BuildContext context) {
    final controller = TextEditingController(text: currentPassword ?? '');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1638),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Icon(
              (currentPassword != null && currentPassword!.isNotEmpty)
                  ? Icons.lock
                  : Icons.lock_open,
              color: const Color(0xFFFFD700),
              size: 20,
            ),
            const SizedBox(width: 8),
            const Text("Room Lock & Password",
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              (currentPassword != null && currentPassword!.isNotEmpty)
                  ? "Status: Locked (PIN: $currentPassword)"
                  : "Status: Unlocked (Anyone can enter)",
              style: TextStyle(
                color: (currentPassword != null && currentPassword!.isNotEmpty)
                    ? const Color(0xFFFFD700)
                    : const Color(0xFF1ED7B5),
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              maxLength: 6,
              style: const TextStyle(
                  color: Colors.white,
                  letterSpacing: 3,
                  fontWeight: FontWeight.bold),
              decoration: const InputDecoration(
                hintText: "Enter 4-digit PIN to lock",
                hintStyle: TextStyle(color: Colors.white38, letterSpacing: 0),
                counterStyle: TextStyle(color: Colors.white38),
              ),
            ),
          ],
        ),
        actions: [
          if (currentPassword != null && currentPassword!.isNotEmpty)
            TextButton(
              onPressed: () async {
                final roomRef = FirebaseFirestore.instance
                    .collection('rooms')
                    .doc(roomId);
                await roomRef.set({
                  'password': '',
                  'isLocked': false,
                }, SetOptions(merge: true));
                await roomRef.update({
                  'password': FieldValue.delete(),
                }).catchError((_) {});
                await _sendSystemChat("$userName unlocked the room password 🔓");
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text("Room Unlocked! 🔓")),
                  );
                }
              },
              child: const Text("Unlock Room",
                  style: TextStyle(
                      color: Color(0xFF1ED7B5), fontWeight: FontWeight.bold)),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child:
                const Text("Cancel", style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFFD700)),
            onPressed: () async {
              final pin = controller.text.trim();
              final roomRef =
                  FirebaseFirestore.instance.collection('rooms').doc(roomId);
              if (pin.isEmpty) {
                await roomRef.set({
                  'password': '',
                  'isLocked': false,
                }, SetOptions(merge: true));
                await roomRef.update({
                  'password': FieldValue.delete(),
                }).catchError((_) {});
                await _sendSystemChat("$userName unlocked the room password 🔓");
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text("Room Unlocked! 🔓")),
                  );
                }
              } else {
                await roomRef.set({
                  'password': pin,
                  'isLocked': true,
                }, SetOptions(merge: true));
                await _sendSystemChat("$userName locked the room with PIN 🔒");
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text("Room Locked with PIN: $pin 🔒")),
                  );
                }
              }
            },
            child: const Text("Lock / Save",
                style: TextStyle(
                    color: Colors.black, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showAdminManagementSheet(BuildContext context) {
    final controller = TextEditingController();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Container(
          height: 440,
          padding: const EdgeInsets.all(18),
          decoration: const BoxDecoration(
            color: Color(0xFF130F26),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: StreamBuilder<DocumentSnapshot>(
            stream: FirebaseFirestore.instance
                .collection('rooms')
                .doc(roomId)
                .snapshots(),
            builder: (context, snap) {
              final data = (snap.data?.data() as Map<String, dynamic>?) ?? {};
              final List<String> liveAdmins =
                  (data['admins'] as List?)?.map((e) => e.toString()).toList() ??
                      [];

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    "Room Admin & Member Control",
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: controller,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 13),
                          decoration: InputDecoration(
                            hintText: "Enter ID, UID, or username",
                            hintStyle: const TextStyle(
                                color: Colors.white38, fontSize: 12),
                            filled: true,
                            fillColor: Colors.white.withOpacity(0.06),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFFD700),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () async {
                          final target = controller.text.trim();
                          if (target.isEmpty) return;
                          final List<String> keysToAdd = [target];
                          final int? numId = int.tryParse(target);
                          if (numId != null) {
                            final q = await FirebaseFirestore.instance
                                .collection('users')
                                .where('numericId', isEqualTo: numId)
                                .limit(1)
                                .get();
                            if (q.docs.isNotEmpty) {
                              keysToAdd.add(q.docs.first.id);
                            }
                          }
                          await FirebaseFirestore.instance
                              .collection('rooms')
                              .doc(roomId)
                              .set({
                            'admins': FieldValue.arrayUnion(keysToAdd),
                          }, SetOptions(merge: true));
                          await _sendSystemChat(
                              "🛡️ $target was appointed Room Admin!");
                          controller.clear();
                        },
                        child: const Text("Add",
                            style: TextStyle(
                                color: Colors.black,
                                fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text("Seated Users & Active Admins",
                      style: TextStyle(color: Colors.white54, fontSize: 12)),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView(
                      children: [
                        ...seatedUsers.map((u) {
                          final String name = (u['name'] ?? 'User').toString();
                          final String uid = (u['uid'] ?? '').toString();
                          final String numStr =
                              (u['numericId'] ?? '').toString();
                          final int seatNum =
                              ((u['seatIndex'] as num?)?.toInt() ?? 0) + 1;
                          final bool isUserAdmin = liveAdmins.contains(uid) ||
                              liveAdmins.contains(name) ||
                              (numStr.isNotEmpty &&
                                  liveAdmins.contains(numStr));

                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.06),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 16,
                                  backgroundColor:
                                      const Color(0xFFFFD700).withOpacity(0.2),
                                  child: Text("$seatNum",
                                      style: const TextStyle(
                                          color: Color(0xFFFFD700),
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold)),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    name,
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                TextButton(
                                  onPressed: () async {
                                    final List<String> keys = [
                                      if (uid.isNotEmpty) uid,
                                      if (name.isNotEmpty) name,
                                      if (numStr.isNotEmpty && numStr != '0')
                                        numStr,
                                    ];
                                    if (isUserAdmin) {
                                      await FirebaseFirestore.instance
                                          .collection('rooms')
                                          .doc(roomId)
                                          .set({
                                        'admins': FieldValue.arrayRemove(keys),
                                      }, SetOptions(merge: true));
                                    } else {
                                      await FirebaseFirestore.instance
                                          .collection('rooms')
                                          .doc(roomId)
                                          .set({
                                        'admins': FieldValue.arrayUnion(keys),
                                      }, SetOptions(merge: true));
                                      await _sendSystemChat(
                                          "🛡️ $name is now a Room Admin!");
                                    }
                                  },
                                  child: Text(
                                    isUserAdmin ? "Remove Admin" : "Make Admin",
                                    style: TextStyle(
                                      color: isUserAdmin
                                          ? Colors.orangeAccent
                                          : const Color(0xFF00E5FF),
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                if (uid != userUid)
                                  IconButton(
                                    icon: const Icon(Icons.block,
                                        color: Colors.redAccent, size: 18),
                                    tooltip: "Kick User",
                                    onPressed: () async {
                                      final int sIdx =
                                          (u['seatIndex'] as num?)?.toInt() ??
                                              -1;
                                      await FirebaseFirestore.instance
                                          .collection('rooms')
                                          .doc(roomId)
                                          .set({
                                        'kickedUsers':
                                            FieldValue.arrayUnion([uid]),
                                        if (sIdx >= 0)
                                          'activeSeats': {
                                            '$sIdx': FieldValue.delete()
                                          },
                                      }, SetOptions(merge: true));
                                      await _sendSystemChat(
                                          "$name was kicked from the room");
                                    },
                                  ),
                              ],
                            ),
                          );
                        }),
                        ...liveAdmins
                            .where((a) => !seatedUsers.any((u) =>
                                u['uid'] == a ||
                                u['name'] == a ||
                                '${u['numericId']}' == a))
                            .map((adminName) => Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.05),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.shield,
                                          color: Color(0xFF00E5FF), size: 18),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(adminName,
                                            style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 13)),
                                      ),
                                      TextButton(
                                        onPressed: () async {
                                          await FirebaseFirestore.instance
                                              .collection('rooms')
                                              .doc(roomId)
                                              .set({
                                            'admins': FieldValue.arrayRemove(
                                                [adminName]),
                                          }, SetOptions(merge: true));
                                        },
                                        child: const Text("Remove",
                                            style: TextStyle(
                                                color: Colors.redAccent,
                                                fontSize: 11)),
                                      ),
                                    ],
                                  ),
                                )),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _setAllMicsState(BuildContext context, bool closeAll) async {
    final roomRef = FirebaseFirestore.instance.collection('rooms').doc(roomId);
    final Map<String, dynamic> seatMuteUpdates = {};

    for (final u in seatedUsers) {
      if (u is Map) {
        final int idx = (u['seatIndex'] as num?)?.toInt() ?? -1;
        final String sUid = (u['uid'] ?? '').toString();
        if (idx >= 0 && idx != 0 && sUid != userUid) {
          seatMuteUpdates['activeSeats.$idx.isMuted'] = closeAll;
        }
      }
    }

    await roomRef.set({
      'allMicsClosed': closeAll,
    }, SetOptions(merge: true));

    if (seatMuteUpdates.isNotEmpty) {
      await roomRef.update(seatMuteUpdates).catchError((_) {});
    }

    await _sendSystemChat(
      closeAll
          ? "$userName closed all microphones 🔇"
          : "$userName opened all microphones 🎙️",
    );

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(closeAll
              ? "All seat microphones muted! 🔇"
              : "All seat microphones unlocked! 🎙️"),
        ),
      );
    }
  }

  void _showRedPacketSheet(BuildContext context) {
    int selectedCoins = 100;
    int selectedQty = 5;
    int selectedDurationMin = 3;
    bool isSending = false;
    final noteCtrl = TextEditingController(text: "Good luck everyone! 🧧");

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF4A0E0E), Color(0xFF1A0812)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      "🧧 Send Room Red Packet",
                      style: TextStyle(
                          color: Color(0xFFFFD700),
                          fontSize: 17,
                          fontWeight: FontWeight.bold),
                    ),
                    Text(
                      "Balance: $userCoins",
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Text("Total Coins",
                    style: TextStyle(color: Colors.white70, fontSize: 12)),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [100, 500, 1000, 2000].map((amt) {
                    final sel = selectedCoins == amt;
                    return Expanded(
                      child: GestureDetector(
                        onTap: () => setSheetState(() => selectedCoins = amt),
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            color: sel
                                ? const Color(0xFFFFD700)
                                : Colors.white.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Center(
                            child: Text(
                              "$amt",
                              style: TextStyle(
                                color: sel ? Colors.black : Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                const Text("Number of Packets & Timer",
                    style: TextStyle(color: Colors.white70, fontSize: 12)),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [3, 5, 10, 20].map((qty) {
                    final sel = selectedQty == qty;
                    return Expanded(
                      child: GestureDetector(
                        onTap: () => setSheetState(() => selectedQty = qty),
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: BoxDecoration(
                            color: sel
                                ? const Color(0xFFFFD700)
                                : Colors.white.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Center(
                            child: Text(
                              "$qty pcs",
                              style: TextStyle(
                                color: sel ? Colors.black : Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [1, 3, 5].map((mins) {
                    final sel = selectedDurationMin == mins;
                    return Expanded(
                      child: GestureDetector(
                        onTap: () =>
                            setSheetState(() => selectedDurationMin = mins),
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          decoration: BoxDecoration(
                            color: sel
                                ? const Color(0xFFEF4444)
                                : Colors.white.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Center(
                            child: Text(
                              "⏱ $mins Min",
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: Colors.white.withOpacity(0.08),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFFD700),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: isSending
                        ? null
                        : () async {
                            if (userCoins < selectedCoins) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content:
                                          Text("Insufficient coins balance!")),
                                );
                              }
                              return;
                            }
                            setSheetState(() => isSending = true);
                            final int nowMs =
                                DateTime.now().millisecondsSinceEpoch;
                            final int expiresAtMs = nowMs +
                                (selectedDurationMin * 60 * 1000);

                            if (userUid.isNotEmpty) {
                              await FirebaseFirestore.instance
                                  .collection('users')
                                  .doc(userUid)
                                  .set({
                                'coins': FieldValue.increment(-selectedCoins),
                              }, SetOptions(merge: true));
                            }

                            await FirebaseFirestore.instance
                                .collection('rooms')
                                .doc(roomId)
                                .collection('red_packets')
                                .add({
                              'senderUid': userUid,
                              'senderName': userName,
                              'totalCoins': selectedCoins,
                              'remainingCoins': selectedCoins,
                              'totalCount': selectedQty,
                              'remainingCount': selectedQty,
                              'note': noteCtrl.text.trim().isEmpty
                                  ? "Good luck!"
                                  : noteCtrl.text.trim(),
                              'claimedBy': [],
                              'claims': [],
                              'createdAtMs': nowMs,
                              'expiresAtMs': expiresAtMs,
                              'createdAt': FieldValue.serverTimestamp(),
                            });

                            await _sendSystemChat(
                              "🧧 $userName dropped a $selectedCoins-coin Red Packet ($selectedQty packets)!",
                            );

                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                    child: Text(
                      "Send Red Packet ($selectedCoins Coins)",
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 14),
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

  Future<List<File>> _scanDeviceAudioFiles() async {
    final List<File> found = [];
    final List<String> candidateDirs = [
      '/storage/emulated/0/Music',
      '/storage/emulated/0/Download',
      '/storage/emulated/0/Downloads',
      '/storage/emulated/0/Audio',
      '/storage/emulated/0/Recordings',
      '/storage/emulated/0/Sounds',
      '/sdcard/Music',
      '/sdcard/Download',
    ];
    const exts = ['.mp3', '.m4a', '.wav', '.aac', '.ogg'];

    for (final dirPath in candidateDirs) {
      try {
        final dir = Directory(dirPath);
        if (!await dir.exists()) continue;
        await for (final entity
            in dir.list(recursive: true, followLinks: false)) {
          if (entity is File) {
            final lower = entity.path.toLowerCase();
            if (exts.any((e) => lower.endsWith(e))) {
              found.add(entity);
              if (found.length >= 60) return found;
            }
          }
        }
      } catch (_) {}
    }
    return found;
  }

  void _showMusicSheet(BuildContext context) {
    final urlController = TextEditingController(
      text: (musicData?['trackUrl'] ?? '').toString(),
    );

    final List<Map<String, String>> builtInTracks = [
      {
        'title': '🎉 VIP Party Celebration Beat',
        'asset': 'sounds/Five_win.mp3',
        'url': '',
      },
      {
        'title': '🌙 Chill Lounge Ambient',
        'asset': '',
        'url': 'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3',
      },
      {
        'title': '🔥 Habesha Night Vibe',
        'asset': '',
        'url': 'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-2.mp3',
      },
    ];

    double currentVol =
        ((musicData?['volume'] as num?)?.toDouble() ?? 0.6).clamp(0.1, 1.0);
    bool isPlaying = musicData?['isPlaying'] == true;
    String activeTitle =
        (musicData?['trackTitle'] ?? builtInTracks[0]['title']!).toString();
    List<File> deviceAudioFiles = [];
    bool isScanningFiles = false;
    bool showedDeviceFiles = false;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.78,
            ),
            padding: const EdgeInsets.all(20),
            decoration: const BoxDecoration(
              color: Color(0xFF130F26),
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        "🎵 Room Music Player",
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold),
                      ),
                      if (isPlaying)
                        TextButton.icon(
                          onPressed: () async {
                            await FirebaseFirestore.instance
                                .collection('rooms')
                                .doc(roomId)
                                .set({
                              'musicState': {
                                'isPlaying': false,
                                'trackTitle': activeTitle,
                                'volume': currentVol,
                              }
                            }, SetOptions(merge: true));
                            setSheetState(() => isPlaying = false);
                          },
                          icon: const Icon(Icons.stop_circle,
                              color: Colors.redAccent, size: 18),
                          label: const Text("Stop",
                              style: TextStyle(color: Colors.redAccent)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFFD700),
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.folder_open_rounded, size: 20),
                      label: Text(
                        isScanningFiles
                            ? "Scanning Phone Audio Files..."
                            : "Select Music from Phone Files 📂",
                        style: const TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 13),
                      ),
                      onPressed: isScanningFiles
                          ? null
                          : () async {
                              setSheetState(() => isScanningFiles = true);
                              final files = await _scanDeviceAudioFiles();
                              setSheetState(() {
                                deviceAudioFiles = files;
                                isScanningFiles = false;
                                showedDeviceFiles = true;
                              });
                            },
                    ),
                  ),
                  if (showedDeviceFiles) ...[
                    const SizedBox(height: 10),
                    if (deviceAudioFiles.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.06),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          "No MP3/M4A files found in Music/Download folders. Make sure storage permission is allowed or paste an audio URL/path below.",
                          style: TextStyle(color: Colors.white70, fontSize: 11.5),
                        ),
                      )
                    else ...[
                      Text(
                        "Phone Audio Files (${deviceAudioFiles.length})",
                        style: const TextStyle(
                            color: Color(0xFFFFD700),
                            fontSize: 12,
                            fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        constraints: const BoxConstraints(maxHeight: 170),
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: deviceAudioFiles.length,
                          itemBuilder: (_, idx) {
                            final file = deviceAudioFiles[idx];
                            final fileName =
                                file.path.split(Platform.pathSeparator).last;
                            final selected =
                                activeTitle == fileName && isPlaying;
                            return Container(
                              margin: const EdgeInsets.only(bottom: 6),
                              decoration: BoxDecoration(
                                color: selected
                                    ? const Color(0xFF1ED7B5).withOpacity(0.2)
                                    : Colors.white.withOpacity(0.06),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: ListTile(
                                dense: true,
                                leading: const Icon(Icons.audio_file_rounded,
                                    color: Color(0xFF1ED7B5)),
                                title: Text(
                                  fileName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600),
                                ),
                                trailing: Icon(
                                  selected
                                      ? Icons.pause_circle_filled
                                      : Icons.play_circle_fill,
                                  color: const Color(0xFFFFD700),
                                  size: 26,
                                ),
                                onTap: () async {
                                  setSheetState(() {
                                    activeTitle = fileName;
                                    isPlaying = true;
                                  });
                                  if (onLocalMusicSelected != null) {
                                    onLocalMusicSelected!(file.path, fileName);
                                  }
                                  await FirebaseFirestore.instance
                                      .collection('rooms')
                                      .doc(roomId)
                                      .set({
                                    'musicState': {
                                      'isPlaying': true,
                                      'trackTitle': fileName,
                                      'trackAsset': '',
                                      'trackUrl': '',
                                      'localFilePath': file.path,
                                      'volume': currentVol,
                                      'updatedBy': userName,
                                    }
                                  }, SetOptions(merge: true));
                                },
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 12),
                  const Text("Built-in Room Tracks",
                      style: TextStyle(color: Colors.white54, fontSize: 12)),
                  const SizedBox(height: 6),
                  ...builtInTracks.map((t) {
                    final selected = activeTitle == t['title'] && isPlaying;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: selected
                            ? const Color(0xFFFF4081).withOpacity(0.18)
                            : Colors.white.withOpacity(0.06),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: selected
                              ? const Color(0xFFFF4081)
                              : Colors.transparent,
                        ),
                      ),
                      child: ListTile(
                        dense: true,
                        leading: Icon(
                          selected ? Icons.equalizer : Icons.music_note,
                          color: const Color(0xFFFF4081),
                        ),
                        title: Text(
                          t['title']!,
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 13),
                        ),
                        trailing: IconButton(
                          icon: Icon(
                            selected
                                ? Icons.pause_circle_filled
                                : Icons.play_circle_fill,
                            color: const Color(0xFFFFD700),
                            size: 28,
                          ),
                          onPressed: () async {
                            final nextPlay = !selected;
                            setSheetState(() {
                              activeTitle = t['title']!;
                              isPlaying = nextPlay;
                            });
                            await FirebaseFirestore.instance
                                .collection('rooms')
                                .doc(roomId)
                                .set({
                              'musicState': {
                                'isPlaying': nextPlay,
                                'trackTitle': t['title'],
                                'trackAsset': t['asset'],
                                'trackUrl': t['url'],
                                'localFilePath': '',
                                'volume': currentVol,
                                'updatedBy': userName,
                              }
                            }, SetOptions(merge: true));
                          },
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: urlController,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12),
                          decoration: InputDecoration(
                            hintText: "Or paste MP3 link / local file path...",
                            hintStyle: const TextStyle(
                                color: Colors.white38, fontSize: 12),
                            filled: true,
                            fillColor: Colors.white.withOpacity(0.06),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFF4081),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () async {
                          final customInput = urlController.text.trim();
                          if (customInput.isEmpty) return;
                          final bool isLocalPath =
                              customInput.startsWith('/');
                          final String label = isLocalPath
                              ? customInput.split('/').last
                              : "Custom Stream";
                          setSheetState(() {
                            activeTitle = label;
                            isPlaying = true;
                          });
                          if (isLocalPath && onLocalMusicSelected != null) {
                            onLocalMusicSelected!(customInput, label);
                          }
                          await FirebaseFirestore.instance
                              .collection('rooms')
                              .doc(roomId)
                              .set({
                            'musicState': {
                              'isPlaying': true,
                              'trackTitle': label,
                              'trackAsset': '',
                              'trackUrl': isLocalPath ? '' : customInput,
                              'localFilePath': isLocalPath ? customInput : '',
                              'volume': currentVol,
                              'updatedBy': userName,
                            }
                          }, SetOptions(merge: true));
                        },
                        child: const Text("Play",
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(Icons.volume_down,
                          color: Colors.white54, size: 20),
                      Expanded(
                        child: Slider(
                          value: currentVol,
                          min: 0.1,
                          max: 1.0,
                          activeColor: const Color(0xFFFFD700),
                          onChanged: (val) {
                            setSheetState(() => currentVol = val);
                          },
                          onChangeEnd: (val) async {
                            await FirebaseFirestore.instance
                                .collection('rooms')
                                .doc(roomId)
                                .set({
                              'musicState': {
                                'volume': val,
                              }
                            }, SetOptions(merge: true));
                          },
                        ),
                      ),
                      const Icon(Icons.volume_up,
                          color: Colors.white54, size: 20),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showBackpackSheet(BuildContext context) {
    String selectedFrame = equippedFrame;
    final List frames = [
      {
        'id': 'default',
        'name': 'Classic Gold Ring',
        'desc': 'Standard VIP seat frame',
        'color': const Color(0xFFD49B42),
      },
      {
        'id': 'royal_fire',
        'name': 'Royal Dragon Gold',
        'desc': 'Glowing golden aura around your seat',
        'color': const Color(0xFFFFD700),
      },
      {
        'id': 'cyber_neon',
        'name': 'Cyber Cyan Neon',
        'desc': 'Electric cyan pulse ring',
        'color': const Color(0xFF00E5FF),
      },
      {
        'id': 'emerald_vip',
        'name': 'Emerald Sultan',
        'desc': 'Imperial green & gold seat border',
        'color': const Color(0xFF00E676),
      },
    ];

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Container(
          height: 420,
          padding: const EdgeInsets.all(20),
          decoration: const BoxDecoration(
            color: Color(0xFF130F26),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                "🎒 My Backpack & Seat Frames",
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              const Text(
                "Equip a frame to highlight your seat in the room",
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: GridView.builder(
                  itemCount: frames.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.25,
                  ),
                  itemBuilder: (context, idx) {
                    final item = frames[idx];
                    final bool isEquipped = selectedFrame == item['id'];
                    final Color ringColor = item['color'] as Color;

                    return Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.06),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isEquipped
                              ? const Color(0xFFFFD700)
                              : Colors.white12,
                          width: isEquipped ? 1.8 : 1.0,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.black,
                              border: Border.all(color: ringColor, width: 2.5),
                            ),
                            child: Icon(Icons.person, color: ringColor, size: 20),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            item['name'] as String,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 11.5),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 6),
                          SizedBox(
                            height: 26,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: isEquipped
                                    ? Colors.white24
                                    : const Color(0xFFFFD700),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 14),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8)),
                              ),
                              onPressed: () async {
                                final newId = item['id'] as String;
                                setSheetState(() => selectedFrame = newId);
                                if (onFrameChanged != null) {
                                  onFrameChanged!(newId);
                                }
                                if (userUid.isNotEmpty) {
                                  await FirebaseFirestore.instance
                                      .collection('users')
                                      .doc(userUid)
                                      .set({'equippedFrame': newId},
                                          SetOptions(merge: true));
                                }
                              },
                              child: Text(
                                isEquipped ? "Equipped" : "Equip",
                                style: TextStyle(
                                  color:
                                      isEquipped ? Colors.white : Colors.black,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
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
        ),
      ),
    );
  }

  void _showPkSheet(BuildContext context) {
    int selectedMinutes = 3;
    final redCtrl = TextEditingController(text: "Red Team 🔥");
    final blueCtrl = TextEditingController(text: "Blue Team ⚡");
    final bool isPkActive = pkData?['active'] == true;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: const BoxDecoration(
              color: Color(0xFF130F26),
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  "🥊 Room PK Battle",
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  "Gifts to odd seats score for Red Team; even seats score for Blue Team!",
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white54, fontSize: 11.5),
                ),
                const SizedBox(height: 16),
                if (isPkActive) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.06),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        Column(
                          children: [
                            Text(
                              (pkData?['redName'] ?? 'Red Team').toString(),
                              style: const TextStyle(
                                  color: Colors.redAccent,
                                  fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              "${(pkData?['redScore'] as num?)?.toInt() ?? 0}",
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        const Text("VS",
                            style: TextStyle(
                                color: Color(0xFFFFD700),
                                fontSize: 18,
                                fontWeight: FontWeight.w900)),
                        Column(
                          children: [
                            Text(
                              (pkData?['blueName'] ?? 'Blue Team').toString(),
                              style: const TextStyle(
                                  color: Color(0xFF2979FF),
                                  fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              "${(pkData?['blueScore'] as num?)?.toInt() ?? 0}",
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.redAccent,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () async {
                        final int rScore =
                            (pkData?['redScore'] as num?)?.toInt() ?? 0;
                        final int bScore =
                            (pkData?['blueScore'] as num?)?.toInt() ?? 0;
                        String resultMsg = "PK Ended in a Draw! 🤝";
                        if (rScore > bScore) {
                          resultMsg =
                              "🏆 ${pkData?['redName'] ?? 'Red Team'} won the PK Battle!";
                        } else if (bScore > rScore) {
                          resultMsg =
                              "🏆 ${pkData?['blueName'] ?? 'Blue Team'} won the PK Battle!";
                        }
                        await FirebaseFirestore.instance
                            .collection('rooms')
                            .doc(roomId)
                            .set({
                          'pkBattle': {'active': false},
                        }, SetOptions(merge: true));
                        await _sendSystemChat(resultMsg);
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      child: const Text("End PK Battle Now",
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold)),
                    ),
                  ),
                ] else ...[
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: redCtrl,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 13),
                          decoration: InputDecoration(
                            labelText: "Left Side (Red)",
                            labelStyle: const TextStyle(
                                color: Colors.redAccent, fontSize: 12),
                            filled: true,
                            fillColor: Colors.white.withOpacity(0.06),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: blueCtrl,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 13),
                          decoration: InputDecoration(
                            labelText: "Right Side (Blue)",
                            labelStyle: const TextStyle(
                                color: Color(0xFF2979FF), fontSize: 12),
                            filled: true,
                            fillColor: Colors.white.withOpacity(0.06),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [3, 5, 10].map((mins) {
                      final sel = selectedMinutes == mins;
                      return Expanded(
                        child: GestureDetector(
                          onTap: () =>
                              setSheetState(() => selectedMinutes = mins),
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              color: sel
                                  ? const Color(0xFF2979FF)
                                  : Colors.white.withOpacity(0.08),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Center(
                              child: Text(
                                "$mins Min",
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12.5),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFFD700),
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () async {
                        final endMs = DateTime.now()
                            .add(Duration(minutes: selectedMinutes))
                            .millisecondsSinceEpoch;
                        await FirebaseFirestore.instance
                            .collection('rooms')
                            .doc(roomId)
                            .set({
                          'pkBattle': {
                            'active': true,
                            'redName': redCtrl.text.trim().isEmpty
                                ? 'Red Team 🔥'
                                : redCtrl.text.trim(),
                            'blueName': blueCtrl.text.trim().isEmpty
                                ? 'Blue Team ⚡'
                                : blueCtrl.text.trim(),
                            'redScore': 0,
                            'blueScore': 0,
                            'endTimeMs': endMs,
                            'startedBy': userName,
                          },
                        }, SetOptions(merge: true));
                        await _sendSystemChat(
                            "🥊 $userName started a $selectedMinutes-minute PK Battle!");
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      child: const Text("Start PK Battle",
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 14)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF141414),
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        border: Border(
          top: BorderSide(color: Colors.white12, width: 1.0),
        ),
      ),
      padding: const EdgeInsets.only(top: 12, bottom: 24, left: 16, right: 16),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              "Basic Tools",
              style: TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 18),
            GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 16,
              crossAxisSpacing: 8,
              childAspectRatio: 0.92,
              children: [
                _buildToolItem(
                  icon: isVoiceOn
                      ? Icons.volume_up_outlined
                      : Icons.volume_off_outlined,
                  label: isVoiceOn ? "Voice On" : "Voice Off",
                  iconColor: Colors.white,
                  onTap: () {
                    onToggleVoice();
                    Navigator.pop(context);
                  },
                ),
                _buildToolItem(
                  icon: Icons.share_outlined,
                  label: "Share",
                  iconColor: Colors.white,
                  onTap: () {
                    Navigator.pop(context);
                    if (parentContext.mounted) {
                      _showShareSheet(parentContext);
                    }
                  },
                ),
                _buildToolItem(
                  icon: Icons.music_note_outlined,
                  label: "Music",
                  iconColor: musicData?['isPlaying'] == true
                      ? const Color(0xFF1ED7B5)
                      : Colors.white,
                  onTap: () {
                    Navigator.pop(context);
                    if (!parentContext.mounted) return;
                    if (!_canManageRoom) {
                      _showDenied(parentContext, "control room music");
                      return;
                    }
                    _showMusicSheet(parentContext);
                  },
                ),
                _buildToolItem(
                  icon: Icons.settings_outlined,
                  label: "Room Settings",
                  iconColor: Colors.white,
                  onTap: () {
                    Navigator.pop(context);
                    if (!parentContext.mounted) return;
                    if (!_canManageRoom) {
                      _showDenied(parentContext, "change room settings");
                      return;
                    }
                    Navigator.push(
                      parentContext,
                      MaterialPageRoute(
                        builder: (ctx) => RoomSettingsScreen(
                          roomId: roomId,
                          currentRoomTitle: roomTitle,
                        ),
                      ),
                    );
                  },
                ),
                _buildToolItem(
                  icon: Icons.person_outline_rounded,
                  label: "Room Admin",
                  iconColor: Colors.white,
                  onTap: () {
                    Navigator.pop(context);
                    if (!parentContext.mounted) return;
                    if (!_canManageRoom) {
                      ScaffoldMessenger.of(parentContext).showSnackBar(
                        const SnackBar(
                            content:
                                Text("Only Host or Admins can manage admins")),
                      );
                      return;
                    }
                    _showAdminManagementSheet(parentContext);
                  },
                ),
                _buildToolItem(
                  icon: Icons.lock_outline_rounded,
                  label: "Set Password",
                  iconColor: (currentPassword != null &&
                          currentPassword!.isNotEmpty)
                      ? const Color(0xFFFFD700)
                      : Colors.white,
                  onTap: () {
                    Navigator.pop(context);
                    if (!parentContext.mounted) return;
                    if (!_canManageRoom) {
                      ScaffoldMessenger.of(parentContext).showSnackBar(
                        const SnackBar(
                            content:
                                Text("Only Host or Admins can set password")),
                      );
                      return;
                    }
                    _showSetPasswordDialog(parentContext);
                  },
                ),
                _buildToolItem(
                  icon: Icons.mic_none_rounded,
                  label: "Open all mic",
                  iconColor:
                      !isAllMicClosed ? const Color(0xFF1ED7B5) : Colors.white,
                  onTap: () {
                    Navigator.pop(context);
                    if (!parentContext.mounted) return;
                    if (!_canManageRoom) {
                      ScaffoldMessenger.of(parentContext).showSnackBar(
                        const SnackBar(
                            content:
                                Text("Only Host or Admins can open all mics")),
                      );
                      return;
                    }
                    _setAllMicsState(parentContext, false);
                  },
                ),
                _buildToolItem(
                  icon: Icons.mic_off_outlined,
                  label: "Close all mic",
                  iconColor:
                      isAllMicClosed ? Colors.redAccent : Colors.white,
                  onTap: () {
                    Navigator.pop(context);
                    if (!parentContext.mounted) return;
                    if (!_canManageRoom) {
                      ScaffoldMessenger.of(parentContext).showSnackBar(
                        const SnackBar(
                            content: Text(
                                "Only Host or Admins can close all mics")),
                      );
                      return;
                    }
                    _setAllMicsState(parentContext, true);
                  },
                ),
                _buildToolItem(
                  icon: Icons.redeem_rounded,
                  label: "Red Packet",
                  iconColor: const Color(0xFFEF4444),
                  onTap: () {
                    Navigator.pop(context);
                    if (parentContext.mounted) {
                      _showRedPacketSheet(parentContext);
                    }
                  },
                ),
                _buildToolItem(
                  icon: Icons.backpack_rounded,
                  label: "Backpack",
                  iconColor: const Color(0xFFF59E0B),
                  onTap: () {
                    Navigator.pop(context);
                    if (parentContext.mounted) {
                      _showBackpackSheet(parentContext);
                    }
                  },
                ),
                _buildToolItem(
                  icon: Icons.auto_awesome_rounded,
                  label: "Effect Setting",
                  iconColor: const Color(0xFFA855F7),
                  onTap: () async {
                    Navigator.pop(context);
                    if (!parentContext.mounted) return;
                    if (!_canManageRoom) {
                      _showDenied(parentContext, "change effect settings");
                      return;
                    }
                    final roomRef = FirebaseFirestore.instance
                        .collection('rooms')
                        .doc(roomId);
                    final snap = await roomRef.get();
                    final cur =
                        (snap.data()?['giftEffectsEnabled'] as bool?) ?? true;
                    final next = !cur;
                    await roomRef.set(
                        {'giftEffectsEnabled': next}, SetOptions(merge: true));
                    if (parentContext.mounted) {
                      ScaffoldMessenger.of(parentContext).showSnackBar(
                        SnackBar(
                          content: Text(next
                              ? "Gift Effects: ON ✨"
                              : "Gift Effects: OFF"),
                        ),
                      );
                    }
                  },
                ),
                _buildToolItem(
                  icon: Icons.grid_view_rounded,
                  label: "Mic Seats",
                  iconColor: const Color(0xFFFFD700),
                  onTap: () {
                    Navigator.pop(context);
                    if (!parentContext.mounted) return;
                    if (!_canManageRoom) {
                      _showDenied(parentContext, "change mic seats");
                      return;
                    }
                    _showMicSeatsSheet(parentContext);
                  },
                ),
                _buildToolItem(
                  icon: Icons.bolt_rounded,
                  label: "PK",
                  iconColor: pkData?['active'] == true
                      ? Colors.redAccent
                      : const Color(0xFF38BDF8),
                  onTap: () {
                    Navigator.pop(context);
                    if (!parentContext.mounted) return;
                    if (!_canManageRoom) {
                      ScaffoldMessenger.of(parentContext).showSnackBar(
                        const SnackBar(
                            content: Text("Only Host or Admins can manage PK")),
                      );
                      return;
                    }
                    _showPkSheet(parentContext);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToolItem({
    required IconData icon,
    required String label,
    required Color iconColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: Colors.white.withOpacity(0.08),
            ),
            child: Icon(icon, color: iconColor, size: 23),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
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

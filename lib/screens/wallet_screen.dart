import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

class WalletScreen extends StatefulWidget {
  final int currentCoins;
  final Function(int) onCoinsRecharged;
  final String userUid;
  final int userNumericId;
  final int initialTab; // 0 = Recharge (Coins), 1 = Points

  const WalletScreen({
    super.key,
    required this.currentCoins,
    required this.onCoinsRecharged,
    required this.userUid,
    required this.userNumericId,
    this.initialTab = 0,
  });

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  late int _activeTab; // 0 = Recharge, 1 = Points
  int _pointsSubTab = 0; // 0 = Cash out, 1 = Exchange, 2 = Transfer

  late int _coins;
  double _points = 0.0;
  double _frozenPoints = 0.0;
  int _todayPoints = 0;
  bool _hideFrozenPoints = true;
  bool _isAgentOrSeller = false;

  int _selectedPackageIdx = 0;
  int _selectedPayMethod = 0; // 0 = Binance Pay, 1 = USDT
  String _selectedCountry = "All country";
  late TextEditingController _userIdController;
  bool _isProcessingPayment = false;
  StreamSubscription? _walletSub;

  // Cash out state (Hala / AXRecorder_20261201_01.mp4 style)
  String _selectedCurrencyCode = "ETB";
  String _selectedCurrencyName = "Ethiopia";
  String _selectedCurrencyFlag = "🇪🇹";
  double _currencyPerUsd = 180.0; // 180ETB = 1$ = 10000Points
  String _selectedCashoutMethod = "Telebirr";
  String _selectedCashoutFee = "Fee:3% + 0";
  String _selectedCashoutSpeed = "Normal";
  final TextEditingController _cashoutPointsCtrl = TextEditingController();
  final TextEditingController _cashoutAccountCtrl = TextEditingController();
  final TextEditingController _cashoutHolderNameCtrl = TextEditingController();

  // Exchange & Transfer state
  final TextEditingController _exchangePointsCtrl = TextEditingController();
  final TextEditingController _transferTargetIdCtrl = TextEditingController();
  final TextEditingController _transferPointsCtrl = TextEditingController();
  String _transferReceiverName = "";

  final String _serverUrl = "https://nile-token-server.onrender.com";

  static const Color kPageBg = Color(0xFFF5F7F9);
  static const Color kCardWhite = Color(0xFFFFFFFF);
  static const Color kInputFill = Color(0xFFEDEEF2);
  static const Color kTextDark = Color(0xFF1F2329);
  static const Color kTextMuted = Color(0xFF7A818E);
  static const Color kHalaMintStart = Color(0xFF28C3B9);
  static const Color kHalaMintEnd = Color(0xFF53D6CC);
  static const Color kPriceCoral = Color(0xFFE85A3C);
  static const Color kGoldCoin = Color(0xFFF3BA2F);

  static const List<Map<String, dynamic>> _binancePackages = [
    {"coins": 35000, "label": "35,000", "price": "\$5", "usd": 5, "bonus": "+0%"},
    {"coins": 70000, "label": "70,000", "price": "\$10", "usd": 10, "bonus": "+5%"},
    {"coins": 210000, "label": "210,000", "price": "\$30", "usd": 30, "bonus": "+8%"},
    {"coins": 350000, "label": "350,000", "price": "\$50", "usd": 50, "bonus": "+10%"},
    {"coins": 700000, "label": "700,000", "price": "\$100", "usd": 100, "bonus": "+15%"},
    {"coins": 3500000, "label": "3,500,000", "price": "\$500", "usd": 500, "bonus": "+25%"},
  ];

  static const List<Map<String, dynamic>> _currencyList = [
    {"code": "USDT", "name": "USDT", "flag": "₮", "ratePerUsd": 1.0},
    {"code": "Epay-USD", "name": "Epay-USD", "flag": "💵", "ratePerUsd": 1.0},
    {"code": "BINANCE-USDT", "name": "BINANCE-USDT", "flag": "🟡", "ratePerUsd": 1.0},
    {"code": "PHP", "name": "Philippines", "flag": "🇵🇭", "ratePerUsd": 56.0},
    {"code": "MMK", "name": "Burma", "flag": "🇲🇲", "ratePerUsd": 2100.0},
    {"code": "NGN", "name": "Nigeria", "flag": "🇳🇬", "ratePerUsd": 1550.0},
    {"code": "ETB", "name": "Ethiopia", "flag": "🇪🇹", "ratePerUsd": 180.0},
    {"code": "NPR", "name": "Nepal", "flag": "🇳🇵", "ratePerUsd": 134.0},
    {"code": "INR", "name": "India", "flag": "🇮🇳", "ratePerUsd": 84.0},
    {"code": "DZD", "name": "Algeria", "flag": "🇩🇿", "ratePerUsd": 135.0},
    {"code": "XOF", "name": "Togo", "flag": "🇹🇬", "ratePerUsd": 610.0},
    {"code": "BDT", "name": "Bangladesh", "flag": "🇧🇩", "ratePerUsd": 119.0},
    {"code": "BRL", "name": "Brazil", "flag": "🇧🇷", "ratePerUsd": 5.7},
    {"code": "GHS", "name": "Ghana", "flag": "🇬🇭", "ratePerUsd": 15.5},
    {"code": "IDR", "name": "Indonesia", "flag": "🇮🇩", "ratePerUsd": 15800.0},
    {"code": "QR", "name": "Qatar", "flag": "🇶🇦", "ratePerUsd": 3.64},
    {"code": "SAR", "name": "Saudi Arabia", "flag": "🇸🇦", "ratePerUsd": 3.75},
    {"code": "USD", "name": "USA", "flag": "🇺🇸", "ratePerUsd": 1.0},
    {"code": "UGX", "name": "Uganda", "flag": "🇺🇬", "ratePerUsd": 3700.0},
    {"code": "AED", "name": "United Arab Emirates", "flag": "🇦🇪", "ratePerUsd": 3.67},
  ];

  static const List<Map<String, dynamic>> _ethiopiaPaymentMethods = [
    {"name": "CBE", "tag": "ETB Br", "fee": "Fee:3% + 0", "speed": "Normal", "icon": Icons.account_balance, "color": Color(0xFF6D28D9)},
    {"name": "Telebirr", "tag": "ETB Br", "fee": "Fee:3% + 0", "speed": "Normal", "icon": Icons.phone_android, "color": Color(0xFF0284C7)},
    {"name": "Awash Bank", "tag": "ETB Br", "fee": "Fee:3% + 0", "speed": "Normal", "icon": Icons.account_balance_wallet, "color": Color(0xFFEA580C)},
    {"name": "Abyssinia Bank", "tag": "ETB Br", "fee": "Fee:3% + 0", "speed": "Normal", "icon": Icons.stars_rounded, "color": Color(0xFFD97706)},
    {"name": "Cooperative Bank of Oromia", "tag": "ETB Br", "fee": "Fee:3% + 0", "speed": "Normal", "icon": Icons.business_rounded, "color": Color(0xFF0EA5E9)},
    {"name": "Dashen Bank", "tag": "ETB Br", "fee": "Fee:3% + 0", "speed": "Normal", "icon": Icons.shield_rounded, "color": Color(0xFF1D4ED8)},
  ];

  static const List<Map<String, dynamic>> _globalPaymentMethods = [
    {"name": "Binance Pay ID", "tag": "USDT", "fee": "Fee:0% + 0", "speed": "Fast", "icon": Icons.currency_bitcoin, "color": Color(0xFFF3BA2F)},
    {"name": "USDT (TRC20)", "tag": "USDT", "fee": "Fee:1% + 0", "speed": "Normal", "icon": Icons.account_balance_wallet, "color": Color(0xFF26A17B)},
    {"name": "Epay Global", "tag": "USD", "fee": "Fee:2% + 0", "speed": "Normal", "icon": Icons.payments_rounded, "color": Color(0xFF28C3B9)},
  ];

  static const List<Map<String, int>> _exchangeOptions = [
    {"points": 10000, "coins": 8000},
    {"points": 50000, "coins": 40000},
    {"points": 100000, "coins": 80000},
    {"points": 500000, "coins": 400000},
  ];

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab;
    _coins = widget.currentCoins;
    _userIdController =
        TextEditingController(text: widget.userNumericId.toString());
    _cashoutPointsCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    _exchangePointsCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    _listenToUserWallet();
  }

  @override
  void dispose() {
    _walletSub?.cancel();
    _userIdController.dispose();
    _cashoutPointsCtrl.dispose();
    _cashoutAccountCtrl.dispose();
    _cashoutHolderNameCtrl.dispose();
    _exchangePointsCtrl.dispose();
    _transferTargetIdCtrl.dispose();
    _transferPointsCtrl.dispose();
    super.dispose();
  }

  void _listenToUserWallet() {
    _walletSub = FirebaseFirestore.instance
        .collection('users')
        .doc(widget.userUid)
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;
      if (!snapshot.exists) return;
      final data = snapshot.data();
      if (data == null) return;

      final String role = (data['role'] ?? '').toString().toLowerCase();
      final bool isAg = data['isAgent'] == true ||
          data['isCoinSeller'] == true ||
          role == 'agent' ||
          role == 'coinseller' ||
          (data['agencyId'] ?? '').toString().isNotEmpty;

      setState(() {
        _coins = (data['coins'] as num?)?.toInt() ?? _coins;
        _points = (data['points'] as num?)?.toDouble() ?? 0.0;
        _frozenPoints = (data['frozenPoints'] as num?)?.toDouble() ?? 0.0;
        _todayPoints = (data['todayPoints'] as num?)?.toInt() ?? 0;
        _isAgentOrSeller = isAg;
      });
    });
  }

  String _formatPointsDisplay(double val) {
    if (val == val.roundToDouble()) {
      return val.toInt().toString();
    }
    return val.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  Future<void> _recordVerifiedTransaction({
    required int addedCoins,
    required String amountStr,
    required String orderRef,
    required int targetNumericId,
    required bool serverAlreadyCredited,
  }) async {
    final db = FirebaseFirestore.instance;
    final txnRef = db.collection('recharge_transactions').doc(orderRef);
    final existing = await txnRef.get();
    if (existing.exists) return;

    final batch = db.batch();

    if (!serverAlreadyCredited) {
      final userRef = db.collection('users').doc(widget.userUid);
      batch.set(
        userRef,
        {
          'coins': FieldValue.increment(addedCoins),
          'lastRechargeAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    }

    batch.set(txnRef, {
      'txnId': orderRef,
      'orderRef': orderRef,
      'userUid': widget.userUid,
      'userNumericId': widget.userNumericId,
      'targetNumericId': targetNumericId,
      'coins': addedCoins,
      'amount': amountStr,
      'method': "Binance Pay (USDT)",
      'status': 'VERIFIED_SUCCESS',
      'createdAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();
    if (!serverAlreadyCredited) {
      widget.onCoinsRecharged(_coins + addedCoins);
    }
  }

  void _processBinancePay() {
    final pkg = _binancePackages[_selectedPackageIdx];
    final int coinsToAdd = pkg["coins"] as int;
    final String priceStr = pkg["price"] as String;
    final int usdAmount = pkg["usd"] as int;
    final String targetText = _userIdController.text.trim();
    final int? targetNumericId = int.tryParse(targetText);

    if (targetNumericId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.redAccent,
          content: Text("Please enter a valid numeric User ID!"),
        ),
      );
      return;
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCardWhite,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: kHalaMintStart, width: 1.4),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: const BoxDecoration(
                color: kGoldCoin,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.currency_bitcoin,
                  color: Colors.black, size: 22),
            ),
            const SizedBox(width: 10),
            const Text(
              "Binance Pay",
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                  color: kTextDark),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Recharge Account: ID $targetNumericId",
                style: const TextStyle(color: kTextMuted, fontSize: 13)),
            const SizedBox(height: 10),
            Text("Package: 🪙 $coinsToAdd Coins",
                style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: kTextDark)),
            const SizedBox(height: 4),
            Text("Price: $priceStr (USDT)",
                style: const TextStyle(
                    color: kPriceCoral,
                    fontWeight: FontWeight.bold,
                    fontSize: 18)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Cancel", style: TextStyle(color: kTextMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: kHalaMintStart,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              await _initiateServerBinanceOrder(
                coinsToAdd: coinsToAdd,
                priceStr: priceStr,
                usdAmount: usdAmount,
                targetNumericId: targetNumericId,
              );
            },
            child: const Text("Proceed to Pay",
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Future<void> _initiateServerBinanceOrder({
    required int coinsToAdd,
    required String priceStr,
    required int usdAmount,
    required int targetNumericId,
  }) async {
    setState(() => _isProcessingPayment = true);
    final String effectiveUid =
        targetNumericId == widget.userNumericId ? widget.userUid : "";

    try {
      final response = await http
          .post(
            Uri.parse("$_serverUrl/api/create-order"),
            headers: {"Content-Type": "application/json"},
            body: jsonEncode({
              "uid": effectiveUid,
              "userUid": effectiveUid,
              "numericId": targetNumericId,
              "userNumericId": widget.userNumericId,
              "targetNumericId": targetNumericId,
              "coins": coinsToAdd,
              "usdAmount": usdAmount,
              "amount": usdAmount,
              "priceUsd": usdAmount,
            }),
          )
          .timeout(const Duration(seconds: 45));

      if (response.statusCode != 200) {
        throw Exception("Server returned status ${response.statusCode}");
      }

      final raw = jsonDecode(response.body);
      final Map res = raw is Map ? raw : {};

      final bool isSuccess = res['success'] == true;
      final String status = (res['status'] ?? '').toString().toUpperCase();
      final bool isVerified = res['verified'] == true;
      final String serverOrderRef = (res['orderRef'] ?? '').toString();

      if (isSuccess && isVerified && serverOrderRef.isNotEmpty) {
        await _recordVerifiedTransaction(
          addedCoins: coinsToAdd,
          amountStr: priceStr,
          orderRef: serverOrderRef,
          targetNumericId: targetNumericId,
          serverAlreadyCredited: true,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: kHalaMintStart,
              content: Text("Payment verified! 🪙 $coinsToAdd Coins credited.",
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          );
        }
        return;
      }

      if (isSuccess && status == 'PENDING' && serverOrderRef.isNotEmpty) {
        final String checkoutUrl = (res['checkoutUrl'] ?? '').toString();
        final String payId = (res['binancePayId'] ?? '1059643208').toString();
        if (mounted) {
          _showPendingVerificationDialog(
            orderRef: serverOrderRef,
            coinsToAdd: coinsToAdd,
            priceStr: priceStr,
            targetNumericId: targetNumericId,
            checkoutUrl: checkoutUrl,
            binancePayId: payId,
          );
        }
        return;
      }

      throw Exception(
          (res['error'] ?? res['message'] ?? 'Order creation failed').toString());
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.redAccent,
            content: Text("Order error: $e",
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessingPayment = false);
    }
  }

  void _showPendingVerificationDialog({
    required String orderRef,
    required int coinsToAdd,
    required String priceStr,
    required int targetNumericId,
    required String checkoutUrl,
    required String binancePayId,
  }) {
    final String paymentTarget =
        checkoutUrl.isNotEmpty ? checkoutUrl : binancePayId;
    final TextEditingController txIdCtrl = TextEditingController();
    final ImagePicker picker = ImagePicker();
    String screenshotBase64 = "";
    String screenshotName = "";
    bool isSubmittingProof = false;
    bool proofSent = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: kCardWhite,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: kHalaMintStart, width: 1.4),
          ),
          title: const Text(
            "Complete Binance Payment",
            style: TextStyle(
                color: kTextDark, fontWeight: FontWeight.bold, fontSize: 16.5),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("Send exact $priceStr USDT for 🪙 $coinsToAdd Coins.",
                    style: const TextStyle(color: kTextMuted, fontSize: 13)),
                const SizedBox(height: 6),
                Text("Order Ref: $orderRef",
                    style: const TextStyle(
                        color: kHalaMintStart,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: kPageBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(paymentTarget,
                            style: const TextStyle(
                                color: kTextDark,
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold)),
                      ),
                      IconButton(
                        icon: const Icon(Icons.copy,
                            color: kHalaMintStart, size: 18),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: paymentTarget));
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: txIdCtrl,
                  decoration: InputDecoration(
                    hintText: "Binance Order ID / TxID",
                    filled: true,
                    fillColor: kPageBg,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 8),
                GestureDetector(
                  onTap: () async {
                    final XFile? picked = await picker.pickImage(
                      source: ImageSource.gallery,
                      maxWidth: 900,
                      maxHeight: 900,
                      imageQuality: 72,
                    );
                    if (picked == null) return;
                    final Uint8List bytes = await picked.readAsBytes();
                    if (bytes.length > 850000) return;
                    setDlgState(() {
                      screenshotBase64 =
                          "data:image/jpeg;base64,${base64Encode(bytes)}";
                      screenshotName = picked.name;
                    });
                  },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: kPageBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      screenshotBase64.isNotEmpty
                          ? "Screenshot: $screenshotName"
                          : "Upload Payment Screenshot",
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 38,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kTextDark,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: isSubmittingProof
                        ? null
                        : () async {
                            final String tx = txIdCtrl.text.trim();
                            if (tx.isEmpty && screenshotBase64.isEmpty) return;
                            setDlgState(() => isSubmittingProof = true);
                            try {
                              final db = FirebaseFirestore.instance;
                              final String refUsed =
                                  tx.isNotEmpty ? tx : orderRef;
                              final payload = {
                                'orderRef': orderRef,
                                'orderId': orderRef,
                                'uid': widget.userUid,
                                'userUid': widget.userUid,
                                'userNumericId': widget.userNumericId,
                                'targetNumericId': targetNumericId,
                                'coins': coinsToAdd,
                                'amount': priceStr,
                                'binanceTxId': refUsed,
                                'proofScreenshot': screenshotBase64,
                                'status': 'PROOF_SUBMITTED',
                                'credited': false,
                                'timestamp': FieldValue.serverTimestamp(),
                              };
                              await db
                                  .collection('binance_orders')
                                  .doc(orderRef)
                                  .set(payload, SetOptions(merge: true));
                              await db
                                  .collection('recharge_requests')
                                  .doc(orderRef)
                                  .set(payload, SetOptions(merge: true));
                              setDlgState(() {
                                isSubmittingProof = false;
                                proofSent = true;
                              });
                            } catch (_) {
                              setDlgState(() => isSubmittingProof = false);
                            }
                          },
                    icon: const Icon(Icons.send_rounded, size: 15),
                    label: Text(
                        proofSent ? "Sent to Dashboard" : "Send Proof",
                        style: const TextStyle(fontSize: 12)),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("Close", style: TextStyle(color: kTextMuted)),
            ),
          ],
        ),
      ),
    );
  }

  void _openCurrencySelectorSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        height: MediaQuery.of(context).size.height * 0.72,
        decoration: const BoxDecoration(
          color: kCardWhite,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const SizedBox(width: 24),
                  const Text("Currency Type",
                      style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.bold,
                          color: kTextDark)),
                  IconButton(
                    icon: const Icon(Icons.close, color: kTextMuted),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFECEEF2)),
            Expanded(
              child: ListView.separated(
                itemCount: _currencyList.length,
                separatorBuilder: (_, __) =>
                    const Divider(height: 1, indent: 60, color: Color(0xFFF2F4F7)),
                itemBuilder: (context, index) {
                  final item = _currencyList[index];
                  final String code = item['code'].toString();
                  final String name = item['name'].toString();
                  final String flag = item['flag'].toString();
                  final double rate = (item['ratePerUsd'] as num).toDouble();
                  final bool isSelected = _selectedCurrencyCode == code;

                  return ListTile(
                    leading: CircleAvatar(
                      radius: 17,
                      backgroundColor: const Color(0xFFF3F4F6),
                      child: Text(flag, style: const TextStyle(fontSize: 18)),
                    ),
                    title: Row(
                      children: [
                        Text(name,
                            style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: kTextDark)),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(code,
                              style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: kTextMuted)),
                        ),
                      ],
                    ),
                    trailing: isSelected
                        ? const Icon(Icons.check_circle,
                            color: kHalaMintStart, size: 20)
                        : null,
                    onTap: () {
                      setState(() {
                        _selectedCurrencyCode = code;
                        _selectedCurrencyName = name;
                        _selectedCurrencyFlag = flag;
                        _currencyPerUsd = rate;
                        if (code == "ETB") {
                          _selectedCashoutMethod = "Telebirr";
                          _selectedCashoutFee = "Fee:3% + 0";
                          _selectedCashoutSpeed = "Normal";
                        } else {
                          _selectedCashoutMethod = "Binance Pay ID";
                          _selectedCashoutFee = "Fee:0% + 0";
                          _selectedCashoutSpeed = "Fast";
                        }
                      });
                      Navigator.pop(ctx);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openPaymentMethodSelectorSheet() {
    final List<Map<String, dynamic>> methods = _selectedCurrencyCode == "ETB"
        ? _ethiopiaPaymentMethods
        : _globalPaymentMethods;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        height: MediaQuery.of(context).size.height * 0.66,
        decoration: const BoxDecoration(
          color: kCardWhite,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const SizedBox(width: 24),
                  const Text("Payment method",
                      style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.bold,
                          color: kTextDark)),
                  IconButton(
                    icon: const Icon(Icons.close, color: kTextMuted),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            Container(
              width: double.infinity,
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF7ED),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("Recommended Method",
                      style: TextStyle(
                          color: Color(0xFFEA580C),
                          fontWeight: FontWeight.bold,
                          fontSize: 13)),
                  SizedBox(height: 2),
                  Text("Lower fees and reviewed within 24 hours",
                      style: TextStyle(color: Color(0xFF9A3412), fontSize: 11.5)),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                itemCount: methods.length,
                itemBuilder: (context, index) {
                  final m = methods[index];
                  final String mName = m['name'].toString();
                  final String tag = m['tag'].toString();
                  final String fee = m['fee'].toString();
                  final String speed = m['speed'].toString();
                  final IconData iconData = m['icon'] as IconData;
                  final Color iconColor = m['color'] as Color;
                  final bool isSelected = _selectedCashoutMethod == mName;

                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        _selectedCashoutMethod = mName;
                        _selectedCashoutFee = fee;
                        _selectedCashoutSpeed = speed;
                      });
                      Navigator.pop(ctx);
                    },
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF9FAFB),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isSelected
                              ? kHalaMintStart
                              : const Color(0xFFE5E7EB),
                          width: isSelected ? 1.5 : 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(mName,
                                          style: const TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.bold,
                                              color: kTextDark),
                                          overflow: TextOverflow.ellipsis),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                            color: const Color(0xFFE5E7EB)),
                                      ),
                                      child: Text(tag,
                                          style: const TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w600,
                                              color: kTextMuted)),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                Row(
                                  children: [
                                    Text(fee,
                                        style: const TextStyle(
                                            fontSize: 12, color: kTextMuted)),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFE8F9F4),
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Text(speed,
                                          style: const TextStyle(
                                              fontSize: 10.5,
                                              color: Color(0xFF00B578),
                                              fontWeight: FontWeight.w600)),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          CircleAvatar(
                            radius: 16,
                            backgroundColor: iconColor.withOpacity(0.12),
                            child: Icon(iconData, color: iconColor, size: 18),
                          ),
                          const SizedBox(width: 8),
                          const Icon(Icons.chevron_right,
                              color: kTextMuted, size: 20),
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

  Future<void> _submitCashoutRequest() async {
    final int reqPoints = int.tryParse(_cashoutPointsCtrl.text.trim()) ?? 0;
    if (reqPoints < 100000 || reqPoints % 100000 != 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.redAccent,
          content: Text("Enter a multiple of 100000"),
        ),
      );
      return;
    }
    if (_points < reqPoints) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.redAccent,
          content: Text("Insufficient Points Balance!"),
        ),
      );
      return;
    }
    final String account = _cashoutAccountCtrl.text.trim();
    final String holderName = _cashoutHolderNameCtrl.text.trim();
    if (account.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.redAccent,
          content: Text("Please enter your account details!"),
        ),
      );
      return;
    }

    setState(() => _isProcessingPayment = true);
    try {
      final db = FirebaseFirestore.instance;
      final userRef = db.collection('users').doc(widget.userUid);
      final double usdAmount = reqPoints / 10000.0;
      final double feeFactor = _selectedCurrencyCode == "ETB" ? 0.97 : 1.0;
      final double netLocalAmount = usdAmount * _currencyPerUsd * feeFactor;
      String resolvedUserName = holderName.isNotEmpty
          ? holderName
          : "ID ${widget.userNumericId}";

      await db.runTransaction((tx) async {
        final snap = await tx.get(userRef);
        final data = snap.data();
        final double curPts = (data?['points'] as num?)?.toDouble() ?? 0.0;
        if (curPts < reqPoints) {
          throw Exception("Insufficient points balance");
        }
        final String rawName = (data?['name'] ?? '').toString().trim();
        if (rawName.isNotEmpty && holderName.isEmpty) {
          resolvedUserName = "$rawName (${widget.userNumericId})";
        }
        tx.update(userRef, {
          'points': FieldValue.increment(-reqPoints),
        });
      });

      await db.collection('withdraw_requests').add({
        'userUid': widget.userUid,
        'userName': resolvedUserName,
        'userNumericId': widget.userNumericId,
        'points': reqPoints,
        'usdAmount': usdAmount,
        'currencyCode': _selectedCurrencyCode,
        'localAmount': double.parse(netLocalAmount.toStringAsFixed(2)),
        'method': "$_selectedCashoutMethod ($_selectedCurrencyCode)",
        'account': account,
        'holderName': holderName,
        'status': 'PENDING',
        'createdAt': FieldValue.serverTimestamp(),
      });

      _cashoutPointsCtrl.clear();
      _cashoutAccountCtrl.clear();
      _cashoutHolderNameCtrl.clear();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: kHalaMintStart,
            content: Text("Withdrawal request submitted!",
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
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
      if (mounted) setState(() => _isProcessingPayment = false);
    }
  }

  Future<void> _executeExchangePoints() async {
    final int ptsCost = int.tryParse(_exchangePointsCtrl.text.trim()) ?? 0;
    if (ptsCost < 10000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.redAccent,
          content: Text("Minimum exchange is 10,000 Points."),
        ),
      );
      return;
    }
    if (_points < ptsCost) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.redAccent,
          content: Text("Insufficient Points Balance."),
        ),
      );
      return;
    }

    final double rate = _isAgentOrSeller ? 0.96 : 0.80;
    final int coinsGain = (ptsCost * rate).floor();

    setState(() => _isProcessingPayment = true);
    try {
      final db = FirebaseFirestore.instance;
      final userRef = db.collection('users').doc(widget.userUid);

      await db.runTransaction((tx) async {
        final snap = await tx.get(userRef);
        final data = snap.data() ?? {};
        final double curPts = (data['points'] as num?)?.toDouble() ?? 0.0;
        if (curPts < ptsCost) {
          throw Exception("Insufficient points");
        }
        if (_isAgentOrSeller) {
          tx.update(userRef, {
            'points': FieldValue.increment(-ptsCost),
            'sellerCoins': FieldValue.increment(coinsGain),
          });
        } else {
          tx.update(userRef, {
            'points': FieldValue.increment(-ptsCost),
            'coins': FieldValue.increment(coinsGain),
          });
        }
      });

      await db.collection('point_transactions').add({
        'userUid': widget.userUid,
        'userNumericId': widget.userNumericId,
        'type': _isAgentOrSeller
            ? 'AGENT_EXCHANGE_TO_SELLER_COINS'
            : 'EXCHANGE_TO_COINS',
        'points': -ptsCost,
        'coinsAdded': coinsGain,
        'createdAt': FieldValue.serverTimestamp(),
      });

      if (!_isAgentOrSeller) {
        widget.onCoinsRecharged(_coins + coinsGain);
      }

      _exchangePointsCtrl.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: kHalaMintStart,
            content: Text(
              _isAgentOrSeller
                  ? "Exchanged $ptsCost Points → +$coinsGain Coins added to Coin Seller Balance!"
                  : "Exchanged $ptsCost Points → +$coinsGain Coins added to Wallet!",
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Exchange error: $e")),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessingPayment = false);
    }
  }

  Future<void> _lookupTransferTarget() async {
    final String q = _transferTargetIdCtrl.text.trim();
    final int? numId = int.tryParse(q);
    if (numId == null) return;
    setState(() => _transferReceiverName = "Searching...");
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .where('numericId', isEqualTo: numId)
          .limit(1)
          .get();
      if (snap.docs.isNotEmpty) {
        final d = snap.docs.first.data();
        final String nm =
            (d['name'] ?? d['displayName'] ?? "User $numId").toString();
        setState(() => _transferReceiverName = nm);
      } else {
        setState(() => _transferReceiverName = "User not found");
      }
    } catch (_) {
      setState(() => _transferReceiverName = "Lookup failed");
    }
  }

  Future<void> _executeTransferPoints() async {
    final int? targetNumId = int.tryParse(_transferTargetIdCtrl.text.trim());
    final int ptsToSend = int.tryParse(_transferPointsCtrl.text.trim()) ?? 0;

    if (targetNumId == null || ptsToSend < 1000 || _points < ptsToSend) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Check target ID and points amount.")),
      );
      return;
    }

    setState(() => _isProcessingPayment = true);
    try {
      final db = FirebaseFirestore.instance;
      final qSnap = await db
          .collection('users')
          .where('numericId', isEqualTo: targetNumId)
          .limit(1)
          .get();
      if (qSnap.docs.isEmpty) {
        throw Exception("Target user ID $targetNumId not found");
      }

      final receiverRef = qSnap.docs.first.reference;
      final senderRef = db.collection('users').doc(widget.userUid);

      await db.runTransaction((tx) async {
        final sSnap = await tx.get(senderRef);
        final double curPts =
            (sSnap.data()?['points'] as num?)?.toDouble() ?? 0.0;
        if (curPts < ptsToSend) throw Exception("Insufficient points");
        tx.update(senderRef, {'points': FieldValue.increment(-ptsToSend)});
        tx.update(receiverRef, {'points': FieldValue.increment(ptsToSend)});
      });

      await db.collection('point_transactions').add({
        'userUid': widget.userUid,
        'userNumericId': widget.userNumericId,
        'targetNumericId': targetNumId,
        'type': 'POINTS_TRANSFER',
        'points': -ptsToSend,
        'createdAt': FieldValue.serverTimestamp(),
      });

      _transferTargetIdCtrl.clear();
      _transferPointsCtrl.clear();
      setState(() => _transferReceiverName = "");

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: kHalaMintStart,
            content: Text("Transferred $ptsToSend Points to ID $targetNumId!",
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Transfer failed: $e")),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessingPayment = false);
    }
  }

  void _showPointsDetailsModal() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        height: MediaQuery.of(context).size.height * 0.72,
        decoration: const BoxDecoration(
          color: kCardWhite,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                    color: Colors.black12,
                    borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 14),
            const Text("Points Details",
                style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.bold,
                    color: kTextDark)),
            const SizedBox(height: 12),
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('point_transactions')
                    .where('userUid', isEqualTo: widget.userUid)
                    .limit(30)
                    .snapshots(),
                builder: (context, snapshot) {
                  if (!snapshot.hasData) {
                    return const Center(
                        child: CircularProgressIndicator(
                            color: kHalaMintStart));
                  }
                  final docs = snapshot.data!.docs;
                  if (docs.isEmpty) {
                    return const Center(
                      child: Text("No points records yet.",
                          style: TextStyle(color: kTextMuted)),
                    );
                  }
                  return ListView.separated(
                    itemCount: docs.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, color: Color(0xFFF2F4F7)),
                    itemBuilder: (context, idx) {
                      final d = docs[idx].data() as Map<String, dynamic>;
                      final int pts = (d['points'] as num?)?.toInt() ?? 0;
                      final String type = (d['type'] ?? 'POINTS').toString();
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(type.replaceAll('_', ' '),
                            style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: kTextDark)),
                        trailing: Text(
                          pts >= 0 ? "+$pts" : "$pts",
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                            color: pts >= 0 ? kHalaMintStart : kPriceCoral,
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kPageBg,
      appBar: AppBar(
        backgroundColor: kPageBg,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new,
              color: kTextDark, size: 18),
          onPressed: () => Navigator.pop(context, _coins),
        ),
        title: Text(
          _activeTab == 0 ? "Recharge" : "Points",
          style: const TextStyle(
              color: kTextDark, fontSize: 17.5, fontWeight: FontWeight.w700),
        ),
        centerTitle: true,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: GestureDetector(
                onTap: () {
                  setState(() {
                    _activeTab = _activeTab == 0 ? 1 : 0;
                  });
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: kCardWhite,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: kHalaMintStart, width: 1.1),
                  ),
                  child: Text(
                    _activeTab == 0
                        ? "💎 ${_formatPointsDisplay(_points)}"
                        : "🪙 $_coins",
                    style: const TextStyle(
                        color: kTextDark,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          _activeTab == 0 ? _buildCoinsTab() : _buildPointsTab(),
          if (_isProcessingPayment)
            Container(
              color: Colors.black26,
              child: const Center(
                child: CircularProgressIndicator(color: kHalaMintStart),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCoinsTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text("User ID",
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: kTextDark)),
              Text("Balance: 🪙 $_coins",
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: kTextMuted)),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: kInputFill,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _userIdController,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14.5,
                        color: kTextDark),
                    decoration: const InputDecoration(
                        border: InputBorder.none, isDense: true),
                  ),
                ),
                GestureDetector(
                  onTap: () => FocusScope.of(context).unfocus(),
                  child: const Text("Confirm",
                      style: TextStyle(
                          color: kHalaMintStart,
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const Text("Country/Region",
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w700, color: kTextDark)),
          const SizedBox(height: 8),
          Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: kInputFill,
              borderRadius: BorderRadius.circular(12),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _selectedCountry,
                isExpanded: true,
                icon: const Icon(Icons.arrow_drop_down,
                    color: kTextDark, size: 24),
                items: const [
                  DropdownMenuItem(
                      value: "All country", child: Text("All country")),
                  DropdownMenuItem(value: "Ethiopia", child: Text("Ethiopia")),
                  DropdownMenuItem(value: "Global", child: Text("Global")),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _selectedCountry = val);
                },
              ),
            ),
          ),
          const SizedBox(height: 18),
          const Text("Recharge",
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w700, color: kTextDark)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _selectedPayMethod = 0),
                  child: Container(
                    height: 52,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: kCardWhite,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _selectedPayMethod == 0
                            ? kHalaMintStart
                            : Colors.black12,
                        width: _selectedPayMethod == 0 ? 1.6 : 1.0,
                      ),
                    ),
                    child: const Row(
                      children: [
                        CircleAvatar(
                          radius: 14,
                          backgroundColor: kGoldCoin,
                          child: Icon(Icons.currency_bitcoin,
                              color: Colors.black, size: 18),
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text("Binance Pay",
                              style: TextStyle(
                                  color: kTextDark,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600),
                              overflow: TextOverflow.ellipsis),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _selectedPayMethod = 1),
                  child: Container(
                    height: 52,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: kCardWhite,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _selectedPayMethod == 1
                            ? kHalaMintStart
                            : Colors.black12,
                        width: _selectedPayMethod == 1 ? 1.6 : 1.0,
                      ),
                    ),
                    child: const Row(
                      children: [
                        CircleAvatar(
                          radius: 14,
                          backgroundColor: Color(0xFF26A17B),
                          child: Text("₮",
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900)),
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text("USDT",
                              style: TextStyle(
                                  color: kTextDark,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600),
                              overflow: TextOverflow.ellipsis),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _binancePackages.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.96,
            ),
            itemBuilder: (context, idx) {
              final pkg = _binancePackages[idx];
              final isSelected = _selectedPackageIdx == idx;
              return GestureDetector(
                onTap: () => setState(() => _selectedPackageIdx = idx),
                child: Container(
                  decoration: BoxDecoration(
                    color: kCardWhite,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected ? kHalaMintStart : Colors.transparent,
                      width: isSelected ? 1.8 : 1.0,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text("🪙", style: TextStyle(fontSize: 22)),
                      const SizedBox(height: 6),
                      Text("${pkg['label']}",
                          style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: kTextDark)),
                      const SizedBox(height: 4),
                      Text("${pkg['price']}",
                          style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: kPriceCoral)),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 22),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: kHalaMintStart,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24)),
              ),
              onPressed: _isProcessingPayment ? null : _processBinancePay,
              child: Text(
                "Recharge (${_binancePackages[_selectedPackageIdx]['price']} USDT)",
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _buildPointsTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [kHalaMintStart, kHalaMintEnd],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: kHalaMintStart.withOpacity(0.24),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text("Points Balance",
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600)),
                    const SizedBox(width: 4),
                    GestureDetector(
                      onTap: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text(
                                  "180ETB = 1\$ = 10000Points. Minimum cash out is multiple of 100000.")),
                        );
                      },
                      child: const Icon(Icons.help_outline,
                          color: Colors.white70, size: 15),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: const Center(
                            child: Text("H",
                                style: TextStyle(
                                    color: kHalaMintStart,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 15)),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          _formatPointsDisplay(_points),
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.w900),
                        ),
                      ],
                    ),
                    GestureDetector(
                      onTap: _showPointsDetailsModal,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: const Text("Details",
                            style: TextStyle(
                                color: kHalaMintStart,
                                fontSize: 12.5,
                                fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                GestureDetector(
                  onTap: () =>
                      setState(() => _hideFrozenPoints = !_hideFrozenPoints),
                  child: Row(
                    children: [
                      Text(
                        _hideFrozenPoints
                            ? "Frozen Points:*"
                            : "Frozen Points:${_formatPointsDisplay(_frozenPoints)}",
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        _hideFrozenPoints
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        color: Colors.white,
                        size: 16,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              _buildPointsSubTab(0, "Cash out"),
              const SizedBox(width: 24),
              _buildPointsSubTab(1, "Exchange"),
              const SizedBox(width: 24),
              _buildPointsSubTab(2, "Transfer"),
            ],
          ),
          const SizedBox(height: 14),
          if (_pointsSubTab == 0) _buildCashOutSubView(),
          if (_pointsSubTab == 1) _buildExchangeSubView(),
          if (_pointsSubTab == 2) _buildTransferSubView(),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildPointsSubTab(int index, String label) {
    final bool isSelected = _pointsSubTab == index;
    return GestureDetector(
      onTap: () => setState(() => _pointsSubTab = index),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 15,
              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
              color: isSelected ? kTextDark : kTextMuted,
            ),
          ),
          const SizedBox(height: 5),
          Container(
            width: 24,
            height: 3,
            decoration: BoxDecoration(
              color: isSelected ? kHalaMintStart : Colors.transparent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCashOutSubView() {
    final int enteredPts = int.tryParse(_cashoutPointsCtrl.text.trim()) ?? 0;
    final double usdEq = enteredPts / 10000.0;
    final double localEq = usdEq * _currencyPerUsd;
    final String localDisplay = localEq == localEq.roundToDouble()
        ? localEq.toInt().toString()
        : localEq.toStringAsFixed(2);
    final String ratePerUsdStr =
        _currencyPerUsd == _currencyPerUsd.roundToDouble()
            ? _currencyPerUsd.toInt().toString()
            : _currencyPerUsd.toString();

    return Column(
      children: [
        GestureDetector(
          onTap: _openCurrencySelectorSheet,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
            decoration: BoxDecoration(
              color: kCardWhite,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text("Currency Type",
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: kTextDark)),
                Row(
                  children: [
                    Text(_selectedCurrencyFlag,
                        style: const TextStyle(fontSize: 18)),
                    const SizedBox(width: 8),
                    Text(_selectedCurrencyName,
                        style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: kTextDark)),
                    const SizedBox(width: 6),
                    const Icon(Icons.chevron_right,
                        color: kTextMuted, size: 20),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: _openPaymentMethodSelectorSheet,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: kCardWhite,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text("Payment Method",
                        style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: kTextDark)),
                    Row(
                      children: [
                        Text(_selectedCashoutMethod,
                            style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: kTextMuted)),
                        const SizedBox(width: 6),
                        const Icon(Icons.chevron_right,
                            color: kTextMuted, size: 20),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_selectedCashoutMethod,
                            style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: kTextDark)),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Text(_selectedCashoutFee,
                                style: const TextStyle(
                                    fontSize: 12, color: kTextMuted)),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE8F9F4),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(_selectedCashoutSpeed,
                                  style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF00B578),
                                      fontWeight: FontWeight.w600)),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const Icon(Icons.account_balance_wallet_rounded,
                        color: Color(0xFF0284C7), size: 24),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: kCardWhite,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text("Points amount for cashing out.",
                  style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: kTextDark)),
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: const BoxDecoration(
                      color: kHalaMintStart,
                      shape: BoxShape.circle,
                    ),
                    child: const Center(
                      child: Text("H",
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w900)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _cashoutPointsCtrl,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: kTextDark),
                      decoration: const InputDecoration(
                        hintText: "Please enter the quantity.",
                        hintStyle: TextStyle(
                            color: Color(0xFFB0B7C3),
                            fontSize: 14,
                            fontWeight: FontWeight.w500),
                        border: InputBorder.none,
                        isDense: true,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () {
                      final int maxMultiple = (_points ~/ 100000) * 100000;
                      _cashoutPointsCtrl.text =
                          maxMultiple > 0 ? maxMultiple.toString() : "";
                    },
                    child: const Text("All",
                        style: TextStyle(
                            color: kHalaMintStart,
                            fontSize: 14,
                            fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              const Divider(height: 18, color: Color(0xFFF1F3F6)),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    (enteredPts > 0 && enteredPts % 100000 != 0)
                        ? "Must be a multiple of 100,000 (e.g. 100000, 200000)"
                        : "Enter a multiple of 100000",
                    style: TextStyle(
                      color: (enteredPts > 0 && enteredPts % 100000 != 0)
                          ? const Color(0xFFE11D48)
                          : kTextMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [100000, 200000, 500000, 1000000].map((presetPts) {
                    final bool isPicked = enteredPts == presetPts;
                    final int presetLocal =
                        ((presetPts / 10000.0) * _currencyPerUsd).round();
                    return GestureDetector(
                      onTap: () {
                        _cashoutPointsCtrl.text = presetPts.toString();
                      },
                      child: Container(
                        margin: const EdgeInsets.only(right: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: isPicked
                              ? kHalaMintStart
                              : const Color(0xFFF3F6F9),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isPicked
                                ? kHalaMintStart
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: Column(
                          children: [
                            Text(
                              "$presetPts Pts",
                              style: TextStyle(
                                color: isPicked ? Colors.white : kTextDark,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              "$presetLocal $_selectedCurrencyCode",
                              style: TextStyle(
                                color: isPicked
                                    ? Colors.white.withOpacity(0.92)
                                    : kHalaMintStart,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text("$_selectedCurrencyCode:$localDisplay",
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: kTextDark)),
                  Text(
                      "$ratePerUsdStr$_selectedCurrencyCode = 1\$ = 10000Points",
                      style: const TextStyle(
                          fontSize: 12,
                          color: kTextMuted,
                          fontWeight: FontWeight.w600)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: kCardWhite,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFE8F9F4),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text("Account information",
                    style: TextStyle(
                        color: kTextDark,
                        fontSize: 14,
                        fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _cashoutAccountCtrl,
                decoration: InputDecoration(
                  hintText: "$_selectedCashoutMethod Account / Phone",
                  filled: true,
                  fillColor: kPageBg,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _cashoutHolderNameCtrl,
                decoration: InputDecoration(
                  hintText: "Account Holder Name",
                  filled: true,
                  fillColor: kPageBg,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: kHalaMintStart,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(25)),
            ),
            onPressed: _isProcessingPayment ? null : _submitCashoutRequest,
            child: const Text("Withdraw",
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ),
        ),
      ],
    );
  }

  Widget _buildExchangeSubView() {
    final int enteredPts = int.tryParse(_exchangePointsCtrl.text.trim()) ?? 0;
    final double rate = _isAgentOrSeller ? 0.96 : 0.80;
    final int estimatedCoins = (enteredPts * rate).floor();

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: kCardWhite,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text("Points to Exchange",
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: kTextDark)),
                  Text(
                    _isAgentOrSeller
                        ? "96% → Coin Seller"
                        : "80% → Coins",
                    style: const TextStyle(
                        color: kHalaMintStart,
                        fontSize: 12,
                        fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _exchangePointsCtrl,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: kTextDark),
                      decoration: const InputDecoration(
                        hintText: "Minimum 10,000 Points",
                        border: InputBorder.none,
                        isDense: true,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () {
                      final int wholePts = _points.floor();
                      _exchangePointsCtrl.text =
                          wholePts >= 10000 ? wholePts.toString() : "";
                    },
                    child: const Text("All",
                        style: TextStyle(
                            color: kHalaMintStart,
                            fontSize: 14,
                            fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              const Divider(height: 18, color: Color(0xFFF1F3F6)),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text("Coins received:",
                      style: TextStyle(color: kTextMuted, fontSize: 12.5)),
                  Text("🪙 $estimatedCoins Coins",
                      style: const TextStyle(
                          color: kPriceCoral,
                          fontWeight: FontWeight.bold,
                          fontSize: 14.5)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _exchangeOptions.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 2.3,
          ),
          itemBuilder: (context, idx) {
            final opt = _exchangeOptions[idx];
            final int pts = opt["points"]!;
            final int cns =
                _isAgentOrSeller ? (pts * 0.96).floor() : opt["coins"]!;
            return GestureDetector(
              onTap: () => _exchangePointsCtrl.text = pts.toString(),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: kCardWhite,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text("🪙 $cns Coins",
                        style: const TextStyle(
                            color: kTextDark,
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5)),
                    const SizedBox(height: 3),
                    Text("$pts Points",
                        style:
                            const TextStyle(color: kTextMuted, fontSize: 11.5)),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: kHalaMintStart,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(25)),
            ),
            onPressed: _isProcessingPayment ? null : _executeExchangePoints,
            child: const Text("Exchange Now",
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ),
        ),
      ],
    );
  }

  Widget _buildTransferSubView() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: kCardWhite,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text("Recipient User ID",
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: kTextDark)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _transferTargetIdCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        hintText: "Enter numeric ID",
                        filled: true,
                        fillColor: kPageBg,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kHalaMintStart,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _lookupTransferTarget,
                    child: const Text("Check"),
                  ),
                ],
              ),
              if (_transferReceiverName.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text("Recipient: $_transferReceiverName",
                    style: const TextStyle(
                        color: kHalaMintStart,
                        fontSize: 12,
                        fontWeight: FontWeight.bold)),
              ],
              const SizedBox(height: 12),
              const Text("Points Amount",
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: kTextDark)),
              const SizedBox(height: 8),
              TextField(
                controller: _transferPointsCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  hintText: "Minimum 1,000 Points",
                  filled: true,
                  fillColor: kPageBg,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: kHalaMintStart,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(25)),
            ),
            onPressed: _isProcessingPayment ? null : _executeTransferPoints,
            child: const Text("Transfer Points",
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ),
        ),
      ],
    );
  }
}

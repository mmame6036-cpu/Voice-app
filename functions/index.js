/**
 * NILE Live - Server-Side Lucky Gift Engine (Firebase Cloud Functions)
 * -------------------------------------------------------------------
 * Features:
 *  - Global Prize Pool (`app_stats/lucky_pool`) so the app never pays out more than RTP
 *  - Configurable from Firestore (`settings/lucky_config`) without rebuilding the app
 *  - Anti-cheat: all coin deductions, host points (4%), house profit (14%), and random wins
 *    are calculated strictly on the server inside a Firestore transaction.
 */

const functions = require("firebase-functions");
const admin = require("firebase-admin");

if (!admin.apps.length) {
  admin.initializeApp();
}

const db = admin.firestore();

// Default config if `settings/lucky_config` does not exist yet in Firestore
const DEFAULT_CONFIG = {
  enableLuckyGifts: true,
  rtpPercent: 82,           // 82% returned to players via prize pool
  hostPercent: 4,           // 4% awarded to host/receiver as Points
  houseProfitPercent: 14,   // 14% fixed app profit
  maxMultiplier: 500,       // Cap multiplier (e.g. 100 on launch, 500 later)
  minWinSoundThreshold: 1000,
};

async function getLuckyConfig() {
  const snap = await db.collection("settings").doc("lucky_config").get();
  if (!snap.exists) {
    return DEFAULT_CONFIG;
  }
  return { ...DEFAULT_CONFIG, ...snap.data() };
}

/**
 * Rolls a lucky multiplier based on the combo count and current pool balance.
 */
function rollServerMultiplier(unitPrice, poolBalance, maxMultiplier, comboCount) {
  const roll = Math.floor(Math.random() * 10000) + 1;
  let mult = 0;

  // Slightly more exciting odds on every 5th combo milestone (x5, x10, x15...)
  if (comboCount > 0 && comboCount % 5 === 0) {
    if (roll <= 2) mult = 100;
    else if (roll <= 12) mult = 50;
    else if (roll <= 62) mult = 10;
    else if (roll <= 262) mult = 5;
    else if (roll <= 1662) mult = 2;
    else if (roll <= 6162) mult = 1;
    else mult = 0;
  } else {
    // Standard rounds (1–4)
    if (roll <= 1) mult = 500;
    else if (roll <= 6) mult = 100;
    else if (roll <= 26) mult = 50;
    else if (roll <= 126) mult = 10;
    else if (roll <= 366) mult = 5;
    else if (roll <= 1266) mult = 2;
    else if (roll <= 3466) mult = 1;
    else mult = 0;
  }

  // Enforce Admin maxMultiplier cap
  if (mult > maxMultiplier) {
    mult = maxMultiplier;
  }

  // Pool protection: never allow a payout that exceeds the current prize pool
  let potentialWin = unitPrice * mult;
  if (potentialWin > poolBalance) {
    if (poolBalance >= unitPrice * 2) {
      mult = 2;
    } else if (poolBalance >= unitPrice) {
      mult = 1;
    } else {
      mult = 0;
    }
    potentialWin = unitPrice * mult;
  }

  return { multiplier: mult, wonCoins: potentialWin };
}

/**
 * Callable Cloud Function: sendLuckyGift
 * Expected data from Flutter:
 *  {
 *    roomId: string,
 *    giftId: string,
 *    giftName: string,
 *    giftIcon: string,
 *    unitPrice: number,
 *    targetSeats: number[],   // e.g. [0, 1, 2]
 *    comboCount: number,      // e.g. 1..50
 *    seatUids: object         // optional map { "0": "uidA", "1": "uidB" }
 *  }
 */
exports.sendLuckyGift = functions.https.onCall(async (data, context) => {
  if (!context.auth || !context.auth.uid) {
    throw new functions.https.HttpsError(
      "unauthenticated",
      "You must be signed in to send gifts."
    );
  }

  const senderUid = context.auth.uid;
  const roomId = String(data.roomId || "").trim();
  const giftId = String(data.giftId || "lucky").trim();
  const giftName = String(data.giftName || "Lucky Gift").trim();
  const giftIcon = String(data.giftIcon || "🎁").trim();
  const unitPrice = Math.floor(Number(data.unitPrice || 0));
  const comboCount = Math.max(1, Math.floor(Number(data.comboCount || 1)));
  const targetSeats = Array.isArray(data.targetSeats)
    ? data.targetSeats.map((s) => Math.floor(Number(s))).filter((s) => s >= 0 && s < 30)
    : [];

  if (!roomId || unitPrice <= 0 || targetSeats.length === 0) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "Invalid roomId, unitPrice, or targetSeats."
    );
  }

  const config = await getLuckyConfig();
  if (!config.enableLuckyGifts) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Lucky gifts are temporarily disabled by Admin."
    );
  }

  const seatCount = targetSeats.length;
  const totalSpend = unitPrice * seatCount;

  const poolContribution = Math.floor((totalSpend * config.rtpPercent) / 100);
  const hostPointsPerSeat = Math.max(1, Math.floor((unitPrice * config.hostPercent) / 100));
  const totalHostPoints = hostPointsPerSeat * seatCount;
  const houseProfit = totalSpend - poolContribution - totalHostPoints;

  const senderRef = db.collection("users").doc(senderUid);
  const roomRef = db.collection("rooms").doc(roomId);
  const poolRef = db.collection("app_stats").doc("lucky_pool");
  const burstId = `${senderUid}_${Date.now()}_${Math.floor(Math.random() * 10000)}`;

  let resultPayload = null;

  await db.runTransaction(async (tx) => {
    const senderSnap = await tx.get(senderRef);
    const poolSnap = await tx.get(poolRef);
    const roomSnap = await tx.get(roomRef);

    if (!senderSnap.exists) {
      throw new functions.https.HttpsError("not-found", "Sender user not found.");
    }

    const senderData = senderSnap.data() || {};
    const currentCoins = Number(senderData.coins || 0);
    const senderName = String(senderData.name || senderData.nickname || "VIP");

    if (currentCoins < totalSpend) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Insufficient coins balance."
      );
    }

    const currentPool = poolSnap.exists ? Number(poolSnap.data().balance || 0) : 0;
    let availablePool = currentPool + poolContribution;

    // Roll win for each target seat
    let totalWonCoins = 0;
    let highestMult = 0;

    for (let i = 0; i < seatCount; i++) {
      const outcome = rollServerMultiplier(
        unitPrice,
        availablePool,
        config.maxMultiplier,
        comboCount
      );
      totalWonCoins += outcome.wonCoins;
      availablePool -= outcome.wonCoins;
      if (outcome.multiplier > highestMult) {
        highestMult = outcome.multiplier;
      }
    }

    const netCoinChange = -totalSpend + totalWonCoins;
    const newCoinsBalance = currentCoins + netCoinChange;

    // Update sender balance & wealthExp
    tx.set(
      senderRef,
      {
        coins: newCoinsBalance,
        wealthExp: admin.firestore.FieldValue.increment(totalSpend),
      },
      { merge: true }
    );

    // Determine seat owners from room activeSeats
    const activeSeats = (roomSnap.exists && roomSnap.data().activeSeats) || {};
    const recipientPointsMap = {};
    const seatGiftIncrements = {};

    for (const seatIdx of targetSeats) {
      seatGiftIncrements[`seatGifts.${seatIdx}`] =
        admin.firestore.FieldValue.increment(unitPrice);
      const seatInfo = activeSeats[String(seatIdx)];
      if (seatInfo && seatInfo.uid) {
        const tUid = String(seatInfo.uid);
        recipientPointsMap[tUid] = (recipientPointsMap[tUid] || 0) + hostPointsPerSeat;
      }
    }

    // Credit host/receiver points
    for (const [tUid, pts] of Object.entries(recipientPointsMap)) {
      tx.set(
        db.collection("users").doc(tUid),
        {
          points: admin.firestore.FieldValue.increment(pts),
          receivedGiftPoints: admin.firestore.FieldValue.increment(pts),
          giftIncomeLast7Days: admin.firestore.FieldValue.increment(pts),
          charmExp: admin.firestore.FieldValue.increment(pts),
          todayTaskPoints: admin.firestore.FieldValue.increment(pts),
          weekTaskPoints: admin.firestore.FieldValue.increment(pts),
        },
        { merge: true }
      );
    }

    // Update global prize pool & house profit ledger
    tx.set(
      poolRef,
      {
        balance: availablePool,
        totalTurnover: admin.firestore.FieldValue.increment(totalSpend),
        totalPaidToPlayers: admin.firestore.FieldValue.increment(totalWonCoins),
        totalPaidToHosts: admin.firestore.FieldValue.increment(totalHostPoints),
        totalHouseProfit: admin.firestore.FieldValue.increment(houseProfit),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

    // Record room event & seatGifts
    const eventDoc = {
      type: "gift",
      burstId,
      senderId: senderUid,
      senderName,
      giftId,
      giftName,
      giftIcon,
      multiplier: comboCount,
      seats: targetSeats,
      totalCost: totalSpend,
      pointsAwarded: totalHostPoints,
      isLucky: true,
      wonCoins: totalWonCoins,
      luckyMultiplier: highestMult,
      ts: Date.now(),
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    };

    tx.set(roomRef.collection("events").doc(burstId), eventDoc);
    tx.set(roomRef, { lastGiftBurst: eventDoc }, { merge: true });
    if (Object.keys(seatGiftIncrements).length > 0) {
      tx.update(roomRef, seatGiftIncrements);
    }

    resultPayload = {
      ok: true,
      burstId,
      totalSpend,
      wonCoins: totalWonCoins,
      luckyMultiplier: highestMult,
      newBalance: newCoinsBalance,
      playWinSound: totalWonCoins >= config.minWinSoundThreshold,
    };
  });

  return resultPayload;
});

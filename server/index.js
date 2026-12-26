const express = require('express');
const cors = require('cors');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const fbApp = require('firebase-admin/app');
const fbFs = require('firebase-admin/firestore');
const FV = fbFs.FieldValue;
const { RtcTokenBuilder, RtcRole } = require('agora-token');

const app = express();
app.use(cors());
app.use(express.json({ limit: '15mb' }));

function pick(a, b, c, d) {
  const arr = [a, b, c, d];
  for (let i = 0; i < arr.length; i++) {
    if (arr[i] !== undefined && arr[i] !== null && arr[i] !== '') return arr[i];
  }
  return '';
}

let db = null;
try {
  const ps = ['/etc/secrets/serviceAccountKey.json', path.join(process.cwd(), 'serviceAccountKey.json')];
  for (let i = 0; i < ps.length; i++) {
    if (fs.existsSync(ps[i])) {
      const sa = JSON.parse(fs.readFileSync(ps[i], 'utf8'));
      if (fbApp.getApps().length === 0) fbApp.initializeApp({ credential: fbApp.cert(sa) });
      db = fbFs.getFirestore();
      console.log('Firebase Admin initialized successfully.');
      break;
    }
  }
} catch (e) {
  console.error('Firebase init error:', e.message);
}

const APP_ID = pick(process.env.AGORA_APP_ID, process.env.AGORAApp_ID);
const APP_CERT = pick(process.env.AGORA_APP_CERTIFICATE, process.env.AGORAApp_Certificate);
const PAY_ID = pick(process.env.BINANCE_PAY_ID, '1059643208');
const mem = new Map();

// ============================================================================
// SERVER-AUTHORITATIVE DRAGON VS TIGER ENGINE (30s LIVE MULTIPLAYER CYCLE)
// ============================================================================
const DT_BET_MS = 20000;
const DT_REVEAL_MS = 5000;
const DT_SETTLE_MS = 5000;
let dtInterval = null;
let dtLastActivity = Date.now();
let dtBusy = false;
let dtState = {
  roundId: '',
  roundNumber: 0,
  phase: 'BETTING',
  roundStartTime: 0,
  roundEndTime: 0,
  revealEndTime: 0,
  nextRoundTime: 0,
  pot: { dragon: 0, tie: 0, tiger: 0 },
  totalPot: 0,
  dragonCard: null,
  tigerCard: null,
  winner: null,
  topWinners: [],
  history: []
};

function drawTwoCards() {
  const suits = ['S', 'H', 'D', 'C'];
  const deck = [];
  for (let s = 0; s < suits.length; s++) {
    for (let r = 1; r <= 13; r++) {
      deck.push({ rank: r, suit: suits[s] });
    }
  }
  for (let i = deck.length - 1; i > 0; i--) {
    const j = crypto.randomInt(0, i + 1);
    const tmp = deck[i];
    deck[i] = deck[j];
    deck[j] = tmp;
  }
  return { dragonCard: deck[0], tigerCard: deck[1] };
}

async function syncDtStateToFirestore() {
  if (!db) return;
  try {
    await db.collection('games').doc('dragon_tiger').set({
      roundId: dtState.roundId,
      roundNumber: dtState.roundNumber,
      phase: dtState.phase,
      roundStartTime: dtState.roundStartTime,
      roundEndTime: dtState.roundEndTime,
      revealEndTime: dtState.revealEndTime,
      nextRoundTime: dtState.nextRoundTime,
      pot: dtState.pot,
      totalPot: dtState.totalPot,
      dragonCard: dtState.dragonCard,
      tigerCard: dtState.tigerCard,
      winner: dtState.winner,
      topWinners: dtState.topWinners,
      history: dtState.history,
      serverNow: Date.now()
    }, { merge: true });
  } catch (e) {
    console.error('DT sync error:', e.message);
  }
}

async function startNewDtRound() {
  const now = Date.now();
  const nextNum = dtState.roundNumber + 1;
  const roundId = 'dt_' + now + '_' + nextNum;
  dtState = {
    roundId,
    roundNumber: nextNum,
    phase: 'BETTING',
    roundStartTime: now,
    roundEndTime: now + DT_BET_MS,
    revealEndTime: now + DT_BET_MS + DT_REVEAL_MS,
    nextRoundTime: now + DT_BET_MS + DT_REVEAL_MS + DT_SETTLE_MS,
    pot: { dragon: 0, tie: 0, tiger: 0 },
    totalPot: 0,
    dragonCard: null,
    tigerCard: null,
    winner: null,
    topWinners: [],
    history: dtState.history.slice(0, 20)
  };
  await syncDtStateToFirestore();
}

async function revealDtRound() {
  const { dragonCard, tigerCard } = drawTwoCards();
  let winner = 'tie';
  let shortCode = 'Tie';
  if (dragonCard.rank > tigerCard.rank) {
    winner = 'dragon';
    shortCode = 'D';
  } else if (tigerCard.rank > dragonCard.rank) {
    winner = 'tiger';
    shortCode = 'T';
  }
  dtState.phase = 'REVEALING';
  dtState.dragonCard = dragonCard;
  dtState.tigerCard = tigerCard;
  dtState.winner = winner;
  dtState.history = [shortCode].concat(dtState.history).slice(0, 20);
  await syncDtStateToFirestore();
}

async function settleDtRound() {
  dtState.phase = 'SETTLEMENT';
  const roundId = dtState.roundId;
  const winner = dtState.winner;
  const winnersList = [];
  let totalRoundBets = dtState.totalPot;
  let totalRoundPayouts = 0;

  if (db && roundId) {
    try {
      const betsSnap = await db.collection('games').doc('dragon_tiger')
        .collection('rounds').doc(roundId).collection('bets').get();
      for (const betDoc of betsSnap.docs) {
        const uid = betDoc.id;
        let paidAmount = 0;
        let bData = betDoc.data();
        await db.runTransaction(async (t) => {
          const freshBet = await t.get(betDoc.ref);
          if (!freshBet.exists) return;
          const d = freshBet.data();
          if (d.paid === true) return;
          const dBet = Number(pick(d.dragon, 0));
          const tBet = Number(pick(d.tiger, 0));
          const tieBet = Number(pick(d.tie, 0));
          let payout = 0;
          if (winner === 'dragon') payout = dBet * 2;
          else if (winner === 'tiger') payout = tBet * 2;
          else if (winner === 'tie') payout = tieBet * 22;

          t.update(betDoc.ref, {
            paid: true,
            wonAmount: payout,
            winnerSide: winner,
            settledAt: Date.now()
          });
          if (payout > 0) {
            const userRef = db.collection('users').doc(uid);
            t.set(userRef, { coins: FV.increment(payout) }, { merge: true });
          }
          paidAmount = payout;
        });

        if (paidAmount > 0) {
          totalRoundPayouts += paidAmount;
          winnersList.push({
            uid,
            name: String(pick(bData.userName, 'Player')),
            numericId: Number(pick(bData.numericId, 0)),
            wonAmount: paidAmount
          });
          if (paidAmount >= 10000 && bData.roomId) {
            db.collection('rooms').doc(String(bData.roomId)).collection('messages').add({
              sender: 'Dragon vs Tiger',
              senderUid: 'system_dt',
              message: String(pick(bData.userName, 'VIP')) + ' won ' + paidAmount + ' coins in Dragon vs Tiger!',
              isSystem: true,
              ts: Date.now()
            }).catch(() => {});
          }
        }
      }
      winnersList.sort((a, b) => b.wonAmount - a.wonAmount);
      dtState.topWinners = winnersList.slice(0, 3);
      const netProfit = totalRoundBets - totalRoundPayouts;
      await db.collection('games').doc('dragon_tiger_stats').set({
        totalRounds: FV.increment(1),
        totalBets: FV.increment(totalRoundBets),
        totalPayouts: FV.increment(totalRoundPayouts),
        netProfit: FV.increment(netProfit),
        updatedAt: Date.now()
      }, { merge: true });
    } catch (e) {
      console.error('DT settle error:', e.message);
    }
  }
  await syncDtStateToFirestore();
}

async function dtTick() {
  if (dtBusy) return;
  if (!db) return;
  dtBusy = true;
  try {
    const now = Date.now();
    if (!dtState.roundId) {
      const existing = await db.collection('games').doc('dragon_tiger').get();
      if (existing.exists) {
        const d = existing.data();
        dtState.roundNumber = Number(pick(d.roundNumber, 0));
        dtState.history = Array.isArray(d.history) ? d.history.slice(0, 20) : [];
      }
      await startNewDtRound();
      return;
    }
    if (dtState.phase === 'BETTING' && dtState.totalPot === 0 && (now - dtLastActivity > 180000)) {
      clearInterval(dtInterval);
      dtInterval = null;
      return;
    }
    if (dtState.phase === 'BETTING' && now >= dtState.roundEndTime) {
      await revealDtRound();
    } else if (dtState.phase === 'REVEALING' && now >= dtState.revealEndTime) {
      await settleDtRound();
    } else if (dtState.phase === 'SETTLEMENT' && now >= dtState.nextRoundTime) {
      await startNewDtRound();
    }
  } catch (e) {
    console.error('DT tick error:', e.message);
  } finally {
    dtBusy = false;
  }
}

function ensureDtLoopRunning() {
  dtLastActivity = Date.now();
  if (!db) return;
  if (!dtInterval) {
    dtTick();
    dtInterval = setInterval(dtTick, 1000);
  }
}

// ============================================================================
// ADMIN DASHBOARD HTML (Loaded from admin.html if present)
// ============================================================================
function getAdminHtml() {
  const candidates = [
    path.join(process.cwd(), 'admin.html'),
    path.join(process.cwd(), 'public', 'admin.html'),
    path.join(__dirname, 'admin.html')
  ];
  for (let i = 0; i < candidates.length; i++) {
    try {
      if (fs.existsSync(candidates[i])) {
        return fs.readFileSync(candidates[i], 'utf8');
      }
    } catch (_) {}
  }
  return '<!DOCTYPE html><html><body style="font-family:sans-serif;padding:24px"><h2>admin.html not found</h2><p>Please upload <b>admin.html</b> to <b>Voice-app/server/</b> and redeploy.</p></body></html>';
}

app.get('/', (req, res) => res.json({
  status: 'NILE Live Server Running',
  firebaseConnected: Boolean(db),
  adminDashboard: '/admin'
}));

app.get('/admin', (req, res) => {
  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.setHeader('Cache-Control', 'no-store, no-cache, must-revalidate, proxy-revalidate');
  res.send(getAdminHtml());
});

// ============================================================================
// DRAGON VS TIGER API ENDPOINTS
// ============================================================================
app.all(['/api/game/dt/wake', '/api/game/dt/status'], async (req, res) => {
  ensureDtLoopRunning();
  res.json({ success: true, serverNow: Date.now(), state: dtState });
});

app.post('/api/game/dt/bet', async (req, res) => {
  if (!db) return res.status(503).json({ success: false, error: 'Database offline' });
  ensureDtLoopRunning();
  try {
    const b = pick(req.body, {});
    const uid = String(pick(b.uid, '')).trim();
    const side = String(pick(b.side, '')).toLowerCase().trim();
    const amount = parseInt(String(pick(b.amount, '0')), 10);
    const userName = String(pick(b.userName, 'Player'));
    const numericId = Number(pick(b.numericId, 0));
    const roomId = String(pick(b.roomId, ''));

    if (!uid) return res.status(400).json({ success: false, error: 'Missing user ID' });
    if (['dragon', 'tiger', 'tie'].indexOf(side) === -1) {
      return res.status(400).json({ success: false, error: 'Invalid bet side' });
    }
    if ((isNaN(amount) ? true : (amount < 100 ? true : amount > 500000))) {
      return res.status(400).json({ success: false, error: 'Invalid bet amount (100 - 500,000)' });
    }

    const now = Date.now();
    if ((dtState.phase !== 'BETTING' ? true : now >= (dtState.roundEndTime - 800))) {
      return res.status(400).json({ success: false, error: 'Betting closed for this round' });
    }

    const activeRoundId = dtState.roundId;
    const userRef = db.collection('users').doc(uid);
    const gameRef = db.collection('games').doc('dragon_tiger');
    const betRef = gameRef.collection('rounds').doc(activeRoundId).collection('bets').doc(uid);

    let updatedCoins = 0;
    let updatedMyBets = { dragon: 0, tie: 0, tiger: 0 };

    await db.runTransaction(async (t) => {
      const userSnap = await t.get(userRef);
      const betSnap = await t.get(betRef);
      if (!userSnap.exists) throw new Error('User wallet not found');
      const currentCoins = Number(pick(userSnap.data().coins, 0));
      if (currentCoins < amount) throw new Error('Insufficient coins balance');

      const prevBet = betSnap.exists ? betSnap.data() : {};
      updatedMyBets = {
        dragon: Number(pick(prevBet.dragon, 0)) + (side === 'dragon' ? amount : 0),
        tie: Number(pick(prevBet.tie, 0)) + (side === 'tie' ? amount : 0),
        tiger: Number(pick(prevBet.tiger, 0)) + (side === 'tiger' ? amount : 0)
      };
      updatedCoins = currentCoins - amount;

      t.update(userRef, { coins: FV.increment(-amount), wealthExp: FV.increment(amount) });
      t.set(betRef, {
        uid,
        userName,
        numericId,
        roomId,
        dragon: updatedMyBets.dragon,
        tie: updatedMyBets.tie,
        tiger: updatedMyBets.tiger,
        paid: false,
        updatedAt: now
      }, { merge: true });

      const potField = 'pot.' + side;
      t.update(gameRef, { [potField]: FV.increment(amount), totalPot: FV.increment(amount) });
    });

    dtState.pot[side] = (dtState.pot[side] ? dtState.pot[side] : 0) + amount;
    dtState.totalPot = (dtState.totalPot ? dtState.totalPot : 0) + amount;

    if (roomId) {
      db.collection('rooms').doc(roomId).get().then((rSnap) => {
        if (rSnap.exists && rSnap.data().hostUid) {
          const rebate = Math.floor(amount * 0.02);
          if (rebate > 0) {
            db.collection('users').doc(String(rSnap.data().hostUid)).set({
              points: FV.increment(rebate)
            }, { merge: true }).catch(() => {});
          }
        }
      }).catch(() => {});
    }

    res.json({
      success: true,
      roundId: activeRoundId,
      newCoins: updatedCoins,
      myBets: updatedMyBets,
      pot: dtState.pot
    });
  } catch (e) {
    res.status(400).json({ success: false, error: e.message });
  }
});

// ============================================================================
// AGORA RTC TOKEN ENDPOINTS
// ============================================================================
function tok(req, res) {
  try {
    const b = pick(req.body, {});
    const ch = pick(req.query.channelName, req.query.channel, req.params.channel, b.channelName);
    const chF = pick(ch, 'habesha_vip_room');
    const uid = parseInt(String(pick(req.query.uid, req.params.uid, b.uid, '0')), 10);
    const rl = String(pick(req.query.role, req.params.role, b.role, 'publisher')).toLowerCase();
    const role = ['audience', 'subscriber', '2'].indexOf(rl) !== -1 ? RtcRole.SUBSCRIBER : RtcRole.PUBLISHER;
    const ts = Math.floor(Date.now() / 1000) + 86400;
    const token = RtcTokenBuilder.buildTokenWithUid(APP_ID, APP_CERT, chF, uid, role, ts, ts);
    res.json({ token, rtcToken: token, channelName: chF, uid });
  } catch (e) {
    res.status(500).json({ error: e.message });
  }
}

app.get(['/token', '/rtcToken', '/getToken', '/rtc/:channel/:role/:tokentype/:uid'], tok);
app.post(['/token', '/rtcToken', '/getToken'], tok);

// ============================================================================
// BINANCE PAY & ADMIN ENDPOINTS
// ============================================================================
app.post(['/create-order', '/api/create-order', '/binance/create-order', '/api/binance/create-order'], async (req, res) => {
  try {
    const b = pick(req.body, {});
    const numId = pick(b.numericId, b.userNumericId, '100000');
    const orderRef = 'BNB_' + numId + '_' + Date.now();
    const od = {
      orderRef,
      uid: pick(b.userUid, b.uid),
      numericId: String(numId),
      coins: parseInt(String(pick(b.coins, '0')), 10),
      usdAmount: parseFloat(String(pick(b.usdAmount, b.amount, '0'))),
      binancePayId: PAY_ID,
      status: 'PENDING',
      createdAt: new Date().toISOString()
    };
    mem.set(orderRef, od);
    if (db) {
      await db.collection('binance_orders').doc(orderRef).set(
        Object.assign({}, od, { timestamp: FV.serverTimestamp() })
      );
    }
    res.json({ success: true, orderRef, binancePayId: PAY_ID, status: 'PENDING' });
  } catch (e) {
    res.status(500).json({ success: false, error: e.message });
  }
});

app.post(['/verify-payment', '/api/verify-payment', '/binance/verify', '/api/binance/verify', '/verify-order', '/api/verify-order'], async (req, res) => {
  try {
    const ref = pick(pick(req.body, {}).orderRef);
    let od = mem.get(ref);
    if (db && ref) {
      const s = await db.collection('binance_orders').doc(ref).get();
      if (s.exists) od = s.data();
    }
    if (!od) return res.status(404).json({ success: false, message: 'Order not found.' });
    if (['PAID', 'APPROVED'].indexOf(od.status) !== -1) {
      return res.json({ success: true, verified: true, coinsAdded: od.coins });
    }
    res.status(400).json({ success: false, verified: false, message: 'Pending confirmation.' });
  } catch (e) {
    res.status(500).json({ success: false, message: e.message });
  }
});

const SEVEN_DAYS_MS = 7 * 24 * 60 * 60 * 1000;

app.get('/api/admin/overview', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const [uS, bS, sS, wS, aS, dtStatsSnap, trS, exS, rmS, gmS] = await Promise.all([
      db.collection('users').limit(200).get(),
      db.collection('binance_orders').limit(100).get(),
      db.collection('coin_recharges').limit(100).get(),
      db.collection('withdraw_requests').limit(100).get(),
      db.collection('agencies').limit(100).get(),
      db.collection('games').doc('dragon_tiger_stats').get(),
      db.collection('coin_transfers').limit(50).get().catch(() => ({ forEach: () => {} })),
      db.collection('point_exchanges').limit(50).get().catch(() => ({ forEach: () => {} })),
      db.collection('rooms').limit(50).get().catch(() => ({ forEach: () => {} })),
      db.collection('game_square_winners').limit(50).get().catch(() => ({ forEach: () => {} }))
    ]);

    let rev = 0, coins = 0, pts = 0;
    const users = [], userOrders = [], sellerOrders = [], withdrawals = [], agencies = [], activities = [];
    const nowMs = Date.now();
    const decayBatch = [];

    uS.forEach(doc => {
      const d = doc.data();
      // Auto-decay Still Need by 1 step per 7 days of inactivity
      let sn = Number(pick(d.stillNeed, 0));
      const lastActiveMs = Number(pick(d.lastStillNeedWorkAt, d.lastWorkAt, d.updatedAtMs, 0));
      if (sn > 0 && lastActiveMs > 0 && (nowMs - lastActiveMs) >= SEVEN_DAYS_MS) {
        const steps = Math.floor((nowMs - lastActiveMs) / SEVEN_DAYS_MS);
        const newSn = Math.max(0, sn - steps);
        const newLastActive = lastActiveMs + (steps * SEVEN_DAYS_MS);
        if (newSn !== sn) {
          d.stillNeed = newSn;
          d.lastStillNeedWorkAt = newLastActive;
          decayBatch.push({ ref: doc.ref, stillNeed: newSn, lastStillNeedWorkAt: newLastActive });
        }
      }
      coins += Number(pick(d.coins, 0));
      pts += Number(pick(d.points, 0));
      users.push(Object.assign({ uid: doc.id }, d));
    });

    if (decayBatch.length > 0) {
      Promise.all(
        decayBatch.map(item =>
          item.ref.set({ stillNeed: item.stillNeed, lastStillNeedWorkAt: item.lastStillNeedWorkAt }, { merge: true })
        )
      ).catch(() => {});
    }

    bS.forEach(doc => {
      const d = doc.data();
      if (['PAID', 'APPROVED'].indexOf(d.status) !== -1) rev += Number(pick(d.usdAmount, 0));
      userOrders.push(Object.assign({ id: doc.id }, d));
      activities.push({
        cat: 'ORDER',
        actor: String(pick(d.numericId, d.uid, 'User')),
        target: String(pick(d.orderRef, doc.id)),
        val: '+' + Number(pick(d.coins, 0)) + ' coins ($' + Number(pick(d.usdAmount, 0)) + ')',
        status: String(pick(d.status, 'PENDING')),
        time: String(pick(d.createdAt, ''))
      });
    });

    sS.forEach(doc => {
      const d = doc.data();
      if (['PAID', 'APPROVED'].indexOf(d.status) !== -1) rev += Number(pick(d.usdAmount, 0));
      sellerOrders.push(Object.assign({ id: doc.id }, d));
      activities.push({
        cat: 'ORDER',
        actor: String(pick(d.sellerName, d.numericId, 'Seller')),
        target: String(pick(d.orderRef, doc.id)),
        val: '+' + Number(pick(d.coins, 0)) + ' coins ($' + Number(pick(d.usdAmount, 0)) + ')',
        status: String(pick(d.status, 'PENDING')),
        time: String(pick(d.createdAt, ''))
      });
    });

    wS.forEach(doc => {
      const d = doc.data();
      withdrawals.push(Object.assign({ id: doc.id }, d));
      activities.push({
        cat: 'WITHDRAW',
        actor: String(pick(d.userName, d.userUid, 'Host')),
        target: String(pick(d.method, '-')) + ' ' + String(pick(d.account, '')),
        val: Number(pick(d.points, 0)) + ' pts ($' + Number(pick(d.usdAmount, 0)) + ')',
        status: String(pick(d.status, 'PENDING')),
        time: String(pick(d.createdAt, ''))
      });
    });

    aS.forEach(doc => agencies.push(Object.assign({ id: doc.id }, doc.data())));

    trS.forEach(doc => {
      const d = doc.data();
      activities.push({
        cat: 'TRANSFER',
        actor: String(pick(d.fromName, d.fromNumericId, d.senderUid, 'Sender')),
        target: String(pick(d.toName, d.toNumericId, d.receiverUid, 'Receiver')),
        val: Number(pick(d.coins, d.amount, 0)) + ' coins',
        status: String(pick(d.status, 'DONE')),
        time: String(pick(d.createdAt, ''))
      });
    });

    exS.forEach(doc => {
      const d = doc.data();
      activities.push({
        cat: 'EXCHANGE',
        actor: String(pick(d.userName, d.numericId, d.uid, 'User')),
        target: 'Points -> Coins',
        val: Number(pick(d.points, 0)) + ' pts -> ' + Number(pick(d.coins, 0)) + ' coins',
        status: String(pick(d.status, 'DONE')),
        time: String(pick(d.createdAt, ''))
      });
    });

    rmS.forEach(doc => {
      const d = doc.data();
      const seatsArr = Array.isArray(d.seats) ? d.seats.filter(Boolean).length : 0;
      activities.push({
        cat: 'ROOM',
        actor: String(pick(d.roomName, d.roomTitle, doc.id)),
        target: 'Host: ' + String(pick(d.hostName, d.hostUid, '-')),
        val: seatsArr + ' seated',
        status: d.isPkActive ? 'PK ACTIVE' : 'LIVE',
        time: String(pick(d.updatedAt, ''))
      });
    });

    gmS.forEach(doc => {
      const d = doc.data();
      activities.push({
        cat: 'GAME',
        actor: String(pick(d.userName, d.numericId, 'Player')),
        target: String(pick(d.game, 'Game')),
        val: '+' + Number(pick(d.wonAmount, d.coins, 0)) + ' coins',
        status: 'WON',
        time: String(pick(d.createdAt, ''))
      });
    });

    activities.sort((a, b) => String(b.time).localeCompare(String(a.time)));
    const dtNetProfit = dtStatsSnap.exists ? Number(pick(dtStatsSnap.data().netProfit, 0)) : 0;

    res.json({
      stats: {
        totalRevenueUsd: rev,
        totalUserCoins: coins,
        totalUnpaidPoints: pts,
        totalUsers: users.length,
        totalAgencies: agencies.length,
        dtNetProfit,
        totalActivities: activities.length
      },
      userOrders,
      sellerOrders,
      withdrawals,
      users,
      agencies,
      activities
    });
  } catch (e) {
    res.status(500).json({ error: e.message });
  }
});

app.post('/api/admin/reset-all', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const cols = ['users', 'agencies', 'binance_orders', 'coin_recharges', 'withdraw_requests'];
    const snaps = await Promise.all(cols.map(c => db.collection(c).get()));
    const refs = [];
    snaps.forEach(s => s.forEach(doc => refs.push(doc.ref)));
    for (let i = 0; i < refs.length; i += 400) {
      const b = db.batch();
      refs.slice(i, i + 400).forEach(r => b.delete(r));
      await b.commit();
    }
    mem.clear();
    res.json({ success: true });
  } catch (e) {
    res.status(500).json({ error: e.message });
  }
});

app.post('/api/admin/user-order', async (req, res) => {
  const { orderRef, action } = pick(req.body, {});
  const ref = db.collection('binance_orders').doc(orderRef);
  const od = (await ref.get()).data();
  if (action === 'APPROVE') {
    let uid = pick(od.uid);
    if (!uid && od.numericId) {
      const q = await db.collection('users').where('numericId', '==', Number(od.numericId)).limit(1).get();
      if (!q.empty) uid = q.docs[0].id;
    }
    const b = db.batch();
    b.update(ref, { status: 'PAID' });
    if (uid) b.set(db.collection('users').doc(uid), { coins: FV.increment(Number(pick(od.coins, 0))) }, { merge: true });
    await b.commit();
  } else {
    await ref.update({ status: 'REJECTED' });
  }
  res.json({ success: true });
});

app.post('/api/admin/seller-order', async (req, res) => {
  const { orderRef, action } = pick(req.body, {});
  const ref = db.collection('coin_recharges').doc(orderRef);
  const od = (await ref.get()).data();
  if (action === 'APPROVE') {
    const b = db.batch();
    b.update(ref, { status: 'PAID' });
    if (od.uid) b.set(db.collection('users').doc(od.uid), { coins: FV.increment(Number(pick(od.coins, 0))) }, { merge: true });
    await b.commit();
  } else {
    await ref.update({ status: 'REJECTED' });
  }
  res.json({ success: true });
});

app.post('/api/admin/withdrawal', async (req, res) => {
  const { requestId, action } = pick(req.body, {});
  const ref = db.collection('withdraw_requests').doc(requestId);
  const wd = (await ref.get()).data();
  if (action === 'PAID') {
    await ref.update({ status: 'PAID' });
  } else {
    const b = db.batch();
    b.update(ref, { status: 'REJECTED' });
    const uid = pick(wd.userUid, wd.uid);
    if (uid) b.update(db.collection('users').doc(uid), { points: FV.increment(Number(pick(wd.points, 0))) });
    await b.commit();
  }
  res.json({ success: true });
});

app.post('/api/admin/user-control', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const b = pick(req.body, {});
    const ref = db.collection('users').doc(String(b.uid));
    const snap = await ref.get();
    const d = snap.exists ? snap.data() : {};
    const up = { updatedAtMs: Date.now() };

    if (b.resetAll === true) {
      up.coins = 0;
      up.points = 0;
      up.stillNeed = 0;
      up.lastStillNeedWorkAt = Date.now();
      up.dailyGiftSent = 0;
      up.dailyTaskProgress = 0;
      up.agentLevel = 0;
      up.sellerLevelNum = 0;
      up.isAgent = false;
      up.isCoinSeller = false;
      up.sellerLevel = 'None';
      up.agencyCommissionPoints = 0;
      up.combinedAgencyPoints = 0;
      up.commission = 0;
    } else {
      // Exact override for coins (0 or any number)
      if (typeof b.setCoins === 'number' && !isNaN(b.setCoins)) {
        up.coins = Math.max(0, Math.floor(b.setCoins));
      } else if (typeof b.addCoins === 'number' && !isNaN(b.addCoins)) {
        up.coins = Math.max(0, Number(pick(d.coins, 0)) + Math.floor(b.addCoins));
      } else if (typeof b.coins === 'number' && !isNaN(b.coins)) {
        up.coins = Math.max(0, Math.floor(b.coins));
      }

      // Exact override for points (0 or any number)
      if (typeof b.setPoints === 'number' && !isNaN(b.setPoints)) {
        up.points = Math.max(0, Math.floor(b.setPoints));
      } else if (typeof b.addPoints === 'number' && !isNaN(b.addPoints)) {
        up.points = Math.max(0, Number(pick(d.points, 0)) + Math.floor(b.addPoints));
      } else if (typeof b.points === 'number' && !isNaN(b.points)) {
        up.points = Math.max(0, Math.floor(b.points));
      }

      // Still Need exact override + reset 7-day inactivity timer
      if (typeof b.stillNeed === 'number' && !isNaN(b.stillNeed)) {
        up.stillNeed = Math.max(0, Math.floor(b.stillNeed));
        up.lastStillNeedWorkAt = Date.now();
      }

      // Daily Task / Task Center exact override
      if (typeof b.dailyGiftSent === 'number' && !isNaN(b.dailyGiftSent)) {
        up.dailyGiftSent = Math.max(0, Math.floor(b.dailyGiftSent));
      }
      if (typeof b.dailyTaskProgress === 'number' && !isNaN(b.dailyTaskProgress)) {
        up.dailyTaskProgress = Math.max(0, Math.floor(b.dailyTaskProgress));
      }

      // Commission exact override
      if (typeof b.agencyCommissionPoints === 'number' && !isNaN(b.agencyCommissionPoints)) {
        up.agencyCommissionPoints = Math.max(0, Math.floor(b.agencyCommissionPoints));
      }
      if (typeof b.commission === 'number' && !isNaN(b.commission)) {
        up.commission = Math.max(0, Math.floor(b.commission));
      }
      if (typeof b.combinedAgencyPoints === 'number' && !isNaN(b.combinedAgencyPoints)) {
        up.combinedAgencyPoints = Math.max(0, Math.floor(b.combinedAgencyPoints));
      }

      if (b.toggleFace) up.isFaceVerified = !d.isFaceVerified;
      if (b.toggleBan) up.isBanned = !d.isBanned;

      if (typeof b.hostLevel === 'number') {
        const hLv = Math.max(1, Math.floor(b.hostLevel));
        up.hostLevel = hLv;
        up.isHost = hLv > 1 ? true : Boolean(d.isHost);
      }

      if (typeof b.agentLevel === 'number') {
        const aLv = Math.max(0, Math.min(3, Math.floor(b.agentLevel)));
        up.agentLevel = aLv;
        up.sellerLevelNum = aLv;
        up.isAgent = aLv > 0;
        up.isCoinSeller = aLv > 0;
        if (aLv === 1) up.sellerLevel = 'Beginner Seller';
        else if (aLv === 2) up.sellerLevel = 'Standard Seller';
        else if (aLv >= 3) up.sellerLevel = 'Senior Seller';
        else up.sellerLevel = 'None';
      }
    }

    await ref.set(up, { merge: true });
    res.json({
      success: true,
      coins: up.coins !== undefined ? up.coins : Number(pick(d.coins, 0)),
      points: up.points !== undefined ? up.points : Number(pick(d.points, 0)),
      stillNeed: up.stillNeed !== undefined ? up.stillNeed : Number(pick(d.stillNeed, 0))
    });
  } catch (e) {
    res.status(500).json({ error: e.message });
  }
});

// ============================================================================
// COMPLETE AGENCY MANAGEMENT ENDPOINTS
// ============================================================================
async function findUserByNumericOrUid(numId, uid) {
  if (uid) {
    const uDoc = await db.collection('users').doc(String(uid).trim()).get();
    if (uDoc.exists) return { uid: uDoc.id, data: uDoc.data() };
  }
  const n = Number(numId);
  if (n > 0) {
    const q = await db.collection('users').where('numericId', '==', n).limit(1).get();
    if (!q.empty) return { uid: q.docs[0].id, data: q.docs[0].data() };
  }
  return null;
}

app.post('/api/admin/create-agency', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const { agencyId, agencyName, ownerNumericId, ownerUid, centerLevel } = pick(req.body, {});
    const cleanAid = String(pick(agencyId, '')).trim();
    if (!cleanAid) return res.status(400).json({ error: 'Agency ID is required' });

    const ownerUser = await findUserByNumericOrUid(ownerNumericId, ownerUid);
    const resolvedOwnerUid = ownerUser ? ownerUser.uid : String(pick(ownerUid, '')).trim();
    const resolvedOwnerNumId = ownerUser ? Number(pick(ownerUser.data.numericId, ownerNumericId, 0)) : Number(pick(ownerNumericId, 0));
    const resolvedOwnerName = ownerUser ? String(pick(ownerUser.data.name, ownerUser.data.nickname, 'Agent')) : 'Agent';
    const cLv = Math.max(1, Number(pick(centerLevel, 1)) || 1);

    const batch = db.batch();
    batch.set(db.collection('agencies').doc(cleanAid), {
      agencyId: cleanAid,
      name: String(pick(agencyName, resolvedOwnerName + ' Agency')).trim(),
      ownerUid: resolvedOwnerUid,
      ownerNumericId: resolvedOwnerNumId,
      ownerName: resolvedOwnerName,
      status: 'APPROVED',
      centerLevel: cLv,
      level: cLv,
      commissionRate: 0.15,
      totalHosts: 0,
      withdrawnCommissionPoints: 0,
      createdAt: FV.serverTimestamp()
    }, { merge: true });

    if (resolvedOwnerUid) {
      batch.set(db.collection('users').doc(resolvedOwnerUid), {
        isAgent: true,
        role: 'agent',
        ownedAgencyId: cleanAid
      }, { merge: true });
    }
    await batch.commit();
    res.json({ success: true });
  } catch (e) {
    res.status(500).json({ error: e.message });
  }
});

app.post('/api/admin/update-agency', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const b = pick(req.body, {});
    const cleanAid = String(pick(b.agencyId, '')).trim();
    if (!cleanAid) return res.status(400).json({ error: 'Agency ID is required' });

    const up = { updatedAt: FV.serverTimestamp() };
    if (typeof b.centerLevel === 'number') {
      const cLv = Math.max(1, Math.floor(b.centerLevel));
      up.centerLevel = cLv;
      up.level = cLv;
    }
    if (typeof b.bonusCommissionPoints === 'number' && !isNaN(b.bonusCommissionPoints)) {
      up.bonusCommissionPoints = Math.max(0, Math.floor(b.bonusCommissionPoints));
    }
    if (typeof b.combinedAgencyPoints === 'number' && !isNaN(b.combinedAgencyPoints)) {
      up.combinedAgencyPoints = Math.max(0, Math.floor(b.combinedAgencyPoints));
    }
    if (typeof b.totalHostPoints === 'number' && !isNaN(b.totalHostPoints)) {
      up.totalHostPoints = Math.max(0, Math.floor(b.totalHostPoints));
    }
    if (typeof b.withdrawnCommissionPoints === 'number' && !isNaN(b.withdrawnCommissionPoints)) {
      up.withdrawnCommissionPoints = Math.max(0, Math.floor(b.withdrawnCommissionPoints));
    }
    if (typeof b.creditedToUserPoints === 'number' && !isNaN(b.creditedToUserPoints)) {
      up.creditedToUserPoints = Math.max(0, Math.floor(b.creditedToUserPoints));
    }
    await db.collection('agencies').doc(cleanAid).set(up, { merge: true });
    res.json({ success: true });
  } catch (e) {
    res.status(500).json({ error: e.message });
  }
});

app.post('/api/admin/transfer-agency', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const { agencyId, newOwnerNumericId } = pick(req.body, {});
    const cleanAid = String(pick(agencyId, '')).trim();
    const newNum = Number(pick(newOwnerNumericId, 0));
    if (!cleanAid) return res.status(400).json({ error: 'Agency ID is required' });
    if ((!newNum ? true : isNaN(newNum))) return res.status(400).json({ error: 'Valid New Owner Numeric ID is required' });

    const agRef = db.collection('agencies').doc(cleanAid);
    const agSnap = await agRef.get();
    if (!agSnap.exists) return res.status(404).json({ error: 'Agency "' + cleanAid + '" not found' });

    const agData = agSnap.data();
    const newOwner = await findUserByNumericOrUid(newNum, '');
    if (!newOwner) return res.status(404).json({ error: 'No user found with ID ' + newNum });

    const oldOwnerUid = String(pick(agData.ownerUid, '')).trim();
    const newOwnerUid = newOwner.uid;
    const newOwnerName = String(pick(newOwner.data.name, newOwner.data.nickname, 'Agent'));

    const batch = db.batch();
    if (oldOwnerUid && oldOwnerUid !== newOwnerUid) {
      batch.set(db.collection('users').doc(oldOwnerUid), {
        isAgent: false,
        role: 'user',
        ownedAgencyId: FV.delete()
      }, { merge: true });
    }
    batch.set(db.collection('users').doc(newOwnerUid), {
      isAgent: true,
      role: 'agent',
      ownedAgencyId: cleanAid
    }, { merge: true });
    batch.set(agRef, {
      ownerUid: newOwnerUid,
      ownerNumericId: newNum,
      ownerName: newOwnerName,
      status: 'APPROVED',
      transferredAt: FV.serverTimestamp()
    }, { merge: true });

    await batch.commit();
    res.json({
      success: true,
      message: 'Agency "' + pick(agData.name, cleanAid) + '" transferred to ' + newOwnerName + ' (ID: ' + newNum + ')!'
    });
  } catch (e) {
    res.status(500).json({ error: e.message });
  }
});

app.post('/api/admin/respond-agency', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const { agencyId, approve } = pick(req.body, {});
    const cleanAid = String(pick(agencyId, '')).trim();
    const agRef = db.collection('agencies').doc(cleanAid);
    const agSnap = await agRef.get();
    if (!agSnap.exists) return res.status(404).json({ error: 'Agency not found' });

    const agData = agSnap.data();
    const ownerUser = await findUserByNumericOrUid(agData.ownerNumericId, agData.ownerUid);
    const batch = db.batch();
    if (approve) {
      batch.update(agRef, { status: 'APPROVED', approvedAt: FV.serverTimestamp() });
      if (ownerUser) {
        batch.set(db.collection('users').doc(ownerUser.uid), {
          isAgent: true,
          role: 'agent',
          ownedAgencyId: cleanAid
        }, { merge: true });
      }
    } else {
      batch.update(agRef, { status: 'REJECTED', rejectedAt: FV.serverTimestamp() });
    }
    await batch.commit();
    res.json({ success: true });
  } catch (e) {
    res.status(500).json({ error: e.message });
  }
});

app.post('/api/admin/remove-agency', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const { agencyId, ownerUid } = pick(req.body, {});
    const cleanAid = String(pick(agencyId, '')).trim();
    const batch = db.batch();
    let resolvedUid = String(pick(ownerUid, '')).trim();
    if (cleanAid) {
      const agRef = db.collection('agencies').doc(cleanAid);
      const agSnap = await agRef.get();
      if (agSnap.exists) {
        if (!resolvedUid) resolvedUid = String(pick(agSnap.data().ownerUid, '')).trim();
        batch.update(agRef, { status: 'SUSPENDED' });
      }
    }
    if (resolvedUid) {
      batch.set(db.collection('users').doc(resolvedUid), {
        isAgent: false,
        role: 'user',
        ownedAgencyId: FV.delete()
      }, { merge: true });
    }
    await batch.commit();
    res.json({ success: true });
  } catch (e) {
    res.status(500).json({ error: e.message });
  }
});

app.post('/api/admin/delete-agency', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const { agencyId } = pick(req.body, {});
    const cleanAid = String(pick(agencyId, '')).trim();
    const agRef = db.collection('agencies').doc(cleanAid);
    const agSnap = await agRef.get();
    const batch = db.batch();
    if (agSnap.exists) {
      const ownerUid = String(pick(agSnap.data().ownerUid, '')).trim();
      if (ownerUid) {
        batch.set(db.collection('users').doc(ownerUid), {
          isAgent: false,
          role: 'user',
          ownedAgencyId: FV.delete()
        }, { merge: true });
      }
      batch.delete(agRef);
    }
    await batch.commit();
    res.json({ success: true });
  } catch (e) {
    res.status(500).json({ error: e.message });
  }
});

app.post('/api/admin/delete-user', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const { uid } = pick(req.body, {});
    if (!uid) return res.status(400).json({ error: 'Missing UID' });
    await db.collection('users').doc(String(uid).trim()).delete();
    res.json({ success: true });
  } catch (e) {
    res.status(500).json({ error: e.message });
  }
});

app.listen(pick(process.env.PORT, 3000), () => {
  console.log('NILE Live Server running');
  ensureDtLoopRunning();
});

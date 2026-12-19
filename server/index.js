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
} catch (e) { console.error('Firebase init error:', e.message); }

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
  if (dtBusy) return; if (!db) return;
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
// ADMIN DASHBOARD HTML (Loaded from admin.html if present, or inline fallback)
// ============================================================================
const INLINE_HTML = [
  "<!DOCTYPE html>\n",
  "<html>\n",
  "<head>\n",
  "<meta charset=\"UTF-8\"/>\n",
  "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"/>\n",
  "<title>NILE Live Admin</title>\n",
  "<style>\n",
  "*{box-sizing:border-box;margin:0;padding:0;font-family:sans-serif}\n",
  "body{background:#F5EFEB;color:#1A1A1A;padding-bottom:36px}\n",
  ".top{background:#3E2723;color:#fff;padding:14px 18px;display:flex;justify-content:spa",
  "ce-between;align-items:center}\n",
  ".top h1{font-size:17px;color:#D49B42}\n",
  ".b{padding:6px 11px;border:none;border-radius:8px;font-weight:bold;cursor:pointer;fon",
  "t-size:11.5px;margin:2px 2px 2px 0}\n",
  ".g{background:#107C41;color:#fff}.r{background:#D32F2F;color:#fff}.d{background:#4A35",
  "28;color:#fff}.y{background:#D49B42;color:#1A1A1A}.bl{background:#1D4ED8;color:#fff}.",
  "pu{background:#6D28D9;color:#fff}\n",
  ".wrap{max-width:1060px;margin:16px auto;padding:0 12px}\n",
  ".grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(145px,1fr));gap:10px;",
  "margin-bottom:14px}\n",
  ".stat{background:#fff;padding:12px;border-radius:12px;border:1px solid #E2D6C5}\n",
  ".tabs{display:flex;gap:6px;overflow-x:auto;margin-bottom:12px}\n",
  ".tab{padding:8px 13px;border-radius:16px;background:#E8DFD8;font-weight:bold;font-siz",
  "e:12px;cursor:pointer;white-space:nowrap}\n",
  ".tab.on{background:#3E2723;color:#fff}\n",
  ".card{background:#fff;border-radius:14px;border:1px solid #E2D6C5;padding:14px;margin",
  "-bottom:14px;overflow-x:auto}\n",
  "table{width:100%;border-collapse:collapse;font-size:12px;margin-top:8px}\n",
  "th,td{text-align:left;padding:7px 5px;border-bottom:1px solid #EFE6DE;vertical-align:top}\n",
  ".row{display:flex;gap:8px;margin-top:8px;flex-wrap:wrap}\n",
  ".row input{padding:8px 10px;border-radius:8px;border:1px solid #DDD4C2;font-size:12.5",
  "px;flex:1;min-width:120px}\n",
  ".badge{display:inline-block;padding:2px 6px;border-radius:6px;font-size:10px;font-wei",
  "ght:bold;background:#E3F8F1;color:#107C41;margin-left:4px}\n",
  ".proof-img{max-width:96px;max-height:72px;border-radius:6px;border:1px solid #DDD4C2;",
  "cursor:pointer;display:block;margin-top:4px}\n",
  ".modal-bg{display:none;position:fixed;inset:0;background:rgba(0,0,0,0.72);z-index:99;",
  "justify-content:center;align-items:center;padding:16px}\n",
  ".modal-bg.open{display:flex}\n",
  ".modal-box{background:#fff;padding:16px;border-radius:14px;max-width:92vw;max-height:",
  "88vh;overflow:auto;text-align:center}\n",
  ".modal-box img{max-width:100%;max-height:74vh;border-radius:8px}\n",
  "</style>\n",
  "</head>\n",
  "<body>\n",
  "<div class=\"top\">\n",
  "  <h1>NILE Live Admin</h1>\n",
  "  <button class=\"b y\" id=\"btnRefresh\">Refresh</button>\n",
  "</div>\n",
  "<div class=\"wrap\">\n",
  "  <p id=\"msg\" style=\"color:#D32F2F;font-size:13px;font-weight:bold;margin-bottom:10px",
  "\"></p>\n",
  "  <div class=\"grid\">\n",

"    <div class=\"stat\"><small>Revenue</small><h3 style=\"color:#107C41\" id=\"s1\">$0</h3>",
  "</div>\n",
  "    <div class=\"stat\"><small>User Coins</small><h3 id=\"s2\">0</h3></div>\n",
  "    <div class=\"stat\"><small>Unpaid Pts</small><h3 style=\"color:#D49B42\" id=\"s3\">0</h",
  "3></div>\n",
  "    <div class=\"stat\"><small>Users/Agencies</small><h3 id=\"s4\">0 / 0</h3></div>\n",
  "  </div>\n",
  "  <div class=\"tabs\">\n",
  "    <div class=\"tab on\" data-tab=\"ord\">1. Orders</div>\n",
  "    <div class=\"tab\" data-tab=\"wdr\">2. Withdrawals</div>\n",
  "    <div class=\"tab\" data-tab=\"usr\">3. Users</div>\n",
  "    <div class=\"tab\" data-tab=\"agn\">4. Agencies</div>\n",
  "  </div>\n",
  "  <div id=\"p-ord\">\n",
  "    <div class=\"card\"><b>User Orders & Payment Proofs</b><table><thead><tr><th>Ref</t",
  "h><th>ID</th><th>Coins</th><th>USD</th><th>Proof / TxID</th><th>Status</th><th>Action",
  "</th></tr></thead><tbody id=\"tb1\"></tbody></table></div>\n",
  "    <div class=\"card\"><b>Seller Orders & Payment Proofs</b><table><thead><tr><th>Ref<",
  "/th><th>Seller</th><th>Method</th><th>Coins</th><th>USD</th><th>Proof / TxID</th><th>",
  "Status</th><th>Action</th></tr></thead><tbody id=\"tb2\"></tbody></table></div>\n",
  "  </div>\n",
  "  <div id=\"p-wdr\" style=\"display:none\">\n",
  "    <div class=\"card\"><b>Withdrawals</b><table><thead><tr><th>User</th><th>Method</th",
  "><th>Account</th><th>Pts</th><th>USD</th><th>Status</th><th>Action</th></tr></thead><",
  "tbody id=\"tb3\"></tbody></table></div>\n",
  "  </div>\n",
  "  <div id=\"p-usr\" style=\"display:none\">\n",
  "    <div class=\"card\"><b>Users & Hosts</b><div class=\"row\"><input id=\"qUsr\" placehold",
  "er=\"Search ID or Name...\"/></div><table><thead><tr><th>Name</th><th>ID</th><th>Coins<",
  "/th><th>Pts</th><th>Face</th><th>Status</th><th>Controls</th></tr></thead><tbody id=\"",
  "tb4\"></tbody></table></div>\n",
  "  </div>\n",
  "  <div id=\"p-agn\" style=\"display:none\">\n",
  "    <div class=\"card\" id=\"pend-card\" style=\"display:none;border:1.5px solid #D49B42\">\n",
  "      <b style=\"color:#B45309\">Pending Agency Requests (Approve / Reject)</b>\n",
  "      <table>\n",
  "        <thead><tr><th>ID</th><th>Agency Name</th><th>Owner</th><th>Phone / Country</",
  "th><th>Action</th></tr></thead>\n",
  "        <tbody id=\"tb-pend\"></tbody>\n",
  "      </table>\n",
  "    </div>\n",
  "    <div class=\"card\"><b>Create Agency</b><div class=\"row\"><input id=\"aId\" placeholde",
  "r=\"Agency ID\"/><input id=\"aName\" placeholder=\"Name\"/><input id=\"aOwn\" type=\"number\" p",
  "laceholder=\"Owner ID\"/><button class=\"b g\" id=\"btnMkAgn\">Create</button></div></div>\n",
  "    <div class=\"card\" style=\"border:1.5px solid #6D28D9\">\n",
  "      <b style=\"color:#6D28D9\">Transfer Agency Ownership</b>\n",
  "      <div class=\"row\">\n",
  "        <input id=\"tAgnId\" placeholder=\"Agency ID (e.g. 100086)\"/>\n",
  "        <input id=\"tNewOwn\" type=\"number\" placeholder=\"New Owner Numeric ID\"/>\n",
  "        <button class=\"b pu\" id=\"btnXferForm\">Transfer Agency</button>\n",
  "      </div>\n",
  "    </div>\n",
  "    <div class=\"card\"><b>Active Agencies</b><table><thead><tr><th>ID</th><th>Name</th",
  "><th>Owner</th><th>Hosts</th><th>Withdrawn</th><th>Action</th></tr></thead><tbody id=",
  "\"tb5\"></tbody></table></div>\n",
  "  </div>\n",
  "</div>\n",
  "\n",
  "<div id=\"imgModal\" class=\"modal-bg\">\n",
  "  <div class=\"modal-box\" id=\"modalBox\">\n",
  "    <img id=\"modalImg\" src=\"\" alt=\"Payment Proof\"/>\n",
  "    <div style=\"margin-top:10px\"><button class=\"b d\" id=\"btnCloseModal\">Close</button",
  "></div>\n",
  "  </div>\n",
  "</div>\n",
  "\n",
  "<script>\n",
  "var DATA={userOrders:[],sellerOrders:[],withdrawals:[],users:[],agencies:[]};\n",

"function sv(v,d){if(v===undefined)return d;if(v===null)return d;if(v===\"\")return d;re",
  "turn String(v);}\n",
  "function nv(v){var n=Number(sv(v,\"0\"));if(isNaN(n))return 0;return n;}\n",
  "function g(id){return document.getElementById(id);}\n",
  "function esc(s){return sv(s,\"\").replace(/&/g,\"&amp;\").replace(/\"/g,\"&quot;\").replace(",
  "/</g,\"&lt;\").replace(/>/g,\"&gt;\");}\n",
  "\n",
  "function openImgModal(src){if(!src)return;g(\"modalImg\").src=src;g(\"imgModal\").classLi",
  "st.add(\"open\");}\n",
  "function closeImgModal(){g(\"imgModal\").classList.remove(\"open\");g(\"modalImg\").src=\"\";}\n",
  "\n",
  "var tabEls=document.querySelectorAll(\".tab\");\n",
  "for(var ti=0;ti<tabEls.length;ti++){\n",
  "  tabEls[ti].addEventListener(\"click\",function(){\n",
  "    for(var i=0;i<tabEls.length;i++){tabEls[i].classList.remove(\"on\");}\n",
  "    this.classList.add(\"on\");\n",
  "    var id=this.getAttribute(\"data-tab\");\n",
  "    var ps=[\"ord\",\"wdr\",\"usr\",\"agn\"];\n",
  "    for(var j=0;j<ps.length;j++){g(\"p-\"+ps[j]).style.display=\"none\";}\n",
  "    g(\"p-\"+id).style.display=\"block\";\n",
  "  });\n",
  "}\n",
  "\n",
  "g(\"btnRefresh\").addEventListener(\"click\",loadAll);\n",
  "g(\"qUsr\").addEventListener(\"input\",drawUsers);\n",
  "g(\"btnMkAgn\").addEventListener(\"click\",mkAgn);\n",
  "g(\"btnXferForm\").addEventListener(\"click\",xferAgnForm);\n",
  "g(\"imgModal\").addEventListener(\"click\",closeImgModal);\n",
  "g(\"modalBox\").addEventListener(\"click\",function(e){e.stopPropagation();});\n",
  "g(\"btnCloseModal\").addEventListener(\"click\",closeImgModal);\n",
  "\n",
  "document.addEventListener(\"click\",function(e){\n",
  "  var el=e.target;\n",
  "  if(el.classList.contains(\"proof-img\")){\n",
  "    openImgModal(el.getAttribute(\"src\"));\n",
  "    return;\n",
  "  }\n",
  "  var fn=el.getAttribute(\"data-fn\");\n",
  "  if(!fn)return;\n",
  "  var a1=sv(el.getAttribute(\"data-a1\"),\"\");\n",
  "  var a2=sv(el.getAttribute(\"data-a2\"),\"\");\n",
  "  var a3=sv(el.getAttribute(\"data-a3\"),\"\");\n",
  "  if(fn===\"act\")act(a1,a2,a3);\n",
  "  else if(fn===\"wdr\")wdr(a1,a2);\n",
  "  else if(fn===\"addC\")addC(a1);\n",
  "  else if(fn===\"face\")ctl(a1,{toggleFace:true});\n",
  "  else if(fn===\"ban\")ctl(a1,{toggleBan:true});\n",
  "  else if(fn===\"makeAgn\")makeUsrAgn(a1,a2,a3);\n",
  "  else if(fn===\"remUsrAgn\")remUsrAgn(a1,a2,a3);\n",
  "  else if(fn===\"delUsr\")delUsr(a1,a2);\n",
  "  else if(fn===\"respAgn\")respAgn(a1,a2===\"1\");\n",
  "  else if(fn===\"xferAgn\")xferAgnBtn(a1,a2,a3);\n",
  "  else if(fn===\"remAgn\")remAgn(a1,a2);\n",
  "  else if(fn===\"delAgn\")delAgn(a1);\n",
  "});\n",
  "\n",
  "async function loadAll(){\n",
  "  var m=g(\"msg\");m.innerText=\"Loading data...\";\n",
  "  try{\n",
  "    var r=await fetch(\"/api/admin/overview\");var d=await r.json();\n",
  "    if(!r.ok){m.innerText=sv(d.error,\"Load failed\");return;}\n",
  "    m.innerText=\"\";DATA=d;\n",
  "    g(\"s1\").innerText=\"$\"+nv(d.stats.totalRevenueUsd);g(\"s2\").innerText=nv(d.stats.to",
  "talUserCoins);\n",
  "    g(\"s3\").innerText=nv(d.stats.totalUnpaidPoints);g(\"s4\").innerText=nv(d.stats.tota",
  "lUsers)+\" / \"+nv(d.stats.totalAgencies);\n",
  "    drawAll();\n",
  "  }catch(e){m.innerText=\"Error: \"+e.message;}\n",
  "}\n",
  "\n",
  "function renderProofCell(o){\n",
  "  var tx=esc(sv(o.binanceTxId,sv(o.transactionId,\"-\")));\n",
  "  var shot=sv(o.proofScreenshot,sv(o.screenshotUrl,\"\"));\n",
  "  var html=\"<div><small>Tx: \"+tx+\"</small></div>\";\n",
  "  if((shot.indexOf(\"data:image\")===0?true:shot.indexOf(\"http\")===0)){\n",
  "    html+=\"<img class=\\\"proof-img\\\" src=\\\"\"+esc(shot)+\"\\\"/>\";\n",
  "  }\n",
  "  return html;\n",

"}\n",
  "\n",
  "function drawAll(){\n",
  "  g(\"tb1\").innerHTML=DATA.userOrders.map(function(o){\n",
  "    var st=sv(o.status,\"PENDING\").toUpperCase();\n",
  "    var ref=esc(sv(o.orderRef,\"\"));\n",
  "    var a=\"-\";\n",
  "    if((st===\"PENDING\"?true:st===\"PROOF_SUBMITTED\")){\n",
  "      a=\"<button class=\\\"b g\\\" data-fn=\\\"act\\\" data-a1=\\\"/api/admin/user-order\\\" data",
  "-a2=\\\"\"+ref+\"\\\" data-a3=\\\"APPROVE\\\">Approve</button> <button class=\\\"b r\\\" data-fn=\\\"",
  "act\\\" data-a1=\\\"/api/admin/user-order\\\" data-a2=\\\"\"+ref+\"\\\" data-a3=\\\"REJECT\\\">Reject",
  "</button>\";\n",
  "    }\n",
  "    return \"<tr><td>\"+esc(sv(o.orderRef,\"-\"))+\"</td><td>\"+esc(sv(o.numericId,\"-\"))+\"<",
  "/td><td>+\"+nv(o.coins)+\"</td><td>$\"+nv(o.usdAmount)+\"</td><td>\"+renderProofCell(o)+\"<",
  "/td><td>\"+esc(st)+\"</td><td>\"+a+\"</td></tr>\";\n",
  "  }).join(\"\");\n",
  "\n",
  "  g(\"tb2\").innerHTML=DATA.sellerOrders.map(function(o){\n",
  "    var st=sv(o.status,\"PENDING\").toUpperCase();\n",
  "    var ref=esc(sv(o.orderRef,\"\"));\n",
  "    var a=\"-\";\n",
  "    if((st===\"PENDING\"?true:st===\"PROOF_SUBMITTED\")){\n",
  "      a=\"<button class=\\\"b g\\\" data-fn=\\\"act\\\" data-a1=\\\"/api/admin/seller-order\\\" da",
  "ta-a2=\\\"\"+ref+\"\\\" data-a3=\\\"APPROVE\\\">Approve</button> <button class=\\\"b r\\\" data-fn=",
  "\\\"act\\\" data-a1=\\\"/api/admin/seller-order\\\" data-a2=\\\"\"+ref+\"\\\" data-a3=\\\"REJECT\\\">Re",
  "ject</button>\";\n",
  "    }\n",
  "    return \"<tr><td>\"+esc(sv(o.orderRef,\"-\"))+\"</td><td>\"+esc(sv(o.sellerName,\"-\"))+\"",
  "</td><td>\"+esc(sv(o.paymentMethod,\"-\"))+\"</td><td>+\"+nv(o.coins)+\"</td><td>$\"+nv(o.us",
  "dAmount)+\"</td><td>\"+renderProofCell(o)+\"</td><td>\"+esc(st)+\"</td><td>\"+a+\"</td></tr>",
  "\";\n",
  "  }).join(\"\");\n",
  "\n",
  "  g(\"tb3\").innerHTML=DATA.withdrawals.map(function(x){\n",
  "    var st=sv(x.status,\"PENDING\").toUpperCase();\n",
  "    var id=esc(sv(x.id,\"\"));\n",
  "    var a=\"-\";\n",
  "    if(st===\"PENDING\"){\n",
  "      a=\"<button class=\\\"b g\\\" data-fn=\\\"wdr\\\" data-a1=\\\"\"+id+\"\\\" data-a2=\\\"PAID\\\">Pa",
  "id</button> <button class=\\\"b r\\\" data-fn=\\\"wdr\\\" data-a1=\\\"\"+id+\"\\\" data-a2=\\\"REJECT",
  "\\\">Reject</button>\";\n",
  "    }\n",
  "    return \"<tr><td>\"+esc(sv(x.userName,\"Host\"))+\"</td><td>\"+esc(sv(x.method,\"\"))+\"</",
  "td><td>\"+esc(sv(x.account,\"\"))+\"</td><td>\"+nv(x.points)+\"</td><td>$\"+nv(x.usdAmount)+",
  "\"</td><td>\"+esc(st)+\"</td><td>\"+a+\"</td></tr>\";\n",
  "  }).join(\"\");\n",
  "\n",
  "  drawUsers();\n",
  "  drawAgencies();\n",
  "}\n",
  "\n",
  "function drawAgencies(){\n",
  "  var pending=[];\n",
  "  var active=[];\n",
  "  for(var i=0;i<DATA.agencies.length;i++){\n",
  "    var ag=DATA.agencies[i];\n",
  "    var st=sv(ag.status,\"APPROVED\").toUpperCase();\n",
  "    if((st===\"PENDING\"?true:st===\"PENDING_PARENT\")){pending.push(ag);}\n",
  "    else if(st!==\"REJECTED\"){active.push(ag);}\n",
  "  }\n",
  "  if(pending.length>0){\n",
  "    g(\"pend-card\").style.display=\"block\";\n",
  "    g(\"tb-pend\").innerHTML=pending.map(function(a){\n",
  "      var aid=esc(sv(a.agencyId,a.id));\n",
  "      return \"<tr><td><b>\"+aid+\"</b></td><td>\"+esc(sv(a.name,\"\"))+\"</td><td>\"+esc(sv(",
  "a.ownerName,\"\"))+\" (\"+esc(sv(a.ownerNumericId,\"-\"))+\")</td><td>\"+esc(sv(a.phone,\"-\"))",
  "+\" / \"+esc(sv(a.country,\"-\"))+\"</td><td><button class=\\\"b g\\\" data-fn=\\\"respAgn\\\" dat",
  "a-a1=\\\"\"+aid+\"\\\" data-a2=\\\"1\\\">Approve</button> <button class=\\\"b r\\\" data-fn=\\\"respA",
  "gn\\\" data-a1=\\\"\"+aid+\"\\\" data-a2=\\\"0\\\">Reject</button> <button class=\\\"b d\\\" data-fn=",

"\\\"delAgn\\\" data-a1=\\\"\"+aid+\"\\\">Delete</button></td></tr>\";\n",
  "    }).join(\"\");\n",
  "  }else{\n",
  "    g(\"pend-card\").style.display=\"none\";\n",
  "  }\n",
  "  g(\"tb5\").innerHTML=active.map(function(a){\n",
  "    var aid=esc(sv(a.agencyId,a.id));\n",
  "    var anm=esc(sv(a.name,\"Agency\"));\n",
  "    var curOwn=esc(sv(a.ownerNumericId,\"-\"));\n",
  "    return \"<tr><td><b>\"+aid+\"</b></td><td>\"+anm+\"</td><td>\"+curOwn+\"</td><td>\"+nv(a.",
  "totalHosts)+\"</td><td>\"+nv(a.withdrawnCommissionPoints)+\"</td><td><button class=\\\"b p",
  "u\\\" data-fn=\\\"xferAgn\\\" data-a1=\\\"\"+aid+\"\\\" data-a2=\\\"\"+anm+\"\\\" data-a3=\\\"\"+curOwn+\"\\",
  "\">Transfer</button> <button class=\\\"b y\\\" data-fn=\\\"remAgn\\\" data-a1=\\\"\"+aid+\"\\\" data",
  "-a2=\\\"\"+anm+\"\\\">Remove Agent</button> <button class=\\\"b r\\\" data-fn=\\\"delAgn\\\" data-a",
  "1=\\\"\"+aid+\"\\\">Delete Agency</button></td></tr>\";\n",
  "  }).join(\"\");\n",
  "}\n",
  "\n",
  "function drawUsers(){\n",
  "  var q=sv(g(\"qUsr\").value,\"\").toLowerCase();\n",
  "  var list=DATA.users.filter(function(u){\n",
  "    if(sv(u.numericId,\"\").indexOf(q)!==-1)return true;\n",
  "    if(sv(u.name,\"\").toLowerCase().indexOf(q)!==-1)return true;\n",
  "    return false;\n",
  "  });\n",
  "  g(\"tb4\").innerHTML=list.map(function(u){\n",
  "    var uid=esc(sv(u.uid,\"\"));\n",
  "    var numId=esc(sv(u.numericId,\"\"));\n",
  "    var nm=esc(sv(u.name,\"User\"));\n",
  "    var fc=\"No\";if(u.isFaceVerified){fc=\"Yes\";}\n",
  "    var st=\"ACTIVE\",bn=\"Ban\";if(u.isBanned){st=\"BANNED\";bn=\"Unban\";}\n",
  "    var agBadge=\"\";var agBtn=\"\";\n",
  "    if(u.isAgent){\n",
  "      agBadge=\"<span class=\\\"badge\\\">AGENT</span>\";\n",
  "      agBtn=\" <button class=\\\"b r\\\" data-fn=\\\"remUsrAgn\\\" data-a1=\\\"\"+uid+\"\\\" data-a2",
  "=\\\"\"+numId+\"\\\" data-a3=\\\"\"+nm+\"\\\">Remove Agent</button>\";\n",
  "    }else{\n",
  "      agBtn=\" <button class=\\\"b bl\\\" data-fn=\\\"makeAgn\\\" data-a1=\\\"\"+uid+\"\\\" data-a2=",
  "\\\"\"+numId+\"\\\" data-a3=\\\"\"+nm+\"\\\">+Agent</button>\";\n",
  "    }\n",
  "    return \"<tr><td>\"+nm+agBadge+\"</td><td>\"+esc(sv(u.numericId,\"-\"))+\"</td><td>\"+nv(",
  "u.coins)+\"</td><td>\"+nv(u.points)+\"</td><td>\"+fc+\"</td><td>\"+st+\"</td><td><button cla",
  "ss=\\\"b y\\\" data-fn=\\\"addC\\\" data-a1=\\\"\"+uid+\"\\\">+Coins</button> <button class=\\\"b d\\\"",
  " data-fn=\\\"face\\\" data-a1=\\\"\"+uid+\"\\\">Face</button> <button class=\\\"b r\\\" data-fn=\\\"b",
  "an\\\" data-a1=\\\"\"+uid+\"\\\">\"+bn+\"</button>\"+agBtn+\" <button class=\\\"b r\\\" data-fn=\\\"del",
  "Usr\\\" data-a1=\\\"\"+uid+\"\\\" data-a2=\\\"\"+nm+\"\\\">Delete</button></td></tr>\";\n",
  "  }).join(\"\");\n",
  "}\n",
  "\n",
  "async function act(u,ref,a){if(!confirm(a+\" \"+ref+\"?\"))return;await fetch(u,{method:\"",
  "POST\",headers:{\"Content-Type\":\"application/json\"},body:JSON.stringify({orderRef:ref,a",
  "ction:a})});loadAll();}\n",
  "async function wdr(id,a){if(!confirm(a+\" withdrawal?\"))return;await fetch(\"/api/admin",
  "/withdrawal\",{method:\"POST\",headers:{\"Content-Type\":\"application/json\"},body:JSON.str",
  "ingify({requestId:id,action:a})});loadAll();}\n",
  "async function addC(uid){var n=parseInt(sv(prompt(\"Coins (+ or -):\"),\"0\"),10);if(!n)r",
  "eturn;await ctl(uid,{addCoins:n});}\n",
  "async function ctl(uid,obj){var b=Object.assign({uid:uid},obj);await fetch(\"/api/admi",
  "n/user-control\",{method:\"POST\",headers:{\"Content-Type\":\"application/json\"},body:JSON.",
  "stringify(b)});loadAll();}\n",
  "\n",
  "async function mkAgn(){\n",
  "  var id=g(\"aId\").value.trim(),nm=g(\"aName\").value.trim(),ow=g(\"aOwn\").value.trim();\n",
  "  if(id===\"\")return alert(\"Enter Agency ID\");if(nm===\"\")return alert(\"Enter Agency Name\");\n",

"  await fetch(\"/api/admin/create-agency\",{method:\"POST\",headers:{\"Content-Type\":\"appl",
  "ication/json\"},body:JSON.stringify({agencyId:id,agencyName:nm,ownerNumericId:ow})});\n",
  "  g(\"aId\").value=\"\";g(\"aName\").value=\"\";g(\"aOwn\").value=\"\";loadAll();\n",
  "}\n",
  "\n",
  "async function xferAgnBtn(aid,anm,curOwn){\n",
  "  var newOwn=sv(prompt(\"Transfer \"+anm+\" (ID: \"+aid+\", Owner: \"+curOwn+\") to New Owne",
  "r Numeric ID:\"),\"\").trim();\n",
  "  if(!newOwn)return;\n",
  "  await submitTransferAgency(aid,newOwn);\n",
  "}\n",
  "\n",
  "async function xferAgnForm(){\n",
  "  var aid=g(\"tAgnId\").value.trim();\n",
  "  var newOwn=g(\"tNewOwn\").value.trim();\n",
  "  if(aid===\"\")return alert(\"Enter Agency ID\");\n",
  "  if(newOwn===\"\")return alert(\"Enter New Owner Numeric ID\");\n",
  "  if(!confirm(\"Transfer Agency \"+aid+\" to Owner ID \"+newOwn+\"?\"))return;\n",
  "  await submitTransferAgency(aid,newOwn);\n",
  "  g(\"tAgnId\").value=\"\";\n",
  "  g(\"tNewOwn\").value=\"\";\n",
  "}\n",
  "\n",
  "async function submitTransferAgency(aid,newOwn){\n",
  "  var m=g(\"msg\");\n",
  "  try{\n",
  "    var r=await fetch(\"/api/admin/transfer-agency\",{\n",
  "      method:\"POST\",\n",
  "      headers:{\"Content-Type\":\"application/json\"},\n",
  "      body:JSON.stringify({agencyId:aid,newOwnerNumericId:newOwn})\n",
  "    });\n",
  "    var d=await r.json();\n",
  "    if(!r.ok){\n",
  "      alert(sv(d.error,\"Transfer failed\"));\n",
  "      return;\n",
  "    }\n",
  "    alert(sv(d.message,\"Agency \"+aid+\" transferred to \"+newOwn+\"!\"));\n",
  "    loadAll();\n",
  "  }catch(e){\n",
  "    m.innerText=\"Transfer error: \"+e.message;\n",
  "  }\n",
  "}\n",
  "\n",
  "async function respAgn(id,approve){\n",
  "  var lbl=approve?\"Approve\":\"Reject\";\n",
  "  if(!confirm(lbl+\" agency request \"+id+\"?\"))return;\n",
  "  await fetch(\"/api/admin/respond-agency\",{method:\"POST\",headers:{\"Content-Type\":\"app",
  "lication/json\"},body:JSON.stringify({agencyId:id,approve:approve})});\n",
  "  loadAll();\n",
  "}\n",
  "\n",
  "async function remAgn(id,nm){\n",
  "  if(!confirm(\"Remove \"+nm+\" (ID: \"+id+\") from Agent status?\"))return;\n",
  "  await fetch(\"/api/admin/remove-agency\",{method:\"POST\",headers:{\"Content-Type\":\"appl",
  "ication/json\"},body:JSON.stringify({agencyId:id})});\n",
  "  loadAll();\n",
  "}\n",
  "\n",
  "async function delAgn(id){\n",
  "  if(!confirm(\"Permanently DELETE agency \"+id+\"?\"))return;\n",
  "  await fetch(\"/api/admin/delete-agency\",{method:\"POST\",headers:{\"Content-Type\":\"appl",
  "ication/json\"},body:JSON.stringify({agencyId:id})});\n",
  "  loadAll();\n",
  "}\n",
  "\n",
  "async function makeUsrAgn(uid,numId,nm){\n",
  "  if(!confirm(\"Promote \"+nm+\" (ID: \"+numId+\") to Agent?\"))return;\n",
  "  var agId=numId?numId:uid.slice(0,6);\n",
  "  await fetch(\"/api/admin/create-agency\",{method:\"POST\",headers:{\"Content-Type\":\"appl",
  "ication/json\"},body:JSON.stringify({agencyId:agId,agencyName:nm+\" Agency\",ownerNumeri",
  "cId:numId,ownerUid:uid})});\n",
  "  loadAll();\n",
  "}\n",
  "\n",
  "async function remUsrAgn(uid,numId,nm){\n",
  "  if(!confirm(\"Remove Agent status from \"+nm+\" (ID: \"+numId+\")?\"))return;\n",
  "  await fetch(\"/api/admin/remove-agency\",{method:\"POST\",headers:{\"Content-Type\":\"appl",
  "ication/json\"},body:JSON.stringify({agencyId:numId,ownerUid:uid})});\n",
  "  loadAll();\n",
  "}\n",
  "\n",
  "async function delUsr(uid,nm){\n",
  "  if(!confirm(\"Permanently DELETE user account \"+nm+\" (\"+uid+\")?\"))return;\n",
  "  await fetch(\"/api/admin/delete-user\",{method:\"POST\",headers:{\"Content-Type\":\"applic",
  "ation/json\"},body:JSON.stringify({uid:uid})});\n",
  "  loadAll();\n",
  "}\n",
  "\n",
  "loadAll();\n",
  "</script>\n",
  "</body>\n",
  "</html>\n",
  "\n",
].join('');

function getAdminHtml() {
  try {
    const p = path.join(process.cwd(), 'admin.html');
    if (fs.existsSync(p)) return fs.readFileSync(p, 'utf8');
  } catch (_) {}
  return INLINE_HTML;
}

app.get('/', (req, res) => res.json({ status: 'NILE Live Server Running', firebaseConnected: Boolean(db), adminDashboard: '/admin' }));
app.get('/admin', (req, res) => { res.setHeader('Content-Type', 'text/html; charset=utf-8'); res.send(getAdminHtml()); });

// ============================================================================
// DRAGON VS TIGER API ENDPOINTS
// ============================================================================
app.all(['/api/game/dt/wake', '/api/game/dt/status'], async (req, res) => {
  ensureDtLoopRunning();
  res.json({
    success: true,
    serverNow: Date.now(),
    state: dtState
  });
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

      t.update(userRef, {
        coins: FV.increment(-amount),
        wealthExp: FV.increment(amount)
      });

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
      t.update(gameRef, {
        [potField]: FV.increment(amount),
        totalPot: FV.increment(amount)
      });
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
  } catch (e) { res.status(500).json({ error: e.message }); }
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
    const od = { orderRef, uid: pick(b.userUid, b.uid), numericId: String(numId), coins: parseInt(String(pick(b.coins, '0')), 10), usdAmount: parseFloat(String(pick(b.usdAmount, b.amount, '0'))), binancePayId: PAY_ID, status: 'PENDING', createdAt: new Date().toISOString() };
    mem.set(orderRef, od);
    if (db) await db.collection('binance_orders').doc(orderRef).set(Object.assign({}, od, { timestamp: FV.serverTimestamp() }));
    res.json({ success: true, orderRef, binancePayId: PAY_ID, status: 'PENDING' });
  } catch (e) { res.status(500).json({ success: false, error: e.message }); }
});

app.post(['/verify-payment', '/api/verify-payment', '/binance/verify', '/api/binance/verify', '/verify-order', '/api/verify-order'], async (req, res) => {
  try {
    const ref = pick(pick(req.body, {}).orderRef);
    let od = mem.get(ref);
    if (db && ref) { const s = await db.collection('binance_orders').doc(ref).get(); if (s.exists) od = s.data(); }
    if (!od) return res.status(404).json({ success: false, message: 'Order not found.' });
    if (['PAID', 'APPROVED'].indexOf(od.status) !== -1) return res.json({ success: true, verified: true, coinsAdded: od.coins });
    res.status(400).json({ success: false, verified: false, message: 'Pending confirmation.' });
  } catch (e) { res.status(500).json({ success: false, message: e.message }); }
});

app.get('/api/admin/overview', async (req, res) => {
  if (!db) return res.status(500).json({ error: 'Firebase not connected' });
  try {
    const [uS, bS, sS, wS, aS, dtStatsSnap] = await Promise.all([
      db.collection('users').limit(200).get(),

db.collection('binance_orders').limit(100).get(),
      db.collection('coin_recharges').limit(100).get(),
      db.collection('withdraw_requests').limit(100).get(),
      db.collection('agencies').limit(100).get(),
      db.collection('games').doc('dragon_tiger_stats').get()
    ]);
    let rev = 0, coins = 0, pts = 0;
    const users = [], userOrders = [], sellerOrders = [], withdrawals = [], agencies = [];
    uS.forEach(doc => { const d = doc.data(); coins += Number(pick(d.coins, 0)); pts += Number(pick(d.points, 0)); users.push(Object.assign({ uid: doc.id }, d)); });
    bS.forEach(doc => { const d = doc.data(); if (['PAID', 'APPROVED'].indexOf(d.status) !== -1) rev += Number(pick(d.usdAmount, 0)); userOrders.push(Object.assign({ id: doc.id }, d)); });
    sS.forEach(doc => { const d = doc.data(); if (['PAID', 'APPROVED'].indexOf(d.status) !== -1) rev += Number(pick(d.usdAmount, 0)); sellerOrders.push(Object.assign({ id: doc.id }, d)); });
    wS.forEach(doc => withdrawals.push(Object.assign({ id: doc.id }, doc.data())));
    aS.forEach(doc => agencies.push(Object.assign({ id: doc.id }, doc.data())));
    const dtNetProfit = dtStatsSnap.exists ? Number(pick(dtStatsSnap.data().netProfit, 0)) : 0;
    res.json({ stats: { totalRevenueUsd: rev, totalUserCoins: coins, totalUnpaidPoints: pts, totalUsers: users.length, totalAgencies: agencies.length, dtNetProfit }, userOrders, sellerOrders, withdrawals, users, agencies });
  } catch (e) { res.status(500).json({ error: e.message }); }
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
  } catch (e) { res.status(500).json({ error: e.message }); }
});

app.post('/api/admin/user-order', async (req, res) => {
  const { orderRef, action } = pick(req.body, {});
  const ref = db.collection('binance_orders').doc(orderRef);
  const od = (await ref.get()).data();
  if (action === 'APPROVE') {
    let uid = pick(od.uid);
    if (!uid && od.numericId) { const q = await db.collection('users').where('numericId', '==', Number(od.numericId)).limit(1).get(); if (!q.empty) uid = q.docs[0].id; }
    const b = db.batch(); b.update(ref, { status: 'PAID' });
    if (uid) b.set(db.collection('users').doc(uid), { coins: FV.increment(Number(pick(od.coins, 0))) }, { merge: true });
    await b.commit();
  } else { await ref.update({ status: 'REJECTED' }); }
  res.json({ success: true });
});

app.post('/api/admin/seller-order', async (req, res) => {
  const { orderRef, action } = pick(req.body, {});
  const ref = db.collection('coin_recharges').doc(orderRef);
  const od = (await ref.get()).data();
  if (action === 'APPROVE') {
    const b = db.batch(); b.update(ref, { status: 'PAID' });
    if (od.uid) b.set(db.collection('users').doc(od.uid), { coins: FV.increment(Number(pick(od.coins, 0))) }, { merge: true });
    await b.commit();
  } else { await ref.update({ status: 'REJECTED' }); }
  res.json({ success: true });
});

app.post('/api/admin/withdrawal', async (req, res) => {
  const { requestId, action } = pick(req.body, {});
  const ref = db.collection('withdraw_requests').doc(requestId);
  const wd = (await ref.get()).data();
  if (action === 'PAID') { await ref.update({ status: 'PAID' }); }
  else {
    const b = db.batch(); b.update(ref, { status: 'REJECTED' });
    const uid = pick(wd.userUid, wd.uid);
    if (uid) b.update(db.collection('users').doc(uid), { points: FV.increment(Number(pick(wd.points, 0))) });
    await b.commit();
  }
  res.json({ success: true });
});

app.post('/api/admin/user-control', async (req, res) => {
  const b = pick(req.body, {});
  const ref = db.collection('users').doc(b.uid);
  const d = (await ref.get()).data(); const up = {};
  if (typeof b.addCoins === 'number') up.coins = FV.increment(b.addCoins);
  if (b.toggleFace) up.isFaceVerified = !d.isFaceVerified;
  if (b.toggleBan) up.isBanned = !d.isBanned;
  await ref.update(up);
  res.json({ success: true });
});

// ============================================================================
// COMPLETE AGENCY MANAGEMENT ENDPOINTS (Create, Approve/Reject, Transfer, Remove, Delete)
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
    const { agencyId, agencyName, ownerNumericId, ownerUid } = pick(req.body, {});
    const cleanAid = String(pick(agencyId, '')).trim();
    if (!cleanAid) return res.status(400).json({ error: 'Agency ID is required' });

    const ownerUser = await findUserByNumericOrUid(ownerNumericId, ownerUid);
    const resolvedOwnerUid = ownerUser ? ownerUser.uid : String(pick(ownerUid, '')).trim();
    const resolvedOwnerNumId = ownerUser ? Number(pick(ownerUser.data.numericId, ownerNumericId, 0)) : Number(pick(ownerNumericId, 0));
    const resolvedOwnerName = ownerUser ? String(pick(ownerUser.data.name, ownerUser.data.nickname, 'Agent')) : 'Agent';

    const batch = db.batch();
    batch.set(db.collection('agencies').doc(cleanAid), {
      agencyId: cleanAid,
      name: String(pick(agencyName, resolvedOwnerName + ' Agency')).trim(),
      ownerUid: resolvedOwnerUid,
      ownerNumericId: resolvedOwnerNumId,
      ownerName: resolvedOwnerName,
      status: 'APPROVED',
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

// 1. Revoke agent role from previous owner if different
    if (oldOwnerUid && oldOwnerUid !== newOwnerUid) {
      batch.set(db.collection('users').doc(oldOwnerUid), {
        isAgent: false,
        role: 'user',
        ownedAgencyId: FV.delete()
      }, { merge: true });
    }

    // 2. Grant agent role & ownership to the new user
    batch.set(db.collection('users').doc(newOwnerUid), {
      isAgent: true,
      role: 'agent',
      ownedAgencyId: cleanAid
    }, { merge: true });

    // 3. Update agency ownership record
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

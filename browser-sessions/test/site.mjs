// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// A made-up shop for the test with real Chromium. A sign-in gives a cookie, and the account page needs it.
import http from 'node:http';

// The value is fixed, because the shop must know it after the restart of the app.
const VALUE = 'MADE-UP-COOKIE-7f3a';
let orders = 0;
let turn = 0;
http.createServer((req, res) => {
  const signedIn = (req.headers.cookie || '').includes(`sid=${VALUE}`);
  if (req.method === 'POST' && req.url === '/sign-in') {
    res.writeHead(303, { location: '/account', 'set-cookie': `sid=${VALUE}; Path=/; HttpOnly; Max-Age=86400` });
    return res.end();
  }
  // A made-up account that gives a new key at each visit, and takes only the newest one.
  if (req.url === '/turn') {
    const known = (req.headers.cookie || '').split('; ').includes(`turn=key-${turn}`);
    turn += 1;
    res.writeHead(200, { 'content-type': 'text/html', 'set-cookie': `turn=key-${turn}; Path=/; HttpOnly; Max-Age=86400` });
    return res.end(`<title>${known ? 'Known' : 'New'}</title>`);
  }
  res.writeHead(200, { 'content-type': 'text/html' });
  // What a website can keep in a browser: a cookie until the browser closes, the local storage and a database.
  if (req.url === '/keep') return res.end(`<title>Keep</title><button>Keep</button><script>
const db = () => new Promise((done) => { const q = indexedDB.open('account', 1); q.onupgradeneeded = () => q.result.createObjectStore('t'); q.onsuccess = () => done(q.result); });
document.querySelector('button').onclick = async () => { document.cookie = 'visit=cookie; path=/'; localStorage.visit = 'local'; const x = (await db()).transaction('t', 'readwrite'); x.objectStore('t').put('database', 'visit'); x.oncomplete = () => { document.title = 'Stored'; }; };
db().then((d) => { const q = d.transaction('t').objectStore('t').get('visit'); q.onsuccess = () => { document.title = 'Has ' + [document.cookie.match(/visit=(\\w+)/)?.[1], localStorage.visit, q.result].filter(Boolean).join(' '); }; });</script>`);
  if (req.url === '/login') return res.end('<title>Sign in</title><style>body{font:16px sans-serif;margin:60px auto;width:320px}input,button{display:block;width:100%;height:40px;margin:12px 0;font:inherit}</style><h1>Made-up shop</h1><form method="post" action="/sign-in"><input name="email" placeholder="Email" autofocus><input name="password" type="password" placeholder="Password"><button>Sign in</button></form>');
  if (req.url === '/name-first') return res.end('<title>Your name</title><input autocomplete="section-a username"><button>Next</button>');
  if (req.url === '/file') return res.end('<title>File</title><body style="margin:0"><input type="file" style="width:200px;height:40px" onchange="this.files[0].text().then((t) => { document.title = this.files[0].name + \' \' + t; })">');
  // A made-up check for a human: a word to type, and a slider that wants a drag of several moves.
  if (req.url === '/check') return res.end(`<title>Check</title><style>body{font:16px sans-serif;margin:0}main{padding:60px}#captcha-box{width:320px;padding:16px;border:1px solid #999}#rail{position:relative;height:40px;margin-top:12px;background:#eee}#knob{position:absolute;left:0;width:40px;height:40px;background:#36c}</style>
<main><h1>Made-up shop</h1><p>${'Text of the shop. '.repeat(60)}</p><div id="captcha-box"><p>Type the word HELLO</p><input id="word"><div id="rail"><div id="knob"></div></div></div></main>
<script>let down = false, moves = 0; const knob = document.querySelector('#knob'), rail = document.querySelector('#rail');
knob.onmousedown = () => { down = true; moves = 0; };
document.onmousemove = (e) => { if (!down) return; moves += 1; knob.style.left = Math.max(0, Math.min(280, e.clientX - rail.getBoundingClientRect().left - 20)) + 'px'; };
document.onmouseup = () => { down = false; if (parseInt(knob.style.left) > 250 && moves >= 5 && document.querySelector('#word').value === 'HELLO') { document.querySelector('#captcha-box').remove(); document.title = 'Passed'; } };</script>`);
  // A made-up puzzle in a frame of its own that opens over its form, as large as the usual ones. Its button is at the lower edge.
  if (req.url === '/puzzle') return res.end(`<title>Puzzle</title><style>body{font:16px sans-serif;margin:8px}form{width:330px;height:480px;border:1px solid #999}iframe{position:absolute;left:80px;top:78px;width:402px;height:582px;border:1px solid #999;background:#fff}</style>
<form id="captcha-form"><p>Name</p></form><iframe title="captcha puzzle" src="/puzzle-frame"></iframe>
<script>onmessage = () => { document.querySelector('iframe').remove(); document.querySelector('form').remove(); document.title = 'Passed'; };</script>`);
  if (req.url === '/puzzle-frame') return res.end('<style>body{margin:0;font:16px sans-serif}p{height:520px;margin:0;padding:12px;box-sizing:border-box;background:#def}button{float:right;width:100px;height:40px;margin:10px}</style><p>Press Verify</p><button onclick="parent.postMessage(1,\'*\')">Verify</button>');
  // A made-up checkout. Each order counts, so a test sees a second one.
  if (req.method === 'POST' && req.url === '/order') { orders += 1; return res.end(`<title>Orders: ${orders}</title>`); }
  if (req.url === '/orders') return res.end(`<title>Orders: ${orders}</title>`);
  if (req.url.startsWith('/checkout')) return res.end(`<title>Checkout</title><style>body{font:16px sans-serif;margin:40px}td{padding:4px 24px 4px 0}#go{position:fixed;left:40px;top:260px;width:220px;height:44px;font:inherit}</style>
<h1>Made-up shop</h1><table><tr><td>Order total</td><td><b>$${req.url.includes('small') ? '3.20' : '45.10'}</b></td></tr><tr><td>Payment method</td><td>Visa ending in 1234</td></tr></table><form method="post" action="/order"><button id="go">Place your order</button></form>`);
  if (req.url === '/long') return res.end(`<meta charset="utf-8"><title>Long</title><main><p>${'é'.repeat(200)}</p></main>`);
  if (req.url === '/kill-me') console.log('kill me');
  if (req.url === '/account') return res.end(`<title>${signedIn ? 'Signed in' : 'Signed out'}</title><p>Account</p>`);
  res.end('<title>Shop</title><form method="post" action="/sign-in"><button>Sign in</button></form>');
}).listen(19345, '0.0.0.0');

import { createRequire } from 'node:module';
import { mkdirSync, writeFileSync, existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { spawnSync } from 'node:child_process';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const webRoot = join(root, 'web');
const apiRoot = join(webRoot, 'node_modules', 'kugoumusicapi');
const outFile = join(root, 'ios', 'MoeKoeMusic', 'Kugou', 'kugou-runtime.js');
const entryFile = join(root, 'ios', 'kugou', 'entry.generated.js');

const routes = [
  'register_dev',
  'privilege_lite',
  'song_url',
  'search_hot',
  'images',
  'images_audio',
  'search_lyric',
  'lyric',
  'youth_day_vip',
  'youth_day_vip_upgrade',
  'user_detail',
  'user_vip_detail',
  'login',
  'captcha_sent',
  'login_cellphone',
  'search_complex',
  'search',
  'album_songs',
  'artist_audios',
  'everyday_recommend',
  'top_playlist',
  'playlist_track_all',
  'rank_list',
  'top_song',
  'rank_audio',
  'user_playlist',
];

if (!existsSync(apiRoot)) {
  console.error('kugoumusicapi is missing. Run pnpm install in music/web first.');
  process.exit(1);
}

const requires = routes
  .map((name) => `  ${JSON.stringify('/' + name.replace(/_/g, '/'))}: require(${JSON.stringify(join(apiRoot, 'module', name + '.js'))}),`)
  .join('\n');

const entry = `'use strict';
process.env.platform = 'lite';
const { createRequest } = require(${JSON.stringify(join(apiRoot, 'util', 'request.js'))});
const { cookieToJson, getGuid, calculateMid, generateWebGLHash, randomString } = require(${JSON.stringify(join(apiRoot, 'util', 'util.js'))});
const modules = {
${requires}
};

function parseCookie(raw) {
  const cookie = {};
  if (!raw) return cookie;
  if (typeof raw === 'object') return Object.assign(cookie, raw);
  const text = String(raw).trim();
  if (text.startsWith('{')) {
    try {
      return Object.assign(cookie, JSON.parse(text));
    } catch (error) {
      return cookie;
    }
  }
  text.split(';').forEach((part) => {
    const index = part.indexOf('=');
    if (index <= 0) return;
    const key = part.slice(0, index).trim();
    const value = part.slice(index + 1).trim();
    if (key) cookie[key] = value;
  });
  return cookie;
}

function ensureDevice(cookie) {
  if (!cookie.KUGOU_API_GUID) cookie.KUGOU_API_GUID = getGuid();
  if (!cookie.KUGOU_API_MID) cookie.KUGOU_API_MID = calculateMid(cookie.KUGOU_API_GUID);
  if (!cookie.KUGOU_API_WEBGL) cookie.KUGOU_API_WEBGL = generateWebGLHash();
  if (!cookie.KUGOU_API_DEV) cookie.KUGOU_API_DEV = randomString(10).toUpperCase();
  if (!cookie.KUGOU_API_MAC) cookie.KUGOU_API_MAC = '02:00:00:00:00:00';
  cookie.KUGOU_API_PLATFORM = 'lite';
  return cookie;
}

function deviceCookies(cookie) {
  return [
    'KUGOU_API_PLATFORM=' + cookie.KUGOU_API_PLATFORM,
    'KUGOU_API_MID=' + cookie.KUGOU_API_MID,
    'KUGOU_API_GUID=' + cookie.KUGOU_API_GUID,
    'KUGOU_API_DEV=' + cookie.KUGOU_API_DEV,
    'KUGOU_API_MAC=' + cookie.KUGOU_API_MAC,
    'KUGOU_API_WEBGL=' + cookie.KUGOU_API_WEBGL,
  ];
}

globalThis.__kugouEnsureDevice = function (cookieJSON) {
  return JSON.stringify(ensureDevice(parseCookie(cookieJSON)));
};

globalThis.__kugouInvoke = function (route, queryJSON, cookieJSON, done) {
  const handler = modules[route];
  if (!handler) {
    done(null, JSON.stringify({ status: 404, body: { code: 404, msg: 'Not Found' }, cookie: [] }));
    return;
  }
  let query = {};
  try {
    query = JSON.parse(queryJSON || '{}') || {};
  } catch (error) {
    done(String(error), null);
    return;
  }
  const cookie = ensureDevice(parseCookie(cookieJSON));
  Promise.resolve()
    .then(() => handler(Object.assign({}, query, { cookie }), createRequest))
    .then((result) => {
      const cookies = deviceCookies(cookie).concat(result.cookie || []);
      done(null, JSON.stringify({ status: result.status || 200, body: result.body, cookie: cookies }));
    })
    .catch((error) => {
      const body = error && error.body ? error.body : { status: 0, msg: String(error && error.message ? error.message : error) };
      const cookies = deviceCookies(cookie).concat((error && error.cookie) || []);
      const status = error && Number.isInteger(error.status) ? error.status : 502;
      done(null, JSON.stringify({ status, body, cookie: cookies }));
    });
};
`;

mkdirSync(dirname(entryFile), { recursive: true });
mkdirSync(dirname(outFile), { recursive: true });
writeFileSync(entryFile, entry);

const requireFromWeb = createRequire(join(webRoot, 'package.json'));
let esbuildBin = 'esbuild';
const localEsbuild = join(root, 'ios', 'kugou', 'node_modules', '.bin', 'esbuild');
if (existsSync(localEsbuild)) esbuildBin = localEsbuild;

const banner = [
  'var process=globalThis.process||{env:{}};',
  'process.env=process.env||{};',
  'process.env.platform="lite";',
  'globalThis.process=process;',
  'globalThis.self=globalThis;',
  'globalThis.window=globalThis;',
  'globalThis.navigator=globalThis.navigator||{userAgent:"",appName:"Netscape"};',
  'if(typeof globalThis.crypto==="undefined"||typeof globalThis.crypto.getRandomValues!=="function"){',
  'globalThis.crypto={getRandomValues:function(view){',
  'var bytes=globalThis.__kugouRandomBytes(view.length);',
  'for(var i=0;i<view.length;i++){view[i]=bytes[i];}',
  'return view;}};',
  '}',
].join('');

const args = [
  entryFile,
  '--bundle',
  '--platform=browser',
  '--format=iife',
  '--target=es2020',
  '--outfile=' + outFile,
  '--alias:axios=' + join(root, 'ios', 'kugou', 'axios-shim.js'),
  '--alias:url=' + join(root, 'ios', 'kugou', 'url-shim.js'),
  '--inject:' + join(root, 'ios', 'kugou', 'buffer-inject.js'),
  '--banner:js=' + banner,
  '--log-level=info',
];

const result = spawnSync(esbuildBin, args, { stdio: 'inherit', cwd: root });
if (result.status !== 0) process.exit(result.status || 1);
console.log('wrote', outFile);

const assert = require("node:assert/strict");
const vm = require("node:vm");
const fs = require("node:fs");
let next, active, rendered = [];
const cues = [];
const track = { kind: "subtitles", language: "ja-JP", mode: "disabled",
                activeCues: [{ startTime: 1, text: "<b>こんにちは</b>" }] };
const player = { paused: false, textTracks: [track] };
const context = {
  window: { addEventListener(){}, webkit: {messageHandlers: {tinglan: {
    postMessage: async msg => msg.type === "state" ? active : cues.push(msg)
  }}}},
  document: {addEventListener(){}, querySelectorAll: sel =>
    sel === "video,audio" ? [player] : sel === ".ytp-caption-segment" ? rendered : []},
  setTimeout(cb) { next = cb; }
};
vm.runInNewContext(fs.readFileSync("App/CaptionReader.js", "utf8"), context);
(async () => {
  await next();
  assert.equal(cues.length, 0);
  assert.equal(track.mode, "disabled");
  active = {lang: "ja", token: "abc"};
  await next();
  assert.equal(track.mode, "hidden");
  assert.equal(cues[0].text, "こんにちは");
  await next();
  assert.equal(cues.length, 1);
  track.activeCues[0].text += "。";
  await next();
  assert.equal(cues.length, 2);
  assert.equal(cues[0].key, cues[1].key);
  active = null;
  await next();
  assert.equal(track.mode, "disabled");
  active = {lang:"en",token:"def"};
  rendered = [{getClientRects:()=>[{}],textContent:"hello live"}];
  await next();
  assert.equal(cues[2].text, "hello live");
  assert.equal(cues[2].token, "def");
  await next();
  assert.equal(cues.length, 3);
  track.mode = "showing";
  active = {lang: "ja", token: "ghi"};
  await next();
  await next();
  assert.equal(cues.length, 4);
  player.paused = true;
  await next();
  assert.equal(cues.length, 4);
  assert.equal(track.mode, "showing");
  console.log("ok - player captions, language matching, duplicate suppression, teardown, DOM fallback");
})().catch(err => { console.error(err); process.exitCode = 1; });

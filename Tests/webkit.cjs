// Optional local integration check using Playwright WebKit. All resources are generated in memory.
const { webkit } = require(process.env.PW_CORE || "playwright");
const fs = require("node:fs");
const assert = require("node:assert/strict");
function silentTrack() {
  const rate = 16000;
  const samples = rate * 9;
  const bytes = Buffer.alloc(44 + samples * 2);
  bytes.write("RIFF", 0);
  bytes.writeUInt32LE(bytes.length - 8, 4);
  bytes.write("WAVEfmt ", 8);
  bytes.writeUInt32LE(16, 16);
  bytes.writeUInt16LE(1, 20);
  bytes.writeUInt16LE(1, 22);
  bytes.writeUInt32LE(rate, 24);
  bytes.writeUInt32LE(rate * 2, 28);
  bytes.writeUInt16LE(2, 32);
  bytes.writeUInt16LE(16, 34);
  bytes.write("data", 36);
  bytes.writeUInt32LE(samples * 2, 40);
  return bytes;
}
(async () => {
  const browser = await webkit.launch({headless:true});
  const media = silentTrack();
  const server = require("node:http").createServer((req,res) => {
    if (req.url === "/stream.wav") {
      const range = (req.headers.range || "").match(/bytes=(\d+)-(\d*)/);
      const from = Number(range?.[1] || 0), to = Math.min(Number(range?.[2] || media.length - 1), media.length - 1);
      res.setHeader("Accept-Ranges","bytes");
      res.setHeader("Content-Type","audio/wav");
      res.setHeader("Content-Length",to-from+1);
      if (range) res.writeHead(206,{"Content-Range":"bytes "+from+"-"+to+"/"+media.length});
      return res.end(media.subarray(from, to+1));
    }
    if (req.url === "/ja.vtt") {
      res.setHeader("Content-Type","text/vtt; charset=utf-8");
      return res.end("WEBVTT\n\n00:00:00.000 --> 00:00:02.000\n<b>こんばんは</b>\n\n00:00:02.000 --> 00:00:05.000\n配信を始めます。\n\n");
    }
    res.setHeader("Content-Type","text/html; charset=utf-8");
    res.end('<audio id="stream" src="/stream.wav" controls><track label="日本語" kind="subtitles" srclang="ja" src="/ja.vtt"></audio><button id="go" onclick="stream.play()">Play</button>');
  });
  await new Promise(resolve=>server.listen(0, "127.0.0.1",resolve));
  try {
    const page = await browser.newPage();
    await page.addInitScript({content:
      'window.cues=[]; window.enabled=true; window.webkit={messageHandlers:{tinglan:{postMessage:async msg=>{ if(msg.type==="state")return enabled?{lang:"ja",token:"window"}:null; cues.push(msg) }}}};\n' +
      fs.readFileSync("App/CaptionReader.js","utf8")});
    page.on("pageerror", e=>console.error(String(e)));
    await page.goto("http://127.0.0.1:"+server.address().port+"/");
    await page.click("#go");
    try {
      await page.waitForFunction(()=>window.cues.length>=2, null, {timeout:8000});
    } catch (err) {
      console.error(await page.evaluate(()=>({time:stream.currentTime, error:stream.error?.message,
        track:stream.textTracks[0]?.mode, paused:stream.paused, ready:stream.readyState, duration:stream.duration, trackState:stream.querySelector("track").readyState, cues})));
      throw err;
    }
    const delivered = await page.evaluate(()=>window.cues.map(c=>c.text));
    assert.deepEqual(delivered,["こんばんは","配信を始めます。"]);
    await page.evaluate(()=>{window.enabled=false});
    await page.waitForFunction(()=>stream.textTracks[0].mode==="disabled", null, {timeout:3000});
    console.log("ok - WebKit", browser.version(), "read two Japanese WebVTT cues without duplication and released the track", delivered);
  } finally {
    server.close(); await browser.close();
  }
})().catch(e=>{console.error(e);process.exitCode=1});

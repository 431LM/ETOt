// Liest Bars (JSON) von stdin, führt die JS-Engine ohne HTF aus und gibt pro Bar Kennwerte aus.
const TOI = require("../toi-engine.js");
let buf = "";
process.stdin.on("data", (d) => (buf += d));
process.stdin.on("end", () => {
  const bars = JSON.parse(buf);
  const res = TOI.run(bars, { useHtf: false });
  const num = (x) => (Number.isNaN(x) ? null : x);
  process.stdout.write(JSON.stringify(res.rows.map((r) => [
    r.scoreL, r.scoreS, r.buy, r.sell, r.structState, num(r.resBot), num(r.supTop),
    num(r.levelsL.sl), num(r.levelsL.tp1), num(r.levelsS.sl), num(r.levelsS.tp1),
    [r.stats.signals, r.stats.wins, r.stats.losses, r.stats.timeouts],
  ])));
});
